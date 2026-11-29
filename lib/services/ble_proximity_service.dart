import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

class _BleReading {
  double smoothedRssi;
  DateTime lastSeen;

  _BleReading({required this.smoothedRssi, required this.lastSeen});
}

/// Manages BLE beacon advertising and RSSI-based 1-meter proximity ranging.
///
/// Works alongside GPS:
/// - Every active player advertises a lightweight ZoneHunter BLE beacon encoding
///   a 4-byte prefix of their player UUID in manufacturer data.
/// - Nearby players scan for the ZoneHunter service UUID, smooth RSSI via EMA,
///   and convert RSSI to an estimated meter distance for reliable 1-2m tagging.
class BleProximityService {
  static const String serviceUuid = 'bf27730d-860a-4e09-889c-2d8b6a9e0fe7';
  static const int manufacturerId = 0x05A7;

  /// RSSI thresholds (dBm). Typical 1m RSSI is -58 to -64 dBm; -66 dBm reliably
  /// catches 1-meter physical proximity even with hand/pocket attenuation.
  static const double bleTagRssiThreshold = -66.0;
  static const double bleNearbyRssiThreshold = -82.0;

  static const double _txPowerAt1m = -59.0;
  static const double _pathLossExponent = 2.2;
  static const double _emaAlpha = 0.45;
  static const Duration _staleTimeout = Duration(seconds: 5);

  final FlutterBlePeripheral _peripheral = FlutterBlePeripheral();
  final Map<String, _BleReading> _readingsByShortId = {};

  StreamSubscription<List<ScanResult>>? _scanSub;
  Timer? _cleanupTimer;
  Timer? _scanRestartTimer;
  bool _isRunning = false;
  String? _myShortId;

  VoidCallback? onProximityUpdated;

  bool get isRunning => _isRunning;

  /// Derives a 4-byte (8 hex char) short key from a player's UUID.
  static String shortIdFromPlayerId(String playerId) {
    final cleaned = playerId.replaceAll('-', '').toLowerCase();
    if (cleaned.length >= 8) {
      return cleaned.substring(0, 8);
    }
    return cleaned.padRight(8, '0');
  }

  static Uint8List _encodeShortIdBytes(String shortId) {
    final bytes = Uint8List(4);
    for (int i = 0; i < 4; i++) {
      final hexPair = shortId.substring(i * 2, i * 2 + 2);
      bytes[i] = int.tryParse(hexPair, radix: 16) ?? hexPair.codeUnitAt(0);
    }
    return bytes;
  }

  static String? _decodeShortIdBytes(List<int> bytes) {
    if (bytes.length < 4) return null;
    final buffer = StringBuffer();
    for (int i = 0; i < 4; i++) {
      buffer.write(bytes[i].toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Request Android 12+ / iOS BLE runtime permissions.
  Future<bool> ensurePermissions() async {
    try {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothAdvertise,
        Permission.bluetoothConnect,
      ].request();

      final scanOk = statuses[Permission.bluetoothScan]?.isGranted ?? true;
      final advOk = statuses[Permission.bluetoothAdvertise]?.isGranted ?? true;
      final connOk = statuses[Permission.bluetoothConnect]?.isGranted ?? true;
      return scanOk && advOk && connOk;
    } catch (e) {
      debugPrint('[BleProximity] Permission request skipped/error: $e');
      return true;
    }
  }

  /// Start advertising our player beacon and scanning for nearby players.
  Future<void> start(String myPlayerId) async {
    if (_isRunning) return;

    try {
      final isSupported = await FlutterBluePlus.isSupported;
      if (!isSupported) {
        debugPrint('[BleProximity] BLE not supported on this device.');
        return;
      }

      await ensurePermissions();

      _myShortId = shortIdFromPlayerId(myPlayerId);
      _isRunning = true;

      await _startAdvertising(_myShortId!);
      await _startScanning();

      // Prune stale BLE readings every second and keep scan alive on Android
      _cleanupTimer?.cancel();
      _cleanupTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        final now = DateTime.now();
        bool removed = false;
        _readingsByShortId.removeWhere((_, reading) {
          final expired = now.difference(reading.lastSeen) > _staleTimeout;
          if (expired) removed = true;
          return expired;
        });
        if (removed) {
          onProximityUpdated?.call();
        }
      });

      // Android stops long-running BLE scans after ~30 mins; refresh every 20s safely
      _scanRestartTimer?.cancel();
      _scanRestartTimer = Timer.periodic(const Duration(seconds: 20), (_) async {
        if (!_isRunning) return;
        try {
          if (!FlutterBluePlus.isScanningNow) {
            await _startScanning();
          }
        } catch (_) {}
      });
    } catch (e) {
      debugPrint('[BleProximity] Failed to start BLE proximity: $e');
    }
  }

  Future<void> _startAdvertising(String shortId) async {
    try {
      final advertiseData = AdvertiseData(
        serviceUuid: serviceUuid,
        includeDeviceName: false,
        manufacturerId: manufacturerId,
        manufacturerData: _encodeShortIdBytes(shortId),
      );

      final advertiseSettings = AdvertiseSettings(
        advertiseMode: AdvertiseMode.advertiseModeLowLatency,
        txPowerLevel: AdvertiseTxPower.advertiseTxPowerHigh,
        connectable: false,
        timeout: 0,
      );

      await _peripheral.start(
        advertiseData: advertiseData,
        advertiseSettings: advertiseSettings,
      );
      debugPrint('[BleProximity] Advertising started (shortId=$shortId)');
    } catch (e) {
      debugPrint('[BleProximity] Advertising error: $e');
    }
  }

  Future<void> _startScanning() async {
    try {
      await _scanSub?.cancel();
      _scanSub = FlutterBluePlus.scanResults.listen((results) {
        bool updated = false;
        final now = DateTime.now();

        for (final result in results) {
          final mfgData = result.advertisementData.manufacturerData[manufacturerId];
          if (mfgData == null) continue;

          final shortId = _decodeShortIdBytes(mfgData);
          if (shortId == null || shortId == _myShortId) continue;

          final rawRssi = result.rssi.toDouble();
          // Ignore obviously invalid RSSI spikes
          if (rawRssi >= 0 || rawRssi < -110) continue;

          final existing = _readingsByShortId[shortId];
          if (existing == null) {
            _readingsByShortId[shortId] = _BleReading(
              smoothedRssi: rawRssi,
              lastSeen: now,
            );
          } else {
            existing.smoothedRssi =
                (_emaAlpha * rawRssi) + ((1.0 - _emaAlpha) * existing.smoothedRssi);
            existing.lastSeen = now;
          }
          updated = true;
        }

        if (updated) {
          onProximityUpdated?.call();
        }
      });

      await FlutterBluePlus.startScan(
        withServices: [Guid(serviceUuid)],
        continuousUpdates: true,
        androidUsesFineLocation: false,
      );
      debugPrint('[BleProximity] BLE scanning started');
    } catch (e) {
      debugPrint('[BleProximity] Scanning error: $e');
    }
  }

  /// Returns smoothed RSSI in dBm if the player's BLE beacon was seen recently.
  double? getSmoothedRssi(String playerId) {
    final reading = _readingsByShortId[shortIdFromPlayerId(playerId)];
    if (reading == null) return null;
    if (DateTime.now().difference(reading.lastSeen) > _staleTimeout) {
      return null;
    }
    return reading.smoothedRssi;
  }

  /// Estimates distance in meters from smoothed BLE RSSI using log-distance path loss.
  double? getEstimatedDistanceMeters(String playerId) {
    final rssi = getSmoothedRssi(playerId);
    if (rssi == null) return null;
    final exponent = (_txPowerAt1m - rssi) / (10.0 * _pathLossExponent);
    return pow(10.0, exponent).toDouble();
  }

  /// True when BLE RSSI indicates the player is physically within ~1-2m tag range.
  bool isWithinTagRange(String playerId) {
    final rssi = getSmoothedRssi(playerId);
    return rssi != null && rssi >= bleTagRssiThreshold;
  }

  /// True when BLE RSSI indicates the player is nearby (~5-10m).
  bool isNearby(String playerId) {
    final rssi = getSmoothedRssi(playerId);
    return rssi != null && rssi >= bleNearbyRssiThreshold;
  }

  Future<void> stop() async {
    _isRunning = false;
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
    _scanRestartTimer?.cancel();
    _scanRestartTimer = null;
    await _scanSub?.cancel();
    _scanSub = null;
    _readingsByShortId.clear();

    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}

    try {
      if (await _peripheral.isAdvertising) {
        await _peripheral.stop();
      }
    } catch (_) {}
  }
}

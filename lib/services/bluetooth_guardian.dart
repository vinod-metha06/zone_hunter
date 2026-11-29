import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// BluetoothGuardian monitors the device's Bluetooth adapter state.
///
/// Role in ZoneHunter:
/// 1. Pre-Lobby Gatekeeper: Ensures Bluetooth is enabled before entering the lobby.
/// 2. Mid-Game Anti-Cheat Sentinel: In real-world GPS Tag, physical 1-meter tagging
///    relies on Bluetooth Low Energy (BLE) proximity detection to prevent wall-hacking.
///    If a player turns off Bluetooth during an active match, they are immediately
///    disqualified and eliminated from the game.
class BluetoothGuardian {
  static final BluetoothGuardian _instance = BluetoothGuardian._internal();
  factory BluetoothGuardian() => _instance;
  BluetoothGuardian._internal();

  // Simulated override for testing on emulators/simulators without physical BLE
  bool? _simulatedBluetoothState;
  final _stateController = StreamController<bool>.broadcast();
  final List<VoidCallback> _disabledCallbacks = [];

  /// Stream of Bluetooth enabled status (true = ON, false = OFF / DISABLED)
  Stream<bool> get stateStream {
    return FlutterBluePlus.adapterState.map((state) {
      if (_simulatedBluetoothState != null) {
        return _simulatedBluetoothState!;
      }
      return state == BluetoothAdapterState.on;
    });
  }

  /// Check whether Bluetooth is currently powered ON.
  Future<bool> isBluetoothEnabled() async {
    if (_simulatedBluetoothState != null) {
      return _simulatedBluetoothState!;
    }

    try {
      // Check if Bluetooth is supported on this device
      final isSupported = await FlutterBluePlus.isSupported;
      if (!isSupported) {
        debugPrint('[BluetoothGuardian] Bluetooth not supported on this device.');
        // If device has no BLE chip (e.g. basic emulator), fallback to true in debug
        if (kDebugMode) return true;
        return false;
      }

      // Check current adapter state
      final state = await FlutterBluePlus.adapterState.first;
      return state == BluetoothAdapterState.on;
    } catch (e) {
      debugPrint('[BluetoothGuardian] Error checking Bluetooth status: $e');
      // Graceful fallback for non-native test environments
      return true;
    }
  }

  /// Attempt to turn on Bluetooth programmatically (Android only)
  Future<bool> requestEnable() async {
    try {
      await FlutterBluePlus.turnOn();
      final state = await FlutterBluePlus.adapterState.first;
      return state == BluetoothAdapterState.on;
    } catch (e) {
      debugPrint('[BluetoothGuardian] Failed to enable Bluetooth: $e');
      return false;
    }
  }

  /// Listen for when Bluetooth is turned OFF during gameplay
  StreamSubscription<BluetoothAdapterState> listenForDisconnect({
    required VoidCallback onDisabled,
  }) {
    _disabledCallbacks.add(onDisabled);

    return FlutterBluePlus.adapterState.listen((state) {
      if (_simulatedBluetoothState != null) {
        if (!_simulatedBluetoothState!) {
          onDisabled();
        }
        return;
      }

      if (state == BluetoothAdapterState.off ||
          state == BluetoothAdapterState.turningOff ||
          state == BluetoothAdapterState.unavailable ||
          state == BluetoothAdapterState.unauthorized) {
        debugPrint('[BluetoothGuardian] ALERT: Bluetooth was turned off or unavailable! State: $state');
        onDisabled();
      }
    });
  }

  /// Developer toggle: Simulate turning Bluetooth ON/OFF
  void simulateBluetoothState(bool isEnabled) {
    _simulatedBluetoothState = isEnabled;
    _stateController.add(isEnabled);
    debugPrint('[BluetoothGuardian] Simulated Bluetooth state: $isEnabled');
    if (!isEnabled) {
      for (final cb in List.of(_disabledCallbacks)) {
        cb();
      }
    }
  }

  void clearSimulation() {
    _simulatedBluetoothState = null;
  }
}

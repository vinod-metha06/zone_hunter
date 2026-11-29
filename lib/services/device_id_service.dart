import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Provides a persistent, device-unique player ID (UUID v4) stored locally.
///
/// Ensures:
/// 1. The same device always uses the same player ID across re-joins & restarts,
///    preventing duplicate markers on the map.
/// 2. Each device has a unique 8-hex-char prefix for BLE beacon identification.
class DeviceIdService {
  static String? _cachedDeviceId;
  static const _fileName = 'zone_hunter_device_id.txt';

  static Future<String> getDeviceId() async {
    if (_cachedDeviceId != null && _cachedDeviceId!.isNotEmpty) {
      return _cachedDeviceId!;
    }

    if (!kIsWeb) {
      try {
        final dir = await getApplicationSupportDirectory();
        final file = File('${dir.path}/$_fileName');
        if (await file.exists()) {
          final stored = (await file.readAsString()).trim();
          if (stored.isNotEmpty) {
            _cachedDeviceId = stored;
            return stored;
          }
        }

        final freshId = const Uuid().v4();
        await file.writeAsString(freshId, flush: true);
        _cachedDeviceId = freshId;
        return freshId;
      } catch (e) {
        debugPrint('[DeviceIdService] Fallback to in-memory UUID: $e');
      }
    }

    _cachedDeviceId = const Uuid().v4();
    return _cachedDeviceId!;
  }
}

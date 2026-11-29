import 'dart:convert';
import 'package:flutter/services.dart';

class Unity3DService {
  static const MethodChannel _channel = MethodChannel('com.zonehunter/unity');

  static Future<bool> launchUnityArena({
    required String roomId,
    required String playerId,
  }) async {
    final launched = await _channel.invokeMethod<bool>('launchUnity') ?? false;
    if (launched) {
      await Future.delayed(const Duration(milliseconds: 600));
      await sendJson({
        'type': 'init_room',
        'roomId': roomId,
        'playerId': playerId,
      });
    }
    return launched;
  }

  static Future<void> sendJson(Map<String, dynamic> payload) async {
    await _channel.invokeMethod('sendToUnity', {
      'json': jsonEncode(payload),
    });
  }
}

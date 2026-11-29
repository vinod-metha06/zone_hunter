package com.zonehunter.zone_hunter

import android.content.Intent
import com.unity3d.player.UnityPlayerGameActivity
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        var activeChannel: MethodChannel? = null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.zonehunter/unity")
        activeChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "launchUnity" -> {
                    val intent = Intent(this, UnityPlayerGameActivity::class.java)
                    startActivity(intent)
                    result.success(true)
                }
                "sendToUnity" -> {
                    val json = call.argument<String>("json") ?: ""
                    try {
                        val cls = Class.forName("com.unity3d.player.UnityPlayer")
                        val method = cls.getMethod(
                            "UnitySendMessage",
                            String::class.java,
                            String::class.java,
                            String::class.java
                        )
                        method.invoke(null, "ZoneHunterBridge", "OnFlutterMessage", json)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("UNITY_SEND_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}

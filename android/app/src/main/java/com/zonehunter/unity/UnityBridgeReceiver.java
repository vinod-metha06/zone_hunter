package com.zonehunter.unity;

import android.os.Handler;
import android.os.Looper;
import com.zonehunter.zone_hunter.MainActivity;
import io.flutter.plugin.common.MethodChannel;

public class UnityBridgeReceiver {
    private static final Handler mainHandler = new Handler(Looper.getMainLooper());

    public static void onUnityMessage(final String json) {
        mainHandler.post(() -> {
            MethodChannel ch = MainActivity.Companion.getActiveChannel();
            if (ch != null) {
                ch.invokeMethod("onUnityMessage", json);
            }
        });
    }
}

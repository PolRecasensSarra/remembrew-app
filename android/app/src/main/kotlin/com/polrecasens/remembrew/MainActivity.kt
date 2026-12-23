package com.polrecasens.remembrew

import android.os.Build
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // For what is looked at without touching: Wrapped and a recipe.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "remembrew/screen")
            .setMethodCallHandler { call, result ->
                if (call.method == "keepOn") {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        // For the email that reports a problem.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "remembrew/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "name") {
                    result.success("${Build.MANUFACTURER} ${Build.MODEL} · Android ${Build.VERSION.RELEASE}")
                } else {
                    result.notImplemented()
                }
            }
    }
}

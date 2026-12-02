package com.linqi.campus_hub

import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(ParcelCapturePlugin())
        flutterEngine.plugins.add(ParcelIdentityNavigationPlugin())
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.linqi.campus_hub/display_brightness",
        ).setMethodCallHandler { call, result ->
            if (call.method != "setMaxBrightness") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val enabled = call.argument<Boolean>("enabled")
            if (enabled == null) {
                result.error("invalid_arguments", "Expected a boolean enabled argument", null)
                return@setMethodCallHandler
            }
            runOnUiThread {
                window.attributes = window.attributes.apply {
                    screenBrightness = if (enabled) 1.0f
                    else WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                }
                result.success(null)
            }
        }
    }
}

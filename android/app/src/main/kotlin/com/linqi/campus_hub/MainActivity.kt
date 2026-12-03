package com.linqi.campus_hub

import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        dispatchWidgetIntent(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        dispatchWidgetIntent(intent)
    }

    private fun dispatchWidgetIntent(intent: Intent?) {
        if (intent?.action != HomeWidgetPlugin.LAUNCH_INTENT) return
        HomeWidgetPlugin.dispatchLaunchAction(intent.getStringExtra(HomeWidgetPlugin.LAUNCH_EXTRA))
        intent.removeExtra(HomeWidgetPlugin.LAUNCH_EXTRA)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(ParcelCapturePlugin())
        flutterEngine.plugins.add(ParcelIdentityNavigationPlugin())
        flutterEngine.plugins.add(HomeWidgetPlugin())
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

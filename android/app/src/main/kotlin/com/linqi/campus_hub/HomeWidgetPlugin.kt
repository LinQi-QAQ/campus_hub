package com.linqi.campus_hub

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

class HomeWidgetPlugin : FlutterPlugin {
    private lateinit var context: Context
    private lateinit var channel: MethodChannel

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "com.linqi.campus_hub/home_widget")
        active = this
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "syncSnapshot" -> {
                    val payload = call.arguments as? String
                    val snapshot = payload?.let(HomeWidgetStore::decode)
                    if (payload == null || snapshot == null) {
                        result.error("invalid_snapshot", "Invalid widget snapshot", null)
                    } else {
                        HomeWidgetStore.write(context, payload)
                        CampusWidgetRenderer.updateAll(context, snapshot)
                        result.success(null)
                    }
                }
                "requestPinWidget" -> {
                    val kind = CampusWidgetKind.entries.firstOrNull { it.value == call.arguments }
                    result.success(kind != null && requestPin(kind))
                }
                "consumeLaunchAction" -> {
                    listening = true
                    val action = pendingAction
                    pendingAction = null
                    result.success(action)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun requestPin(kind: CampusWidgetKind): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = AppWidgetManager.getInstance(context)
        return try {
            manager.isRequestPinAppWidgetSupported &&
                manager.requestPinAppWidget(ComponentName(context, kind.provider), null, null)
        } catch (_: RuntimeException) {
            false
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        if (active === this) {
            active = null
            listening = false
        }
    }

    companion object {
        const val LAUNCH_INTENT = "com.linqi.campus_hub.OPEN_WIDGET"
        const val LAUNCH_EXTRA = "campus_widget_action"
        private val validActions = setOf("home", "parcels", "identity")
        private var active: HomeWidgetPlugin? = null
        private var listening = false
        private var pendingAction: String? = null

        fun dispatchLaunchAction(action: String?) {
            if (action == null || action !in validActions) return
            val plugin = active
            if (plugin != null && listening) {
                plugin.channel.invokeMethod("launchAction", action)
            } else {
                pendingAction = action
            }
        }
    }
}

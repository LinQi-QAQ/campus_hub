package com.linqi.campus_hub

import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import kotlin.math.abs

class ParcelCapturePlugin : FlutterPlugin {
    private lateinit var channel: MethodChannel

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "com.linqi.campus_hub/parcel_capture")
        activeChannel = channel
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "isNotificationAccessEnabled" -> result.success(hasAccess(context))
                    "openNotificationAccessSettings" -> result.success(openSettings(context))
                    "setCaptureEnabled" -> {
                        ParcelNotificationQueue.setEnabled(context, call.argument<Boolean>("enabled") == true)
                        result.success(null)
                    }
                    "drainPendingNotifications" -> result.success(
                        if (hasAccess(context)) ParcelNotificationQueue.snapshot(context) else emptyList<Any>(),
                    )
                    "acknowledgeNotifications" -> {
                        ParcelNotificationQueue.remove(context, call.argument<List<String>>("ids").orEmpty().toSet())
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: SecurityException) {
                result.error("notification_access", "Notification access is unavailable", null)
            } catch (_: IllegalStateException) {
                result.error("parcel_queue", "Could not update the local parcel queue", null)
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        if (activeChannel === channel) activeChannel = null
        channel.setMethodCallHandler(null)
    }

    private fun hasAccess(context: Context): Boolean {
        val target = ComponentName(context, ParcelNotificationListenerService::class.java)
        val enabled = Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners")
        return enabled.orEmpty().split(':').any { ComponentName.unflattenFromString(it) == target }
    }

    private fun openSettings(context: Context): Boolean = try {
        context.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    companion object {
        private val main = Handler(Looper.getMainLooper())
        private var activeChannel: MethodChannel? = null

        fun notifyAvailable() {
            main.post { activeChannel?.invokeMethod("notificationsAvailable", null) }
        }
    }
}

internal object ParcelNotificationQueue {
    private const val queueKey = "pending"
    private const val enabledKey = "capture_enabled"
    private const val maxItems = 50
    private const val dedupWindowMs = 120_000L

    private fun prefs(context: Context) = context.getSharedPreferences("parcel_capture", Context.MODE_PRIVATE)

    fun isEnabled(context: Context): Boolean = prefs(context).getBoolean(enabledKey, true)

    @Synchronized
    fun setEnabled(context: Context, enabled: Boolean) {
        val preferences = prefs(context)
        if (preferences.getBoolean(enabledKey, true) == enabled &&
            (enabled || !preferences.contains(queueKey))) return
        val editor = preferences.edit().putBoolean(enabledKey, enabled)
        if (!enabled) editor.remove(queueKey)
        check(editor.commit())
    }

    @Synchronized
    fun offer(context: Context, source: String, text: String, timestamp: Long): Boolean {
        if (!isEnabled(context)) return false
        val events = read(context)
        if (events.any { event ->
                event.optString("sourceLabel") == source && event.optString("text") == text &&
                    abs(timestamp - event.optLong("timestampMs")) < dedupWindowMs
            }) return false

        val event = JSONObject().put("id", UUID.randomUUID().toString())
            .put("sourceLabel", source).put("text", text).put("timestampMs", timestamp)
        return prefs(context).edit()
            .putString(queueKey, JSONArray((events + event).takeLast(maxItems)).toString())
            .commit()
    }

    @Synchronized
    fun snapshot(context: Context): List<Map<String, Any>> = read(context).map { row ->
        mapOf(
            "id" to row.optString("id"),
            "sourceLabel" to row.optString("sourceLabel"),
            "text" to row.optString("text"),
            "timestampMs" to row.optLong("timestampMs"),
        )
    }

    @Synchronized
    fun remove(context: Context, ids: Set<String>) {
        if (ids.isEmpty()) return
        val remaining = read(context).filterNot { it.optString("id") in ids }
        val editor = prefs(context).edit()
        if (remaining.isEmpty()) editor.remove(queueKey)
        else editor.putString(queueKey, JSONArray(remaining).toString())
        check(editor.commit())
    }

    private fun read(context: Context): List<JSONObject> {
        val raw = prefs(context).getString(queueKey, null) ?: return emptyList()
        val list = try {
            JSONArray(raw)
        } catch (_: org.json.JSONException) {
            return emptyList()
        }
        return (0 until list.length()).mapNotNull(list::optJSONObject)
    }
}

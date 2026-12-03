package com.linqi.campus_hub

import android.content.Context
import org.json.JSONException
import org.json.JSONObject

internal data class WidgetLesson(
    val title: String,
    val room: String,
    val start: Int,
    val end: Int,
    val color: Int,
)

internal data class WidgetDay(
    val date: String,
    val month: Int,
    val day: Int,
    val weekday: String,
    val week: String,
    val lessons: List<WidgetLesson>,
)

internal data class WidgetSnapshot(
    val lightAccent: Int,
    val darkAccent: Int,
    val themeMode: String,
    val showBadge: Boolean,
    val pendingCount: Int,
    val days: List<WidgetDay>,
)

internal object HomeWidgetStore {
    private const val preferenceName = "campus_home_widget"
    private const val snapshotKey = "snapshot"
    private const val maxBytes = 256 * 1024
    private val datePattern = Regex("""\d{4}-\d{2}-\d{2}""")
    private val weekPattern = Regex("""第[1-9]\d?周""")
    private val weekdayLabels = setOf("周一", "周二", "周三", "周四", "周五", "周六", "周日")
    private val controls = Regex("""[\x00-\x1f\x7f-\x9f]""")

    fun write(context: Context, payload: String) {
        context.getSharedPreferences(preferenceName, Context.MODE_PRIVATE)
            .edit().putString(snapshotKey, JSONObject(payload).toString()).apply()
    }

    fun read(context: Context): WidgetSnapshot? =
        context.getSharedPreferences(preferenceName, Context.MODE_PRIVATE)
            .getString(snapshotKey, null)?.let(::decode)

    fun decode(payload: String): WidgetSnapshot? {
        if (payload.isBlank() || payload.length > maxBytes ||
            payload.toByteArray(Charsets.UTF_8).size > maxBytes
        ) return null
        return try {
            val root = JSONObject(payload)
            if (!root.hasFields("version", "generatedAtMs", "theme", "parcels", "days") ||
                root.readInt("version") != 1 || root.readLong("generatedAtMs") < 0L
            ) return null
            val theme = root.getJSONObject("theme")
            val parcels = root.getJSONObject("parcels")
            val days = root.getJSONArray("days")
            if (!theme.hasFields("accentLightArgb", "accentDarkArgb", "themeMode") ||
                !parcels.hasFields("showBadge", "pendingCount") || days.length() != 14
            ) return null
            val mode = theme.readString("themeMode")
            val pending = parcels.readInt("pendingCount")
            if (mode !in setOf("system", "light", "dark") || pending < 0 ||
                parcels.get("showBadge") !is Boolean
            ) return null
            WidgetSnapshot(
                theme.readColor("accentLightArgb"),
                theme.readColor("accentDarkArgb"),
                mode,
                parcels.getBoolean("showBadge"),
                pending,
                List(days.length()) { index -> readDay(days.getJSONObject(index)) },
            )
        } catch (_: JSONException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    private fun readDay(day: JSONObject): WidgetDay {
        require(day.hasFields("date", "month", "day", "weekdayLabel", "weekLabel", "lessons"))
        val date = day.readString("date")
        val month = day.readInt("month")
        val dayOfMonth = day.readInt("day")
        val weekday = day.readString("weekdayLabel")
        val week = day.readString("weekLabel")
        val lessons = day.getJSONArray("lessons")
        require(datePattern.matches(date) && month in 1..12 && dayOfMonth in 1..31 &&
            weekday in weekdayLabels && (week.isEmpty() || weekPattern.matches(week)) &&
            lessons.length() <= 12)
        return WidgetDay(date, month, dayOfMonth, weekday, week, List(lessons.length()) { index ->
            val lesson = lessons.getJSONObject(index)
            require(lesson.hasFields("title", "room", "startMinute", "endMinute", "colorArgb"))
            val title = lesson.readString("title")
            val room = lesson.readString("room")
            val start = lesson.readInt("startMinute")
            val end = lesson.readInt("endMinute")
            require(title.codePointCount(0, title.length) <= 48 && !controls.containsMatchIn(title) &&
                room.codePointCount(0, room.length) <= 32 && !controls.containsMatchIn(room) &&
                start in 0..1439 && end in (start + 1)..1440)
            WidgetLesson(title, room, start, end, lesson.readColor("colorArgb"))
        })
    }

    private fun JSONObject.hasFields(vararg names: String): Boolean =
        length() == names.size && names.all(::has)

    private fun JSONObject.readString(key: String): String {
        val value = get(key)
        require(value is String)
        return value
    }

    private fun JSONObject.readLong(key: String): Long = when (val value = get(key)) {
        is Int -> value.toLong()
        is Long -> value
        else -> throw IllegalArgumentException("Expected an integer")
    }

    private fun JSONObject.readInt(key: String): Int {
        val value = readLong(key)
        require(value in Int.MIN_VALUE.toLong()..Int.MAX_VALUE.toLong())
        return value.toInt()
    }

    private fun JSONObject.readColor(key: String): Int {
        val value = readLong(key)
        require(value in 0xff000000L..0xffffffffL)
        return value.toInt()
    }
}

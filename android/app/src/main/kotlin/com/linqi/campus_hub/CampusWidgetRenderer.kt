package com.linqi.campus_hub

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Color
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import java.util.Calendar
import java.util.Locale

internal enum class CampusWidgetKind(
    val value: String,
    val provider: Class<out AppWidgetProvider>,
    val layout: Int,
) {
    NEXT("next_lesson", CampusNextLessonWidgetProvider::class.java, R.layout.widget_next_lesson),
    TODAY("today_schedule", CampusTodayScheduleWidgetProvider::class.java, R.layout.widget_today_schedule),
}

class CampusNextLessonWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == AppWidgetManager.ACTION_APPWIDGET_UPDATE) {
            CampusWidgetRenderer.update(context, CampusWidgetKind.NEXT)
        }
    }
}

class CampusTodayScheduleWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == AppWidgetManager.ACTION_APPWIDGET_UPDATE) {
            CampusWidgetRenderer.update(context, CampusWidgetKind.TODAY)
        }
    }
}

/** Widget PendingIntents call this private component using the application's own identity. */
class CampusWidgetRefreshReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != CampusWidgetRenderer.ACTION_WIDGET_REFRESH) return
        val kind = CampusWidgetKind.entries.firstOrNull { it.value == intent.getStringExtra("kind") }
        if (kind != null) CampusWidgetRenderer.update(context, kind)
    }
}

internal object CampusWidgetRenderer {
    const val ACTION_WIDGET_REFRESH = "com.linqi.campus_hub.ACTION_WIDGET_REFRESH"
    private const val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    private val weekdays = listOf("周日", "周一", "周二", "周三", "周四", "周五", "周六")

    private data class RowViews(
        val row: Int, val stripe: Int, val time: Int, val title: Int, val room: Int, val state: Int,
    )

    private val rows = listOf(
        RowViews(R.id.widget_row_1, R.id.widget_stripe_1, R.id.widget_time_1, R.id.widget_title_1, R.id.widget_room_1, R.id.widget_state_1),
        RowViews(R.id.widget_row_2, R.id.widget_stripe_2, R.id.widget_time_2, R.id.widget_title_2, R.id.widget_room_2, R.id.widget_state_2),
        RowViews(R.id.widget_row_3, R.id.widget_stripe_3, R.id.widget_time_3, R.id.widget_title_3, R.id.widget_room_3, R.id.widget_state_3),
        RowViews(R.id.widget_row_4, R.id.widget_stripe_4, R.id.widget_time_4, R.id.widget_title_4, R.id.widget_room_4, R.id.widget_state_4),
        RowViews(R.id.widget_row_5, R.id.widget_stripe_5, R.id.widget_time_5, R.id.widget_title_5, R.id.widget_room_5, R.id.widget_state_5),
    )

    private data class Palette(
        val title: Int, val detail: Int, val accent: Int, val badge: Int,
        val card: Int, val badgeBackground: Int,
    )

    private data class Clock(val date: String, val tomorrow: String, val label: String, val minute: Int) {
        companion object {
            fun local(): Clock {
                val now = Calendar.getInstance(Locale.ROOT)
                val tomorrow = (now.clone() as Calendar).apply { add(Calendar.DATE, 1) }
                val label = "${now.get(Calendar.MONTH) + 1}月${now.get(Calendar.DAY_OF_MONTH)}日 " +
                    weekdays[now.get(Calendar.DAY_OF_WEEK) - 1]
                return Clock(dateKey(now), dateKey(tomorrow), label, now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE))
            }

            private fun dateKey(day: Calendar): String = String.format(
                Locale.ROOT, "%04d-%02d-%02d", day.get(Calendar.YEAR),
                day.get(Calendar.MONTH) + 1, day.get(Calendar.DAY_OF_MONTH),
            )
        }
    }

    fun update(context: Context, kind: CampusWidgetKind) {
        update(context, kind, HomeWidgetStore.read(context))
    }

    fun updateAll(context: Context, snapshot: WidgetSnapshot) {
        for (kind in CampusWidgetKind.entries) update(context, kind, snapshot)
    }

    private fun update(context: Context, kind: CampusWidgetKind, snapshot: WidgetSnapshot?) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, kind.provider))
        if (ids.isEmpty()) return
        manager.updateAppWidget(ids, render(context, kind, snapshot))
    }

    private fun render(context: Context, kind: CampusWidgetKind, snapshot: WidgetSnapshot?): RemoteViews {
        val clock = Clock.local()
        val today = snapshot?.days?.firstOrNull { it.date == clock.date }
        val lessons = today?.lessons.orEmpty()
        val current = lessons.firstOrNull { clock.minute in it.start until it.end }
        val next = lessons.firstOrNull { it.start > clock.minute }
        val tomorrow = snapshot?.days?.firstOrNull { it.date == clock.tomorrow }?.lessons?.firstOrNull()
        val colors = palette(context, snapshot)
        return RemoteViews(context.packageName, kind.layout).apply {
            setInt(R.id.widget_root, "setBackgroundResource", colors.card)
            val weekLabel = today?.week.orEmpty()
            val dateLabel = if (today == null) clock.label else "${today.month}月${today.day}日 ${today.weekday}"
            text(R.id.widget_date, dateLabel + if (weekLabel.isNotEmpty()) " · $weekLabel" else "", colors.title)
            val showBadge = snapshot?.showBadge == true
            setViewVisibility(R.id.widget_parcels, if (showBadge) View.VISIBLE else View.GONE)
            if (showBadge) badge(R.id.widget_parcels, "待取 ${snapshot?.pendingCount} 件", colors)
            setOnClickPendingIntent(R.id.widget_parcels, open(context, "parcels", 102))
            setOnClickPendingIntent(R.id.widget_body, open(context, "home", 101))
            setImageViewResource(R.id.widget_refresh, R.drawable.ic_widget_refresh)
            setInt(R.id.widget_refresh, "setColorFilter", colors.detail)
            setOnClickPendingIntent(R.id.widget_refresh, refresh(context, kind))
            when (kind) {
                CampusWidgetKind.NEXT -> showNext(today, current, next, tomorrow, colors)
                CampusWidgetKind.TODAY -> {
                    badge(R.id.widget_identity, "身份码", colors)
                    setOnClickPendingIntent(R.id.widget_identity, open(context, "identity", 103))
                    showToday(today, lessons, current, next, tomorrow, clock.minute, colors)
                }
            }
        }
    }

    private fun RemoteViews.showNext(
        today: WidgetDay?, current: WidgetLesson?, next: WidgetLesson?, tomorrow: WidgetLesson?, colors: Palette,
    ) {
        val selected = current ?: next ?: tomorrow
        val status = when {
            current != null -> "上课中"
            next != null -> "下一节"
            tomorrow != null -> "明日第一节"
            today?.lessons?.isNotEmpty() == true -> "今日课程已结束"
            today != null -> "今日无课"
            else -> "暂无课程"
        }
        badge(R.id.widget_next_state, status, colors)
        text(R.id.widget_next_title, selected?.title ?: if (today == null) "打开校园日程同步课表" else "暂无课程", colors.title)
        setInt(R.id.widget_next_stripe, "setBackgroundColor", selected?.color ?: colors.accent)
        val details = selected?.let { listOf(timeRange(it), it.room).filter(String::isNotEmpty).joinToString(" · ") }.orEmpty()
        optionalText(R.id.widget_next_time, details, colors.detail)
        val following = if (current != null && next != null) "下一节 ${clock(next.start)} · ${next.title}" else ""
        optionalText(R.id.widget_next_preview, following, colors.detail)
    }

    private fun RemoteViews.showToday(
        today: WidgetDay?, lessons: List<WidgetLesson>, current: WidgetLesson?, next: WidgetLesson?,
        tomorrow: WidgetLesson?, minute: Int, colors: Palette,
    ) {
        for ((index, row) in rows.withIndex()) {
            val lesson = lessons.getOrNull(index)
            setViewVisibility(row.row, if (lesson == null) View.GONE else View.VISIBLE)
            if (lesson == null) continue
            setInt(row.stripe, "setBackgroundColor", lesson.color)
            text(row.time, timeRange(lesson), colors.detail)
            text(row.title, lesson.title, if (lesson === current) colors.accent else colors.title)
            optionalText(row.room, lesson.room, colors.detail)
            val state = when {
                lesson === current -> "上课中"
                lesson === next -> "下一节"
                lesson.end <= minute -> "已结束"
                else -> ""
            }
            optionalText(row.state, state, if (lesson.end <= minute) colors.detail else colors.accent)
        }
        val empty = if (today == null) "打开校园日程同步课表" else "今天没有安排课程"
        optionalText(R.id.widget_empty, if (lessons.isEmpty()) empty else "", colors.title)
        val footer = when {
            lessons.size > rows.size -> "还有 ${lessons.size - rows.size} 节课"
            lessons.isEmpty() && tomorrow != null -> "明日第一节 ${clock(tomorrow.start)} · ${tomorrow.title}"
            else -> ""
        }
        optionalText(R.id.widget_footer, footer, colors.detail)
    }

    private fun palette(context: Context, snapshot: WidgetSnapshot?): Palette {
        val dark = when (snapshot?.themeMode) {
            "light" -> false
            "dark" -> true
            else -> (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
        }
        val accent = (if (dark) snapshot?.darkAccent else snapshot?.lightAccent)
            ?: context.getColor(R.color.widget_system_accent)
        val surface = context.getColor(if (dark) R.color.widget_dark_surface else R.color.widget_light_surface)
        return Palette(
            context.getColor(if (dark) R.color.widget_dark_title else R.color.widget_light_title),
            context.getColor(if (dark) R.color.widget_dark_detail else R.color.widget_light_detail),
            accent,
            Color.rgb(
                (Color.red(surface) * 85 + Color.red(accent) * 15) / 100,
                (Color.green(surface) * 85 + Color.green(accent) * 15) / 100,
                (Color.blue(surface) * 85 + Color.blue(accent) * 15) / 100,
            ),
            if (dark) R.drawable.widget_card_dark else R.drawable.widget_card_light,
            if (dark) R.drawable.widget_badge_dark else R.drawable.widget_badge_light,
        )
    }

    private fun RemoteViews.text(view: Int, value: String, color: Int) {
        setTextViewText(view, value)
        setTextColor(view, color)
    }

    private fun RemoteViews.optionalText(view: Int, value: String, color: Int) {
        setViewVisibility(view, if (value.isEmpty()) View.GONE else View.VISIBLE)
        text(view, value, color)
    }

    private fun RemoteViews.badge(view: Int, value: String, colors: Palette) {
        text(view, value, colors.accent)
        setInt(view, "setBackgroundResource", colors.badgeBackground)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            setColorStateList(view, "setBackgroundTintList", ColorStateList.valueOf(colors.badge))
        }
    }

    private fun timeRange(lesson: WidgetLesson): String = "${clock(lesson.start)} - ${clock(lesson.end)}"

    private fun clock(minute: Int): String = String.format(Locale.ROOT, "%02d:%02d", minute / 60, minute % 60)

    private fun open(context: Context, action: String, requestCode: Int): PendingIntent =
        PendingIntent.getActivity(
            context,
            requestCode,
            Intent(context, MainActivity::class.java).apply {
                this.action = HomeWidgetPlugin.LAUNCH_INTENT
                putExtra(HomeWidgetPlugin.LAUNCH_EXTRA, action)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            },
            pendingFlags,
        )

    private fun refresh(context: Context, kind: CampusWidgetKind): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            201 + kind.ordinal,
            Intent(context, CampusWidgetRefreshReceiver::class.java).apply {
                action = ACTION_WIDGET_REFRESH
                putExtra("kind", kind.value)
                addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
            },
            pendingFlags,
        )
}

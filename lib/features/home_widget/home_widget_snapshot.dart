import '../../core/app_settings.dart';
import '../../core/campus_data.dart';
import '../schedule/schedule.dart';

class HomeWidgetLesson {
  const HomeWidgetLesson(
    this.title,
    this.room,
    this.startMinute,
    this.endMinute,
    this.colorArgb,
  );

  final String title;
  final String room;
  final int startMinute;
  final int endMinute;
  final int colorArgb;

  String get timeLabel =>
      '${clockLabel(startMinute)} - ${clockLabel(endMinute)}';

  Map<String, Object> toJson() => {
    'title': title,
    'room': room,
    'startMinute': startMinute,
    'endMinute': endMinute,
    'colorArgb': colorArgb,
  };
}

class HomeWidgetDay {
  const HomeWidgetDay(
    this.date,
    this.month,
    this.day,
    this.weekdayLabel,
    this.weekLabel,
    this.lessons,
  );

  final String date;
  final int month;
  final int day;
  final String weekdayLabel;
  final String weekLabel;
  final List<HomeWidgetLesson> lessons;

  String get label =>
      '$month月$day日 $weekdayLabel${weekLabel.isEmpty ? '' : ' · $weekLabel'}';

  Map<String, Object> toJson() => {
    'date': date,
    'month': month,
    'day': day,
    'weekdayLabel': weekdayLabel,
    'weekLabel': weekLabel,
    'lessons': lessons.map((lesson) => lesson.toJson()).toList(),
  };
}

class HomeWidgetSnapshot {
  const HomeWidgetSnapshot({
    required this.generatedAtMs,
    required this.accent,
    required this.themeMode,
    required this.showBadge,
    required this.pendingCount,
    required this.days,
  });

  final int generatedAtMs;
  final AppAccentColor accent;
  final AppThemeMode themeMode;
  final bool showBadge;
  final int pendingCount;
  final List<HomeWidgetDay> days;

  Map<String, Object> toJson() => {
    'version': 1,
    'generatedAtMs': generatedAtMs,
    'theme': {
      'accentLightArgb': accent.lightArgb,
      'accentDarkArgb': accent.darkArgb,
      'themeMode': themeMode.name,
    },
    'parcels': {'showBadge': showBadge, 'pendingCount': pendingCount},
    'days': days.map((day) => day.toJson()).toList(),
  };
}

final _controls = RegExp(r'[\x00-\x1f\x7f-\x9f]');
String _bounded(String text, int length) => String.fromCharCodes(
  text.replaceAll(_controls, ' ').trim().runes.take(length),
);

HomeWidgetSnapshot buildHomeWidgetSnapshot(CampusData data, DateTime now) {
  final schedule = data.schedule;
  final term = schedule.term;
  final firstDay = civilDate(now);
  return HomeWidgetSnapshot(
    generatedAtMs: now.millisecondsSinceEpoch,
    accent: data.preferences.accentColor,
    themeMode: data.preferences.themeMode,
    showBadge: data.preferences.showWidgetParcelBadge,
    pendingCount: data.parcels.pendingItems.length,
    days: List.generate(14, (offset) {
      final date = firstDay.add(Duration(days: offset));
      final week = term.teachingWeek(date);
      return HomeWidgetDay(
        dateLabel(date),
        date.month,
        date.day,
        weekdays[date.weekday - 1],
        week == null ? '' : '第$week周',
        [
          if (week != null)
            for (final course
                in schedule.coursesFor(week, day: date.weekday).take(12))
              HomeWidgetLesson(
                _bounded(course.title, 48),
                _bounded(course.room, 32),
                term.slots[course.firstSlot - 1].start,
                term.slots[course.lastSlot - 1].end,
                0xff000000 | (course.color & 0xffffff),
              ),
        ],
      );
    }, growable: false),
  );
}

enum HomeWidgetLessonStatus {
  inClass('正在上课'),
  next('下一节'),
  tomorrow('明日第一节'),
  finished('今日课程已结束'),
  noClass('今日无课');

  const HomeWidgetLessonStatus(this.label);
  final String label;
}

typedef HomeWidgetState = ({
  HomeWidgetDay? today,
  String dateText,
  int minute,
  HomeWidgetLessonStatus status,
  HomeWidgetLesson? lesson,
  HomeWidgetLesson? current,
  HomeWidgetLesson? next,
  HomeWidgetLesson? tomorrow,
});

HomeWidgetState resolveHomeWidgetState(
  HomeWidgetSnapshot snapshot,
  DateTime now,
) {
  final date = civilDate(now);
  HomeWidgetDay? dayAt(DateTime date) =>
      snapshot.days.where((day) => day.date == dateLabel(date)).firstOrNull;
  final today = dayAt(date);
  final tomorrow = dayAt(date.add(const Duration(days: 1)))
      ?.lessons
      .firstOrNull;
  final lessons = today?.lessons ?? const <HomeWidgetLesson>[];
  final minute = now.hour * 60 + now.minute;
  final current = lessons
      .where(
        (lesson) => lesson.startMinute <= minute && minute < lesson.endMinute,
      )
      .firstOrNull;
  final next = lessons
      .where((lesson) => lesson.startMinute > minute)
      .firstOrNull;
  return (
    today: today,
    dateText:
        today?.label ?? '${now.month}月${now.day}日 ${weekdays[now.weekday - 1]}',
    minute: minute,
    status: switch ((current, next, tomorrow)) {
      (final HomeWidgetLesson _, _, _) => HomeWidgetLessonStatus.inClass,
      (_, final HomeWidgetLesson _, _) => HomeWidgetLessonStatus.next,
      (_, _, final HomeWidgetLesson _) => HomeWidgetLessonStatus.tomorrow,
      _ =>
        lessons.isEmpty
            ? HomeWidgetLessonStatus.noClass
            : HomeWidgetLessonStatus.finished,
    },
    lesson: current ?? next ?? tomorrow,
    current: current,
    next: next,
    tomorrow: tomorrow,
  );
}

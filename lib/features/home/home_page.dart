import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import '../campus_card/campus_card.dart';
import '../campus_card/campus_card_navigation.dart';
import '../campus_card/campus_card_refresh.dart';
import '../campus_card/campus_card_tile.dart';
import '../exams/exam_home_card.dart';
import '../exams/exam_portal_webview_page.dart';
import '../schedule/course_editor.dart';
import '../schedule/schedule.dart';
import '../parcels/parcel_capture_bridge.dart';
import '../parcels/parcel_home_card.dart';
import '../parcels/parcel_identity_webview_page.dart';

typedef _Lesson = ({Course course, DateTime start, DateTime end});

class HomePage extends StatefulWidget {
  const HomePage({
    required this.session,
    required this.now,
    required this.adapter,
    required this.cardNavigator,
    required this.cardRefresh,
    required this.examPortalNavigator,
    required this.openWeek,
    required this.parcelCapture,
    required this.parcelIdentityNavigator,
    super.key,
  });

  final CampusSession session;
  final DateTime Function() now;
  final CampusCardAdapter adapter;
  final CampusCardNavigator cardNavigator;
  final CampusCardRefreshController cardRefresh;
  final ExamPortalNavigator examPortalNavigator;
  final VoidCallback openWeek;
  final ParcelCaptureController parcelCapture;
  final ParcelIdentityNavigator parcelIdentityNavigator;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Timer? _clock;
  Duration? _period;

  @override
  void initState() {
    super.initState();
    _syncCountdownClock();
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncCountdownClock();
  }

  void _syncCountdownClock() {
    final data = widget.session.data;
    final period = data.preferences.showCountdownCard
        ? const Duration(seconds: 1)
        : data.preferences.showExamCard && data.exams.entries.isNotEmpty
        ? const Duration(minutes: 1)
        : null;
    if (period == _period) return;
    _period = period;
    _clock?.cancel();
    _clock = period == null
        ? null
        : Timer.periodic(period, (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final data = widget.session.data;
    final schedule = data.schedule;
    final currentWeek = schedule.term.teachingWeek(now);
    final today = currentWeek == null
        ? <Course>[]
        : schedule.coursesFor(currentWeek, day: now.weekday);
    final preferences = data.preferences;
    final theme = Theme.of(context);
    return PageColumn(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${now.month}月${now.day}日 ${weekdays[now.weekday - 1]}${currentWeek == null ? '' : ' · 第 $currentWeek 周'}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
              TextButton(
                onPressed: widget.openWeek,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('完整课表'),
                    SizedBox(width: 4),
                    Icon(Icons.arrow_forward_rounded, size: 16),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (preferences.showCountdownCard) ...[
          _countdownCard(schedule, now),
          const SizedBox(height: 8),
        ],
        const SectionTitle('今日课表'),
        if (today.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.event_available_outlined),
              title: Text('今天没有安排课程'),
            ),
          )
        else
          _todayTimeline(schedule.term, today, currentWeek!, now),
        if (preferences.showExamCard) ...[
          const SizedBox(height: 8),
          ExamHomeCard(
            session: widget.session,
            now: widget.now,
            portal: widget.examPortalNavigator,
          ),
        ],
        if (preferences.showServiceSection) ...[
          const SizedBox(height: 8),
          const SectionTitle('校园服务'),
          CampusCardTile(
            session: widget.session,
            navigator: widget.cardNavigator,
            refresh: widget.cardRefresh,
            external: widget.adapter,
            now: widget.now,
          ),
          const SizedBox(height: 8),
          ParcelHomeCard(
            session: widget.session,
            capture: widget.parcelCapture,
            identityNavigator: widget.parcelIdentityNavigator,
            now: widget.now,
          ),
        ],
      ],
    );
  }

  Widget _todayTimeline(
    TermSettings term,
    List<Course> courses,
    int week,
    DateTime now,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final minute = now.hour * 60 + now.minute;
    final next = courses
        .where((course) => term.slots[course.firstSlot - 1].start > minute)
        .firstOrNull;
    return Card(
      child: Column(
        children: [
          for (final (index, course) in courses.indexed)
            _timelineRow(
              course: course,
              week: week,
              minute: minute,
              colors: colors,
              start: term.slots[course.firstSlot - 1].start,
              end: term.slots[course.lastSlot - 1].end,
              next: identical(next, course),
              separator: index != courses.length - 1,
            ),
        ],
      ),
    );
  }

  Widget _timelineRow({
    required Course course,
    required int week,
    required int minute,
    required int start,
    required int end,
    required bool next,
    required ColorScheme colors,
    required bool separator,
  }) {
    final finished = minute >= end;
    final current = !finished && minute >= start;
    final status = finished
        ? '已结束'
        : current
        ? '上课中'
        : next
        ? '下一节'
        : null;
    final theme = Theme.of(context);
    final detail = [
      course.room,
      course.teacher,
    ].where((value) => value.isNotEmpty).join(' · ');
    return Column(
      children: [
        InkWell(
          onTap: () => openCourseEditor(
            context,
            widget.session,
            day: course.day,
            slot: course.firstSlot,
            week: week,
            course: course,
          ),
          child: Ink(
            color: current || next
                ? colors.primary.withValues(alpha: 0.055)
                : Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                SizedBox(
                  width: 45,
                  child: Text(
                    '${clockLabel(start)}\n${clockLabel(end)}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontFeatures: tabularFigures,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 3,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Color(course.color)
                        .withValues(alpha: finished ? 0.35 : 1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        course.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: finished
                              ? colors.onSurfaceVariant
                              : colors.onSurface,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (detail.isNotEmpty)
                        Text(
                          detail,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (status != null) ...[
                  const SizedBox(width: 8),
                  _lessonLabel(status, active: current || next),
                ],
              ],
            ),
          ),
        ),
        if (separator) const Divider(height: 1, indent: 14, endIndent: 14),
      ],
    );
  }

  Widget _countdownCard(Schedule schedule, DateTime now) {
    final civilNow = DateTime.utc(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
      now.second,
    );
    final lessons = _lessonTimes(schedule, civilNow);
    final current = lessons
        .where((lesson) => !lesson.start.isAfter(civilNow))
        .firstOrNull;
    final next = lessons
        .where((lesson) => lesson.start.isAfter(civilNow))
        .firstOrNull;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final opacity = theme.cardTheme.color?.a ?? 0.88;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
      side: BorderSide(color: colors.primary.withValues(alpha: 0.22)),
    );
    return Card(
      color: Colors.transparent,
      shape: shape,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colors.primaryContainer.withValues(alpha: opacity),
              Color.alphaBlend(
                colors.primary.withValues(alpha: 0.04),
                colors.surface,
              ).withValues(alpha: opacity),
            ],
          ),
        ),
        padding: const EdgeInsets.all(18),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: colors.onPrimaryContainer),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TintedIcon(
                    current != null
                        ? Icons.timelapse_rounded
                        : Icons.schedule_rounded,
                    size: 30,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      current != null
                          ? '正在上课'
                          : (next != null ? '下一节课' : '暂无待上的课程'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (current ?? next case final lesson?)
                ..._heroDetails(lesson, current != null, civilNow)
              else
                TextButton(
                  onPressed: widget.openWeek,
                  child: const Text('查看周课表'),
                ),
              if (current != null && next != null) ...[
                const SizedBox(height: 8),
                Text(
                  '下一节 ${next.course.title} · ${_countdown(next.start.difference(civilNow))}后',
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _heroDetails(_Lesson lesson, bool ongoing, DateTime now) {
    final theme = Theme.of(context);
    final diff = (ongoing ? lesson.end : lesson.start).difference(now);
    return [
      Text(
        lesson.course.title,
        style: theme.textTheme.headlineSmall?.copyWith(
          color: theme.colorScheme.onPrimaryContainer,
          fontWeight: FontWeight.w800,
        ),
      ),
      if (lesson.course.room.isNotEmpty) ...[
        const SizedBox(height: 6),
        _lessonLabel('教室 · ${lesson.course.room}', active: true),
      ],
      const SizedBox(height: 6),
      Text(
        ongoing ? '距下课还有 ${_countdown(diff)}' : '${_countdown(diff)}后开课',
        style: theme.textTheme.headlineSmall?.copyWith(
          color: theme.colorScheme.onPrimaryContainer,
          fontWeight: FontWeight.w800,
          fontFeatures: tabularFigures,
        ),
      ),
      if (ongoing) ...[
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: LinearProgressIndicator(
            minHeight: 4,
            value:
                (now.difference(lesson.start).inSeconds /
                        lesson.end.difference(lesson.start).inSeconds)
                    .clamp(0.0, 1.0),
            semanticsLabel: '课程进度',
          ),
        ),
      ],
    ];
  }

  Widget _lessonLabel(String label, {required bool active}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: active
            ? colors.primaryContainer
            : colors.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

Iterable<_Lesson> _lessonTimes(Schedule schedule, DateTime now) sync* {
  final term = schedule.term;
  final today = civilDate(now);
  final current = term.teachingWeek(now);
  if (current == null && !today.isBefore(term.startDate)) return;
  for (var week = current ?? 1; week <= term.weeks; week++) {
    for (final course in schedule.coursesFor(week)) {
      final date = term.dateFor(week, course.day);
      if (date.isBefore(term.startDate)) continue;
      final end = date.add(
        Duration(minutes: term.slots[course.lastSlot - 1].end),
      );
      if (!end.isAfter(now)) continue;
      yield (
        course: course,
        start: date.add(
          Duration(minutes: term.slots[course.firstSlot - 1].start),
        ),
        end: end,
      );
    }
  }
}

String _countdown(Duration remaining) {
  if (remaining.inDays >= 1) {
    return '${remaining.inDays}天${remaining.inHours % 24}小时';
  }
  if (remaining.inHours >= 1) {
    return '${remaining.inHours}小时${remaining.inMinutes % 60}分钟';
  }
  return '${remaining.inMinutes}分${remaining.inSeconds % 60}秒';
}

import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import 'course_editor.dart';
import 'schedule.dart';

const _rowHeight = 68.0;

class WeekPage extends StatefulWidget {
  const WeekPage({
    required this.session,
    required this.now,
    this.active = true,
    super.key,
  });

  final CampusSession session;
  final DateTime Function() now;
  final bool active;

  @override
  State<WeekPage> createState() => _WeekPageState();
}

class _WeekPageState extends State<WeekPage> {
  late int _week = widget.session.data.schedule.term.initiallyShownWeek(
    widget.now(),
  );
  late final _pages = PageController(initialPage: _week - 1, keepPage: false);
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _scheduleTick();
  }

  @override
  void didUpdateWidget(covariant WeekPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _clock?.cancel();
      _scheduleTick();
    }
  }

  void _scheduleTick() {
    if (!widget.active) return;
    final now = widget.now();
    final elapsed = Duration(
      seconds: now.second,
      milliseconds: now.millisecond,
    );
    _clock = Timer(const Duration(minutes: 1) - elapsed, () {
      setState(() {});
      _scheduleTick();
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _goTo(int week, {bool animate = false}) {
    if (week == _week || !_pages.hasClients) return;
    if (animate) {
      _pages.animateToPage(
        week - 1,
        duration: const Duration(milliseconds: 225),
        curve: Curves.easeOutCubic,
      );
    } else {
      _pages.jumpToPage(week - 1);
    }
  }

  Future<void> _pickWeek(TermSettings term, int? current) async {
    final week = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) =>
          _WeekPicker(weeks: term.weeks, selected: _week, current: current),
    );
    if (mounted && week != null) _goTo(week);
  }

  @override
  Widget build(BuildContext context) {
    final schedule = widget.session.data.schedule;
    final term = schedule.term;
    final today = widget.now();
    final current = term.teachingWeek(today);
    final first = term.dateFor(_week, DateTime.monday);
    final last = term.dateFor(_week, DateTime.sunday);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Card(
            shape: StadiumBorder(
              side: BorderSide(color: colors.outlineVariant),
            ),
            child: Row(
              children: [
                IconButton(
                  onPressed: _week > 1
                      ? () => _goTo(_week - 1, animate: true)
                      : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                  tooltip: '上一周',
                ),
                Expanded(
                  child: InkWell(
                    onTap: () => _pickWeek(term, current),
                    borderRadius: BorderRadius.circular(24),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  '第 $_week 周',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: tabularFigures,
                                  ),
                                ),
                              ),
                              if (current != null) ...[
                                const SizedBox(width: 6),
                                _WeekStatus(current: _week == current),
                              ],
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 18,
                              ),
                            ],
                          ),
                          Text(
                            '${first.month}月${first.day}日–${last.month}月${last.day}日',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontFeatures: tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _week < term.weeks
                      ? () => _goTo(_week + 1, animate: true)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                  tooltip: '下一周',
                ),
              ],
            ),
          ),
        ),
        if (_week != current && current != null)
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 4),
              child: TextButton.icon(
                onPressed: () => _goTo(current),
                icon: const Icon(Icons.today_outlined, size: 18),
                label: const Text('回到本周'),
              ),
            ),
          ),
        Expanded(
          child: PageView.builder(
            key: const ValueKey('schedule-week-pages'),
            controller: _pages,
            itemCount: term.weeks,
            onPageChanged: (page) => setState(() => _week = page + 1),
            itemBuilder: (context, page) => _WeekGrid(
              session: widget.session,
              schedule: schedule,
              week: page + 1,
              today: current == page + 1 ? today : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _WeekStatus extends StatelessWidget {
  const _WeekStatus({required this.current});
  final bool current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: current ? colors.primaryContainer : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: Text(
          current ? '本周' : '非本周',
          style: theme.textTheme.labelSmall?.copyWith(
            color: current
                ? colors.onPrimaryContainer
                : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _WeekPicker extends StatelessWidget {
  const _WeekPicker({
    required this.weeks,
    required this.selected,
    required this.current,
  });
  final int weeks;
  final int selected;
  final int? current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.62,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const SectionTitle('选择周次'),
                  if (current case final week?)
                    TextButton(
                      onPressed: () => Navigator.pop(context, week),
                      child: Text('回到第 $week 周'),
                    ),
                ],
              ),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    crossAxisSpacing: 6,
                    mainAxisSpacing: 6,
                    mainAxisExtent: 57,
                  ),
                  itemCount: weeks,
                  itemBuilder: (context, index) {
                    final week = index + 1;
                    final active = week == selected;
                    final isCurrent = week == current;
                    return Material(
                      color: active
                          ? colors.primary
                          : colors.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                        side: BorderSide(
                          color: isCurrent
                              ? colors.primary
                              : colors.outlineVariant,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: ValueKey('quick-week-$week'),
                        onTap: () => Navigator.pop(context, week),
                        child: Semantics(
                          selected: active,
                          button: true,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '第 $week 周',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: tabularFigures,
                                      color: active
                                          ? colors.onPrimary
                                          : colors.onSurface,
                                    ),
                                  ),
                                  if (isCurrent)
                                    Text(
                                      '本周',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: active
                                                ? colors.onPrimary
                                                : colors.onSurfaceVariant,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeekGrid extends StatelessWidget {
  const _WeekGrid({
    required this.session,
    required this.schedule,
    required this.week,
    required this.today,
  });

  final CampusSession session;
  final Schedule schedule;
  final int week;
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final term = schedule.term;
    final dayCount = term.showWeekends ? 7 : 5;
    final timeWidth = term.showWeekends ? 44.0 : 52.0;
    final courses = schedule.coursesFor(week);
    final colors = Theme.of(context).colorScheme;
    final gridLine = colors.outlineVariant.withValues(alpha: 0.65);
    final todayTint = colors.primary.withValues(alpha: 0.065);
    return Padding(
      padding: const EdgeInsets.fromLTRB(5, 0, 5, 4),
      child: Card(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final dayWidth = (constraints.maxWidth - timeWidth) / dayCount;
            return Column(
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: timeWidth,
                      child: _header(context, '节次', '时间', false),
                    ),
                    for (var day = 1; day <= dayCount; day++)
                      Expanded(
                        child: _header(
                          context,
                          weekdays[day - 1],
                          '${term.dateFor(week, day).day}日',
                          today?.weekday == day,
                        ),
                      ),
                  ],
                ),
                Expanded(
                  child: SingleChildScrollView(
                    key: PageStorageKey('week-slots-$week'),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: timeWidth,
                          child: Column(
                            children: [
                              for (final (index, slot) in term.slots.indexed)
                                _timeCell(context, index + 1, slot, gridLine),
                            ],
                          ),
                        ),
                        for (var day = 1; day <= dayCount; day++)
                          SizedBox(
                            width: dayWidth,
                            child: _dayGrid(
                              context,
                              day,
                              dayWidth,
                              courses
                                  .where((course) => course.day == day)
                                  .toList(),
                              gridLine,
                              today?.weekday == day
                                  ? todayTint
                                  : Colors.transparent,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context, String day, String date, bool isToday) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      height: 54,
      alignment: Alignment.center,
      color: isToday
          ? colors.primary.withValues(alpha: 0.065)
          : Colors.transparent,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              day,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            DecoratedBox(
              decoration: BoxDecoration(
                color: isToday ? colors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                child: Text(
                  date,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isToday ? colors.onPrimary : colors.onSurfaceVariant,
                    fontFeatures: tabularFigures,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timeCell(
    BuildContext context,
    int index,
    LessonSlot slot,
    Color line,
  ) {
    final styles = Theme.of(context).textTheme;
    return Container(
      height: _rowHeight,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: line, width: 0.5)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$index',
              style: styles.labelLarge?.copyWith(fontFeatures: tabularFigures),
            ),
            Text(
              clockLabel(slot.start),
              style: styles.labelSmall?.copyWith(fontFeatures: tabularFigures),
            ),
            Text(
              clockLabel(slot.end),
              style: styles.labelSmall?.copyWith(fontFeatures: tabularFigures),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dayGrid(
    BuildContext context,
    int day,
    double width,
    List<Course> courses,
    Color line,
    Color tint,
  ) {
    final slots = schedule.term.slots;
    final height = _rowHeight * slots.length;
    final time = today;
    final marker = time != null && time.weekday == day
        ? _minuteOffset(slots, time)
        : null;
    return ColoredBox(
      color: tint,
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Column(
              children: [
                for (var slot = 1; slot <= slots.length; slot++)
                  SizedBox(
                    height: _rowHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: line, width: 0.5),
                          left: BorderSide(color: line, width: 0.5),
                        ),
                      ),
                      child:
                          courses.any(
                            (course) =>
                                course.firstSlot <= slot &&
                                slot <= course.lastSlot,
                          )
                          ? const SizedBox.expand()
                          : Semantics(
                              key: ValueKey('slot-$day-$slot'),
                              button: true,
                              label: '${weekdays[day - 1]}第 $slot 节添加课程',
                              child: InkWell(
                                onTap: () => openCourseEditor(
                                  context,
                                  session,
                                  day: day,
                                  slot: slot,
                                  week: week,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                    ),
                  ),
              ],
            ),
            for (final block in _place(courses))
              Positioned(
                top: (block.course.firstSlot - 1) * _rowHeight + 2,
                height:
                    (block.course.lastSlot - block.course.firstSlot + 1) *
                        _rowHeight -
                    4,
                left: width / block.columns * block.column + 1,
                width:
                    width / block.columns - min(2.0, width / block.columns / 2),
                child: _courseTile(
                  context,
                  block.course,
                  width / block.columns,
                ),
              ),
            if (marker != null)
              Positioned(
                top: (marker - 4).clamp(0, height - 8),
                left: 1,
                right: 1,
                height: 8,
                child: IgnorePointer(
                  child: Semantics(
                    key: const ValueKey('current-time-indicator'),
                    label: '当前时间',
                    child: Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        Expanded(
                          child: ColoredBox(
                            color: Theme.of(context).colorScheme.primary,
                            child: const SizedBox(height: 1.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _courseTile(BuildContext context, Course course, double width) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final stripe = Color(course.color).withValues(alpha: 1);
    final tinted = Color.alphaBlend(
      stripe.withValues(
        alpha: theme.brightness == Brightness.dark ? 0.25 : 0.19,
      ),
      colors.surface,
    );
    return Tooltip(
      message: [
        course.title,
        course.room,
      ].where((text) => text.isNotEmpty).join(' · '),
      child: Material(
        color: tinted.withValues(
          alpha: CampusVisuals.of(context).courseOpacity,
        ),
        borderRadius: BorderRadius.circular(9),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openCourseEditor(
            context,
            session,
            day: course.day,
            slot: course.firstSlot,
            week: week,
            course: course,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: stripe, width: 3)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 5, 3, 3),
              child: Text.rich(
                TextSpan(
                  text: course.title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                  children: [
                    if (course.room.isNotEmpty)
                      TextSpan(
                        text: '\n@${course.room}',
                        style: const TextStyle(fontWeight: FontWeight.w400),
                      ),
                  ],
                ),
                maxLines: (course.lastSlot - course.firstSlot + 1) * 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: contrastInk(tinted),
                  fontSize: width < 45 ? 10 : 12,
                  height: 1.25,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

double? _minuteOffset(List<LessonSlot> slots, DateTime time) {
  final minute = time.hour * 60 + time.minute;
  if (minute < slots.first.start || minute > slots.last.end) return null;
  for (final (index, slot) in slots.indexed) {
    if (minute < slot.start) return index * _rowHeight;
    if (minute <= slot.end) {
      return (index + (minute - slot.start) / (slot.end - slot.start)) *
          _rowHeight;
    }
  }
  return null;
}

typedef _Block = ({Course course, int column, int columns});

Iterable<_Block> _place(List<Course> courses) sync* {
  var index = 0;
  while (index < courses.length) {
    final lanes = <int>[];
    final group = <({Course course, int column})>[];
    var groupEnd = courses[index].lastSlot;
    while (index < courses.length && courses[index].firstSlot <= groupEnd) {
      final course = courses[index++];
      groupEnd = max(groupEnd, course.lastSlot);
      final free = lanes.indexWhere((end) => end < course.firstSlot);
      final column = free == -1 ? lanes.length : free;
      if (free == -1) {
        lanes.add(course.lastSlot);
      } else {
        lanes[free] = course.lastSlot;
      }
      group.add((course: course, column: column));
    }
    for (final block in group) {
      yield (course: block.course, column: block.column, columns: lanes.length);
    }
  }
}

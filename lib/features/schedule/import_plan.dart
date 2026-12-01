import 'dart:convert';
import 'dart:math';

import 'import_term.dart';
import 'schedule.dart';
import 'universal_import.dart';

typedef ImportPlan = ({
  Schedule schedule,
  int count,
  int duplicates,
  int conflicts,
  List<String> changes,
  bool retainedEarlierMonday,
});

ImportPlan planScheduleImport(
  Schedule existing,
  ImportCandidate candidate, {
  required bool useSuggestion,
  bool replace = false,
}) {
  final current = existing.term;
  final suggestion = candidate.suggestedTerm;
  final adoptsSuggestion =
      suggestion != null && (useSuggestion || candidate.absoluteWeeks);
  final requested = adoptsSuggestion ? suggestion : current;
  final retainsCourses = !replace && existing.courses.isNotEmpty;
  var start = requested;
  if (retainsCourses && current.monday.isBefore(requested.monday)) {
    // Keep already saved appointments on their original calendar dates.
    final shift = current.monday.difference(requested.monday).inDays ~/ 7;
    if (existing.courses.any((course) => _firstMeeting(course) + shift < 1)) {
      start = current;
    }
  }
  final originalOffset = current.monday.difference(start.monday).inDays ~/ 7;
  final sourceOffset = requested.monday.difference(start.monday).inDays ~/ 7;
  final previous = replace
      ? <Course>[]
      : [for (final course in existing.courses) _move(course, originalOffset)];
  final signatures = previous.map(_signature).toSet();
  final additions = <Course>[];
  var duplicates = 0;
  for (final candidateCourse in candidate.courses) {
    final course = _move(candidateCourse, sourceOffset);
    if (signatures.add(_signature(course))) {
      additions.add(course);
    } else {
      duplicates++;
    }
  }
  var weeks = requested.weeks;
  var slots = requested.slots.length;
  for (final course in previous) {
    weeks = max(weeks, course.lastWeek);
    slots = max(slots, course.lastSlot);
  }
  if (weeks > 60) {
    throw const FormatException('现有课表与导入课表跨越超过 60 周，请使用现有学期配置或先备份现有课表');
  }
  final term = extendImportTerm(
    TermSettings(
      startDate: start.startDate,
      weeks: weeks,
      slots: extendLessonSlots(requested.slots, slots),
      showWeekends: requested.showWeekends,
    ),
    additions,
  );
  final entries = [...previous, ...additions];
  final result = Schedule(term, entries);
  final conflicts = additions
      .where(
        (item) =>
            entries.any((other) => other.id != item.id && item.overlaps(other)),
      )
      .length;
  final changes = [
    if (term.startDate != current.startDate)
      '开学日期 ${dateLabel(current.startDate)} → ${dateLabel(term.startDate)}',
    if (term.weeks != current.weeks) '学期总周数 ${current.weeks} → ${term.weeks}',
    if (term.slots.length != current.slots.length)
      '每日节次 ${current.slots.length} → ${term.slots.length}',
    if (term.slots
        .take(current.slots.length)
        .indexed
        .any(
          (item) =>
              item.$2.start != current.slots[item.$1].start ||
              item.$2.end != current.slots[item.$1].end,
        ))
      '更新已有节次的上下课时间',
    if (term.showWeekends != current.showWeekends)
      term.showWeekends ? '显示周末课程' : '隐藏周末列',
  ];
  return (
    schedule: result,
    count: additions.length,
    duplicates: duplicates,
    conflicts: conflicts,
    changes: changes,
    retainedEarlierMonday: requested.monday != start.monday,
  );
}

int _firstMeeting(Course course) =>
    course.firstWeek + (course.pattern.includes(course.firstWeek) ? 0 : 1);

int _lastMeeting(Course course) =>
    course.lastWeek - (course.pattern.includes(course.lastWeek) ? 0 : 1);

String _signature(Course course) {
  final first = _firstMeeting(course);
  final last = _lastMeeting(course);
  return jsonEncode([
    course.title,
    course.room,
    course.teacher,
    course.day,
    course.firstSlot,
    course.lastSlot,
    first,
    last,
    first == last ? 'all' : course.pattern.name,
  ]);
}

Course _move(Course course, int offset) {
  if (offset == 0) return course;
  final first = max(1, course.firstWeek + offset);
  final last = course.lastWeek + offset;
  if (last > 60) {
    throw const FormatException('现有课表与导入课表跨越超过 60 周，请使用现有学期配置或先备份现有课表');
  }
  final pattern = offset.isEven
      ? course.pattern
      : switch (course.pattern) {
          WeekPattern.all => WeekPattern.all,
          WeekPattern.odd => WeekPattern.even,
          WeekPattern.even => WeekPattern.odd,
        };
  return Course(
    id: course.id,
    title: course.title,
    room: course.room,
    teacher: course.teacher,
    day: course.day,
    firstSlot: course.firstSlot,
    lastSlot: course.lastSlot,
    firstWeek: first,
    lastWeek: last,
    pattern: pattern,
    color: course.color,
  );
}

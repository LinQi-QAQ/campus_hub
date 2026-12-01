import 'dart:math';

import 'schedule.dart';

typedef WeekRun = ({int first, int last, WeekPattern pattern});

/// Finds the minimum number of exact runs. The two bits record whether
/// the previous two teaching weeks were assigned to parity runs.
List<WeekRun> groupTeachingWeeks(Set<int> weeks) {
  if (weeks.isEmpty) return [];
  var paths = <int, ({int cost, List<bool?> decisions})>{
    0: (cost: 0, decisions: []),
  };
  final last = weeks.reduce(max);
  for (var week = 1; week <= last; week++) {
    final next = <int, ({int cost, List<bool?> decisions})>{};
    for (final MapEntry(key: bits, value: path) in paths.entries) {
      final choices = weeks.contains(week) ? [false, true] : [null];
      for (final parity in choices) {
        final key = ((bits << 1) & 2) | (parity == true ? 1 : 0);
        final continues = parity == true
            ? bits & 2 != 0
            : weeks.contains(week - 1) && bits & 1 == 0;
        final cost = path.cost + (parity == null || continues ? 0 : 1);
        if (cost < (next[key]?.cost ?? (last + 1))) {
          next[key] = (cost: cost, decisions: [...path.decisions, parity]);
        }
      }
    }
    paths = next;
  }
  final path = paths.values.reduce((a, b) => a.cost <= b.cost ? a : b);
  final result = <WeekRun>[];
  final assigned = <int>{};
  for (var week = 1; week <= last; week++) {
    final parity = path.decisions[week - 1];
    if (parity == null || !assigned.add(week)) continue;
    final step = parity ? 2 : 1;
    var end = week;
    while (end + step <= last && path.decisions[end + step - 1] == parity) {
      end += step;
      assigned.add(end);
    }
    result.add((
      first: week,
      last: end,
      pattern: !parity || week == end
          ? WeekPattern.all
          : (week.isOdd ? WeekPattern.odd : WeekPattern.even),
    ));
  }
  return result;
}

bool lessonSlotsEqual(List<LessonSlot> a, List<LessonSlot> b) =>
    a.length == b.length &&
    a.indexed.every(
      (item) =>
          item.$2.start == b[item.$1].start && item.$2.end == b[item.$1].end,
    );

bool termEquals(TermSettings a, TermSettings b) =>
    a.startDate == b.startDate &&
    a.monday == b.monday &&
    a.weeks == b.weeks &&
    a.showWeekends == b.showWeekends &&
    lessonSlotsEqual(a.slots, b.slots);

TermSettings extendImportTerm(TermSettings term, Iterable<Course> courses) {
  var slotCount = term.slots.length;
  var weeks = term.weeks;
  var showWeekends = term.showWeekends;
  for (final course in courses) {
    slotCount = max(slotCount, course.lastSlot);
    weeks = max(weeks, course.lastWeek);
    showWeekends |= course.day >= DateTime.saturday;
  }
  return TermSettings(
    startDate: term.startDate,
    weeks: weeks,
    slots: extendLessonSlots(term.slots, slotCount),
    showWeekends: showWeekends,
  );
}

List<LessonSlot> extendLessonSlots(List<LessonSlot> base, int count) {
  if (count <= base.length) return base;
  if (count > 32) throw const FormatException('每天最多支持 32 节');
  final last = base.last;
  final typicalLength = last.end - last.start;
  final slots = base.toList();
  // Reserve at least one minute per new period if the existing timetable
  // already ends very close to midnight.
  while (slots.isNotEmpty && 1439 - slots.last.end < count - slots.length) {
    slots.removeLast();
  }
  var end = slots.isEmpty ? last.start : slots.last.end;
  if (1439 - end < count - slots.length) end = 1439 - count;
  final remaining = count - slots.length;
  final budget = (1439 - end) ~/ remaining;
  final gap = min(10, max(0, budget - typicalLength));
  final length = min(typicalLength, budget - gap);
  while (slots.length < count) {
    final start = end + gap;
    end = start + length;
    slots.add(LessonSlot(start, end));
  }
  return slots;
}

typedef LessonTimeRange = ({int start, int end});
typedef SlotRange = ({int first, int last});

List<LessonSlot> extendSlotsForTimes(
  List<LessonSlot> base,
  Iterable<LessonTimeRange> times,
) {
  final slots = base.toList();
  final afterLast =
      times
          .where(
            (time) =>
                time.start >= base.last.end &&
                time.end > time.start &&
                time.end < 1440,
          )
          .toSet()
          .toList()
        ..sort((a, b) => a.start.compareTo(b.start));
  for (final time in afterLast) {
    if (slots.length == 32) break;
    final start = max(time.start, slots.last.end);
    if (time.end > start && (start == time.start || time.end - start >= 10)) {
      slots.add(LessonSlot(start, time.end));
    }
  }
  return slots;
}

SlotRange? slotsForTime(
  List<LessonSlot> slots,
  LessonTimeRange time, {
  bool nearest = false,
}) {
  int? first;
  int? last;
  int? closest;
  var minGap = 61;
  for (final (index, slot) in slots.indexed) {
    if (slot.start < time.end && slot.end > time.start) {
      first ??= index + 1;
      last = index + 1;
    } else if (nearest) {
      final gap = max(slot.start - time.end, time.start - slot.end);
      if (gap < minGap) {
        minGap = gap;
        closest = index + 1;
      }
    }
  }
  if (first != null) return (first: first, last: last!);
  return closest == null ? null : (first: closest, last: closest);
}

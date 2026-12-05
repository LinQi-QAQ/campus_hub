import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'import_term.dart';
import 'schedule.dart';
import 'schedule_exchange.dart';

typedef _CourseKey = ({
  String title,
  String room,
  String teacher,
  int day,
  int firstSlot,
  int lastSlot,
});

final _icalDate = RegExp(
  r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?$',
  caseSensitive: false,
);
final _icalDuration = RegExp(r'^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$');
final _wakeUpSlot = RegExp(r'^第\s*\d+\s*[-–至]\s*\d+\s*节$');
const _icalDays = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
final tz.Location _campusZone = (() {
  tz_data.initializeTimeZones();
  return tz.getLocation('Asia/Shanghai');
})();

typedef IcalImportResult = ({
  List<Course> courses,
  TermSettings? term,
  int skipped,
  List<String> reasons,
});

List<Course> importIcal(String input, TermSettings term) =>
    _importCalendar(input, term, compatible: false).courses;

IcalImportResult importIcalCompatible(String input, TermSettings term) =>
    _importCalendar(input, term, compatible: true);

List<_IcalEvent> _calendarEvents(String input) {
  final lines = withoutBom(input)
      .replaceAll(RegExp(r'\r?\n[ \t]'), '')
      .split(RegExp(r'\r\n|\n|\r'));
  if (!lines.any((line) => line.trim().toUpperCase() == 'BEGIN:VCALENDAR')) {
    throw const FormatException('该文件不是有效的 .ics 日历');
  }
  return _events(lines);
}

typedef CalendarDisplayEvent = ({
  String title,
  DateTime start,
  DateTime? end,
  bool allDay,
  String location,
  String description,
});

/// Reads individual VEVENTs in campus time, without applying timetable recurrence.
List<CalendarDisplayEvent> readCalendarDisplayEvents(String input) {
  final result = <CalendarDisplayEvent>[];
  for (final event in _calendarEvents(input)) {
    final start = event.first('DTSTART');
    final title = event.first('SUMMARY')?.text ?? '';
    if (start == null ||
        title.isEmpty ||
        event.first('STATUS')?.text.toUpperCase() == 'CANCELLED') {
      continue;
    }
    try {
      final originalStart = start.date(_campusZone);
      final startTime = tz.TZDateTime.from(originalStart, _campusZone);
      final end = event.first('DTEND');
      result.add((
        title: title,
        start: startTime,
        end: end == null
            ? null
            : tz.TZDateTime.from(end.date(originalStart.location), _campusZone),
        allDay: _icalDate.firstMatch(start.value)?.group(4) == null,
        location: event.first('LOCATION')?.text ?? '',
        description: event.first('DESCRIPTION')?.text ?? '',
      ));
    } on FormatException {
      continue;
    }
  }
  return result;
}

IcalImportResult _importCalendar(
  String input,
  TermSettings term, {
  required bool compatible,
}) {
  final events = _calendarEvents(input);
  final replacements = <String, Set<int>>{};
  var skipped = 0;
  final reasons = <String>[];
  void invalid(String title, FormatException error) {
    final message = '「$title」：${error.message}';
    if (!compatible) throw FormatException(message);
    skipped++;
    if (reasons.length < 5) reasons.add(message);
  }

  for (final event in events) {
    final uid = event.first('UID')?.value;
    final original = event.first('RECURRENCE-ID');
    if (uid != null && original != null) {
      try {
        (replacements[uid] ??= {}).add(
          original.date(_campusZone).millisecondsSinceEpoch,
        );
      } on FormatException catch (error) {
        invalid(event.first('SUMMARY')?.text ?? '改期事件', error);
      }
    }
  }

  final sources = <_CalendarSource>[];
  for (final event in events) {
    if (event.first('STATUS')?.value.toUpperCase() == 'CANCELLED') continue;
    final title = event.first('SUMMARY')?.text ?? '';
    final beginning = event.first('DTSTART');
    if (beginning == null || beginning.value.length == 8) continue;
    try {
      if (title.isEmpty) throw const FormatException('缺少课程名称（SUMMARY）');
      final description = event.first('DESCRIPTION')?.unescaped.split('\n');
      final wakeUp =
          description != null &&
          description.length >= 3 &&
          _wakeUpSlot.hasMatch(description.first.trim());
      final start = beginning.date(_campusZone);
      final end = event.first('DTEND')?.date(start.location);
      final duration =
          end?.difference(start) ?? _duration(event.first('DURATION')?.value);
      if (duration <= Duration.zero) {
        throw const FormatException('结束时间必须晚于开始时间');
      }
      sources.add((
        title: title,
        room: wakeUp
            ? description[1].trim()
            : event.first('LOCATION')?.text ?? '',
        teacher:
            event.first('X-TEACHER')?.text ??
            (wakeUp ? description[2].trim() : ''),
        start: start,
        duration: duration,
        repeat: event.first('RRULE')?.value,
        exclusions: {
          if (event.first('RECURRENCE-ID') == null)
            ...?replacements[event.first('UID')?.value],
          for (final date in event.all('EXDATE'))
            for (final item in date.values)
              item.date(start.location).millisecondsSinceEpoch,
        },
        extra: [
          for (final date in event.all('RDATE'))
            for (final item in date.values) item.date(start.location),
        ],
      ));
    } on FormatException catch (error) {
      invalid(title.isEmpty ? '日历事件' : title, error);
    }
  }

  Iterable<_DatedLesson> occurrences(
    DateTime startDate,
    int weeks, {
    bool extend = false,
  }) sync* {
    final monday = mondayOf(startDate);
    final horizon = monday.add(Duration(days: (extend ? 60 : weeks) * 7 - 1));
    final normalEnd = monday.add(Duration(days: weeks * 7 - 1));
    for (final source in sources) {
      final rule = source.repeat;
      final bounded =
          rule != null &&
          RegExp(
            r'(?:^|;)\s*(COUNT|UNTIL)=',
            caseSensitive: false,
          ).hasMatch(rule);
      final lastDay = bounded ? horizon : normalEnd;
      try {
        final dates = [
          if (rule == null)
            source.start
          else
            ..._occurrences(source.start, rule, lastDay),
          ...source.extra,
        ];
        for (final date in dates) {
          if (source.exclusions.contains(date.millisecondsSinceEpoch)) continue;
          final local = tz.TZDateTime.from(date, _campusZone);
          final day = civilDate(local);
          if (day.isBefore(startDate) || day.isAfter(horizon)) continue;
          final week = day.difference(monday).inDays;
          final finish = local.add(source.duration);
          if (civilDate(local) != civilDate(finish)) {
            throw const FormatException('跨天事件无法映射为节次');
          }
          yield (
            title: source.title,
            room: source.room,
            teacher: source.teacher,
            date: local,
            week: week ~/ 7 + 1,
            time: (
              start: local.hour * 60 + local.minute,
              end:
                  finish.hour * 60 +
                  finish.minute +
                  (finish.second == 0 ? 0 : 1),
            ),
          );
        }
      } on FormatException catch (error) {
        invalid(source.title, error);
      }
    }
  }

  var startDate = term.startDate;
  final sourceSkipped = skipped;
  final sourceReasons = reasons.toList();
  var lessons = occurrences(startDate, term.weeks, extend: compatible).toList();
  if (compatible &&
      !lessons.any((lesson) => lesson.week <= term.weeks) &&
      sources.isNotEmpty) {
    final earliest = sources
        .expand((source) => [source.start, ...source.extra])
        .map((date) => tz.TZDateTime.from(date, _campusZone))
        .reduce((first, second) => first.isBefore(second) ? first : second);
    final inferred = mondayOf(earliest);
    if (inferred != term.monday) {
      // This replaces the probe, including its parsing warnings.
      final priorReasons = reasons.toList();
      final priorSkipped = skipped;
      skipped = sourceSkipped;
      reasons
        ..clear()
        ..addAll(sourceReasons);
      final inferredLessons = occurrences(
        inferred,
        term.weeks,
        extend: true,
      ).toList();
      if (inferredLessons.isNotEmpty) {
        startDate = inferred;
        lessons = inferredLessons;
      } else {
        skipped = priorSkipped;
        reasons
          ..clear()
          ..addAll(priorReasons);
      }
    }
  }
  final slots = compatible
      ? extendSlotsForTimes(term.slots, lessons.map((lesson) => lesson.time))
      : term.slots;
  final groups = <_CourseKey, Set<int>>{};
  final missingTimes = <({String title, LessonTimeRange time})>{};
  for (final lesson in lessons) {
    final range = slotsForTime(slots, lesson.time, nearest: compatible);
    if (range == null) {
      if (missingTimes.add((title: lesson.title, time: lesson.time))) {
        invalid(
          lesson.title,
          FormatException(
            '${dateLabel(lesson.date)} ${clockLabel(lesson.time.start)} 与任何节次均无重叠，请先检查作息设置',
          ),
        );
      }
      continue;
    }
    final key = (
      title: lesson.title,
      room: lesson.room,
      teacher: lesson.teacher,
      day: lesson.date.weekday,
      firstSlot: range.first,
      lastSlot: range.last,
    );
    (groups[key] ??= {}).add(lesson.week);
  }
  final colors = <String, int>{};
  final courses = [
    for (final entry in groups.entries)
      for (final run in groupTeachingWeeks(entry.value))
        Course(
          title: entry.key.title,
          room: entry.key.room,
          teacher: entry.key.teacher,
          day: entry.key.day,
          firstSlot: entry.key.firstSlot,
          lastSlot: entry.key.lastSlot,
          firstWeek: run.first,
          lastWeek: run.last,
          pattern: run.pattern,
          color: colors.putIfAbsent(
            entry.key.title,
            () => courseColors[colors.length % courseColors.length],
          ),
        ),
  ];
  final adapted = compatible
      ? extendImportTerm(
          TermSettings(
            startDate: startDate,
            weeks: term.weeks,
            slots: slots,
            showWeekends: term.showWeekends,
          ),
          courses,
        )
      : null;
  return (
    courses: courses,
    term: adapted == null || termEquals(term, adapted) ? null : adapted,
    skipped: skipped,
    reasons: reasons,
  );
}

typedef _CalendarSource = ({
  String title,
  String room,
  String teacher,
  tz.TZDateTime start,
  Duration duration,
  String? repeat,
  Set<int> exclusions,
  List<tz.TZDateTime> extra,
});

typedef _DatedLesson = ({
  String title,
  String room,
  String teacher,
  tz.TZDateTime date,
  int week,
  LessonTimeRange time,
});

Iterable<tz.TZDateTime> _occurrences(
  tz.TZDateTime start,
  String rule,
  DateTime lastDay,
) sync* {
  final parts = <String, String>{};
  final fields = rule
      .toUpperCase()
      .split(';')
      .map((part) => part.trim())
      .toList();
  while (fields.isNotEmpty && fields.last.isEmpty) {
    fields.removeLast();
  }
  for (final part in fields) {
    final pair = part.split('=').map((value) => value.trim()).toList();
    if (pair.length != 2 || parts.containsKey(pair.first)) {
      throw const FormatException('RRULE 格式有误');
    }
    parts[pair.first] = pair.last;
  }
  const supported = {'FREQ', 'INTERVAL', 'WKST', 'BYDAY', 'COUNT', 'UNTIL'};
  final frequency = parts['FREQ'];
  if (!const ['WEEKLY', 'DAILY'].contains(frequency) ||
      !parts.keys.every(supported.contains)) {
    throw const FormatException('目前支持按周或按天重复及 BYDAY、COUNT、UNTIL');
  }
  final interval = int.tryParse(parts['INTERVAL'] ?? '1') ?? 0;
  final count = parts.containsKey('COUNT')
      ? (int.tryParse(parts['COUNT']!) ?? 0)
      : null;
  final endText = parts['UNTIL'];
  final until = endText == null
      ? null
      : _IcalProperty(endText, null).date(start.location);
  final weekStart = _icalDays.indexOf(parts['WKST'] ?? 'MO') + 1;
  final days = parts['BYDAY']
      ?.split(',')
      .map((value) => _icalDays.indexOf(value) + 1)
      .toSet();
  if (interval < 1 ||
      (count != null && count < 1) ||
      weekStart < 1 ||
      days?.contains(0) == true) {
    throw const FormatException('RRULE 的重复间隔、次数或星期有误');
  }
  final startDate = civilDate(start);
  final startOffset = (start.weekday - weekStart + 7) % 7;
  final limit = lastDay.add(const Duration(days: 1));
  var emitted = 0;
  for (
    var day = startDate;
    !day.isAfter(limit);
    day = day.add(const Duration(days: 1))
  ) {
    final candidate = tz.TZDateTime(
      start.location,
      day.year,
      day.month,
      day.day,
      start.hour,
      start.minute,
      start.second,
    );
    if (until != null &&
        (endText!.length == 8
            ? civilDate(candidate).isAfter(civilDate(until))
            : candidate.isAfter(until))) {
      break;
    }
    final sinceStart = day.difference(startDate).inDays;
    final window = frequency == 'WEEKLY'
        ? (sinceStart + startOffset) ~/ 7
        : sinceStart;
    final matchesDay =
        days?.contains(day.weekday) ??
        (frequency == 'DAILY' || day.weekday == start.weekday);
    if (sinceStart != 0 && (window % interval != 0 || !matchesDay)) continue;
    yield candidate;
    if (++emitted == count) break;
  }
}

Duration _duration(String? text) {
  final match = text == null ? null : _icalDuration.firstMatch(text);
  if (match == null) throw const FormatException('缺少有效的 DTEND 或 DURATION');
  return Duration(
    hours: int.parse(match[1] ?? '0'),
    minutes: int.parse(match[2] ?? '0'),
    seconds: int.parse(match[3] ?? '0'),
  );
}

class _IcalProperty {
  _IcalProperty(this.value, this.zone);

  final String value;
  final String? zone;

  String get text => unescaped.trim();

  String get unescaped =>
      value.replaceAllMapped(RegExp(r'\\([nN,;\\])'), (match) {
        final escaped = match[1]!;
        return escaped.toLowerCase() == 'n' ? '\n' : escaped;
      });

  Iterable<_IcalProperty> get values =>
      value.split(',').map((part) => _IcalProperty(part, zone));

  tz.TZDateTime date(tz.Location fallback) {
    final parsed = _icalDate.firstMatch(value);
    if (parsed == null) throw FormatException('无法识别日期时间 $value');
    final year = int.parse(parsed[1]!);
    final month = int.parse(parsed[2]!);
    final day = int.parse(parsed[3]!);
    final hour = int.parse(parsed[4] ?? '0');
    final minute = int.parse(parsed[5] ?? '0');
    final second = int.parse(parsed[6] ?? '0');
    final validated = DateTime.utc(year, month, day, hour, minute, second);
    if (validated.year != year ||
        validated.month != month ||
        validated.day != day ||
        validated.hour != hour ||
        validated.minute != minute ||
        validated.second != second) {
      throw FormatException('日期时间 $value 超出范围');
    }
    tz.Location location;
    try {
      location = switch (zone?.trim().toUpperCase()) {
        _ when parsed[7] != null => tz.UTC,
        null => fallback,
        'ASIA/BEIJING' || 'PRC' || 'CHINA STANDARD TIME' => _campusZone,
        final id when RegExp(r'^(GMT|UTC)\+0?8(?::?00)?$').hasMatch(id) =>
          _campusZone,
        _ => tz.getLocation(zone!.trim()),
      };
    } on tz.LocationNotFoundException {
      throw FormatException('无法识别时区 $zone');
    }
    return tz.TZDateTime(location, year, month, day, hour, minute, second);
  }
}

class _IcalEvent {
  final _fields = <String, List<_IcalProperty>>{};

  Iterable<_IcalProperty> all(String key) => _fields[key] ?? const [];
  _IcalProperty? first(String key) => _fields[key]?.firstOrNull;

  void addLine(String line) {
    final separator = RegExp(r'^(?:[^:"]|"[^"]*")*:').firstMatch(line);
    if (separator == null) return;
    var colon = separator.end - 1;
    if (RegExp(
          r'TZID=(?:GMT|UTC)[+-]\d{1,2}$',
          caseSensitive: false,
        ).hasMatch(line.substring(0, colon)) &&
        RegExp(r'^:\d{2}(?=[:;])').hasMatch(line.substring(colon))) {
      final next = line.indexOf(':', colon + 1);
      if (next != -1) colon = next;
    }
    final properties = line.substring(0, colon).split(';');
    final key = properties.first.toUpperCase();
    String? zone;
    for (final parameter in properties.skip(1)) {
      if (parameter.toUpperCase().startsWith('TZID=')) {
        zone = parameter.substring(5).replaceAll('"', '');
      }
    }
    (_fields[key] ??= []).add(_IcalProperty(line.substring(colon + 1), zone));
  }
}

List<_IcalEvent> _events(List<String> lines) {
  final events = <_IcalEvent>[];
  _IcalEvent? event;
  var nested = 0;
  for (final line in lines) {
    final header = line.toUpperCase();
    if (header == 'BEGIN:VEVENT') {
      if (event != null) throw const FormatException('VEVENT 区块未结束');
      event = _IcalEvent();
    } else if (header == 'END:VEVENT' && event != null) {
      events.add(event);
      event = null;
      nested = 0;
    } else if (event != null) {
      if (header.startsWith('BEGIN:')) {
        nested++;
      } else if (header.startsWith('END:') && nested > 0) {
        nested--;
      } else if (nested == 0) {
        event.addLine(line);
      }
    }
  }
  if (event != null) throw const FormatException('VEVENT 区块未结束');
  return events;
}

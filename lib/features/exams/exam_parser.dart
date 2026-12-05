import 'dart:convert';

import '../schedule/ical_import.dart';
import '../schedule/schedule.dart' show civilDate;
import 'exam_models.dart';

const _maxText = 120000;
const _maxPayload = 1600000;
const _titles = {'课程名称', '考试科目', '科目', '课程', '名称', 'course'};
const _times = {
  '考试时间',
  '考试日期',
  '时间',
  '日期',
  '开考时间',
  '结束时间',
  '开始时间',
  'date',
  'time',
};
const _locations = {'考试地点', '考场', '教室', '地点', '考场名称', '校区', 'location', 'room'};
const _seats = {'座位号', '座号', '座位', 'seat'};
const _notes = {'考试方式', '考试形式', '考试类型', '备注', 'description'};
final _unavailable = RegExp(r'未安排|待定|暂无数据|未发布|^[-—/]+$');
final _examCue = RegExp(r'考试|考场|座号|座位|[Ee]xam|[Ss]eat');
final _date = RegExp(
  r'(?<!\d)(?:(\d{4})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})(?:日|号)?|(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]?)(?!\d)',
);
final _clock = RegExp(r'(?<![\d:])(\d{1,2}):([0-5]\d)(?![\d:])');
final _columnSpace = RegExp(r' {2,}');
final _timeCell = RegExp(r'^\d{1,2}:\d{2}(?:\s*[-–—~至]\s*\d{1,2}:\d{2})?$');
final _noticeField = RegExp(
  r'^(?:日期|时间|地点|校区|考场|座位|座号|备注|考试时间|考试日期|考试方式|考试地点|考试形式|考试类型)',
);
final _labelBoundary = RegExp(
  r'[，,;；。\n]|(?:考试地点|考场名称|教室|考场|地点|校区|座位号|座号|座位|备注|考试方式|考试形式|考试类型|考试时间|考试日期|日期|时间|考试科目|课程名称|科目|课程)(?:[ \t]*:|[ \t]+)',
);

String _normalize(String text) => text
    .replaceAllMapped(
      RegExp(r'[！-～]'),
      (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 65248),
    )
    .replaceAll('\u3000', ' ')
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n');

String _bounded(String value, int limit) =>
    String.fromCharCodes(value.trim().runes.take(limit));

typedef _Timing = ({DateTime date, int? start, int? end});

DateTime? _validDate(int year, int month, int day) {
  final value = DateTime(year, month, day);
  return value.year == year && value.month == month && value.day == day
      ? value
      : null;
}

_Timing? _timing(String value, DateTime now) {
  final normalized = _normalize(value);
  final match = _date.firstMatch(normalized);
  if (match == null) return null;
  final specified = match[1];
  final month = int.parse(match[2] ?? match[4]!);
  final day = int.parse(match[3] ?? match[5]!);
  DateTime? date;
  if (specified != null) {
    date = _validDate(int.parse(specified), month, day);
  } else {
    for (var year = now.year; year <= now.year + 8; year++) {
      final candidate = _validDate(year, month, day);
      if (candidate != null && !civilDate(candidate).isBefore(civilDate(now))) {
        date = candidate;
        break;
      }
    }
  }
  if (date == null) return null;
  final clocks = _clock.allMatches(normalized).take(2).map((clock) {
    return int.parse(clock[1]!) * 60 + int.parse(clock[2]!);
  }).toList();
  final start = clocks.firstOrNull;
  final end = clocks.length == 2 ? clocks.last : null;
  if (start != null &&
      (start >= 1440 || (end != null && (end > 1440 || end <= start)))) {
    return null;
  }
  return (date: date, start: start, end: end);
}

CountdownEntry? _entry(
  String title,
  _Timing? time,
  DateTime now,
  CountdownSource source, {
  String location = '',
  String seat = '',
  String note = '',
}) {
  final name = _bounded(title.replaceFirst(RegExp(r'^[\s:、，,·-]+'), ''), 80);
  if (time == null ||
      name.isEmpty ||
      _unavailable.hasMatch(name) ||
      _titles.contains(name.toLowerCase()) ||
      RegExp(r'^(考试)?(?:通知|安排|信息|详情|名单|查询|表)$').hasMatch(name)) {
    return null;
  }
  return CountdownEntry(
    title: name,
    date: time.date,
    startMinute: time.start,
    endMinute: time.end,
    location: _bounded(location, 80),
    seat: _bounded(seat, 24),
    note: _bounded(note, 120),
    source: source,
    updatedAt: now,
  );
}

String _join(Iterable<String> fields, [String separator = ' · ']) {
  final result = <String>[];
  for (final field in fields) {
    if (field.isEmpty ||
        _unavailable.hasMatch(field) ||
        result.any((item) => item.contains(field))) {
      continue;
    }
    result.removeWhere(field.contains);
    result.add(field);
  }
  return result.join(separator);
}

String _header(String value) =>
    _normalize(value).replaceAll(RegExp(r'[\s:]+'), '').toLowerCase();

List<CountdownEntry> _table(
  List<String> headers,
  Iterable<List<String>> rows,
  DateTime now,
  CountdownSource source,
  String context,
) {
  final normalized = headers.map(_header).toList();
  final subject = normalized.indexWhere(_titles.contains);
  if (subject < 0 || !normalized.any(_times.contains)) return [];
  final hasExamColumns = normalized.any(_examCue.hasMatch);
  if (source == CountdownSource.portal &&
      !hasExamColumns &&
      !_examCue.hasMatch(context)) {
    return [];
  }
  if (!hasExamColumns && normalized.any(RegExp(r'成绩|学分|绩点|学时').hasMatch)) {
    return [];
  }
  return [
    for (final row in rows.take(250))
      ?_tableRow(normalized, row, subject, now, source),
  ];
}

CountdownEntry? _tableRow(
  List<String> headers,
  List<String> row,
  int subject,
  DateTime now,
  CountdownSource source,
) {
  if (row.length != headers.length) return null;
  String values(Set<String> keys, [String separator = ' · ']) => _join([
    for (final (index, header) in headers.indexed)
      if (keys.contains(header)) row[index].trim(),
  ], separator);
  if (headers.indexed.any(
    (pair) => _times.contains(pair.$2) && _unavailable.hasMatch(row[pair.$1]),
  )) {
    return null;
  }
  final timeText = values(_times, ' ');
  if (_unavailable.hasMatch(row[subject]) || _unavailable.hasMatch(timeText)) {
    return null;
  }
  return _entry(
    row[subject],
    _timing(timeText, now),
    now,
    source,
    location: values(_locations),
    seat: values(_seats),
    note: values(_notes),
  );
}

List<String> _row(Object? value) => value is List
    ? value
          .take(32)
          .map((cell) => cell is String ? _bounded(cell, 300) : '')
          .toList()
    : const [];

List<CountdownEntry> parseExamPortalPayload(
  Object? raw, {
  required DateTime now,
}) {
  var decoded = raw;
  try {
    for (var depth = 0; depth < 2 && decoded is String; depth++) {
      if (decoded.length > _maxPayload) return [];
      decoded = jsonDecode(decoded);
    }
  } on FormatException {
    return [];
  }
  if (decoded is! Map) return [];
  final results = _parseDocument(decoded, now);
  if (decoded['frames'] case final List frames) {
    for (final frame in frames.take(8).whereType<Map>()) {
      results.addAll(_parseDocument(frame, now));
    }
  }
  return _dedup(results, now);
}

List<CountdownEntry> _parseDocument(Map<dynamic, dynamic> doc, DateTime now) {
  final results = <CountdownEntry>[];
  final context = doc['context'] is String
      ? _bounded(doc['context'] as String, 120)
      : '';
  if (doc['tables'] case final List tables) {
    for (final table in tables.take(30).whereType<Map>()) {
      final rows = table['rows'];
      if (rows is! List) continue;
      final caption = table['caption'];
      results.addAll(
        _table(
          _row(table['headers']),
          rows.take(250).map(_row),
          now,
          CountdownSource.portal,
          '$context ${caption is String ? _bounded(caption, 120) : ''}',
        ),
      );
    }
  }
  if (doc['text'] case final String text when results.isEmpty) {
    if (_examCue.hasMatch(context) || _examCue.hasMatch(text)) {
      results.addAll(_parseText(text, now, CountdownSource.portal));
    }
  }
  return results;
}

List<CountdownEntry> parseExamsFromText(String text, {required DateTime now}) =>
    _dedup(_parseText(text, now, CountdownSource.text), now);

List<CountdownEntry> _parseText(
  String text,
  DateTime now,
  CountdownSource source,
) {
  final normalized = _normalize(_bounded(text, _maxText));
  final context = _bounded(normalized, 240);
  final lines = normalized.split('\n');
  final results = <CountdownEntry>[];
  var headers = <String>[];
  final used = <int>{};
  for (final (index, line) in lines.indexed) {
    final cells = line.contains('\t')
        ? line.split('\t').map((cell) => cell.trim()).toList()
        : line.trim().split(_columnSpace);
    final columns = cells.map(_header);
    if (columns.any(_titles.contains) && columns.any(_times.contains)) {
      headers = cells;
      used.add(index);
    } else if (headers.isNotEmpty && cells.length == headers.length) {
      results.addAll(_table(headers, [cells], now, source, context));
      used.add(index);
    } else {
      headers = [];
      if (source == CountdownSource.text) {
        final entry = _unheadedRow(cells, now);
        if (entry != null) {
          results.add(entry);
          used.add(index);
        }
      }
    }
  }
  final block = <String>[];
  void flush() {
    if (block.isEmpty) return;
    final candidate = _notice(block, now, source);
    if (candidate != null) results.add(candidate);
    block.clear();
  }

  final subjectLabel = RegExp(r'^(?:考试科目|课程名称|科目|课程|名称)(?:[ \t]*:|[ \t]+)');
  var hasDate = false;
  for (final (index, raw) in lines.indexed) {
    final line = raw.trim();
    final containsDate = _date.hasMatch(line);
    final heading =
        !containsDate &&
        line.length <= 80 &&
        !_noticeField.hasMatch(line) &&
        !_clock.hasMatch(line) &&
        index + 1 < lines.length &&
        _date.hasMatch(lines[index + 1]);
    if (used.contains(index) ||
        line.isEmpty ||
        (hasDate && (containsDate || heading || subjectLabel.hasMatch(line)))) {
      flush();
      hasDate = false;
    }
    if (!used.contains(index) && line.isNotEmpty) {
      block.add(line);
      hasDate |= containsDate;
    }
  }
  flush();
  return results;
}

CountdownEntry? _unheadedRow(List<String> cells, DateTime now) {
  if (cells.length < 3 || cells.length > 6 || !_date.hasMatch(cells[1])) {
    return null;
  }
  final timing = [cells[1]];
  var index = 2;
  while (index < cells.length && _timeCell.hasMatch(cells[index])) {
    timing.add(cells[index++]);
  }
  final extra = cells.skip(index).toList();
  if (extra.length > 3) return null;
  return _entry(
    cells.first,
    _timing(timing.join(' '), now),
    now,
    CountdownSource.text,
    location: extra.firstOrNull ?? '',
    seat: extra.elementAtOrNull(1) ?? '',
    note: extra.elementAtOrNull(2) ?? '',
  );
}

CountdownEntry? _notice(
  List<String> lines,
  DateTime now,
  CountdownSource source,
) {
  final block = lines.join('\n');
  final date = _date.firstMatch(block);
  if (date == null || _unavailable.hasMatch(block)) return null;
  final labeled = _labeled(block, r'考试科目|课程名称|科目|课程|名称');
  final quoted = RegExp(r'《([^》]+)》|【([^】]+)】').firstMatch(block);
  final before = block.substring(0, date.start).trimRight();
  final prefix = before
      .replaceFirst(RegExp(r'(?:考试时间|考试日期|日期|时间|考试安排|考试)\s*:?\s*$'), '')
      .trimRight();
  final above = prefix.split('\n').lastOrNull?.trim() ?? '';
  final after = block
      .substring(date.end)
      .split('\n')
      .first
      .replaceFirst(RegExp(r'^[\s(（]+(?:第[^)）]*[)）])?'), '')
      .replaceFirst(
        RegExp(r'^\s*\d{1,2}:\d{2}(?:\s*[-–—~～至]\s*\d{1,2}:\d{2})?[)）]?\s*'),
        '',
      );
  final trailingTitle = after.split(_labelBoundary).first.trim();
  final title = labeled.isNotEmpty
      ? labeled
      : quoted != null
      ? quoted[1] ?? quoted[2]!
      : above.isNotEmpty
      ? above
      : trailingTitle;
  return _entry(
    title,
    _timing(block, now),
    now,
    source,
    location: _labeled(block, r'考试地点|考场名称|考场|教室|地点|校区'),
    seat: _labeled(block, r'座位号|座号|座位'),
    note: _labeled(block, r'备注|考试方式|考试形式|考试类型'),
  );
}

String _labeled(String block, String labels) {
  final pattern = RegExp(
    '(?:^|[\\s，,;；。])(?:$labels)(?:[ \\t]*[:：][ \\t]*|[ \\t]+)([^\\n]+)',
    multiLine: true,
  );
  final value = pattern.firstMatch(block)?[1] ?? '';
  return value.split(_labelBoundary).first.trim();
}

List<CountdownEntry> parseExamsFromIcs(String input, {required DateTime now}) {
  final entries = <CountdownEntry>[];
  for (final event in readCalendarDisplayEvents(input)) {
    final start = event.start;
    final date = DateTime(start.year, start.month, start.day);
    final end = event.end;
    int? endMinute;
    if (!event.allDay && end != null && end.isAfter(start)) {
      final dayDelta = civilDate(end).difference(civilDate(start)).inDays;
      final minute = end.hour * 60 + end.minute;
      if (dayDelta == 0 && minute > start.hour * 60 + start.minute) {
        endMinute = minute;
      }
      if (dayDelta == 1 && minute == 0) endMinute = 1440;
    }
    final entry = _entry(
      event.title,
      (
        date: date,
        start: event.allDay ? null : start.hour * 60 + start.minute,
        end: endMinute,
      ),
      now,
      CountdownSource.ics,
      location: event.location,
      note: event.description,
    );
    if (entry != null) entries.add(entry);
  }
  return _dedup(entries, now);
}

List<CountdownEntry> _dedup(List<CountdownEntry> entries, DateTime now) =>
    const ExamCenter.empty().mergeImported(entries, now).center.entries;

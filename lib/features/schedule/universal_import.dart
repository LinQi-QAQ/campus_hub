import 'dart:convert';
import 'dart:math';

import 'ical_import.dart';
import 'import_term.dart';
import 'schedule.dart';
import 'schedule_exchange.dart';

const maxImportBytes = 8 * 1024 * 1024;

String decodeImportText(List<int> bytes) {
  if (bytes.length > maxImportBytes) {
    throw const FormatException('文件大小不能超过 8 MB');
  }
  if (bytes.take(2).toList() case [0xff, 0xfe] || [0xfe, 0xff]) {
    throw const FormatException('文件使用 UTF-16，请另存为 UTF-8 后重试');
  }
  if (bytes.any((byte) => byte < 32 && byte != 9 && byte != 10 && byte != 13)) {
    throw const FormatException('这是二进制文件，请选择 UTF-8 文本课表');
  }
  try {
    return withoutBom(utf8.decode(bytes));
  } on FormatException {
    throw const FormatException('文件不是有效的 UTF-8，请另存为 UTF-8（如 CSV UTF-8）后重试');
  }
}

class ImportCandidate {
  const ImportCandidate({
    required this.source,
    required this.courses,
    this.suggestedTerm,
    this.absoluteWeeks = false,
    this.classShare = false,
    this.skipped = 0,
    this.reasons = const [],
    this.unmapped = const [],
  });

  final String source;
  final List<Course> courses;
  final TermSettings? suggestedTerm;
  final bool absoluteWeeks;
  final bool classShare;
  final int skipped;
  final List<String> reasons;
  final List<Map<String, dynamic>> unmapped;
}

enum ImportField {
  title('课程名', [
    'title',
    'name',
    'courseName',
    'course',
    'kcmc',
    'subject',
    'summary',
    'lessonName',
    '课程',
    '课程名',
    '课程名称',
  ]),
  room('教室', [
    'room',
    'classroom',
    'location',
    'position',
    'place',
    'address',
    'cdmc',
    'jxcdmc',
    '教室',
    '地点',
    '上课地点',
  ]),
  teacher('老师', [
    'teacher',
    'teacherName',
    'instructor',
    'xm',
    'js',
    '老师',
    '教师',
    '任课教师',
  ]),
  day('星期', ['day', 'weekday', 'dayOfWeek', 'xqj', '星期', '周几']),
  firstSlot('起始节', [
    'firstSlot',
    'startNode',
    'startSection',
    'startSlot',
    'startPeriod',
    'start',
    '开始节次',
    '开始节数',
  ]),
  lastSlot('结束节', [
    'lastSlot',
    'endNode',
    'endSection',
    'endSlot',
    'endPeriod',
    'end',
    '结束节次',
    '结束节数',
  ]),
  span('跨几节', ['step', 'length', 'duration', 'span', 'sectionCount', '节数']),
  slots('节次', ['jcs', 'sections', 'slots', 'nodes', 'period', 'section', '节次']),
  firstWeek('起始周', ['firstWeek', 'startWeek', '开始周', '起始周']),
  lastWeek('结束周', ['lastWeek', 'endWeek', '结束周']),
  weeks('周次', ['zcd', 'weeks', 'weekStr', 'weekRange', '周数', '周次']),
  pattern('单双周', ['pattern', 'weekType', 'type', '单双周']),
  startTime('开始时间', ['startTime', 'beginTime', '开始时间']),
  endTime('结束时间', ['endTime', '结束时间']),
  color('颜色', ['color', 'colour', '背景色', '颜色']);

  const ImportField(this.label, this.aliases);
  final String label;
  final List<String> aliases;
}

const _collections = [
  'courses',
  'courseList',
  'kbList',
  'data',
  'list',
  'schedule',
  'schedules',
  'lessons',
  'items',
  'timetable',
  'result',
  'records',
  'rows',
  'table',
  'courseInfo',
  'courseInfos',
  'classList',
  'courseDetails',
  'courseDetailList',
  'courseDetailBeanList',
];
const _definitions = [
  'courses',
  'courseList',
  'courseInfo',
  'definitions',
  'courseDefinitions',
  'courseMeta',
  'courseDefinitionList',
  'courseBaseList',
  'courseBaseBeanList',
  'courseBeanList',
  'subjects',
  'courseInfos',
];
const _arrangements = [
  'schedule',
  'schedules',
  'timetable',
  'details',
  'courseDetails',
  'courseDetailList',
  'courseDetailBeanList',
  'arrangements',
  'timeSlots',
  'timeTable',
  'timeList',
  'courseSchedules',
  'courseTimeList',
  'periodList',
  'scheduleList',
  'scheduleRecords',
  'lessons',
];

String _key(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[_\s-]+'), '');
Map<String, dynamic> _keys(Map<String, dynamic> row) =>
    row.map((key, value) => MapEntry(_key(key), value));

Object? _value(Map<String, dynamic> row, List<String> aliases) {
  for (final alias in aliases) {
    final value = row[_key(alias)];
    if (value != null && (value is! String || value.trim().isNotEmpty)) {
      return value;
    }
  }
  return null;
}

String _name(Object? value) => switch (value) {
  String text => text.trim(),
  num number => number.toString(),
  _ => '',
};

int? _integer(Object? value) => switch (value) {
  int number => number,
  double number when number.isFinite && number == number.truncateToDouble() =>
    number.toInt(),
  String text => int.tryParse(text.trim()),
  _ => null,
};

ImportCandidate importScheduleText(String input, TermSettings current) {
  if (input.length > maxImportBytes ||
      utf8.encode(input).length > maxImportBytes) {
    throw const FormatException('课表文本大小不能超过 8 MB');
  }
  final text = withoutBom(input.trimLeft()).trimLeft();
  if (text.isEmpty) throw const FormatException('请粘贴或选择包含课程的文本');
  if (RegExp(r'^CH\d+\.').hasMatch(text)) {
    return _importJson(ClassPack.decodeJson(text), current);
  }
  if (text.length >= 15 &&
      text.substring(0, 15).toUpperCase() == 'BEGIN:VCALENDAR') {
    final imported = importIcalCompatible(text, current);
    return ImportCandidate(
      source: 'iCalendar（ICS）',
      courses: imported.courses,
      suggestedTerm: imported.term,
      absoluteWeeks: true,
      skipped: imported.skipped,
      reasons: imported.reasons,
    );
  }
  if (text.startsWith('{') || text.startsWith('[')) {
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      try {
        json = const LineSplitter()
            .convert(text)
            .where((line) => line.trim().isNotEmpty)
            .map(jsonDecode)
            .toList();
      } on FormatException {
        throw const FormatException('JSON 格式有误。请检查括号、引号及 WakeUp 分享文本是否完整');
      }
    }
    return _importJson(json, current);
  }
  final firstLine = const LineSplitter().convert(text).first;
  if (firstLine.contains(',') || firstLine.contains('\t')) {
    return _importCsv(text, current, firstLine.contains('\t') ? '\t' : ',');
  }
  throw const FormatException('未识别到课表，请选择 JSON、WakeUp 文本、CSV、ICS 或班级口令');
}

ImportCandidate importMappedSchedule(
  ImportCandidate original,
  TermSettings current,
  Map<ImportField, String> mapping,
) => _parseRows(
  original.unmapped,
  current,
  source: '自定义 JSON',
  suggestedTerm: original.suggestedTerm,
  mapping: mapping,
);

ImportCandidate _importJson(Object? data, TermSettings current) {
  if (data is List &&
      data.length == 5 &&
      data[0] is Map<String, dynamic> &&
      data[2] is Map<String, dynamic> &&
      data[1] is List &&
      data[3] is List &&
      data[4] is List) {
    return _wakeUp(data[0], data[2], data[1], data[3], data[4], current);
  }
  if (data is Map<String, dynamic>) {
    if (data['kind'] == 'campus-hub-backup') {
      if (data['version'] != 1) throw const FormatException('本机备份版本不受支持');
      return _importClass(objectValue(data['schedule']), current, backup: true);
    }
    if (data['kind'] == 'campus-hub-schedule') {
      return _importClass(data, current);
    }
  }
  final collection = _findRows(data);
  if (collection == null) throw const FormatException('JSON 中没有找到课程记录集合');
  final root = data is Map<String, dynamic> ? _keys(data) : <String, dynamic>{};
  final associated = collection.container;
  final rootTerm = _value(root, [
    'term',
    'semester',
    'termSettings',
    'termConfig',
    'tableConfig',
    'config',
    'settings',
  ]);
  final nestedTerm = _value(associated, [
    'term',
    'semester',
    'termSettings',
    'termConfig',
    'tableConfig',
    'config',
    'settings',
  ]);
  final config = (nestedTerm ?? rootTerm) is Map<String, dynamic>
      ? _keys(objectValue(nestedTerm ?? rootTerm))
      : {...root, ...associated};
  final periods = _value(
    {...root, ...associated, ...config},
    [
      'timeDetails',
      'timeDetailList',
      'timeDetailBeanList',
      'timeTableList',
      'timeTable',
      'periods',
      'lessonTimes',
      'slots',
      'nodeTimeList',
    ],
  );
  final term = _suggestTerm(config, periods, current);
  return _parseRows(
    collection.rows,
    current,
    source: collection.source,
    suggestedTerm: term,
    allowMapping: true,
  );
}

ImportCandidate _importClass(
  Map<String, dynamic> json,
  TermSettings current, {
  bool backup = false,
}) {
  if (json['kind'] != 'campus-hub-schedule' ||
      json['version'] != ClassPack.version) {
    throw const FormatException('班级课表分享包的类型或版本不受支持');
  }
  return _parseRows(
    field<List<dynamic>>(json, 'courses'),
    current,
    source: backup ? 'Campus Hub 本机备份' : 'Campus Hub 班级分享包',
    suggestedTerm: TermSettings.fromJson(json['term']),
    classShare: !backup,
  );
}

ImportCandidate _wakeUp(
  Map<String, dynamic> config,
  Map<String, dynamic> semester,
  List<dynamic> periods,
  List<dynamic> courses,
  List<dynamic> details,
  TermSettings current,
) => _parseRows(
  _join(courses, details),
  current,
  source: 'WakeUp 课程表',
  suggestedTerm: _suggestTerm(
    {..._keys(config), ..._keys(semester)},
    periods,
    current,
  ),
  allowMapping: true,
);

typedef _Collection = ({
  List<dynamic> rows,
  String source,
  Map<String, dynamic> container,
  int score,
});

_Collection? _findRows(Object? data, [int depth = 0]) {
  if (data is List) {
    if (depth == 0 &&
        data.isNotEmpty &&
        data.every((item) => item is Map<String, dynamic>)) {
      final nested = data
          .map((item) => _findRows(item, 1))
          .nonNulls
          .where((item) => item.score > 1)
          .toList();
      if (nested.length == data.length) {
        return (
          rows: nested.expand((item) => item.rows).toList(),
          source: nested.first.source,
          container: nested.first.container,
          score: 5,
        );
      }
    }
    return (rows: data, source: 'JSON 课表', container: {}, score: _score(data));
  }
  if (data is! Map<String, dynamic>) return null;
  final obj = _keys(data);
  for (final definition in _definitions) {
    final courses = obj[_key(definition)];
    if (courses is! List || courses.isEmpty) continue;
    for (final arrangement in _arrangements) {
      final details = obj[_key(arrangement)];
      if (details is! List || identical(courses, details) || details.isEmpty) {
        continue;
      }
      final linked = _join(courses, details);
      if (linked.indexed.any((item) => !identical(item.$2, details[item.$1])) &&
          _score(linked) >= 4 &&
          details.whereType<Map<String, dynamic>>().any(
            (row) => _value(_keys(row), ImportField.day.aliases) != null,
          )) {
        final source = definition.toLowerCase().contains('bean')
            ? 'WakeUp 课程表 JSON'
            : 'JSON 课程与排课表';
        return (rows: linked, source: source, container: obj, score: 8);
      }
    }
  }
  _Collection? best;
  if (depth < 3) {
    for (final key in _collections) {
      final child = _findRows(obj[_key(key)], depth + 1);
      if (child == null) continue;
      if (best == null ||
          child.score > best.score ||
          (best.rows.isEmpty && child.rows.isNotEmpty)) {
        best = (
          rows: child.rows,
          source: key == 'kbList' ? '正方教务（kbList）' : child.source,
          container: {...obj, ...child.container},
          score: child.score,
        );
      }
    }
  }
  if (best != null) return best;
  final unnamed = obj.values.whereType<List<dynamic>>().where(
    (list) => list.any((item) => item is Map<String, dynamic>),
  );
  if (depth < 3 && unnamed.length == 1) {
    final rows = unnamed.single;
    return (rows: rows, source: 'JSON 课表', container: obj, score: _score(rows));
  }
  if (_score([data]) >= 3) {
    return (rows: [data], source: 'JSON 课表', container: {}, score: 1);
  }
  return null;
}

int _score(List<dynamic> records) {
  var best = 0;
  for (final record in records) {
    if (record is! Map<String, dynamic>) continue;
    final row = _keys(record);
    final name = _value(row, ImportField.title.aliases);
    final day = _value(row, ImportField.day.aliases);
    final time = _value(row, [
      ...ImportField.firstSlot.aliases,
      ...ImportField.slots.aliases,
      ...ImportField.startTime.aliases,
    ]);
    best = max(
      best,
      (name != null ? 2 : 0) + (day != null ? 1 : 0) + (time != null ? 1 : 0),
    );
    if (best == 4) break;
  }
  return best;
}

List<dynamic> _join(List<dynamic> courses, List<dynamic> details) {
  const ids = ['courseId', 'courseDefinitionId', 'kcid', 'id'];
  final definitions = <String, Map<String, dynamic>>{
    for (final course in courses.whereType<Map<String, dynamic>>())
      if (_name(_value(_keys(course), ids)).isNotEmpty)
        _name(_value(_keys(course), ids)): course,
  };
  return details.map((detail) {
    if (detail is! Map<String, dynamic>) return detail;
    final definition = definitions[_name(_value(_keys(detail), ids))];
    return definition == null ? detail : {...definition, ...detail};
  }).toList();
}

TermSettings? _suggestTerm(
  Map<String, dynamic> config,
  Object? timetable,
  TermSettings current,
) {
  final date = _date(
    _value(config, [
      'startDate',
      'monday',
      'termStart',
      'startSemesterDate',
      '开学日期',
    ]),
  );
  final total = _integer(
    _value(config, ['maxWeek', 'totalWeeks', 'weeks', '总周数']),
  );
  final count = _integer(
    _value(config, ['nodes', 'maxNode', 'nodeCount', 'sectionsPerDay']),
  );
  final weekend = _boolean(_value(config, ['showWeekends']));
  final saturday = _boolean(_value(config, ['showSat', 'showSaturday']));
  final sunday = _boolean(_value(config, ['showSun', 'showSunday']));
  final slots = <int, LessonSlot>{};
  if (timetable is List) {
    for (final (index, entry) in timetable.indexed) {
      if (entry is! Map<String, dynamic>) continue;
      final row = _keys(entry);
      final node =
          _integer(_value(row, ['node', 'index', 'section'])) ?? index + 1;
      final start = _clock(_value(row, ['startTime', 'start', 'beginTime']));
      final end = _clock(_value(row, ['endTime', 'end']));
      if (node >= 1 &&
          node <= 32 &&
          start != null &&
          end != null &&
          end > start) {
        slots[node] = LessonSlot(start, end);
      }
    }
  }
  final useSlots = <LessonSlot>[];
  for (var node = 1; node <= slots.length; node++) {
    final slot = slots[node];
    if (slot == null ||
        (useSlots.isNotEmpty && useSlots.last.end > slot.start)) {
      useSlots.clear();
      break;
    }
    useSlots.add(slot);
  }
  if (date == null &&
      total == null &&
      count == null &&
      weekend == null &&
      saturday == null &&
      sunday == null &&
      useSlots.isEmpty) {
    return null;
  }
  final base = useSlots.isEmpty ? current.slots : useSlots;
  return TermSettings(
    startDate: date ?? current.startDate,
    weeks: total == null || total < 1 ? current.weeks : min(60, total),
    slots: extendLessonSlots(base, (count ?? base.length).clamp(1, 32)),
    showWeekends:
        weekend ??
        (((saturday ?? false) || (sunday ?? false)) ||
            (saturday == null && sunday == null && current.showWeekends)),
  );
}

DateTime? _date(Object? value) {
  final number = _integer(value);
  if (number != null &&
      number.abs() >= 1000000000 &&
      number.abs() < 253402300800000) {
    final milliseconds = number.abs() < 100000000000 ? number * 1000 : number;
    return DateTime.fromMillisecondsSinceEpoch(
      milliseconds,
      isUtc: true,
    ).add(const Duration(hours: 8));
  }
  final match = RegExp(r'^(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})(?:日|[T\s]|$)')
      .firstMatch(_name(value));
  if (match == null) return null;
  final date = DateTime.utc(
    int.parse(match[1]!),
    int.parse(match[2]!),
    int.parse(match[3]!),
  );
  return date.month == int.parse(match[2]!) && date.day == int.parse(match[3]!)
      ? date
      : null;
}

bool? _boolean(Object? value) => switch (value) {
  true || 1 || '1' || 'true' => true,
  false || 0 || '0' || 'false' => false,
  _ => null,
};

ImportCandidate _importCsv(
  String text,
  TermSettings current,
  String separator,
) {
  final rows = readDelimitedRows(text, separator: separator);
  if (rows.isEmpty) throw const FormatException('CSV 文件为空');
  final header = rows.first.map((key) => key.trim()).toList();
  if (header.map(_key).toSet().length != header.length) {
    throw const FormatException('CSV 中有重复的表头');
  }
  return _parseRows(
    [
      for (final row in rows.skip(1))
        if (row.length == header.length)
          Map<String, dynamic>.fromIterables(header, row)
        else
          null,
    ],
    current,
    source: separator == '\t' ? '制表符课表（TSV）' : 'CSV 课表',
  );
}

ImportCandidate _parseRows(
  List<dynamic> records,
  TermSettings current, {
  required String source,
  TermSettings? suggestedTerm,
  bool allowMapping = false,
  bool classShare = false,
  Map<ImportField, String>? mapping,
}) {
  final normalized = <Map<String, dynamic>>[];
  var skipped = 0;
  final reasons = <String>[];
  void skip(int index, String message) {
    skipped++;
    if (reasons.length < 5) reasons.add('第 $index 条：$message');
  }

  final term = suggestedTerm ?? current;
  final courses = <Course>[];
  for (final (index, record) in records.indexed) {
    if (record is! Map<String, dynamic>) {
      skip(index + 1, '记录为空或字段数量不匹配');
      continue;
    }
    final row = _keys(record);
    Object? get(ImportField field) {
      final chosen = mapping?[field];
      return chosen == null ? _value(row, field.aliases) : record[chosen];
    }

    normalized.add(record);
    try {
      final title = _name(get(ImportField.title));
      if (title.isEmpty) throw const FormatException('缺少课程名称');
      final day = _weekday(get(ImportField.day));
      final slots = _slotRange(get, term);
      final weeks = _weeks(get, term);
      final color = _color(get(ImportField.color), title);
      for (final week in weeks) {
        courses.add(
          Course(
            title: title,
            room: _name(get(ImportField.room)),
            teacher: _name(get(ImportField.teacher)),
            day: day,
            firstSlot: slots.first,
            lastSlot: slots.last,
            firstWeek: week.first,
            lastWeek: week.last,
            pattern: week.pattern,
            color: color,
          ),
        );
      }
    } on FormatException catch (error) {
      skip(index + 1, error.message);
    }
  }
  return ImportCandidate(
    source: source,
    courses: courses,
    suggestedTerm: suggestedTerm,
    skipped: skipped,
    reasons: reasons,
    classShare: classShare,
    unmapped: courses.isEmpty && allowMapping ? normalized : const [],
  );
}

typedef _Get = Object? Function(ImportField);

int _weekday(Object? value) {
  final number = _integer(value);
  if (number != null && number >= 0 && number <= 7) {
    return number == 0 ? 7 : number;
  }
  final text = _name(value)
      .toLowerCase()
      .replaceFirst(RegExp(r'^(星期|礼拜|周)'), '');
  const names = [
    ['一', 'mo', 'mon', 'monday'],
    ['二', 'tu', 'tue', 'tues', 'tuesday'],
    ['三', 'we', 'wed', 'wednesday'],
    ['四', 'th', 'thu', 'thur', 'thurs', 'thursday'],
    ['五', 'fr', 'fri', 'friday'],
    ['六', 'sa', 'sat', 'saturday'],
    ['日', '天', 'su', 'sun', 'sunday'],
  ];
  final index = names.indexWhere((options) => options.contains(text));
  if (index != -1) return index + 1;
  throw const FormatException('星期无法识别');
}

int? _clock(Object? value) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2})?$')
      .firstMatch(_name(value));
  if (match == null) return null;
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2]!);
  return hour < 24 && minute < 60 ? hour * 60 + minute : null;
}

SlotRange _slotRange(_Get get, TermSettings term) {
  final start = get(ImportField.firstSlot);
  final end = get(ImportField.lastSlot);
  final first = _integer(start);
  final last = _integer(end);
  final span = get(ImportField.span);
  if (first != null) {
    if (end != null && last == null) throw const FormatException('结束节次无效');
    final length = _integer(span);
    if (last == null &&
        span != null &&
        (length == null || length < 1 || length > 32)) {
      throw const FormatException('跨节数无效');
    }
    return _validSlots(first, last ?? first + (length ?? 1) - 1);
  }
  if (get(ImportField.slots) case final value?) {
    final numbers = _numberList(value, '节次', 32);
    if (numbers.length != numbers.last - numbers.first + 1) {
      throw const FormatException('节次不连续，请拆成多条课程');
    }
    return _validSlots(numbers.first, numbers.last);
  }
  final from = _clock(get(ImportField.startTime) ?? start);
  final until = _clock(get(ImportField.endTime) ?? end);
  if (from != null && until != null && from < until) {
    final slots = slotsForTime(term.slots, (
      start: from,
      end: until,
    ), nearest: true);
    if (slots != null) return slots;
  }
  throw const FormatException('节次或上下课时间无法识别');
}

SlotRange _validSlots(int first, int last) {
  if (first < 1 || last < first || last > 32) {
    throw const FormatException('起止节次应在 1–32 之间且顺序正确');
  }
  return (first: first, last: last);
}

List<int> _numberList(Object value, String label, int limit) {
  final numbers = <int>{};
  final values = value is List
      ? value
      : _name(value)
            .replaceAll(RegExp(r'[第节]|\s'), '')
            .split(RegExp(r'[,，、;；]'));
  for (final item in values) {
    final number = item is Map<String, dynamic>
        ? _value(_keys(item), [
            'section',
            'node',
            'slot',
            'week',
            'value',
            'period',
          ])
        : item;
    final match = RegExp(r'^(\d+)(?:[-－–—~～至](\d+))?$')
        .firstMatch(_name(number));
    if (match == null) throw FormatException('$label 无法识别');
    final first = int.tryParse(match[1]!) ?? 0;
    final last = int.tryParse(match[2] ?? match[1]!) ?? 0;
    if (first < 1 || last < first || last > limit) {
      throw FormatException('$label 超出支持范围');
    }
    numbers.addAll([for (var number = first; number <= last; number++) number]);
  }
  if (numbers.isEmpty) throw FormatException('$label 为空');
  return numbers.toList()..sort();
}

WeekPattern _pattern(Object? value) => switch (_name(value).toLowerCase()) {
  '' || '0' || 'all' || '全' || '全周' || '每周' || '全部' => WeekPattern.all,
  '1' || 'odd' || '单' || '单周' || '单数周' => WeekPattern.odd,
  '2' || 'even' || '双' || '双周' || '双数周' => WeekPattern.even,
  _ => throw const FormatException('单双周标记无法识别'),
};

List<WeekRun> _weeks(_Get get, TermSettings term) {
  final start = get(ImportField.firstWeek);
  final end = get(ImportField.lastWeek);
  final value = get(ImportField.weeks);
  final pattern = _pattern(get(ImportField.pattern));
  if (start != null || end != null || value == null) {
    final first = start == null ? 1 : _integer(start) ?? 0;
    final last = end == null
        ? (start == null ? term.weeks : first)
        : _integer(end) ?? 0;
    if (first < 1 ||
        last < first ||
        last > 60 ||
        (first == last && !pattern.includes(first))) {
      throw const FormatException('起止周次或单双周设置有误，最大周次为 60');
    }
    return [(first: first, last: last, pattern: pattern)];
  }
  final numbers = <int>{};
  if (value is List) {
    numbers.addAll(_numberList(value, '周次', 60).where(pattern.includes));
  } else {
    final parts = _name(value)
        .replaceAll(RegExp(r'\s'), '')
        .split(RegExp(r'[,，、;；]'));
    for (final part in parts) {
      final match = RegExp(
        r'^第?(\d+(?:[-－–—~～至]\d+)?)(?:周)?(?:[(（]?([单双全])(?:数)?周?[)）]?)?$',
      ).firstMatch(part);
      if (match == null) throw const FormatException('周次无法识别');
      final parity = match[2] == null ? pattern : _pattern(match[2]);
      numbers.addAll(_numberList(match[1]!, '周次', 60).where(parity.includes));
    }
  }
  if (numbers.isEmpty) throw const FormatException('没有符合条件的上课周次');
  return groupTeachingWeeks(numbers);
}

int _color(Object? value, String title) {
  final text = _name(value);
  final match = RegExp(
    r'^(?:#|0x)([0-9a-f]{6}|[0-9a-f]{8})$',
    caseSensitive: false,
  ).firstMatch(text);
  final number = match == null
      ? int.tryParse(RegExp(r'^-?\d+$').hasMatch(text) ? text : '')
      : int.parse(match[1]!, radix: 16);
  if (number != null && number >= -0x80000000 && number <= 0xffffffff) {
    return 0xff000000 | (number & 0xffffff);
  }
  var hash = 0;
  for (final unit in title.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return courseColors[hash % courseColors.length];
}

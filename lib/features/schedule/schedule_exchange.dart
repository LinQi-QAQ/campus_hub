import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'schedule.dart';

const _courseColumns = [
  'title',
  'room',
  'teacher',
  'day',
  'firstSlot',
  'lastSlot',
  'firstWeek',
  'lastWeek',
  'pattern',
  'color',
];

const _sample = <String, Object>{
  'title': '大学英语',
  'room': '教学楼 A201',
  'teacher': '李老师',
  'day': 1,
  'firstSlot': 1,
  'lastSlot': 1,
  'firstWeek': 1,
  'lastWeek': 1,
  'pattern': 'all',
  'color': '#226447',
};

const jsonEncoder = JsonEncoder.withIndent('  ');
String get jsonTemplate => jsonEncoder.convert([_sample]);
String get csvTemplate => _csvDocument([
  _courseColumns,
  _courseColumns.map((key) => _sample[key].toString()).toList(),
]);

String exportCourseCsv(Schedule schedule) => _csvDocument([
  _courseColumns,
  ...schedule.courses.map((course) {
    final json = course.toJson(includeId: false);
    return _courseColumns.map((key) => json[key].toString()).toList();
  }),
]);

String _csvDocument(List<List<String>> rows) =>
    '\ufeff${rows.map((row) => row.map((value) {
      if (!value.contains(RegExp('[,"\r\n]'))) return value;
      return '"${value.replaceAll('"', '""')}"';
    }).join(',')).join('\r\n')}\r\n';

String withoutBom(String text) =>
    text.startsWith('\ufeff') ? text.substring(1) : text;

List<Course> importCourseJson(String text) {
  final document = jsonDecode(withoutBom(text));
  final records = document is List<dynamic>
      ? document
      : field<List<dynamic>>(objectValue(document), 'courses');
  return [
    for (var index = 0; index < records.length; index++)
      _withRecordNumber(index + 1, () {
        final record = Map<String, dynamic>.of(objectValue(records[index]))
          ..remove('id');
        return Course.fromJson(record);
      }),
  ];
}

List<Course> importCourseCsv(String text) {
  final rows = readDelimitedRows(withoutBom(text));
  if (rows.isEmpty) throw const FormatException('CSV 文件为空');
  final headers = rows.first.map((column) => column.trim()).toList();
  final requiredColumns = [
    'title',
    'day',
    'firstSlot',
    'lastSlot',
    'firstWeek',
    'lastWeek',
  ];
  if (headers.toSet().length != headers.length ||
      !requiredColumns.every(headers.contains)) {
    throw const FormatException('CSV 表头缺失或重复，请使用设置中的模板');
  }
  return [
    for (var index = 1; index < rows.length; index++)
      _withRecordNumber(index + 1, () {
        final row = rows[index];
        if (row.length != headers.length) {
          throw const FormatException('字段数量与表头不一致');
        }
        final record = <String, Object>{};
        for (var column = 0; column < headers.length; column++) {
          final key = headers[column];
          final value = row[column].trim();
          if (key == 'title' || key == 'room' || key == 'teacher') {
            record[key] = value;
          } else if (requiredColumns.contains(key)) {
            record[key] =
                int.tryParse(value) ?? (throw FormatException('$key 应为整数'));
          } else if ((key == 'pattern' || key == 'color') && value.isNotEmpty) {
            record[key] = value;
          }
        }
        return Course.fromJson(record);
      }),
  ];
}

T _withRecordNumber<T>(int number, T Function() parse) {
  try {
    return parse();
  } on FormatException catch (error) {
    throw FormatException('第 $number 条：${error.message}');
  }
}

List<List<String>> readDelimitedRows(String text, {String separator = ','}) {
  final rows = <List<String>>[];
  var row = <String>[];
  var cell = StringBuffer();
  var inQuotes = false;
  var closedQuote = false;

  void endCell() {
    row.add(cell.toString());
    cell = StringBuffer();
    closedQuote = false;
  }

  void endRow() {
    endCell();
    if (row.any((value) => value.trim().isNotEmpty)) rows.add(row);
    row = [];
  }

  for (var index = 0; index < text.length; index++) {
    final character = text[index];
    if (inQuotes) {
      if (character == '"' &&
          index + 1 < text.length &&
          text[index + 1] == '"') {
        cell.write('"');
        index++;
      } else if (character == '"') {
        inQuotes = false;
        closedQuote = true;
      } else {
        cell.write(character);
      }
    } else if (character == separator) {
      endCell();
    } else if (character == '\r' || character == '\n') {
      endRow();
      if (character == '\r' &&
          index + 1 < text.length &&
          text[index + 1] == '\n') {
        index++;
      }
    } else if (character == '"' && cell.isEmpty && !closedQuote) {
      inQuotes = true;
    } else if (closedQuote || character == '"') {
      throw const FormatException('CSV 引号格式有误');
    } else {
      cell.write(character);
    }
  }
  if (inQuotes) throw const FormatException('CSV 中有未闭合的引号');
  if (row.isNotEmpty || cell.isNotEmpty || closedQuote) endRow();
  return rows;
}

class ClassPack {
  static const _prefix = 'CH1';
  static const version = 1;

  static Map<String, Object> toJson(Schedule schedule) => {
    'kind': 'campus-hub-schedule',
    'version': version,
    'term': schedule.term.toJson(),
    'courses': schedule.courses.map((course) => course.toJson()).toList(),
  };

  static Schedule fromJson(Object? value) {
    final json = objectValue(value);
    if (json['kind'] != 'campus-hub-schedule' || json['version'] != version) {
      throw const FormatException('班级课表分享包的类型或版本不受支持');
    }
    return Schedule(
      TermSettings.fromJson(json['term']),
      field<List<dynamic>>(json, 'courses').map(Course.fromJson),
    );
  }

  static String encode(Schedule schedule) {
    final bytes = utf8.encode(jsonEncode(toJson(schedule)));
    final payload = base64Url.encode(bytes).replaceAll('=', '');
    return '$_prefix.$payload.${_checksum(bytes)}';
  }

  static Schedule decode(String token) {
    return fromJson(decodeJson(token));
  }

  static Object? decodeJson(String token) {
    final parts = token.trim().split('.');
    if (parts.length != 3 || parts.first != _prefix) {
      throw const FormatException('班级分享口令的格式或版本有误');
    }
    final bytes = base64Url.decode(base64Url.normalize(parts[1]));
    if (_checksum(bytes) != parts[2]) {
      throw const FormatException('班级分享口令校验失败，请确认口令已完整复制');
    }
    return jsonDecode(utf8.decode(bytes));
  }

  static String _checksum(List<int> bytes) =>
      sha256.convert(bytes).toString().substring(0, 24);
}

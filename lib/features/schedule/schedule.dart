import 'dart:math';

const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
const courseColors = [
  0xff226447,
  0xff37589d,
  0xff91463a,
  0xff6e4e9c,
  0xff746018,
  0xff186b75,
];

DateTime civilDate(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

DateTime mondayOf(DateTime date) =>
    civilDate(date).subtract(Duration(days: date.weekday - DateTime.monday));

String dateLabel(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${_two(date.month)}-${_two(date.day)}';

String _two(int value) => value.toString().padLeft(2, '0');

String clockLabel(int minutes) =>
    '${_two(minutes ~/ 60)}:${_two(minutes % 60)}';

DateTime parseDate(String value) {
  final date = DateTime.tryParse(value);
  if (date == null || dateLabel(date) != value) {
    throw const FormatException('日期格式应为 YYYY-MM-DD');
  }
  return civilDate(date);
}

int parseClock(String value) {
  if (!RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(value)) {
    throw const FormatException('时间格式应为 HH:mm');
  }
  return int.parse(value.substring(0, 2)) * 60 + int.parse(value.substring(3));
}

Map<String, dynamic> objectValue(Object? value) {
  if (value is! Map<String, dynamic>) throw const FormatException('应为 JSON 对象');
  return value;
}

T field<T>(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! T) throw FormatException('字段 $key 缺失或格式有误');
  return value;
}

class LessonSlot {
  LessonSlot(this.start, this.end) {
    if (start < 0 || end >= 1440 || start >= end) {
      throw const FormatException('每节课的结束时间必须晚于开始时间');
    }
  }

  final int start;
  final int end;

  factory LessonSlot.fromJson(Object? value) {
    final json = objectValue(value);
    return LessonSlot(
      parseClock(field<String>(json, 'start')),
      parseClock(field<String>(json, 'end')),
    );
  }

  Map<String, Object> toJson() => {
    'start': clockLabel(start),
    'end': clockLabel(end),
  };
}

class TermSettings {
  TermSettings({
    DateTime? startDate,
    DateTime? monday,
    required int weeks,
    required List<LessonSlot> slots,
    required bool showWeekends,
  }) : this._(
         civilDate(startDate ?? monday ?? (throw ArgumentError('缺少开学日期'))),
         weeks: weeks,
         slots: slots,
         showWeekends: showWeekends,
       );

  TermSettings._(
    this.startDate, {
    required this.weeks,
    required List<LessonSlot> slots,
    required this.showWeekends,
  }) : monday = mondayOf(startDate),
       slots = List.unmodifiable(slots) {
    if (weeks < 1 || weeks > 60) throw const FormatException('总周数应在 1–60 之间');
    if (slots.isEmpty || slots.length > 32) {
      throw const FormatException('每天应有 1–32 个节次');
    }
    for (var index = 1; index < slots.length; index++) {
      if (slots[index].start < slots[index - 1].end) {
        throw FormatException('第 ${index + 1} 节和上一节的时间重叠或顺序有误');
      }
    }
  }

  factory TermSettings.defaults(DateTime today) => TermSettings(
    startDate: mondayOf(today),
    weeks: 20,
    showWeekends: false,
    slots: [
      LessonSlot(480, 525),
      LessonSlot(535, 580),
      LessonSlot(600, 645),
      LessonSlot(655, 700),
      LessonSlot(840, 885),
      LessonSlot(895, 940),
      LessonSlot(960, 1005),
      LessonSlot(1015, 1060),
      LessonSlot(1140, 1185),
      LessonSlot(1195, 1240),
    ],
  );

  factory TermSettings.fromJson(Object? value) {
    final json = objectValue(value);
    final hasStartDate = json.containsKey('startDate');
    return TermSettings(
      startDate: hasStartDate
          ? parseDate(field<String>(json, 'startDate'))
          : null,
      monday: !hasStartDate || json.containsKey('monday')
          ? parseDate(field<String>(json, 'monday'))
          : null,
      weeks: field<int>(json, 'weeks'),
      slots: field<List<dynamic>>(
        json,
        'slots',
      ).map(LessonSlot.fromJson).toList(),
      showWeekends: field<bool>(json, 'showWeekends'),
    );
  }

  final DateTime startDate;
  final DateTime monday;
  final int weeks;
  final List<LessonSlot> slots;
  final bool showWeekends;

  int? teachingWeek(DateTime date) {
    final civil = civilDate(date);
    if (civil.isBefore(startDate)) return null;
    final days = civil.difference(monday).inDays;
    return days >= 0 && days < weeks * 7 ? days ~/ 7 + 1 : null;
  }

  int initiallyShownWeek(DateTime date) =>
      teachingWeek(date) ?? (civilDate(date).isBefore(startDate) ? 1 : weeks);

  DateTime dateFor(int week, int day) =>
      monday.add(Duration(days: (week - 1) * 7 + day - 1));

  Map<String, Object> toJson() => {
    'monday': dateLabel(monday),
    'startDate': dateLabel(startDate),
    'weeks': weeks,
    'slots': slots.map((slot) => slot.toJson()).toList(),
    'showWeekends': showWeekends,
  };
}

enum WeekPattern {
  all('每周'),
  odd('单周'),
  even('双周');

  const WeekPattern(this.label);
  final String label;

  bool includes(int week) => switch (this) {
    all => true,
    odd => week.isOdd,
    even => week.isEven,
  };

  static WeekPattern parse(String name) {
    final normalized = name.trim().toLowerCase();
    for (final pattern in values) {
      if (pattern.name == normalized || pattern.label == normalized) {
        return pattern;
      }
    }
    throw const FormatException('单双周应为 all、odd、even 或对应中文名称');
  }
}

String newCourseId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class Course {
  Course({
    required String title,
    String room = '',
    String teacher = '',
    required this.day,
    required this.firstSlot,
    required this.lastSlot,
    required this.firstWeek,
    required this.lastWeek,
    this.pattern = WeekPattern.all,
    this.color = 0xff226447,
    String? id,
  }) : id = id ?? newCourseId(),
       title = title.trim(),
       room = room.trim(),
       teacher = teacher.trim() {
    if (this.id.isEmpty || this.title.isEmpty) {
      throw const FormatException('课程名称不能为空');
    }
    if (day < DateTime.monday || day > DateTime.sunday) {
      throw const FormatException('星期应在 1–7 之间');
    }
    if (firstSlot < 1 ||
        lastSlot < firstSlot ||
        firstWeek < 1 ||
        lastWeek < firstWeek) {
      throw const FormatException('请检查起止节次和起止周次');
    }
    if (firstWeek == lastWeek && !pattern.includes(firstWeek)) {
      throw const FormatException('所选周次没有符合单双周条件的上课日期');
    }
    if (color < 0xff000000 || color > 0xffffffff) {
      throw const FormatException('课程颜色应为不透明的 RGB 颜色');
    }
  }

  factory Course.fromJson(Object? value) {
    final json = objectValue(value);
    return Course(
      id: json.containsKey('id') ? field<String>(json, 'id') : null,
      title: field<String>(json, 'title'),
      room: json.containsKey('room') ? field<String>(json, 'room') : '',
      teacher: json.containsKey('teacher')
          ? field<String>(json, 'teacher')
          : '',
      day: field<int>(json, 'day'),
      firstSlot: field<int>(json, 'firstSlot'),
      lastSlot: field<int>(json, 'lastSlot'),
      firstWeek: field<int>(json, 'firstWeek'),
      lastWeek: field<int>(json, 'lastWeek'),
      pattern: json.containsKey('pattern')
          ? WeekPattern.parse(field<String>(json, 'pattern'))
          : WeekPattern.all,
      color: json.containsKey('color')
          ? parseCourseColor(field<String>(json, 'color'))
          : courseColors.first,
    );
  }

  final String id;
  final String title;
  final String room;
  final String teacher;
  final int day;
  final int firstSlot;
  final int lastSlot;
  final int firstWeek;
  final int lastWeek;
  final WeekPattern pattern;
  final int color;

  bool meetsIn(int week) =>
      firstWeek <= week && week <= lastWeek && pattern.includes(week);

  bool overlaps(Course other) {
    if (day != other.day ||
        firstSlot > other.lastSlot ||
        lastSlot < other.firstSlot) {
      return false;
    }
    final first = max(firstWeek, other.firstWeek);
    final last = min(lastWeek, other.lastWeek);
    return first <= last &&
        ((meetsIn(first) && other.meetsIn(first)) ||
            (first < last && meetsIn(first + 1) && other.meetsIn(first + 1)));
  }

  Map<String, Object> toJson({bool includeId = true}) => {
    if (includeId) 'id': id,
    'title': title,
    'room': room,
    'teacher': teacher,
    'day': day,
    'firstSlot': firstSlot,
    'lastSlot': lastSlot,
    'firstWeek': firstWeek,
    'lastWeek': lastWeek,
    'pattern': pattern.name,
    'color': '#${(color & 0xffffff).toRadixString(16).padLeft(6, '0')}',
  };
}

int parseCourseColor(String hex) {
  if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) {
    throw const FormatException('颜色格式应为 #RRGGBB');
  }
  return 0xff000000 | int.parse(hex.substring(1), radix: 16);
}

class Schedule {
  Schedule(this.term, Iterable<Course> courses)
    : courses = List.unmodifiable(courses) {
    final ids = <String>{};
    for (final course in this.courses) {
      if (!ids.add(course.id)) throw const FormatException('课程编号重复');
      if (course.lastSlot > term.slots.length || course.lastWeek > term.weeks) {
        throw FormatException('「${course.title}」超出学期设置的节次或周次');
      }
    }
  }

  final TermSettings term;
  final List<Course> courses;

  List<Course> coursesFor(int week, {int? day}) =>
      courses
          .where(
            (course) =>
                course.meetsIn(week) && (day == null || course.day == day),
          )
          .toList()
        ..sort((first, second) {
          final byDay = first.day.compareTo(second.day);
          return byDay == 0
              ? first.firstSlot.compareTo(second.firstSlot)
              : byDay;
        });

  List<Course> conflictsFor(Course candidate) => courses
      .where(
        (course) => course.id != candidate.id && course.overlaps(candidate),
      )
      .toList();
}

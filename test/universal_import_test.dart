import 'dart:convert';

import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/features/schedule/import_plan.dart';
import 'package:campus_hub/features/schedule/import_term.dart';
import 'package:campus_hub/features/schedule/schedule.dart';
import 'package:campus_hub/features/schedule/schedule_exchange.dart';
import 'package:campus_hub/features/schedule/universal_import.dart';
import 'package:flutter_test/flutter_test.dart';

TermSettings _term() => TermSettings.defaults(DateTime(2026, 11, 25));

Map<String, Object> _course({int day = 1, int slot = 1, int week = 1}) => {
  'title': '大学英语',
  'day': day,
  'firstSlot': slot,
  'lastSlot': slot,
  'firstWeek': week,
  'lastWeek': week,
};

Set<int> _meetings(Iterable<Course> courses) => {
  for (final course in courses)
    for (var week = 1; week <= 60; week++)
      if (course.meetsIn(week)) week,
};

void main() {
  test(
    'decodes UTF-8/BOM and reports binary, invalid UTF-8 and oversized inputs',
    () {
      expect(decodeImportText(utf8.encode('\ufeff课程表')), '课程表');
      expect(() => decodeImportText([80, 75, 3, 4]), throwsFormatException);
      expect(() => decodeImportText([0xff, 0xfe, 0]), throwsFormatException);
      expect(
        () => decodeImportText([0xc0, 0xc1]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('UTF-8'),
          ),
        ),
      );
      expect(
        () => decodeImportText(List.filled(maxImportBytes + 1, 65)),
        throwsFormatException,
      );
    },
  );

  test(
    'WakeUp five-line export joins ids and extracts date, periods and parity',
    () {
      final data = [
        {'name': '本学期'},
        [
          {'node': 2, 'startTime': '08:55', 'endTime': '09:40'},
          {'node': 1, 'startTime': '08:00', 'endTime': '08:45'},
        ],
        {'startDate': '2026-09-09', 'maxWeek': 22, 'nodes': 2, 'showSun': true},
        [
          {'id': 8, 'courseName': '实验', 'color': '#80704020'},
          {'id': '9', 'courseName': '实践'},
        ],
        [
          {
            'id': '8',
            'day': 1,
            'startNode': 1,
            'step': 2,
            'startWeek': 1,
            'endWeek': 15,
            'type': 1,
            'room': 'A101',
            'teacher': '王老师',
          },
          {
            'id': 9,
            'day': 0,
            'startNode': 2,
            'step': 1,
            'startWeek': 2,
            'endWeek': 16,
            'type': 2,
          },
        ],
      ].map(jsonEncode).join('\r\n');
      final parsed = importScheduleText(data, _term());
      final suggestion = parsed.suggestedTerm!;
      expect(parsed.source, contains('WakeUp'));
      expect(suggestion.startDate, DateTime.utc(2026, 9, 9));
      expect(suggestion.monday, DateTime.utc(2026, 9, 7));
      expect(suggestion.weeks, 22);
      expect(suggestion.showWeekends, isTrue);
      expect(suggestion.slots.map((slot) => slot.start), [480, 535]);
      final odd = parsed.courses.first;
      expect([odd.title, odd.room, odd.teacher], ['实验', 'A101', '王老师']);
      expect(
        [odd.firstSlot, odd.lastSlot, odd.pattern, odd.color],
        [1, 2, WeekPattern.odd, 0xff704020],
      );
      expect(
        [parsed.courses.last.day, parsed.courses.last.pattern],
        [7, WeekPattern.even],
      );
      final plan = planScheduleImport(
        Schedule(_term(), []),
        parsed,
        useSuggestion: true,
      );
      expect(plan.schedule.term.monday, suggestion.monday);
      expect(plan.schedule.term.startDate, suggestion.startDate);
      expect(plan.schedule.courses.length, 2);
      final keep = planScheduleImport(
        Schedule(_term(), []),
        parsed,
        useSuggestion: false,
      );
      expect(keep.schedule.term.monday, _term().monday);
    },
  );

  test(
    'WakeUp JSON table variants support courseId and epoch academic date',
    () {
      final parsed = importScheduleText(
        jsonEncode({
          'tableConfig': {
            'startDate': DateTime.utc(2026, 9, 6, 16).millisecondsSinceEpoch,
            'maxWeek': 18,
          },
          'courseBaseBeanList': [
            {'id': 2, 'courseName': '离散数学'},
          ],
          'courseDetailBeanList': [
            {
              'id': 101,
              'course_id': 2,
              'day': 'Monday',
              'startNode': 1,
              'step': 1,
              'startWeek': 2,
              'endWeek': 16,
            },
          ],
        }),
        _term(),
      );
      expect(parsed.source, contains('WakeUp'));
      expect(parsed.courses.single.title, '离散数学');
      expect(parsed.suggestedTerm!.monday, DateTime.utc(2026, 9, 7));
    },
  );

  test(
    'nested Zhengfang kbList reads its classroom, teacher, day and exact weeks',
    () {
      final parsed = importScheduleText(
        jsonEncode({
          'data': {
            'result': {
              'kbList': [
                {
                  'jcs': '1-2',
                  'zcd': '1-15周(单),16周',
                  'xqj': '3',
                  'kcmc': '大学物理',
                  'xm': '王老师',
                  'cdmc': 'A201',
                },
              ],
            },
          },
        }),
        _term(),
      );
      expect(parsed.source, contains('正方'));
      expect(
        parsed.courses.every(
          (course) => course.day == 3 && course.lastSlot == 2,
        ),
        isTrue,
      );
      expect(parsed.courses.first.room, 'A201');
      expect(parsed.courses.first.teacher, '王老师');
      expect(_meetings(parsed.courses), {1, 3, 5, 7, 9, 11, 13, 15, 16});
    },
  );

  test('third-party nested JSON matches aliases, discrete weeks and skips dirty records', () {
    final good = {
      'course_name': '高数',
      'WEEK DAY': '周四',
      'startNode': '3',
      'step': 2,
      'weeks': [1, 3, 5, 7],
      'color': 'illegal',
    };
    final parsed = importScheduleText(
      jsonEncode({
        'schedule': {
          'items': [
            good,
            null,
            {...good, 'WEEK DAY': 'maybe'},
          ],
        },
      }),
      _term(),
    );
    final course = parsed.courses.single;
    expect([course.day, course.firstSlot, course.lastSlot], [4, 3, 4]);
    expect(
      [course.firstWeek, course.lastWeek, course.pattern],
      [1, 7, WeekPattern.odd],
    );
    expect(courseColors, contains(course.color));
    expect(
      importScheduleText(jsonEncode([good]), _term()).courses.single.color,
      course.color,
    );
    expect(parsed.skipped, 2);
    expect(parsed.reasons.last, contains('星期'));
  });

  test(
    'courseInfos accepts object-valued sections from third-party exports',
    () {
      final parsed = importScheduleText(
        jsonEncode({
          'courseInfos': [
            {
              'name': '计算机组成原理',
              'position': 'A201',
              'teacher': '王老师',
              'day': 'Thursday',
              'weeks': [2, 4, 6],
              'sections': [
                {'section': 3},
                {'section': 4},
              ],
            },
          ],
        }),
        _term(),
      );
      final course = parsed.courses.single;
      expect([course.day, course.firstSlot, course.lastSlot], [4, 3, 4]);
      expect(course.pattern, WeekPattern.even);
      expect(_meetings(parsed.courses), {2, 4, 6});
    },
  );

  test('associates independent course definitions and times by ID', () {
    final parsed = importScheduleText(
      jsonEncode({
        'data': {
          'courseDefinitions': [
            {'id': 'A', 'name': '大学英语', 'teacher': '周老师'},
          ],
          'timeSlots': [
            {
              'courseId': 'A',
              'weekday': 'MO',
              'period': '第1-2节',
              'weeks': '1-8,10-16周',
              'room': 'A楼',
            },
            {'courseId': 'X', 'weekday': 'MO', 'period': '第3节'},
          ],
        },
      }),
      _term(),
    );
    expect(parsed.courses.first.room, 'A楼');
    expect(parsed.courses.first.teacher, '周老师');
    expect(parsed.skipped, 1);
    expect(_meetings(parsed.courses), {
      for (var week = 1; week <= 16; week++)
        if (week != 9) week,
    });
  });

  test('supports NDJSON course rows, numeric ARGB and pure times', () {
    final parsed = importScheduleText(
      [
        {
          'summary': '算法',
          'weekday': '礼拜二',
          'startTime': '08:00',
          'endTime': '09:40',
          'weeks': '第1~12周',
          'color': -65536,
        },
        {
          '课程名': '工程',
          '周几': 'Sat',
          '节次': [2, 3],
          '周次': '1-7单、9-15双',
          '颜色': '0xFF0000FF',
        },
      ].map(jsonEncode).join('\n'),
      _term(),
    );
    final timed = parsed.courses.first;
    expect(
      [timed.firstSlot, timed.lastSlot, timed.day, timed.color],
      [1, 2, 2, 0xffff0000],
    );
    expect(parsed.courses.last.color, 0xff0000ff);
    expect(_meetings(parsed.courses.where((course) => course.title == '工程')), {
      1,
      3,
      5,
      7,
      10,
      12,
      14,
    });
  });

  test('returns original keys and parses user mappings for unknown JSON', () {
    final original = importScheduleText(
      '[{"u":"材料学","v":"星期五","p":5,"q":6,"r":"3,5,7周","s":"C104","t":"胡老师"}]',
      _term(),
    );
    expect(original.courses, isEmpty);
    expect(original.unmapped.single['u'], '材料学');
    final mapped = importMappedSchedule(original, _term(), {
      ImportField.title: 'u',
      ImportField.day: 'v',
      ImportField.firstSlot: 'p',
      ImportField.lastSlot: 'q',
      ImportField.weeks: 'r',
      ImportField.room: 's',
      ImportField.teacher: 't',
    });
    final course = mapped.courses.single;
    expect(
      [
        course.title,
        course.day,
        course.firstSlot,
        course.lastSlot,
        course.room,
        course.teacher,
      ],
      ['材料学', 5, 5, 6, 'C104', '胡老师'],
    );
    expect(_meetings(mapped.courses), {3, 5, 7});
  });

  test('supports WakeUp Chinese CSV headings and tab separation with blank trailing fields', () {
    const header = '课程名称,星期,开始节数,结束节数,老师,地点,周数';
    final parsed = importScheduleText(
      '\ufeff$header\r\n"数据,科学",周日,3,4,李老师,A202,2-16周(双)\r\n坏记录,未知,1,2',
      _term(),
    );
    expect(parsed.courses.single.title, '数据,科学');
    expect(parsed.courses.single.day, 7);
    expect(parsed.courses.single.pattern, WeekPattern.even);
    expect(parsed.skipped, 1);
    final tsv = importScheduleText(
      'title\tweekday\tsections\troom\n设计\tFriday\t5\t',
      _term(),
    );
    expect(tsv.courses.single.room, isEmpty);
    expect(tsv.courses.single.day, 5);
  });

  for (final alias in ['Asia/Beijing', 'PRC', 'GMT+8', 'GMT+08:00', 'UTC+8']) {
    test(
      'ICS accepts $alias plus trailing RRULE separator and infers term',
      () {
        final parsed = importScheduleText(
          [
            'BEGIN:VCALENDAR',
            'BEGIN:VEVENT',
            'DTSTART;TZID=$alias:20260908T211000',
            'DTEND;TZID=$alias:20260908T215000',
            'SUMMARY:晚课',
            'RRULE:FREQ=WEEKLY;INTERVAL=2;COUNT=3;',
            'END:VEVENT',
            'END:VCALENDAR',
          ].join('\n'),
          _term(),
        );
        expect(parsed.suggestedTerm!.monday, DateTime.utc(2026, 9, 7));
        expect(parsed.suggestedTerm!.slots.last.start, 1270);
        expect(parsed.suggestedTerm!.slots.last.end, 1310);
        expect(parsed.courses.single.firstSlot, 11);
        expect(_meetings(parsed.courses), {1, 3, 5});
        expect(
          planScheduleImport(
            Schedule(_term(), []),
            parsed,
            useSuggestion: true,
          ).changes,
          contains(contains('开学日期')),
        );
      },
    );
  }

  test(
    'ICS maps an interior gap to the nearest slot and reports malformed events',
    () {
      final parsed = importScheduleText('''
BEGIN:VCALENDAR
BEGIN:VEVENT
DTSTART:20261124T084700
DTEND:20261124T085200
SUMMARY:讲座
END:VEVENT
BEGIN:VEVENT
DTSTART:20261124T080000
DTEND:20261124T084500
SUMMARY:异常
RRULE:FREQ=MONTHLY
END:VEVENT
END:VCALENDAR''', _term());
      expect(parsed.courses.single.firstSlot, 1);
      expect(parsed.skipped, 1);
      expect(parsed.reasons.single, contains('异常'));
    },
  );

  test('automatically extends 10 periods, week 20 and weekend visibility', () {
    final term = _term();
    final source = importScheduleText(
      jsonEncode([_course(day: 6, slot: 12, week: 24)]),
      term,
    );
    final plan = planScheduleImport(
      Schedule(term, []),
      source,
      useSuggestion: true,
    );
    expect(plan.schedule.term.slots.length, 12);
    expect(plan.schedule.term.slots[9], same(term.slots.last));
    expect(
      plan.schedule.term.slots[10].start,
      greaterThanOrEqualTo(term.slots.last.end),
    );
    expect(plan.schedule.term.slots[11].end, lessThan(1440));
    expect(plan.schedule.term.weeks, 24);
    expect(plan.schedule.term.showWeekends, isTrue);
    expect(plan.schedule.coursesFor(24, day: 6).single.firstSlot, 12);
    expect(plan.changes.length, 3);
  });

  test('merging an earlier date preserves saved courses and flips parity', () {
    final current = _term();
    final old = Course(
      title: '原有课程',
      day: 1,
      firstSlot: 1,
      lastSlot: 1,
      firstWeek: 1,
      lastWeek: 5,
      pattern: WeekPattern.odd,
    );
    final candidate = importScheduleText(
      jsonEncode({
        'term': {'startDate': '2026-11-16'},
        'courses': [_course()],
      }),
      current,
    );
    final plan = planScheduleImport(
      Schedule(current, [old]),
      candidate,
      useSuggestion: true,
    );
    final migrated = plan.schedule.courses.first;
    expect(migrated.id, old.id);
    expect(migrated.pattern, WeekPattern.even);
    expect(
      plan.schedule.term.dateFor(migrated.firstWeek, migrated.day),
      current.monday,
    );
  });

  test('retains a previously occupied earlier Monday and dates imported relative weeks', () {
    final current = TermSettings(
      startDate: DateTime(2026, 11, 24),
      weeks: _term().weeks,
      slots: _term().slots,
      showWeekends: false,
    );
    final old = Course.fromJson(_course(day: DateTime.tuesday));
    final candidate = importScheduleText(
      jsonEncode({
        'term': {'startDate': '2026-12-07'},
        'courses': [_course()],
      }),
      current,
    );
    final plan = planScheduleImport(
      Schedule(current, [old]),
      candidate,
      useSuggestion: true,
    );
    expect(plan.retainedEarlierMonday, isTrue);
    expect(plan.schedule.term.monday, current.monday);
    expect(plan.schedule.term.startDate, current.startDate);
    expect(plan.schedule.courses.last.firstWeek, 3);
  });

  test(
    'detects an imported start date change within the same calendar week',
    () {
      final current = _term();
      final imported = importScheduleText(
        jsonEncode({
          'term': {'startDate': '2026-11-26'},
          'courses': [_course(day: DateTime.thursday)],
        }),
        current,
      );
      final plan = planScheduleImport(
        Schedule(current, []),
        imported,
        useSuggestion: true,
      );
      expect(plan.schedule.term.monday, current.monday);
      expect(plan.schedule.term.startDate, DateTime.utc(2026, 11, 26));
      expect(plan.changes, contains('开学日期 2026-11-23 → 2026-11-26'));
    },
  );

  test('class token checksum and JSON as well as full backup preserve exchange formats', () {
    final data = CampusData.defaults(DateTime(2026, 11, 25));
    final schedule = Schedule(data.schedule.term, [Course.fromJson(_course())]);
    final token = ClassPack.encode(schedule);
    for (final text in [
      token,
      jsonEncode(ClassPack.toJson(schedule)),
      jsonEncode(data.copyWith(schedule: schedule).toJson()),
      jsonEncode({
        'courses': [_course()],
      }),
    ]) {
      expect(importScheduleText(text, _term()).courses.single.title, '大学英语');
    }
    final parts = token.split('.');
    final changed = '${parts[0]}.${parts[1]}.invalid';
    expect(() => importScheduleText(changed, _term()), throwsFormatException);
  });

  test(
    'discrete weeks produce the fewest exact runs without phantom dates',
    () {
      final weeks = {1, 3, 4, 5, 7};
      final grouped = groupTeachingWeeks(weeks);
      expect(grouped.length, 2);
      final visits = [
        for (final run in grouped)
          for (var week = run.first; week <= run.last; week++)
            if (run.pattern.includes(week)) week,
      ];
      expect(visits.toSet(), weeks);
      expect(visits.length, weeks.length);
    },
  );
}

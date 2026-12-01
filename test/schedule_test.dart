import 'dart:convert';

import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/features/schedule/ical_import.dart';
import 'package:campus_hub/features/schedule/schedule.dart';
import 'package:campus_hub/features/schedule/schedule_exchange.dart';
import 'package:campus_hub/features/parcels/parcel_models.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

TermSettings _term() => TermSettings(
  monday: DateTime.utc(2026, 9, 7),
  weeks: 8,
  slots: [LessonSlot(480, 525), LessonSlot(535, 580), LessonSlot(600, 645)],
  showWeekends: true,
);

Course _course(
  WeekPattern pattern, {
  String title = '高等数学',
  int first = 1,
  int last = 8,
}) => Course(
  title: title,
  room: 'A201',
  teacher: '王老师',
  day: 1,
  firstSlot: 1,
  lastSlot: 2,
  firstWeek: first,
  lastWeek: last,
  pattern: pattern,
);

String _calendar(String events) =>
    'BEGIN:VCALENDAR\r\nVERSION:2.0\r\n$events\r\nEND:VCALENDAR';

void main() {
  group('term and recurrence', () {
    test('computes civil teaching weeks and out-of-term bounds', () {
      final term = _term();
      expect(term.teachingWeek(DateTime(2026, 9, 6, 23, 59)), isNull);
      expect(term.teachingWeek(DateTime(2026, 9, 7)), 1);
      expect(term.teachingWeek(DateTime(2026, 9, 13, 23, 59)), 1);
      expect(term.teachingWeek(DateTime(2026, 9, 14)), 2);
      expect(term.teachingWeek(DateTime(2026, 11, 1)), 8);
      expect(term.teachingWeek(DateTime(2026, 11, 2)), isNull);
      expect(term.initiallyShownWeek(DateTime(2026, 9, 1)), 1);
      expect(term.initiallyShownWeek(DateTime(2026, 11, 3)), 8);
    });

    test('starts on any civil date while aligning weeks to Monday', () {
      final term = TermSettings(
        startDate: DateTime(2026, 9, 1, 14),
        monday: DateTime(2026, 9, 7),
        weeks: 2,
        slots: _term().slots,
        showWeekends: true,
      );
      expect(term.startDate, DateTime.utc(2026, 9, 1));
      expect(term.monday, DateTime.utc(2026, 8, 31));
      expect(term.teachingWeek(DateTime(2026, 8, 31)), isNull);
      expect(term.initiallyShownWeek(DateTime(2026, 8, 31)), 1);
      expect(term.teachingWeek(DateTime(2026, 9, 1)), 1);
      expect(term.teachingWeek(DateTime(2026, 9, 6)), 1);
      expect(term.teachingWeek(DateTime(2026, 9, 7)), 2);
      expect(term.teachingWeek(DateTime(2026, 9, 14)), isNull);
      expect(term.initiallyShownWeek(DateTime(2026, 9, 14)), 2);
      expect(term.dateFor(1, DateTime.monday), DateTime.utc(2026, 8, 31));
      expect(term.dateFor(1, DateTime.tuesday), DateTime.utc(2026, 9, 1));

      final json = term.toJson();
      expect(json['startDate'], '2026-09-01');
      expect(json['monday'], '2026-08-31');
      expect(TermSettings.fromJson(json).toJson(), json);
      expect(TermSettings.fromJson({...json}..remove('monday')).toJson(), json);
      expect(
        () => TermSettings.fromJson({...json, 'monday': '2026-09-31'}),
        throwsFormatException,
      );
      expect(
        () => TermSettings.fromJson({...json, 'startDate': '2026-09-31'}),
        throwsFormatException,
      );

      final legacy = TermSettings.fromJson({...json}..remove('startDate'));
      expect(legacy.startDate, DateTime.utc(2026, 8, 31));
      expect(legacy.teachingWeek(legacy.startDate), 1);
      final sunday = TermSettings(
        monday: DateTime(2026, 3, 1),
        weeks: 2,
        slots: _term().slots,
        showWeekends: true,
      );
      expect(sunday.startDate, DateTime.utc(2026, 3, 1));
      expect(sunday.monday, DateTime.utc(2026, 2, 23));
      expect(sunday.teachingWeek(DateTime(2026, 3, 2)), 2);
    });

    test('rejects invalid or missing dates and overlapping periods', () {
      expect(() => parseDate('2026-09-31'), throwsFormatException);
      expect(
        () => TermSettings(weeks: 4, slots: _term().slots, showWeekends: false),
        throwsArgumentError,
      );
      expect(
        () => TermSettings(
          monday: _term().monday,
          weeks: 4,
          slots: [LessonSlot(480, 540), LessonSlot(530, 570)],
          showWeekends: false,
        ),
        throwsFormatException,
      );
    });

    test('filters all, odd and even ranges and finds real conflicts', () {
      final odd = _course(WeekPattern.odd, first: 2, last: 7);
      final even = _course(WeekPattern.even, title: '大学英语');
      final all = _course(WeekPattern.all, title: '计算机');
      final schedule = Schedule(_term(), [odd, even, all]);
      expect(schedule.coursesFor(1), [all]);
      expect(schedule.coursesFor(2), containsAll([even, all]));
      expect(schedule.coursesFor(3), containsAll([odd, all]));
      expect(schedule.conflictsFor(odd), [all]);
      expect(odd.overlaps(even), isFalse);
      expect(
        odd.overlaps(_course(WeekPattern.all, first: 2, last: 2)),
        isFalse,
      );
    });

    test('rejects duplicate IDs and courses outside configured weeks', () {
      final course = _course(WeekPattern.all);
      expect(() => Schedule(_term(), [course, course]), throwsFormatException);
      expect(
        () => Schedule(_term(), [_course(WeekPattern.all, last: 9)]),
        throwsFormatException,
      );
    });
  });

  group('ICS', () {
    test('preserves a midweek start and skips dates before it', () {
      final term = TermSettings(
        startDate: DateTime(2026, 9, 1),
        weeks: 4,
        slots: _term().slots,
        showWeekends: false,
      );
      final imported = importIcalCompatible(
        _calendar('''
BEGIN:VEVENT
DTSTART:20260831T000000Z
DTEND:20260831T004500Z
SUMMARY:开学前
END:VEVENT
BEGIN:VEVENT
DTSTART:20260901T093000Z
DTEND:20260901T101500Z
SUMMARY:新学期晚课
END:VEVENT'''),
        term,
      );
      expect(imported.courses.single.title, '新学期晚课');
      expect(imported.courses.single.firstWeek, 1);
      expect(imported.term!.startDate, term.startDate);
      expect(imported.term!.monday, term.monday);
    });

    test('imports WakeUp exported room and teacher as separate fields', () {
      final text = _calendar(r'''
BEGIN:VEVENT
UID:WakeUpSchedule-example
DTSTART:20260907T000000Z
DTEND:20260907T014000Z
SUMMARY:大学英语
LOCATION:教学楼 A201 李老师
DESCRIPTION:第1 - 2节\n教学楼 A201\n李老师
RRULE:FREQ=WEEKLY;INTERVAL=1;UNTIL=20260914T160000Z
END:VEVENT''');
      final course = importIcal(text, _term()).single;
      expect([course.room, course.teacher], ['教学楼 A201', '李老师']);
      expect(
        [course.firstWeek, course.lastWeek, course.firstSlot, course.lastSlot],
        [1, 2, 1, 2],
      );
    });

    test('imports timezone, folded text, location and biweekly recurrence', () {
      final text = _calendar(r'''
BEGIN:VEVENT
UID:biweekly
DTSTART;TZID=Asia/Shanghai:20260907T080000
DTEND;TZID=Asia/Shanghai:20260907T094000
SUMMARY:高等
 数学
LOCATION:A楼\,201
X-TEACHER:王老师
RRULE:FREQ=WEEKLY;INTERVAL=2;COUNT=4
END:VEVENT''');
      final course = importIcal(text, _term()).single;
      expect(
        [course.title, course.room, course.teacher],
        ['高等数学', 'A楼,201', '王老师'],
      );
      expect([course.day, course.firstSlot, course.lastSlot], [1, 1, 2]);
      expect(
        [course.firstWeek, course.lastWeek, course.pattern],
        [1, 7, WeekPattern.odd],
      );
    });

    test('maps UTC, applies BYDAY, UNTIL, EXDATE and RDATE', () {
      final text = _calendar('''
BEGIN:VEVENT
UID:schedule
DTSTART:20260907T000000Z
DTEND:20260907T004500Z
SUMMARY:英语
RRULE:FREQ=WEEKLY;BYDAY=MO,WE;UNTIL=20260921T000000Z
EXDATE:20260914T000000Z
RDATE:20260927T000000Z
END:VEVENT''');
      final schedule = Schedule(_term(), importIcal(text, _term()));
      expect(schedule.coursesFor(1).map((course) => course.day), [1, 3]);
      expect(schedule.coursesFor(2).map((course) => course.day), [3]);
      expect(schedule.coursesFor(3).map((course) => course.day), [1, 7]);
      expect(schedule.coursesFor(4), isEmpty);
    });

    test('honors cancellation and moves an overridden occurrence', () {
      final text = _calendar('''
BEGIN:VEVENT
UID:repeated
DTSTART:20260907T080000
DTEND:20260907T084500
SUMMARY:实验
RRULE:FREQ=WEEKLY;COUNT=3
END:VEVENT
BEGIN:VEVENT
UID:repeated
RECURRENCE-ID:20260914T080000
STATUS:CANCELLED
END:VEVENT
BEGIN:VEVENT
UID:repeated
RECURRENCE-ID:20260921T080000
DTSTART:20260922T100000
DURATION:PT45M
SUMMARY:实验
END:VEVENT''');
      final schedule = Schedule(_term(), importIcal(text, _term()));
      expect(schedule.coursesFor(1).single.day, 1);
      expect(schedule.coursesFor(2), isEmpty);
      final moved = schedule.coursesFor(3).single;
      expect([moved.day, moved.firstSlot], [2, 3]);
    });

    test('ignores out-of-term dates and rejects unsupported recurrence', () {
      const event = '''
BEGIN:VEVENT
DTSTART:20260901T080000
DTEND:20260901T084500
SUMMARY:实验
END:VEVENT''';
      expect(importIcal(_calendar(event), _term()), isEmpty);
      final unsupported = event.replaceAll(
        'END:VEVENT',
        'RRULE:FREQ=MONTHLY\nEND:VEVENT',
      );
      expect(
        () => importIcal(_calendar(unsupported), _term()),
        throwsFormatException,
      );
    });
  });

  group('CSV and JSON', () {
    test('both generated templates are directly importable', () {
      for (final course in [
        importCourseCsv(csvTemplate).single,
        importCourseJson(jsonTemplate).single,
      ]) {
        expect([course.title, course.day, course.firstSlot], ['大学英语', 1, 1]);
      }
    });

    test('round-trips CSV quotes, commas, line breaks and optional encoding marker', () {
      final source = _course(WeekPattern.even, title: '实验, "实践"\n二组');
      final csv = exportCourseCsv(Schedule(_term(), [source]));
      expect(csv.codeUnitAt(0), 0xfeff);
      expect(
        importCourseCsv(csv).single.toJson(includeId: false),
        source.toJson(includeId: false),
      );
    });

    test('validates malformed data with no partial import', () {
      expect(
        () => importCourseCsv(
          'title,day,firstSlot,lastSlot,firstWeek,lastWeek\n"x,1,1,1,1,1',
        ),
        throwsFormatException,
      );
      expect(
        () => importCourseCsv(
          'title,day,firstSlot,lastSlot,firstWeek,lastWeek\nx,no,1,1,1,1',
        ),
        throwsFormatException,
      );
      expect(
        () => importCourseJson('[{"title":"Bad"}]'),
        throwsFormatException,
      );
    });
  });

  group('class pack and backup', () {
    final schedule = Schedule(_term(), [_course(WeekPattern.odd)]);

    test('text and JSON round-trip term, courses, colors and weekdays', () {
      final json = ClassPack.toJson(schedule);
      final token = ClassPack.encode(schedule);
      expect(token, matches(RegExp(r'^CH1\.[A-Za-z0-9_-]+\.[0-9a-f]{24}$')));
      expect(ClassPack.toJson(ClassPack.decode('  $token\n')), json);
      expect(
        ClassPack.toJson(ClassPack.fromJson(jsonDecode(jsonEncode(json)))),
        json,
      );
    });

    test('reads a legacy CH1 token and preserves a new midweek start in backups and shares', () {
      final json = ClassPack.toJson(schedule)
        ..['term'] = (schedule.term.toJson()..remove('startDate'));
      final bytes = utf8.encode(jsonEncode(json));
      final payload = base64Url.encode(bytes).replaceAll('=', '');
      final checksum = sha256.convert(bytes).toString().substring(0, 24);
      final restored = ClassPack.decode('CH1.$payload.$checksum');
      expect(ClassPack.toJson(restored), ClassPack.toJson(schedule));
      expect(restored.term.startDate, schedule.term.monday);
      final oldBackup = CampusData(schedule: schedule).toJson()
        ..['schedule'] = json;
      expect(
        CampusData.fromJson(oldBackup).toJson(),
        CampusData(schedule: schedule).toJson(),
      );

      final midweek = Schedule(
        TermSettings(
          startDate: DateTime(2026, 9, 9),
          weeks: schedule.term.weeks,
          slots: schedule.term.slots,
          showWeekends: true,
        ),
        schedule.courses,
      );
      expect(
        ClassPack.toJson(ClassPack.decode(ClassPack.encode(midweek))),
        ClassPack.toJson(midweek),
      );
      final backup = CampusData(schedule: midweek).toJson();
      expect(
        CampusData.fromJson(jsonDecode(jsonEncode(backup))).toJson(),
        backup,
      );
    });

    test('checks both text and JSON versions and rejects tampering', () {
      final token = ClassPack.encode(schedule);
      final parts = token.split('.');
      final checksum = parts[2];
      final altered =
          '${parts[0]}.${parts[1]}.${checksum.substring(0, 23)}${checksum.endsWith('0') ? '1' : '0'}';
      expect(() => ClassPack.decode(altered), throwsFormatException);
      expect(
        () => ClassPack.decode(token.replaceFirst('CH1', 'CH2')),
        throwsFormatException,
      );
      expect(
        () => ClassPack.fromJson(ClassPack.toJson(schedule)..['version'] = 2),
        throwsFormatException,
      );
    });

    test('full backup includes parcel records and the campus URL', () {
      final data = CampusData(
        schedule: schedule,
        campusCardUrl: 'https://ykt.scuec.edu.cn',
        parcels: const ParcelCenter.empty().addParsed([
          const ParsedParcel(
            code: 'A3-2-108',
            source: ParcelSource.manual,
            sourceLabel: '手动',
          ),
        ], now: DateTime(2026, 12, 1)),
      );
      final restored = CampusData.fromJson(
        jsonDecode(jsonEncode(data.toJson())),
      );
      expect(restored.toJson(), data.toJson());
      expect(restored.parcels.items.single.code, 'A3-2-108');
    });
  });
}

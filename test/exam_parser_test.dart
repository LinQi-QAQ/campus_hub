import 'dart:convert';

import 'package:campus_hub/core/app_info.dart';
import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/features/exams/exam_models.dart';
import 'package:campus_hub/features/exams/exam_parser.dart';
import 'package:campus_hub/features/exams/exam_portal_support.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 12, 5, 10);

CountdownEntry _entry(
  String title,
  int day, {
  int? start,
  int? end,
  String location = '',
  String seat = '',
  String note = '',
  CountdownSource source = CountdownSource.manual,
}) => CountdownEntry(
  title: title,
  date: DateTime(2026, 12, day, 22, 30),
  startMinute: start,
  endMinute: end,
  location: location,
  seat: seat,
  note: note,
  source: source,
  updatedAt: _now,
);

void main() {
  test(
    'exam backups preserve fields and skip malformed entries independently',
    () {
      final exam = _entry(
        '  模拟考试  ',
        20,
        start: 510,
        end: 630,
        location: '演示教室',
        seat: '07',
        note: '封闭考试',
      );
      final seed = CampusData.defaults(_now).copyWith(
        exams: ExamCenter(
          portalUrl: 'https://portal.example.invalid/exams',
          entries: [exam],
          lastSyncedAt: _now,
        ),
      );
      final json =
          jsonDecode(jsonEncode(seed.toJson())) as Map<String, dynamic>;
      final restored = CampusData.fromJson(json);
      expect(restored.toJson(), seed.toJson());
      expect(exam.date, DateTime(2026, 12, 20));
      expect(exam.title, '模拟考试');
      expect(exam.updatedAt.isUtc, isTrue);
      expect(exam.timeRangeLabel, '08:30–10:30');
      expect(exam.daysRemaining(_now), 15);
      expect(exam.isEnded(DateTime(2026, 12, 20, 10, 29)), isFalse);
      expect(exam.isEnded(DateTime(2026, 12, 20, 10, 30)), isTrue);
      expect(
        () => _entry('无效时间', 20, start: 600, end: 599),
        throwsFormatException,
      );
      expect(() => _entry('测' * 81, 20), throwsFormatException);
      final old = {...json}..remove('exams');
      expect(CampusData.fromJson(old).exams.entries, isEmpty);
      final broken = {
        ...json,
        'exams': {
          'portalUrl': 'javascript:0',
          'entries': [
            42,
            {...exam.toJson(), 'startMinute': 'invalid'},
            exam.toJson(),
          ],
        },
      };
      final safe = CampusData.fromJson(broken).exams;
      expect(safe.portalUrl, defaultExamPortalUrl);
      expect(safe.entries.single.id, exam.id);
    },
  );

  test('merge fills missing fields without replacing user data or conflating two sittings', () {
    final first = _entry('  Mock   Exam ', 20, location: '手动考场');
    final supplement = _entry(
      'mock exam',
      20,
      start: 510,
      end: 630,
      location: '系统考场',
      seat: '06',
      note: '闭卷',
      source: CountdownSource.portal,
    );
    final other = _entry('Mock Exam', 20, start: 700, end: 780);
    final old = _entry('已结束的考试', 4);
    final result = ExamCenter(
      entries: [old, first],
      now: _now,
    ).mergeImported([supplement, supplement, other], _now);
    expect((result.added, result.updated, result.skipped), (1, 1, 1));
    expect(result.center.lastSyncedAt, _now.toUtc());
    final completed = result.center.entries.first;
    expect(completed.id, first.id);
    expect(
      (completed.location, completed.seat, completed.note),
      ('手动考场', '06', '闭卷'),
    );
    expect(completed.startMinute, 510);
    expect(result.center.entries.last.id, old.id);
  });

  test('portal parses formatted and split dates from top page and same-origin frame payloads', () {
    final raw = jsonEncode({
      'tables': [
        {
          'headers': ['课程名称', '考试时间', '校区', '考场名称', '座位号', '考试形式'],
          'rows': [
            [
              '模拟数学',
              '2026/12/20(第16周 星期日) 08:30-10:30',
              '南湖',
              '南湖 15-411',
              '07',
              '闭卷',
            ],
            ['模拟英语', '2026-12-20(13:00-15:00)', '', '15-409', '02', '开卷'],
            ['重复表头', '考试时间', '校区', '考场名称', '座位号', '考试形式'],
            ['待定考试', '未安排', '', '', '', ''],
            ['', '', '', '', '', ''],
          ],
        },
        {
          'headers': ['课程名称', '日期', '成绩', '教室'],
          'rows': [
            ['非考试成绩行', '2026-12-22', '90', '15-311'],
          ],
        },
        {
          'headers': ['公告名称', '日期'],
          'rows': [
            ['模拟公告', '2026-12-21'],
          ],
        },
      ],
      'frames': [
        {
          'tables': [
            {
              'headers': ['Course', '考试日期', '时间', '考场', 'Seat', '备注'],
              'rows': [
                ['模拟线代', '2026年12月21日', '09:00~11:00', '15-410', '08', '带铅笔'],
              ],
            },
          ],
        },
      ],
    });
    final items = parseExamPortalPayload(jsonEncode(raw), now: _now);
    expect(items.map((e) => e.title), ['模拟数学', '模拟英语', '模拟线代']);
    expect(items.first.location, '南湖 15-411');
    expect(items.first.timeRangeLabel, '08:30–10:30');
    expect(items.last.timeRangeLabel, '09:00–11:00');
    expect(items.last.note, '带铅笔');
    expect(items.every((i) => i.source == CountdownSource.portal), isTrue);
    expect(parseExamPortalPayload('invalid', now: _now), isEmpty);
    expect(
      parseExamPortalPayload({
        'text': '考试科目：模拟考试\n考试日期：2026-12-19',
      }, now: _now).single.title,
      '模拟考试',
    );
  });

  test(
    'paste parses notices, dates near New Year and copied table columns',
    () {
      final entries = parseExamsFromText('''
考试科目：模拟数学
考试时间：12月20日 08:30-10:30
考试地点：演示教室；座位号：12

《模拟物理》考试安排：1月6日 09:00~11:00
考场：演示 B 区

课程名称	考试日期	时间	考场	座位号
模拟化学	2026-12-22	14:00-16:00	演示 C 区	05
''', now: _now);
      expect(entries.map((e) => e.title), ['模拟数学', '模拟化学', '模拟物理']);
      expect(entries.first.seat, '12');
      expect(entries.first.location, '演示教室');
      expect(entries.last.date, DateTime(2027, 1, 6));
      expect(entries.last.timeRangeLabel, '09:00–11:00');
      expect(parseExamsFromText('模拟考试 2026-02-31 08:30', now: _now), isEmpty);
      final unheaded = parseExamsFromText(
        '无表头模拟科目\t12月23日\t08:30\t10:30\t演示 D 区\t04',
        now: _now,
      ).single;
      expect(
        (unheaded.timeRangeLabel, unheaded.location, unheaded.seat),
        ('08:30–10:30', '演示 D 区', '04'),
      );
      final consecutive = parseExamsFromText(
        '相邻模拟甲\n12月20日 08:30\n考场 演示甲区\n相邻模拟乙\n12月21日 10:00\n教室 演示乙区',
        now: _now,
      );
      expect(consecutive.map((entry) => entry.title), ['相邻模拟甲', '相邻模拟乙']);
      expect(consecutive.map((entry) => entry.location), ['演示甲区', '演示乙区']);
    },
  );

  test('ICS uses campus time, preserves all-day events, and ignores cancelled events', () {
    final entries = parseExamsFromIcs(r'''
BEGIN:VCALENDAR
BEGIN:VEVENT
SUMMARY:模拟跨日考试
DTSTART:20261219T190000Z
DTEND:20261219T200000Z
LOCATION:教室 A\,B
DESCRIPTION:携带准考证
END:VEVENT
BEGIN:VEVENT
SUMMARY:模拟全天考试
DTSTART;VALUE=DATE:20261221
DTEND;VALUE=DATE:20261222
END:VEVENT
BEGIN:VEVENT
SUMMARY:模拟本地考试
DTSTART;TZID=PRC:20261222T083000
DTEND;TZID=GMT+8:20261222T103000
END:VEVENT
BEGIN:VEVENT
SUMMARY:模拟取消考试
DTSTART;TZID=UTC+8:20261222T150000
STATUS:CANCELLED
END:VEVENT
END:VCALENDAR
''', now: _now);
    expect(entries, hasLength(3));
    expect(entries.first.date, DateTime(2026, 12, 20));
    expect(entries.first.timeRangeLabel, '03:00–04:00');
    expect(entries.first.location, '教室 A,B');
    expect(entries.first.note, '携带准考证');
    expect(entries[1].timeRangeLabel, '全天');
    expect(entries.last.timeRangeLabel, '08:30–10:30');
    expect(
      () => parseExamsFromIcs('invalid', now: _now),
      throwsFormatException,
    );
  });

  test(
    'portal navigation and diagnostics keep private data and auth routes out',
    () {
      final site = Uri.parse(defaultExamPortalUrl);
      expect(canReadExamPortal(site, site), isTrue);
      expect(canReadExamPortal(Uri.parse(scuecPortalHomeUrl), site), isTrue);
      expect(
        canReadExamPortal(
          Uri.parse('https://webvpn.scuec.edu.cn/https/exams'),
          site,
        ),
        isTrue,
      );
      for (final url in [
        'https://id.scuec.edu.cn/authserver/login',
        'https://ssfw.scuec.edu.cn/cas/index',
        'https://ssfw.scuec.edu.cn/ssfw/home#login',
        'https://other.example.invalid/ssfw',
      ]) {
        expect(canReadExamPortal(Uri.parse(url), site), isFalse);
      }
      for (final url in [
        'javascript:alert(1)',
        'intent://open',
        'file:///private',
        'data:text/html,hi',
      ]) {
        expect(examPortalNavigationUri(url), isNull);
      }
      final script = examPortalExtractionScript(site.origin);
      expect(script, contains('contentDocument'));
      expect(script, isNot(contains('document.cookie')));
      expect(script, isNot(contains('localStorage')));
      final data = CampusData.defaults(_now).copyWith(
        exams: ExamCenter(
          portalUrl: 'https://private.example.invalid/exam',
          entries: [
            _entry('私密测试科目', 20, location: '私密测试考场', seat: 'TEST-SEAT'),
          ],
        ),
      );
      final diagnostics = formatDiagnostics(
        const AppRuntimeInfo(
          version: '1',
          buildNumber: '1',
          packageName: 'example',
          platform: 'Android',
        ),
        themeMode: data.preferences.themeMode,
        courseCount: data.schedule.courses.length,
      );
      for (final secret in [
        '私密测试科目',
        '私密测试考场',
        'TEST-SEAT',
        'private.example.invalid',
      ]) {
        expect(diagnostics, isNot(contains(secret)));
      }
    },
  );
}

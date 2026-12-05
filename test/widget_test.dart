import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/core/device_store.dart';
import 'package:campus_hub/features/schedule/schedule.dart';
import 'package:campus_hub/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore implements CampusStore {
  CampusData? data;

  @override
  Future<CampusData?> load() async => data;

  @override
  Future<void> save(CampusData data) async => this.data = data;
}

void main() {
  testWidgets(
    'week picker jumps to any week and swipe keeps the header and time indicator in sync',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var now = DateTime(2026, 9, 7, 8, 10);
      await tester.pumpWidget(CampusApp(store: _MemoryStore(), now: () => now));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, '周课表'));
      await tester.pumpAndSettle();
      final indicator = find.byKey(const ValueKey('current-time-indicator'));
      final firstSlot = find.byKey(const ValueKey('slot-1-1'));
      expect(indicator, findsOneWidget);
      final firstPosition = tester.getCenter(indicator);
      expect(
        firstPosition.dy - tester.getTopLeft(firstSlot).dy,
        closeTo(68 * 10 / 45, 1),
      );
      now = DateTime(2026, 9, 7, 8, 11);
      await tester.pump(const Duration(minutes: 1));
      expect(tester.getCenter(indicator).dy, greaterThan(firstPosition.dy));

      await tester.tap(find.text('第 1 周'));
      await tester.pumpAndSettle();
      expect(find.text('选择周次'), findsOneWidget);
      expect(find.text('回到第 1 周'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick-week-8')));
      await tester.pumpAndSettle();
      expect(find.text('第 8 周'), findsOneWidget);
      expect(indicator, findsNothing);
      final weekPages = find.byKey(const ValueKey('schedule-week-pages'));
      await tester.drag(weekPages, const Offset(-340, 0));
      await tester.pumpAndSettle();
      expect(find.text('第 9 周'), findsOneWidget);
      await tester.drag(weekPages, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(find.text('第 9 周'), findsOneWidget);
      await tester.tap(find.text('回到本周'));
      await tester.pumpAndSettle();
      expect(find.text('第 1 周'), findsOneWidget);
      expect(indicator, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  Future<_MemoryStore> openImport(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final store = _MemoryStore();
    await tester.pumpWidget(
      CampusApp(store: store, now: () => DateTime(2026, 11, 25)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, '设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入、分享与备份'));
    await tester.pumpAndSettle();
    expect(find.text('智能导入课表文件'), findsOneWidget);
    return store;
  }

  Future<void> paste(WidgetTester tester, String text) async {
    await tester.tap(find.text('粘贴课表文本 / JSON 导入'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), text);
    await tester.tap(find.text('识别课表'));
    await tester.pumpAndSettle();
  }

  for (final useKeyboard in [false, true]) {
    testWidgets(
      'saves September 1 through ${useKeyboard ? 'keyboard' : 'calendar'} entry',
      (tester) async {
        final store = _MemoryStore();
        await tester.pumpWidget(
          CampusApp(store: store, now: () => DateTime(2026, 9, 7)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(NavigationDestination, '设置'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, '学期与作息'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, '开学日期'));
        await tester.pumpAndSettle();
        final dialog = find.byType(DatePickerDialog);
        expect(find.text('选择开学日期'), findsOneWidget);
        if (useKeyboard) {
          await tester.tap(
            find.descendant(
              of: dialog,
              matching: find.byIcon(Icons.edit_outlined),
            ),
          );
          await tester.pumpAndSettle();
          await tester.enterText(
            find.descendant(of: dialog, matching: find.byType(TextFormField)),
            '2026/9/1',
          );
        } else {
          await tester.tap(
            find.descendant(of: dialog, matching: find.text('1')),
          );
          await tester.pumpAndSettle();
        }
        final ok = MaterialLocalizations.of(tester.element(dialog))
            .okButtonLabel;
        await tester.tap(find.descendant(of: dialog, matching: find.text(ok)));
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
        expect(find.textContaining('2026-09-01（周二）'), findsOneWidget);
        expect(
          find.textContaining('第 1 周按自然周计算（周一 2026-08-31 起）'),
          findsOneWidget,
        );
        final save = find.widgetWithText(FilledButton, '保存');
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(find.textContaining('2026-09-01 开学'), findsOneWidget);
        expect(store.data!.schedule.term.startDate, DateTime.utc(2026, 9, 1));
        expect(store.data!.schedule.term.monday, DateTime.utc(2026, 8, 31));

        await tester.tap(find.widgetWithText(NavigationDestination, '周课表'));
        await tester.pumpAndSettle();
        expect(find.text('第 2 周'), findsOneWidget);
        await tester.tap(find.byTooltip('上一周'));
        await tester.pumpAndSettle();
        expect(find.text('8月31日–9月6日'), findsOneWidget);
        expect(find.text('31日'), findsOneWidget);
        expect(find.text('1日'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('home countdown skips the Monday before a Tuesday opening', (
    tester,
  ) async {
    final now = DateTime(2026, 8, 31, 7);
    final term = TermSettings(
      startDate: DateTime(2026, 9, 1),
      weeks: 2,
      slots: [LessonSlot(480, 525)],
      showWeekends: false,
    );
    final store = _MemoryStore()
      ..data = CampusData(
        schedule: Schedule(term, [
          for (final (day, title) in [
            (DateTime.monday, '周一占位课'),
            (DateTime.tuesday, '周二开学课'),
          ])
            Course(
              title: title,
              day: day,
              firstSlot: 1,
              lastSlot: 1,
              firstWeek: 1,
              lastWeek: 1,
            ),
        ]),
      );
    await tester.pumpWidget(CampusApp(store: store, now: () => now));
    await tester.pumpAndSettle();
    expect(find.text('下一节课'), findsOneWidget);
    expect(find.text('周一占位课'), findsNothing);
    expect(find.text('周二开学课'), findsOneWidget);
    expect(find.text('1天1小时后开课'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'pasted import previews partial data and commits expanded term only upon confirmation',
    (tester) async {
      final store = await openImport(tester);
      const text =
          '[{"courseName":"夜间实验","day":"周六","sections":"11-12","weeks":"24周"},{}]';
      await paste(tester, text);
      expect(find.text('预览课表导入'), findsOneWidget);
      expect(find.text('跳过 1 条无效记录'), findsOneWidget);
      expect(find.text('• 每日节次 10 → 12'), findsOneWidget);
      expect(find.text('• 学期总周数 20 → 24'), findsOneWidget);
      expect(find.text('• 显示周末课程'), findsOneWidget);
      expect(store.data, isNull);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(store.data, isNull);
      await paste(tester, text);
      await tester.tap(find.widgetWithText(FilledButton, '导入'));
      await tester.pumpAndSettle();
      expect(store.data!.schedule.term.slots.length, 12);
      expect(store.data!.schedule.term.weeks, 24);
      expect(store.data!.schedule.term.showWeekends, isTrue);
      expect(store.data!.schedule.coursesFor(24, day: 6).single.title, '夜间实验');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'unknown JSON opens field mapping and imports the selected keys',
    (tester) async {
      final store = await openImport(tester);
      await paste(tester, '[{"A":"材料学","B":"周三","C":"1-2"}]');
      expect(find.text('自定义字段映射'), findsOneWidget);
      for (final (field, label) in [
        ('title', 'A · 材料学'),
        ('day', 'B · 周三'),
        ('slots', 'C · 1-2'),
      ]) {
        await tester.tap(find.byKey(ValueKey('import-field-$field')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }
      final preview = find.widgetWithText(FilledButton, '预览导入');
      await tester.ensureVisible(preview);
      await tester.pumpAndSettle();
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(find.text('来源：自定义 JSON'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '导入'));
      await tester.pumpAndSettle();
      final course = store.data!.schedule.courses.single;
      expect(
        [course.title, course.day, course.firstSlot, course.lastSlot],
        ['材料学', 3, 1, 2],
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('suggested semester is optional before merging a WakeUp file', (
    tester,
  ) async {
    final store = await openImport(tester);
    await paste(tester, '''
{"name":"新学期"}
[{"node":1,"startTime":"09:00","endTime":"09:45"}]
{"startDate":"2026-09-07","maxWeek":18,"nodes":1}
[{"id":1,"courseName":"体育"}]
[{"id":1,"day":1,"startNode":1,"step":1,"startWeek":1,"endWeek":4}]
''');
    expect(find.text('来源：WakeUp 课程表'), findsOneWidget);
    expect(find.textContaining('2026-09-07'), findsOneWidget);
    await tester.tap(find.widgetWithText(CheckboxListTile, '采用文件中的学期和作息'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2026-09-07'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, '导入'));
    await tester.pumpAndSettle();
    expect(store.data!.schedule.term.monday, DateTime.utc(2026, 11, 23));
    expect(store.data!.schedule.term.slots.length, 10);
    expect(store.data!.schedule.courses.single.title, '体育');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('three tabs and course add, conflict, reopen and delete', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final store = _MemoryStore();
    final now = DateTime(2026, 9, 7, 8, 10);
    Future<void> openApp() async {
      await tester.pumpWidget(CampusApp(store: store, now: () => now));
      await tester.pumpAndSettle();
    }

    Future<void> tab(String label) async {
      await tester.tap(find.widgetWithText(NavigationDestination, label));
      await tester.pumpAndSettle();
    }

    Future<void> saveCourse() async {
      await tester.ensureVisible(find.text('保存'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
    }

    Finder course(String name) => find.byWidgetPredicate(
      (widget) =>
          widget is Tooltip && widget.message?.split(' · ').first == name,
    );

    await openApp();
    expect(find.text('今日课表'), findsOneWidget);
    expect(find.text('校园一卡通'), findsOneWidget);
    await tab('设置');
    expect(find.text('学期与作息'), findsOneWidget);
    await tester.tap(find.text('导入、分享与备份'));
    await tester.pumpAndSettle();
    expect(find.text('导入 ICS'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tab('周课表');
    expect(find.text('第 1 周'), findsOneWidget);
    await tester.tap(find.byTooltip('下一周'));
    await tester.pumpAndSettle();
    expect(find.text('第 2 周'), findsOneWidget);
    await tester.tap(find.text('回到本周'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('slot-1-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '大学英语');
    await tester.enterText(find.byType(TextField).at(1), '教学楼 A201');
    await saveCourse();
    expect(store.data?.schedule.courses.single.title, '大学英语');
    expect(course('大学英语'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('slot-1-2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '高等数学');
    await tester.enterText(find.byType(TextField).at(3), '1');
    await saveCourse();
    expect(find.text('课程时间冲突'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(store.data?.schedule.courses.length, 1);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tab('首页');
    expect(find.text('正在上课'), findsOneWidget);
    expect(find.text('教室 · 教学楼 A201'), findsOneWidget);
    expect(find.text('距下课还有 35分0秒'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await openApp();
    await tab('周课表');
    await tester.tap(course('大学英语'));
    await tester.pumpAndSettle();
    expect(find.text('课程详情'), findsOneWidget);
    await tester.tap(find.byTooltip('删除课程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(store.data?.schedule.courses, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a manual parcel persists and appears on the home card', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final store = _MemoryStore();
    await tester.pumpWidget(CampusApp(store: store));
    await tester.pumpAndSettle();
    final buttons = find.text('手动添加');
    await tester.ensureVisible(buttons.first);
    await tester.pumpAndSettle();
    await tester.tap(buttons.first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '取件码'), '12-3-4058');
    final save = find.widgetWithText(FilledButton, '保存');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(store.data?.parcels.items.single.code, '12-3-4058');
    expect(find.text('待取 1 件'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

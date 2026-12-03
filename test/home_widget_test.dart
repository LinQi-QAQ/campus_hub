import 'dart:convert';

import 'package:campus_hub/core/app_info.dart';
import 'package:campus_hub/core/app_settings.dart';
import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/core/campus_session.dart';
import 'package:campus_hub/core/device_store.dart';
import 'package:campus_hub/features/campus_card/campus_card.dart';
import 'package:campus_hub/features/home_widget/home_widget_bridge.dart';
import 'package:campus_hub/features/home_widget/home_widget_snapshot.dart';
import 'package:campus_hub/features/parcels/parcel_center_page.dart';
import 'package:campus_hub/features/parcels/parcel_identity_webview_page.dart';
import 'package:campus_hub/features/parcels/parcel_models.dart';
import 'package:campus_hub/features/schedule/schedule.dart';
import 'package:campus_hub/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _start = DateTime(2026, 12, 3, 7);

Course _course(
  String title,
  int day,
  int slot, {
  WeekPattern pattern = WeekPattern.all,
}) => Course(
  id: 'course-$title',
  title: title,
  day: day,
  firstSlot: slot,
  lastSlot: slot,
  firstWeek: 1,
  lastWeek: 4,
  room: '演示教室',
  teacher: '私密教师测试值',
  pattern: pattern,
);

CampusData _sample({bool badge = true}) => CampusData(
  schedule: Schedule(
    TermSettings(
      startDate: DateTime(2026, 11, 30),
      weeks: 4,
      slots: [LessonSlot(480, 540), LessonSlot(600, 660)],
      showWeekends: false,
    ),
    [
      _course('演示课程甲', DateTime.thursday, 1, pattern: WeekPattern.odd),
      _course('演示课程乙', DateTime.thursday, 2),
      _course('演示周五课程', DateTime.friday, 1),
      _course('演示双周课程', DateTime.monday, 1, pattern: WeekPattern.even),
    ],
  ),
  preferences: AppPreferences(
    showWidgetParcelBadge: badge,
    accentColor: AppAccentColor.sky,
    themeMode: AppThemeMode.dark,
  ),
  campusCard: CampusCardInfo(
    url: 'https://card.example.invalid/secret-settings',
    balance: 893527,
    holderName: '私密持卡人测试值',
    cardNumber: 'TEST-PRIVATE-CARD',
  ),
  parcels: const ParcelCenter.empty()
      .withSettings(
        ParcelSettings(
          identityCodeUrl: 'https://identity.example.invalid/private-route',
        ),
      )
      .addParsed([
        const ParsedParcel(
          code: '93-8246',
          station: '私密驿站测试值',
          source: ParcelSource.manual,
          sourceLabel: '演示通知原文',
        ),
      ], now: _start),
);

class _Store implements CampusStore {
  _Store(this.data);

  CampusData data;

  @override
  Future<CampusData> load() async => data;

  @override
  Future<void> save(CampusData next) async => data = next;
}

class _Bridge implements HomeWidgetBridge {
  _Bridge({this.coldAction, this.isSupported = true});

  CampusWidgetLaunchAction? coldAction;
  final List<String> snapshots = [];
  final List<CampusHomeWidgetKind> pins = [];
  bool pinAllowed = true;
  @override
  final bool isSupported;
  ValueChanged<CampusWidgetLaunchAction>? handler;

  Map<String, dynamic> get last =>
      jsonDecode(snapshots.last) as Map<String, dynamic>;

  @override
  Future<CampusWidgetLaunchAction?> consumeLaunchAction() async {
    final action = coldAction;
    coldAction = null;
    return action;
  }

  @override
  Future<bool> requestPinWidget(CampusHomeWidgetKind kind) async {
    pins.add(kind);
    return pinAllowed;
  }

  @override
  void setLaunchActionHandler(ValueChanged<CampusWidgetLaunchAction>? next) =>
      handler = next;

  @override
  Future<void> syncSnapshot(String payload) async => snapshots.add(payload);
}

class _Identity implements ParcelIdentityNavigator {
  int opened = 0;

  @override
  Future<void> open(
    BuildContext context, {
    required CampusSession session,
    required DateTime Function() now,
    String? initialStation,
  }) {
    opened++;
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(
          name: WebViewParcelIdentityNavigator.routeName,
        ),
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('模拟身份码')),
          body: TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const AlertDialog(title: Text('模拟授权提示')),
            ),
            child: const Text('显示测试提示'),
          ),
        ),
      ),
    );
  }
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _open(
  WidgetTester tester,
  _Store store,
  _Bridge bridge,
  _Identity identity,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    CampusApp(
      store: store,
      homeWidgetBridge: bridge,
      parcelIdentityNavigator: identity,
      now: () => _start,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('rolling snapshot handles civil dates, week parity, fields and private data', () {
    final snapshot = buildHomeWidgetSnapshot(_sample(badge: false), _start);
    final payload = snapshot.toJson();
    expect(
      payload.keys,
      unorderedEquals(['version', 'generatedAtMs', 'theme', 'parcels', 'days']),
    );
    expect(payload['version'], 1);
    expect(payload['generatedAtMs'], _start.millisecondsSinceEpoch);
    expect(payload['parcels'], {'showBadge': false, 'pendingCount': 1});
    expect(payload['theme'], {
      'accentLightArgb': AppAccentColor.sky.lightArgb,
      'accentDarkArgb': AppAccentColor.sky.darkArgb,
      'themeMode': 'dark',
    });
    expect(snapshot.days, hasLength(14));
    expect(snapshot.days.first.date, '2026-12-03');
    expect(snapshot.days.last.date, '2026-12-16');
    expect(snapshot.days.first.label, '12月3日 周四 · 第1周');
    expect(snapshot.days.first.lessons.map((lesson) => lesson.title), [
      '演示课程甲',
      '演示课程乙',
    ]);
    expect(snapshot.days[4].weekLabel, '第2周');
    expect(snapshot.days[4].lessons.single.title, '演示双周课程');
    expect(snapshot.days[7].lessons.single.title, '演示课程乙');
    final encoded = jsonEncode(payload);
    for (final secret in [
      '893527',
      '私密持卡人测试值',
      'TEST-PRIVATE-CARD',
      '93-8246',
      '私密驿站测试值',
      '演示通知原文',
      '私密教师测试值',
      'private-route',
      'secret-settings',
    ]) {
      expect(encoded, isNot(contains(secret)));
    }
  });

  test('daily projection bounds both lesson count and text length', () {
    final data = _sample();
    final schedule = Schedule(data.schedule.term, [
      for (var i = 0; i < 14; i++)
        Course(
          id: 'synthetic-$i',
          title: '测' * 60,
          room: '室' * 40,
          day: DateTime.thursday,
          firstSlot: 1,
          lastSlot: 1,
          firstWeek: 1,
          lastWeek: 4,
        ),
    ]);
    final day = buildHomeWidgetSnapshot(
      data.copyWith(schedule: schedule),
      _start,
    ).days.first;
    expect(day.lessons, hasLength(12));
    expect(day.lessons.first.title.runes, hasLength(48));
    expect(day.lessons.first.room.runes, hasLength(32));
  });

  test('resolver distinguishes current, next, tomorrow, ended and empty', () {
    final snapshot = buildHomeWidgetSnapshot(_sample(), _start);
    HomeWidgetState state(int day, int hour, [int minute = 0]) =>
        resolveHomeWidgetState(snapshot, DateTime(2026, 12, day, hour, minute));
    expect(state(3, 7).status, HomeWidgetLessonStatus.next);
    expect(state(3, 8).status, HomeWidgetLessonStatus.inClass);
    expect(state(3, 8).current?.title, '演示课程甲');
    expect(state(3, 8).next?.title, '演示课程乙');
    expect(state(3, 9).status, HomeWidgetLessonStatus.next);
    expect(state(3, 12).status, HomeWidgetLessonStatus.tomorrow);
    expect(state(3, 12).lesson?.title, '演示周五课程');
    expect(state(4, 12).status, HomeWidgetLessonStatus.finished);
    expect(state(5, 8).status, HomeWidgetLessonStatus.noClass);
    expect(state(6, 16).status, HomeWidgetLessonStatus.tomorrow);
    expect(state(7, 7).today?.date, '2026-12-07');
    expect(state(18, 12).today, isNull);
  });

  test(
    'widget preference round trips and diagnostics exclude forecast data',
    () {
      final data = _sample(badge: false);
      expect(
        AppPreferences.fromJson(data.preferences.toJson())
            .showWidgetParcelBadge,
        isFalse,
      );
      expect(AppPreferences.fromJson({}).showWidgetParcelBadge, isTrue);
      expect(
        AppPreferences.fromJson({'showWidgetParcelBadge': 'false'})
            .showWidgetParcelBadge,
        isTrue,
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
      expect(diagnostics, isNot(contains(data.schedule.courses.first.title)));
      expect(diagnostics, isNot(contains('演示教室')));
      expect(diagnostics, isNot(contains('pendingCount')));
      expect(diagnostics, isNot(contains('generatedAtMs')));
    },
  );

  testWidgets(
    'controller deduplicates projections and refreshes on a time boundary',
    (tester) async {
      final store = _Store(_sample());
      final session = CampusSession(store, store.data);
      final bridge = _Bridge();
      var now = _start;
      final controller = HomeWidgetController(
        session: session,
        bridge: bridge,
        now: () => now,
        onLaunchAction: (_) {},
      );
      await controller.sync();
      expect(bridge.snapshots, hasLength(1));
      now = now.add(const Duration(minutes: 3));
      await session.update(
        (data) => data.copyWith(campusCard: CampusCardInfo(balance: 688)),
      );
      await controller.sync();
      expect(bridge.snapshots, hasLength(1));
      now = DateTime(2026, 12, 3, 8);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await controller.sync();
      expect(bridge.snapshots, hasLength(2));
      now = DateTime(2026, 12, 4, 8);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await controller.sync();
      expect(bridge.snapshots, hasLength(3));
      expect((bridge.last['days'] as List).first['date'], '2026-12-04');
      controller.dispose();
      session.dispose();
      expect(bridge.handler, isNull);
    },
  );

  testWidgets(
    'settings previews pin both sizes, falls back and refreshes badge data',
    (tester) async {
      final bridge = _Bridge();
      final store = _Store(_sample());
      await _open(tester, store, bridge, _Identity());
      await _tap(tester, find.widgetWithText(NavigationDestination, '设置'));
      await _tap(tester, find.text('桌面小组件'));
      expect(find.text('下节课与快递 4×2'), findsOneWidget);
      expect(find.text('今日课表 4×3'), findsOneWidget);
      expect(find.text('待取 1 件'), findsNWidgets(2));
      expect(find.text('演示课程甲'), findsNWidgets(2));
      final add = find.text('添加到桌面');
      await _tap(tester, add.first);
      expect(bridge.pins, [CampusHomeWidgetKind.nextLesson]);
      expect(find.byType(SnackBar), findsNothing);
      bridge.pinAllowed = false;
      await _tap(tester, add.last);
      expect(bridge.pins, CampusHomeWidgetKind.values);
      expect(find.textContaining('请返回手机桌面双指捏合'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(add.last)).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      await _tap(tester, find.text('桌面小组件显示待取快递数'));
      expect(store.data.preferences.showWidgetParcelBadge, isFalse);
      expect(bridge.last['parcels'], {'showBadge': false, 'pendingCount': 1});
      expect(find.text('待取 1 件'), findsNothing);
      final before = bridge.snapshots.length;
      await _tap(tester, find.text('立即同步刷新'));
      expect(bridge.snapshots, hasLength(before + 1));
      expect(find.text('已刷新桌面小组件'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'unsupported platforms keep the preview without invoking native widgets',
    (tester) async {
      final bridge = _Bridge(isSupported: false);
      await _open(tester, _Store(_sample()), bridge, _Identity());
      await _tap(tester, find.widgetWithText(NavigationDestination, '设置'));
      await _tap(tester, find.text('桌面小组件'));
      expect(find.text('下节课与快递 4×2'), findsOneWidget);
      expect(find.text('今日课表 4×3'), findsOneWidget);
      expect(find.text('添加到桌面'), findsNothing);
      expect(find.text('立即同步刷新'), findsNothing);
      expect(bridge.snapshots, isEmpty);
      expect(bridge.handler, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('cold and warm widget shortcuts reuse routes safely', (
    tester,
  ) async {
    final bridge = _Bridge(coldAction: CampusWidgetLaunchAction.parcels);
    final identity = _Identity();
    await _open(tester, _Store(_sample()), bridge, identity);
    expect(find.byType(ParcelCenterPage), findsOneWidget);
    bridge.handler!(CampusWidgetLaunchAction.parcels);
    await tester.pumpAndSettle();
    bridge.handler!(CampusWidgetLaunchAction.identity);
    await tester.pumpAndSettle();
    expect(find.text('模拟身份码'), findsOneWidget);
    bridge.handler!(CampusWidgetLaunchAction.identity);
    await tester.pumpAndSettle();
    expect(identity.opened, 1);
    await _tap(tester, find.text('显示测试提示'));
    bridge.handler!(CampusWidgetLaunchAction.parcels);
    await tester.pumpAndSettle();
    expect(find.text('模拟授权提示'), findsOneWidget);
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();
    bridge.handler!(CampusWidgetLaunchAction.home);
    await tester.pumpAndSettle();
    expect(find.byType(ParcelCenterPage), findsNothing);
    expect(find.text('模拟身份码'), findsNothing);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    expect(bridge.handler, isNull);
  });
}

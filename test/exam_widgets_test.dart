import 'dart:convert';

import 'package:campus_hub/core/app_settings.dart';
import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/core/campus_session.dart';
import 'package:campus_hub/core/device_store.dart';
import 'package:campus_hub/features/exams/exam_home_card.dart';
import 'package:campus_hub/features/exams/exam_models.dart';
import 'package:campus_hub/features/exams/exam_portal_webview_page.dart';
import 'package:campus_hub/features/schedule/schedule.dart';
import 'package:campus_hub/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
// This is the platform interface already installed by webview_flutter.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart'
    as web;

final _now = DateTime(2026, 12, 5, 8);
const _course = '模拟课表科目';

class _Store implements CampusStore {
  _Store(this.data);
  CampusData data;
  int writes = 0;
  @override
  Future<CampusData> load() async => data;
  @override
  Future<void> save(CampusData next) async {
    data = next;
    writes++;
  }
}

class _Portal implements ExamPortalNavigator {
  Uri? opened;
  @override
  Future<void> open(
    BuildContext context, {
    required CampusSession session,
    required DateTime Function() now,
  }) async {
    opened = Uri.parse(session.data.exams.portalUrl);
  }
}

Future<void> _open(
  WidgetTester tester,
  _Store store, {
  ExamPortalNavigator? portal,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    CampusApp(
      store: store,
      now: () => _now,
      examPortalNavigator: portal ?? _Portal(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

class _WebPlatform extends web.WebViewPlatform {
  late _WebController controller;

  @override
  web.PlatformWebViewController createPlatformWebViewController(
    web.PlatformWebViewControllerCreationParams params,
  ) => controller = _WebController(params);

  @override
  web.PlatformNavigationDelegate createPlatformNavigationDelegate(
    web.PlatformNavigationDelegateCreationParams params,
  ) => _WebDelegate(params);

  @override
  web.PlatformWebViewWidget createPlatformWebViewWidget(
    web.PlatformWebViewWidgetCreationParams params,
  ) => _WebWidget(params);
}

class _WebDelegate extends web.PlatformNavigationDelegate {
  _WebDelegate(super.params) : super.implementation();

  late web.PageEventCallback started;
  late web.PageEventCallback finished;
  late web.UrlChangeCallback changed;
  late web.NavigationRequestCallback navigate;
  late web.ProgressCallback progress;

  @override
  Future<void> setOnPageStarted(web.PageEventCallback callback) async =>
      started = callback;
  @override
  Future<void> setOnPageFinished(web.PageEventCallback callback) async =>
      finished = callback;
  @override
  Future<void> setOnUrlChange(web.UrlChangeCallback callback) async =>
      changed = callback;
  @override
  Future<void> setOnProgress(web.ProgressCallback callback) async =>
      progress = callback;
  @override
  Future<void> setOnNavigationRequest(
    web.NavigationRequestCallback callback,
  ) async => navigate = callback;
  @override
  Future<void> setOnWebResourceError(
    web.WebResourceErrorCallback callback,
  ) async {}
}

class _WebWidget extends web.PlatformWebViewWidget {
  _WebWidget(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

class _WebController extends web.PlatformWebViewController {
  _WebController(super.params) : super.implementation();

  late _WebDelegate delegate;
  String? url;
  int pageBacks = 0;
  final requests = <web.LoadRequestParams>[];
  final scripts = <String>[];

  void visit(String page) {
    url = page;
    delegate.started(page);
    delegate.changed(web.UrlChange(url: page));
    delegate.finished(page);
  }

  @override
  Future<void> setJavaScriptMode(web.JavaScriptMode mode) async {}
  @override
  Future<void> setOnPlatformPermissionRequest(
    void Function(web.PlatformWebViewPermissionRequest) onPermissionRequest,
  ) async {}
  @override
  Future<void> setPlatformNavigationDelegate(
    web.PlatformNavigationDelegate delegate,
  ) async => this.delegate = delegate as _WebDelegate;
  @override
  Future<void> loadRequest(web.LoadRequestParams request) async {
    requests.add(request);
    url = request.uri.toString();
    delegate.started(url!);
    delegate.progress(20);
  }

  @override
  Future<String?> currentUrl() async => url;
  @override
  Future<bool> canGoBack() async => true;
  @override
  Future<void> goBack() async => pageBacks++;
  @override
  Future<Object> runJavaScriptReturningResult(String script) async {
    scripts.add(script);
    return jsonEncode({
      'tables': [
        {
          'headers': ['课程名称', '考试时间', '考场', '座位号'],
          'rows': [
            ['网页模拟考试', '2026-12-20 08:30–10:30', '演示考场', '09'],
          ],
        },
      ],
    });
  }
}

void main() {
  testWidgets(
    'home displays the closest exams and the preference is independent',
    (tester) async {
      final data = CampusData.defaults(_now).copyWith(
        exams: ExamCenter(
          now: _now,
          entries: [
            for (final offset in [-1, 0, 1, 3, 5])
              CountdownEntry(
                title: '模拟日程 $offset',
                date: _now.add(Duration(days: offset)),
                updatedAt: _now,
                location: '演示考场',
                seat: '07',
              ),
          ],
        ),
      );
      final store = _Store(data);
      await _open(tester, store);
      expect(find.byType(ExamHomeCard), findsOneWidget);
      expect(find.text('今天'), findsOneWidget);
      expect(find.text('明天'), findsOneWidget);
      expect(find.text('还有 3 天'), findsOneWidget);
      expect(find.text('模拟日程 5'), findsNothing);
      expect(find.text('模拟日程 -1'), findsNothing);
      await _tap(tester, find.widgetWithText(NavigationDestination, '设置'));
      await _tap(tester, find.text('软件基本设置'));
      await _tap(tester, find.text('首页显示考试与倒计时卡片'));
      expect(store.data.preferences.showExamCard, isFalse);
      expect(store.data.preferences.showCountdownCard, isTrue);
      await _tap(tester, find.byType(BackButton));
      await _tap(tester, find.widgetWithText(NavigationDestination, '首页'));
      expect(find.byType(ExamHomeCard), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'course shortcut creates an exam, permits editing and confirms deletion',
    (tester) async {
      final base = CampusData.defaults(_now);
      final store = _Store(
        base.copyWith(
          preferences: const AppPreferences(showCountdownCard: false),
          schedule: Schedule(base.schedule.term, [
            for (final slot in [1, 2])
              Course(
                id: 'test-$slot',
                title: _course,
                day: DateTime.monday,
                firstSlot: slot,
                lastSlot: slot,
                firstWeek: 1,
                lastWeek: 12,
              ),
          ]),
        ),
      );
      await _open(tester, store);
      await _tap(tester, find.text('全部考程'));
      await _tap(tester, find.text('手动添加'));
      await _tap(tester, find.byType(DropdownButtonFormField<String>));
      await _tap(tester, find.text(_course).last);
      expect(
        tester.widget<TextField>(_field('日程名称')).controller?.text,
        _course,
      );
      await tester.enterText(_field('考场 / 地点'), '演示 A 区');
      await _tap(tester, find.text('保存日程'));
      expect(store.data.exams.entries.single.title, _course);
      expect(store.data.exams.entries.single.location, '演示 A 区');
      await _tap(tester, find.text(_course));
      await tester.enterText(_field('座位号'), '09');
      await _tap(tester, find.text('保存日程'));
      expect(store.data.exams.entries.single.seat, '09');
      await _tap(tester, find.text(_course));
      await _tap(tester, find.text('删除日程'));
      final dialog = find.byType(AlertDialog);
      await _tap(
        tester,
        find.descendant(of: dialog, matching: find.text('删除日程')),
      );
      expect(store.data.exams.entries, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('pasted exams only save the entries selected in the preview', (
    tester,
  ) async {
    final store = _Store(CampusData.defaults(_now));
    final portal = _Portal();
    await _open(tester, store, portal: portal);
    await _tap(tester, find.text('全部考程'));
    await _tap(tester, find.text('粘贴 / ICS 导入'));
    await tester.enterText(_field('考试通知或表格文本'), '''
考试科目：粘贴模拟甲
考试日期：2026-12-20

考试科目：粘贴模拟乙
考试日期：2026-12-21
''');
    await _tap(tester, find.text('识别并预览'));
    expect(store.writes, 0);
    await _tap(tester, find.widgetWithText(CheckboxListTile, '粘贴模拟乙'));
    await _tap(tester, find.text('确认导入 (1)'));
    expect(store.data.exams.entries.single.title, '粘贴模拟甲');
    await _tap(tester, find.byTooltip('教务入口设置'));
    await _tap(tester, find.text('信息门户'));
    await _tap(tester, find.text('保存入口'));
    await _tap(tester, find.text('从教务同步'));
    expect(portal.opened, Uri.parse(scuecPortalHomeUrl));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'web portal reads only business pages and confirms every import',
    (tester) async {
      final previous = web.WebViewPlatform.instance;
      final platform = _WebPlatform();
      web.WebViewPlatform.instance = platform;
      if (previous != null) {
        addTearDown(() => web.WebViewPlatform.instance = previous);
      }
      final store = _Store(CampusData.defaults(_now));
      final session = CampusSession(store, store.data);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => const WebViewExamPortalNavigator().open(
                  context,
                  session: session,
                  now: () => _now,
                ),
                child: const Text('打开测试教务'),
              ),
            ),
          ),
        ),
      );
      await _tap(tester, find.text('打开测试教务'));
      final view = platform.controller;
      expect(view.requests.single.headers, {
        'Cache-Control': 'no-cache',
        'Pragma': 'no-cache',
      });
      for (final url in [
        'javascript:alert(1)',
        'intent://open/x',
        'data:text/html,hi',
        'file:///tmp',
      ]) {
        final decision = await view.delegate.navigate(
          web.NavigationRequest(url: url, isMainFrame: true),
        );
        expect(decision, web.NavigationDecision.prevent);
      }
      view.visit('https://id.scuec.edu.cn/authserver/login');
      await tester.pump(const Duration(seconds: 3));
      await _tap(tester, find.text('同步本页考场'));
      expect(view.scripts, isEmpty);
      expect(store.writes, 0);
      view.visit('https://ssfw.scuec.edu.cn/ssfw/exams.do');
      await tester.pump(const Duration(milliseconds: 301));
      final preview = find.text('识别到 1 门考试 · 预览并导入');
      expect(preview, findsOneWidget);
      expect(view.scripts.first, contains('querySelectorAll(\'iframe\')'));
      expect(store.writes, 0);
      await _tap(tester, preview);
      await _tap(tester, find.text('确认导入 (1)'));
      expect(store.data.exams.entries.single.seat, '09');
      await _tap(tester, preview);
      await _tap(tester, find.text('确认导入 (1)'));
      expect(store.data.exams.entries, hasLength(1));
      await _tap(tester, find.byType(BackButton));
      expect(find.text('打开测试教务'), findsOneWidget);
      expect(view.pageBacks, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

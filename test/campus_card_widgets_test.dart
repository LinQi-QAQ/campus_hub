import 'dart:async';
import 'dart:convert';

import 'package:campus_hub/core/app_settings.dart';
import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/core/device_store.dart';
import 'package:campus_hub/features/campus_card/campus_card.dart';
import 'package:campus_hub/features/campus_card/campus_card_navigation.dart';
import 'package:campus_hub/features/campus_card/campus_card_parser.dart';
import 'package:campus_hub/features/campus_card/campus_card_refresh.dart';
import 'package:campus_hub/features/campus_card/campus_card_webview_page.dart';
import 'package:campus_hub/features/campus_card/campus_card_webview_support.dart';
import 'package:campus_hub/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart' show WebViewWidget;
// Test the production page using the platform interface already used by webview_flutter.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart'
    as web;

class _Store implements CampusStore {
  _Store(CampusData initial) : _json = jsonEncode(initial.toJson());
  String _json;
  int writes = 0;
  CampusData get data => CampusData.fromJson(jsonDecode(_json));

  @override
  Future<CampusData> load() async => data;

  @override
  Future<void> save(CampusData data) async {
    _json = jsonEncode(data.toJson());
    writes++;
  }
}

class _Browser implements CampusCardAdapter {
  final opened = <Uri>[];

  @override
  Future<bool> open(Uri site) async {
    opened.add(site);
    return true;
  }
}

class _RefreshAttempt {
  _RefreshAttempt(this.site, this.onSnapshot);

  final Uri site;
  final Future<void> Function(CampusCardSnapshot) onSnapshot;
  final result = Completer<CampusCardRefreshResult>();

  void finish(CampusCardRefreshState state, {CampusCardSnapshot? snapshot}) {
    result.complete(CampusCardRefreshResult(state, snapshot: snapshot));
  }
}

class _FakeRefresh extends CampusCardRefresher {
  _FakeRefresh({this.supported = true});

  final bool supported;
  final attempts = <_RefreshAttempt>[];
  int cancellations = 0;

  @override
  bool get isSupported => supported;

  @override
  Future<CampusCardRefreshResult> refresh(
    Uri site, {
    required Future<void> Function(CampusCardSnapshot) onSnapshot,
  }) {
    final attempt = _RefreshAttempt(site, onSnapshot);
    attempts.add(attempt);
    return attempt.result.future;
  }

  @override
  void cancel() {
    final attempt = attempts.lastOrNull;
    if (attempt != null && !attempt.result.isCompleted) {
      cancellations++;
      attempt.finish(CampusCardRefreshState.idle);
    }
  }
}

class _WebPage implements CampusCardNavigator {
  final visited = <Uri>[];

  @override
  Future<void> open(
    BuildContext context, {
    required Uri site,
    required CampusCardAdapter external,
    required Future<void> Function(CampusCardSnapshot) onSnapshot,
    required Future<void> Function() onClearSnapshot,
    VoidCallback? onLoginCacheCleared,
  }) {
    visited.add(site);
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('内置一卡通网页示例')),
          body: Column(
            children: [
              FilledButton(
                onPressed: () => onSnapshot(
                  parseCampusCardSnapshot(
                    '账户余额(元)\n13.40\n持卡人 王小明\n学号 202411111234\n账户状态 正常',
                  ),
                ),
                child: const Text('模拟网页快照'),
              ),
              TextButton(
                onPressed: onClearSnapshot,
                child: const Text('模拟清除首页缓存'),
              ),
              TextButton(
                onPressed: onLoginCacheCleared,
                child: const Text('模拟清除网页登录缓存'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final _now = DateTime(2026, 11, 29, 8, 42);
const _business = 'https://ykt.scuec.edu.cn/wechat/';
const _authentication = 'https://id.scuec.edu.cn/authserver/login?ticket=dummy';

Future<void> _open(
  WidgetTester tester,
  _Store store,
  CampusCardNavigator page,
  _Browser browser, {
  CampusCardRefresher? refresher,
  DateTime Function()? now,
}) async {
  final cardRefresher = refresher ?? _FakeRefresh(supported: false);
  if (refresher == null) addTearDown(cardRefresher.dispose);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    CampusApp(
      store: store,
      cardNavigator: page,
      cardRefresher: cardRefresher,
      adapter: browser,
      now: now ?? () => _now,
    ),
  );
  await tester.pumpAndSettle();
}

class _CardWebViewPlatform extends web.WebViewPlatform {
  late _CardWebView controller;

  @override
  web.PlatformWebViewController createPlatformWebViewController(
    web.PlatformWebViewControllerCreationParams params,
  ) => controller = _CardWebView(params);

  @override
  web.PlatformNavigationDelegate createPlatformNavigationDelegate(
    web.PlatformNavigationDelegateCreationParams params,
  ) => _CardNavigationDelegate(params);

  @override
  web.PlatformWebViewWidget createPlatformWebViewWidget(
    web.PlatformWebViewWidgetCreationParams params,
  ) => _CardWebViewWidget(params);
}

class _CardNavigationDelegate extends web.PlatformNavigationDelegate {
  _CardNavigationDelegate(super.params) : super.implementation();

  late web.PageEventCallback started;
  late web.PageEventCallback finished;
  web.ProgressCallback? progress;
  late web.UrlChangeCallback changed;
  late web.NavigationRequestCallback navigate;

  @override
  Future<void> setOnPageStarted(web.PageEventCallback callback) async =>
      started = callback;

  @override
  Future<void> setOnPageFinished(web.PageEventCallback callback) async =>
      finished = callback;

  @override
  Future<void> setOnProgress(web.ProgressCallback callback) async =>
      progress = callback;

  @override
  Future<void> setOnUrlChange(web.UrlChangeCallback callback) async =>
      changed = callback;

  @override
  Future<void> setOnNavigationRequest(
    web.NavigationRequestCallback callback,
  ) async => navigate = callback;

  @override
  Future<void> setOnHttpAuthRequest(
    web.HttpAuthRequestCallback callback,
  ) async {}

  @override
  Future<void> setOnWebResourceError(
    web.WebResourceErrorCallback callback,
  ) async {}
}

class _CardWebViewWidget extends web.PlatformWebViewWidget {
  _CardWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

class _CardWebView extends web.PlatformWebViewController {
  _CardWebView(super.params) : super.implementation();

  late _CardNavigationDelegate delegate;
  String? location;
  String visibleText = '姓名 王小明\n学号 202411111234\n卡状态 正常\n校园卡余额 0.00';
  bool hasHistory = true;
  int backCalls = 0;
  Map<String, String> lastHeaders = const {};
  final scripts = <String>[];

  void finishAt(String url) {
    location = url;
    delegate.started(url);
    delegate.changed(web.UrlChange(url: url));
    delegate.finished(url);
  }

  @override
  Future<void> setJavaScriptMode(web.JavaScriptMode mode) async {}

  @override
  Future<void> setOnPlatformPermissionRequest(
    void Function(web.PlatformWebViewPermissionRequest) callback,
  ) async {}

  @override
  Future<void> setOnJavaScriptAlertDialog(
    Future<void> Function(web.JavaScriptAlertDialogRequest) callback,
  ) async {}

  @override
  Future<void> setOnJavaScriptConfirmDialog(
    Future<bool> Function(web.JavaScriptConfirmDialogRequest) callback,
  ) async {}

  @override
  Future<void> setOnJavaScriptTextInputDialog(
    Future<String> Function(web.JavaScriptTextInputDialogRequest) callback,
  ) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    web.PlatformNavigationDelegate callback,
  ) async {
    delegate = callback as _CardNavigationDelegate;
  }

  @override
  Future<void> loadRequest(web.LoadRequestParams params) async {
    final url = params.uri.toString();
    lastHeaders = params.headers;
    location = url;
    delegate.started(url);
    delegate.progress?.call(20);
  }

  @override
  Future<String?> currentUrl() async => location;

  @override
  Future<bool> canGoBack() async => hasHistory;

  @override
  Future<void> goBack() async {
    backCalls++;
    finishAt(_authentication);
    finishAt(_business);
  }

  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async {
    scripts.add(javaScript);
    return 'campus-card:$visibleText';
  }
}

_CardWebViewPlatform _fakeWebView() {
  final previous = web.WebViewPlatform.instance;
  final platform = _CardWebViewPlatform();
  web.WebViewPlatform.instance = platform;
  if (previous != null) {
    addTearDown(() => web.WebViewPlatform.instance = previous);
  }
  return platform;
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

void _resumeApp(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}

void main() {
  testWidgets('default refresher is quiet when no WebView is registered', (
    tester,
  ) async {
    expect(web.WebViewPlatform.instance, isNull);
    final refresher = WebViewCampusCardRefresher();
    addTearDown(refresher.dispose);
    final store = _Store(CampusData.defaults(_now));
    await _open(tester, store, _WebPage(), _Browser(), refresher: refresher);
    expect(refresher.isSupported, isFalse);
    expect(
      (await refresher.refresh(
        Uri.parse(defaultCampusCardUrl),
        onSnapshot: (_) async => fail('Unexpected WebView sample'),
      )).state,
      CampusCardRefreshState.idle,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await _tap(tester, find.byTooltip('刷新余额'));
    expect(find.byType(WebViewWidget), findsNothing);
    expect(store.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'launch refresh updates cached amounts and refreshes on every reopen from background',
    (tester) async {
      final refresher = _FakeRefresh();
      addTearDown(refresher.dispose);
      var now = _now;
      final store = _Store(
        CampusData.defaults(now).copyWith(
          campusCard: CampusCardInfo(balance: 100, pendingBalance: 500),
        ),
      );
      await _open(
        tester,
        store,
        _WebPage(),
        _Browser(),
        refresher: refresher,
        now: () => now,
      );
      expect(refresher.attempts, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('刷新中'), findsOneWidget);
      expect(find.text('合计 ¥6.00'), findsOneWidget);
      final attempt = refresher.attempts.single;
      expect(attempt.site, Uri.parse(defaultCampusCardUrl));
      final snapshot = parseCampusCardSnapshot('卡余额：0.00\n过渡余额：68.50');
      final write = attempt.onSnapshot(snapshot);
      await tester.pump();
      await write;
      expect(find.text('卡余额 ¥0.00'), findsOneWidget);
      expect(find.text('过渡余额 ¥68.50'), findsOneWidget);
      expect(find.text('合计 ¥68.50'), findsOneWidget);
      expect(find.text('更新时间 2026-11-29 08:42'), findsOneWidget);
      attempt.finish(CampusCardRefreshState.updated, snapshot: snapshot);
      await tester.pumpAndSettle();
      expect(store.writes, 1);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('刷新中'), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(refresher.attempts, hasLength(1));

      _resumeApp(tester);
      await tester.pump();
      expect(refresher.attempts, hasLength(2));
      final secondSnapshot = parseCampusCardSnapshot('卡余额：5.00\n过渡余额：63.50');
      final secondWrite = refresher.attempts[1].onSnapshot(secondSnapshot);
      await tester.pump();
      await secondWrite;
      expect(find.text('卡余额 ¥5.00'), findsOneWidget);
      expect(find.text('过渡余额 ¥63.50'), findsOneWidget);
      refresher.attempts[1].finish(
        CampusCardRefreshState.updated,
        snapshot: secondSnapshot,
      );
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(refresher.attempts, hasLength(3));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(refresher.cancellations, 1);
    },
  );

  for (final hideService in [false, true]) {
    testWidgets(
      hideService
          ? 'hidden campus services suppress launch and resume refresh'
          : 'disabled automatic refresh suppresses launch and resume refresh',
      (tester) async {
        final refresher = _FakeRefresh();
        addTearDown(refresher.dispose);
        final store = _Store(
          CampusData.defaults(_now).copyWith(
            preferences: AppPreferences(showServiceSection: !hideService),
            campusCard: CampusCardInfo(autoRefreshOnLaunch: hideService),
          ),
        );
        await _open(
          tester,
          store,
          _WebPage(),
          _Browser(),
          refresher: refresher,
        );
        await tester.pump(const Duration(milliseconds: 500));
        _resumeApp(tester);
        await tester.pump();
        expect(refresher.attempts, isEmpty);
        if (!hideService) {
          await tester.tap(find.byTooltip('刷新余额'));
          await tester.pump();
          expect(refresher.attempts, hasLength(1));
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'expired login keeps balances and allows only explicit retries until login',
    (tester) async {
      final refresher = _FakeRefresh();
      addTearDown(refresher.dispose);
      var now = _now;
      final store = _Store(
        CampusData.defaults(now).copyWith(
          campusCard: CampusCardInfo(balance: 0, pendingBalance: 6850),
        ),
      );
      await _open(
        tester,
        store,
        _WebPage(),
        _Browser(),
        refresher: refresher,
        now: () => now,
      );
      await tester.pump(const Duration(milliseconds: 500));
      refresher.attempts.single.finish(CampusCardRefreshState.authRequired);
      await tester.pumpAndSettle();
      final expired = find.text('登录已过期，点击「查看更多」重新登录');
      expect(expired, findsOneWidget);
      expect(find.text('合计 ¥68.50'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      now = now.add(const Duration(minutes: 10));
      _resumeApp(tester);
      await tester.pump();
      expect(refresher.attempts, hasLength(1));

      await tester.tap(find.byTooltip('刷新余额'));
      await tester.pump();
      expect(refresher.attempts, hasLength(2));
      expect(expired, findsNothing);
      refresher.attempts.last.finish(CampusCardRefreshState.authRequired);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('查看更多'));
      now = now.add(const Duration(minutes: 10));
      _resumeApp(tester);
      await tester.pump();
      expect(refresher.attempts, hasLength(2));
      await _tap(tester, find.text('模拟网页快照'));
      await _tap(tester, find.byType(BackButton));
      expect(expired, findsNothing);
      expect(find.text('卡余额 ¥13.40'), findsOneWidget);
      expect(find.text('过渡余额 ¥68.50'), findsOneWidget);

      _resumeApp(tester);
      await tester.pump();
      expect(refresher.attempts, hasLength(3));
      refresher.attempts.last.finish(CampusCardRefreshState.authRequired);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('查看更多'));
      await _tap(tester, find.text('模拟清除网页登录缓存'));
      await _tap(tester, find.byType(BackButton));
      expect(expired, findsNothing);
      expect(find.text('过渡余额 ¥68.50'), findsOneWidget);

      _resumeApp(tester);
      await tester.pump();
      expect(refresher.attempts, hasLength(4));
      refresher.attempts.last.finish(CampusCardRefreshState.failed);
      await tester.pumpAndSettle();
      final failed = find.text('刷新失败，点击右上角重试或「查看更多」');
      expect(failed, findsOneWidget);
      expect(find.text('过渡余额 ¥68.50'), findsOneWidget);
      await _tap(tester, find.text('查看更多'));
      await _tap(tester, find.text('模拟网页快照'));
      await _tap(tester, find.byType(BackButton));
      expect(failed, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'changing the configured site cancels a refresh and blocks stale writes',
    (tester) async {
      final refresher = _FakeRefresh();
      addTearDown(refresher.dispose);
      final store = _Store(
        CampusData.defaults(_now)
            .copyWith(campusCard: CampusCardInfo(balance: 700)),
      );
      await _open(tester, store, _WebPage(), _Browser(), refresher: refresher);
      await tester.pump(const Duration(milliseconds: 500));
      final attempt = refresher.attempts.single;
      Future<void> tapWhileRefreshing(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      await tapWhileRefreshing(
        find.widgetWithText(NavigationDestination, '设置'),
      );
      await tapWhileRefreshing(find.text('校园一卡通设置'));
      await tester.enterText(
        _field('一卡通网址'),
        'https://new.example.invalid/card',
      );
      await tapWhileRefreshing(find.text('保存'));
      expect(refresher.cancellations, 1);
      await attempt.onSnapshot(parseCampusCardSnapshot('卡余额：99.00'));
      await tester.pumpAndSettle();
      expect(store.data.campusCard.url, 'https://new.example.invalid/card');
      expect(store.data.campusCard.balance, 700);
      expect(store.writes, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'opening the editor cancels in-flight refresh before a manual save',
    (tester) async {
      final refresher = _FakeRefresh();
      addTearDown(refresher.dispose);
      final store = _Store(CampusData.defaults(_now));
      await _open(tester, store, _WebPage(), _Browser(), refresher: refresher);
      await tester.pump(const Duration(milliseconds: 500));
      final attempt = refresher.attempts.single;
      final edit = find.text('编辑信息');
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(refresher.cancellations, 1);
      await tester.enterText(_field('余额（元）'), '3.50');
      await _tap(tester, find.text('保存'));
      await attempt.onSnapshot(parseCampusCardSnapshot('卡余额：99.00'));
      expect(store.data.campusCard.balance, 350);
      expect(store.writes, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'hidden WebView samples asynchronously and detaches on success, auth and timeout',
    (tester) async {
      final platform = _fakeWebView();
      final refresher = WebViewCampusCardRefresher();
      addTearDown(refresher.dispose);
      final store = _Store(CampusData.defaults(_now));
      final browser = _Browser();
      await _open(tester, store, _WebPage(), browser, refresher: refresher);
      final host = find.byType(WebViewWidget);
      expect(host, findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(host, findsOneWidget);
      expect(tester.getSize(host), const Size(2, 2));
      final view = platform.controller;
      expect(view.lastHeaders, campusCardNoCacheHeaders);
      final decision = await view.delegate.navigate(
        const web.NavigationRequest(url: 'alipay://launch', isMainFrame: true),
      );
      expect(decision, web.NavigationDecision.prevent);
      expect(browser.opened, isEmpty);
      view.visibleText = '卡余额：0.00\n过渡余额：0.00';
      view.finishAt(_business);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(host, findsOneWidget);
      view.visibleText = '卡余额：0.00\n过渡余额：68.50';
      await tester.pump(const Duration(milliseconds: 1000));
      expect(store.data.campusCard.pendingBalance, 6850);
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(host, findsNothing);
      expect(view.scripts, hasLength(4));

      final refresh = find.byTooltip('刷新余额');
      await tester.tap(refresh);
      await tester.pump();
      await tester.pump();
      expect(host, findsOneWidget);
      final ssoBounce = platform.controller;
      expect(ssoBounce.lastHeaders, campusCardNoCacheHeaders);
      // Silent CAS 302 redirect through id.scuec.edu.cn is allowed to return to business page.
      expect(
        await ssoBounce.delegate.navigate(
          const web.NavigationRequest(url: _authentication, isMainFrame: true),
        ),
        web.NavigationDecision.navigate,
      );
      ssoBounce.delegate.started(_authentication);
      expect(ssoBounce.scripts, isEmpty);
      expect(host, findsOneWidget);
      ssoBounce.visibleText = '卡余额：12.00\n过渡余额：30.00';
      ssoBounce.finishAt(_business);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(host, findsOneWidget);
      ssoBounce.visibleText = '卡余额：9.50\n过渡余额：32.50';
      await tester.pump(const Duration(milliseconds: 1000));
      expect(store.data.campusCard.balance, 950);
      expect(store.data.campusCard.pendingBalance, 3250);
      expect(host, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(host, findsNothing);
      expect(store.data.campusCard.balance, 950);
      expect(store.data.campusCard.pendingBalance, 3250);

      await tester.tap(refresh);
      await tester.pump();
      await tester.pump();
      expect(host, findsOneWidget);
      final stable = platform.controller;
      stable.visibleText = '卡余额：9.50\n过渡余额：32.50';
      stable.finishAt(_business);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(host, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();
      expect(host, findsNothing);
      expect(stable.scripts, hasLength(3));

      await tester.tap(refresh);
      await tester.pump();
      await tester.pump();
      expect(host, findsOneWidget);
      final authenticating = platform.controller;
      expect(
        await authenticating.delegate.navigate(
          const web.NavigationRequest(url: _authentication, isMainFrame: true),
        ),
        web.NavigationDecision.navigate,
      );
      authenticating.finishAt(_authentication);
      await tester.pumpAndSettle();
      expect(host, findsNothing);
      expect(authenticating.scripts, isEmpty);
      expect(find.text('登录已过期，点击「查看更多」重新登录'), findsOneWidget);

      await tester.tap(refresh);
      await tester.pump();
      await tester.pump();
      expect(host, findsOneWidget);
      await tester.pump(const Duration(seconds: 12));
      await tester.pumpAndSettle();
      expect(host, findsNothing);
      expect(find.text('合计 ¥42.00'), findsOneWidget);
      expect(find.text('刷新中'), findsNothing);
      final failed = find.text('刷新失败，点击右上角重试或「查看更多」');
      expect(failed, findsOneWidget);
      await tester.tap(refresh);
      await tester.pump();
      expect(failed, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'web back follows webpage history while both route back actions exit independently',
    (tester) async {
      final platform = _fakeWebView();
      await _open(
        tester,
        _Store(CampusData.defaults(_now)),
        const WebViewCampusCardNavigator(),
        _Browser(),
      );
      await _tap(tester, find.text('查看更多'));
      final first = platform.controller;
      expect(first.lastHeaders, campusCardNoCacheHeaders);
      final webBack = find.widgetWithIcon(IconButton, Icons.arrow_back_rounded);
      expect(tester.widget<IconButton>(webBack).onPressed, isNull);
      first.finishAt(_business);
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('网页后退'));
      expect(find.byType(CampusCardWebViewPage), findsOneWidget);
      expect(first.backCalls, 1);
      await _tap(tester, find.byType(BackButton));
      expect(find.byType(CampusCardWebViewPage), findsNothing);
      expect(first.backCalls, 1);

      await _tap(tester, find.text('查看更多'));
      final second = platform.controller;
      second.finishAt(_business);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(webBack).onPressed, isNotNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(CampusCardWebViewPage), findsNothing);
      expect(second.backCalls, 0);

      await _tap(tester, find.text('查看更多'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(CampusCardWebViewPage), findsNothing);
      expect(platform.controller.backCalls, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'later WebView samples replace an initial complete zero and cancel at auth',
    (tester) async {
      final platform = _fakeWebView();
      final store = _Store(CampusData.defaults(_now));
      await _open(
        tester,
        store,
        const WebViewCampusCardNavigator(),
        _Browser(),
      );
      await _tap(tester, find.text('查看更多'));
      final view = platform.controller;
      view.finishAt(_business);
      await tester.pump();
      expect(store.data.campusCard.balance, 0);
      expect(store.data.campusCard.isLow, isTrue);
      expect(store.writes, 1);
      await tester.pump(const Duration(milliseconds: 600));
      expect(store.writes, 1);
      view.visibleText =
          '姓名 王小明\n学号 202411111234\n卡状态 正常\n68\n.50\n电子钱包\n0.00\n补贴余额';
      await tester.pump(const Duration(milliseconds: 1000));
      expect(store.data.campusCard.balance, 6850);
      expect(store.data.campusCard.isLow, isFalse);
      expect(store.writes, 2);
      expect(view.scripts.length, 3);
      final script = view.scripts.first;
      expect(script, contains("querySelectorAll('iframe')"));
      expect(script, contains('page.origin !== expectedOrigin'));
      expect(script, contains('frame.contentWindow'));
      expect(script, isNot(contains('dummy')));
      expect(script, isNot(contains('document.cookie')));
      await _tap(tester, find.byTooltip('同步本页信息'));
      expect(find.text('已同步一卡通信息（余额 ¥68.50）'), findsOneWidget);
      expect(store.writes, 2);
      final count = view.scripts.length;
      view.finishAt(_authentication);
      await tester.pump(const Duration(seconds: 4));
      expect(view.scripts.length, count);
      await _tap(tester, find.byType(BackButton));
      expect(find.text('余额 ¥68.50'), findsOneWidget);
      expect(find.text('余额 ¥0.00'), findsNothing);
      expect(find.text('余额偏低'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a later transitional balance updates the sum and manual sync reports both amounts',
    (tester) async {
      final platform = _fakeWebView();
      final store = _Store(CampusData.defaults(_now));
      await _open(
        tester,
        store,
        const WebViewCampusCardNavigator(),
        _Browser(),
      );
      await _tap(tester, find.text('查看更多'));
      final view = platform.controller;
      view.visibleText = '卡余额：0.00\n过渡余额：0.00';
      view.finishAt(_business);
      await tester.pump();
      expect(store.data.campusCard.isLow, isTrue);
      view.visibleText = '0.00\n卡余额(元)\n68.50\n过渡余额(元)';
      await tester.pump(const Duration(milliseconds: 1600));
      expect(store.data.campusCard.balance, 0);
      expect(store.data.campusCard.pendingBalance, 6850);
      expect(store.data.campusCard.isLow, isFalse);

      final sync = find.byTooltip('同步本页信息');
      await _tap(tester, sync);
      expect(find.text('已同步一卡通信息（卡余额 ¥0.00，过渡余额 ¥68.50）'), findsOneWidget);
      final messenger = ScaffoldMessenger.of(
        tester.element(find.byType(CampusCardWebViewPage)),
      );
      messenger.removeCurrentSnackBar();
      await tester.pumpAndSettle();
      view.visibleText = '过渡余额：68.50';
      await _tap(tester, sync);
      expect(find.text('已同步一卡通信息（过渡余额 ¥68.50）'), findsOneWidget);
      messenger.removeCurrentSnackBar();
      await tester.pumpAndSettle();
      view.visibleText = '卡状态 正常';
      await _tap(tester, sync);
      expect(find.text('已同步本页识别到的一卡通信息'), findsOneWidget);

      await _tap(tester, find.byType(BackButton));
      expect(find.text('卡余额 ¥0.00'), findsOneWidget);
      expect(find.text('过渡余额 ¥68.50'), findsOneWidget);
      expect(find.text('合计 ¥68.50'), findsOneWidget);
      expect(find.text('余额偏低'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'home opens the injected internal route and persists its synchronized snapshot',
    (tester) async {
      final store = _Store(CampusData.defaults(_now));
      final page = _WebPage();
      final browser = _Browser();
      await _open(tester, store, page, browser);
      expect(find.text('校园一卡通'), findsOneWidget);
      expect(find.text('尚未同步余额'), findsOneWidget);
      await _tap(tester, find.text('查看更多'));
      expect(find.text('内置一卡通网页示例'), findsOneWidget);
      expect(page.visited, [Uri.parse(defaultCampusCardUrl)]);
      expect(browser.opened, isEmpty);
      await _tap(tester, find.text('模拟网页快照'));
      await _tap(tester, find.byType(BackButton));
      expect(find.text('余额 ¥13.40'), findsOneWidget);
      expect(find.text('王小明 · 2024****1234 · 正常'), findsOneWidget);
      expect(find.text('更新时间 2026-11-29 08:42'), findsOneWidget);
      final low = find.text('余额偏低');
      expect(
        tester.widget<Text>(low).style!.color,
        Theme.of(tester.element(low)).colorScheme.error,
      );
      expect(store.data.campusCard.cardNumber, '202411111234');
      expect(store.data.campusCard.updatedAt, _now.toUtc());
      await _tap(tester, find.text('浏览器打开'));
      expect(browser.opened, [Uri.parse(defaultCampusCardUrl)]);
      await _tap(tester, find.text('查看更多'));
      await _tap(tester, find.text('模拟清除首页缓存'));
      await _tap(tester, find.byType(BackButton));
      expect(find.text('尚未同步余额'), findsOneWidget);
      expect(store.data.campusCard.threshold, 2000);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'manual entry is persisted and clearing it keeps the threshold and URL',
    (tester) async {
      final initial = CampusData.defaults(_now)
          .copyWith(campusCardUrl: 'https://custom.example.invalid/card');
      final store = _Store(initial);
      await _open(tester, store, _WebPage(), _Browser());
      await _tap(tester, find.text('编辑信息'));
      await tester.enterText(_field('姓名'), '李四');
      await tester.enterText(_field('学号 / 卡号'), 'S987654321');
      await tester.enterText(_field('卡状态'), '冻结');
      await tester.enterText(_field('余额（元）'), '8.50');
      await tester.enterText(_field('低余额提醒阈值（元）'), '9.00');
      await _tap(tester, find.text('保存'));
      final updated = store.data.campusCard;
      expect(
        [updated.holderName, updated.cardNumber, updated.status],
        ['李四', 'S987654321', '冻结'],
      );
      expect(updated.balance, 850);
      expect(updated.threshold, 900);
      expect(updated.updatedAt, _now.toUtc());
      expect(find.text('余额 ¥8.50'), findsOneWidget);
      expect(find.text('余额偏低'), findsOneWidget);
      await _tap(tester, find.text('编辑信息'));
      await _tap(tester, find.text('清空卡面信息'));
      await _tap(tester, find.text('取消'));
      expect(store.data.campusCard.balance, 850);
      await _tap(tester, find.text('清空卡面信息'));
      await _tap(tester, find.widgetWithText(FilledButton, '清空卡面信息'));
      expect(find.text('尚未同步余额'), findsOneWidget);
      expect(store.data.campusCard.toJson(), updated.clearSnapshot().toJson());
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'transitional-only entry is displayed and an empty value clears it',
    (tester) async {
      final store = _Store(CampusData.defaults(_now));
      await _open(tester, store, _WebPage(), _Browser());
      final pending = _field('过渡余额（元）');
      await _tap(tester, find.text('编辑信息'));
      await tester.enterText(pending, '-68.50');
      await _tap(tester, find.text('保存'));
      expect(find.text('金额最多填写两位小数'), findsOneWidget);
      expect(store.writes, 0);
      await tester.enterText(pending, '68.50');
      await _tap(tester, find.text('保存'));
      expect(store.data.campusCard.pendingBalance, 6850);
      expect(store.data.campusCard.updatedAt, _now.toUtc());
      expect(find.text('过渡余额 ¥68.50'), findsOneWidget);
      expect(find.text('个人信息尚未同步'), findsOneWidget);
      expect(find.text('合计 ¥68.50'), findsNothing);
      expect(find.text('尚未同步余额'), findsNothing);

      await _tap(tester, find.text('编辑信息'));
      expect(tester.widget<TextField>(pending).controller!.text, '68.50');
      await tester.enterText(pending, '');
      await _tap(tester, find.text('保存'));
      expect(store.data.campusCard.pendingBalance, isNull);
      expect(store.data.campusCard.updatedAt, isNull);
      expect(find.text('尚未同步余额'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'settings restore default site and save a threshold without discarding the existing snapshot',
    (tester) async {
      final initial = CampusCardInfo(
        url: 'https://custom.example.invalid/card',
        holderName: '王五',
        balance: 1900,
        pendingBalance: 6800,
        threshold: 1500,
        updatedAt: _now,
      );
      final store = _Store(
        CampusData.defaults(_now).copyWith(campusCard: initial),
      );
      await _open(tester, store, _WebPage(), _Browser());
      await _tap(tester, find.widgetWithText(NavigationDestination, '设置'));
      await _tap(tester, find.text('校园一卡通设置'));
      await _tap(tester, find.text('恢复默认网址'));
      await _tap(tester, find.text('打开软件时自动刷新余额'));
      await tester.enterText(_field('低余额提醒阈值（元）'), '25.25');
      await _tap(tester, find.text('保存'));
      final card = store.data.campusCard;
      expect(
        card.toJson(),
        initial
            .withSettings(
              url: defaultCampusCardUrl,
              threshold: 2525,
              autoRefreshOnLaunch: false,
            )
            .toJson(),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:campus_hub/core/app_info.dart';
import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/core/campus_session.dart';
import 'package:campus_hub/core/device_store.dart';
import 'package:campus_hub/core/ui.dart' show campusBase;
import 'package:campus_hub/features/parcels/parcel_brightness.dart';
import 'package:campus_hub/features/parcels/parcel_identity_code.dart';
import 'package:campus_hub/features/parcels/parcel_identity_native_card.dart';
import 'package:campus_hub/features/parcels/parcel_identity_webview_page.dart';
import 'package:campus_hub/features/parcels/parcel_models.dart';
import 'package:campus_hub/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
// The platform interface is already installed by webview_flutter.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart'
    as web;

final _now = DateTime(2026, 12, 1, 23);
const _north = '北区统一驿站';
const _south = '南区菜鸟驿站';
const _fixturePng =
    'iVBORw0KGgoAAAANSUhEUgAAAHgAAAAwCAAAAAD/BOEPAAAAN0lEQVR4nO3NwQkAQAgDwfTftIcgcg34m4WQ56S29HJ9vwYGg8FgMBgMBoPBYDAYDAaDwWDw9ACWm2JjW0ixWQAAAABJRU5ErkJggg==';
const _fixtureCode = 'DEMO-ONLY-1234';
const _fixtureCodeDisplay = 'DEMO ONLY 1234';
const _fixtureDataUri = 'data:image/png;base64,$_fixturePng';

String _readyProbe([String text = _fixtureCode]) => jsonEncode({
  'status': 'ready',
  'barcode': _fixtureDataUri,
  'codeText': text,
  'hint': '有效 00:48',
});

ParcelIdentitySnapshot _fixtureSnapshot() =>
    parseParcelIdentityProbe(_readyProbe(), now: _now).snapshot!;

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

class _Brightness implements ScreenBrightnessBoost {
  final calls = <bool>[];

  @override
  Future<void> setMaxBrightness(bool enabled) async => calls.add(enabled);
}

class _IdentityNavigator implements ParcelIdentityNavigator {
  final opened = <String?>[];
  final brightness = _Brightness();

  @override
  Future<void> open(
    BuildContext context, {
    required CampusSession session,
    required DateTime Function() now,
    String? initialStation,
  }) {
    opened.add(initialStation);
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ParcelIdentityPage(
          session: session,
          now: now,
          brightness: brightness,
          initialStation: initialStation,
          webContent: ParcelIdentityNativeCard(
            snapshot: _fixtureSnapshot(),
            failed: false,
            boosted: false,
            onRefresh: null,
            onShowWeb: null,
            onLogin: null,
            onUseAlternate: null,
          ),
        ),
      ),
    );
  }
}

ParsedParcel _parcel(String code, String station) => ParsedParcel(
  code: code,
  station: station,
  source: ParcelSource.manual,
  sourceLabel: '手动',
);

class _IdentityWebPlatform extends web.WebViewPlatform {
  late _IdentityWebView controller;
  int created = 0;

  @override
  web.PlatformWebViewController createPlatformWebViewController(
    web.PlatformWebViewControllerCreationParams params,
  ) {
    created++;
    return controller = _IdentityWebView(params);
  }

  @override
  web.PlatformNavigationDelegate createPlatformNavigationDelegate(
    web.PlatformNavigationDelegateCreationParams params,
  ) => _IdentityWebDelegate(params);

  @override
  web.PlatformWebViewWidget createPlatformWebViewWidget(
    web.PlatformWebViewWidgetCreationParams params,
  ) => _IdentityWebWidget(params);
}

class _IdentityWebDelegate extends web.PlatformNavigationDelegate {
  _IdentityWebDelegate(super.params) : super.implementation();

  late web.PageEventCallback started;
  late web.PageEventCallback finished;
  late web.UrlChangeCallback changed;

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
  Future<void> setOnProgress(web.ProgressCallback callback) async {}

  @override
  Future<void> setOnNavigationRequest(
    web.NavigationRequestCallback callback,
  ) async {}

  @override
  Future<void> setOnWebResourceError(
    web.WebResourceErrorCallback callback,
  ) async {}
}

class _IdentityWebWidget extends web.PlatformWebViewWidget {
  _IdentityWebWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

class _IdentityWebView extends web.PlatformWebViewController {
  _IdentityWebView(super.params) : super.implementation();

  late _IdentityWebDelegate delegate;
  String? current;
  String payload = '{"status":"loading"}';
  final probedPages = <String>[];
  final scripts = <String>[];
  final requests = <String>[];

  void visit(String url) {
    current = url;
    delegate.started(url);
    delegate.changed(web.UrlChange(url: url));
    delegate.finished(url);
  }

  void changeHistory(String url) {
    current = url;
    delegate.changed(web.UrlChange(url: url));
  }

  @override
  Future<void> setJavaScriptMode(web.JavaScriptMode mode) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    web.PlatformNavigationDelegate delegate,
  ) async => this.delegate = delegate as _IdentityWebDelegate;

  @override
  Future<void> loadRequest(web.LoadRequestParams params) async {
    current = params.uri.toString();
    requests.add(current!);
    delegate.started(current!);
  }

  @override
  Future<String?> currentUrl() async => current;

  @override
  Future<bool> canGoBack() async => false;

  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async {
    scripts.add(javaScript);
    probedPages.add(current!);
    return payload;
  }
}

Future<_IdentityWebPlatform> _openProductionIdentity(
  WidgetTester tester,
  _Store store,
) async {
  final previous = web.WebViewPlatform.instance;
  final platform = _IdentityWebPlatform();
  web.WebViewPlatform.instance = platform;
  if (previous != null) {
    addTearDown(() => web.WebViewPlatform.instance = previous);
  }
  final session = CampusSession(store, store.data);
  addTearDown(session.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ParcelIdentityWebViewPage(
        session: session,
        now: () => _now,
        brightness: _Brightness(),
      ),
    ),
  );
  await tester.pump();
  return platform;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _open(
  WidgetTester tester,
  _Store store,
  _IdentityNavigator navigator,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    CampusApp(
      store: store,
      now: () => _now,
      parcelIdentityNavigator: navigator,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('identity extraction is limited to the two official HTTPS routes', () {
    for (final value in [
      defaultParcelIdentityCodeUrl,
      alternateParcelIdentityCodeUrl,
      'https://market.m.taobao.com/app/a/AuthCOde.html',
    ]) {
      expect(
        isParcelIdentityCodePageUri(Uri.parse(value)),
        isTrue,
        reason: value,
      );
    }
    for (final value in [
      'https://page.cainiao.com/about',
      'http://page.cainiao.com/identity-code',
      'https://page.cainiao.com:8443/identity-code',
      'https://page.cainiao.com.example.invalid/identity-code',
      'https://example.invalid/page/identity-code',
      'https://market.m.taobao.com/offer?next=authcode',
      taobaoLoginParcelIdentityUrl,
    ]) {
      expect(
        isParcelIdentityCodePageUri(Uri.parse(value)),
        isFalse,
        reason: value,
      );
    }
    for (final value in [
      taobaoLoginParcelIdentityUrl,
      'https://login.taobao.com/login',
      'https://passport.taobao.com/signin',
      'https://havana.taobao.com/authorize',
      'https://login.cainiao.com/',
    ]) {
      expect(isParcelIdentityAuthUri(Uri.parse(value)), isTrue, reason: value);
    }
    for (final value in [
      defaultParcelIdentityCodeUrl,
      'https://login.taobao.com.example.invalid/',
      'http://login.taobao.com/',
      'https://example.invalid/login',
    ]) {
      expect(isParcelIdentityAuthUri(Uri.parse(value)), isFalse, reason: value);
    }
  });

  test('identity probe accepts ordinary and double-encoded PNG results', () {
    for (final raw in [_readyProbe(), jsonEncode(_readyProbe())]) {
      final result = parseParcelIdentityProbe(raw, now: _now);
      expect(result.status, ParcelIdentityProbeStatus.ready);
      final snapshot = result.snapshot!;
      expect(snapshot.barcodeBytes, base64Decode(_fixturePng));
      expect(snapshot.codeText, _fixtureCode);
      expect(snapshot.hint, '有效 00:48');
      expect(snapshot.capturedAt, _now);
      expect(formatParcelIdentityCode(snapshot.codeText), _fixtureCodeDisplay);
    }
    expect(formatParcelIdentityCode('AB-12 CD34EF'), 'AB12 CD34 EF');
    expect(formatParcelIdentityCode('二维码 ABCD-1234'), isEmpty);
    for (final status in ['loading', 'interactive', 'failed']) {
      final result = parseParcelIdentityProbe(
        '{"status":"$status"}',
        now: _now,
      );
      expect(result.status.name, status);
      expect(result.snapshot, isNull);
    }
  });

  test('identity probe rejects invalid PNG and filters unrelated text', () {
    final badMagic = base64Decode(_fixturePng)..[0] = 0;
    final hugeDimensions = base64Decode(_fixturePng);
    ByteData.sublistView(hugeDimensions).setUint32(16, 0xffffffff);
    for (final image in [
      'data:image/jpeg;base64,$_fixturePng',
      'data:image/png;base64,+++%',
      'data:image/png;base64,${base64Encode(badMagic)}',
      'data:image/png;base64,${base64Encode(hugeDimensions)}',
      'data:image/png;base64,${base64Encode(Uint8List(256 * 1024 + 1))}',
      'https://example.invalid/barcode.png',
    ]) {
      final raw = jsonEncode({'status': 'ready', 'barcode': image});
      final result = parseParcelIdentityProbe(raw, now: _now);
      expect(result.status, ParcelIdentityProbeStatus.failed);
      expect(result.snapshot, isNull);
    }
    expect(parseParcelIdentityProbe('not JSON', now: _now).snapshot, isNull);
    final result = parseParcelIdentityProbe(
      jsonEncode({
        'status': 'ready',
        'barcode': _fixtureDataUri,
        'codeText': '昵称不属于身份码',
        'hint': '剩余提示超过允许长度的模拟文字剩余提示超过允许长度的模拟文字',
      }),
      now: _now,
    );
    expect(result.snapshot?.codeText, isEmpty);
    expect(result.snapshot?.hint, isEmpty);
    for (final forbidden in [
      'document.cookie',
      'localStorage',
      'sessionStorage',
      'body.innerText',
      'input',
      'textarea',
    ]) {
      expect(parcelIdentityExtractionScript, isNot(contains(forbidden)));
    }
  });
  test(
    'identity preferences round-trip and legacy or malformed values fall back',
    () {
      final settings = ParcelSettings(
        identityCodeUrl: alternateParcelIdentityCodeUrl,
        boostIdentityBrightness: false,
        notificationCaptureEnabled: false,
        stationAliases: const {'北区菜鸟': _north},
      );
      final restored = ParcelSettings.fromJson(
        jsonDecode(jsonEncode(settings.toJson())),
      );
      expect(restored.toJson(), settings.toJson());
      expect(
        restored
            .copyWith(identityCodeUrl: defaultParcelIdentityCodeUrl)
            .boostIdentityBrightness,
        isFalse,
      );
      for (final legacy in [
        {'notificationCaptureEnabled': false},
        {
          'notificationCaptureEnabled': false,
          'identityCodeUrl': 'http://example.invalid',
          'boostIdentityBrightness': 2,
        },
        {
          'notificationCaptureEnabled': false,
          'identityCodeUrl': ['invalid'],
          'boostIdentityBrightness': null,
        },
      ]) {
        final migrated = ParcelSettings.fromJson(legacy);
        expect(migrated.identityCodeUrl, defaultParcelIdentityCodeUrl);
        expect(migrated.boostIdentityBrightness, isTrue);
        expect(migrated.notificationCaptureEnabled, isFalse);
      }
    },
  );

  test(
    'navigation accepts only well-formed HTTPS and ignores app-probe errors',
    () {
      const allowed = [
        defaultParcelIdentityCodeUrl,
        alternateParcelIdentityCodeUrl,
        taobaoLoginParcelIdentityUrl,
        'https://login.m.taobao.com/login.htm?redirectURL=https%3A%2F%2Fpage.cainiao.com',
        'https://login.m.taobao.com/login.htm?exParams={%22biz%22:%22guoguo%22}&spm=a|b',
      ];
      for (final url in allowed) {
        expect(parseParcelIdentityUrl(url).scheme, 'https');
        for (final isMainFrame in [true, false]) {
          expect(
            parcelIdentityNavigationDecision(
              NavigationRequest(url: url, isMainFrame: isMainFrame),
            ),
            NavigationDecision.navigate,
          );
        }
        expect(
          isParcelIdentityPageError(isForMainFrame: true, url: url),
          isTrue,
        );
        expect(
          isParcelIdentityPageError(isForMainFrame: false, url: url),
          isFalse,
        );
        expect(
          isParcelIdentityPageError(isForMainFrame: null, url: url),
          isFalse,
        );
      }
      const blocked = [
        'tbopen://a',
        'cainiao://a',
        'guoguo://a',
        'taobao://a',
        'tmall://a',
        'alipays://a',
        'alipay://a',
        'weixin://a',
        'intent://a',
        'android-app://a',
        'javascript:alert(1)',
        'vbscript:alert(1)',
        'data:text/plain,a',
        'file:///a',
        'content://a',
        'blob:https://example.invalid/a',
        'tel:123',
        'sms:123',
        'https:///a',
        'https://user@example.invalid/',
        'https://example.invalid/%ZZ',
        'https://example.invalid/%0a',
        'https://example.invalid:70000/',
        'https://example.invalid/\t',
        'https://example.invalid/a b',
        'https://example.invalid\\evil',
        'not a URL',
      ];
      for (final url in blocked) {
        expect(
          () => parseParcelIdentityUrl(url),
          throwsFormatException,
          reason: url,
        );
        for (final isMainFrame in [true, false]) {
          expect(
            parcelIdentityNavigationDecision(
              NavigationRequest(url: url, isMainFrame: isMainFrame),
            ),
            NavigationDecision.prevent,
            reason: url,
          );
        }
        expect(
          isParcelIdentityPageError(isForMainFrame: true, url: url),
          isFalse,
          reason: url,
        );
      }
      const http = 'http://example.invalid/';
      expect(() => parseParcelIdentityUrl(http), throwsFormatException);
      expect(
        parcelIdentityNavigationDecision(
          const NavigationRequest(url: http, isMainFrame: true),
        ),
        NavigationDecision.prevent,
      );
      expect(
        isParcelIdentityPageError(isForMainFrame: true, url: http),
        isTrue,
      );
      expect(
        isParcelIdentityPageError(isForMainFrame: true, url: null),
        isFalse,
      );
    },
  );

  test('batch pickup only changes selected pending records and guarded undo preserves other pickups', () {
    final center = const ParcelCenter.empty().addParsed([
      _parcel('1-2001', _north),
      _parcel('1-2002', _north),
      _parcel('2-2003', _south),
      _parcel('3-2004', _south),
    ], now: _now);
    final (first, second, other, history) = (
      center.items[0].id,
      center.items[1].id,
      center.items[2].id,
      center.items[3].id,
    );
    final earlier = _now.subtract(const Duration(hours: 2));
    final picked = center.markPicked(history, earlier).markAllPicked([
      first,
      second,
      history,
      'missing',
    ], _now);
    expect(picked.items.map((item) => item.pickedUpAt), [
      _now,
      _now,
      null,
      earlier,
    ]);
    final later = _now.add(const Duration(minutes: 1));
    final changed = picked.restorePending(second).markPicked(second, later);
    final undone = changed.restoreAllPending([
      first,
      second,
      history,
    ], pickedAt: _now);
    expect(
      undone.pendingItems.map((item) => item.id),
      unorderedEquals([first, other]),
    );
    expect(undone.pickedItems.map((item) => item.pickedUpAt), [later, earlier]);
    expect(identical(undone.markAllPicked([history], later), undone), isTrue);
  });

  test(
    'diagnostics excludes the configured identity URL and pickup contents',
    () {
      const privateUrl = 'https://identity.example.invalid/only-local';
      final center = const ParcelCenter.empty()
          .withSettings(ParcelSettings(identityCodeUrl: privateUrl))
          .addParsed([_parcel('3-2004', _north)], now: _now);
      final data = CampusData.defaults(_now).copyWith(parcels: center);
      final diagnostics = formatDiagnostics(
        const AppRuntimeInfo(
          version: '1.0.0',
          buildNumber: '1',
          packageName: 'com.linqi.campus_hub',
          platform: 'Android',
        ),
        themeMode: data.preferences.themeMode,
        courseCount: data.schedule.courses.length,
      );
      expect(diagnostics, isNot(contains(privateUrl)));
      expect(diagnostics, isNot(contains('3-2004')));
      expect(diagnostics, isNot(contains(_north)));
      expect(diagnostics, isNot(contains(_fixtureCode)));
      expect(diagnostics, isNot(contains(_fixturePng)));
    },
  );

  testWidgets('brightness follows foreground, user preference, and teardown', (
    tester,
  ) async {
    final bridge = _Brightness();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    Widget view(bool enabled) => ParcelBrightnessScope(
      enabled: enabled,
      brightness: bridge,
      child: const SizedBox.shrink(),
    );
    await tester.pumpWidget(view(false));
    expect(bridge.calls, isEmpty);
    await tester.pumpWidget(view(true));
    expect(bridge.calls, [true]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(bridge.calls, [true, false]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(bridge.calls, [true, false, true]);
    await tester.pumpWidget(view(false));
    expect(bridge.calls, [true, false, true, false]);
    await tester.pumpWidget(view(true));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(bridge.calls, [true, false, true, false, true, false]);
  });

  testWidgets(
    'home and filtered parcel center open identity view and undo exactly the picked batch',
    (tester) async {
      final navigator = _IdentityNavigator();
      final center = const ParcelCenter.empty()
          .setStationAlias('北区菜鸟', _north)
          .addParsed([
            _parcel('12-3-4058', '北区菜鸟'),
            _parcel('12-3-4059', _north),
            _parcel('8-9901', _south),
            _parcel('9-9902', _north),
          ], now: _now);
      final history = center.items.last;
      final store = _Store(
        CampusData.defaults(_now)
            .copyWith(parcels: center.markPicked(history.id, _now)),
      );
      await _open(tester, store, navigator);
      await _tap(tester, find.text('显示身份码'));
      expect(navigator.opened, [null]);
      expect(find.text(_fixtureCodeDisplay), findsOneWidget);
      expect(find.text('全部已取 (3)'), findsOneWidget);
      await _tap(tester, find.byType(BackButton));
      await _tap(tester, find.text('全部与检索'));
      await _tap(tester, find.text('北区统一驿站 (2)'));
      await _tap(tester, find.text('显示身份码'));
      expect(navigator.opened, [null, _north]);
      expect(find.text(_fixtureCodeDisplay), findsOneWidget);
      expect(find.text('12-3-4058'), findsOneWidget);
      expect(find.text('12-3-4059'), findsOneWidget);
      expect(find.text('8-9901'), findsNothing);
      await _tap(tester, find.text('全部已取 (2)'));
      expect(store.data.parcels.pendingItems.single.code, '8-9901');
      expect(store.data.parcels.pickedItems.length, 3);
      await _tap(tester, find.text('撤销'));
      expect(store.data.parcels.pendingItems.length, 3);
      expect(store.data.parcels.pickedItems.single.id, history.id);
      expect(find.text('全部已取 (2)'), findsOneWidget);
      await _tap(tester, find.text('全部待取'));
      expect(find.text('全部已取 (3)'), findsOneWidget);
      final serialized = jsonEncode(store.data.toJson());
      expect(serialized, isNot(contains(_fixtureCode)));
      expect(serialized, isNot(contains(_fixturePng)));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'parcel settings reject an insecure URL and save an official preset and brightness toggle',
    (tester) async {
      final store = _Store(CampusData.defaults(_now));
      await _open(tester, store, _IdentityNavigator());
      await _tap(tester, find.widgetWithText(NavigationDestination, '设置'));
      await _tap(tester, find.text('快递识别设置'));
      await _tap(tester, find.text('打开身份码时自动调亮屏幕'));
      expect(store.data.parcels.settings.boostIdentityBrightness, isFalse);
      await _tap(tester, find.text('身份码网页地址'));
      final dialog = find.byType(AlertDialog);
      final url = find.descendant(of: dialog, matching: find.byType(TextField));
      final save = find.descendant(of: dialog, matching: find.text('保存'));
      await tester.enterText(url, 'http://example.invalid/');
      await _tap(tester, save);
      expect(find.textContaining('请输入有效的 HTTPS 网页地址'), findsOneWidget);
      expect(
        store.data.parcels.settings.identityCodeUrl,
        defaultParcelIdentityCodeUrl,
      );
      await _tap(tester, find.text('填入备用入口'));
      await _tap(tester, save);
      expect(
        store.data.parcels.settings.identityCodeUrl,
        alternateParcelIdentityCodeUrl,
      );
      expect(find.text(alternateParcelIdentityCodeUrl), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('the native scan area stays white on a small dark screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 540);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.8)),
          child: child!,
        ),
        home: Scaffold(
          body: ParcelIdentityNativeCard(
            snapshot: _fixtureSnapshot(),
            failed: false,
            boosted: true,
            onRefresh: () {},
            onShowWeb: () {},
            onLogin: () {},
            onUseAlternate: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    final scanArea = find.byKey(const ValueKey('parcel-identity-scan-area'));
    expect(tester.widget<ColoredBox>(scanArea).color, Colors.white);
    expect(find.text('实时动态码 · 已自动提亮'), findsOneWidget);
    expect(find.text('有效 00:48'), findsOneWidget);
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.gaplessPlayback, isTrue);
    expect(image.filterQuality, FilterQuality.none);
    expect((image.image as MemoryImage).bytes, base64Decode(_fixturePng));
    expect(
      tester.widget<Text>(find.text(_fixtureCodeDisplay)).style?.color,
      const Color(0xff111827),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(
      PaintingBinding.instance.imageCache.containsKey(image.image),
      isFalse,
    );
  });

  testWidgets(
    'official code switches through login and respects pinned web mode',
    (tester) async {
      final store = _Store(CampusData.defaults(_now));
      final signedIn = jsonEncode(store.data.toJson());
      final platform = await _openProductionIdentity(tester, store);
      final view = platform.controller;
      expect(find.text('正在获取菜鸟动态身份码…'), findsOneWidget);
      expect(find.text('切换到网页登录'), findsOneWidget);
      view.visit(taobaoLoginParcelIdentityUrl);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('完成登录或授权后将自动切换为软件内身份码显示'), findsOneWidget);
      expect(view.probedPages, isEmpty);

      view.payload = '{"status":"interactive"}';
      view.visit(defaultParcelIdentityCodeUrl);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('完成登录或授权后将自动切换为软件内身份码显示'), findsOneWidget);
      expect(view.probedPages, [defaultParcelIdentityCodeUrl]);
      expect(view.scripts.single, parcelIdentityExtractionScript);
      view.payload = _readyProbe();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(_fixtureCodeDisplay), findsOneWidget);
      expect(
        tester
            .widget<ColoredBox>(
              find.byKey(const ValueKey('parcel-identity-native-backdrop')),
            )
            .color,
        campusBase(Brightness.light),
      );
      expect(find.text('原网页'), findsOneWidget);

      await _tap(tester, find.text('查看原网页'));
      expect(find.text('显示身份码'), findsOneWidget);
      view.payload = _readyProbe('DEMO-ONLY-5678');
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(ParcelIdentityNativeCard), findsNothing);
      await _tap(tester, find.text('显示身份码'));
      expect(find.text('DEMO ONLY 5678'), findsOneWidget);

      final count = view.probedPages.length;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text('DEMO ONLY 5678'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 3));
      expect(view.probedPages, hasLength(count));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 1));
      expect(view.probedPages, hasLength(count + 1));
      expect(find.text('DEMO ONLY 5678'), findsOneWidget);

      const customPage = 'https://identity.example.invalid/identity-code';
      view.changeHistory(customPage);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(view.probedPages, hasLength(count + 1));
      expect(find.text('显示身份码'), findsOneWidget);
      expect(platform.created, 1);
      expect(store.writes, 0);
      expect(jsonEncode(store.data.toJson()), signedIn);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'an official page with no barcode times out and can switch entry',
    (tester) async {
      final platform = await _openProductionIdentity(
        tester,
        _Store(CampusData.defaults(_now)),
      );
      final view = platform.controller;
      await tester.pump(const Duration(seconds: 12));
      expect(find.text('暂时无法获取身份码'), findsOneWidget);
      expect(find.text('重新获取'), findsOneWidget);
      expect(find.text('打开原网页查看'), findsOneWidget);
      final alternate = find.text('切换备用入口');
      await tester.ensureVisible(alternate);
      await tester.tap(alternate);
      await tester.pump();
      expect(view.requests.last, alternateParcelIdentityCodeUrl);
      expect(platform.created, 1);
      expect(find.text('正在获取菜鸟动态身份码…'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

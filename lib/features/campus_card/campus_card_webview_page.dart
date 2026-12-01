import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../../core/ui.dart';
import 'campus_card.dart';
import 'campus_card_navigation.dart';
import 'campus_card_parser.dart';

class WebViewCampusCardNavigator implements CampusCardNavigator {
  const WebViewCampusCardNavigator();

  @override
  Future<void> open(
    BuildContext context, {
    required Uri site,
    required CampusCardAdapter external,
    required Future<void> Function(CampusCardSnapshot) onSnapshot,
    required Future<void> Function() onClearSnapshot,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => CampusCardWebViewPage(
        site: site,
        external: external,
        onSnapshot: onSnapshot,
        onClearSnapshot: onClearSnapshot,
      ),
    ),
  );
}

class CampusCardWebViewPage extends StatefulWidget {
  const CampusCardWebViewPage({
    required this.site,
    required this.external,
    required this.onSnapshot,
    required this.onClearSnapshot,
    super.key,
  });

  final Uri site;
  final CampusCardAdapter external;
  final Future<void> Function(CampusCardSnapshot) onSnapshot;
  final Future<void> Function() onClearSnapshot;

  @override
  State<CampusCardWebViewPage> createState() => _CampusCardWebViewState();
}

enum _Menu { back, refresh, home, sync, browser, clear }

enum _Sync { complete, partial, empty, auth, otherSite, waiting, failed }

final _invalidNavigation = RegExp(r'[\s\x00-\x1f\x7f\\]|%(?![0-9a-fA-F]{2})');
const _blockedNavigationSchemes = {
  'javascript',
  'vbscript',
  'data',
  'file',
  'content',
  'intent',
  'android-app',
  'blob',
  'about',
  'view-source',
  'chrome',
  'chrome-extension',
  'resource',
  'jar',
  'shell',
  'app-settings',
  'tel',
  'sms',
  'smsto',
};

Uri? _navigationUri(String value) {
  final url = value.trim();
  if (_invalidNavigation.hasMatch(url)) return null;
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !uri.hasScheme ||
      uri.userInfo.isNotEmpty ||
      url.length == uri.scheme.length + 1 ||
      _blockedNavigationSchemes.contains(uri.scheme)) {
    return null;
  }
  if ((uri.hasAuthority || uri.isScheme('http') || uri.isScheme('https')) &&
      uri.host.isEmpty) {
    return null;
  }
  return uri;
}

class _CampusCardWebViewState extends State<CampusCardWebViewPage> {
  WebViewController? _controller;
  int _progress = 0;
  int _generation = 0;
  bool _ready = false;
  bool _hasError = false;
  bool _canBack = false;
  bool _goingBack = false;
  bool _syncing = false;
  bool _clearing = false;
  Timer? _retry;
  static const _textMarker = 'campus-card:';

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      final controller = WebViewController();
      bool active() => mounted && identical(_controller, controller);
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      if (controller.platform case final WebKitWebViewController webKit) {
        await webKit.setAllowsBackForwardNavigationGestures(true);
      }
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              active() ? _decide(request) : NavigationDecision.prevent,
          onPageStarted: (_) {
            if (active()) _pageStarted();
          },
          onPageFinished: (url) {
            if (active()) _pageFinished(url);
          },
          onUrlChange: (change) {
            if (active()) _urlChanged(change);
          },
          onProgress: (progress) {
            if (active() && !_hasError) setState(() => _progress = progress);
          },
          onWebResourceError: (error) {
            if (active() && error.isForMainFrame == true) _pageError();
          },
        ),
      );
      if (!mounted) return;
      setState(() => _controller = controller);
      await controller.loadRequest(widget.site);
    } catch (_) {
      _pageError();
    }
  }

  void _pageStarted() {
    if (!mounted) return;
    _retry?.cancel();
    _generation++;
    setState(() {
      _ready = false;
      _hasError = false;
      _progress = 0;
    });
  }

  void _pageError() {
    if (!mounted) return;
    _retry?.cancel();
    _generation++;
    setState(() {
      _ready = false;
      _hasError = true;
      _progress = 100;
    });
  }

  void _pageFinished(String url) {
    if (!mounted || _hasError || _clearing) return;
    setState(() {
      _ready = true;
      _progress = 100;
    });
    unawaited(_refreshHistory());
    _scheduleSync(url, immediate: true);
  }

  void _urlChanged(UrlChange change) {
    if (!mounted || !_ready || _clearing || change.url == null) return;
    unawaited(_refreshHistory());
    _scheduleSync(change.url!, immediate: false);
  }

  void _scheduleSync(String location, {required bool immediate}) {
    _retry?.cancel();
    final generation = ++_generation;
    final url = Uri.tryParse(location);
    if (url == null || !canReadCampusCardPage(url, widget.site)) return;
    if (immediate) {
      unawaited(_autoSync(generation));
    } else {
      _retry = Timer(const Duration(milliseconds: 250), () {
        unawaited(_autoSync(generation));
      });
    }
  }

  Future<void> _autoSync(int generation) async {
    final result = await _read(generation);
    if (!mounted || generation != _generation || _clearing) return;
    if (result == _Sync.empty ||
        result == _Sync.partial ||
        result == _Sync.waiting) {
      _retry?.cancel();
      _retry = Timer(const Duration(milliseconds: 1100), () {
        unawaited(_read(generation));
      });
    }
  }

  NavigationDecision _decide(NavigationRequest request) {
    final target = _navigationUri(request.url);
    if (target == null) return NavigationDecision.prevent;
    if (target.isScheme('https') || target.isScheme('http')) {
      return NavigationDecision.navigate;
    }
    if (request.isMainFrame && mounted && !_clearing) {
      unawaited(_openExternal(target));
    }
    return NavigationDecision.prevent;
  }

  Future<void> _openExternal(Uri uri) async {
    try {
      if (!await widget.external.open(uri) && mounted) {
        inform(context, '系统没有可打开此链接的应用');
      }
    } catch (_) {
      if (mounted) inform(context, '系统无法打开此链接');
    }
  }

  Future<void> _refreshHistory() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      final canBack = await controller.canGoBack();
      if (mounted && canBack != _canBack) setState(() => _canBack = canBack);
    } catch (_) {
      // The native view may have been detached during navigation.
    }
  }

  Future<void> _back({bool closeRoute = true}) async {
    if (_goingBack || _clearing) return;
    _goingBack = true;
    try {
      final controller = _controller;
      if (controller != null && await controller.canGoBack()) {
        await controller.goBack();
      } else if (mounted && closeRoute) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted && closeRoute) Navigator.of(context).pop();
    } finally {
      _goingBack = false;
    }
  }

  bool _current(int generation) =>
      mounted && !_clearing && _ready && _generation == generation;

  Future<_Sync> _read(int generation) async {
    final controller = _controller;
    if (controller == null || !_current(generation) || _syncing) {
      return _Sync.waiting;
    }
    _syncing = true;
    try {
      final rawUrl = await controller.currentUrl();
      if (!_current(generation)) return _Sync.waiting;
      final url = rawUrl == null ? null : Uri.tryParse(rawUrl);
      if (url == null) return _Sync.waiting;
      if (isAuthenticationPage(url, widget.site)) return _Sync.auth;
      if (!canReadCampusCardPage(url, widget.site)) return _Sync.otherSite;
      // Recheck the actual frame immediately before reading. Keep any
      // transient query tokens out of the script and its return value.
      final result = await controller.runJavaScriptReturningResult(
        "(() => {"
        "if (location.origin !== ${jsonEncode(url.origin)} || "
        "document.readyState !== 'complete') return '';"
        "const auth = new RegExp(${jsonEncode(campusCardAuthRoutePattern)}, 'i');"
        "if (auth.test(decodeURIComponent(location.pathname)) || "
        "auth.test(decodeURIComponent(location.hash))) return '';"
        "const route = new URLSearchParams(location.search);"
        "for (const key of route.keys()) {"
        "if (['action', 'view', 'page'].includes(key.toLowerCase()) && "
        "route.getAll(key).some(value => auth.test(value))) return '';"
        "}"
        "return '$_textMarker' + (document.body?.innerText ?? '').slice(0, $campusCardTextLimit);"
        "})()",
      );
      if (!_current(generation) ||
          await controller.currentUrl() != rawUrl ||
          !_current(generation)) {
        return _Sync.waiting;
      }
      final snapshot = parseCampusCardSnapshot(_readText(result));
      if (!hasCampusCardData(snapshot)) return _Sync.empty;
      await widget.onSnapshot(snapshot);
      return snapshot.balance != null &&
              snapshot.holderName != null &&
              snapshot.cardNumber != null &&
              snapshot.status != null
          ? _Sync.complete
          : _Sync.partial;
    } catch (_) {
      return _Sync.failed;
    } finally {
      _syncing = false;
    }
  }

  String _readText(Object result) {
    if (result is! String) return '';
    // Android can return a JSON-quoted string, whereas WKWebView returns it raw.
    final decoded = result.startsWith('"') ? jsonDecode(result) : result;
    return decoded is String && decoded.startsWith(_textMarker)
        ? decoded.substring(_textMarker.length)
        : '';
  }

  Future<void> _manualSync() async {
    if (_clearing) return;
    final result = await _read(_generation);
    if (!mounted) return;
    inform(context, switch (result) {
      _Sync.complete || _Sync.partial => '已同步本页识别到的一卡通信息',
      _Sync.auth => '请在登录完成后回到一卡通业务页同步',
      _Sync.otherSite => '请回到配置的一卡通站点同步',
      _Sync.waiting => '页面正在加载或同步，请稍后再试',
      _Sync.empty => '本页未识别到可同步的一卡通信息',
      _Sync.failed => '同步失败，请稍后再试',
    });
  }

  Future<void> _clearLogin() async {
    final controller = _controller;
    if (_clearing || controller == null) return;
    var clearSnapshot = false;
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('清除一卡通登录缓存？'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('下次访问一卡通时需要重新登录。'),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: clearSnapshot,
                title: const Text('同时清空首页卡面信息'),
                onChanged: (value) =>
                    refresh(() => clearSnapshot = value ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('清除缓存'),
            ),
          ],
        ),
      ),
    );
    if (choice != true || !mounted) return;
    _clearing = true;
    _pageStarted();
    try {
      await WebViewCookieManager().clearCookies();
      await controller.clearLocalStorage();
      await controller.clearCache();
      if (clearSnapshot) await widget.onClearSnapshot();
      if (mounted) inform(context, '一卡通登录缓存已清除');
    } catch (_) {
      if (mounted) inform(context, '清除未完成，请重试');
    } finally {
      _clearing = false;
      if (mounted) {
        // A fresh view drops the old authenticated back/forward entries.
        setState(() {
          _controller = null;
          _canBack = false;
        });
        await _loadHome();
      }
    }
  }

  Future<void> _loadHome() async {
    try {
      final controller = _controller;
      if (controller == null) {
        _pageStarted();
        await _initialize();
      } else {
        _pageStarted();
        await controller.loadRequest(widget.site);
      }
    } catch (_) {
      _pageError();
    }
  }

  Future<void> _refresh() async {
    final controller = _controller;
    if (controller == null) return _loadHome();
    try {
      _pageStarted();
      await controller.reload();
    } catch (_) {
      _pageError();
    }
  }

  Future<void> _select(_Menu action) async {
    if (_clearing) return;
    switch (action) {
      case _Menu.back:
        await _back(closeRoute: false);
      case _Menu.refresh:
        await _refresh();
      case _Menu.home:
        await _loadHome();
      case _Menu.sync:
        await _manualSync();
      case _Menu.browser:
        await _openExternal(widget.site);
      case _Menu.clear:
        await _clearLogin();
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return PopScope<void>(
      canPop: _ready && !_canBack && !_clearing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_back());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _back),
          title: const Text('校园一卡通'),
          actions: [
            PopupMenuButton<_Menu>(
              enabled: !_clearing,
              tooltip: '网页操作',
              onSelected: _select,
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _Menu.back,
                  enabled: _canBack,
                  child: const Text('网页后退'),
                ),
                const PopupMenuItem(value: _Menu.refresh, child: Text('刷新')),
                const PopupMenuItem(value: _Menu.home, child: Text('回到一卡通首页')),
                const PopupMenuItem(value: _Menu.sync, child: Text('同步本页信息')),
                const PopupMenuItem(
                  value: _Menu.browser,
                  child: Text('在系统浏览器打开'),
                ),
                PopupMenuItem(
                  value: _Menu.clear,
                  enabled: controller != null,
                  child: const Text('清除一卡通登录缓存'),
                ),
              ],
            ),
          ],
          bottom: _progress < 100
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  child: LinearProgressIndicator(
                    value: _progress == 0 ? null : _progress / 100,
                  ),
                )
              : null,
        ),
        body: _hasError
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        '一卡通网页加载失败，请重试或使用系统浏览器。',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonal(
                        onPressed: _loadHome,
                        child: const Text('重试'),
                      ),
                      TextButton(
                        onPressed: () => _openExternal(widget.site),
                        child: const Text('浏览器打开'),
                      ),
                    ],
                  ),
                ),
              )
            : controller == null
            ? const Center(child: CircularProgressIndicator())
            : WebViewWidget(key: ObjectKey(controller), controller: controller),
      ),
    );
  }
}

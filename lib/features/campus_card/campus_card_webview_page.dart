import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../../core/ui.dart';
import 'campus_card.dart';
import 'campus_card_navigation.dart';
import 'campus_card_parser.dart';
import 'campus_card_webview_support.dart';

class WebViewCampusCardNavigator implements CampusCardNavigator {
  const WebViewCampusCardNavigator();

  @override
  Future<void> open(
    BuildContext context, {
    required Uri site,
    required CampusCardAdapter external,
    required Future<void> Function(CampusCardSnapshot) onSnapshot,
    required Future<void> Function() onClearSnapshot,
    VoidCallback? onLoginCacheCleared,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => CampusCardWebViewPage(
        site: site,
        external: external,
        onSnapshot: onSnapshot,
        onClearSnapshot: onClearSnapshot,
        onLoginCacheCleared: onLoginCacheCleared,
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
    this.onLoginCacheCleared,
    super.key,
  });

  final Uri site;
  final CampusCardAdapter external;
  final Future<void> Function(CampusCardSnapshot) onSnapshot;
  final Future<void> Function() onClearSnapshot;
  final VoidCallback? onLoginCacheCleared;

  @override
  State<CampusCardWebViewPage> createState() => _CampusCardWebViewState();
}

enum _Menu { refresh, home, browser, clear }

enum _Sync { found, empty, auth, otherSite, waiting, failed }

class _SyncResult {
  const _SyncResult(this.status, {this.balance, this.pendingBalance});

  final _Sync status;
  final int? balance;
  final int? pendingBalance;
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
  final _samples = <Timer>[];
  String? _samplingUrl;
  int? _queuedSample;
  CampusCardSnapshot? _lastSnapshot;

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
      await controller.loadRequest(
        widget.site,
        headers: campusCardNoCacheHeaders,
      );
    } catch (_) {
      _pageError();
    }
  }

  void _pageStarted() {
    if (!mounted) return;
    _cancelSampling();
    setState(() {
      _ready = false;
      _hasError = false;
      _progress = 0;
    });
  }

  void _pageError() {
    if (!mounted) return;
    _cancelSampling();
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
    if (!mounted || _clearing) return;
    final url = change.url;
    if (!_ready || url == null) {
      _cancelSampling();
      return;
    }
    unawaited(_refreshHistory());
    _scheduleSync(url, immediate: false);
  }

  void _cancelSampling() {
    for (final timer in _samples) {
      timer.cancel();
    }
    _samples.clear();
    _samplingUrl = null;
    _queuedSample = null;
    _lastSnapshot = null;
    _generation++;
  }

  void _scheduleSync(String location, {required bool immediate}) {
    if (_samplingUrl == location) return;
    _cancelSampling();
    final url = Uri.tryParse(location);
    if (url == null || !canReadCampusCardPage(url, widget.site)) return;
    _samplingUrl = location;
    final generation = _generation;
    for (final offset in [if (!immediate) 250, 600, 1600, 3200]) {
      _samples.add(
        Timer(Duration(milliseconds: offset), () => _sample(generation)),
      );
    }
    if (immediate) _sample(generation);
  }

  void _sample(int generation) {
    if (!_current(generation)) return;
    if (_syncing) {
      _queuedSample = generation;
    } else {
      unawaited(_read(generation));
    }
  }

  NavigationDecision _decide(NavigationRequest request) {
    final target = campusCardNavigationUri(request.url);
    if (target == null) return NavigationDecision.prevent;
    if (target.isScheme('https') || target.isScheme('http')) {
      if (request.isMainFrame && _samplingUrl != request.url) {
        _cancelSampling();
      }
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
      if (mounted &&
          identical(controller, _controller) &&
          canBack != _canBack) {
        setState(() => _canBack = canBack);
      }
    } catch (_) {
      // The native view may have been detached during navigation.
    }
  }

  Future<void> _webBack() async {
    final controller = _controller;
    if (controller == null || !_canBack || _goingBack || _clearing) return;
    _goingBack = true;
    try {
      if (await controller.canGoBack() &&
          mounted &&
          identical(controller, _controller) &&
          !_clearing) {
        _cancelSampling();
        await controller.goBack();
      }
    } catch (_) {
      if (mounted) inform(context, '无法返回上一网页');
    } finally {
      _goingBack = false;
    }
  }

  bool _current(int generation) =>
      mounted && !_clearing && _ready && _generation == generation;

  Future<_SyncResult> _read(int generation) async {
    final controller = _controller;
    if (controller == null || !_current(generation) || _syncing) {
      return const _SyncResult(_Sync.waiting);
    }
    _syncing = true;
    try {
      final rawUrl = await controller.currentUrl();
      if (!_current(generation)) return const _SyncResult(_Sync.waiting);
      final url = rawUrl == null ? null : Uri.tryParse(rawUrl);
      if (url == null) return const _SyncResult(_Sync.waiting);
      if (isAuthenticationPage(url, widget.site)) {
        return const _SyncResult(_Sync.auth);
      }
      if (!canReadCampusCardPage(url, widget.site)) {
        return const _SyncResult(_Sync.otherSite);
      }
      final result = await controller.runJavaScriptReturningResult(
        campusCardVisibleTextScript(url.origin),
      );
      if (!_current(generation) ||
          await controller.currentUrl() != rawUrl ||
          !_current(generation)) {
        return const _SyncResult(_Sync.waiting);
      }
      final snapshot = parseCampusCardSnapshot(
        decodeCampusCardVisibleText(result),
      );
      if (!hasCampusCardData(snapshot)) {
        return const _SyncResult(_Sync.empty);
      }
      if (snapshot != _lastSnapshot) {
        await widget.onSnapshot(snapshot);
        if (_current(generation)) _lastSnapshot = snapshot;
      }
      return _SyncResult(
        _Sync.found,
        balance: snapshot.balance,
        pendingBalance: snapshot.pendingBalance,
      );
    } catch (_) {
      return const _SyncResult(_Sync.failed);
    } finally {
      _syncing = false;
      if (_queuedSample case final pending?) {
        _queuedSample = null;
        _sample(pending);
      }
    }
  }

  Future<void> _manualSync() async {
    if (_clearing) return;
    final result = await _read(_generation);
    if (!mounted) return;
    inform(context, switch (result.status) {
      _Sync.found => switch ((result.balance, result.pendingBalance)) {
        (final int balance, final int pending) =>
          '已同步一卡通信息（卡余额 ¥${yuan(balance)}，过渡余额 ¥${yuan(pending)}）',
        (final int balance, null) => '已同步一卡通信息（余额 ¥${yuan(balance)}）',
        (null, final int pending) => '已同步一卡通信息（过渡余额 ¥${yuan(pending)}）',
        (null, null) => '已同步本页识别到的一卡通信息',
      },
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
      widget.onLoginCacheCleared?.call();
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
        await controller.loadRequest(
          widget.site,
          headers: campusCardNoCacheHeaders,
        );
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
      case _Menu.refresh:
        await _refresh();
      case _Menu.home:
        await _loadHome();
      case _Menu.browser:
        await _openExternal(widget.site);
      case _Menu.clear:
        await _clearLogin();
    }
  }

  @override
  void dispose() {
    _cancelSampling();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => Navigator.of(context).pop()),
        title: const Text('校园一卡通'),
        actions: [
          IconButton(
            tooltip: '网页后退',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: _canBack && !_clearing ? _webBack : null,
          ),
          IconButton(
            tooltip: '同步本页信息',
            icon: const Icon(Icons.sync_rounded),
            onPressed: !_clearing ? _manualSync : null,
          ),
          PopupMenuButton<_Menu>(
            enabled: !_clearing,
            tooltip: '网页操作',
            onSelected: _select,
            itemBuilder: (_) => [
              const PopupMenuItem(value: _Menu.refresh, child: Text('刷新')),
              const PopupMenuItem(value: _Menu.home, child: Text('回到一卡通首页')),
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
    );
  }
}

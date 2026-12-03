import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
// The Android backend is already installed transitively by webview_flutter.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import 'parcel_actions.dart';
import 'parcel_brightness.dart';
import 'parcel_identity_code.dart';
import 'parcel_identity_native_card.dart';
import 'parcel_models.dart';

NavigationDecision parcelIdentityNavigationDecision(
  NavigationRequest request,
) => parcelIdentityWebUri(request.url) == null
    ? NavigationDecision.prevent
    : NavigationDecision.navigate;

bool isParcelIdentityPageError({
  required bool? isForMainFrame,
  required String? url,
}) =>
    isForMainFrame == true &&
    url != null &&
    parcelIdentityWebUri(url, allowHttp: true) != null;

abstract interface class ParcelIdentityNavigator {
  Future<void> open(
    BuildContext context, {
    required CampusSession session,
    required DateTime Function() now,
    String? initialStation,
  });
}

class WebViewParcelIdentityNavigator implements ParcelIdentityNavigator {
  static const routeName = '/parcel-identity';

  const WebViewParcelIdentityNavigator({
    this.brightness = const MethodChannelScreenBrightnessBoost(),
  });

  final ScreenBrightnessBoost brightness;

  @override
  Future<void> open(
    BuildContext context, {
    required CampusSession session,
    required DateTime Function() now,
    String? initialStation,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      settings: const RouteSettings(name: routeName),
      builder: (_) => ParcelIdentityWebViewPage(
        session: session,
        now: now,
        initialStation: initialStation,
        brightness: brightness,
      ),
    ),
  );
}

class ParcelIdentityWebViewPage extends StatefulWidget {
  const ParcelIdentityWebViewPage({
    required this.session,
    required this.now,
    required this.brightness,
    this.initialStation,
    super.key,
  });

  final CampusSession session;
  final DateTime Function() now;
  final ScreenBrightnessBoost brightness;
  final String? initialStation;

  @override
  State<ParcelIdentityWebViewPage> createState() =>
      _ParcelIdentityWebViewPageState();
}

enum _IdentityMenu {
  taobaoLogin,
  configured,
  official,
  alternate,
  reload,
  clear,
}

class _ParcelIdentityWebViewPageState extends State<ParcelIdentityWebViewPage>
    with WidgetsBindingObserver {
  static const _channelName = 'com.linqi.campus_hub/parcel_identity_navigation';
  static const _android = MethodChannel(_channelName);

  late Uri _entry = _configured;
  WebViewController? _controller;
  int? _androidView;
  MethodChannel? _androidEvents;
  bool _initializing = false;
  bool _clearing = false;
  bool _failed = false;
  bool _canBack = false;
  bool _historyAllowed = true;
  int _progress = 0;
  late bool _webMode = !isParcelIdentityCodePageUri(_entry);
  bool _pinnedWebView = false;
  bool _awaitingAuthorization = false;
  bool _codeFailed = false;
  Uri? _currentPage;
  ParcelIdentitySnapshot? _snapshot;
  Timer? _poll;
  Timer? _deadline;
  bool _probing = false;
  bool _probeRequested = false;
  int _generation = 0;
  int _probeCount = 0;

  bool get _foreground => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed => true,
    _ => false,
  };
  bool get _canProbe =>
      mounted &&
      _foreground &&
      !_failed &&
      !_clearing &&
      _controller != null &&
      _isCodePage(_currentPage);

  bool _isCodePage(Uri? page) =>
      page != null && isParcelIdentityCodePageUri(page);

  Uri get _configured => parseParcelIdentityUrl(
    widget.session.data.parcels.settings.identityCodeUrl,
  );
  static final _taobaoLogin = Uri.parse(taobaoLoginParcelIdentityUrl);
  static final _official = Uri.parse(defaultParcelIdentityCodeUrl);
  static final _alternate = Uri.parse(alternateParcelIdentityCodeUrl);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentPage = _entry;
    _awaitingAuthorization = isParcelIdentityAuthUri(_entry);
    _watchForCode();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    if (_initializing || _controller != null) return;
    _initializing = true;
    try {
      final controller = WebViewController();
      bool active() =>
          mounted && identical(_controller, controller) && !_clearing;
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (!active()) return NavigationDecision.prevent;
            final decision = parcelIdentityNavigationDecision(request);
            if (decision == NavigationDecision.navigate &&
                request.isMainFrame) {
              final target = parcelIdentityWebUri(request.url);
              if (target != null && isParcelIdentityAuthUri(target)) {
                _switchLocation(target, loading: true);
              }
            }
            return decision;
          },
          onProgress: (progress) {
            if (active() && !_failed && progress != _progress) {
              setState(() => _progress = progress);
            }
          },
          onPageStarted: (url) {
            if (active()) _pageStarted(url);
          },
          onPageFinished: (url) {
            if (active()) unawaited(_visited(controller, url, finished: true));
          },
          onUrlChange: (change) {
            if (active()) unawaited(_visited(controller, change.url));
          },
          onWebResourceError: (error) {
            if (active() &&
                isParcelIdentityPageError(
                  isForMainFrame: error.isForMainFrame,
                  url: error.url,
                )) {
              _showFailure();
            }
          },
        ),
      );
      if (!mounted) return;
      if (controller.platform case final AndroidWebViewController platform) {
        await _attachAndroid(platform.webViewIdentifier, controller);
      }
      if (!mounted) return;
      setState(() => _controller = controller);
      await controller.loadRequest(_entry);
    } catch (_) {
      _showFailure();
    } finally {
      _initializing = false;
    }
  }

  Future<void> _attachAndroid(int id, WebViewController controller) async {
    final events = MethodChannel('$_channelName/events/$id');
    _androidEvents?.setMethodCallHandler(null);
    _androidEvents = events;
    events.setMethodCallHandler((call) async {
      if (!mounted || _clearing || !identical(_controller, controller)) return;
      final arguments = call.arguments;
      final url = arguments is String ? arguments : null;
      switch (call.method) {
        case 'started':
          if (url != null) _pageStarted(url);
        case 'finished':
          await _visited(controller, url, finished: true);
        case 'history':
          await _visited(controller, url);
        case 'mainFrameError':
          if (isParcelIdentityPageError(isForMainFrame: true, url: url)) {
            _showFailure();
          }
      }
    });
    await _android.invokeMethod<void>('attach', {
      'id': id,
      'invalidUrlPattern': parcelIdentityInvalidUrlPattern,
    });
    if (mounted) {
      _androidView = id;
    } else {
      await _detachAndroid(id);
    }
  }

  Future<void> _detachAndroid(int id) async {
    try {
      await _android.invokeMethod<void>('detach', {'id': id});
    } on Exception {
      // The engine or platform view may already have shut down.
    }
  }

  Future<void> _releaseAndroid() async {
    _androidEvents?.setMethodCallHandler(null);
    _androidEvents = null;
    if (_androidView case final id?) {
      _androidView = null;
      await _detachAndroid(id);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopProbing();
    _snapshot = null;
    _controller = null;
    unawaited(_releaseAndroid());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _watchForCode();
      _scheduleProbe(Duration.zero);
    } else {
      _stopProbing();
      if (_snapshot != null) setState(() => _snapshot = null);
    }
  }

  void _pageStarted(String url) {
    final page = parcelIdentityWebUri(url);
    if (page != null) _switchLocation(page, loading: true);
  }

  Future<void> _visited(
    WebViewController controller,
    String? reportedUrl, {
    bool finished = false,
  }) async {
    try {
      final raw = await controller.currentUrl();
      if (!mounted ||
          _clearing ||
          !identical(_controller, controller) ||
          raw == null) {
        return;
      }
      final current = parcelIdentityWebUri(raw);
      if (reportedUrl != null && parcelIdentityWebUri(reportedUrl) != current) {
        return;
      }
      if (current != _currentPage) _switchLocation(current, loading: false);
      if (finished && _progress != 100) setState(() => _progress = 100);
      _scheduleProbe();
      unawaited(_refreshHistory(controller));
    } catch (_) {
      // A late platform event can arrive as the native view is detaching.
    }
  }

  void _switchLocation(Uri? page, {required bool loading}) {
    _stopProbing();
    setState(() {
      _currentPage = page;
      _snapshot = null;
      _codeFailed = false;
      final official = _isCodePage(page);
      if (!official) {
        _webMode = true;
        _awaitingAuthorization = page != null && isParcelIdentityAuthUri(page);
      } else if (!_awaitingAuthorization && !_pinnedWebView) {
        _webMode = false;
      }
      if (loading) _beginLoad();
    });
    _watchForCode();
  }

  void _watchForCode() {
    if (!_foreground ||
        !_isCodePage(_currentPage) ||
        _snapshot != null ||
        _deadline != null ||
        _failed ||
        _clearing) {
      return;
    }
    _deadline = Timer(const Duration(seconds: 12), () {
      _deadline = null;
      if (mounted && !_awaitingAuthorization && _snapshot == null) {
        setState(() => _codeFailed = true);
      }
    });
  }

  void _stopProbing() {
    _poll?.cancel();
    _deadline?.cancel();
    _poll = null;
    _deadline = null;
    _probeRequested = false;
    _probeCount = 0;
    _generation++;
  }

  void _scheduleProbe([Duration? requestedDelay]) {
    if (!_canProbe) return;
    if (requestedDelay != null) {
      _poll?.cancel();
      _poll = null;
    }
    if (_poll != null) return;
    final delay =
        requestedDelay ??
        switch (_probeCount) {
          0 => const Duration(milliseconds: 400),
          1 => const Duration(milliseconds: 600),
          2 => const Duration(seconds: 1),
          _ => const Duration(seconds: 2),
        };
    final generation = _generation;
    _poll = Timer(delay, () {
      _poll = null;
      unawaited(_probe(generation));
    });
  }

  Future<void> _probe(int generation) async {
    bool current() => _canProbe && generation == _generation;
    if (!current()) return;
    if (_probing) {
      _probeRequested = true;
      return;
    }
    final controller = _controller!;
    _probing = true;
    _probeCount++;
    try {
      final before = await controller.currentUrl();
      if (!current() || before == null) return;
      final page = parcelIdentityWebUri(before);
      if (!_isCodePage(page) || page != _currentPage) {
        _switchLocation(page, loading: false);
        _scheduleProbe();
        return;
      }
      final raw = await controller.runJavaScriptReturningResult(
        parcelIdentityExtractionScript,
      );
      if (!current()) return;
      final after = await controller.currentUrl();
      if (!current() || after == null) return;
      if (before != after) {
        _switchLocation(parcelIdentityWebUri(after), loading: false);
        _scheduleProbe();
        return;
      }
      _applyProbe(parseParcelIdentityProbe(raw, now: widget.now()));
    } catch (_) {
      // Future polls can read a document that is still loading.
    } finally {
      _probing = false;
      if (_probeRequested) {
        _probeRequested = false;
        _scheduleProbe(Duration.zero);
      } else if (current()) {
        _scheduleProbe();
      }
    }
  }

  void _applyProbe(ParcelIdentityProbeResult result) {
    switch (result.status) {
      case ParcelIdentityProbeStatus.ready:
        final snapshot = result.snapshot;
        if (snapshot == null) return;
        _deadline?.cancel();
        _deadline = null;
        final previous = _snapshot;
        final sameImage =
            previous != null &&
            listEquals(previous.barcodeBytes, snapshot.barcodeBytes);
        if (previous == null ||
            previous.hint != snapshot.hint ||
            previous.codeText != snapshot.codeText ||
            !sameImage ||
            _awaitingAuthorization ||
            (_webMode && !_pinnedWebView)) {
          setState(() {
            _snapshot = sameImage
                ? ParcelIdentitySnapshot(
                    barcodeBytes: previous.barcodeBytes,
                    capturedAt: snapshot.capturedAt,
                    codeText: snapshot.codeText,
                    hint: snapshot.hint,
                  )
                : snapshot;
            _awaitingAuthorization = false;
            _codeFailed = false;
            if (!_pinnedWebView) _webMode = false;
          });
        }
      case ParcelIdentityProbeStatus.interactive:
        _deadline?.cancel();
        _deadline = null;
        if (!_awaitingAuthorization || !_webMode || _snapshot != null) {
          setState(() {
            _snapshot = null;
            _awaitingAuthorization = true;
            _webMode = true;
          });
        }
      case ParcelIdentityProbeStatus.loading ||
          ParcelIdentityProbeStatus.failed:
        if (_snapshot != null) {
          setState(() => _snapshot = null);
          _watchForCode();
        }
    }
  }

  void _showWeb() {
    setState(() {
      _pinnedWebView = true;
      _webMode = true;
    });
  }

  void _showNative() {
    if (!_isCodePage(_currentPage)) {
      final target = _isCodePage(_entry) ? _entry : _configured;
      if (_isCodePage(target)) {
        unawaited(_openEntry(target));
        return;
      }
    }
    setState(() {
      _pinnedWebView = false;
      _webMode = false;
      _codeFailed = !_isCodePage(_currentPage) || _failed;
    });
    _watchForCode();
    _scheduleProbe(Duration.zero);
  }

  void _beginLoad() {
    _progress = 0;
    _failed = false;
  }

  void _showFailure() {
    if (!mounted) return;
    _stopProbing();
    setState(() {
      _progress = 100;
      _failed = true;
      _codeFailed = true;
      _snapshot = null;
    });
  }

  Future<void> _refreshHistory(WebViewController controller) async {
    try {
      final canBack = _historyAllowed && await controller.canGoBack();
      if (mounted &&
          identical(_controller, controller) &&
          _historyAllowed &&
          canBack != _canBack) {
        setState(() => _canBack = canBack);
      }
    } on Exception {
      // A view that is being replaced no longer has usable history.
    }
  }

  Future<void> _goBack() async {
    final controller = _controller;
    if (controller == null || !_canBack || _clearing) return;
    try {
      if (await controller.canGoBack()) await controller.goBack();
    } on Exception {
      if (mounted) inform(context, '无法返回上一网页');
    }
  }

  Future<void> _openEntry(Uri entry) async {
    if (_clearing) return;
    _entry = entry;
    _pinnedWebView = false;
    _awaitingAuthorization = false;
    _switchLocation(entry, loading: true);
    final controller = _controller;
    if (controller == null) {
      await _initialize();
      return;
    }
    try {
      await controller.loadRequest(entry);
    } on Exception {
      _showFailure();
    }
  }

  Future<void> _reload() async {
    if (_clearing) return;
    final controller = _controller;
    try {
      final url = await controller?.currentUrl();
      if (!mounted) return;
      final page = url == null ? null : parcelIdentityWebUri(url);
      if (controller == null || page == null) {
        await _openEntry(_entry);
      } else {
        _switchLocation(page, loading: true);
        await controller.reload();
      }
    } on Exception {
      _showFailure();
    }
  }

  Future<void> _clearLogin() async {
    final controller = _controller;
    if (controller == null || _clearing) return;
    final accepted = await confirm(
      context,
      title: '清除身份码网页登录态？',
      message: '将退出内置网页中的淘宝/菜鸟登录状态。其它使用同一 WebView Cookie 存储的内置网页也可能退出登录。',
      action: '清除登录态',
    );
    if (!mounted || !accepted || _clearing) return;
    _stopProbing();
    setState(() {
      _clearing = true;
      _snapshot = null;
    });
    try {
      await WebViewCookieManager().clearCookies();
      await controller.clearCache();
      await controller.clearLocalStorage();
      if (!mounted) return;
      // Keep this WebView's session container, but hide pre-clear back entries.
      setState(() {
        _canBack = false;
        _historyAllowed = false;
        _clearing = false;
      });
      await _openEntry(_entry);
    } on Exception {
      if (mounted) inform(context, '清除未完成，请重试');
    } finally {
      if (mounted && _clearing) {
        setState(() => _clearing = false);
        _watchForCode();
        _scheduleProbe(Duration.zero);
      }
    }
  }

  Future<void> _select(_IdentityMenu item) => switch (item) {
    _IdentityMenu.taobaoLogin => _openEntry(_taobaoLogin),
    _IdentityMenu.configured => _openEntry(_configured),
    _IdentityMenu.official => _openEntry(_official),
    _IdentityMenu.alternate => _openEntry(_alternate),
    _IdentityMenu.reload => _reload(),
    _IdentityMenu.clear => _clearLogin(),
  };

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final showPage = _webMode && !_clearing && !_failed;
    return ParcelIdentityPage(
      session: widget.session,
      now: widget.now,
      brightness: widget.brightness,
      initialStation: widget.initialStation,
      actions: [
        if (_webMode && _canBack)
          IconButton(
            tooltip: '网页后退',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: _clearing ? null : _goBack,
          ),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: _clearing ? null : (_webMode ? _showNative : _showWeb),
          child: Text(_webMode ? '显示身份码' : '原网页'),
        ),
        PopupMenuButton<_IdentityMenu>(
          tooltip: '身份码网页操作',
          enabled: !_clearing,
          onSelected: _select,
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: _IdentityMenu.taobaoLogin,
              child: Text('去淘宝网页登录'),
            ),
            const PopupMenuItem(
              value: _IdentityMenu.configured,
              child: Text('回到配置入口'),
            ),
            const PopupMenuItem(
              value: _IdentityMenu.official,
              child: Text('使用默认官方入口'),
            ),
            const PopupMenuItem(
              value: _IdentityMenu.alternate,
              child: Text('使用备用官方入口'),
            ),
            if (_webMode)
              const PopupMenuItem(
                value: _IdentityMenu.reload,
                child: Text('刷新网页'),
              ),
            PopupMenuItem(
              value: _IdentityMenu.clear,
              enabled: controller != null,
              child: const Text('清除身份码网页登录态'),
            ),
          ],
        ),
      ],
      progress: showPage && _progress < 100 ? _progress / 100 : null,
      webContent: Column(
        children: [
          if (showPage && _awaitingAuthorization && !_pinnedWebView)
            _loginHint(context)
          else
            const SizedBox.shrink(),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (controller != null)
                  IgnorePointer(
                    ignoring: !showPage,
                    child: ExcludeSemantics(
                      excluding: !showPage,
                      child: FocusScope(
                        canRequestFocus: showPage,
                        descendantsAreFocusable: showPage,
                        descendantsAreTraversable: showPage,
                        child: Opacity(
                          opacity: showPage ? 1 : 0,
                          child: WebViewWidget(
                            key: ObjectKey(controller),
                            controller: controller,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!_webMode)
                  ColoredBox(
                    key: const ValueKey('parcel-identity-native-backdrop'),
                    color: campusBase(Theme.of(context).brightness),
                    child: ParcelIdentityNativeCard(
                      snapshot: _snapshot,
                      failed: _codeFailed,
                      boosted:
                          widget
                              .session
                              .data
                              .parcels
                              .settings
                              .boostIdentityBrightness &&
                          _foreground,
                      onRefresh: _clearing ? null : _reload,
                      onShowWeb: _clearing ? null : _showWeb,
                      onLogin: _clearing
                          ? null
                          : () => _openEntry(_taobaoLogin),
                      onUseAlternate: _clearing ? null : _useAlternate,
                    ),
                  )
                else if (_failed)
                  _webFailure()
                else if (controller == null || _clearing)
                  const Center(child: CircularProgressIndicator()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _useAlternate() =>
      _openEntry(_entry == _alternate ? _official : _alternate);

  Widget _loginHint(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text('完成登录或授权后将自动切换为软件内身份码显示', style: theme.textTheme.bodySmall),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => _openEntry(_taobaoLogin),
              child: const Text('去淘宝网页登录'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _webFailure() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('身份码网页加载失败'),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: _reload,
                    child: const Text('重新加载'),
                  ),
                  TextButton(
                    onPressed: _useAlternate,
                    child: Text(_entry == _alternate ? '切换默认入口' : '切换备用入口'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ParcelIdentityPage extends StatelessWidget {
  const ParcelIdentityPage({
    required this.session,
    required this.now,
    required this.brightness,
    required this.webContent,
    this.initialStation,
    this.actions = const [],
    this.progress,
    super.key,
  });

  final CampusSession session;
  final DateTime Function() now;
  final ScreenBrightnessBoost brightness;
  final Widget webContent;
  final String? initialStation;
  final List<Widget> actions;
  final double? progress;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => ParcelBrightnessScope(
      enabled: session.data.parcels.settings.boostIdentityBrightness,
      brightness: brightness,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            '菜鸟身份码',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: actions,
          bottom: progress == null
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  child: LinearProgressIndicator(
                    value: progress == 0 ? null : progress,
                  ),
                ),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              _PickupSummary(
                session: session,
                now: now,
                initialStation: initialStation,
              ),
              Expanded(child: webContent),
            ],
          ),
        ),
      ),
    ),
  );
}

enum _PickupAction { copy, picked }

class _PickupSummary extends StatefulWidget {
  const _PickupSummary({
    required this.session,
    required this.now,
    this.initialStation,
  });

  final CampusSession session;
  final DateTime Function() now;
  final String? initialStation;

  @override
  State<_PickupSummary> createState() => _PickupSummaryState();
}

class _PickupSummaryState extends State<_PickupSummary> {
  late String? _station = widget.initialStation;

  Future<void> _actOn(ParcelItem item) async {
    final action = await showModalBottomSheet<_PickupAction>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.content_copy_outlined),
              title: const Text('复制取件码'),
              onTap: () => Navigator.pop(context, _PickupAction.copy),
            ),
            ListTile(
              leading: const Icon(Icons.check_rounded),
              title: const Text('标记已取'),
              onTap: () => Navigator.pop(context, _PickupAction.picked),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == _PickupAction.picked) {
      await markParcelPicked(context, widget.session, item.id, widget.now);
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: item.code));
      if (mounted) inform(context, '取件码已复制');
    } on Exception {
      if (mounted) inform(context, '无法复制取件码');
    }
  }

  @override
  Widget build(BuildContext context) {
    final center = widget.session.data.parcels;
    final pending = center.pendingItems;
    final station = _station;
    final scoped = station == null
        ? const <ParcelItem>[]
        : pending
              .where((item) => center.resolveStation(item.station) == station)
              .toList();
    final items = scoped.isEmpty ? pending : scoped;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: items.isEmpty
              ? const SizedBox(width: double.infinity, child: Text('暂无待取快递'))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (scoped.isNotEmpty)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              station!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge,
                            ),
                          ),
                          TextButton(
                            onPressed: () => setState(() => _station = null),
                            child: const Text('全部待取'),
                          ),
                        ],
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: items.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 6),
                              itemBuilder: (context, index) {
                                final item = items[index];
                                return Center(
                                  child: ActionChip(
                                    label: Text(
                                      item.code,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontFeatures: tabularFigures,
                                      ),
                                    ),
                                    onPressed: () => _actOn(item),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                          ),
                          onPressed: () => markParcelsPicked(
                            context,
                            widget.session,
                            items.map((item) => item.id),
                            widget.now,
                          ),
                          child: Text('全部已取 (${items.length})'),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

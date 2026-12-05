import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import '../campus_card/campus_card.dart' show ExternalCampusCardAdapter;
import '../campus_card/campus_card_webview_support.dart'
    show campusCardNoCacheHeaders;
import 'exam_import.dart';
import 'exam_models.dart';
import 'exam_parser.dart';
import 'exam_portal_support.dart';

abstract interface class ExamPortalNavigator {
  Future<void> open(
    BuildContext context, {
    required CampusSession session,
    required DateTime Function() now,
  });
}

class WebViewExamPortalNavigator implements ExamPortalNavigator {
  const WebViewExamPortalNavigator();

  @override
  Future<void> open(
    BuildContext context, {
    required CampusSession session,
    required DateTime Function() now,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ExamPortalWebViewPage(session: session, now: now),
    ),
  );
}

class ExamPortalWebViewPage extends StatefulWidget {
  const ExamPortalWebViewPage({
    required this.session,
    required this.now,
    super.key,
  });

  final CampusSession session;
  final DateTime Function() now;

  @override
  State<ExamPortalWebViewPage> createState() => _ExamPortalWebViewPageState();
}

enum _Action { refresh, service, portal, browser, clear }

class _ExamPortalWebViewPageState extends State<ExamPortalWebViewPage> {
  late final _configured = parseExamPortalUrl(
    widget.session.data.exams.portalUrl,
  );
  WebViewController? _controller;
  final _timers = <Timer>[];
  List<CountdownEntry> _matches = const [];
  int _generation = 0;
  int _progress = 0;
  String? _scheduledUrl;
  bool _error = false;
  bool _clearing = false;
  bool _canBack = false;
  bool _scanning = false;
  bool _previewing = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      if (WebViewPlatform.instance == null) {
        _fail();
        return;
      }
      final controller = WebViewController(
        onPermissionRequest: (request) => unawaited(request.deny()),
      );
      bool active() =>
          mounted && identical(_controller, controller) && !_clearing;
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              active() && examPortalNavigationUri(request.url) != null
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onProgress: (progress) {
            if (active() && !_error) setState(() => _progress = progress);
          },
          onPageStarted: (_) {
            if (active()) _beginLoad();
          },
          onPageFinished: (url) {
            if (!active() || _error) return;
            setState(() {
              _ready = true;
              _progress = 100;
            });
            _schedule(url);
            unawaited(_history(controller));
          },
          onUrlChange: (change) {
            if (active() && _ready) {
              _schedule(change.url);
              unawaited(_history(controller));
            }
          },
          onWebResourceError: (error) {
            if (active() && error.isForMainFrame == true) _fail();
          },
        ),
      );
      if (!mounted) return;
      setState(() => _controller = controller);
      await _load(_configured);
    } catch (_) {
      _fail();
    }
  }

  void _cancelScans() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    _scheduledUrl = null;
    _generation++;
  }

  void _beginLoad() {
    _cancelScans();
    setState(() {
      _matches = const [];
      _ready = false;
      _error = false;
      _progress = 0;
    });
  }

  void _fail() {
    if (!mounted) return;
    _cancelScans();
    setState(() {
      _matches = const [];
      _error = true;
      _ready = false;
      _progress = 100;
    });
  }

  Future<void> _load(Uri url) async {
    final controller = _controller;
    if (controller == null) return;
    _beginLoad();
    try {
      await controller.loadRequest(url, headers: campusCardNoCacheHeaders);
    } catch (_) {
      _fail();
    }
  }

  void _schedule(String? url) {
    if (url == _scheduledUrl) return;
    _cancelScans();
    if (_matches.isNotEmpty) setState(() => _matches = const []);
    final page = url == null ? null : examPortalNavigationUri(url);
    if (page == null || !canReadExamPortal(page, _configured)) return;
    _scheduledUrl = url;
    final generation = _generation;
    for (final offset in [300, 1200, 2500]) {
      _timers.add(
        Timer(Duration(milliseconds: offset), () {
          if (generation == _generation) unawaited(_scan());
        }),
      );
    }
  }

  Future<void> _scan({bool manual = false}) async {
    final controller = _controller;
    if (controller == null || _clearing || _scanning || _previewing) return;
    final generation = _generation;
    bool current() => generation == _generation && !_clearing;
    _scanning = true;
    try {
      final before = await controller.currentUrl();
      if (!mounted || !current()) return;
      final url = before == null ? null : examPortalNavigationUri(before);
      if (url == null || !canReadExamPortal(url, _configured)) {
        if (manual) {
          inform(
            context,
            url != null && isExamPortalAuthUri(url, _configured)
                ? '请先登录，再打开考试安排页面'
                : '请在教务入口的考试安排页面同步',
          );
        }
        return;
      }
      final payload = await controller.runJavaScriptReturningResult(
        examPortalExtractionScript(url.origin),
      );
      if (!mounted || !current()) return;
      final after = await controller.currentUrl();
      if (!mounted || !current() || after != before) return;
      final matches = parseExamPortalPayload(payload, now: widget.now());
      if (matches.isNotEmpty) {
        setState(() => _matches = matches);
      } else if (manual) {
        setState(() => _matches = const []);
        inform(context, '本页暂未识别到考试，请打开考试安排后重试');
      }
    } catch (_) {
      if (manual && mounted && current()) inform(context, '同步未完成，请重试');
    } finally {
      _scanning = false;
    }
  }

  Future<void> _history(WebViewController controller) async {
    try {
      final eligible = await controller.canGoBack();
      if (mounted &&
          identical(_controller, controller) &&
          eligible != _canBack) {
        setState(() => _canBack = eligible);
      }
    } catch (_) {
      // A late callback can outlive the page.
    }
  }

  Future<void> _back() async {
    final controller = _controller;
    if (controller == null || !_canBack || _clearing) return;
    try {
      if (await controller.canGoBack() && mounted) await controller.goBack();
    } catch (_) {
      if (mounted) inform(context, '无法返回上一网页');
    }
  }

  Future<void> _preview() async {
    if (_previewing || _matches.isEmpty) return;
    _previewing = true;
    try {
      await reviewExamImport(context, widget.session, _matches, widget.now);
    } finally {
      _previewing = false;
    }
  }

  Future<void> _clearLogin() async {
    final controller = _controller;
    if (controller == null || _clearing) return;
    final accepted = await confirm(
      context,
      title: '清除教务网页登录缓存？',
      message: '教务网页需要重新登录。共享同一网页登录态的一卡通等页面也可能退出登录。',
      action: '清除网页登录缓存',
    );
    if (!mounted || !accepted || _clearing) return;
    _beginLoad();
    setState(() => _clearing = true);
    try {
      await WebViewCookieManager().clearCookies();
      await controller.clearLocalStorage();
      await controller.clearCache();
      if (!mounted) return;
      setState(() {
        _controller = null;
        _clearing = false;
        _canBack = false;
      });
      await _initialize();
    } catch (_) {
      if (mounted) {
        setState(() => _clearing = false);
        inform(context, '清除未完成，请重试');
      }
    }
  }

  Future<void> _choose(_Action action) async {
    if (_clearing) return;
    switch (action) {
      case _Action.refresh:
        final url = await _currentUrl();
        if (!mounted) return;
        if (_controller == null) {
          await _initialize();
        } else {
          await _load(url);
        }
      case _Action.service:
        await _load(Uri.parse(defaultExamPortalUrl));
      case _Action.portal:
        await _load(Uri.parse(scuecPortalHomeUrl));
      case _Action.browser:
        try {
          final opened = await const ExternalCampusCardAdapter().open(
            await _currentUrl(),
          );
          if (!opened && mounted) inform(context, '无法打开系统浏览器');
        } catch (_) {
          if (mounted) inform(context, '无法打开系统浏览器');
        }
      case _Action.clear:
        await _clearLogin();
    }
  }

  Future<Uri> _currentUrl() async {
    try {
      final raw = await _controller?.currentUrl();
      return (raw == null ? null : examPortalNavigationUri(raw)) ?? _configured;
    } catch (_) {
      return _configured;
    }
  }

  @override
  void dispose() {
    _cancelScans();
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => Navigator.of(context).pop()),
        title: const Text('教务同步', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: '网页后退',
            onPressed: _canBack && !_clearing ? _back : null,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          TextButton(
            onPressed: _clearing || controller == null
                ? null
                : () => _scan(manual: true),
            child: const Text('同步本页考场'),
          ),
          PopupMenuButton<_Action>(
            tooltip: '教务网页操作',
            onSelected: _choose,
            enabled: !_clearing,
            itemBuilder: (_) => const [
              PopupMenuItem(value: _Action.refresh, child: Text('刷新')),
              PopupMenuItem(value: _Action.service, child: Text('前往教务系统')),
              PopupMenuItem(value: _Action.portal, child: Text('前往信息门户')),
              PopupMenuItem(value: _Action.browser, child: Text('系统浏览器打开')),
              PopupMenuItem(value: _Action.clear, child: Text('清除网页登录缓存')),
            ],
          ),
        ],
        bottom: _error || _progress >= 100
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(value: _progress / 100),
              ),
      ),
      body: SafeArea(
        child: _error
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('暂时无法加载教务网页'),
                    TextButton(
                      onPressed: () => _choose(_Action.refresh),
                      child: const Text('重试'),
                    ),
                    TextButton(
                      onPressed: () => _choose(_Action.browser),
                      child: const Text('系统浏览器打开'),
                    ),
                  ],
                ),
              )
            : controller == null
            ? const SizedBox.shrink()
            : WebViewWidget(key: ObjectKey(controller), controller: controller),
      ),
      bottomNavigationBar: _matches.isEmpty || _clearing
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                child: FilledButton.tonalIcon(
                  onPressed: _preview,
                  icon: const Icon(Icons.fact_check_outlined),
                  label: Text('识别到 ${_matches.length} 门考试 · 预览并导入'),
                ),
              ),
            ),
    );
  }
}

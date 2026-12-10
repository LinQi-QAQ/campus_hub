import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/campus_session.dart';
import 'campus_card.dart';
import 'campus_card_parser.dart';
import 'campus_card_webview_support.dart';

enum CampusCardRefreshState { idle, refreshing, updated, authRequired, failed }

class CampusCardRefreshResult {
  const CampusCardRefreshResult(this.state, {this.snapshot});

  final CampusCardRefreshState state;
  final CampusCardSnapshot? snapshot;
}

abstract class CampusCardRefresher extends ChangeNotifier {
  bool get isSupported => true;

  Future<CampusCardRefreshResult> refresh(
    Uri site, {
    required Future<void> Function(CampusCardSnapshot) onSnapshot,
  });

  void cancel();

  Widget buildHost(BuildContext context) => const SizedBox.shrink();
}

class WebViewCampusCardRefresher extends CampusCardRefresher {
  _WebViewRefresh? _active;

  @override
  bool get isSupported => WebViewPlatform.instance != null;

  @override
  Future<CampusCardRefreshResult> refresh(
    Uri site, {
    required Future<void> Function(CampusCardSnapshot) onSnapshot,
  }) async {
    if (!isSupported) {
      return const CampusCardRefreshResult(CampusCardRefreshState.idle);
    }
    cancel();
    final attempt = _WebViewRefresh(site, onSnapshot, notifyListeners);
    _active = attempt;
    try {
      return await attempt.start();
    } finally {
      if (identical(_active, attempt)) _active = null;
    }
  }

  @override
  void cancel() {
    final attempt = _active;
    _active = null;
    attempt?.cancel();
  }

  @override
  Widget buildHost(BuildContext context) {
    final controller = _active?.controller;
    if (controller == null) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: IgnorePointer(
        child: FocusScope(
          canRequestFocus: false,
          descendantsAreFocusable: false,
          descendantsAreTraversable: false,
          child: Opacity(
            opacity: 0,
            child: SizedBox(
              width: 2,
              height: 2,
              child: WebViewWidget(
                key: ObjectKey(controller),
                controller: controller,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}

class _WebViewRefresh {
  _WebViewRefresh(this.site, this.onSnapshot, this.onHostChanged);

  static const _sampleOffsets = [
    Duration.zero,
    Duration(milliseconds: 600),
    Duration(milliseconds: 1600),
    Duration(milliseconds: 3200),
  ];

  final Uri site;
  final Future<void> Function(CampusCardSnapshot) onSnapshot;
  final VoidCallback onHostChanged;
  final _result = Completer<CampusCardRefreshResult>();
  final _samples = <Timer>[];
  Timer? _deadline;
  WebViewController? controller;
  Uri? _samplingUrl;
  bool _ready = false;
  bool _reading = false;
  int _generation = 0;
  Duration? _queuedSample;
  CampusCardSnapshot? _latest;
  CampusCardSnapshot? _previousSample;

  Future<CampusCardRefreshResult> start() {
    _deadline = Timer(
      const Duration(seconds: 12),
      () => _finish(CampusCardRefreshState.failed),
    );
    unawaited(_initialize());
    return _result.future;
  }

  Future<void> _initialize() async {
    try {
      if (_businessPage(site.toString()) == null) return;
      final view = WebViewController(
        onPermissionRequest: (request) => unawaited(request.deny()),
      );
      await Future.wait([
        view.setJavaScriptMode(JavaScriptMode.unrestricted),
        view.setOnJavaScriptAlertDialog((_) async {}),
        view.setOnJavaScriptConfirmDialog((_) async => false),
        view.setOnJavaScriptTextInputDialog((_) async => ''),
      ]);
      if (_result.isCompleted) return;
      await view.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _decide,
          onPageStarted: (url) {
            if (_result.isCompleted) return;
            _ready = false;
            _cancelSamples();
            if (!_allowsMainFrame(url)) {
              _finish(CampusCardRefreshState.failed);
            }
          },
          onPageFinished: (url) {
            if (_result.isCompleted) return;
            _ready = true;
            _scheduleSamples(url);
          },
          onUrlChange: (change) {
            if (_result.isCompleted || !_ready) return;
            final url = change.url;
            if (url != null) _scheduleSamples(url);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) {
              _finish(CampusCardRefreshState.failed);
            }
          },
          onHttpAuthRequest: (request) {
            request.onCancel();
            _finish(CampusCardRefreshState.authRequired);
          },
        ),
      );
      if (_result.isCompleted) return;
      controller = view;
      onHostChanged();
      await WidgetsBinding.instance.endOfFrame;
      if (!_result.isCompleted) {
        await view.loadRequest(site, headers: campusCardNoCacheHeaders);
      }
    } catch (_) {
      _finish(CampusCardRefreshState.failed);
    }
  }

  NavigationDecision _decide(NavigationRequest request) {
    if (_result.isCompleted) return NavigationDecision.prevent;
    final uri = campusCardNavigationUri(request.url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return NavigationDecision.prevent;
    }
    if (request.isMainFrame) {
      if (!_allowsMainFrame(request.url)) {
        _finish(CampusCardRefreshState.failed);
        return NavigationDecision.prevent;
      }
      if (_samplingUrl != uri) _cancelSamples();
    }
    return NavigationDecision.navigate;
  }

  bool _allowsMainFrame(String? location) {
    if (location == null) return false;
    final url = campusCardNavigationUri(location);
    if (url == null) return false;
    return canReadCampusCardPage(url, site) || isAuthenticationPage(url, site);
  }

  Uri? _businessPage(String? location) {
    if (_result.isCompleted || location == null) return null;
    final url = campusCardNavigationUri(location);
    if (url == null) return null;
    if (isAuthenticationPage(url, site)) {
      _finish(CampusCardRefreshState.authRequired);
      return null;
    }
    if (canReadCampusCardPage(url, site)) return url;
    _finish(CampusCardRefreshState.failed);
    return null;
  }

  void _cancelSamples() {
    for (final timer in _samples) {
      timer.cancel();
    }
    _samples.clear();
    _samplingUrl = null;
    _previousSample = null;
    _queuedSample = null;
    _generation++;
  }

  void _scheduleSamples(String location) {
    final url = _businessPage(location);
    if (url == null || url == _samplingUrl) return;
    _cancelSamples();
    _samplingUrl = url;
    final generation = _generation;
    for (final offset in _sampleOffsets.skip(1)) {
      _samples.add(Timer(offset, () => _sample(offset, generation)));
    }
    _sample(Duration.zero, generation);
  }

  bool _current(int generation) =>
      !_result.isCompleted && generation == _generation;

  void _sample(Duration offset, int generation) {
    if (!_current(generation)) return;
    if (_reading) {
      _queuedSample = offset;
    } else {
      unawaited(_read(offset, generation));
    }
  }

  Future<void> _read(Duration offset, int generation) async {
    final view = controller;
    if (view == null) return;
    _reading = true;
    try {
      final location = await view.currentUrl();
      if (!_current(generation)) return;
      final url = _businessPage(location);
      if (url == null || url != _samplingUrl) return;
      final result = await view.runJavaScriptReturningResult(
        campusCardVisibleTextScript(url.origin),
      );
      if (!_current(generation)) return;
      final currentLocation = await view.currentUrl();
      if (!_current(generation) || _businessPage(currentLocation) != url) {
        return;
      }
      final snapshot = parseCampusCardSnapshot(
        decodeCampusCardVisibleText(result),
      );
      if (!hasCampusCardData(snapshot)) {
        _previousSample = null;
        return;
      }
      if (snapshot != _latest) {
        await onSnapshot(snapshot);
        if (!_current(generation)) return;
        _latest = snapshot;
      }
      // Wait through the 1600ms sample before early-finishing so async XHR
      // updates can replace cached non-zero DOM values or zero placeholders.
      if (offset >= _sampleOffsets[2] &&
          snapshot == _previousSample &&
          snapshot.balance != null &&
          snapshot.pendingBalance != null &&
          (snapshot.balance! > 0 || snapshot.pendingBalance! > 0)) {
        _finish(CampusCardRefreshState.updated);
      }
      _previousSample = snapshot;
    } catch (_) {
      if (_current(generation)) _previousSample = null;
    } finally {
      _reading = false;
      if (_current(generation) && offset == _sampleOffsets.last) {
        _finish(
          _latest == null
              ? CampusCardRefreshState.failed
              : CampusCardRefreshState.updated,
        );
      }
      if (_queuedSample case final queued?) {
        _queuedSample = null;
        _sample(queued, _generation);
      }
    }
  }

  void cancel() => _finish(CampusCardRefreshState.idle);

  void _finish(CampusCardRefreshState state) {
    if (_result.isCompleted) return;
    _deadline?.cancel();
    _cancelSamples();
    final attached = controller != null;
    controller = null;
    _result.complete(
      CampusCardRefreshResult(
        state,
        snapshot: state == CampusCardRefreshState.updated ? _latest : null,
      ),
    );
    if (attached) onHostChanged();
  }
}

class CampusCardRefreshController extends ChangeNotifier
    with WidgetsBindingObserver {
  CampusCardRefreshController({
    required this.session,
    required this.now,
    CampusCardRefresher? refresher,
    Duration launchDelay = const Duration(milliseconds: 500),
    this.cooldown = Duration.zero,
  }) : _refresher = refresher ?? WebViewCampusCardRefresher(),
       _ownsRefresher = refresher == null,
       _configuredUrl = session.data.campusCard.url {
    if (!_refresher.isSupported) return;
    WidgetsBinding.instance.addObserver(this);
    session.addListener(_settingsChanged);
    _refresher.addListener(_hostChanged);
    _launch = Timer(launchDelay, () {
      _launch = null;
      unawaited(_autoRefresh());
    });
  }

  final CampusSession session;
  final DateTime Function() now;
  final Duration cooldown;
  final CampusCardRefresher _refresher;
  final bool _ownsRefresher;
  String _configuredUrl;
  Timer? _launch;
  DateTime? _lastAttempt;
  int _token = 0;
  int _pauseCount = 0;
  bool _backgrounded = false;
  bool _automatic = false;
  bool _disposed = false;
  CampusCardRefreshState _state = CampusCardRefreshState.idle;

  CampusCardRefreshState get state => _state;
  Widget buildHost(BuildContext context) => _refresher.buildHost(context);

  bool get _autoEnabled =>
      session.data.preferences.showServiceSection &&
      session.data.campusCard.autoRefreshOnLaunch;

  bool get _foreground => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed => true,
    _ => false,
  };

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (_backgrounded) {
          _backgrounded = false;
          if (_launch == null) unawaited(_autoRefresh());
        }
      case AppLifecycleState.hidden ||
          AppLifecycleState.paused ||
          AppLifecycleState.detached:
        _backgrounded = true;
        cancel();
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _settingsChanged() {
    final url = session.data.campusCard.url;
    if (_configuredUrl != url) {
      _configuredUrl = url;
      _lastAttempt = null;
      cancel();
      _setState(CampusCardRefreshState.idle);
    } else if (_automatic && !_autoEnabled) {
      cancel();
    }
  }

  Future<void> _autoRefresh() async {
    if (!_foreground ||
        !_autoEnabled ||
        state == CampusCardRefreshState.authRequired) {
      return;
    }
    final last = _lastAttempt;
    if (cooldown > Duration.zero &&
        last != null &&
        now().difference(last) <= cooldown) {
      return;
    }
    await _refresh(automatic: true);
  }

  Future<void> refreshNow() => _refresh(automatic: false);

  Future<void> _refresh({required bool automatic}) async {
    if (_disposed ||
        _pauseCount > 0 ||
        state == CampusCardRefreshState.refreshing ||
        !_refresher.isSupported) {
      return;
    }
    var expectedCard = session.data.campusCard;
    final openingUrl = expectedCard.url;
    final token = ++_token;
    _automatic = automatic;
    _lastAttempt = now();
    _setState(CampusCardRefreshState.refreshing);
    CampusCardSnapshot? lastSaved;

    bool current() =>
        !_disposed &&
        token == _token &&
        session.data.campusCard.url == openingUrl;

    Future<void> save(CampusCardSnapshot snapshot) async {
      if (!current() || !hasCampusCardData(snapshot) || snapshot == lastSaved) {
        return;
      }
      CampusCardInfo? saved;
      await session.update((data) {
        if (!current() || !identical(data.campusCard, expectedCard)) {
          return data;
        }
        final card = data.campusCard.mergeSnapshot(snapshot, now());
        saved = card;
        return data.copyWith(campusCard: card);
      });
      if (saved case final card?) {
        expectedCard = card;
        lastSaved = snapshot;
      }
    }

    try {
      final result = await _refresher.refresh(
        parseServiceUrl(openingUrl),
        onSnapshot: save,
      );
      if (!current()) return;
      final snapshot = result.snapshot;
      if (result.state == CampusCardRefreshState.updated && snapshot != null) {
        await save(snapshot);
      }
      if (current()) {
        _setState(
          identical(session.data.campusCard, expectedCard)
              ? result.state
              : CampusCardRefreshState.idle,
        );
      }
    } catch (_) {
      if (current()) _setState(CampusCardRefreshState.failed);
    } finally {
      if (token == _token) _automatic = false;
    }
  }

  void pause() {
    _pauseCount++;
    cancel();
  }

  void resume() {
    if (_pauseCount > 0) _pauseCount--;
  }

  void clearAuthenticationHint() {
    if (state == CampusCardRefreshState.authRequired ||
        state == CampusCardRefreshState.failed) {
      _setState(CampusCardRefreshState.idle);
    }
  }

  void cancel() {
    _token++;
    _automatic = false;
    if (state == CampusCardRefreshState.refreshing) {
      _refresher.cancel();
      _setState(CampusCardRefreshState.idle);
    }
  }

  void _hostChanged() {
    if (!_disposed) notifyListeners();
  }

  void _setState(CampusCardRefreshState state) {
    if (_disposed || _state == state) return;
    _state = state;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _launch?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    session.removeListener(_settingsChanged);
    _refresher.removeListener(_hostChanged);
    cancel();
    if (_ownsRefresher) _refresher.dispose();
    super.dispose();
  }
}

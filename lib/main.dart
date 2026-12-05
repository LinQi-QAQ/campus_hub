import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'core/app_info.dart';
import 'core/app_settings.dart';
import 'core/campus_data.dart';
import 'core/campus_session.dart';
import 'core/device_store.dart';
import 'core/open_source_meta.dart';
import 'core/ui.dart';
import 'core/wallpaper_store.dart';
import 'features/campus_card/campus_card.dart';
import 'features/campus_card/campus_card_navigation.dart';
import 'features/campus_card/campus_card_refresh.dart';
import 'features/campus_card/campus_card_webview_page.dart';
import 'features/exams/exam_portal_webview_page.dart';
import 'features/home/home_page.dart';
import 'features/home_widget/home_widget_bridge.dart';
import 'features/parcels/parcel_capture_bridge.dart';
import 'features/parcels/parcel_center_page.dart';
import 'features/parcels/parcel_identity_webview_page.dart';
import 'features/schedule/week_page.dart';
import 'features/settings/settings_page.dart';

void main() => runApp(const CampusApp());

class CampusApp extends StatefulWidget {
  const CampusApp({
    super.key,
    this.store,
    this.now = DateTime.now,
    this.adapter = const ExternalCampusCardAdapter(),
    this.cardNavigator = const WebViewCampusCardNavigator(),
    this.cardRefresher,
    this.examPortalNavigator = const WebViewExamPortalNavigator(),
    this.appInfo = const SystemAppInfo(),
    this.parcelCaptureBridge = const PlatformParcelCaptureBridge(),
    this.parcelIdentityNavigator = const WebViewParcelIdentityNavigator(),
    this.wallpaperStore,
    this.homeWidgetBridge = const PlatformHomeWidgetBridge(),
  });

  final CampusStore? store;
  final DateTime Function() now;
  final CampusCardAdapter adapter;
  final CampusCardNavigator cardNavigator;
  final CampusCardRefresher? cardRefresher;
  final ExamPortalNavigator examPortalNavigator;
  final AppInfo appInfo;
  final ParcelCaptureBridge parcelCaptureBridge;
  final ParcelIdentityNavigator parcelIdentityNavigator;
  final WallpaperStore? wallpaperStore;
  final HomeWidgetBridge? homeWidgetBridge;

  @override
  State<CampusApp> createState() => _CampusAppState();
}

class _CampusAppState extends State<CampusApp> {
  late final _store = widget.store ?? DeviceStore();
  late final _wallpapers = widget.wallpaperStore ?? DeviceWallpaperStore();
  late var _loading = _load();
  CampusSession? _session;
  AppPreferences _preferences = const AppPreferences();
  AppPreferences? _appearancePreview;

  AppPreferences get _appearance => _appearancePreview ?? _preferences;

  Future<CampusSession> _load() async {
    final data = await _store.load() ?? CampusData.defaults(widget.now());
    final session = CampusSession(_store, data);
    if (mounted) {
      _session = session;
      session.addListener(_syncPreferences);
      _syncPreferences();
    } else {
      session.dispose();
    }
    return session;
  }

  void _syncPreferences() {
    final next = _session!.data.preferences;
    if (!identical(next, _preferences)) setState(() => _preferences = next);
  }

  void _previewAppearance(AppPreferences? preferences) {
    if (mounted && !identical(_appearancePreview, preferences)) {
      setState(() => _appearancePreview = preferences);
    }
  }

  @override
  void dispose() {
    _session?.dispose();
    if (widget.wallpaperStore == null) _wallpapers.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: OpenSourceMeta.appDisplayName,
    debugShowCheckedModeBanner: false,
    locale: const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    supportedLocales: const [
      Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    ],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: campusTheme(Brightness.light, _appearance),
    darkTheme: campusTheme(Brightness.dark, _appearance),
    themeAnimationDuration: Duration.zero,
    themeMode: switch (_appearance.themeMode) {
      AppThemeMode.system => ThemeMode.system,
      AppThemeMode.light => ThemeMode.light,
      AppThemeMode.dark => ThemeMode.dark,
    },
    builder: (context, child) => CampusBackdrop(
      preferences: _appearance,
      store: _wallpapers,
      child: child!,
    ),
    home: FutureBuilder(
      future: _loading,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text(OpenSourceMeta.appDisplayName)),
            body: PageColumn(
              children: [
                const SectionTitle('本机数据读取失败'),
                Text(messageFor(snapshot.error!)),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => setState(() => _loading = _load()),
                  child: const Text('重试'),
                ),
              ],
            ),
          );
        }
        return _CampusShell(
          session: snapshot.requireData,
          now: widget.now,
          adapter: widget.adapter,
          cardNavigator: widget.cardNavigator,
          cardRefresher: widget.cardRefresher,
          examPortalNavigator: widget.examPortalNavigator,
          appInfo: widget.appInfo,
          parcelCaptureBridge: widget.parcelCaptureBridge,
          parcelIdentityNavigator: widget.parcelIdentityNavigator,
          wallpaperStore: _wallpapers,
          previewAppearance: _previewAppearance,
          homeWidgetBridge:
              widget.homeWidgetBridge ?? const PlatformHomeWidgetBridge(),
        );
      },
    ),
  );
}

class _CampusShell extends StatefulWidget {
  const _CampusShell({
    required this.session,
    required this.now,
    required this.adapter,
    required this.cardNavigator,
    required this.cardRefresher,
    required this.examPortalNavigator,
    required this.appInfo,
    required this.parcelCaptureBridge,
    required this.parcelIdentityNavigator,
    required this.wallpaperStore,
    required this.previewAppearance,
    required this.homeWidgetBridge,
  });

  final CampusSession session;
  final DateTime Function() now;
  final CampusCardAdapter adapter;
  final CampusCardNavigator cardNavigator;
  final CampusCardRefresher? cardRefresher;
  final ExamPortalNavigator examPortalNavigator;
  final AppInfo appInfo;
  final ParcelCaptureBridge parcelCaptureBridge;
  final ParcelIdentityNavigator parcelIdentityNavigator;
  final WallpaperStore wallpaperStore;
  final ValueChanged<AppPreferences?> previewAppearance;
  final HomeWidgetBridge homeWidgetBridge;

  @override
  State<_CampusShell> createState() => _CampusShellState();
}

class _CampusShellState extends State<_CampusShell> {
  static const _titles = [OpenSourceMeta.appDisplayName, '周课表', '设置'];
  int _tab = 0;
  late final _parcelCapture = ParcelCaptureController(
    session: widget.session,
    bridge: widget.parcelCaptureBridge,
    now: widget.now,
  );
  late final _cardRefresh = CampusCardRefreshController(
    session: widget.session,
    refresher: widget.cardRefresher,
    now: widget.now,
  );
  late final HomeWidgetController _homeWidgets;
  CampusWidgetLaunchAction? _pendingShortcut;
  CampusWidgetLaunchAction? _activeShortcut;
  int _shortcutGeneration = 0;

  @override
  void initState() {
    super.initState();
    _homeWidgets = HomeWidgetController(
      session: widget.session,
      bridge: widget.homeWidgetBridge,
      now: widget.now,
      onLaunchAction: _receiveWidgetShortcut,
    );
  }

  void _receiveWidgetShortcut(CampusWidgetLaunchAction action) {
    final queued = _pendingShortcut != null;
    _pendingShortcut = action;
    if (queued) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final shortcut = _pendingShortcut;
      _pendingShortcut = null;
      if (mounted && shortcut != null) unawaited(_openWidgetShortcut(shortcut));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _openWidgetShortcut(CampusWidgetLaunchAction action) async {
    final navigator = Navigator.of(context);
    Route<dynamic>? top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    if (top is PopupRoute) return;
    if (action == CampusWidgetLaunchAction.home) {
      navigator.popUntil((route) => route.isFirst);
      if (_tab != 0) setState(() => _tab = 0);
      return;
    }
    final name = action == CampusWidgetLaunchAction.parcels
        ? ParcelCenterPage.routeName
        : WebViewParcelIdentityNavigator.routeName;
    if (top?.settings.name == name || _activeShortcut == action) return;
    if (top?.settings.name == ParcelCenterPage.routeName ||
        top?.settings.name == WebViewParcelIdentityNavigator.routeName) {
      navigator.popUntil((route) => route.isFirst);
    }
    _activeShortcut = action;
    final generation = ++_shortcutGeneration;
    try {
      if (action == CampusWidgetLaunchAction.parcels) {
        await navigator.push<void>(
          MaterialPageRoute(
            settings: RouteSettings(name: name),
            builder: (_) => ParcelCenterPage(
              session: widget.session,
              capture: _parcelCapture,
              now: widget.now,
              identityNavigator: widget.parcelIdentityNavigator,
            ),
          ),
        );
      } else {
        await widget.parcelIdentityNavigator.open(
          context,
          session: widget.session,
          now: widget.now,
        );
      }
    } on Exception {
      if (mounted) inform(context, '无法打开小组件快捷入口');
    } finally {
      if (_shortcutGeneration == generation) _activeShortcut = null;
    }
  }

  @override
  void dispose() {
    _homeWidgets.dispose();
    _cardRefresh.dispose();
    _parcelCapture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) {
      final term = widget.session.data.schedule.term;
      return Scaffold(
        appBar: AppBar(
          title: Text(
            _titles[_tab],
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Stack(
            children: [
              IndexedStack(
                index: _tab,
                children: [
                  HomePage(
                    session: widget.session,
                    now: widget.now,
                    adapter: widget.adapter,
                    cardNavigator: widget.cardNavigator,
                    cardRefresh: _cardRefresh,
                    examPortalNavigator: widget.examPortalNavigator,
                    parcelCapture: _parcelCapture,
                    parcelIdentityNavigator: widget.parcelIdentityNavigator,
                    openWeek: () => setState(() => _tab = 1),
                  ),
                  WeekPage(
                    key: ValueKey((term.startDate, term.monday, term.weeks)),
                    session: widget.session,
                    now: widget.now,
                    active: _tab == 1,
                  ),
                  SettingsPage(
                    session: widget.session,
                    appInfo: widget.appInfo,
                    now: widget.now,
                    parcelCapture: _parcelCapture,
                    wallpaperStore: widget.wallpaperStore,
                    previewAppearance: widget.previewAppearance,
                    homeWidgetController: _homeWidgets,
                    examPortalNavigator: widget.examPortalNavigator,
                  ),
                ],
              ),
              Positioned(
                left: 0,
                top: 0,
                child: ListenableBuilder(
                  listenable: _cardRefresh,
                  builder: (context, _) => _cardRefresh.buildHost(context),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (index) => setState(() => _tab = index),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: '首页',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_view_week_outlined),
              selectedIcon: Icon(Icons.calendar_view_week_rounded),
              label: '周课表',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: '设置',
            ),
          ],
        ),
      );
    },
  );
}

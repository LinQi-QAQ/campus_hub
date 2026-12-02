import 'dart:convert';

import 'package:campus_hub/core/app_info.dart';
import 'package:campus_hub/core/app_settings.dart';
import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/core/device_store.dart';
import 'package:campus_hub/core/open_source_meta.dart';
import 'package:campus_hub/core/wallpaper_store.dart';
import 'package:campus_hub/features/schedule/schedule.dart';
import 'package:campus_hub/features/settings/about_page.dart';
import 'package:campus_hub/features/settings/app_settings_page.dart';
import 'package:campus_hub/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _fakeInfo = _AppInfoFixture();
final _now = DateTime(2026, 11, 23, 8, 10);

class _AppInfoFixture implements AppInfo {
  const _AppInfoFixture();

  @override
  Future<AppRuntimeInfo> read() async => const AppRuntimeInfo(
    version: '3.7.2',
    buildNumber: '68',
    packageName: 'com.linqi.campus_hub',
    platform: 'Android',
  );
}

class _Store implements CampusStore {
  _Store(CampusData data) : _serialized = jsonEncode(data.toJson());
  String _serialized;
  CampusData get data => CampusData.fromJson(jsonDecode(_serialized));

  @override
  Future<CampusData> load() async => data;

  @override
  Future<void> save(CampusData data) async {
    _serialized = jsonEncode(data.toJson());
  }
}

class _LicenseFixture extends CachingAssetBundle {
  _LicenseFixture(this.text);
  final String? text;

  @override
  Future<ByteData> load(String key) async {
    final document = text;
    if (key != 'assets/LICENSE' || document == null) {
      throw FlutterError('Missing asset');
    }
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(document)));
  }
}

class _Wallpapers extends WallpaperStore {
  static const path = '/private/appearance/wallpaper.jpg';
  int clears = 0;
  final loaded = <String?>[];

  @override
  Future<String?> pick() async => path;

  @override
  Future<ImageProvider?> load(String? path) async {
    loaded.add(path);
    return null;
  }

  @override
  Future<void> clear() async => clears++;
}

CampusData _seed({AppPreferences preferences = const AppPreferences()}) {
  final defaults = CampusData.defaults(_now);
  final term = TermSettings(
    monday: defaults.schedule.term.monday,
    weeks: 22,
    slots: defaults.schedule.term.slots,
    showWeekends: true,
  );
  return defaults.copyWith(
    preferences: preferences,
    schedule: Schedule(term, [
      Course(
        title: '私有课程',
        room: '私有教室',
        teacher: '私有老师',
        day: 1,
        firstSlot: 1,
        lastSlot: 1,
        firstWeek: 1,
        lastWeek: 8,
      ),
    ]),
    campusCardUrl: 'https://private.invalid/campus',
  );
}

void _phoneSize(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openSettings(
  WidgetTester tester, {
  String page = '软件基本设置',
}) async {
  await _tap(tester, find.widgetWithText(NavigationDestination, '设置'));
  expect(find.text('软件'), findsOneWidget);
  await _tap(tester, find.text(page));
}

void main() {
  testWidgets(
    'appearance controls update the theme, preview a drag and persist the released value',
    (tester) async {
      _phoneSize(tester);
      final store = _Store(_seed());
      final wallpapers = _Wallpapers();
      addTearDown(wallpapers.dispose);
      await tester.pumpWidget(
        CampusApp(
          store: store,
          appInfo: _fakeInfo,
          now: () => _now,
          wallpaperStore: wallpapers,
        ),
      );
      await tester.pumpAndSettle();
      await _openSettings(tester);
      await _tap(tester, find.text('澎湃晴蓝'));
      expect(store.data.preferences.accentColor, AppAccentColor.sky);
      expect(
        tester
            .widget<MaterialApp>(find.byType(MaterialApp))
            .theme!
            .colorScheme
            .primary,
        const Color(0xff2563eb),
      );
      await _tap(tester, find.text('南湖晨雾'));
      expect(
        store.data.preferences.backgroundPreset,
        AppBackgroundPreset.nanhu,
      );
      expect(find.byType(ImageFiltered), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      final blur = find.byKey(const ValueKey('blur'));
      await tester.ensureVisible(blur);
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(tester.getCenter(blur));
      await gesture.moveBy(const Offset(-45, 0));
      await tester.pump();
      final preview = tester.widget<Slider>(blur).value;
      expect(preview, isNot(6));
      expect(store.data.preferences.backgroundBlur, 6);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(store.data.preferences.backgroundBlur, preview);
      await _tap(tester, find.text('选择相册壁纸'));
      expect(
        store.data.preferences.backgroundPreset,
        AppBackgroundPreset.custom,
      );
      expect(store.data.preferences.customBackgroundPath, _Wallpapers.path);
      expect(wallpapers.loaded, contains(_Wallpapers.path));
      expect(find.byType(ImageFiltered), findsNothing);
      await _tap(tester, find.text('清除壁纸'));
      expect(wallpapers.clears, 1);
      expect(store.data.preferences.customBackgroundPath, isNull);
      expect(store.data.preferences.backgroundPreset, AppBackgroundPreset.none);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'theme follows system or overrides immediately and persists on reopening',
    (tester) async {
      _phoneSize(tester);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(dispatcher.clearPlatformBrightnessTestValue);
      final store = _Store(_seed());
      await tester.pumpWidget(
        CampusApp(store: store, appInfo: _fakeInfo, now: () => _now),
      );
      await tester.pumpAndSettle();
      await _openSettings(tester);
      Brightness brightness() =>
          Theme.of(tester.element(find.byType(AppSettingsPage))).brightness;
      expect(brightness(), Brightness.dark);
      expect(find.text('版本 3.7.2（构建 68）'), findsOneWidget);
      expect(find.text('包名 com.linqi.campus_hub'), findsOneWidget);
      expect(find.text('平台 Android'), findsOneWidget);
      expect(find.text('1 条课程 · 22 周 · 每日 10 节'), findsOneWidget);
      await _tap(tester, find.text('浅色'));
      expect(brightness(), Brightness.light);
      expect(store.data.preferences.themeMode, AppThemeMode.light);
      await _tap(tester, find.text('深色'));
      expect(brightness(), Brightness.dark);
      expect(store.data.preferences.themeMode, AppThemeMode.dark);
      dispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(brightness(), Brightness.dark);
      await _tap(tester, find.text('跟随系统'));
      expect(brightness(), Brightness.light);
      expect(store.data.preferences.themeMode, AppThemeMode.system);
      await _tap(tester, find.text('深色'));
      await tester.pumpWidget(const SizedBox.shrink());

      await tester.pumpWidget(
        CampusApp(store: store, appInfo: _fakeInfo, now: () => _now),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'homepage switches hide content and start and stop its countdown clock',
    (tester) async {
      _phoneSize(tester);
      final store = _Store(_seed());
      var clockReads = 0;
      await tester.pumpWidget(
        CampusApp(
          store: store,
          appInfo: _fakeInfo,
          now: () {
            clockReads++;
            return _now;
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('正在上课'), findsOneWidget);
      expect(find.text('校园服务'), findsOneWidget);
      await _openSettings(tester);
      await _tap(tester, find.text('显示下节课倒计时卡片'));
      await _tap(tester, find.text('首页显示校园服务区'));
      expect(store.data.preferences.showCountdownCard, isFalse);
      expect(store.data.preferences.showServiceSection, isFalse);
      await _tap(tester, find.byType(BackButton));
      await _tap(tester, find.widgetWithText(NavigationDestination, '首页'));
      expect(find.text('正在上课'), findsNothing);
      expect(find.text('校园服务'), findsNothing);
      expect(find.text('今日课表'), findsOneWidget);
      final pausedAt = clockReads;
      await tester.pump(const Duration(seconds: 3));
      expect(clockReads, pausedAt);

      await _openSettings(tester);
      await _tap(tester, find.text('显示下节课倒计时卡片'));
      await _tap(tester, find.byType(BackButton));
      await _tap(tester, find.widgetWithText(NavigationDestination, '首页'));
      expect(find.text('正在上课'), findsOneWidget);
      expect(find.text('校园服务'), findsNothing);
      final resumedAt = clockReads;
      await tester.pump(const Duration(seconds: 1));
      expect(clockReads, greaterThan(resumedAt));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'clear and reset only persist after confirmation with different scopes',
    (tester) async {
      _phoneSize(tester);
      final initial = _seed(
        preferences: const AppPreferences(
          themeMode: AppThemeMode.dark,
          showServiceSection: false,
          backgroundPreset: AppBackgroundPreset.custom,
          customBackgroundPath: _Wallpapers.path,
        ),
      );
      final store = _Store(initial);
      final wallpapers = _Wallpapers();
      addTearDown(wallpapers.dispose);
      await tester.pumpWidget(
        CampusApp(
          store: store,
          appInfo: _fakeInfo,
          now: () => _now,
          wallpaperStore: wallpapers,
        ),
      );
      await tester.pumpAndSettle();
      await _openSettings(tester);
      await _tap(tester, find.text('清空全部课程'));
      expect(find.text('清空全部课程？'), findsOneWidget);
      expect(store.data.toJson(), initial.toJson());
      await _tap(tester, find.text('取消'));
      expect(store.data.toJson(), initial.toJson());
      await _tap(tester, find.text('清空全部课程'));
      await _tap(tester, find.text('确认清空'));
      final cleared = initial.copyWith(
        schedule: Schedule(initial.schedule.term, []),
      );
      expect(store.data.toJson(), cleared.toJson());

      await _tap(tester, find.text('重置软件所有本机数据'));
      expect(find.textContaining('导出完整备份'), findsOneWidget);
      expect(store.data.toJson(), cleared.toJson());
      await _tap(tester, find.text('取消'));
      expect(store.data.toJson(), cleared.toJson());
      expect(wallpapers.clears, 0);
      await _tap(tester, find.text('重置软件所有本机数据'));
      await _tap(tester, find.text('确认重置'));
      expect(store.data.toJson(), CampusData.defaults(_now).toJson());
      expect(wallpapers.clears, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'about entry displays the build, repository links and opens native licenses',
    (tester) async {
      _phoneSize(tester);
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: _LicenseFixture(null),
          child: CampusApp(
            store: _Store(_seed()),
            appInfo: _fakeInfo,
            now: () => _now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _openSettings(tester, page: '关于与开源');
      expect(find.text('3.7.2（构建 68）'), findsOneWidget);
      expect(find.text('com.linqi.campus_hub'), findsOneWidget);
      expect(OpenSourceMeta.licenseName, 'MIT License');
      expect(
        OpenSourceMeta.repositoryUrl,
        'https://github.com/LinQi-QAQ/campus_hub',
      );
      expect(
        OpenSourceMeta.issuesUrl,
        'https://github.com/LinQi-QAQ/campus_hub/issues',
      );
      expect(find.text('MIT License'), findsOneWidget);
      expect(find.text('打开仓库'), findsOneWidget);
      expect(find.text('复制仓库链接'), findsOneWidget);
      expect(find.text('打开反馈页面'), findsOneWidget);
      expect(find.text('即将开源至 GitHub 仓库'), findsNothing);
      await _tap(tester, find.text('本项目开源协议'));
      expect(find.text('暂无法读取项目协议全文。'), findsOneWidget);
      await _tap(tester, find.byType(BackButton));
      await tester.tap(find.text('第三方开源组件许可'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LicensePage), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('about page shows placeholder when repository links are empty', (
    tester,
  ) async {
    _phoneSize(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: AboutPage(
          appInfo: _fakeInfo,
          repositoryUrl: '',
          issuesUrl: '',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('即将开源至 GitHub 仓库'), findsOneWidget);
    expect(find.text('打开仓库'), findsNothing);
    expect(find.text('打开反馈页面'), findsNothing);
  });

  testWidgets('the about page displays the real bundled MIT license', (
    tester,
  ) async {
    _phoneSize(tester);
    final text = await tester.runAsync(
      () => rootBundle.loadString('assets/LICENSE'),
    );
    expect(text, contains('Copyright (c) 2026 LinQi'));
    expect(text, contains('Permission is hereby granted, free of charge'));
    await tester.pumpWidget(
      const MaterialApp(home: AboutPage(appInfo: _fakeInfo)),
    );
    await tester.pumpAndSettle();
    expect(find.text('MIT License'), findsOneWidget);
    await _tap(tester, find.text('本项目开源协议'));
    final page = tester.element(find.widgetWithText(AppBar, '本项目开源协议'));
    await tester.runAsync(
      () => DefaultAssetBundle.of(page).loadString('assets/LICENSE'),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      text,
    );
  });

  testWidgets(
    'configured HTTPS links and bundled license text render on the about page',
    (tester) async {
      _phoneSize(tester);
      const text = '这是测试用的协议正文样例。';
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: _LicenseFixture(text),
          child: const MaterialApp(
            home: AboutPage(
              appInfo: _fakeInfo,
              repositoryUrl: 'https://example.invalid/project',
              issuesUrl: 'https://example.invalid/project/issues',
              licenseName: '协议样例',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('打开仓库'), findsOneWidget);
      expect(find.text('复制仓库链接'), findsOneWidget);
      expect(find.text('打开反馈页面'), findsOneWidget);
      expect(find.text('即将开源至 GitHub 仓库'), findsNothing);
      await _tap(tester, find.text('本项目开源协议'));
      expect(find.text('协议样例'), findsOneWidget);
      expect(find.text(text), findsOneWidget);
    },
  );
}

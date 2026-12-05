import 'dart:convert';

import 'package:campus_hub/core/app_info.dart';
import 'package:campus_hub/core/app_settings.dart';
import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/features/parcels/parcel_models.dart';
import 'package:campus_hub/features/schedule/schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'all built-in accents and backgrounds round-trip with appearance values',
    () {
      expect(AppAccentColor.values.length, 6);
      expect(AppBackgroundPreset.values.length, 6);
      for (final accent in AppAccentColor.values) {
        for (final preset in AppBackgroundPreset.values) {
          final original = AppPreferences(
            themeMode: AppThemeMode.dark,
            showServiceSection: false,
            accentColor: accent,
            backgroundPreset: preset,
            customBackgroundPath: preset == AppBackgroundPreset.custom
                ? '/private/appearance/wallpaper.webp'
                : null,
            cardOpacity: 0.65,
            courseOpacity: 0.81,
            backgroundBlur: 12,
            backgroundDim: 0.38,
          );
          final restored = AppPreferences.fromJson(
            jsonDecode(jsonEncode(original.toJson())),
          );
          expect(restored.toJson(), original.toJson());
        }
      }
    },
  );

  test(
    'appearance clamps finite bounds and defaults unknown or malformed values',
    () {
      final clamped = AppPreferences.fromJson({
        'accentColor': 'unknown',
        'backgroundPreset': 42,
        'customBackgroundPath': [],
        'cardOpacity': 1.4,
        'courseOpacity': 0.2,
        'backgroundBlur': 40,
        'backgroundDim': -0.1,
      });
      expect(
        (
          clamped.cardOpacity,
          clamped.courseOpacity,
          clamped.backgroundBlur,
          clamped.backgroundDim,
        ),
        (0.98, 0.65, 20, 0),
      );
      expect(clamped.accentColor, AppAccentColor.forest);
      expect(clamped.backgroundPreset, AppBackgroundPreset.none);
      expect(clamped.customBackgroundPath, isNull);
      final malformed = AppPreferences.fromJson({
        'cardOpacity': double.nan,
        'courseOpacity': '0.8',
        'backgroundBlur': double.infinity,
        'backgroundDim': false,
      });
      expect(malformed.toJson(), const AppPreferences().toJson());
      const path = '/private/appearance/wallpaper.jpg';
      expect(
        const AppPreferences(customBackgroundPath: path)
            .copyWith(clearCustomBackground: true)
            .customBackgroundPath,
        isNull,
      );
    },
  );

  test('v1 preferences without appearance fields preserve display and theme choices', () {
    final old = AppPreferences.fromJson({
      'themeMode': 'dark',
      'showCountdownCard': false,
      'showServiceSection': false,
    });
    expect(
      old.toJson(),
      const AppPreferences(
        themeMode: AppThemeMode.dark,
        showCountdownCard: false,
        showServiceSection: false,
      ).toJson(),
    );
  });

  test(
    'preferences round-trip each theme and independent homepage switches',
    () {
      for (final theme in AppThemeMode.values) {
        const original = AppPreferences();
        final changed = original.copyWith(
          themeMode: theme,
          showCountdownCard: false,
          showExamCard: false,
        );
        final restored = AppPreferences.fromJson(
          jsonDecode(jsonEncode(changed.toJson())),
        );
        expect(restored.themeMode, theme);
        expect(restored.showCountdownCard, isFalse);
        expect(restored.showExamCard, isFalse);
        expect(restored.showServiceSection, isTrue);
        expect(original.themeMode, AppThemeMode.system);
        expect(original.showCountdownCard, isTrue);
      }
    },
  );

  test('missing and mistyped preference fields default independently', () {
    final partial = AppPreferences.fromJson({
      'themeMode': 'fromFuture',
      'showCountdownCard': 'false',
      'showExamCard': 0,
      'showServiceSection': false,
    });
    expect(partial.themeMode, AppThemeMode.system);
    expect(partial.showCountdownCard, isTrue);
    expect(partial.showExamCard, isTrue);
    expect(partial.showServiceSection, isFalse);
    expect(
      AppPreferences.fromJson({'themeMode': 'dark'}).toJson(),
      const AppPreferences(themeMode: AppThemeMode.dark).toJson(),
    );
  });

  test(
    'old version 1 data restores its full course and service configuration',
    () {
      final today = DateTime(2026, 9, 7);
      final initial = CampusData.defaults(today);
      final course = Course(
        id: 'previous-id',
        title: '线性代数',
        room: 'A301',
        teacher: '李老师',
        day: 1,
        firstSlot: 1,
        lastSlot: 2,
        firstWeek: 1,
        lastWeek: 16,
      );
      final data = initial.copyWith(
        schedule: Schedule(initial.schedule.term, [course]),
        campusCardUrl: 'https://example.invalid/campus',
      );
      final original = data.toJson()
        ..remove('preferences')
        ..remove('parcels')
        ..['scanService'] = {'note': '饮水点', 'balance': 1740};
      final restored = CampusData.fromJson(jsonDecode(jsonEncode(original)));
      expect(
        restored.toJson()..remove('preferences'),
        data.toJson()..remove('preferences'),
      );
      expect(restored.preferences.toJson(), const AppPreferences().toJson());
      expect(restored.schedule.courses.single.id, 'previous-id');

      final edited = restored.copyWith(
        preferences: const AppPreferences(
          themeMode: AppThemeMode.light,
          showCountdownCard: false,
          showServiceSection: false,
        ),
      );
      expect(CampusData.fromJson(edited.toJson()).toJson(), edited.toJson());
      expect(edited.toJson()['version'], 1);
    },
  );

  test('diagnostic text contains only explicitly approved runtime and count fields', () {
    final defaults = CampusData.defaults(DateTime(2026, 9, 7));
    final data = defaults.copyWith(
      preferences: const AppPreferences(
        themeMode: AppThemeMode.dark,
        backgroundPreset: AppBackgroundPreset.custom,
        customBackgroundPath: '/private/appearance/wallpaper.webp',
      ),
      campusCardUrl: 'https://private.invalid/test-url',
      parcels: const ParcelCenter.empty().addParsed([
        const ParsedParcel(
          code: '12358',
          station: '私有驿站',
          note: '私有取件备注',
          snippet: '私有快递摘要',
          source: ParcelSource.clipboard,
          sourceLabel: '剪贴板',
        ),
      ], now: DateTime(2026, 9, 7)),
      schedule: Schedule(defaults.schedule.term, [
        Course(
          title: '私有课程名称',
          room: '私有教室',
          teacher: '私有教师',
          day: 2,
          firstSlot: 1,
          lastSlot: 2,
          firstWeek: 1,
          lastWeek: 10,
        ),
      ]),
    );
    final text = formatDiagnostics(
      const AppRuntimeInfo(
        version: '4.2.1',
        buildNumber: '17',
        packageName: 'com.linqi.campus_hub',
        platform: 'Android',
      ),
      themeMode: data.preferences.themeMode,
      courseCount: data.schedule.courses.length,
    );
    expect(text.split('\n'), [
      '校园日程',
      '版本：4.2.1',
      '构建号：17',
      '包名：com.linqi.campus_hub',
      '平台：Android',
      '主题模式：深色',
      '课程条数：1',
    ]);
    for (final sensitive in [
      '私有课程名称',
      '私有教室',
      '私有教师',
      'private.invalid',
      '12358',
      '私有驿站',
      '私有快递摘要',
      '私有取件备注',
      '/private/appearance/wallpaper.webp',
    ]) {
      expect(text, isNot(contains(sensitive)));
    }
  });
}

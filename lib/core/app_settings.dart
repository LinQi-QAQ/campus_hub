enum AppThemeMode {
  system('跟随系统'),
  light('浅色'),
  dark('深色');

  const AppThemeMode(this.label);
  final String label;
}

enum AppAccentColor {
  forest('森系松绿', 0xff1f7a5a, 0xff34d399),
  sky('澎湃晴蓝', 0xff2563eb, 0xff60a5fa),
  teal('青瓷湖蓝', 0xff0f766e, 0xff2dd4bf),
  amber('暖阳琥珀', 0xffd97706, 0xfffbbf24),
  coral('绯红珊瑚', 0xffd9465f, 0xfffb7185),
  ink('极简墨黑', 0xff1e293b, 0xffe2e8f0);

  const AppAccentColor(this.label, this.lightArgb, this.darkArgb);
  final String label;
  final int lightArgb;
  final int darkArgb;
}

enum AppBackgroundPreset {
  none('纯净'),
  nanhu('南湖晨雾'),
  sunlit('林荫暖阳'),
  aurora('深海静夜'),
  sakura('春樱微光'),
  custom('相册图片');

  const AppBackgroundPreset(this.label);
  final String label;
}

class AppPreferences {
  const AppPreferences({
    this.themeMode = AppThemeMode.system,
    this.showCountdownCard = true,
    this.showExamCard = true,
    this.showServiceSection = true,
    this.showWidgetParcelBadge = true,
    this.accentColor = AppAccentColor.forest,
    this.backgroundPreset = AppBackgroundPreset.none,
    this.customBackgroundPath,
    this._cardOpacity = 0.88,
    this._courseOpacity = 0.90,
    this._backgroundBlur = 6,
    this._backgroundDim = 0.15,
  });

  factory AppPreferences.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return const AppPreferences();
    final theme = AppThemeMode.values
        .where((mode) => mode.name == value['themeMode'])
        .firstOrNull;
    return AppPreferences(
      themeMode: theme ?? AppThemeMode.system,
      showCountdownCard: switch (value['showCountdownCard']) {
        final bool visible => visible,
        _ => true,
      },
      showExamCard: switch (value['showExamCard']) {
        final bool visible => visible,
        _ => true,
      },
      showServiceSection: switch (value['showServiceSection']) {
        final bool visible => visible,
        _ => true,
      },
      showWidgetParcelBadge: switch (value['showWidgetParcelBadge']) {
        final bool visible => visible,
        _ => true,
      },
      accentColor:
          AppAccentColor.values
              .where((accent) => accent.name == value['accentColor'])
              .firstOrNull ??
          AppAccentColor.forest,
      backgroundPreset:
          AppBackgroundPreset.values
              .where((preset) => preset.name == value['backgroundPreset'])
              .firstOrNull ??
          AppBackgroundPreset.none,
      customBackgroundPath: switch (value['customBackgroundPath']) {
        final String path when path.trim().isNotEmpty => path,
        _ => null,
      },
      cardOpacity: _number(value['cardOpacity'], 0.88),
      courseOpacity: _number(value['courseOpacity'], 0.90),
      backgroundBlur: _number(value['backgroundBlur'], 6),
      backgroundDim: _number(value['backgroundDim'], 0.15),
    );
  }

  final AppThemeMode themeMode;
  final bool showCountdownCard;
  final bool showExamCard;
  final bool showServiceSection;
  final bool showWidgetParcelBadge;
  final AppAccentColor accentColor;
  final AppBackgroundPreset backgroundPreset;
  final String? customBackgroundPath;
  final double _cardOpacity;
  final double _courseOpacity;
  final double _backgroundBlur;
  final double _backgroundDim;

  double get cardOpacity => _number(_cardOpacity, 0.88).clamp(0.55, 0.98);
  double get courseOpacity => _number(_courseOpacity, 0.90).clamp(0.65, 0.98);
  double get backgroundBlur => _number(_backgroundBlur, 6).clamp(0.0, 20.0);
  double get backgroundDim => _number(_backgroundDim, 0.15).clamp(0.0, 0.60);

  static double _number(Object? value, double fallback) =>
      value is num && value.isFinite ? value.toDouble() : fallback;

  AppPreferences copyWith({
    AppThemeMode? themeMode,
    bool? showCountdownCard,
    bool? showExamCard,
    bool? showServiceSection,
    bool? showWidgetParcelBadge,
    AppAccentColor? accentColor,
    AppBackgroundPreset? backgroundPreset,
    String? customBackgroundPath,
    bool clearCustomBackground = false,
    double? cardOpacity,
    double? courseOpacity,
    double? backgroundBlur,
    double? backgroundDim,
  }) => AppPreferences(
    themeMode: themeMode ?? this.themeMode,
    showCountdownCard: showCountdownCard ?? this.showCountdownCard,
    showExamCard: showExamCard ?? this.showExamCard,
    showServiceSection: showServiceSection ?? this.showServiceSection,
    showWidgetParcelBadge: showWidgetParcelBadge ?? this.showWidgetParcelBadge,
    accentColor: accentColor ?? this.accentColor,
    backgroundPreset: backgroundPreset ?? this.backgroundPreset,
    customBackgroundPath: clearCustomBackground
        ? null
        : customBackgroundPath ?? this.customBackgroundPath,
    cardOpacity: cardOpacity ?? this.cardOpacity,
    courseOpacity: courseOpacity ?? this.courseOpacity,
    backgroundBlur: backgroundBlur ?? this.backgroundBlur,
    backgroundDim: backgroundDim ?? this.backgroundDim,
  );

  Map<String, Object> toJson() => {
    'themeMode': themeMode.name,
    'showCountdownCard': showCountdownCard,
    'showExamCard': showExamCard,
    'showServiceSection': showServiceSection,
    'showWidgetParcelBadge': showWidgetParcelBadge,
    'accentColor': accentColor.name,
    'backgroundPreset': backgroundPreset.name,
    'customBackgroundPath': ?customBackgroundPath,
    'cardOpacity': cardOpacity,
    'courseOpacity': courseOpacity,
    'backgroundBlur': backgroundBlur,
    'backgroundDim': backgroundDim,
  };
}

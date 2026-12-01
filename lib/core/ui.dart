import 'dart:ui' show FontFeature, ImageFilter, lerpDouble;

import 'package:material_ui/material_ui.dart';

import 'app_settings.dart';
import 'wallpaper_store.dart';

const tabularFigures = [FontFeature.tabularFigures()];
const campusCardRadius = 20.0;

Color contrastInk(Color fill) =>
    fill.computeLuminance() > 0.179 ? Colors.black : Colors.white;

class CampusVisuals extends ThemeExtension<CampusVisuals> {
  const CampusVisuals({this.courseOpacity = 0.90});
  final double courseOpacity;

  static CampusVisuals of(BuildContext context) =>
      Theme.of(context).extension<CampusVisuals>() ?? const CampusVisuals();

  @override
  CampusVisuals copyWith({double? courseOpacity}) =>
      CampusVisuals(courseOpacity: courseOpacity ?? this.courseOpacity);

  @override
  CampusVisuals lerp(covariant CampusVisuals? other, double t) => CampusVisuals(
    courseOpacity: lerpDouble(
      courseOpacity,
      other?.courseOpacity ?? courseOpacity,
      t,
    )!,
  );
}

Color campusBase(Brightness brightness) => brightness == Brightness.dark
    ? const Color(0xff111822)
    : const Color(0xfff3f7f7);

ThemeData campusTheme(Brightness brightness, AppPreferences preferences) {
  final dark = brightness == Brightness.dark;
  final accent = preferences.accentColor;
  final primary = Color(dark ? accent.darkArgb : accent.lightArgb);
  final surface = dark ? const Color(0xff192331) : Colors.white;
  final foreground = dark ? const Color(0xfff2f5fa) : const Color(0xff162329);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Color(accent.lightArgb),
        brightness: brightness,
      ).copyWith(
        primary: primary,
        onPrimary: contrastInk(primary),
        surface: surface,
        onSurface: foreground,
        onSurfaceVariant: dark
            ? const Color(0xffbbcad7)
            : const Color(0xff475b65),
        outlineVariant: dark
            ? const Color(0xff354353)
            : const Color(0xffd9e4e6),
        primaryContainer: Color.alphaBlend(
          primary.withValues(alpha: dark ? 0.22 : 0.12),
          surface,
        ),
        onPrimaryContainer: foreground,
      );
  final cardColor = surface.withValues(alpha: preferences.cardOpacity);
  final cardBorder = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(campusCardRadius),
    side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.72)),
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: scheme.outlineVariant),
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: Colors.transparent,
    extensions: [CampusVisuals(courseOpacity: preferences.courseOpacity)],
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: campusBase(brightness).withValues(alpha: 0.64),
      surfaceTintColor: Colors.transparent,
      foregroundColor: foreground,
      titleTextStyle: TextStyle(
        color: foreground,
        fontSize: 21,
        fontWeight: FontWeight.w800,
      ),
    ),
    cardTheme: CardThemeData(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: cardColor,
      shape: cardBorder,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface.withValues(alpha: 0.88),
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: foreground,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cardColor,
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: primary, width: 1.4),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide(color: scheme.outlineVariant),
      backgroundColor: cardColor,
      selectedColor: scheme.primaryContainer,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: const StadiumBorder()),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
  );
}

class CampusBackdrop extends StatefulWidget {
  const CampusBackdrop({
    required this.preferences,
    required this.store,
    required this.child,
    super.key,
  });

  final AppPreferences preferences;
  final WallpaperStore store;
  final Widget child;

  @override
  State<CampusBackdrop> createState() => _CampusBackdropState();
}

class _CampusBackdropState extends State<CampusBackdrop> {
  Future<ImageProvider?>? _wallpaper;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_reload);
    _load();
  }

  void _load() {
    final preferences = widget.preferences;
    _wallpaper = preferences.backgroundPreset == AppBackgroundPreset.custom
        ? widget.store.load(preferences.customBackgroundPath)
        : null;
  }

  void _reload() => setState(_load);

  @override
  void didUpdateWidget(covariant CampusBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_reload);
      widget.store.addListener(_reload);
    }
    if (oldWidget.store != widget.store ||
        oldWidget.preferences.backgroundPreset !=
            widget.preferences.backgroundPreset ||
        oldWidget.preferences.customBackgroundPath !=
            widget.preferences.customBackgroundPath) {
      _load();
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final preferences = widget.preferences;
    final base = campusBase(brightness);
    final gradient = campusPresetGradient(
      preferences.backgroundPreset,
      brightness,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: ExcludeSemantics(
            child: FutureBuilder<ImageProvider?>(
              future: _wallpaper,
              builder: (context, snapshot) {
                final image = snapshot.connectionState == ConnectionState.done
                    ? snapshot.data
                    : null;
                if (gradient == null && image == null) {
                  return ColoredBox(color: base);
                }
                final artwork = image == null
                    ? DecoratedBox(
                        decoration: BoxDecoration(gradient: gradient),
                      )
                    : Image(
                        key: ObjectKey(image),
                        image: image,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => ColoredBox(color: base),
                      );
                final blur = preferences.backgroundBlur;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (blur > 0)
                      ClipRect(
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: blur,
                            sigmaY: blur,
                            tileMode: TileMode.clamp,
                          ),
                          child: artwork,
                        ),
                      )
                    else
                      artwork,
                    ColoredBox(
                      color:
                          (brightness == Brightness.dark
                                  ? Colors.black
                                  : Colors.white)
                              .withValues(alpha: preferences.backgroundDim),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

LinearGradient? campusPresetGradient(
  AppBackgroundPreset preset,
  Brightness brightness,
) {
  final dark = brightness == Brightness.dark;
  final colors = switch (preset) {
    AppBackgroundPreset.nanhu =>
      dark
          ? [0xff143348, 0xff193b3e, 0xff172435]
          : [0xffc8e5f4, 0xffd1eee1, 0xfff0f5ef],
    AppBackgroundPreset.sunlit =>
      dark
          ? [0xff3a3024, 0xff263e32, 0xff172b24]
          : [0xfffce5b5, 0xffceeac5, 0xffe9f5d9],
    AppBackgroundPreset.aurora =>
      dark
          ? [0xff14203d, 0xff18454b, 0xff201f42]
          : [0xffaec9ed, 0xffa2dcd6, 0xffcec8ee],
    AppBackgroundPreset.sakura =>
      dark
          ? [0xff47283f, 0xff37304b, 0xff242c41]
          : [0xfff8d1df, 0xffe5d8f4, 0xffe1eefa],
    AppBackgroundPreset.none || AppBackgroundPreset.custom => null,
  };
  return colors == null
      ? null
      : LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors.map(Color.new).toList(),
        );
}

class TintedIcon extends StatelessWidget {
  const TintedIcon(this.icon, {this.size = 38, super.key});
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: colors.primary, size: size * 0.53),
      ),
    );
  }
}

void inform(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

String messageFor(Object error) =>
    error is FormatException ? error.message : '操作失败，请重试（${error.runtimeType}）';

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 10),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleLarge
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

class PageColumn extends StatelessWidget {
  const PageColumn({required this.children, super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ],
  );
}

class FormActions extends StatelessWidget {
  const FormActions({required this.onSave, this.busy = false, super.key});
  final VoidCallback onSave;
  final bool busy;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: busy ? null : onSave,
    icon: const Icon(Icons.check_rounded),
    label: const Text('保存'),
  );
}

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_info.dart';
import '../../core/app_settings.dart';
import '../../core/campus_data.dart';
import '../../core/campus_session.dart';
import '../../core/ui.dart';
import '../../core/wallpaper_store.dart';
import '../schedule/schedule.dart';

enum _AppearanceField {
  card('卡片不透明度', 0.55, 0.98, 43),
  course('课程块不透明度', 0.65, 0.98, 33),
  blur('背景模糊度', 0, 20, 20),
  dim('背景遮罩浓度', 0, 0.60, 60);

  const _AppearanceField(
    this.label,
    this.minimum,
    this.maximum,
    this.divisions,
  );
  final String label;
  final double minimum;
  final double maximum;
  final int divisions;

  double read(AppPreferences preferences) => switch (this) {
    card => preferences.cardOpacity,
    course => preferences.courseOpacity,
    blur => preferences.backgroundBlur,
    dim => preferences.backgroundDim,
  };

  AppPreferences withValue(AppPreferences preferences, double value) =>
      switch (this) {
        card => preferences.copyWith(cardOpacity: value),
        course => preferences.copyWith(courseOpacity: value),
        blur => preferences.copyWith(backgroundBlur: value),
        dim => preferences.copyWith(backgroundDim: value),
      };
}

class AppSettingsPage extends StatefulWidget {
  const AppSettingsPage({
    required this.session,
    required this.appInfo,
    required this.now,
    required this.wallpaperStore,
    required this.previewAppearance,
    super.key,
  });

  final CampusSession session;
  final AppInfo appInfo;
  final DateTime Function() now;
  final WallpaperStore wallpaperStore;
  final ValueChanged<AppPreferences?> previewAppearance;

  @override
  State<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends State<AppSettingsPage> {
  late final _runtime = Future<AppRuntimeInfo>.sync(widget.appInfo.read);
  bool _saving = false;
  AppPreferences? _draft;
  int _previewRevision = 0;

  Future<void> _run(Future<void> Function() action, {String? feedback}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      if (mounted && feedback != null) inform(context, feedback);
    } catch (error) {
      if (mounted) inform(context, messageFor(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save(
    CampusUpdate change, {
    String? feedback,
    Future<void> Function()? afterSave,
  }) => _run(() async {
    await widget.session.update(change);
    if (afterSave != null) await afterSave();
  }, feedback: feedback);

  Future<void> _changePreferences(
    AppPreferences Function(AppPreferences) change,
  ) => _save((data) => data.copyWith(preferences: change(data.preferences)));

  Future<void> _pickWallpaper() => _run(() async {
    final path = await widget.wallpaperStore.pick();
    if (path == null) return;
    await widget.session.update(
      (data) => data.copyWith(
        preferences: data.preferences.copyWith(
          backgroundPreset: AppBackgroundPreset.custom,
          customBackgroundPath: path,
        ),
      ),
    );
  });

  Future<void> _setPreset(AppBackgroundPreset preset) {
    final clear = preset == AppBackgroundPreset.none;
    final hasWallpaper =
        widget.session.data.preferences.customBackgroundPath != null;
    return _save(
      (data) => data.copyWith(
        preferences: data.preferences.copyWith(
          backgroundPreset: preset,
          clearCustomBackground: clear,
        ),
      ),
      afterSave: clear && hasWallpaper ? widget.wallpaperStore.clear : null,
    );
  }

  void _preview(_AppearanceField field, double value) {
    final next = field.withValue(
      _draft ?? widget.session.data.preferences,
      value,
    );
    _previewRevision++;
    setState(() => _draft = next);
    widget.previewAppearance(next);
  }

  Future<void> _saveSlider(_AppearanceField field, double value) async {
    final revision = _previewRevision;
    try {
      await widget.session.update(
        (data) => data.copyWith(
          preferences: field.withValue(data.preferences, value),
        ),
      );
    } catch (error) {
      if (mounted) inform(context, messageFor(error));
    } finally {
      if (mounted && revision == _previewRevision) {
        setState(() => _draft = null);
        widget.previewAppearance(null);
      }
    }
  }

  @override
  void dispose() {
    if (_draft != null) {
      final clearPreview = widget.previewAppearance;
      WidgetsBinding.instance.addPostFrameCallback((_) => clearPreview(null));
    }
    super.dispose();
  }

  Future<void> _clearCourses() async {
    final approved = await confirm(
      context,
      title: '清空全部课程？',
      message: '这会删除当前学期的全部课程，保留学期作息、软件偏好与校园服务配置。',
      action: '确认清空',
    );
    if (!mounted || !approved) return;
    await _save(
      (data) => data.copyWith(schedule: Schedule(data.schedule.term, [])),
      feedback: '当前学期课程已清空',
    );
  }

  Future<void> _resetData() async {
    final approved = await confirm(
      context,
      title: '重置软件所有本机数据？',
      message: '请先前往「导入、分享与备份」导出完整备份。重置将清除课程、作息、考试与倒计时、软件偏好和校园服务配置。',
      action: '确认重置',
    );
    if (!mounted || !approved) return;
    await _save(
      (_) => CampusData.defaults(widget.now()),
      feedback: '本机数据已恢复为默认设置',
      afterSave: widget.session.data.preferences.customBackgroundPath == null
          ? null
          : widget.wallpaperStore.clear,
    );
  }

  Future<void> _copyDiagnostics(AppRuntimeInfo info) async {
    final data = widget.session.data;
    try {
      await Clipboard.setData(
        ClipboardData(
          text: formatDiagnostics(
            info,
            themeMode: data.preferences.themeMode,
            courseCount: data.schedule.courses.length,
          ),
        ),
      );
      if (mounted) inform(context, '诊断信息已复制');
    } catch (error) {
      if (mounted) inform(context, messageFor(error));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('软件基本设置')),
    body: ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        final data = widget.session.data;
        final preferences = data.preferences;
        return PageColumn(
          children: [
            const SectionTitle('外观与自定义背景'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '主题模式',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<AppThemeMode>(
                      segments: [
                        for (final mode in AppThemeMode.values)
                          ButtonSegment(value: mode, label: Text(mode.label)),
                      ],
                      selected: {preferences.themeMode},
                      onSelectionChanged: _saving
                          ? null
                          : (selected) => _changePreferences(
                              (current) =>
                                  current.copyWith(themeMode: selected.single),
                            ),
                    ),
                    const SizedBox(height: 16),
                    Text('主题色', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      children: [
                        for (final accent in AppAccentColor.values)
                          ChoiceChip(
                            label: Text(accent.label),
                            avatar: CircleAvatar(
                              backgroundColor: Color(
                                Theme.of(context).brightness == Brightness.dark
                                    ? accent.darkArgb
                                    : accent.lightArgb,
                              ),
                            ),
                            selected: preferences.accentColor == accent,
                            onSelected: _saving
                                ? null
                                : (_) => _changePreferences(
                                    (current) =>
                                        current.copyWith(accentColor: accent),
                                  ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            _backdropOptions(preferences),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    title: const Text('显示下节课倒计时卡片'),
                    value: preferences.showCountdownCard,
                    onChanged: _saving
                        ? null
                        : (visible) => _changePreferences(
                            (current) =>
                                current.copyWith(showCountdownCard: visible),
                          ),
                  ),
                  SwitchListTile.adaptive(
                    title: const Text('首页显示考试与倒计时卡片'),
                    value: preferences.showExamCard,
                    onChanged: _saving
                        ? null
                        : (visible) => _changePreferences(
                            (current) =>
                                current.copyWith(showExamCard: visible),
                          ),
                  ),
                  SwitchListTile.adaptive(
                    title: const Text('首页显示校园服务区'),
                    value: preferences.showServiceSection,
                    onChanged: _saving
                        ? null
                        : (visible) => _changePreferences(
                            (current) =>
                                current.copyWith(showServiceSection: visible),
                          ),
                  ),
                ],
              ),
            ),
            const SectionTitle('软件与本机数据概览'),
            FutureBuilder<AppRuntimeInfo>(
              future: _runtime,
              builder: (context, snapshot) => _overview(data, snapshot),
            ),
            const SectionTitle('数据重置'),
            Card(
              child: Column(
                children: [
                  _resetTile(
                    icon: Icons.event_busy_outlined,
                    title: '清空全部课程',
                    subtitle: '删除当前学期课程',
                    onTap: _clearCourses,
                  ),
                  _resetTile(
                    icon: Icons.restart_alt_rounded,
                    title: '重置软件所有本机数据',
                    subtitle: '清除课程、作息、偏好与服务配置',
                    onTap: _resetData,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _backdropOptions(AppPreferences preferences) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('背景', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 2,
              children: [
                for (final preset in AppBackgroundPreset.values)
                  if (preset != AppBackgroundPreset.custom ||
                      preferences.customBackgroundPath != null)
                    ChoiceChip(
                      label: Text(preset.label),
                      avatar: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: theme.colorScheme.primaryContainer,
                          gradient: campusPresetGradient(
                            preset,
                            theme.brightness,
                          ),
                        ),
                        child: const SizedBox.square(dimension: 18),
                      ),
                      selected: preferences.backgroundPreset == preset,
                      onSelected: _saving ? null : (_) => _setPreset(preset),
                    ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _saving ? null : _pickWallpaper,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('选择相册壁纸'),
                ),
                TextButton(
                  onPressed:
                      _saving ||
                          (preferences.backgroundPreset ==
                                  AppBackgroundPreset.none &&
                              preferences.customBackgroundPath == null)
                      ? null
                      : () => _setPreset(AppBackgroundPreset.none),
                  child: const Text('清除壁纸'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final field in _AppearanceField.values)
              _appearanceSlider(field, _draft ?? preferences),
          ],
        ),
      ),
    );
  }

  Widget _appearanceSlider(_AppearanceField field, AppPreferences preferences) {
    final value = field.read(preferences);
    final label = field == _AppearanceField.blur
        ? value.toStringAsFixed(0)
        : '${(value * 100).round()}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(field.label)),
            Text(label, style: const TextStyle(fontFeatures: tabularFigures)),
          ],
        ),
        Slider(
          key: ValueKey(field.name),
          value: value,
          min: field.minimum,
          max: field.maximum,
          divisions: field.divisions,
          label: label,
          onChanged: _saving ? null : (value) => _preview(field, value),
          onChangeEnd: _saving ? null : (value) => _saveSlider(field, value),
        ),
      ],
    );
  }

  Widget _overview(CampusData data, AsyncSnapshot<AppRuntimeInfo> snapshot) {
    final info = snapshot.data;
    final term = data.schedule.term;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (info != null) ...[
              Text('版本 ${info.versionLabel}'),
              Text('包名 ${info.packageName}'),
              Text('平台 ${info.platform}'),
            ] else
              Text(snapshot.hasError ? '暂无法读取应用运行信息' : '正在读取应用运行信息…'),
            const SizedBox(height: 12),
            const Text('AES-256-GCM 本机加密'),
            const Text('纯本地离线 · 零广告 · 零后端上传'),
            const SizedBox(height: 8),
            Text(
              '${data.schedule.courses.length} 条课程 · ${term.weeks} 周 · 每日 ${term.slots.length} 节',
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: info == null ? null : () => _copyDiagnostics(info),
              icon: const Icon(Icons.content_copy_outlined),
              label: const Text('复制诊断信息'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _resetTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final color = Theme.of(context).colorScheme.error;
    return ListTile(
      iconColor: color,
      textColor: color,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: _saving ? null : onTap,
    );
  }
}

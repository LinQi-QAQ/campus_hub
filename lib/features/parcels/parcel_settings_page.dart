import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import 'parcel_actions.dart';
import 'parcel_capture_bridge.dart';
import 'parcel_editor_sheet.dart';
import 'parcel_models.dart';
import 'parcel_parser.dart';

Future<void> openParcelSettings(
  BuildContext context,
  CampusSession session,
  ParcelCaptureController capture,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _ParcelSettingsPage(session: session, capture: capture),
  ),
);

class _ParcelSettingsPage extends StatefulWidget {
  const _ParcelSettingsPage({required this.session, required this.capture});
  final CampusSession session;
  final ParcelCaptureController capture;

  @override
  State<_ParcelSettingsPage> createState() => _ParcelSettingsState();
}

class _ParcelSettingsState extends State<_ParcelSettingsPage> {
  final _sample = TextEditingController();

  @override
  void dispose() {
    _sample.dispose();
    super.dispose();
  }

  Future<bool> _updateSettings(
    ParcelSettings Function(ParcelSettings) change,
  ) => changeParcels(
    context,
    widget.session,
    (center) => center.withSettings(change(center.settings)),
  );

  Future<void> _editIdentityUrl(String currentUrl) async {
    final url = await showDialog<String>(
      context: context,
      builder: (_) => _IdentityUrlDialog(currentUrl: currentUrl),
    );
    if (url != null && mounted) {
      await _updateSettings(
        (settings) => settings.copyWith(identityCodeUrl: url),
      );
    }
  }

  Future<void> _addRule() async {
    final input =
        await showDialog<({String name, String code, String station})>(
          context: context,
          builder: (_) => const _RuleDialog(),
        );
    if (input == null || !mounted) return;
    await _updateSettings((settings) {
      final existing = settings.customRules;
      if (existing.length >= 20) throw const FormatException('最多可保存 20 条规则');
      final stamp = DateTime.now().microsecondsSinceEpoch;
      var suffix = 0;
      while (existing.any((rule) => rule.id == '$stamp-$suffix')) {
        suffix++;
      }
      return settings.copyWith(
        customRules: [
          ...existing,
          CustomParcelRule(
            id: '$stamp-$suffix',
            name: input.name,
            codePattern: input.code,
            stationPattern: input.station,
          ),
        ],
      );
    });
  }

  Future<bool> _changeRule(CustomParcelRule rule, {bool? enabled}) =>
      _updateSettings(
        (settings) => settings.copyWith(
          customRules: [
            for (final entry in settings.customRules)
              if (entry.id != rule.id)
                entry
              else if (enabled != null)
                entry.withEnabled(enabled),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('快递识别设置')),
    body: ListenableBuilder(
      listenable: Listenable.merge([widget.session, widget.capture]),
      builder: (context, _) {
        final settings = widget.session.data.parcels.settings;
        final capture = widget.capture;
        final parsed = const ParcelParser().parse(
          _sample.text,
          rules: settings.customRules,
        );
        return PageColumn(
          children: [
            const SectionTitle('通知自动收集'),
            if (capture.supported) ...[
              Card(
                child: SwitchListTile(
                  title: const Text('自动收集取件通知'),
                  value: settings.notificationCaptureEnabled,
                  onChanged: (value) => _updateSettings(
                    (settings) =>
                        settings.copyWith(notificationCaptureEnabled: value),
                  ),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('系统通知使用权'),
                subtitle: Text(switch (capture.hasAccess) {
                  true => '已开启',
                  false => '未开启 · 小米澎湃：通知使用权 → 校园日程',
                  null => '正在检查',
                }),
                trailing: TextButton(
                  onPressed: () =>
                      openParcelNotificationAccess(context, capture),
                  child: const Text('打开系统设置'),
                ),
              ),
            ] else
              const Text('当前平台可使用粘贴识别和手动添加。'),
            const Text('应用仅在本机筛选常见短信和快递应用的取件通知。快递记录保存在本机加密存储中。'),
            const SectionTitle('菜鸟身份码出库'),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('打开身份码时自动调亮屏幕'),
                    value: settings.boostIdentityBrightness,
                    onChanged: (value) => _updateSettings(
                      (current) =>
                          current.copyWith(boostIdentityBrightness: value),
                    ),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    title: const Text('身份码网页地址'),
                    subtitle: Text(settings.identityCodeUrl),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _editIdentityUrl(settings.identityCodeUrl),
                  ),
                ],
              ),
            ),
            const SectionTitle('短信试解析'),
            TextField(
              controller: _sample,
              onChanged: (_) => setState(() {}),
              maxLength: 1200,
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration(labelText: '粘贴一段快递短信'),
            ),
            if (_sample.text.trim().isNotEmpty && parsed.isEmpty)
              const Text('未识别到有效取件码'),
            ParcelPreview(parcels: parsed),
            const SectionTitle('驿站别名'),
            if (settings.stationAliases.isEmpty) const Text('可从取件记录的菜单归并驿站名。'),
            for (final alias in settings.stationAliases.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(alias.key),
                subtitle: Text('统一显示为 ${alias.value}'),
                trailing: IconButton(
                  tooltip: '删除别名',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => changeParcels(
                    context,
                    widget.session,
                    (center) => center.removeStationAlias(alias.key),
                  ),
                ),
              ),
            const SectionTitle('自定义正则规则'),
            for (final rule in settings.customRules)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(rule.name),
                subtitle: Text(rule.codePattern),
                leading: Switch(
                  value: rule.enabled,
                  onChanged: (value) => _changeRule(rule, enabled: value),
                ),
                trailing: IconButton(
                  tooltip: '删除规则',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => _changeRule(rule),
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: settings.customRules.length >= 20 ? null : _addRule,
                icon: const Icon(Icons.add_rounded),
                label: const Text('新增规则'),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _IdentityUrlDialog extends StatefulWidget {
  const _IdentityUrlDialog({required this.currentUrl});

  final String currentUrl;

  @override
  State<_IdentityUrlDialog> createState() => _IdentityUrlDialogState();
}

class _IdentityUrlDialogState extends State<_IdentityUrlDialog> {
  late final _url = TextEditingController(text: widget.currentUrl);
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  void _fill(String url) {
    _url.text = url;
    setState(() => _error = null);
  }

  void _save() {
    try {
      Navigator.pop(context, parseParcelIdentityUrl(_url.text).toString());
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('身份码网页地址'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _url,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: 'HTTPS 网页地址',
            errorText: _error,
          ),
        ),
        Wrap(
          spacing: 6,
          children: [
            TextButton(
              onPressed: () => _fill(defaultParcelIdentityCodeUrl),
              child: const Text('填入默认入口'),
            ),
            TextButton(
              onPressed: () => _fill(alternateParcelIdentityCodeUrl),
              child: const Text('填入备用入口'),
            ),
          ],
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存')),
    ],
  );
}

class _RuleDialog extends StatefulWidget {
  const _RuleDialog();

  @override
  State<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<_RuleDialog> {
  String _name = '';
  String _code = '';
  String _station = '';
  String? _error;

  void _save() {
    if (_name.trim().isEmpty) {
      setState(() => _error = '请填写规则名称');
      return;
    }
    try {
      compileParcelRule(_code);
      if (_station.trim().isNotEmpty) compileParcelRule(_station);
      Navigator.pop(context, (
        name: _name.trim(),
        code: _code.trim(),
        station: _station.trim(),
      ));
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('新增识别规则'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field('规则名称', 28, (value) => _name = value),
        _field(
          '取件码正则',
          160,
          (value) => _code = value,
          hint: r'凭证[:：]\s*(\d{6})',
        ),
        _field('驿站正则（选填）', 160, (value) => _station = value),
        const Text('优先使用 code 或 station 命名组。否则取第一个捕获组，未分组时使用整段匹配。'),
        if (_error case final error?)
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存')),
    ],
  );

  Widget _field(
    String label,
    int limit,
    ValueChanged<String> onChanged, {
    String? hint,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      onChanged: onChanged,
      maxLength: limit,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        counterText: '',
      ),
    ),
  );
}

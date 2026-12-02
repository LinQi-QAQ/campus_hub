import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import 'campus_card.dart';

Future<void> openCampusCardEditor(
  BuildContext context, {
  required CampusSession session,
  required DateTime Function() now,
  bool settingsOnly = false,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _CampusCardEditor(
      session: session,
      now: now,
      settingsOnly: settingsOnly,
    ),
  ),
);

class _CampusCardEditor extends StatefulWidget {
  const _CampusCardEditor({
    required this.session,
    required this.now,
    required this.settingsOnly,
  });

  final CampusSession session;
  final DateTime Function() now;
  final bool settingsOnly;

  @override
  State<_CampusCardEditor> createState() => _CampusCardEditorState();
}

class _CampusCardEditorState extends State<_CampusCardEditor> {
  late final _initial = widget.session.data.campusCard;
  late final _url = TextEditingController(text: _initial.url);
  late final _name = TextEditingController(text: _initial.holderName);
  late final _number = TextEditingController(text: _initial.cardNumber);
  late final _status = TextEditingController(text: _initial.status);
  late final _balance = TextEditingController(
    text: _initial.balance == null ? '' : yuan(_initial.balance!),
  );
  late final _pendingBalance = TextEditingController(
    text: _initial.pendingBalance == null ? '' : yuan(_initial.pendingBalance!),
  );
  late final _threshold = TextEditingController(text: yuan(_initial.threshold));
  late bool _autoRefreshOnLaunch = _initial.autoRefreshOnLaunch;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [
      _url,
      _name,
      _number,
      _status,
      _balance,
      _pendingBalance,
      _threshold,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _update(CampusCardInfo Function(CampusCardInfo) change) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.session.update(
        (data) => data.copyWith(campusCard: change(data.campusCard)),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = messageFor(error);
        });
      }
    }
  }

  Future<void> _save() => _update((card) {
    final threshold = parseYuan(_threshold.text);
    if (widget.settingsOnly) {
      return card.withSettings(
        url: parseServiceUrl(_url.text).toString(),
        threshold: threshold,
        autoRefreshOnLaunch: _autoRefreshOnLaunch,
      );
    }
    final name = _name.text.trim();
    final number = _number.text.trim();
    final status = _status.text.trim();
    final balance = _balance.text.trim().isEmpty
        ? null
        : parseYuan(_balance.text);
    final pendingBalance = _pendingBalance.text.trim().isEmpty
        ? null
        : parseYuan(_pendingBalance.text);
    final hasInfo =
        name.isNotEmpty ||
        number.isNotEmpty ||
        status.isNotEmpty ||
        balance != null ||
        pendingBalance != null;
    return CampusCardInfo(
      url: card.url,
      threshold: threshold,
      autoRefreshOnLaunch: card.autoRefreshOnLaunch,
      holderName: name,
      cardNumber: number,
      status: status,
      balance: balance,
      pendingBalance: pendingBalance,
      updatedAt: hasInfo ? widget.now() : null,
    );
  });

  Future<void> _clear() async {
    final ok = await confirm(
      context,
      title: '清空一卡通卡面信息？',
      message: '清除首页缓存的姓名、学号或卡号、卡状态、卡余额、过渡余额与同步时间。',
      action: '清空卡面信息',
    );
    if (mounted && ok) await _update((card) => card.clearSnapshot());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.settingsOnly ? '校园一卡通设置' : '编辑一卡通信息')),
    body: PageColumn(
      children: [
        if (widget.settingsOnly) ...[
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            enabled: !_saving,
            decoration: const InputDecoration(labelText: '一卡通网址'),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _saving
                  ? null
                  : () => _url.text = defaultCampusCardUrl,
              child: const Text('恢复默认网址'),
            ),
          ),
        ] else ...[
          _field(_name, '姓名', maxLength: 40),
          const SizedBox(height: 8),
          _field(_number, '学号 / 卡号', maxLength: 32),
          const SizedBox(height: 8),
          _field(_status, '卡状态', maxLength: 24),
          const SizedBox(height: 8),
          TextField(
            controller: _balance,
            enabled: !_saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '余额（元）'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _pendingBalance,
            enabled: !_saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '过渡余额（元）'),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _threshold,
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: '低余额提醒阈值（元）'),
        ),
        if (widget.settingsOnly)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('打开软件时自动刷新余额'),
            subtitle: const Text('复用本机网页登录态静默更新余额，未登录或过期时自动停止'),
            value: _autoRefreshOnLaunch,
            onChanged: _saving
                ? null
                : (value) => setState(() => _autoRefreshOnLaunch = value),
          ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 12),
        FormActions(onSave: _save, busy: _saving),
        if (!widget.settingsOnly)
          TextButton(
            onPressed: _saving ? null : _clear,
            child: Text(
              '清空卡面信息',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    required int maxLength,
  }) => TextField(
    controller: controller,
    maxLength: maxLength,
    enabled: !_saving,
    decoration: InputDecoration(labelText: label, counterText: ''),
  );
}

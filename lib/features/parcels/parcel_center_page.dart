import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import '../schedule/schedule.dart' show clockLabel, dateLabel;
import 'parcel_actions.dart';
import 'parcel_capture_bridge.dart';
import 'parcel_editor_sheet.dart';
import 'parcel_identity_webview_page.dart';
import 'parcel_models.dart';
import 'parcel_settings_page.dart';

class ParcelCenterPage extends StatefulWidget {
  static const routeName = '/parcels';

  const ParcelCenterPage({
    required this.session,
    required this.capture,
    required this.now,
    required this.identityNavigator,
    super.key,
  });
  final CampusSession session;
  final ParcelCaptureController capture;
  final DateTime Function() now;
  final ParcelIdentityNavigator identityNavigator;

  @override
  State<ParcelCenterPage> createState() => _ParcelCenterPageState();
}

enum _ParcelAction { edit, alias, delete }

class _ParcelCenterPageState extends State<ParcelCenterPage> {
  final _search = TextEditingController();
  bool _history = false;
  String? _station;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _clearHistory() async {
    final ok = await confirm(
      context,
      title: '清空已取记录？',
      message: '所有已取快递记录将从本机删除。',
      action: '清空已取',
    );
    if (ok && mounted) {
      await changeParcels(
        context,
        widget.session,
        (center) => center.clearPicked(),
      );
    }
  }

  Future<void> _handleAction(ParcelItem item, _ParcelAction action) async {
    switch (action) {
      case _ParcelAction.edit:
        await openParcelEditor(context, widget.session, widget.now, item: item);
      case _ParcelAction.alias:
        await _setAlias(item);
      case _ParcelAction.delete:
        final ok = await confirm(
          context,
          title: '删除这条快递？',
          message: '此记录将从本机删除。',
          action: '删除',
        );
        if (ok && mounted) {
          await changeParcels(
            context,
            widget.session,
            (center) => center.deleteItem(item.id),
          );
        }
    }
  }

  Future<void> _setAlias(ParcelItem item) async {
    var target = widget.session.data.parcels.resolveStation(item.station);
    final alias = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('归并驿站名'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('原始驿站：${item.station}'),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: target,
              onChanged: (value) => target = value,
              maxLength: 24,
              decoration: const InputDecoration(labelText: '统一驿站名'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, target),
            child: const Text('归并'),
          ),
        ],
      ),
    );
    if (alias == null || !mounted) return;
    final saved = await changeParcels(
      context,
      widget.session,
      (center) => center.setStationAlias(item.station, alias),
    );
    if (saved && mounted) setState(() => _station = null);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) {
      final center = widget.session.data.parcels;
      final items = _history ? center.pickedItems : center.pendingItems;
      final groups = center.groupByStation(items);
      final activeStation = groups.containsKey(_station) ? _station : null;
      final query = normalizeParcelText(_search.text).trim().toLowerCase();
      final filtered = items.where((item) {
        final station = center.resolveStation(item.station);
        if (activeStation != null && station != activeStation) return false;
        if (query.isEmpty) return true;
        return item.code.contains(normalizeParcelCode(query)) ||
            [station, item.station, item.carrier, item.note].any(
              (field) =>
                  normalizeParcelText(field).toLowerCase().contains(query),
            );
      });
      final visible = center.groupByStation(filtered);
      return Scaffold(
        appBar: AppBar(
          title: const Text('快递取件中心'),
          actions: [
            IconButton(
              tooltip: '识别设置',
              icon: const Icon(Icons.tune_rounded),
              onPressed: () =>
                  openParcelSettings(context, widget.session, widget.capture),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: '搜索驿站、取件码、品牌或备注',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: '清除搜索',
                                onPressed: () => setState(_search.clear),
                                icon: const Icon(Icons.close_rounded),
                              ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton.icon(
                          onPressed: () => pasteParcelCodes(
                            context,
                            widget.session,
                            widget.now,
                          ),
                          icon: const Icon(Icons.content_paste_rounded),
                          label: const Text('粘贴识别'),
                        ),
                        TextButton.icon(
                          onPressed: () => openParcelEditor(
                            context,
                            widget.session,
                            widget.now,
                          ),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('手动添加'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () => widget.identityNavigator.open(
                            context,
                            session: widget.session,
                            now: widget.now,
                            initialStation: activeStation,
                          ),
                          icon: const Icon(Icons.qr_code_2_rounded),
                          label: const Text('显示身份码'),
                        ),
                        if (_history && items.isNotEmpty)
                          TextButton(
                            onPressed: _clearHistory,
                            child: const Text('清空已取'),
                          ),
                      ],
                    ),
                  ),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        label: Text('待取'),
                        icon: Icon(Icons.inventory_2_outlined),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text('已取历史'),
                        icon: Icon(Icons.history_rounded),
                      ),
                    ],
                    selected: {_history},
                    onSelectionChanged: (selection) => setState(() {
                      _history = selection.single;
                      _station = null;
                    }),
                  ),
                  SizedBox(
                    height: 54,
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      children: [
                        Center(
                          child: ChoiceChip(
                            label: Text('全部 (${items.length})'),
                            selected: activeStation == null,
                            onSelected: (_) => setState(() => _station = null),
                          ),
                        ),
                        for (final entry in groups.entries)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Center(
                              child: ChoiceChip(
                                label: Text(
                                  '${entry.key} (${entry.value.length})',
                                ),
                                selected: activeStation == entry.key,
                                onSelected: (selected) => setState(
                                  () => _station = selected ? entry.key : null,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: visible.isEmpty
                        ? Center(
                            child: Text(
                              items.isEmpty
                                  ? (_history ? '暂无已取记录' : '暂无待取快递')
                                  : '没有符合条件的记录',
                            ),
                          )
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                            children: [
                              for (final group in visible.entries) ...[
                                SectionTitle(group.key),
                                for (final item in group.value)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: _ParcelTile(
                                      item: item,
                                      onAction: (action) =>
                                          _handleAction(item, action),
                                      onStatus: _history
                                          ? () => changeParcels(
                                              context,
                                              widget.session,
                                              (center) => center.restorePending(
                                                item.id,
                                              ),
                                            )
                                          : () => markParcelPicked(
                                              context,
                                              widget.session,
                                              item.id,
                                              widget.now,
                                            ),
                                    ),
                                  ),
                              ],
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _ParcelTile extends StatelessWidget {
  const _ParcelTile({
    required this.item,
    required this.onAction,
    required this.onStatus,
  });
  final ParcelItem item;
  final ValueChanged<_ParcelAction> onAction;
  final VoidCallback onStatus;

  Future<void> _copy(BuildContext context) async {
    try {
      await Clipboard.setData(ClipboardData(text: item.code));
      if (context.mounted) inform(context, '取件码已复制');
    } on Exception {
      if (context.mounted) inform(context, '无法复制取件码');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = (item.pickedUpAt ?? item.receivedAt).toLocal();
    final details = [
      if (item.carrier.isNotEmpty) item.carrier,
      if (item.pickedUpAt != null) '已取',
      '${dateLabel(time)} ${clockLabel(time.hour * 60 + time.minute)}',
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.code,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '复制取件码',
                  onPressed: () => _copy(context),
                  icon: const Icon(Icons.content_copy_outlined),
                ),
                PopupMenuButton<_ParcelAction>(
                  tooltip: '记录操作',
                  onSelected: onAction,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: _ParcelAction.edit,
                      child: Text('编辑记录'),
                    ),
                    PopupMenuItem(
                      value: _ParcelAction.alias,
                      child: Text('归并驿站名'),
                    ),
                    PopupMenuItem(
                      value: _ParcelAction.delete,
                      child: Text('删除记录'),
                    ),
                  ],
                ),
              ],
            ),
            Text(details.join(' · '), style: theme.textTheme.bodySmall),
            if (item.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(item.note),
              ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 1,
              child: CustomPaint(
                painter: _TicketDivider(theme.colorScheme.outlineVariant),
              ),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonal(
                onPressed: onStatus,
                child: Text(item.pickedUpAt == null ? '已取' : '恢复待取'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TicketDivider extends CustomPainter {
  const _TicketDivider(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var x = 0.0; x < size.width; x += 8) {
      final end = (x + 4).clamp(0.0, size.width);
      canvas.drawLine(Offset(x, 0.5), Offset(end, 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(_TicketDivider oldDelegate) => oldDelegate.color != color;
}

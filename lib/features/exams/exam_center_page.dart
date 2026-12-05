import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import 'exam_editor_sheet.dart';
import 'exam_import.dart';
import 'exam_models.dart';
import 'exam_portal_webview_page.dart';

Future<void> openExamCenter(
  BuildContext context,
  CampusSession session,
  DateTime Function() now,
  ExamPortalNavigator portal,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => ExamCenterPage(session: session, now: now, portal: portal),
  ),
);

class ExamCenterPage extends StatefulWidget {
  const ExamCenterPage({
    required this.session,
    required this.now,
    required this.portal,
    super.key,
  });
  final CampusSession session;
  final DateTime Function() now;
  final ExamPortalNavigator portal;

  @override
  State<ExamCenterPage> createState() => _ExamCenterPageState();
}

enum _Filter {
  upcoming('即将到来'),
  all('全部'),
  ended('已结束');

  const _Filter(this.label);
  final String label;
}

class _ExamCenterPageState extends State<ExamCenterPage> {
  _Filter _filter = _Filter.upcoming;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('考试与倒计时'),
      actions: [
        IconButton(
          tooltip: '教务入口设置',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => _PortalSettings(widget.session),
          ),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        final now = widget.now();
        final entries = widget.session.data.exams
            .orderedAt(now)
            .where(
              (entry) => switch (_filter) {
                _Filter.upcoming => !entry.isEnded(now),
                _Filter.all => true,
                _Filter.ended => entry.isEnded(now),
              },
            )
            .toList();
        return SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: () => widget.portal.open(
                              context,
                              session: widget.session,
                              now: widget.now,
                            ),
                            icon: const Icon(Icons.sync_rounded),
                            label: const Text('从教务同步'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => openExamImport(
                              context,
                              widget.session,
                              widget.now,
                            ),
                            icon: const Icon(Icons.file_open_outlined),
                            label: const Text('粘贴 / ICS 导入'),
                          ),
                          TextButton.icon(
                            onPressed: () => openExamEditor(
                              context,
                              widget.session,
                              widget.now,
                            ),
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('手动添加'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final filter in _Filter.values)
                            ChoiceChip(
                              label: Text(filter.label),
                              selected: filter == _filter,
                              onSelected: (_) =>
                                  setState(() => _filter = filter),
                            ),
                        ],
                      ),
                      if (entries.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            _filter == _Filter.ended ? '暂无已结束的日程' : '暂无考试或倒计时',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                sliver: SliverList.builder(
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    return Card(
                      child: ExamEntryTile(
                        entry: entry,
                        now: now,
                        showNote: true,
                        onTap: () => openExamEditor(
                          context,
                          widget.session,
                          widget.now,
                          entry: entry,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class ExamEntryTile extends StatelessWidget {
  const ExamEntryTile({
    required this.entry,
    required this.now,
    this.onTap,
    this.showNote = false,
    super.key,
  });
  final CountdownEntry entry;
  final DateTime now;
  final VoidCallback? onTap;
  final bool showNote;

  @override
  Widget build(BuildContext context) {
    final days = entry.daysRemaining(now);
    final ended = entry.isEnded(now);
    final label = ended
        ? '已结束'
        : switch (days) {
            0 => '今天',
            1 => '明天',
            final day => '还有 $day 天',
          };
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final urgent = !ended && days <= 3;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      title: Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          if (showNote) entry.kind.label,
          examEntryDetail(entry),
          if (showNote && entry.note.isNotEmpty) entry.note,
        ].join('\n'),
      ),
      onTap: onTap,
      trailing: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: urgent
              ? colors.tertiaryContainer
              : colors.surfaceContainerHighest,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: urgent
                  ? colors.onTertiaryContainer
                  : colors.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              fontFeatures: tabularFigures,
            ),
          ),
        ),
      ),
    );
  }
}

class _PortalSettings extends StatefulWidget {
  const _PortalSettings(this.session);
  final CampusSession session;
  @override
  State<_PortalSettings> createState() => _PortalSettingsState();
}

class _PortalSettingsState extends State<_PortalSettings> {
  late final _url = TextEditingController(
    text: widget.session.data.exams.portalUrl,
  );
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await widget.session.update(
        (data) => data.copyWith(exams: data.exams.withPortalUrl(_url.text)),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = messageFor(error);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('教务入口设置'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _url,
          enabled: !_busy,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(labelText: '教务网址', errorText: _error),
        ),
        Wrap(
          spacing: 6,
          children: [
            TextButton(
              onPressed: _busy ? null : () => _url.text = defaultExamPortalUrl,
              child: const Text('教务系统'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _url.text = scuecPortalHomeUrl,
              child: const Text('信息门户'),
            ),
          ],
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _busy ? null : _save, child: const Text('保存入口')),
    ],
  );
}

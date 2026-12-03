import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/ui.dart';
import 'home_widget_bridge.dart';
import 'home_widget_snapshot.dart';

class HomeWidgetPage extends StatefulWidget {
  const HomeWidgetPage({required this.controller, super.key});

  final HomeWidgetController controller;

  @override
  State<HomeWidgetPage> createState() => _HomeWidgetPageState();
}

class _HomeWidgetPageState extends State<HomeWidgetPage> {
  late final Timer _previewClock;
  HomeWidgetController get _widgets => widget.controller;

  @override
  void initState() {
    super.initState();
    _previewClock = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _previewClock.cancel();
    super.dispose();
  }

  Future<void> _pin(CampusHomeWidgetKind kind) async {
    final requested = await _widgets.requestPinWidget(kind);
    if (mounted && !requested) {
      inform(context, '请返回手机桌面双指捏合 → 添加小部件 → 搜索「校园日程」');
    }
  }

  Future<void> _sync() async {
    final synced = await _widgets.sync(force: true);
    if (mounted) inform(context, synced ? '已刷新桌面小组件' : '刷新未完成，请重试');
  }

  Future<void> _setBadge(bool visible) async {
    try {
      await _widgets.session.update(
        (data) => data.copyWith(
          preferences: data.preferences.copyWith(
            showWidgetParcelBadge: visible,
          ),
        ),
      );
    } on Exception {
      if (mounted) inform(context, '设置保存失败，请重试');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('桌面小组件')),
    body: ListenableBuilder(
      listenable: _widgets,
      builder: (context, _) {
        final snapshot = _widgets.snapshot;
        final state = resolveHomeWidgetState(snapshot, _widgets.now());
        final lessons = state.today?.lessons ?? const <HomeWidgetLesson>[];
        final colors = Theme.of(context).colorScheme;
        final next = state.next;
        return PageColumn(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('桌面小组件显示待取快递数'),
              value: snapshot.showBadge,
              onChanged: _setBadge,
            ),
            const SectionTitle('下节课与快递 4×2'),
            _preview(state, snapshot, CampusHomeWidgetKind.nextLesson, [
              Text(
                state.status.label,
                style: TextStyle(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (state.lesson case final lesson?) _lessonRow(lesson),
              if (state.current != null && next != null)
                Text(
                  '下一节 ${next.title} · ${next.timeLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ]),
            const SectionTitle('今日课表 4×3'),
            _preview(state, snapshot, CampusHomeWidgetKind.todaySchedule, [
              for (final lesson in lessons.take(5))
                _lessonRow(
                  lesson,
                  status: identical(lesson, state.current)
                      ? '上课中'
                      : identical(lesson, next)
                      ? '下一节'
                      : lesson.endMinute <= state.minute
                      ? '已结束'
                      : null,
                ),
              if (lessons.length > 5) Text('还有 ${lessons.length - 5} 节课'),
              if (lessons.isEmpty) ...[
                const Text('今天没有安排课程'),
                if (state.tomorrow case final lesson?)
                  Text('明日第一节 ${lesson.title} · ${lesson.timeLabel}'),
              ],
            ]),
            if (_widgets.isSupported)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _sync,
                  icon: const Icon(Icons.sync_rounded),
                  label: const Text('立即同步刷新'),
                ),
              ),
          ],
        );
      },
    ),
  );

  Widget _preview(
    HomeWidgetState state,
    HomeWidgetSnapshot snapshot,
    CampusHomeWidgetKind kind,
    List<Widget> content,
  ) => Card(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                state.dateText,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              if (snapshot.showBadge) _badge('待取 ${snapshot.pendingCount} 件'),
              if (kind == CampusHomeWidgetKind.todaySchedule) _badge('身份码'),
            ],
          ),
          const SizedBox(height: 8),
          ...content,
          if (_widgets.isSupported)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                onPressed: () => _pin(kind),
                icon: const Icon(Icons.add_rounded),
                label: const Text('添加到桌面'),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _badge(String label) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }

  Widget _lessonRow(HomeWidgetLesson lesson, {String? status}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(width: 3, height: 28, color: Color(lesson.colorArgb)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lesson.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                Text(
                  [
                    lesson.timeLabel,
                    if (lesson.room.isNotEmpty) lesson.room,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFeatures: tabularFigures,
                  ),
                ),
              ],
            ),
          ),
          if (status != null) _badge(status),
        ],
      ),
    );
  }
}

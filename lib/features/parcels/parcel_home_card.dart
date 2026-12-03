import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import 'parcel_actions.dart';
import 'parcel_capture_bridge.dart';
import 'parcel_center_page.dart';
import 'parcel_editor_sheet.dart';
import 'parcel_identity_webview_page.dart';

class ParcelHomeCard extends StatelessWidget {
  const ParcelHomeCard({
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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: capture,
    builder: (context, _) {
      final center = session.data.parcels;
      final pending = center.pendingItems;
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      return Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const TintedIcon(Icons.inventory_2_outlined),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '快递取件',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: Text(
                        '待取 ${pending.length} 件',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (pending.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('暂无待取快递'),
                ),
              for (final item in pending.take(3))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    item.code,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.primary,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                  subtitle: Text(
                    [
                      center.resolveStation(item.station),
                      if (item.carrier.isNotEmpty) item.carrier,
                    ].join(' · '),
                  ),
                  trailing: TextButton(
                    onPressed: () =>
                        markParcelPicked(context, session, item.id, now),
                    child: const Text('已取'),
                  ),
                ),
              if (pending.length > 3)
                Text(
                  '还有 ${pending.length - 3} 件待取',
                  style: theme.textTheme.bodySmall,
                ),
              if (capture.supported &&
                  capture.hasAccess == false &&
                  center.settings.notificationCaptureEnabled)
                Row(
                  children: [
                    const Expanded(child: Text('开启通知使用权后可自动收集取件码')),
                    TextButton(
                      onPressed: () =>
                          openParcelNotificationAccess(context, capture),
                      child: const Text('去开启'),
                    ),
                  ],
                ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        settings: const RouteSettings(
                          name: ParcelCenterPage.routeName,
                        ),
                        builder: (_) => ParcelCenterPage(
                          session: session,
                          capture: capture,
                          now: now,
                          identityNavigator: identityNavigator,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.search_rounded),
                    label: const Text('全部与检索'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => identityNavigator.open(
                      context,
                      session: session,
                      now: now,
                    ),
                    icon: const Icon(Icons.qr_code_2_rounded),
                    label: const Text('显示身份码'),
                  ),
                  TextButton(
                    onPressed: () => pasteParcelCodes(context, session, now),
                    child: const Text('粘贴识别'),
                  ),
                  TextButton(
                    onPressed: () => openParcelEditor(context, session, now),
                    child: const Text('手动添加'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

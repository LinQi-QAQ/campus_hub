import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import '../schedule/schedule.dart' show clockLabel, dateLabel;
import 'campus_card.dart';
import 'campus_card_editor.dart';
import 'campus_card_navigation.dart';
import 'campus_card_refresh.dart';

class CampusCardTile extends StatelessWidget {
  const CampusCardTile({
    required this.session,
    required this.navigator,
    required this.refresh,
    required this.external,
    required this.now,
    super.key,
  });

  final CampusSession session;
  final CampusCardNavigator navigator;
  final CampusCardRefreshController refresh;
  final CampusCardAdapter external;
  final DateTime Function() now;

  Future<void> _open(BuildContext context) async {
    final openingUrl = session.data.campusCard.url;
    refresh.pause();
    try {
      await navigator.open(
        context,
        site: parseServiceUrl(openingUrl),
        external: external,
        onSnapshot: (snapshot) async {
          await session.update(
            (data) => data.campusCard.url == openingUrl
                ? data.copyWith(
                    campusCard: data.campusCard.mergeSnapshot(snapshot, now()),
                  )
                : data,
          );
          if (session.data.campusCard.url == openingUrl) {
            refresh.clearAuthenticationHint();
          }
        },
        onClearSnapshot: () => session.update(
          (data) => data.campusCard.url == openingUrl
              ? data.copyWith(campusCard: data.campusCard.clearSnapshot())
              : data,
        ),
        onLoginCacheCleared: refresh.clearAuthenticationHint,
      );
    } catch (_) {
      if (context.mounted) inform(context, '无法打开内置网页，可使用系统浏览器');
    } finally {
      refresh.resume();
    }
  }

  Future<void> _edit(BuildContext context) async {
    refresh.pause();
    try {
      await openCampusCardEditor(context, session: session, now: now);
    } finally {
      refresh.resume();
    }
  }

  Future<void> _openInBrowser(BuildContext context) async {
    try {
      final opened = await external.open(
        parseServiceUrl(session.data.campusCard.url),
      );
      if (!opened && context.mounted) inform(context, '无法打开系统浏览器');
    } catch (_) {
      if (context.mounted) inform(context, '无法打开系统浏览器');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: refresh,
    builder: (context, _) => _buildCard(context),
  );

  Widget _buildCard(BuildContext context) {
    final card = session.data.campusCard;
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final balance = card.balance;
    final pendingBalance = card.pendingBalance;
    final amountStyle = text.headlineSmall?.copyWith(
      fontWeight: FontWeight.w800,
      fontFeatures: tabularFigures,
    );
    final updated = card.updatedAt?.toLocal();
    final identity = [
      if (card.holderName.isNotEmpty) card.holderName,
      if (card.cardNumber.isNotEmpty) _masked(card.cardNumber),
      if (card.status.isNotEmpty) card.status,
    ].join(' · ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const TintedIcon(Icons.credit_card_rounded),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '校园一卡通',
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (refresh.state == CampusCardRefreshState.refreshing)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 6),
                      Text('刷新中', style: text.labelSmall),
                    ],
                  )
                else
                  IconButton(
                    tooltip: '刷新余额',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: refresh.refreshNow,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (identity.isNotEmpty)
              Text(identity)
            else
              Text(
                card.totalBalance == null
                    ? '点击「查看更多」登录后同步余额与个人信息。'
                    : '个人信息尚未同步',
              ),
            const SizedBox(height: 4),
            if (pendingBalance != null) ...[
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  if (balance != null)
                    Text('卡余额 ¥${yuan(balance)}', style: amountStyle),
                  Text(
                    '过渡余额 ¥${yuan(pendingBalance)}',
                    style: amountStyle?.copyWith(
                      color: pendingBalance > 0 ? colors.primary : null,
                    ),
                  ),
                ],
              ),
              if (balance != null)
                Text(
                  '合计 ¥${yuan(card.totalBalance!)}',
                  style: text.bodyMedium?.copyWith(
                    color: pendingBalance > 0 ? colors.primary : null,
                    fontWeight: FontWeight.w700,
                    fontFeatures: tabularFigures,
                  ),
                ),
            ] else if (balance != null)
              Text('余额 ¥${yuan(balance)}', style: amountStyle)
            else
              const Text('尚未同步余额'),
            if (card.isLow)
              Text(
                '余额偏低',
                style: TextStyle(
                  color: colors.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (updated != null)
              Text(
                '更新时间 ${dateLabel(updated)} ${clockLabel(updated.hour * 60 + updated.minute)}',
                style: text.bodySmall,
              ),
            if (refresh.state == CampusCardRefreshState.authRequired)
              Text(
                '登录已过期，点击「查看更多」重新登录',
                style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              )
            else if (refresh.state == CampusCardRefreshState.failed)
              Text(
                '刷新失败，点击右上角重试或「查看更多」',
                style: text.bodySmall?.copyWith(color: colors.error),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 3,
              children: [
                FilledButton.icon(
                  onPressed: () => _open(context),
                  icon: const Icon(Icons.open_in_browser_rounded),
                  label: const Text('查看更多'),
                ),
                TextButton(
                  onPressed: () => _edit(context),
                  child: const Text('编辑信息'),
                ),
                TextButton(
                  onPressed: () => _openInBrowser(context),
                  child: const Text('浏览器打开'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _masked(String number) =>
      number.length <= 4 || number.contains('*') || number.contains('×')
      ? number
      : '${number.length > 8 ? number.substring(0, 4) : ''}****${number.substring(number.length - 4)}';
}

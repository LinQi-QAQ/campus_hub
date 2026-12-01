import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import '../schedule/schedule.dart' show clockLabel, dateLabel;
import 'campus_card.dart';
import 'campus_card_editor.dart';
import 'campus_card_navigation.dart';

class CampusCardTile extends StatelessWidget {
  const CampusCardTile({
    required this.session,
    required this.navigator,
    required this.external,
    required this.now,
    super.key,
  });

  final CampusSession session;
  final CampusCardNavigator navigator;
  final CampusCardAdapter external;
  final DateTime Function() now;

  Future<void> _open(BuildContext context) async {
    final openingUrl = session.data.campusCard.url;
    try {
      await navigator.open(
        context,
        site: parseServiceUrl(openingUrl),
        external: external,
        onSnapshot: (snapshot) => session.update(
          (data) => data.campusCard.url == openingUrl
              ? data.copyWith(
                  campusCard: data.campusCard.mergeSnapshot(snapshot, now()),
                )
              : data,
        ),
        onClearSnapshot: () => session.update(
          (data) => data.campusCard.url == openingUrl
              ? data.copyWith(campusCard: data.campusCard.clearSnapshot())
              : data,
        ),
      );
    } catch (_) {
      if (context.mounted) inform(context, '无法打开内置网页，可使用系统浏览器');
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
  Widget build(BuildContext context) {
    final card = session.data.campusCard;
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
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
              ],
            ),
            const SizedBox(height: 6),
            if (identity.isNotEmpty)
              Text(identity)
            else
              Text(card.balance == null ? '点击「查看更多」登录后同步余额与个人信息。' : '个人信息尚未同步'),
            const SizedBox(height: 4),
            if (card.balance case final balance?)
              Text(
                '余额 ¥${yuan(balance)}',
                style: text.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: tabularFigures,
                ),
              )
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
                  onPressed: () =>
                      openCampusCardEditor(context, session: session, now: now),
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

import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import 'exam_center_page.dart';
import 'exam_editor_sheet.dart';
import 'exam_portal_webview_page.dart';

class ExamHomeCard extends StatelessWidget {
  const ExamHomeCard({
    required this.session,
    required this.now,
    required this.portal,
    super.key,
  });
  final CampusSession session;
  final DateTime Function() now;
  final ExamPortalNavigator portal;

  @override
  Widget build(BuildContext context) {
    final instant = now();
    final entries = session.data.exams
        .orderedAt(instant)
        .where((entry) => !entry.isEnded(instant))
        .take(3)
        .toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const TintedIcon(Icons.event_note_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '考试与倒计时',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('暂无即将到来的考试或倒计时'),
              ),
            for (final entry in entries)
              ExamEntryTile(
                entry: entry,
                now: instant,
                onTap: () =>
                    openExamEditor(context, session, now, entry: entry),
              ),
            Wrap(
              spacing: 4,
              children: [
                TextButton(
                  onPressed: () =>
                      portal.open(context, session: session, now: now),
                  child: const Text('教务同步'),
                ),
                TextButton(
                  onPressed: () => openExamEditor(context, session, now),
                  child: const Text('添加日程'),
                ),
                TextButton(
                  onPressed: () =>
                      openExamCenter(context, session, now, portal),
                  child: const Text('全部考程'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

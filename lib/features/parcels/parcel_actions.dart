import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import 'parcel_capture_bridge.dart';
import 'parcel_models.dart';
import 'parcel_parser.dart';

Future<void> updateParcels(
  CampusSession session,
  ParcelCenter Function(ParcelCenter) change,
) => session.update((data) {
  final updated = change(data.parcels);
  return identical(updated, data.parcels)
      ? data
      : data.copyWith(parcels: updated);
});

Future<bool> changeParcels(
  BuildContext context,
  CampusSession session,
  ParcelCenter Function(ParcelCenter) change,
) async {
  try {
    await updateParcels(session, change);
    return true;
  } on Exception catch (error) {
    if (context.mounted) inform(context, messageFor(error));
    return false;
  }
}

Future<void> pasteParcelCodes(
  BuildContext context,
  CampusSession session,
  DateTime Function() now,
) async {
  try {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!context.mounted) return;
    var matched = 0;
    var added = 0;
    await updateParcels(session, (center) {
      final parsed = const ParcelParser().parse(
        text,
        rules: center.settings.customRules,
      );
      matched = parsed.length;
      final updated = center.addParsed(parsed, now: now());
      added = updated.items.length - center.items.length;
      return updated;
    });
    if (!context.mounted) return;
    inform(
      context,
      added > 0
          ? '已添加 $added 件待取快递'
          : matched > 0
          ? '识别到的快递已在记录中'
          : '剪贴板中未识别到有效取件码',
    );
  } on Exception {
    if (context.mounted) inform(context, '无法读取或保存剪贴板内容，请重试');
  }
}

Future<void> markParcelPicked(
  BuildContext context,
  CampusSession session,
  String id,
  DateTime Function() now,
) => markParcelsPicked(context, session, [id], now);

Future<void> markParcelsPicked(
  BuildContext context,
  CampusSession session,
  Iterable<String> ids,
  DateTime Function() now,
) async {
  final time = now();
  final selected = ids.toSet();
  final changed = <String>{};
  final saved = await changeParcels(context, session, (center) {
    changed.addAll(
      center.items
          .where(
            (item) => selected.contains(item.id) && item.pickedUpAt == null,
          )
          .map((item) => item.id),
    );
    return center.markAllPicked(changed, time);
  });
  if (!saved || changed.isEmpty || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          changed.length == 1 ? '已标记为已取' : '已标记 ${changed.length} 件为已取',
        ),
        action: SnackBarAction(
          label: '撤销',
          onPressed: () => changeParcels(
            context,
            session,
            (center) => center.restoreAllPending(changed, pickedAt: time),
          ),
        ),
      ),
    );
}

Future<void> openParcelNotificationAccess(
  BuildContext context,
  ParcelCaptureController capture,
) async {
  try {
    if (await capture.bridge.openNotificationAccessSettings()) return;
  } on Exception {
    // Some Android builds may not expose the notification access activity.
  }
  if (context.mounted) inform(context, '请在系统设置中搜索「通知使用权」并选择「校园日程」');
}

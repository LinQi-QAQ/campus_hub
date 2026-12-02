import 'package:material_ui/material_ui.dart';

import 'campus_card.dart';
import 'campus_card_parser.dart';

abstract interface class CampusCardNavigator {
  Future<void> open(
    BuildContext context, {
    required Uri site,
    required CampusCardAdapter external,
    required Future<void> Function(CampusCardSnapshot) onSnapshot,
    required Future<void> Function() onClearSnapshot,
    VoidCallback? onLoginCacheCleared,
  });
}

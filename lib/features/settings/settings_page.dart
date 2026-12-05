import 'package:material_ui/material_ui.dart';

import '../../core/app_info.dart';
import '../../core/app_settings.dart';
import '../../core/campus_session.dart';
import '../../core/ui.dart';
import '../../core/wallpaper_store.dart';
import '../campus_card/campus_card_editor.dart';
import '../exams/exam_center_page.dart';
import '../exams/exam_portal_webview_page.dart';
import '../home_widget/home_widget_bridge.dart';
import '../home_widget/home_widget_page.dart';
import '../schedule/schedule.dart';
import '../parcels/parcel_capture_bridge.dart';
import '../parcels/parcel_settings_page.dart';
import 'about_page.dart';
import 'app_settings_page.dart';
import 'exchange_page.dart';
import 'term_editor.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    required this.session,
    required this.appInfo,
    required this.now,
    required this.parcelCapture,
    required this.wallpaperStore,
    required this.previewAppearance,
    required this.homeWidgetController,
    required this.examPortalNavigator,
    super.key,
  });
  final CampusSession session;
  final AppInfo appInfo;
  final DateTime Function() now;
  final ParcelCaptureController parcelCapture;
  final WallpaperStore wallpaperStore;
  final ValueChanged<AppPreferences?> previewAppearance;
  final HomeWidgetController homeWidgetController;
  final ExamPortalNavigator examPortalNavigator;

  @override
  Widget build(BuildContext context) {
    final data = session.data;
    final term = data.schedule.term;
    final instant = now();
    final upcoming = data.exams.entries
        .where((entry) => !entry.isEnded(instant))
        .length;
    return PageColumn(
      children: [
        const SectionTitle('课表'),
        _group([
          _setting(
            '学期与作息',
            Icons.edit_calendar_outlined,
            () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => TermEditor(session: session)),
            ),
            detail:
                '${dateLabel(term.startDate)} 开学 · ${term.weeks} 周 · 每日 ${term.slots.length} 节',
          ),
          _setting(
            '导入、分享与备份',
            Icons.folder_open_rounded,
            () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => ExchangePage(session: session)),
            ),
            detail: 'ICS、CSV、JSON 与班级分享口令',
          ),
          _setting(
            '考试与倒计时',
            Icons.event_note_outlined,
            () => openExamCenter(context, session, now, examPortalNavigator),
            detail: upcoming == 0 ? '同步教务考试安排或添加日程' : '$upcoming 条即将到来的日程',
          ),
        ]),
        const SectionTitle('校园服务'),
        _group([
          _setting(
            '校园一卡通设置',
            Icons.credit_card_rounded,
            () => openCampusCardEditor(
              context,
              session: session,
              now: now,
              settingsOnly: true,
            ),
            detail: data.campusCardUrl,
          ),
          _setting(
            '快递识别设置',
            Icons.inventory_2_outlined,
            () => openParcelSettings(context, session, parcelCapture),
            detail: '通知使用权、试解析、驿站别名和识别规则',
          ),
        ]),
        const SectionTitle('软件'),
        _group([
          _setting(
            '软件基本设置',
            Icons.tune_rounded,
            () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => AppSettingsPage(
                  session: session,
                  appInfo: appInfo,
                  now: now,
                  wallpaperStore: wallpaperStore,
                  previewAppearance: previewAppearance,
                ),
              ),
            ),
            detail: '主题、首页、本机数据与诊断',
          ),
          _setting(
            '桌面小组件',
            Icons.widgets_outlined,
            () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    HomeWidgetPage(controller: homeWidgetController),
              ),
            ),
            detail: '添加下节课、今日课表与快递快捷入口',
          ),
          _setting(
            '关于与开源',
            Icons.info_outline_rounded,
            () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => AboutPage(appInfo: appInfo)),
            ),
            detail: '版本、项目协议与第三方许可证',
          ),
        ]),
      ],
    );
  }

  Widget _group(List<Widget> rows) => Card(
    child: Column(
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) const Divider(height: 1, indent: 62, endIndent: 16),
          row,
        ],
      ],
    ),
  );

  Widget _setting(
    String title,
    IconData icon,
    VoidCallback open, {
    required String detail,
  }) => ListTile(
    leading: TintedIcon(icon),
    title: Text(title),
    subtitle: Text(detail),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: open,
  );
}

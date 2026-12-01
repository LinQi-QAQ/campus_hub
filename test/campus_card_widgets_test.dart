import 'dart:convert';

import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/core/device_store.dart';
import 'package:campus_hub/features/campus_card/campus_card.dart';
import 'package:campus_hub/features/campus_card/campus_card_navigation.dart';
import 'package:campus_hub/features/campus_card/campus_card_parser.dart';
import 'package:campus_hub/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Store implements CampusStore {
  _Store(CampusData initial) : _json = jsonEncode(initial.toJson());
  String _json;
  CampusData get data => CampusData.fromJson(jsonDecode(_json));

  @override
  Future<CampusData> load() async => data;

  @override
  Future<void> save(CampusData data) async => _json = jsonEncode(data.toJson());
}

class _Browser implements CampusCardAdapter {
  final opened = <Uri>[];

  @override
  Future<bool> open(Uri site) async {
    opened.add(site);
    return true;
  }
}

class _WebPage implements CampusCardNavigator {
  final visited = <Uri>[];

  @override
  Future<void> open(
    BuildContext context, {
    required Uri site,
    required CampusCardAdapter external,
    required Future<void> Function(CampusCardSnapshot) onSnapshot,
    required Future<void> Function() onClearSnapshot,
  }) {
    visited.add(site);
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('内置一卡通网页示例')),
          body: Column(
            children: [
              FilledButton(
                onPressed: () => onSnapshot(
                  parseCampusCardSnapshot(
                    '账户余额(元)\n13.40\n持卡人 王小明\n学号 202411111234\n账户状态 正常',
                  ),
                ),
                child: const Text('模拟网页快照'),
              ),
              TextButton(
                onPressed: onClearSnapshot,
                child: const Text('模拟清除首页缓存'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final _now = DateTime(2026, 11, 29, 8, 42);

Future<void> _open(
  WidgetTester tester,
  _Store store,
  _WebPage page,
  _Browser browser,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    CampusApp(
      store: store,
      cardNavigator: page,
      adapter: browser,
      now: () => _now,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

void main() {
  testWidgets(
    'home opens the injected internal route and persists its synchronized snapshot',
    (tester) async {
      final store = _Store(CampusData.defaults(_now));
      final page = _WebPage();
      final browser = _Browser();
      await _open(tester, store, page, browser);
      expect(find.text('校园一卡通'), findsOneWidget);
      expect(find.text('尚未同步余额'), findsOneWidget);
      await _tap(tester, find.text('查看更多'));
      expect(find.text('内置一卡通网页示例'), findsOneWidget);
      expect(page.visited, [Uri.parse(defaultCampusCardUrl)]);
      expect(browser.opened, isEmpty);
      await _tap(tester, find.text('模拟网页快照'));
      await _tap(tester, find.byType(BackButton));
      expect(find.text('余额 ¥13.40'), findsOneWidget);
      expect(find.text('王小明 · 2024****1234 · 正常'), findsOneWidget);
      expect(find.text('更新时间 2026-11-29 08:42'), findsOneWidget);
      final low = find.text('余额偏低');
      expect(
        tester.widget<Text>(low).style!.color,
        Theme.of(tester.element(low)).colorScheme.error,
      );
      expect(store.data.campusCard.cardNumber, '202411111234');
      expect(store.data.campusCard.updatedAt, _now.toUtc());
      await _tap(tester, find.text('浏览器打开'));
      expect(browser.opened, [Uri.parse(defaultCampusCardUrl)]);
      await _tap(tester, find.text('查看更多'));
      await _tap(tester, find.text('模拟清除首页缓存'));
      await _tap(tester, find.byType(BackButton));
      expect(find.text('尚未同步余额'), findsOneWidget);
      expect(store.data.campusCard.threshold, 2000);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'manual entry is persisted and clearing it keeps the threshold and URL',
    (tester) async {
      final initial = CampusData.defaults(_now)
          .copyWith(campusCardUrl: 'https://custom.example.invalid/card');
      final store = _Store(initial);
      await _open(tester, store, _WebPage(), _Browser());
      await _tap(tester, find.text('编辑信息'));
      await tester.enterText(_field('姓名'), '李四');
      await tester.enterText(_field('学号 / 卡号'), 'S987654321');
      await tester.enterText(_field('卡状态'), '冻结');
      await tester.enterText(_field('余额（元）'), '8.50');
      await tester.enterText(_field('低余额提醒阈值（元）'), '9.00');
      await _tap(tester, find.text('保存'));
      final updated = store.data.campusCard;
      expect(
        [updated.holderName, updated.cardNumber, updated.status],
        ['李四', 'S987654321', '冻结'],
      );
      expect(updated.balance, 850);
      expect(updated.threshold, 900);
      expect(updated.updatedAt, _now.toUtc());
      expect(find.text('余额 ¥8.50'), findsOneWidget);
      expect(find.text('余额偏低'), findsOneWidget);
      await _tap(tester, find.text('编辑信息'));
      await _tap(tester, find.text('清空卡面信息'));
      await _tap(tester, find.text('取消'));
      expect(store.data.campusCard.balance, 850);
      await _tap(tester, find.text('清空卡面信息'));
      await _tap(tester, find.widgetWithText(FilledButton, '清空卡面信息'));
      expect(find.text('尚未同步余额'), findsOneWidget);
      expect(store.data.campusCard.toJson(), updated.clearSnapshot().toJson());
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'settings restore default site and save a threshold without discarding the existing snapshot',
    (tester) async {
      final initial = CampusCardInfo(
        url: 'https://custom.example.invalid/card',
        holderName: '王五',
        balance: 1900,
        threshold: 1500,
        updatedAt: _now,
      );
      final store = _Store(
        CampusData.defaults(_now).copyWith(campusCard: initial),
      );
      await _open(tester, store, _WebPage(), _Browser());
      await _tap(tester, find.widgetWithText(NavigationDestination, '设置'));
      await _tap(tester, find.text('校园一卡通设置'));
      await _tap(tester, find.text('恢复默认网址'));
      await tester.enterText(_field('低余额提醒阈值（元）'), '25.25');
      await _tap(tester, find.text('保存'));
      final card = store.data.campusCard;
      expect(
        card.toJson(),
        initial
            .withSettings(url: defaultCampusCardUrl, threshold: 2525)
            .toJson(),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

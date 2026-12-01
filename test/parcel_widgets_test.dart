import 'dart:async';

import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/core/device_store.dart';
import 'package:campus_hub/features/parcels/parcel_capture_bridge.dart';
import 'package:campus_hub/features/parcels/parcel_models.dart';
import 'package:campus_hub/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _now = DateTime(2026, 12, 1, 17);

class _MemoryStore implements CampusStore {
  _MemoryStore(this.data);
  CampusData data;
  bool failSave = false;

  @override
  Future<CampusData> load() async => data;

  @override
  Future<void> save(CampusData data) async {
    if (failSave) throw const FormatException('Test store cannot save');
    this.data = data;
  }
}

class _Capture implements ParcelCaptureBridge {
  _Capture({this.access = true, List<ParcelNotification> queue = const []})
    : queued = [...queue];
  final bool access;
  final List<ParcelNotification> queued;
  final available = StreamController<void>.broadcast();
  final acknowledged = <String>[];
  final enabledChanges = <bool>[];
  int drains = 0;

  @override
  bool get isNotificationCaptureSupported => true;

  @override
  Stream<void> get notificationsAvailable => available.stream;

  @override
  Future<bool> isNotificationAccessEnabled() async => access;

  @override
  Future<bool> openNotificationAccessSettings() async => true;

  @override
  Future<void> setCaptureEnabled(bool enabled) async {
    enabledChanges.add(enabled);
    if (!enabled) queued.clear();
  }

  @override
  Future<List<ParcelNotification>> drainPendingNotifications() async {
    drains++;
    return List.of(queued);
  }

  @override
  Future<void> acknowledgeNotifications(List<String> ids) async {
    acknowledged.addAll(ids);
    queued.removeWhere((entry) => ids.contains(entry.id));
  }
}

Future<void> _open(
  WidgetTester tester,
  _MemoryStore store,
  _Capture capture,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(capture.available.close);
  await tester.pumpWidget(
    CampusApp(store: store, now: () => _now, parcelCaptureBridge: capture),
  );
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

ParcelNotification _event(String id, String code) => ParcelNotification(
  id: id,
  sourceLabel: '短信',
  receivedAt: _now,
  text: '【菜鸟】包裹已到北区档案馆驿站，取件码 $code',
);

void main() {
  testWidgets(
    'home clipboard click imports once, then filters by area and station with undo',
    (tester) async {
      final defaults = CampusData.defaults(_now);
      final parcels = defaults.parcels.addParsed([
        const ParsedParcel(
          code: 'A3-2-108',
          station: '北区星光驿站',
          carrier: '中通',
          note: '室友代取',
          source: ParcelSource.manual,
          sourceLabel: '手动',
        ),
      ], now: _now);
      final store = _MemoryStore(defaults.copyWith(parcels: parcels));
      var reads = 0;
      final messages = tester.binding.defaultBinaryMessenger;
      messages.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          reads++;
          return {'text': '【丰巢】包裹已到南区三食堂丰巢快递柜，取件码 364190'};
        }
        return null;
      });
      addTearDown(
        () => messages.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await _open(tester, store, _Capture(access: false));
      expect(reads, 0);
      expect(find.text('快递取件'), findsOneWidget);
      expect(find.text('待取 1 件'), findsOneWidget);
      expect(find.text('去开启'), findsOneWidget);
      await _tap(tester, find.text('粘贴识别'));
      expect(reads, 1);
      expect(
        store.data.parcels.pendingItems.map((item) => item.code),
        contains('364190'),
      );
      expect(find.text('待取 2 件'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await _tap(tester, find.text('全部与检索'));
      expect(find.text('快递取件中心'), findsOneWidget);
      final search = find.byType(TextField);
      await tester.enterText(search, '南区');
      await tester.pumpAndSettle();
      expect(find.text('364190'), findsOneWidget);
      expect(find.text('A3-2-108'), findsNothing);
      await tester.enterText(search, '北区');
      await tester.pumpAndSettle();
      expect(find.text('A3-2-108'), findsOneWidget);
      expect(find.text('364190'), findsNothing);
      await _tap(tester, find.byTooltip('清除搜索'));
      final station = find.text('南区三食堂丰巢快递柜 (1)');
      await tester.scrollUntilVisible(
        station,
        100,
        scrollable: find.byType(Scrollable).at(1),
      );
      await _tap(tester, station);
      expect(find.text('364190'), findsOneWidget);
      expect(find.text('A3-2-108'), findsNothing);
      await _tap(tester, find.widgetWithText(FilledButton, '已取'));
      expect(store.data.parcels.pickedItems.single.code, '364190');
      await _tap(tester, find.text('撤销'));
      expect(store.data.parcels.pickedItems, isEmpty);
      expect(store.data.parcels.pendingItems.length, 2);
      expect(reads, 1);
      await _close(tester);
    },
  );

  testWidgets(
    'notification queue merges at launch, on resume and after a foreground event',
    (tester) async {
      final store = _MemoryStore(CampusData.defaults(_now));
      final capture = _Capture(queue: [_event('boot', '991840')]);
      await _open(tester, store, capture);
      expect(store.data.parcels.items.single.source, ParcelSource.notification);
      expect(store.data.parcels.items.single.sourceLabel, '短信');
      expect(capture.acknowledged, ['boot']);
      expect(find.text('991840'), findsOneWidget);

      capture.queued.add(_event('second', '991841'));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(capture.acknowledged, ['boot', 'second']);

      capture.queued.add(_event('duplicate', '991840'));
      capture.available.add(null);
      await tester.pumpAndSettle();
      expect(capture.acknowledged, ['boot', 'second', 'duplicate']);
      expect(capture.queued, isEmpty);
      expect(store.data.parcels.items.length, 2);
      await _close(tester);
    },
  );

  testWidgets('save failure keeps queued notifications for a later retry', (
    tester,
  ) async {
    final store = _MemoryStore(CampusData.defaults(_now))..failSave = true;
    final capture = _Capture(queue: [_event('retry', '991849')]);
    await _open(tester, store, capture);
    expect(capture.acknowledged, isEmpty);
    expect(capture.queued.single.id, 'retry');
    expect(store.data.parcels.items, isEmpty);
    store.failSave = false;
    capture.available.add(null);
    await tester.pumpAndSettle();
    expect(capture.acknowledged, ['retry']);
    expect(store.data.parcels.items.single.code, '991849');
    await _close(tester);
  });

  testWidgets('disabled capture does not read the native notification queue', (
    tester,
  ) async {
    final data = CampusData.defaults(_now);
    final parcels = data.parcels.withSettings(
      data.parcels.settings.copyWith(notificationCaptureEnabled: false),
    );
    final store = _MemoryStore(data.copyWith(parcels: parcels));
    final capture = _Capture(queue: [_event('disabled', '991860')]);
    await _open(tester, store, capture);
    expect(capture.enabledChanges, [false]);
    expect(capture.drains, 0);
    expect(store.data.parcels.items, isEmpty);
    await _close(tester);
  });
}

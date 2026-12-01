import 'dart:convert';

import 'package:campus_hub/core/app_settings.dart';
import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/features/campus_card/campus_card.dart';
import 'package:campus_hub/features/parcels/parcel_models.dart';
import 'package:campus_hub/features/schedule/schedule.dart';
import 'package:flutter_test/flutter_test.dart';

final _when = DateTime.utc(2026, 12, 1, 9);

ParsedParcel _parcel(String code, String station, {DateTime? receivedAt}) =>
    ParsedParcel(
      code: code,
      station: station,
      receivedAt: receivedAt,
      note: '室友代取',
      source: ParcelSource.notification,
      sourceLabel: '短信',
      snippet: '快递通知摘要',
    );

void main() {
  test('deduplicates normalized codes across aliases within 24 hours', () {
    final center = const ParcelCenter.empty().setStationAlias('南区简称', '南区第一驿站');
    final first = center.addParsed([
      _parcel('ａ３ - 2 - 108', '南区简称'),
      _parcel('A3-2-108', '南区第一驿站'),
      _parcel('A3-2-108', '北区第二驿站'),
    ], now: _when);
    expect(first.items.length, 2);
    expect(first.items.first.code, 'A3-2-108');
    expect(first.stationGroups.keys, containsAll(['南区第一驿站', '北区第二驿站']));
    expect(
      first
          .addParsed([
            _parcel('a3-2-108', '南区第一驿站'),
          ], now: _when.add(const Duration(hours: 23)))
          .items
          .length,
      2,
    );
    expect(
      first
          .addParsed([
            _parcel('a3-2-108', '南区第一驿站'),
          ], now: _when.add(const Duration(hours: 24)))
          .items
          .length,
      3,
    );
    final outOfOrder = first.addParsed([
      _parcel(
        'A3-2-108',
        '南区简称',
        receivedAt: _when.subtract(const Duration(minutes: 4)),
      ),
    ], now: _when.add(const Duration(days: 2)));
    expect(outOfOrder.items.length, 2);
  });

  test('aliases resolve transitively, resist cycles and can be removed', () {
    final center = const ParcelCenter.empty()
        .setStationAlias('南区简称', '南区一号站')
        .setStationAlias('南区一号站', '南区快递中心');
    expect(center.resolveStation('南区简称'), '南区快递中心');
    expect(
      () => center.setStationAlias('南区快递中心', '南区简称'),
      throwsFormatException,
    );
    expect(center.removeStationAlias('南区一号站').resolveStation('南区简称'), '南区一号站');
  });

  test('items can be picked, restored, edited and cleared from history', () {
    final center = const ParcelCenter.empty().addParsed([
      _parcel('990401', '南区驿站'),
      _parcel('990402', '北区驿站'),
    ], now: _when);
    final (first, second) = (center.items.first.id, center.items.last.id);
    final picked = center
        .markPicked(first, _when)
        .markPicked(second, _when.add(const Duration(minutes: 1)));
    expect(picked.pickedItems.map((item) => item.id), [second, first]);
    final restored = picked
        .restorePending(first)
        .updateItem(
          first,
          code: '990403',
          station: '南区服务站',
          carrier: '顺丰',
          note: '已转交室友',
        );
    expect(restored.pendingItems.single.note, '已转交室友');
    expect(restored.pendingItems.single.code, '990403');
    expect(restored.clearPicked().items.single.id, first);
    expect(restored.deleteItem(first).items.single.id, second);
    expect(
      center.addParsed([_parcel('990401', '南区驿站')], now: _when).items.length,
      2,
    );
  });

  test(
    'old version 1 backups discard scanner fields and preserve the rest',
    () {
      final defaults = CampusData.defaults(_when);
      final original = defaults.copyWith(
        schedule: Schedule(defaults.schedule.term, [
          Course(
            id: 'old-course',
            title: '高等数学',
            day: 1,
            firstSlot: 1,
            lastSlot: 2,
            firstWeek: 1,
            lastWeek: 7,
          ),
        ]),
        campusCard: CampusCardInfo(
          holderName: '张三',
          cardNumber: '400883',
          balance: 1000,
          status: '正常',
          updatedAt: _when,
        ),
        preferences: const AppPreferences(
          themeMode: AppThemeMode.dark,
          showServiceSection: false,
        ),
      );
      final legacy = original.toJson()
        ..remove('parcels')
        ..['scanService'] = {'savedDevices': 'obsolete'}
        ..['drinking'] = {'balance': 900}
        ..['shower'] = 'an unexpected legacy value';
      final restored = CampusData.fromJson(jsonDecode(jsonEncode(legacy)));
      expect(restored.toJson(), original.toJson());
      expect(restored.parcels.items, isEmpty);
      expect(restored.parcels.settings.notificationCaptureEnabled, isTrue);
    },
  );

  test(
    'new backups round-trip package data, timestamps, aliases and rules',
    () {
      final data = CampusData.defaults(_when);
      final initial = const ParcelCenter.empty()
          .setStationAlias('一号点', '北区驿站')
          .addParsed([_parcel('A3-2-108', '一号点')], now: _when);
      final original = data.copyWith(
        parcels: initial
            .markPicked(initial.items.single.id, _when)
            .withSettings(
              initial.settings.copyWith(
                notificationCaptureEnabled: false,
                customRules: [
                  const CustomParcelRule(
                    id: 'rule',
                    name: '凭条',
                    codePattern: r'(\d{6})',
                    enabled: false,
                  ),
                ],
              ),
            ),
      );
      final restored = CampusData.fromJson(
        jsonDecode(jsonEncode(original.toJson())),
      );
      expect(restored.toJson(), original.toJson());
    },
  );
}

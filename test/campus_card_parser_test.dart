import 'dart:convert';

import 'package:campus_hub/core/app_info.dart';
import 'package:campus_hub/core/app_settings.dart';
import 'package:campus_hub/core/campus_data.dart';
import 'package:campus_hub/features/campus_card/campus_card.dart';
import 'package:campus_hub/features/campus_card/campus_card_parser.dart';
import 'package:campus_hub/features/schedule/schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('campus card visible text', () {
    test(
      'parses label variants, currency, full-width digits and separate lines',
      () {
        for (final (source, cents) in [
          ('卡余额：¥126.5', 12650),
          ('账户余额(元)\n68.40', 6840),
          ('余额 0.85 元', 85),
          ('可用余额：￥１，２３４．５６ 元', 123456),
          ('当前余额\n 0 ', 0),
          ('主钱包余额 ￥980.00', 98000),
          ('主钱包\n¥7', 700),
          ('余额 90.00\n卡余额 3.20', 320),
        ]) {
          expect(
            parseCampusCardSnapshot(source).balance,
            cents,
            reason: source,
          );
        }
      },
    );

    test(
      'extracts names, school and card numbers, and status from compact fields',
      () {
        final snapshot = parseCampusCardSnapshot(
          '姓名 张三 学号 202400001234 卡状态 正常\n卡余额 13.21元',
        );
        expect(snapshot, (
          balance: 1321,
          holderName: '张三',
          cardNumber: '202400001234',
          status: '正常',
        ));
        final alternative = parseCampusCardSnapshot(
          '持卡人姓名：\n阿依·李\n卡号:\n 2024 ＊＊＊＊ 1234\n账户状态：已挂失',
        );
        expect(alternative, (
          balance: null,
          holderName: '阿依·李',
          cardNumber: '2024****1234',
          status: '已挂失',
        ));
        expect(
          parseCampusCardSnapshot('持卡人 Alice Li\n学工号 T202400001\n状态 冻结')
              .cardNumber,
          'T202400001',
        );
      },
    );

    test(
      'discards transaction debits, times, dates and long numbers near labels',
      () {
        for (final value in [
          '-13.50',
          '−13.50',
          '¥ -13.50',
          '(13.50)',
          '2026-11-29',
          '2026 / 11 / 29',
          '2026.11.29',
          '2026年11月29日',
          '12:30',
          '12 : 30',
          '学号 202412341234',
          '13800138000',
          '138 0013 8000',
          '202413418888',
          '20241129',
        ]) {
          expect(
            parseCampusCardSnapshot('余额：\n$value').balance,
            isNull,
            reason: value,
          );
        }
        expect(
          parseCampusCardSnapshot('卡余额 -13.50\n流水 -1.23\n可用余额 0.66').balance,
          66,
        );
        expect(
          hasCampusCardData(parseCampusCardSnapshot('请输入姓名\n请输入密码\n登录')),
          isFalse,
        );
      },
    );
  });

  test(
    'authorization pages and off-site pages cannot be used as snapshots',
    () {
      final site = Uri.parse(defaultCampusCardUrl);
      for (final url in [
        'https://id.scuec.edu.cn/authserver/login?service=https%3A%2F%2Fykt.scuec.edu.cn',
        'https://id.scuec.edu.cn/',
        'https://ykt.scuec.edu.cn/AUTHSERVER/login',
        'https://ykt.scuec.edu.cn/oauth2/authorize',
        'https://ykt.scuec.edu.cn/CAS/',
        'https://ykt.scuec.edu.cn/web/#/login',
        'https://ykt.scuec.edu.cn/web/?page=login',
      ]) {
        final uri = Uri.parse(url);
        expect(isAuthenticationPage(uri, site), isTrue, reason: url);
        expect(canReadCampusCardPage(uri, site), isFalse, reason: url);
      }
      final business = Uri.parse('https://ykt.scuec.edu.cn/wechat/');
      expect(isAuthenticationPage(business, site), isFalse);
      expect(canReadCampusCardPage(business, site), isTrue);
      expect(
        canReadCampusCardPage(
          Uri.parse('https://payment.example.invalid/'),
          site,
        ),
        isFalse,
      );
      expect(
        canReadCampusCardPage(
          Uri.parse('https://ykt.scuec.edu.cn:9443/'),
          site,
        ),
        isFalse,
      );
      expect(
        canReadCampusCardPage(
          Uri.parse('http://ykt.scuec.edu.cn/wechat/'),
          site,
        ),
        isFalse,
      );
      expect(
        canReadCampusCardPage(Uri.parse('ftp://ykt.scuec.edu.cn/'), site),
        isFalse,
      );
      expect(
        canReadCampusCardPage(business, Uri.parse('http://ykt.scuec.edu.cn/')),
        isTrue,
      );
    },
  );

  test('legacy v1 URL migrates without changing schedule, preferences or scan settings', () {
    final data = CampusData.defaults(DateTime(2026, 11, 23));
    final seed = data.copyWith(
      campusCardUrl: 'https://old.example.invalid/card',
      preferences: const AppPreferences(
        themeMode: AppThemeMode.dark,
        showCountdownCard: false,
      ),
      schedule: Schedule(data.schedule.term, [
        Course(
          id: 'course-id',
          title: '大学物理',
          day: 1,
          firstSlot: 1,
          lastSlot: 2,
          firstWeek: 1,
          lastWeek: 12,
        ),
      ]),
    );
    final legacy = seed.toJson()..remove('campusCard');
    final migrated = CampusData.fromJson(jsonDecode(jsonEncode(legacy)));
    expect(migrated.toJson()..remove('campusCard'), legacy);
    expect(migrated.campusCard.url, 'https://old.example.invalid/card');
    expect(migrated.campusCard.balance, isNull);
    expect(migrated.campusCard.threshold, 2000);
  });

  test('partial snapshot preserves existing fields, zero replaces balance, and v1 round-trips', () {
    final before = CampusCardInfo(
      url: 'https://example.invalid/card',
      holderName: '张三',
      cardNumber: '202412341234',
      status: '正常',
      balance: 9000,
      threshold: 500,
      updatedAt: DateTime.utc(2026, 11, 27),
    );
    final date = DateTime.utc(2026, 11, 29, 1, 10);
    final next = before.mergeSnapshot((
      balance: 0,
      holderName: ' ',
      cardNumber: null,
      status: ' 冻结 ',
    ), date);
    expect(
      [next.holderName, next.cardNumber, next.status],
      ['张三', '202412341234', '冻结'],
    );
    expect(next.balance, 0);
    expect(next.threshold, 500);
    expect(next.isLow, isTrue);
    expect(next.updatedAt, date);
    expect(
      before.mergeSnapshot(parseCampusCardSnapshot('暂无信息'), date),
      same(before),
    );
    final data = CampusData.defaults(date).copyWith(campusCard: next);
    final backup = data.toJson()
      ..['campusCardUrl'] = 'https://unused.example.invalid';
    final restored = CampusData.fromJson(jsonDecode(jsonEncode(backup)));
    expect(restored.toJson(), data.toJson());
    expect(restored.toJson()['campusCardUrl'], next.url);
    expect(
      restored.campusCard.toJson()['updatedAt'],
      '2026-11-29T01:10:00.000Z',
    );
    expect(next.clearSnapshot().threshold, 500);
    expect(next.clearSnapshot().updatedAt, isNull);
  });

  test('diagnostics exclude card identity, balance, and configured URL', () {
    final data = CampusData.defaults(DateTime(2026, 11, 23)).copyWith(
      campusCard: CampusCardInfo(
        url: 'https://private-card.example.invalid/secret',
        holderName: '一卡通隐私姓名',
        cardNumber: '901112223333',
        balance: 234567,
        status: '已挂失',
      ),
    );
    final diagnostics = formatDiagnostics(
      const AppRuntimeInfo(
        version: '1.0.0',
        buildNumber: '1',
        packageName: 'com.linqi.campus_hub',
        platform: 'Android',
      ),
      themeMode: data.preferences.themeMode,
      courseCount: data.schedule.courses.length,
    );
    for (final part in [
      'private-card.example',
      '一卡通隐私姓名',
      '901112223333',
      '234567',
      '2345.67',
      '已挂失',
    ]) {
      expect(diagnostics, isNot(contains(part)));
    }
  });
}

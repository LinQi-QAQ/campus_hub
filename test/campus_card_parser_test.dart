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
    test('separates transitional balances in both card layouts', () {
      for (final (source, amounts) in [
        ('卡余额：0.00\n过渡余额：68.50', (0, 6850)),
        ('0.00\n电子钱包(元)\n68.50\n过渡余额(元)', (0, 6850)),
        ('68.50\n过渡余额(元)\n0.00\n卡余额(元)', (0, 6850)),
        ('过渡余额：52.30', (null, 5230)),
        ('卡余额：12.00\n过渡余额：30.00\n补贴余额：5.00\n水控余额：8.00', (1200, 3000)),
        ('0.00\n电子钱包\n68\n.50\n过渡余额', (0, 6850)),
        ('待圈存 余额（元）\n68\n.50\n元', (null, 6850)),
        ('圈存余额：15.00\n过渡余额：0.00', (null, 0)),
        ('未领余额: 2.45', (null, 245)),
        ('未入账余额: 1.25', (null, 125)),
        ('电子钱包\n0.00\n过渡余额', (null, 0)),
        ('卡余额：0.00\n过渡余额', (0, null)),
        ('过渡余额：68.50\n卡余额', (null, 6850)),
        ('卡余额\n68.50\n过渡余额\n0.00', (6850, 0)),
      ]) {
        final snapshot = parseCampusCardSnapshot(source);
        expect(
          (snapshot.balance, snapshot.pendingBalance),
          amounts,
          reason: source,
        );
        expect(hasCampusCardData(snapshot), isTrue, reason: source);
      }
    });

    test(
      'rejects failures and unrelated amounts for the transitional balance',
      () {
        for (final source in [
          '过渡余额 查询失败 0.00',
          '8.50\n待圈存余额\n获取失败',
          '圈存余额 加载失败',
          '过渡余额 -12.50',
          '-13\n.50\n过渡余额',
          '过渡余额：1234567',
          '123456\n未领余额',
          '学号 3412\n过渡余额',
          '12:30\n过渡余额',
          '2026.11.29\n过渡余额',
          '过渡余额\n2026\n.11\n.29',
          '补贴余额：20.00\n过渡余额',
          '过渡余额\n20.00\n补贴余额',
          '水控余额 1.00\n冻结余额 8.50\n电费余额 9.00',
          '充值 过渡余额：32.00',
        ]) {
          final snapshot = parseCampusCardSnapshot(source);
          expect(snapshot.pendingBalance, isNull, reason: source);
          expect(snapshot.balance, isNull, reason: source);
        }
      },
    );

    test(
      'extracts the main wallet without taking adjacent secondary balances',
      () {
        for (final (source, cents) in [
          ('68.50\n电子钱包(元)\n0.00\n过渡余额(元)', 6850),
          ('过渡余额：0.00\n补贴余额：0.00\n电子钱包：45.20', 4520),
          ('过渡余额：12.00\n水控余额：5.00', null),
          ('电费 钱包余额 1.00\n充值 卡余额 0.00\n主钱包余额 33.20', 3320),
          ('128.00元\n校园卡余额', 12800),
          ('¥ 68.50\n卡余额(元)', 6850),
          ('0.00\n补贴余额\n88.65\n卡余额', 8865),
          ('卡余额\n68.50\n过渡余额\n0.00', 6850),
          ('过渡余额:\n0.00\n电子钱包', null),
          ('电子钱包\n0.00\n过渡余额', null),
          ('8.50\n卡余额 查询失败 0.00', null),
        ]) {
          expect(
            parseCampusCardSnapshot(source).balance,
            cents,
            reason: source,
          );
        }
      },
    );

    test('normalizes split decimals and refuses identity, failure and time noise above labels', () {
      final snapshot = parseCampusCardSnapshot(
        '姓名 王小明\n学号 20240001\n88.65\n卡余额',
      );
      expect(snapshot.cardNumber, '20240001');
      expect(snapshot.balance, 8865);
      for (final source in [
        '卡余额\n68\n.50\n元',
        '68\n.50\n电子钱包',
        '68 .50\n普通钱包',
      ]) {
        expect(parseCampusCardSnapshot(source).balance, 6850, reason: source);
      }
      for (final source in [
        '姓名 王小明\n学号 20240001\n卡余额',
        '学号 1234\n卡余额',
        '13800138000\n卡内余额',
        '123456\n校园卡余额',
        '12:30\n卡余额',
        '-13\n.50\n卡余额',
        '2026.11.29\n电子钱包余额',
        '卡余额\n2026\n.11\n.29',
        '卡余额 查询失败 0.00',
        '电子钱包\n获取失败\n0.00',
        '余额 加载失败 0.00',
      ]) {
        expect(parseCampusCardSnapshot(source).balance, isNull, reason: source);
      }
    });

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
          pendingBalance: null,
          holderName: '张三',
          cardNumber: '202400001234',
          status: '正常',
        ));
        final alternative = parseCampusCardSnapshot(
          '持卡人姓名：\n阿依·李\n卡号:\n 2024 ＊＊＊＊ 1234\n账户状态：已挂失',
        );
        expect(alternative, (
          balance: null,
          pendingBalance: null,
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
    expect(migrated.campusCard.pendingBalance, isNull);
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
      pendingBalance: null,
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

  test('calculates low balance from the sum of the recorded amounts', () {
    for (final (balance, pending, total, isLow) in [
      (null, null, null, false),
      (1000, null, 1000, true),
      (null, 0, 0, true),
      (null, 6850, 6850, false),
      (0, 6850, 6850, false),
      (500, 1000, 1500, true),
      (500, 1500, 2000, true),
      (500, 1501, 2001, false),
    ]) {
      final card = CampusCardInfo(balance: balance, pendingBalance: pending);
      expect(card.totalBalance, total);
      expect(card.isLow, isLow);
    }
    expect(() => CampusCardInfo(pendingBalance: -1), throwsFormatException);
  });

  test(
    'round-trips transitional balance and loads backups without that field',
    () {
      final date = DateTime.utc(2026, 12, 2);
      final original = CampusCardInfo(balance: 500, pendingBalance: 6850);
      final data = CampusData.defaults(date).copyWith(campusCard: original);
      final restored = CampusData.fromJson(
        jsonDecode(jsonEncode(data.toJson())),
      );
      expect(restored.campusCard.toJson(), original.toJson());
      expect(
        restored.campusCard.withSettings(threshold: 900).pendingBalance,
        6850,
      );
      final oldBackup = data.toJson()
        ..['campusCard'] = (original.toJson()..remove('pendingBalance'));
      final old = CampusData.fromJson(jsonDecode(jsonEncode(oldBackup)))
          .campusCard;
      expect(old.balance, 500);
      expect(old.pendingBalance, isNull);
      expect(old.totalBalance, 500);

      final missing = parseCampusCardSnapshot('卡余额：10.00');
      final pendingOnly = parseCampusCardSnapshot('过渡余额：0.00');
      final updated = original.mergeSnapshot(missing, date);
      expect(updated.pendingBalance, 6850);
      final zero = updated.mergeSnapshot(pendingOnly, date);
      expect(zero.balance, 1000);
      expect(zero.pendingBalance, 0);
      expect(zero.clearSnapshot().pendingBalance, isNull);
    },
  );

  test('the automatic refresh setting survives edits and old backups', () {
    final original = CampusCardInfo(autoRefreshOnLaunch: false, balance: 500);
    final stored = original.toJson();
    expect(stored['autoRefreshOnLaunch'], isFalse);
    expect(
      CampusCardInfo.fromJson(
        stored,
        legacyUrl: defaultCampusCardUrl,
      ).autoRefreshOnLaunch,
      isFalse,
    );
    final legacy = {...stored}..remove('autoRefreshOnLaunch');
    for (final input in [
      legacy,
      {...legacy, 'autoRefreshOnLaunch': 'false'},
    ]) {
      expect(
        CampusCardInfo.fromJson(
          input,
          legacyUrl: defaultCampusCardUrl,
        ).autoRefreshOnLaunch,
        isTrue,
      );
    }
    expect(original.clearSnapshot().autoRefreshOnLaunch, isFalse);
    expect(original.withSettings(threshold: 100).autoRefreshOnLaunch, isFalse);
    final merged = original.mergeSnapshot(
      parseCampusCardSnapshot('卡余额：1.00'),
      DateTime.utc(2026, 12, 2),
    );
    expect(merged.balance, 100);
    expect(merged.autoRefreshOnLaunch, isFalse);
    expect(
      original.withSettings(autoRefreshOnLaunch: true).autoRefreshOnLaunch,
      isTrue,
    );
  });

  test('diagnostics exclude card identity, balance, and configured URL', () {
    final data = CampusData.defaults(DateTime(2026, 11, 23)).copyWith(
      campusCard: CampusCardInfo(
        url: 'https://private-card.example.invalid/secret',
        holderName: '一卡通隐私姓名',
        cardNumber: '901112223333',
        balance: 234567,
        pendingBalance: 789123,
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
      '789123',
      '7891.23',
      '已挂失',
    ]) {
      expect(diagnostics, isNot(contains(part)));
    }
  });
}

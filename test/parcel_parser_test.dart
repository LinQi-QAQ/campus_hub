import 'package:campus_hub/features/parcels/parcel_models.dart';
import 'package:campus_hub/features/parcels/parcel_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const parser = ParcelParser();

  test('菜鸟 multi-code pickup extracts the dynamic station and normalizes fullwidth input', () {
    const message = '【菜鸟】中通包裹已到南区紫荆三栋驿站，请凭取件码１２－３－４０５８、12-3-4059领取。';
    final result = parser.parse(message);
    expect(result.map((item) => item.code), ['12-3-4058', '12-3-4059']);
    expect(result.map((item) => item.station).toSet(), {'南区紫荆三栋驿站'});
    expect(result.first.carrier, '菜鸟');
    expect(result.first.snippet.length, lessThanOrEqualTo(120));
    expect(parser.parse('取件码: 1-2-304, 1-2-305').map((item) => item.code), [
      '1-2-304',
      '1-2-305',
    ]);
  });

  const samples = [
    (
      text: '【丰巢】包裹已放入北区图书馆丰巢快递柜，请凭开柜码:808613领取',
      code: '808613',
      station: '北区图书馆丰巢快递柜',
      brand: '丰巢',
    ),
    (
      text: '【顺丰】包裹到达南区风雨操场快递点，取件密码 912356',
      code: '912356',
      station: '南区风雨操场快递点',
      brand: '顺丰',
    ),
    (
      text: '【京东快递】包裹位于北区新体育馆京东派，取货码 A3-2-108',
      code: 'A3-2-108',
      station: '北区新体育馆京东派',
      brand: '京东',
    ),
    (
      text: '【兔喜生活】已到南区二食堂兔喜代收点请凭 B12-08 取件',
      code: 'B12-08',
      station: '南区二食堂兔喜代收点',
      brand: '兔喜',
    ),
    (
      text: '【妈妈驿站】包裹存放于北区银杏妈妈驿站免费存放，凭码 2-1045',
      code: '2-1045',
      station: '北区银杏妈妈驿站',
      brand: '妈妈驿站',
    ),
    (
      text: '【拼多多】商品已到，地址：南区七号自提点，提货码 W3122',
      code: 'W3122',
      station: '南区七号自提点',
      brand: '拼多多',
    ),
    (
      text: '【多多买菜】商品已到，提货码 091475',
      code: '091475',
      station: '多多买菜',
      brand: '多多买菜',
    ),
  ];
  for (final sample in samples) {
    test('parses ${sample.brand} with an arbitrary pickup station', () {
      final item = parser.parse(sample.text).single;
      expect(
        (item.code, item.station, item.carrier),
        (sample.code, sample.station, sample.brand),
      );
    });
  }

  test('rejects sensitive prompts, ordinary messages, phone numbers, tracking numbers and timestamps', () {
    const rejected = [
      '【菜鸟】登录确认，验证码 123456，五分钟内有效',
      '【银行】扣款 1234 元，余额 56898，密码 567812',
      '付款校验码 314159，动态密码 001234',
      '你的京东订单已扣款，提货码是20261201',
      '今晚 1900 帮我打电话 13812345678',
      '路过南区综合驿站，教室 B12-08 楼上等见',
      '【菜鸟】包裹已到，联系电话 13812345678，运单 JD123456789012',
      '【顺丰】取件码 13812345678，提货码 123456789012',
      '【丰巢】取件码 20261201，开柜码 2026120112',
      '【兔喜】北区驿站已到，取件码 1234:56，日期 2026-12-01',
      '【兔喜】物流单号 ZTO12345678901，快递柜地址 A3-2-108宿舍旁',
    ];
    for (final text in rejected) {
      expect(parser.parse(text), isEmpty, reason: text);
    }
    final item = parser.parse('通知【另一个业务】取件码 W31826').single;
    expect(item.station, unknownParcelStation);
  });

  test('custom rules run first with named groups, dedup and safe failure', () {
    const invalid = CustomParcelRule(
      id: 'bad',
      name: '不正确的规则',
      codePattern: '(',
    );
    const hostile = CustomParcelRule(
      id: 'nested',
      name: '重复组',
      codePattern: r'(a+)+$',
    );
    const valid = CustomParcelRule(
      id: 'custom',
      name: '自提凭证',
      codePattern: r'取件码:\s*(?<code>[A-Z]\d{4})',
      stationPattern: r'服务台=(?<station>[\u4e00-\u9fff]{2,12})',
    );
    final result = parser.parse(
      '领取通知 服务台=南区东门 取件码: X1234',
      rules: [invalid, hostile, valid],
    );
    expect(result.single.code, 'X1234');
    expect(result.single.station, '南区东门');
    expect(
      compileParcelRule(r'取件码\s*([0-9]{4,10})').hasMatch('取件码12345'),
      isTrue,
    );
    expect(() => compileParcelRule(r'(a+)+$'), throwsFormatException);
    expect(
      parser.parse(
        '验证码 123456',
        rules: [
          const CustomParcelRule(
            id: 'otp',
            name: '不得识别验证码',
            codePattern: r'(\d{6})',
          ),
        ],
      ),
      isEmpty,
    );
    expect(
      parser
          .parse('领取通知 服务台=南区东门 取件码: X1234', rules: [valid.withEnabled(false)])
          .single
          .station,
      unknownParcelStation,
    );
  });
}

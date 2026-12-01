import 'parcel_models.dart';

final _codeCue = RegExp(
  r'(?:取件码|取货码|提货码|开箱码|开柜码|提取码|凭码|取件密码|密码)\s*[:：=为是]?\s*[【「『（("\[\s]*',
);
final _codedDelivery = RegExp(r'取件码|取货码|提货码|开箱码|开柜码|提取码|凭码|取件密码');
final _sensitive = RegExp(
  r'验证码|校验码|动态码|动态密码|支付密码|登录确认|登录验证|扣款|余额|消费通知|转账|交易成功',
);
final _pickupContext = RegExp(
  r'驿站|快递柜|智能柜|代收点|自提点|京东派|丰巢|兔喜|近邻宝|快递点|包裹|快递|菜鸟|多多买菜',
);
final _arrival = RegExp(r'已到|到达|存放|放入|领取|取件|取货|自提|代收');
final _signature = RegExp(r'^\s*【([^】]{2,24})】');
final _address = RegExp(
  r'(?:存放于|存放在|已送达|地址|到达|已到|放入|位于|送至|送达|暂存于|存于|请到|前往|已放至|已在)'
  r'\s*[:：]?\s*([^,，。；;\n!！?？]{2,70})',
);
final _atAddress = RegExp(r'在\s*([^,，。；;\n!！?？]{2,70})');
final _stationType = RegExp(
  r'驿站|快递柜|智能柜|代收点|自提点|服务站|京东派|菜鸟|丰巢|兔喜|近邻宝|快递点|南区|北区',
);
final _stationTail = RegExp(r'请凭|请使用|请及时|凭|领取|取件码|取货码|提货码|免费存放|营业时间|取走|取件$');
const _compound = r'[A-Za-z0-9]{1,6}(?:\s*-\s*[A-Za-z0-9]{1,6}){1,3}';
final _firstCode = RegExp('^(?:$_compound|[A-Za-z0-9]{4,10})(?![A-Za-z0-9-])');
final _series = RegExp(
  '^\\s*(?:[,，、/]|和|及)\\s*($_compound|[A-Za-z0-9]{4,10})(?![A-Za-z0-9-])',
);
final _shelf = RegExp('(?:凭|货架)\\s*($_compound)(?![A-Za-z0-9-])');
final _date = RegExp(
  r'(?<!\d)(?:19|20)\d{2}[-./]\d{1,2}(?:[-./]\d{1,2})?(?!\d)|(?<!\d)\d{1,2}-\d{1,2}(?=\s+\d{1,2}:\d{2})',
);
final _timestamp = RegExp(
  r'^(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])(?:[01]\d|2[0-3])?$',
);
final _trailingTime = RegExp(r'^\s*[:：]\d{2}\b');
final _compact = RegExp(r'\s+');
final _url = RegExp(r'https?://[^\s，。！；]+', caseSensitive: false);
final _longNumber = RegExp(
  r'(?<![A-Za-z0-9])[A-Za-z]{0,5}\d{11,}(?![A-Za-z0-9])',
);

const _brands = <String, String>{
  '妈妈驿站': '妈妈驿站',
  '兔喜': '兔喜',
  '多多买菜': '多多买菜',
  '拼多多': '拼多多',
  '菜鸟': '菜鸟',
  '丰巢': '丰巢',
  '顺丰': '顺丰',
  '中通': '中通',
  '圆通': '圆通',
  '申通': '申通',
  '韵达': '韵达',
  '极兔': '极兔',
  '邮政': '邮政',
  'EMS': '邮政/EMS',
  '京东': '京东',
  '德邦': '德邦',
};
const _stationPlatforms = <String, String>{
  '妈妈驿站': '妈妈驿站',
  '兔喜生活': '兔喜生活',
  '兔喜': '兔喜',
  '丰巢': '丰巢',
  '菜鸟': '菜鸟驿站',
  '京东': '京东快递',
  '顺丰': '顺丰',
  '多多买菜': '多多买菜',
  '拼多多': '拼多多',
};

class ParcelParser {
  const ParcelParser();

  List<ParsedParcel> parse(
    String input, {
    ParcelSource source = ParcelSource.clipboard,
    String? sourceLabel,
    DateTime? receivedAt,
    List<CustomParcelRule> rules = const [],
  }) {
    final text = normalizeParcelText(parcelTextLimit(input, 1200));
    if (text.isEmpty) return const [];
    final strong = _pickupContext.hasMatch(text) && _arrival.hasMatch(text);
    final sensitive = _sensitive.hasMatch(text);
    if (sensitive && !(strong && _codedDelivery.hasMatch(text))) {
      return const [];
    }
    final signature = _signature.firstMatch(text)?.group(1) ?? '';
    final carrier = _identified(_brands, signature, text);
    final station = _findStation(text, signature);
    final result = <(String, String), ParsedParcel>{};
    final customCodes = <String>{};
    void add(String rawCode, String rawStation, {bool custom = false}) {
      final code = normalizeParcelCode(rawCode);
      if (!isParcelCode(code) || _timestamp.hasMatch(code)) return;
      if (!custom && customCodes.contains(code)) return;
      final station = _cleanStation(rawStation);
      if (custom) customCodes.add(code);
      result.putIfAbsent(
        (code, station),
        () => ParsedParcel(
          code: code,
          station: station,
          carrier: carrier,
          source: source,
          sourceLabel:
              sourceLabel ??
              switch (source) {
                ParcelSource.notification => '快递通知',
                ParcelSource.clipboard => '剪贴板',
                ParcelSource.manual => '手动',
              },
          snippet: [
            station,
            if (carrier.isNotEmpty) carrier,
            '取件码 $code',
          ].join(' · '),
          receivedAt: receivedAt,
        ),
      );
    }

    // Restrict custom matching to a short prefix and a bounded expression.
    final customText = parcelTextLimit(
      text.replaceAll(_url, ' ').replaceAll(_longNumber, ' '),
      260,
    );
    if (!sensitive) {
      for (final rule in rules.where((entry) => entry.enabled).take(20)) {
        try {
          final pattern = compileParcelRule(rule.codePattern);
          final mapped = rule.stationPattern.trim().isEmpty
              ? station
              : _capture(
                      compileParcelRule(rule.stationPattern)
                          .firstMatch(customText),
                      'station',
                    ) ??
                    station;
          for (final match in pattern.allMatches(customText).take(20)) {
            final code = _capture(match, 'code');
            if (code != null) add(code, mapped, custom: true);
          }
        } on FormatException {
          // Old backups may contain rules that the current validator rejects.
        }
      }
    }

    if (_codedDelivery.hasMatch(text) || strong) {
      for (final cue in _codeCue.allMatches(text)) {
        if (cue[0]!.startsWith('密码') && (sensitive || !strong)) continue;
        final tail = text.substring(cue.end);
        final first = _firstCode.firstMatch(tail);
        if (first == null ||
            _trailingTime.hasMatch(tail.substring(first.end))) {
          continue;
        }
        add(first[0]!, station);
        var offset = first.end;
        while (offset < tail.length) {
          final next = _series.firstMatch(tail.substring(offset));
          if (next == null ||
              _trailingTime.hasMatch(tail.substring(offset + next.end))) {
            break;
          }
          add(next[1]!, station);
          offset += next.end;
        }
      }
    }

    if (strong && !sensitive) {
      final withoutPrivateFields = text
          .replaceAll(_url, ' ')
          .replaceAll(_longNumber, ' ')
          .replaceAll(_date, ' ');
      for (final candidate in _shelf.allMatches(withoutPrivateFields)) {
        add(candidate[1]!, station);
        var offset = candidate.end;
        while (offset < withoutPrivateFields.length) {
          final next = _series.firstMatch(
            withoutPrivateFields.substring(offset),
          );
          if (next == null) break;
          add(next[1]!, station);
          offset += next.end;
        }
      }
    }
    return result.values.toList(growable: false);
  }
}

final _nonAtom = RegExp(
  r'\\[1-9]|\\k<|\(\?(?!:|<[A-Za-z][A-Za-z0-9_]*>)|\)[+*?{]',
);
final _atomTokens = RegExp(
  r'\\.|\[(?:\\.|[^\]\\])*\]|\{(\d+)(?:,(\d*))?\}|[+*?|]',
);
final _groupPrefix = RegExp(r'\(\?(?::|<[A-Za-z][A-Za-z0-9_]*>)');

RegExp compileParcelRule(String input) {
  final expression = input.trim();
  if (expression.isEmpty || expression.length > 160) {
    throw const FormatException('正则需填写 1–160 个字符');
  }
  if (_nonAtom.hasMatch(expression)) {
    throw const FormatException('请使用普通捕获组，避免重复组、环视或反向引用');
  }
  final tokens = _atomTokens.allMatches(
    expression.replaceAll(_groupPrefix, '('),
  );
  var variable = 0;
  var alternatives = 0;
  for (final token in tokens) {
    switch (token[0]!) {
      case '+' || '*' || '?':
        variable++;
      case '|':
        alternatives++;
      default:
        if (token[1] case final first?) {
          final min = int.tryParse(first);
          final upperBound = token[2];
          final max = upperBound == null || upperBound.isEmpty
              ? min
              : int.tryParse(upperBound);
          if (min == null || max == null || min > 120 || max > 120) {
            throw const FormatException('正则重复次数最多 120 次');
          }
          if (upperBound != null && (upperBound.isEmpty || min != max)) {
            variable++;
          }
        }
    }
  }
  if (variable > 2 || alternatives > 5) {
    throw const FormatException('请减少可变重复和分支');
  }
  try {
    return RegExp(expression, caseSensitive: false, unicode: true);
  } on FormatException {
    throw const FormatException('正则表达式格式无效');
  }
}

String? _capture(RegExpMatch? match, String name) {
  if (match == null) return null;
  return match.groupNames.contains(name)
      ? match.namedGroup(name)
      : match[match.groupCount == 0 ? 0 : 1];
}

String _identified(Map<String, String> brands, String signature, String body) {
  for (final text in [signature.toUpperCase(), body.toUpperCase()]) {
    for (final entry in brands.entries) {
      if (text.contains(entry.key)) return entry.value;
    }
  }
  return '';
}

String _findStation(String text, String signature) {
  for (final expression in [_address, _atAddress]) {
    for (final match in expression.allMatches(text)) {
      final candidate = _cleanStation(match[1]!);
      if (_stationType.hasMatch(candidate) &&
          candidate != unknownParcelStation) {
        return candidate;
      }
    }
  }
  if (signature.isNotEmpty &&
      _stationType.hasMatch(signature) &&
      signature != '菜鸟') {
    return _cleanStation(signature);
  }
  final platform = _identified(_stationPlatforms, signature, text);
  return platform.isEmpty ? unknownParcelStation : platform;
}

String _cleanStation(String raw) {
  final station = raw
      .split(_stationTail)
      .first
      .replaceAll(RegExp(r'^[\s【「『"“(（]+|[\s】」』"”()（）:：,，。]+$'), '')
      .replaceAll(_compact, ' ');
  if (station.runes.length < 2) return unknownParcelStation;
  return parcelTextLimit(station, 24);
}

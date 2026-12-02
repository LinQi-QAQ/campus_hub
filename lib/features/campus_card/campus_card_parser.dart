import 'dart:math';

typedef CampusCardSnapshot = ({
  int? balance,
  int? pendingBalance,
  String? holderName,
  String? cardNumber,
  String? status,
});

const campusCardTextLimit = 80000;
const campusCardAuthRoutePattern =
    r'(^|[/#])(?:authserver|login|log-in|signin|sign-in|oauth2?|cas|sso)(?:$|[/._?;#-])';
const campusCardRouteSelectors = ['action', 'view', 'page'];

const _balances = [
  '校园卡余额',
  '电子钱包余额',
  '主钱包余额',
  '卡内余额',
  '卡余额',
  '账户余额',
  '钱包余额',
  '可用余额',
  '当前余额',
  '电子钱包',
  '主钱包',
  '普通钱包',
  '余额',
];
const _pendingBalances = ['过渡余额', '待圈存余额', '未领余额', '未入账余额', '圈存余额'];
const _moneyLabels = {..._balances, ..._pendingBalances};
const _names = ['持卡人姓名', '持卡人', '姓名'];
const _numbers = ['学工号', '学号', '卡号'];
const _statuses = ['账户状态', '卡状态', '状态'];
const _horizontalSpace = r'[ \t\u00a0\u3000]';
final _horizontalSpaces = RegExp('$_horizontalSpace+');
final _pendingLabelPatterns = _pendingBalances.map(
  (label) => label.replaceFirst('余额', '$_horizontalSpace*余额'),
);
final _labels = RegExp(
  '(${[..._pendingLabelPatterns, ..._balances, ..._names, ..._numbers, ..._statuses].join('|')})(?:$_horizontalSpace*\\(\\s*元\\s*\\))?',
);
final _secondary = RegExp(
  r'(?:过渡|待圈存|圈存|未领|未入账|补贴|副|冻结|水控|电控|电费|网费|专户|上次|原|消费|充值|交易)[ \t\u00a0\u3000]*$',
);
final _lineBreak = RegExp(r'[\r\n\u2028\u2029]');
final _fieldSeparators = RegExp(r'^[\s\u00a0\u3000:=]+');
final _failedBalance = RegExp(r'查询失败|获取失败|加载失败');
final _splitDecimal = RegExp(
  r'(?<=\d)[\s\u00a0\u3000]+\.(?=\d{1,2}(?=$|[\s元(])(?!\s*\.\s*\d))',
);
final _brokenNumberContinuation = RegExp(r'^[\s\u00a0\u3000]*[./:-]\s*\d');
final _amount = RegExp(
  r'^(?:(?:¥|￥|人民币|CNY|RMB)\s*)?((?:\d{1,3}(?:,\d{3})+|\d{1,7})(?:\.\d{1,2})?)(?![\d.,:/年月日时分秒-])',
  caseSensitive: false,
);
final _name = RegExp(r"^[\p{L}·•.'’ -]+$", unicode: true);
final _placeholder = RegExp(r'^(?:请|密码|认证|登录|不能为空|未填写|用户|姓名|持卡人|个人信息)');
final _number = RegExp(r'^[0-9A-Za-z*×-]{3,32}$');
final _status = RegExp(
  r'^(?:正常使用|未激活|已激活|已挂失|已冻结|已停用|已注销|已锁定|已过期|正常|挂失|冻结|停用|注销|锁定|过期|有效|无效|异常)(?=$|[\s，。,:：;；])',
);

CampusCardSnapshot parseCampusCardSnapshot(String visibleText) {
  final bounded = visibleText.length > campusCardTextLimit
      ? visibleText.substring(0, campusCardTextLimit)
      : visibleText;
  final normalized = bounded.replaceAllMapped(RegExp(r'[０-９（）：，．－−﹣＊]'), (
    match,
  ) {
    final ch = match[0]!;
    return switch (ch) {
      '（' => '(',
      '）' => ')',
      '：' => ':',
      '，' => ',',
      '．' => '.',
      '－' || '−' || '﹣' => '-',
      '＊' => '*',
      _ => String.fromCharCode(ch.codeUnitAt(0) - 0xfee0),
    };
  });
  final text = normalized.replaceAll(_splitDecimal, '.');
  final fields = _labels.allMatches(text).map((match) {
    final label = match[1]!.replaceAll(_horizontalSpaces, '');
    final prefixStart = max(0, match.start - 32);
    final prefix = _moneyLabels.contains(label)
        ? _secondary.firstMatch(text.substring(prefixStart, match.start))
        : null;
    return (
      label: label,
      start: prefix == null ? match.start : prefixStart + prefix.start,
      end: match.end,
      secondary: prefix != null,
    );
  }).toList();
  final after = [
    for (final (index, field) in fields.indexed)
      _firstFieldLine(
        text,
        field.end,
        min(
          field.end + 192,
          index + 1 < fields.length ? fields[index + 1].start : text.length,
        ),
      ),
  ];
  final before = [
    for (final (index, field) in fields.indexed)
      _moneyLabels.contains(field.label)
          ? _lastFieldLine(
              text,
              max(
                0,
                max(field.start - 64, index > 0 ? fields[index - 1].end : 0),
              ),
              field.start,
            )
          : null,
  ];

  int? forwardBalance(int index) {
    final value = after[index];
    if (value == null || _failedBalance.hasMatch(value.text)) return null;
    // A line-broken date or time can otherwise look like a whole amount.
    final next = index + 1 < fields.length
        ? fields[index + 1].start
        : text.length;
    if (_brokenNumberContinuation.hasMatch(
      text.substring(value.end, min(value.end + 64, next)),
    )) {
      return null;
    }
    return _parseBalance(
      value.text,
      rejectLongInteger: _pendingBalances.contains(fields[index].label),
    );
  }

  bool boundToLabel(int index) {
    final value = after[index];
    if (value == null) return false;
    final separator = text.substring(fields[index].end, value.start);
    final firstLine = separator.split(_lineBreak).first;
    return !_lineBreak.hasMatch(separator) ||
        firstLine.contains(':') ||
        firstLine.contains('=');
  }

  bool belongsToFollowingLabel(int index, {required bool hasReverse}) {
    if (index + 1 >= fields.length || boundToLabel(index)) return false;
    final current = fields[index];
    final next = fields[index + 1];
    final value = after[index];
    if (value == null ||
        !_moneyLabels.contains(next.label) ||
        boundToLabel(index + 1) ||
        _parseBalance(value.text, standalone: true) == null) {
      return false;
    }
    // An isolated amount between two labels can head the next card.
    // With no amount above the current label, keep forward parsing except
    // when that would assign an otherwise unclaimed subsidiary balance.
    return hasReverse ||
        ((next.secondary ||
                (_balances.contains(current.label) &&
                    _pendingBalances.contains(next.label))) &&
            forwardBalance(index + 1) == null);
  }

  int? reverseBalance(int index) {
    final candidate = before[index];
    if (candidate == null) return null;
    final cents = _parseBalance(candidate.text, standalone: true);
    if (cents == null ||
        index == 0 ||
        after[index - 1]?.start != candidate.start) {
      return cents;
    }
    final previous = fields[index - 1];
    if (_numbers.contains(previous.label) &&
        _number.hasMatch(candidate.text.replaceAll(RegExp(r'\s+'), ''))) {
      return null;
    }
    if (_moneyLabels.contains(previous.label) &&
        forwardBalance(index - 1) != null &&
        !belongsToFollowingLabel(
          index - 1,
          hasReverse:
              _parseBalance(before[index - 1]?.text ?? '', standalone: true) !=
              null,
        )) {
      return null;
    }
    return cents;
  }

  int? balanceAt(int index) {
    final following = after[index];
    if (following != null && _failedBalance.hasMatch(following.text)) {
      return null;
    }
    final forward = forwardBalance(index);
    final reverse = reverseBalance(index);
    if (forward == null) return reverse;
    return belongsToFollowingLabel(index, hasReverse: reverse != null)
        ? reverse
        : forward;
  }

  final balances = <String, int>{};
  final values = <String, List<String>>{};
  for (final (index, field) in fields.indexed) {
    if (_moneyLabels.contains(field.label)) {
      if (!field.secondary && !balances.containsKey(field.label)) {
        final cents = balanceAt(index);
        if (cents != null) balances[field.label] = cents;
      }
    } else if (after[index] case final line?) {
      (values[field.label] ??= []).add(line.text);
    }
  }

  T? first<T>(List<String> labels, T? Function(String) parse) {
    for (final label in labels) {
      for (final value in values[label] ?? const <String>[]) {
        final found = parse(value);
        if (found != null) return found;
      }
    }
    return null;
  }

  return (
    balance: _balances.map((label) => balances[label]).nonNulls.firstOrNull,
    pendingBalance: _pendingBalances
        .map((label) => balances[label])
        .nonNulls
        .firstOrNull,
    holderName: first(
      _names,
      (value) =>
          value.runes.length <= 40 &&
              _name.hasMatch(value) &&
              !_placeholder.hasMatch(value)
          ? value
          : null,
    ),
    cardNumber: first(_numbers, (value) {
      final compact = value.replaceAll(RegExp(r'\s+'), '');
      return _number.hasMatch(compact) && RegExp(r'\d').hasMatch(compact)
          ? compact
          : null;
    }),
    status: first(_statuses, (value) => _status.firstMatch(value)?[0]),
  );
}

typedef _FieldLine = ({String text, int start, int end});

_FieldLine? _firstFieldLine(String text, int start, int end) {
  final section = text.substring(start, end);
  final offset = _fieldSeparators.firstMatch(section)?.end ?? 0;
  final first = section.substring(offset).split(_lineBreak).first.trimRight();
  if (first.isEmpty) return null;
  return (
    text: first,
    start: start + offset,
    end: start + offset + first.length,
  );
}

_FieldLine? _lastFieldLine(String text, int start, int end) {
  final section = text.substring(start, end).trimRight();
  final offset = section.lastIndexOf(_lineBreak) + 1;
  final untrimmed = section.substring(offset);
  final last = untrimmed.trimLeft();
  if (last.isEmpty) return null;
  return (
    text: last,
    start: start + offset + untrimmed.length - last.length,
    end: start + section.length,
  );
}

int? _parseBalance(
  String text, {
  bool standalone = false,
  bool rejectLongInteger = false,
}) {
  final match = _amount.firstMatch(text);
  if (match == null) return null;
  if (RegExp(r'^(?:\s+|\s*[-/:年月日时分秒]\s*)\d')
      .hasMatch(text.substring(match.end))) {
    return null;
  }
  final parts = match[1]!.replaceAll(',', '').split('.');
  final whole = parts.first;
  if (whole.length > 7 ||
      ((standalone || rejectLongInteger) &&
          parts.length == 1 &&
          whole.length >= 6) ||
      (standalone &&
          !const {'', '元', '(元)'}.contains(text.substring(match.end).trim()))) {
    return null;
  }
  final fraction = parts.length == 2 ? parts.last.padRight(2, '0') : '00';
  return int.parse(whole) * 100 + int.parse(fraction);
}

bool hasCampusCardData(CampusCardSnapshot snapshot) =>
    snapshot.balance != null ||
    snapshot.pendingBalance != null ||
    snapshot.holderName?.trim().isNotEmpty == true ||
    snapshot.cardNumber?.trim().isNotEmpty == true ||
    snapshot.status?.trim().isNotEmpty == true;

bool isAuthenticationPage(Uri currentUri, Uri configuredSite) {
  final host = currentUri.host.toLowerCase();
  if (host == 'id.scuec.edu.cn' || host.endsWith('.id.scuec.edu.cn')) {
    return true;
  }
  if (host != configuredSite.host.toLowerCase() &&
      const {'id', 'auth', 'sso', 'login'}.contains(host.split('.').first)) {
    return true;
  }
  final segment = RegExp(campusCardAuthRoutePattern, caseSensitive: false);
  try {
    final path = Uri.decodeComponent(currentUri.path);
    final fragment = Uri.decodeComponent(currentUri.fragment);
    return segment.hasMatch(path) ||
        segment.hasMatch(fragment) ||
        _hasAuthSelector(currentUri.query, segment);
  } on FormatException {
    return true;
  }
}

bool _hasAuthSelector(String query, RegExp segment) {
  for (final part in query.split('&')) {
    final separator = part.indexOf('=');
    if (separator == -1) continue;
    final key = Uri.decodeQueryComponent(part.substring(0, separator))
        .toLowerCase();
    if (campusCardRouteSelectors.contains(key) &&
        segment.hasMatch(
          Uri.decodeQueryComponent(part.substring(separator + 1)),
        )) {
      return true;
    }
  }
  return false;
}

bool canReadCampusCardPage(Uri current, Uri configuredSite) {
  if (!const {'http', 'https'}.contains(current.scheme) ||
      !const {'http', 'https'}.contains(configuredSite.scheme) ||
      current.host.isEmpty ||
      isAuthenticationPage(current, configuredSite) ||
      current.userInfo.isNotEmpty ||
      current.host != configuredSite.host) {
    return false;
  }
  return current.origin == configuredSite.origin ||
      (current.scheme == 'https' &&
          current.port == 443 &&
          configuredSite.scheme == 'http' &&
          configuredSite.port == 80);
}

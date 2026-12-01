typedef CampusCardSnapshot = ({
  int? balance,
  String? holderName,
  String? cardNumber,
  String? status,
});

const campusCardTextLimit = 80000;
const campusCardAuthRoutePattern =
    r'(^|[/#])(?:authserver|login|log-in|signin|sign-in|oauth2?|cas|sso)(?:$|[/._?;#-])';

const _balances = ['卡余额', '账户余额', '主钱包余额', '主钱包', '可用余额', '当前余额', '余额'];
const _names = ['持卡人姓名', '持卡人', '姓名'];
const _numbers = ['学工号', '学号', '卡号'];
const _statuses = ['账户状态', '卡状态', '状态'];
final _labels = RegExp(
  '(${[..._balances, ..._names, ..._numbers, ..._statuses].join('|')})(?:[ \\t]*\\(\\s*元\\s*\\))?',
);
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
  final text = bounded.replaceAllMapped(RegExp(r'[０-９（）：，．－−﹣＊]'), (match) {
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
  final matches = _labels.allMatches(text).toList();
  final values = <String, List<String>>{};
  for (final (index, match) in matches.indexed) {
    final next = index + 1 < matches.length
        ? matches[index + 1].start
        : text.length;
    final end = next < match.end + 192 ? next : match.end + 192;
    final value = text
        .substring(match.end, end)
        .replaceFirst(RegExp(r'^[\s\u00a0\u3000:=]+'), '')
        .split(RegExp(r'[\r\n\u2028\u2029]'))
        .first
        .trim();
    if (value.isNotEmpty) (values[match[1]!] ??= []).add(value);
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
    balance: first(_balances, _parseBalance),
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

int? _parseBalance(String text) {
  final match = _amount.firstMatch(text);
  if (match == null) return null;
  if (RegExp(r'^(?:\s+|\s*[-/:年月日时分秒]\s*)\d')
      .hasMatch(text.substring(match.end))) {
    return null;
  }
  final parts = match[1]!.replaceAll(',', '').split('.');
  final whole = parts.first;
  if (whole.length > 7) return null;
  final fraction = parts.length == 2 ? parts.last.padRight(2, '0') : '00';
  return int.parse(whole) * 100 + int.parse(fraction);
}

bool hasCampusCardData(CampusCardSnapshot snapshot) =>
    snapshot.balance != null ||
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
        currentUri.queryParametersAll.entries.any(
          (entry) =>
              const {
                'action',
                'view',
                'page',
              }.contains(entry.key.toLowerCase()) &&
              entry.value.any(segment.hasMatch),
        );
  } on FormatException {
    return true;
  }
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

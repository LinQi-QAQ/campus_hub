import '../schedule/schedule.dart' show objectValue;

const defaultParcelIdentityCodeUrl =
    'https://page.cainiao.com/cn-app-web/identity-code/index.html#/?bizEntry=TAOBAO_GUOGUO';
const alternateParcelIdentityCodeUrl =
    'https://market.m.taobao.com/app/cn-yz/multi-activity/authCode.html?bizEntry=TAOBAO_GUOGUO';
const taobaoLoginParcelIdentityUrl =
    'https://login.m.taobao.com/login.htm?redirectURL=https%3A%2F%2Fpage.cainiao.com%2Fcn-app-web%2Fidentity-code%2Findex.html%23%2F%3FbizEntry%3DTAOBAO_GUOGUO';

const parcelIdentityInvalidUrlPattern =
    r'[\s\\\x00-\x1f\x7f-\x9f]|%(?![0-9a-fA-F]{2})|%(?:0[0-9a-f]|1[0-9a-f]|7f)';
final _invalidIdentityUrl = RegExp(
  parcelIdentityInvalidUrlPattern,
  caseSensitive: false,
);

Uri? parcelIdentityWebUri(String value, {bool allowHttp = false}) {
  if (_invalidIdentityUrl.hasMatch(value)) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.authority.contains('@') ||
      (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
    return null;
  }
  return uri.isScheme('https') || (allowHttp && uri.isScheme('http'))
      ? uri
      : null;
}

Uri parseParcelIdentityUrl(String value) =>
    parcelIdentityWebUri(value) ??
    (throw const FormatException('请输入有效的 HTTPS 网页地址，地址不能包含账号或非法字符'));

enum ParcelSource { notification, clipboard, manual }

const unknownParcelStation = '未识别驿站';

String normalizeParcelText(String value) => String.fromCharCodes(
  value.runes.map(
    (rune) => switch (rune) {
      >= 0xff01 && <= 0xff5e => rune - 0xfee0,
      0x3000 || 0xa0 => 32,
      0x2010 || 0x2011 || 0x2012 || 0x2013 || 0x2014 || 0x2212 => 45,
      _ => rune,
    },
  ),
);

String normalizeParcelCode(String value) =>
    normalizeParcelText(value).replaceAll(RegExp(r'\s+'), '').toUpperCase();

final _parcelCode = RegExp(
  r'^(?:[A-Z0-9]{4,10}|[A-Z0-9]{1,6}(?:-[A-Z0-9]{1,6}){1,3})$',
);
bool isParcelCode(String code) =>
    _parcelCode.hasMatch(code) && RegExp(r'\d').hasMatch(code);

String parcelTextLimit(String value, int limit) =>
    String.fromCharCodes(value.trim().runes.take(limit));

String _stationName(String value) {
  final station = parcelTextLimit(value, 24);
  return station.isEmpty ? unknownParcelStation : station;
}

class ParsedParcel {
  const ParsedParcel({
    required this.code,
    this.station = unknownParcelStation,
    this.carrier = '',
    this.note = '',
    required this.source,
    required this.sourceLabel,
    this.snippet = '',
    this.receivedAt,
  });

  final String code;
  final String station;
  final String carrier;
  final String note;
  final ParcelSource source;
  final String sourceLabel;
  final String snippet;
  final DateTime? receivedAt;
}

class ParcelItem {
  ParcelItem({
    required this.id,
    required String code,
    required String station,
    required String carrier,
    required String note,
    required this.source,
    required String sourceLabel,
    required String snippet,
    required this.receivedAt,
    this.pickedUpAt,
  }) : code = normalizeParcelCode(code),
       station = _stationName(station),
       carrier = parcelTextLimit(carrier, 24),
       note = parcelTextLimit(note, 120),
       sourceLabel = parcelTextLimit(sourceLabel, 20),
       snippet = parcelTextLimit(snippet, 120) {
    if (id.isEmpty || !isParcelCode(this.code)) {
      throw const FormatException('取件码格式无效');
    }
  }

  factory ParcelItem.fromJson(Object? value) {
    final json = objectValue(value);
    return ParcelItem(
      id: json['id'] as String,
      code: json['code'] as String,
      station: json['station'] as String? ?? '',
      carrier: json['carrier'] as String? ?? '',
      note: json['note'] as String? ?? '',
      source: ParcelSource.values.byName(json['source'] as String),
      sourceLabel: json['sourceLabel'] as String? ?? '',
      snippet: json['snippet'] as String? ?? '',
      receivedAt: DateTime.parse(json['receivedAt'] as String),
      pickedUpAt: switch (json['pickedUpAt']) {
        final String timestamp => DateTime.parse(timestamp),
        _ => null,
      },
    );
  }

  final String id;
  final String code;
  final String station;
  final String carrier;
  final String note;
  final ParcelSource source;
  final String sourceLabel;
  final String snippet;
  final DateTime receivedAt;
  final DateTime? pickedUpAt;

  ParcelItem copyWith({
    String? code,
    String? station,
    String? carrier,
    String? note,
    DateTime? pickedUpAt,
    bool clearPickedUpAt = false,
  }) => ParcelItem(
    id: id,
    code: code ?? this.code,
    station: station ?? this.station,
    carrier: carrier ?? this.carrier,
    note: note ?? this.note,
    source: source,
    sourceLabel: sourceLabel,
    snippet: snippet,
    receivedAt: receivedAt,
    pickedUpAt: clearPickedUpAt ? null : pickedUpAt ?? this.pickedUpAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'code': code,
    'station': station,
    'carrier': carrier,
    'note': note,
    'source': source.name,
    'sourceLabel': sourceLabel,
    'snippet': snippet,
    'receivedAt': receivedAt.toUtc().toIso8601String(),
    'pickedUpAt': pickedUpAt?.toUtc().toIso8601String(),
  };
}

class CustomParcelRule {
  const CustomParcelRule({
    required this.id,
    required this.name,
    required this.codePattern,
    this.stationPattern = '',
    this.enabled = true,
  });

  factory CustomParcelRule.fromJson(Object? value) {
    final json = objectValue(value);
    return CustomParcelRule(
      id: json['id'] as String,
      name: json['name'] as String,
      codePattern: json['codePattern'] as String,
      stationPattern: json['stationPattern'] as String? ?? '',
      enabled: json['enabled'] as bool? ?? true,
    );
  }

  final String id;
  final String name;
  final String codePattern;
  final String stationPattern;
  final bool enabled;

  CustomParcelRule withEnabled(bool value) => CustomParcelRule(
    id: id,
    name: name,
    codePattern: codePattern,
    stationPattern: stationPattern,
    enabled: value,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'codePattern': codePattern,
    'stationPattern': stationPattern,
    'enabled': enabled,
  };
}

class ParcelSettings {
  const ParcelSettings.defaults()
    : notificationCaptureEnabled = true,
      identityCodeUrl = defaultParcelIdentityCodeUrl,
      boostIdentityBrightness = true,
      stationAliases = const {},
      customRules = const [];

  ParcelSettings({
    this.notificationCaptureEnabled = true,
    String identityCodeUrl = defaultParcelIdentityCodeUrl,
    this.boostIdentityBrightness = true,
    Map<String, String> stationAliases = const {},
    List<CustomParcelRule> customRules = const [],
  }) : identityCodeUrl = parseParcelIdentityUrl(identityCodeUrl).toString(),
       stationAliases = Map.unmodifiable(stationAliases),
       customRules = List.unmodifiable(customRules);

  factory ParcelSettings.fromJson(Object? value) {
    if (value == null) return const ParcelSettings.defaults();
    final json = objectValue(value);
    return ParcelSettings(
      notificationCaptureEnabled:
          json['notificationCaptureEnabled'] as bool? ?? true,
      identityCodeUrl: switch (json['identityCodeUrl']) {
        final String url =>
          parcelIdentityWebUri(url)?.toString() ?? defaultParcelIdentityCodeUrl,
        _ => defaultParcelIdentityCodeUrl,
      },
      boostIdentityBrightness: switch (json['boostIdentityBrightness']) {
        final bool enabled => enabled,
        _ => true,
      },
      stationAliases: Map<String, String>.from(
        json['stationAliases'] as Map? ?? const {},
      ),
      customRules: (json['customRules'] as List? ?? const [])
          .map(CustomParcelRule.fromJson)
          .toList(),
    );
  }

  final bool notificationCaptureEnabled;
  final String identityCodeUrl;
  final bool boostIdentityBrightness;
  final Map<String, String> stationAliases;
  final List<CustomParcelRule> customRules;

  ParcelSettings copyWith({
    bool? notificationCaptureEnabled,
    String? identityCodeUrl,
    bool? boostIdentityBrightness,
    Map<String, String>? stationAliases,
    List<CustomParcelRule>? customRules,
  }) => ParcelSettings(
    notificationCaptureEnabled:
        notificationCaptureEnabled ?? this.notificationCaptureEnabled,
    identityCodeUrl: identityCodeUrl ?? this.identityCodeUrl,
    boostIdentityBrightness:
        boostIdentityBrightness ?? this.boostIdentityBrightness,
    stationAliases: stationAliases ?? this.stationAliases,
    customRules: customRules ?? this.customRules,
  );

  Map<String, Object?> toJson() => {
    'notificationCaptureEnabled': notificationCaptureEnabled,
    'identityCodeUrl': identityCodeUrl,
    'boostIdentityBrightness': boostIdentityBrightness,
    'stationAliases': stationAliases,
    'customRules': customRules.map((rule) => rule.toJson()).toList(),
  };
}

class ParcelCenter {
  const ParcelCenter.empty()
    : items = const [],
      settings = const ParcelSettings.defaults();

  ParcelCenter({required Iterable<ParcelItem> items, required this.settings})
    : items = List.unmodifiable(items) {
    if (this.items.map((item) => item.id).toSet().length != this.items.length) {
      throw const FormatException('快递记录编号重复');
    }
  }

  factory ParcelCenter.fromJson(Object? value) {
    if (value == null) return const ParcelCenter.empty();
    final json = objectValue(value);
    return ParcelCenter(
      items: (json['items'] as List? ?? const []).map(ParcelItem.fromJson),
      settings: ParcelSettings.fromJson(json['settings']),
    );
  }

  final List<ParcelItem> items;
  final ParcelSettings settings;

  List<ParcelItem> get pendingItems =>
      items.where((item) => item.pickedUpAt == null).toList()
        ..sort((a, b) => b.receivedAt.compareTo(a.receivedAt));

  List<ParcelItem> get pickedItems =>
      items.where((item) => item.pickedUpAt != null).toList()
        ..sort((a, b) => b.pickedUpAt!.compareTo(a.pickedUpAt!));

  Map<String, List<ParcelItem>> get stationGroups =>
      groupByStation(pendingItems);

  Map<String, List<ParcelItem>> groupByStation(Iterable<ParcelItem> list) {
    final groups = <String, List<ParcelItem>>{};
    for (final item in list) {
      (groups[resolveStation(item.station)] ??= []).add(item);
    }
    return groups;
  }

  String resolveStation(String rawStation) {
    var name = _stationName(rawStation);
    final visited = <String>{};
    while (visited.add(name)) {
      final next = settings.stationAliases[name];
      if (next == null) return name;
      name = next;
    }
    return _stationName(rawStation);
  }

  ParcelCenter addParsed(List<ParsedParcel> parsed, {required DateTime now}) {
    final updated = [...items];
    final ids = items.map((item) => item.id).toSet();
    final byStationCode = <(String, String), List<DateTime>>{};
    for (final item in items) {
      final key = (resolveStation(item.station).toLowerCase(), item.code);
      (byStationCode[key] ??= []).add(item.receivedAt);
    }
    var serial = 0;
    for (final parcel in parsed) {
      final code = normalizeParcelCode(parcel.code);
      if (!isParcelCode(code)) continue;
      final station = _stationName(parcel.station);
      final received = parcel.receivedAt ?? now;
      final key = (resolveStation(station).toLowerCase(), code);
      final receivedTimes = byStationCode[key] ??= [];
      if (receivedTimes.any(
        (time) => received.difference(time).abs() < const Duration(hours: 24),
      )) {
        continue;
      }
      String id;
      do {
        id = '${now.microsecondsSinceEpoch}-${serial++}';
      } while (!ids.add(id));
      receivedTimes.add(received);
      updated.add(
        ParcelItem(
          id: id,
          code: code,
          station: station,
          carrier: parcel.carrier,
          note: parcel.note,
          source: parcel.source,
          sourceLabel: parcel.sourceLabel,
          snippet: parcel.snippet,
          receivedAt: received,
        ),
      );
    }
    return updated.length == items.length ? this : _withItems(updated);
  }

  ParcelCenter markPicked(String id, DateTime now) => markAllPicked([id], now);

  ParcelCenter restorePending(String id) => restoreAllPending([id]);

  ParcelCenter markAllPicked(Iterable<String> ids, DateTime now) =>
      _changePickups(
        ids,
        (item) => item.pickedUpAt == null,
        (item) => item.copyWith(pickedUpAt: now),
      );

  ParcelCenter restoreAllPending(Iterable<String> ids, {DateTime? pickedAt}) =>
      _changePickups(
        ids,
        (item) =>
            item.pickedUpAt != null &&
            (pickedAt == null || item.pickedUpAt == pickedAt),
        (item) => item.copyWith(clearPickedUpAt: true),
      );

  ParcelCenter _changePickups(
    Iterable<String> ids,
    bool Function(ParcelItem) matches,
    ParcelItem Function(ParcelItem) change,
  ) {
    final selected = ids.toSet();
    if (selected.isEmpty) return this;
    var changed = false;
    final updated = items.map((item) {
      if (!selected.contains(item.id) || !matches(item)) return item;
      changed = true;
      return change(item);
    }).toList();
    return changed ? _withItems(updated) : this;
  }

  ParcelCenter updateItem(
    String id, {
    required String code,
    required String station,
    required String carrier,
    required String note,
  }) => _update(
    id,
    (item) => item.copyWith(
      code: code,
      station: station,
      carrier: carrier,
      note: note,
    ),
  );

  ParcelCenter deleteItem(String id) =>
      _withItems(items.where((item) => item.id != id));
  ParcelCenter clearPicked() => _withItems(pendingItems);

  ParcelCenter setStationAlias(String raw, String target) {
    if (target.trim().isEmpty) throw const FormatException('请填写统一驿站名');
    final source = _stationName(raw);
    final destination = _stationName(target);
    if (source == destination) return removeStationAlias(source);
    if (resolveStation(destination) == source) {
      throw const FormatException('驿站归并不能形成循环');
    }
    return withSettings(
      settings.copyWith(
        stationAliases: {...settings.stationAliases, source: destination},
      ),
    );
  }

  ParcelCenter removeStationAlias(String raw) => withSettings(
    settings.copyWith(
      stationAliases: {...settings.stationAliases}..remove(_stationName(raw)),
    ),
  );

  ParcelCenter withSettings(ParcelSettings value) =>
      ParcelCenter(items: items, settings: value);
  ParcelCenter _withItems(Iterable<ParcelItem> value) =>
      ParcelCenter(items: value, settings: settings);

  ParcelCenter _update(String id, ParcelItem Function(ParcelItem) update) =>
      _withItems(items.map((item) => item.id == id ? update(item) : item));

  Map<String, Object?> toJson() => {
    'items': items.map((item) => item.toJson()).toList(),
    'settings': settings.toJson(),
  };
}

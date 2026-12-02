import 'package:url_launcher/url_launcher.dart';

import '../schedule/schedule.dart';
import 'campus_card_parser.dart';

const defaultCampusCardUrl = 'https://ykt.scuec.edu.cn';

String yuan(int cents) =>
    '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

int parseYuan(String text) {
  final match = RegExp(r'^(\d{1,7})(?:\.(\d{1,2}))?$').firstMatch(text.trim());
  if (match == null) throw const FormatException('金额最多填写两位小数');
  return int.parse(match[1]!) * 100 +
      int.parse((match[2] ?? '').padRight(2, '0'));
}

Uri parseServiceUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !const ['https', 'http'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw const FormatException('请输入完整的 HTTPS 或 HTTP 网址');
  }
  return uri;
}

class CampusCardInfo {
  CampusCardInfo({
    this.url = defaultCampusCardUrl,
    this.holderName = '',
    this.cardNumber = '',
    this.status = '',
    this.balance,
    this.pendingBalance,
    this.threshold = 2000,
    this.autoRefreshOnLaunch = true,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt?.toUtc() {
    parseServiceUrl(url);
    if (threshold < 0 ||
        (balance != null && balance! < 0) ||
        (pendingBalance != null && pendingBalance! < 0)) {
      throw const FormatException('余额和提醒阈值必须为非负金额');
    }
  }

  factory CampusCardInfo.fromJson(Object? value, {required String legacyUrl}) {
    final json = objectValue(value);
    final timestamp = json['updatedAt'] as String?;
    final autoRefresh = json['autoRefreshOnLaunch'];
    return CampusCardInfo(
      url: json['url'] as String? ?? legacyUrl,
      holderName: json['holderName'] as String? ?? '',
      cardNumber: json['cardNumber'] as String? ?? '',
      status: json['status'] as String? ?? '',
      balance: json['balance'] as int?,
      pendingBalance: json['pendingBalance'] as int?,
      threshold: json['threshold'] as int? ?? 2000,
      autoRefreshOnLaunch: autoRefresh is bool ? autoRefresh : true,
      updatedAt: timestamp == null ? null : DateTime.tryParse(timestamp),
    );
  }

  final String url;
  final String holderName;
  final String cardNumber;
  final String status;
  final int? balance;
  final int? pendingBalance;
  final int threshold;
  final bool autoRefreshOnLaunch;
  final DateTime? updatedAt;

  int? get totalBalance => switch ((balance, pendingBalance)) {
    (final int card, final int pending) => card + pending,
    (final card, final pending) => card ?? pending,
  };

  bool get isLow {
    final total = totalBalance;
    return total != null && total <= threshold;
  }

  CampusCardInfo withSettings({
    String? url,
    int? threshold,
    bool? autoRefreshOnLaunch,
  }) => CampusCardInfo(
    url: url ?? this.url,
    holderName: holderName,
    cardNumber: cardNumber,
    status: status,
    balance: balance,
    pendingBalance: pendingBalance,
    threshold: threshold ?? this.threshold,
    autoRefreshOnLaunch: autoRefreshOnLaunch ?? this.autoRefreshOnLaunch,
    updatedAt: updatedAt,
  );

  CampusCardInfo mergeSnapshot(CampusCardSnapshot snapshot, DateTime now) {
    if (!hasCampusCardData(snapshot)) return this;
    String retain(String? value, String previous) {
      final trimmed = value?.trim();
      return trimmed == null || trimmed.isEmpty ? previous : trimmed;
    }

    return CampusCardInfo(
      url: url,
      threshold: threshold,
      autoRefreshOnLaunch: autoRefreshOnLaunch,
      holderName: retain(snapshot.holderName, holderName),
      cardNumber: retain(snapshot.cardNumber, cardNumber),
      status: retain(snapshot.status, status),
      balance: snapshot.balance ?? balance,
      pendingBalance: snapshot.pendingBalance ?? pendingBalance,
      updatedAt: now,
    );
  }

  CampusCardInfo clearSnapshot() => CampusCardInfo(
    url: url,
    threshold: threshold,
    autoRefreshOnLaunch: autoRefreshOnLaunch,
  );

  Map<String, Object?> toJson() => {
    'url': url,
    'holderName': holderName,
    'cardNumber': cardNumber,
    'status': status,
    'balance': balance,
    'pendingBalance': pendingBalance,
    'threshold': threshold,
    'autoRefreshOnLaunch': autoRefreshOnLaunch,
    'updatedAt': updatedAt?.toIso8601String(),
  };
}

abstract interface class CampusCardAdapter {
  Future<bool> open(Uri site);
}

class ExternalCampusCardAdapter implements CampusCardAdapter {
  const ExternalCampusCardAdapter();

  @override
  Future<bool> open(Uri site) =>
      launchUrl(site, mode: LaunchMode.externalApplication);
}

import '../campus_card/campus_card_webview_support.dart';
import '../schedule/schedule.dart';

const defaultExamPortalUrl = 'https://ssfw.scuec.edu.cn/ssfw/index.do';
const scuecPortalHomeUrl = 'https://my.scuec.edu.cn';

Uri parseExamPortalUrl(String value) {
  final url = campusCardNavigationUri(value);
  if (url == null ||
      !(url.isScheme('http') || url.isScheme('https')) ||
      url.authority.contains('@')) {
    throw const FormatException('请输入有效的 HTTP 或 HTTPS 教务网址');
  }
  return url;
}

enum CountdownKind {
  exam('考试'),
  countdown('倒计时');

  const CountdownKind(this.label);
  final String label;
}

enum CountdownSource { manual, portal, text, ics }

class CountdownEntry {
  CountdownEntry({
    String? id,
    required String title,
    this.kind = CountdownKind.exam,
    required DateTime date,
    this.startMinute,
    this.endMinute,
    String location = '',
    String seat = '',
    String note = '',
    this.source = CountdownSource.manual,
    required DateTime updatedAt,
  }) : id = id ?? newCourseId(),
       title = _field(title, 80),
       date = DateTime(date.year, date.month, date.day),
       location = _field(location, 80),
       seat = _field(seat, 24),
       note = _field(note, 120),
       updatedAt = updatedAt.toUtc() {
    if (this.id.isEmpty || this.title.isEmpty) {
      throw const FormatException('请输入日程名称');
    }
    final start = startMinute;
    final end = endMinute;
    if ((start != null && (start < 0 || start >= 1440)) ||
        (end != null && (end < 1 || end > 1440)) ||
        (start != null && end != null && end <= start)) {
      throw const FormatException('结束时间应晚于开始时间');
    }
  }

  factory CountdownEntry.fromJson(Object? value) {
    final json = objectValue(value);
    return CountdownEntry(
      id: json['id'] as String,
      title: json['title'] as String,
      kind: CountdownKind.values.byName(json['kind'] as String),
      date: parseDate(json['date'] as String),
      startMinute: json['startMinute'] as int?,
      endMinute: json['endMinute'] as int?,
      location: json['location'] as String? ?? '',
      seat: json['seat'] as String? ?? '',
      note: json['note'] as String? ?? '',
      source: CountdownSource.values.byName(json['source'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
    );
  }

  final String id;
  final String title;
  final CountdownKind kind;
  final DateTime date;
  final int? startMinute;
  final int? endMinute;
  final String location;
  final String seat;
  final String note;
  final CountdownSource source;
  final DateTime updatedAt;

  int daysRemaining(DateTime now) =>
      civilDate(date).difference(civilDate(now)).inDays;

  bool isEnded(DateTime now) {
    final days = daysRemaining(now);
    if (days != 0) return days < 0;
    final boundary =
        endMinute ?? (kind == CountdownKind.countdown ? startMinute : null);
    return boundary != null && now.hour * 60 + now.minute >= boundary;
  }

  String get timeRangeLabel => switch ((startMinute, endMinute)) {
    (final int start, final int end) =>
      '${clockLabel(start)}–${clockLabel(end)}',
    (final int start, null) => clockLabel(start),
    (null, final int end) => '至 ${clockLabel(end)}',
    (null, null) => '全天',
  };

  String get _dayTitle => '${_normalizeTitle(title)}\u0000${dateLabel(date)}';
  String get fingerprint => '$_dayTitle\u0000$startMinute';

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'kind': kind.name,
    'date': dateLabel(date),
    'startMinute': startMinute,
    'endMinute': endMinute,
    'location': location,
    'seat': seat,
    'note': note,
    'source': source.name,
    'updatedAt': updatedAt.toIso8601String(),
  };
}

String _field(String value, int max) {
  final trimmed = value.trim();
  if (trimmed.runes.length > max) throw FormatException('内容不能超过 $max 字');
  return trimmed;
}

String _normalizeTitle(String title) => title
    .replaceAllMapped(
      RegExp(r'[！-～]'),
      (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 65248),
    )
    .toLowerCase()
    .replaceAll(RegExp(r'[\s\u3000]+'), ' ');

class ExamCenter {
  const ExamCenter.empty()
    : portalUrl = defaultExamPortalUrl,
      entries = const [],
      lastSyncedAt = null;

  ExamCenter({
    String portalUrl = defaultExamPortalUrl,
    Iterable<CountdownEntry> entries = const [],
    DateTime? lastSyncedAt,
    DateTime? now,
  }) : portalUrl = parseExamPortalUrl(portalUrl).toString(),
       entries = List.unmodifiable(_ordered(entries, now ?? DateTime.now())),
       lastSyncedAt = lastSyncedAt?.toUtc();

  factory ExamCenter.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return const ExamCenter.empty();
    final entries = <CountdownEntry>[];
    final ids = <String>{};
    if (value['entries'] case final List<Object?> raw) {
      for (final item in raw) {
        try {
          final entry = CountdownEntry.fromJson(item);
          if (ids.add(entry.id)) entries.add(entry);
        } on FormatException {
          continue;
        } on TypeError {
          continue;
        } on ArgumentError {
          continue;
        }
      }
    }
    var url = defaultExamPortalUrl;
    if (value['portalUrl'] case final String configured) {
      try {
        url = parseExamPortalUrl(configured).toString();
      } on FormatException {
        // An invalid legacy URL should never prevent restoring entries.
      }
    }
    final synced = value['lastSyncedAt'];
    return ExamCenter(
      portalUrl: url,
      entries: entries,
      lastSyncedAt: synced is String ? DateTime.tryParse(synced) : null,
    );
  }

  final String portalUrl;
  final List<CountdownEntry> entries;
  final DateTime? lastSyncedAt;

  List<CountdownEntry> orderedAt(DateTime now) => _ordered(entries, now);

  ExamCenter withPortalUrl(String url) =>
      ExamCenter(portalUrl: url, entries: entries, lastSyncedAt: lastSyncedAt);

  ExamCenter save(CountdownEntry entry, DateTime now) => ExamCenter(
    portalUrl: portalUrl,
    lastSyncedAt: lastSyncedAt,
    entries: [...entries.where((item) => item.id != entry.id), entry],
    now: now,
  );

  ExamCenter remove(String id, DateTime now) => ExamCenter(
    portalUrl: portalUrl,
    lastSyncedAt: lastSyncedAt,
    entries: entries.where((item) => item.id != id),
    now: now,
  );

  ({ExamCenter center, int added, int updated, int skipped}) mergeImported(
    List<CountdownEntry> incoming,
    DateTime now,
  ) {
    final result = entries.toList();
    var added = 0, updated = 0, skipped = 0;
    for (final entry in incoming) {
      var index = result.indexWhere(
        (item) =>
            item.kind == entry.kind && item.fingerprint == entry.fingerprint,
      );
      if (index == -1) {
        final compatible = result.indexed
            .where((pair) {
              final item = pair.$2;
              return item.kind == entry.kind &&
                  item._dayTitle == entry._dayTitle &&
                  (entry.startMinute == null || item.startMinute == null);
            })
            .take(2)
            .toList();
        if (compatible.length == 1) index = compatible.single.$1;
        if (compatible.length > 1) {
          skipped++;
          continue;
        }
      }
      if (index == -1) {
        result.add(entry);
        added++;
        continue;
      }
      final existing = result[index];
      final start = existing.startMinute ?? entry.startMinute;
      final end = existing.endMinute ?? entry.endMinute;
      final consistent = start == null || end == null || end > start;
      final merged = CountdownEntry(
        id: existing.id,
        title: existing.title,
        kind: existing.kind,
        date: existing.date,
        startMinute: consistent ? start : existing.startMinute,
        endMinute: consistent ? end : existing.endMinute,
        location: existing.location.isEmpty
            ? entry.location
            : existing.location,
        seat: existing.seat.isEmpty ? entry.seat : existing.seat,
        note: existing.note.isEmpty ? entry.note : existing.note,
        source: existing.source,
        updatedAt: now,
      );
      if (merged.startMinute == existing.startMinute &&
          merged.endMinute == existing.endMinute &&
          merged.location == existing.location &&
          merged.seat == existing.seat &&
          merged.note == existing.note) {
        skipped++;
      } else {
        result[index] = merged;
        updated++;
      }
    }
    final portal = incoming.any(
      (entry) => entry.source == CountdownSource.portal,
    );
    return (
      center: added == 0 && updated == 0 && !portal
          ? this
          : ExamCenter(
              portalUrl: portalUrl,
              entries: result,
              lastSyncedAt: portal ? now : lastSyncedAt,
              now: now,
            ),
      added: added,
      updated: updated,
      skipped: skipped,
    );
  }

  Map<String, Object?> toJson() => {
    'portalUrl': portalUrl,
    'entries': entries.map((entry) => entry.toJson()).toList(),
    'lastSyncedAt': lastSyncedAt?.toIso8601String(),
  };
}

List<CountdownEntry> _ordered(Iterable<CountdownEntry> entries, DateTime now) =>
    entries.toList()..sort((a, b) {
      final aEnded = a.isEnded(now), bEnded = b.isEnded(now);
      if (aEnded != bEnded) return aEnded ? 1 : -1;
      final date = a.date.compareTo(b.date);
      final order = date == 0
          ? (a.startMinute ?? -1).compareTo(b.startMinute ?? -1)
          : date;
      return order == 0
          ? a.id.compareTo(b.id)
          : aEnded
          ? -order
          : order;
    });

import '../features/campus_card/campus_card.dart';
import '../features/exams/exam_models.dart';
import '../features/parcels/parcel_models.dart';
import '../features/schedule/schedule.dart';
import '../features/schedule/schedule_exchange.dart';
import 'app_settings.dart';

class CampusData {
  CampusData({
    required this.schedule,
    String? campusCardUrl,
    CampusCardInfo? campusCard,
    this.parcels = const ParcelCenter.empty(),
    this.exams = const ExamCenter.empty(),
    this.preferences = const AppPreferences(),
  }) : campusCard =
           campusCard ??
           CampusCardInfo(url: campusCardUrl ?? defaultCampusCardUrl);

  factory CampusData.defaults(DateTime today) =>
      CampusData(schedule: Schedule(TermSettings.defaults(today), []));

  factory CampusData.fromJson(Object? value) {
    final json = objectValue(value);
    if (json['kind'] != 'campus-hub-backup' || json['version'] != 1) {
      throw const FormatException('校园日程备份的类型或版本不受支持');
    }
    final legacyCardUrl =
        json['campusCardUrl'] as String? ?? defaultCampusCardUrl;
    return CampusData(
      schedule: ClassPack.fromJson(json['schedule']),
      campusCard: json['campusCard'] == null
          ? CampusCardInfo(url: legacyCardUrl)
          : CampusCardInfo.fromJson(
              json['campusCard'],
              legacyUrl: legacyCardUrl,
            ),
      parcels: ParcelCenter.fromJson(json['parcels']),
      exams: ExamCenter.fromJson(json['exams']),
      preferences: AppPreferences.fromJson(json['preferences']),
    );
  }

  final Schedule schedule;
  final CampusCardInfo campusCard;
  String get campusCardUrl => campusCard.url;
  final ParcelCenter parcels;
  final ExamCenter exams;
  final AppPreferences preferences;

  CampusData copyWith({
    Schedule? schedule,
    String? campusCardUrl,
    CampusCardInfo? campusCard,
    ParcelCenter? parcels,
    ExamCenter? exams,
    AppPreferences? preferences,
  }) => CampusData(
    schedule: schedule ?? this.schedule,
    campusCard:
        campusCard ??
        (campusCardUrl == null
            ? this.campusCard
            : this.campusCard.withSettings(url: campusCardUrl)),
    parcels: parcels ?? this.parcels,
    exams: exams ?? this.exams,
    preferences: preferences ?? this.preferences,
  );

  Map<String, Object?> toJson() => {
    'kind': 'campus-hub-backup',
    'version': 1,
    'schedule': ClassPack.toJson(schedule),
    'campusCardUrl': campusCardUrl,
    'campusCard': campusCard.toJson(),
    'parcels': parcels.toJson(),
    'exams': exams.toJson(),
    'preferences': preferences.toJson(),
  };
}

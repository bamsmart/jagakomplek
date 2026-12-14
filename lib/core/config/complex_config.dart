import 'package:flutter/foundation.dart';

/// Modules disabled by default during pilot (Task 6.10) — toggled by Pengurus in server config.
@immutable
class FeatureFlags {
  const FeatureFlags({
    this.kegiatanVoting = false,
    this.lombaGang = false,
    this.tolongMenolong = false,
    this.pinjamBarang = false,
    this.usahaWarga = false,
    this.rondaWarga = false,
    this.hadiahWargaTeraktif = false,
    this.qrCheckpoint = false,
    this.apresiasiPengurus = false,
    this.titipRumah = false,
    this.kabarWarga = false,
    this.bukuTamu = false,
  });

  factory FeatureFlags.fromJson(Map<String, dynamic> json) {
    return FeatureFlags(
      kegiatanVoting: json['kegiatanVoting'] as bool? ?? false,
      lombaGang: json['lombaGang'] as bool? ?? false,
      tolongMenolong: json['tolongMenolong'] as bool? ?? false,
      pinjamBarang: json['pinjamBarang'] as bool? ?? false,
      usahaWarga: json['usahaWarga'] as bool? ?? false,
      rondaWarga: json['rondaWarga'] as bool? ?? false,
      hadiahWargaTeraktif: json['hadiahWargaTeraktif'] as bool? ?? false,
      qrCheckpoint: json['qrCheckpoint'] as bool? ?? false,
      apresiasiPengurus: json['apresiasiPengurus'] as bool? ?? false,
      titipRumah: json['titipRumah'] as bool? ?? false,
      kabarWarga: json['kabarWarga'] as bool? ?? false,
      bukuTamu: json['bukuTamu'] as bool? ?? false,
    );
  }

  final bool kegiatanVoting;
  final bool lombaGang;
  final bool tolongMenolong;
  final bool pinjamBarang;
  final bool usahaWarga;
  final bool rondaWarga;
  final bool hadiahWargaTeraktif;
  final bool qrCheckpoint;
  final bool apresiasiPengurus;
  final bool titipRumah;
  final bool kabarWarga;

  /// Gate guest log (buku tamu). Optional: many complexes only need patrol
  /// and dues, so it starts off and the committee turns it on in settings.
  final bool bukuTamu;

  bool get hasAnyCommunityModuleEnabled =>
      kegiatanVoting ||
      lombaGang ||
      tolongMenolong ||
      pinjamBarang ||
      usahaWarga ||
      rondaWarga ||
      titipRumah ||
      kabarWarga;

  FeatureFlags copyWith({
    bool? kegiatanVoting,
    bool? lombaGang,
    bool? tolongMenolong,
    bool? pinjamBarang,
    bool? usahaWarga,
    bool? rondaWarga,
    bool? hadiahWargaTeraktif,
    bool? qrCheckpoint,
    bool? apresiasiPengurus,
    bool? titipRumah,
    bool? kabarWarga,
    bool? bukuTamu,
  }) {
    return FeatureFlags(
      kegiatanVoting: kegiatanVoting ?? this.kegiatanVoting,
      lombaGang: lombaGang ?? this.lombaGang,
      tolongMenolong: tolongMenolong ?? this.tolongMenolong,
      pinjamBarang: pinjamBarang ?? this.pinjamBarang,
      usahaWarga: usahaWarga ?? this.usahaWarga,
      rondaWarga: rondaWarga ?? this.rondaWarga,
      hadiahWargaTeraktif: hadiahWargaTeraktif ?? this.hadiahWargaTeraktif,
      qrCheckpoint: qrCheckpoint ?? this.qrCheckpoint,
      apresiasiPengurus: apresiasiPengurus ?? this.apresiasiPengurus,
      titipRumah: titipRumah ?? this.titipRumah,
      kabarWarga: kabarWarga ?? this.kabarWarga,
      bukuTamu: bukuTamu ?? this.bukuTamu,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'kegiatanVoting': kegiatanVoting,
    'lombaGang': lombaGang,
    'tolongMenolong': tolongMenolong,
    'pinjamBarang': pinjamBarang,
    'usahaWarga': usahaWarga,
    'rondaWarga': rondaWarga,
    'hadiahWargaTeraktif': hadiahWargaTeraktif,
    'qrCheckpoint': qrCheckpoint,
    'apresiasiPengurus': apresiasiPengurus,
    'titipRumah': titipRumah,
    'kabarWarga': kabarWarga,
    'bukuTamu': bukuTamu,
  };
}

/// Server-driven complex rules (Task 1.4). Zero hardcoded policy values in UI or engines.
@immutable
class ComplexConfig {
  const ComplexConfig({
    required this.complexId,
    required this.complexName,
    this.patrolIntervalHours = 3,
    this.shiftCheckInEarlyMinutes = 30,
    this.patrolToleranceMinutes = 15,
    this.patrolMinPhotosPerCheckpoint = 3,
    this.patrolPhotoMinGapSeconds = 5,
    this.maxGpsAccuracyWarningMeters = 50.0,
    this.pointsPerPatrolRound = 1,
    this.pointsPerExtraActivity = 5,
    this.maxExtraActivitiesPerDay = 2,
    this.idrPerPoint = 2000,
    this.missedRoundDeductionIdr = 10000,
    this.missedRoundDeductionCapPercent = 20,
    this.maxMonthlyBonusIdr = 300000,
    this.expenseDualApprovalThresholdIdr = 1000000,
    this.cashRegisterMaxIdr = 1000000,
    this.maxAnonymousComplaintsPerMonth = 2,
    this.minCitizenVotesForWeightedRating = 5,
    this.citizenWinnerCooldownMonths = 3,
    this.featureFlags = const FeatureFlags(),
    this.auditorCanManage = false,
  });

  factory ComplexConfig.fromJson(Map<String, dynamic> json) {
    return ComplexConfig(
      complexId: json['complexId'] as String? ?? 'complex-1',
      complexName: json['complexName'] as String? ?? 'Komplek',
      patrolIntervalHours: (json['patrolIntervalHours'] as int? ?? 3).clamp(
        1,
        24,
      ),
      shiftCheckInEarlyMinutes: json['shiftCheckInEarlyMinutes'] as int? ?? 30,
      patrolToleranceMinutes: json['patrolToleranceMinutes'] as int? ?? 15,
      patrolMinPhotosPerCheckpoint:
          json['patrolMinPhotosPerCheckpoint'] as int? ?? 3,
      patrolPhotoMinGapSeconds: json['patrolPhotoMinGapSeconds'] as int? ?? 5,
      maxGpsAccuracyWarningMeters:
          (json['maxGpsAccuracyWarningMeters'] as num?)?.toDouble() ?? 50.0,
      pointsPerPatrolRound: json['pointsPerPatrolRound'] as int? ?? 1,
      pointsPerExtraActivity: json['pointsPerExtraActivity'] as int? ?? 5,
      maxExtraActivitiesPerDay: json['maxExtraActivitiesPerDay'] as int? ?? 2,
      idrPerPoint: json['idrPerPoint'] as int? ?? 2000,
      missedRoundDeductionIdr: json['missedRoundDeductionIdr'] as int? ?? 10000,
      missedRoundDeductionCapPercent:
          json['missedRoundDeductionCapPercent'] as int? ?? 20,
      maxMonthlyBonusIdr: json['maxMonthlyBonusIdr'] as int? ?? 300000,
      expenseDualApprovalThresholdIdr:
          json['expenseDualApprovalThresholdIdr'] as int? ?? 1000000,
      cashRegisterMaxIdr: json['cashRegisterMaxIdr'] as int? ?? 1000000,
      maxAnonymousComplaintsPerMonth:
          json['maxAnonymousComplaintsPerMonth'] as int? ?? 2,
      minCitizenVotesForWeightedRating:
          json['minCitizenVotesForWeightedRating'] as int? ?? 5,
      citizenWinnerCooldownMonths:
          json['citizenWinnerCooldownMonths'] as int? ?? 3,
      featureFlags: json['featureFlags'] is Map<String, dynamic>
          ? FeatureFlags.fromJson(json['featureFlags'] as Map<String, dynamic>)
          : const FeatureFlags(),
      auditorCanManage: json['auditorCanManage'] as bool? ?? false,
    );
  }

  final String complexId;
  final String complexName;
  final int patrolIntervalHours;

  /// How early a guard may check in before the shift starts (S01).
  final int shiftCheckInEarlyMinutes;
  final int patrolToleranceMinutes;
  final int patrolMinPhotosPerCheckpoint;
  final int patrolPhotoMinGapSeconds;
  final double maxGpsAccuracyWarningMeters;
  final int pointsPerPatrolRound;
  final int pointsPerExtraActivity;
  final int maxExtraActivitiesPerDay;
  final int idrPerPoint;
  final int missedRoundDeductionIdr;

  /// Internal coordinator/treasurer policy — NEVER displayed on guard-facing screens.
  final int missedRoundDeductionCapPercent;
  final int maxMonthlyBonusIdr;
  final int expenseDualApprovalThresholdIdr;
  final int cashRegisterMaxIdr;
  final int maxAnonymousComplaintsPerMonth;
  final int minCitizenVotesForWeightedRating;
  final int citizenWinnerCooldownMonths;
  final FeatureFlags featureFlags;

  /// F-11: when true, Pemeriksa Kas may manage committee features like the
  /// other pengurus. Default false (read only). Stored server-side under the
  /// reserved configuration key `auditor_can_manage`.
  final bool auditorCanManage;

  ComplexConfig copyWith({
    String? complexName,
    int? patrolIntervalHours,
    int? shiftCheckInEarlyMinutes,
    int? patrolToleranceMinutes,
    int? patrolMinPhotosPerCheckpoint,
    int? patrolPhotoMinGapSeconds,
    double? maxGpsAccuracyWarningMeters,
    int? pointsPerPatrolRound,
    int? pointsPerExtraActivity,
    int? maxExtraActivitiesPerDay,
    int? idrPerPoint,
    int? missedRoundDeductionIdr,
    int? missedRoundDeductionCapPercent,
    int? maxMonthlyBonusIdr,
    int? expenseDualApprovalThresholdIdr,
    int? cashRegisterMaxIdr,
    int? maxAnonymousComplaintsPerMonth,
    int? minCitizenVotesForWeightedRating,
    int? citizenWinnerCooldownMonths,
    FeatureFlags? featureFlags,
    bool? auditorCanManage,
  }) {
    return ComplexConfig(
      complexId: complexId,
      complexName: complexName ?? this.complexName,
      patrolIntervalHours: patrolIntervalHours ?? this.patrolIntervalHours,
      shiftCheckInEarlyMinutes:
          shiftCheckInEarlyMinutes ?? this.shiftCheckInEarlyMinutes,
      patrolToleranceMinutes:
          patrolToleranceMinutes ?? this.patrolToleranceMinutes,
      patrolMinPhotosPerCheckpoint:
          patrolMinPhotosPerCheckpoint ?? this.patrolMinPhotosPerCheckpoint,
      patrolPhotoMinGapSeconds:
          patrolPhotoMinGapSeconds ?? this.patrolPhotoMinGapSeconds,
      maxGpsAccuracyWarningMeters:
          maxGpsAccuracyWarningMeters ?? this.maxGpsAccuracyWarningMeters,
      pointsPerPatrolRound: pointsPerPatrolRound ?? this.pointsPerPatrolRound,
      pointsPerExtraActivity:
          pointsPerExtraActivity ?? this.pointsPerExtraActivity,
      maxExtraActivitiesPerDay:
          maxExtraActivitiesPerDay ?? this.maxExtraActivitiesPerDay,
      idrPerPoint: idrPerPoint ?? this.idrPerPoint,
      missedRoundDeductionIdr:
          missedRoundDeductionIdr ?? this.missedRoundDeductionIdr,
      missedRoundDeductionCapPercent:
          missedRoundDeductionCapPercent ?? this.missedRoundDeductionCapPercent,
      maxMonthlyBonusIdr: maxMonthlyBonusIdr ?? this.maxMonthlyBonusIdr,
      expenseDualApprovalThresholdIdr:
          expenseDualApprovalThresholdIdr ??
          this.expenseDualApprovalThresholdIdr,
      cashRegisterMaxIdr: cashRegisterMaxIdr ?? this.cashRegisterMaxIdr,
      maxAnonymousComplaintsPerMonth:
          maxAnonymousComplaintsPerMonth ?? this.maxAnonymousComplaintsPerMonth,
      minCitizenVotesForWeightedRating:
          minCitizenVotesForWeightedRating ??
          this.minCitizenVotesForWeightedRating,
      citizenWinnerCooldownMonths:
          citizenWinnerCooldownMonths ?? this.citizenWinnerCooldownMonths,
      featureFlags: featureFlags ?? this.featureFlags,
      auditorCanManage: auditorCanManage ?? this.auditorCanManage,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'complexId': complexId,
    'complexName': complexName,
    'patrolIntervalHours': patrolIntervalHours,
    'shiftCheckInEarlyMinutes': shiftCheckInEarlyMinutes,
    'patrolToleranceMinutes': patrolToleranceMinutes,
    'patrolMinPhotosPerCheckpoint': patrolMinPhotosPerCheckpoint,
    'patrolPhotoMinGapSeconds': patrolPhotoMinGapSeconds,
    'maxGpsAccuracyWarningMeters': maxGpsAccuracyWarningMeters,
    'pointsPerPatrolRound': pointsPerPatrolRound,
    'pointsPerExtraActivity': pointsPerExtraActivity,
    'maxExtraActivitiesPerDay': maxExtraActivitiesPerDay,
    'idrPerPoint': idrPerPoint,
    'missedRoundDeductionIdr': missedRoundDeductionIdr,
    'missedRoundDeductionCapPercent': missedRoundDeductionCapPercent,
    'maxMonthlyBonusIdr': maxMonthlyBonusIdr,
    'expenseDualApprovalThresholdIdr': expenseDualApprovalThresholdIdr,
    'cashRegisterMaxIdr': cashRegisterMaxIdr,
    'maxAnonymousComplaintsPerMonth': maxAnonymousComplaintsPerMonth,
    'minCitizenVotesForWeightedRating': minCitizenVotesForWeightedRating,
    'citizenWinnerCooldownMonths': citizenWinnerCooldownMonths,
    'featureFlags': featureFlags.toJson(),
    'auditorCanManage': auditorCanManage,
  };
}

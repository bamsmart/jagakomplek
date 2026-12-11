import 'package:flutter/foundation.dart';

@immutable
class GuardShiftAnalyticsRow {
  const GuardShiftAnalyticsRow({
    required this.guardId,
    required this.guardName,
    required this.guardType,
    required this.shiftDate,
    required this.shiftCode,
    required this.shiftLabel,
    required this.planned,
    required this.attendedFraction,
    required this.isSubstitute,
    this.loginAtWib,
    this.logoutAtWib,
    required this.lateMinutes,
    required this.status,
    required this.roundsExpected,
    required this.roundsValid,
    required this.roundsMissed,
    required this.checkpointPhotosExpected,
    required this.checkpointPhotosDone,
    required this.tasksAssigned,
    required this.tasksDone,
  });

  final String guardId;
  final String guardName;
  final String guardType;
  final DateTime shiftDate;
  final String shiftCode;
  final String shiftLabel;
  final bool planned;
  final double attendedFraction;
  final bool isSubstitute;
  final DateTime? loginAtWib;
  final DateTime? logoutAtWib;
  final int lateMinutes;

  /// 'hadir', 'telat', 'bolos', 'izin', 'pengganti', 'akan_datang'
  final String status;
  final int roundsExpected;
  final int roundsValid;
  final int roundsMissed;
  final int checkpointPhotosExpected;
  final int checkpointPhotosDone;
  final int tasksAssigned;
  final int tasksDone;

  factory GuardShiftAnalyticsRow.fromJson(Map<String, dynamic> json) {
    return GuardShiftAnalyticsRow(
      guardId: (json['guard_id'] as String?) ?? '',
      guardName: (json['guard_name'] as String?) ?? 'Satpam',
      guardType: (json['guard_type'] as String?) ?? 'permanent',
      shiftDate:
          DateTime.tryParse((json['shift_date'] as String?) ?? '') ??
          DateTime.now(),
      shiftCode: (json['shift_code'] as String?) ?? 'pagi',
      shiftLabel: (json['shift_label'] as String?) ?? 'Shift Pagi',
      planned: json['planned'] == true,
      attendedFraction: (json['attended_fraction'] as num?)?.toDouble() ?? 0.0,
      isSubstitute: json['is_substitute'] == true,
      loginAtWib: DateTime.tryParse((json['login_at'] as String?) ?? ''),
      logoutAtWib: DateTime.tryParse((json['logout_at'] as String?) ?? ''),
      lateMinutes: (json['late_minutes'] as num?)?.toInt() ?? 0,
      status: (json['status'] as String?) ?? 'akan_datang',
      roundsExpected: (json['rounds_expected'] as num?)?.toInt() ?? 4,
      roundsValid: (json['rounds_valid'] as num?)?.toInt() ?? 0,
      roundsMissed: (json['rounds_missed'] as num?)?.toInt() ?? 0,
      checkpointPhotosExpected:
          (json['checkpoint_photos_expected'] as num?)?.toInt() ?? 12,
      checkpointPhotosDone:
          (json['checkpoint_photos_done'] as num?)?.toInt() ?? 0,
      tasksAssigned: (json['tasks_assigned'] as num?)?.toInt() ?? 0,
      tasksDone: (json['tasks_done'] as num?)?.toInt() ?? 0,
    );
  }
}

@immutable
class GuardMonthlySummary {
  const GuardMonthlySummary({
    required this.guardId,
    required this.guardName,
    required this.guardType,
    required this.plannedPagi,
    required this.actualPagi,
    required this.plannedSiang,
    required this.actualSiang,
    required this.plannedMalam,
    required this.actualMalam,
    required this.totalPlannedShifts,
    required this.totalActualShifts,
    required this.totalHoursOnDuty,
    required this.countPresent,
    required this.countLate,
    required this.countAbsent,
    required this.countLeave,
    required this.countSubstitute,
    required this.missedRounds,
    required this.missedPhotos,
    required this.tasksAssigned,
    required this.tasksDone,
  });

  final String guardId;
  final String guardName;
  final String guardType;
  final int plannedPagi;
  final int actualPagi;
  final int plannedSiang;
  final int actualSiang;
  final int plannedMalam;
  final int actualMalam;
  final int totalPlannedShifts;
  final double totalActualShifts;
  final double totalHoursOnDuty;
  final int countPresent;
  final int countLate;
  final int countAbsent;
  final int countLeave;
  final int countSubstitute;
  final int missedRounds;
  final int missedPhotos;
  final int tasksAssigned;
  final int tasksDone;
}

@immutable
class DailyAnalyticsPoint {
  const DailyAnalyticsPoint({
    required this.date,
    required this.countPresent,
    required this.countLate,
    required this.countAbsent,
    required this.countLeave,
    required this.countMissedPhotos,
  });

  final DateTime date;
  final int countPresent;
  final int countLate;
  final int countAbsent;
  final int countLeave;
  final int countMissedPhotos;
}

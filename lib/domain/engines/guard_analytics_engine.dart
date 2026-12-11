import 'package:jaga_komplek/domain/models/guard_analytics_models.dart';

abstract final class GuardAnalyticsEngine {
  static List<GuardMonthlySummary> aggregateGuardSummaries(
    List<GuardShiftAnalyticsRow> rows,
  ) {
    final Map<String, List<GuardShiftAnalyticsRow>> byGuard = {};
    for (final r in rows) {
      byGuard.putIfAbsent(r.guardId, () => []).add(r);
    }

    final summaries = <GuardMonthlySummary>[];
    for (final entry in byGuard.entries) {
      final guardRows = entry.value;
      final first = guardRows.first;

      int plannedPagi = 0, actualPagi = 0;
      int plannedSiang = 0, actualSiang = 0;
      int plannedMalam = 0, actualMalam = 0;
      int totalPlannedShifts = 0;
      double totalActualShifts = 0.0;
      int countPresent = 0;
      int countLate = 0;
      int countAbsent = 0;
      int countLeave = 0;
      int countSubstitute = 0;
      int missedRounds = 0;
      int missedPhotos = 0;
      int tasksAssigned = 0;
      int tasksDone = 0;

      for (final r in guardRows) {
        if (r.planned) {
          totalPlannedShifts++;
          if (r.shiftCode == 'pagi') plannedPagi++;
          if (r.shiftCode == 'siang') plannedSiang++;
          if (r.shiftCode == 'malam') plannedMalam++;
        }

        totalActualShifts += r.attendedFraction;
        if (r.status == 'hadir') countPresent++;
        if (r.status == 'telat') {
          countPresent++;
          countLate++;
        }
        if (r.status == 'pengganti') {
          countPresent++;
          countSubstitute++;
        }
        if (r.status == 'bolos') countAbsent++;
        if (r.status == 'izin') countLeave++;

        if (r.attendedFraction > 0) {
          if (r.shiftCode == 'pagi') actualPagi++;
          if (r.shiftCode == 'siang') actualSiang++;
          if (r.shiftCode == 'malam') actualMalam++;
        }

        missedRounds += r.roundsMissed;
        final photoDiff = r.checkpointPhotosExpected - r.checkpointPhotosDone;
        if (photoDiff > 0 && r.attendedFraction > 0) {
          missedPhotos += photoDiff;
        }

        tasksAssigned += r.tasksAssigned;
        tasksDone += r.tasksDone;
      }

      double totalHoursOnDuty = 0;
      for (final r in guardRows) {
        if (r.attendedFraction > 0) {
          if (r.loginAtWib != null &&
              r.logoutAtWib != null &&
              r.logoutAtWib!.isAfter(r.loginAtWib!)) {
            totalHoursOnDuty +=
                r.logoutAtWib!.difference(r.loginAtWib!).inMinutes / 60.0;
          } else {
            totalHoursOnDuty += r.attendedFraction * 8.0;
          }
        }
      }

      summaries.add(
        GuardMonthlySummary(
          guardId: first.guardId,
          guardName: first.guardName,
          guardType: first.guardType,
          plannedPagi: plannedPagi,
          actualPagi: actualPagi,
          plannedSiang: plannedSiang,
          actualSiang: actualSiang,
          plannedMalam: plannedMalam,
          actualMalam: actualMalam,
          totalPlannedShifts: totalPlannedShifts,
          totalActualShifts: totalActualShifts,
          totalHoursOnDuty: totalHoursOnDuty,
          countPresent: countPresent,
          countLate: countLate,
          countAbsent: countAbsent,
          countLeave: countLeave,
          countSubstitute: countSubstitute,
          missedRounds: missedRounds,
          missedPhotos: missedPhotos,
          tasksAssigned: tasksAssigned,
          tasksDone: tasksDone,
        ),
      );
    }
    return summaries;
  }

  static List<DailyAnalyticsPoint> aggregateDailyPoints(
    List<GuardShiftAnalyticsRow> rows,
    int year,
    int month,
  ) {
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final Map<int, List<GuardShiftAnalyticsRow>> byDay = {};
    for (final r in rows) {
      if (r.shiftDate.year == year && r.shiftDate.month == month) {
        byDay.putIfAbsent(r.shiftDate.day, () => []).add(r);
      }
    }

    final points = <DailyAnalyticsPoint>[];
    for (int day = 1; day <= daysInMonth; day++) {
      final dayRows = byDay[day] ?? const [];
      int countPresent = 0;
      int countLate = 0;
      int countAbsent = 0;
      int countLeave = 0;
      int countMissedPhotos = 0;

      for (final r in dayRows) {
        if (r.status == 'hadir') countPresent++;
        if (r.status == 'telat') {
          countPresent++;
          countLate++;
        }
        if (r.status == 'pengganti') {
          countPresent++;
        }
        if (r.status == 'bolos') countAbsent++;
        if (r.status == 'izin') countLeave++;

        final diff = r.checkpointPhotosExpected - r.checkpointPhotosDone;
        if (diff > 0 && r.attendedFraction > 0) {
          countMissedPhotos += diff;
        }
      }

      points.add(
        DailyAnalyticsPoint(
          date: DateTime(year, month, day),
          countPresent: countPresent,
          countLate: countLate,
          countAbsent: countAbsent,
          countLeave: countLeave,
          countMissedPhotos: countMissedPhotos,
        ),
      );
    }
    return points;
  }
}

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';

/// Audit P0.1–P0.5: guard identity, check-in rules and payroll come from real
/// data (schedule + check-ins + patrol rounds), not hard-coded values.
void main() {
  KomplekRepository repoAt(DateTime wib) =>
      KomplekRepository.createPilotDemo(clock: () => wib);

  group('Guard identity', () {
    test('currentGuard follows the logged-in satpam account', () {
      final repo = repoAt(WibDateTime.wib(2026, 12, 7, 15, 38));
      expect(repo.currentGuard, isNull); // demo starts as a resident

      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
      );
      expect(repo.currentGuard?.id, 'guard_darto');
    });

    test('check-in on the post phone switches the active guard', () {
      // Night shift (22.00) for Pak Slamet; check in 20 minutes early.
      final repo = repoAt(WibDateTime.wib(2026, 12, 7, 21, 40));
      final res = repo.startGuardShift(
        guardId: 'guard_slamet',
        enteredPin: '123456',
        selfieCaptured: true,
      );
      expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
      expect(repo.currentGuard?.id, 'guard_slamet');
      expect(repo.activeAttendanceFor('guard_slamet'), isNotNull);
    });
  });

  group('Shift check-in rules (S01)', () {
    test('rejects a guard without a shift right now', () {
      final repo = repoAt(WibDateTime.wib(2026, 12, 7, 15, 38));
      final res = repo.startGuardShift(
        guardId: 'guard_joko', // pagi shift already ended at 14.00
        enteredPin: '123456',
        selfieCaptured: true,
      );
      expect(res.isFailure, isTrue);
      expect(res.errorOrNull!.code, 'NO_SHIFT_NOW');
    });

    test('rejects check-in more than 30 minutes before the shift', () {
      final repo = repoAt(WibDateTime.wib(2026, 12, 7, 21));
      final res = repo.startGuardShift(
        guardId: 'guard_slamet',
        enteredPin: '123456',
        selfieCaptured: true,
      );
      expect(res.errorOrNull?.code, 'NO_SHIFT_NOW');
    });

    test('selfie is mandatory', () {
      final repo = repoAt(WibDateTime.wib(2026, 12, 7, 21, 45));
      final res = repo.startGuardShift(
        guardId: 'guard_slamet',
        enteredPin: '123456',
        selfieCaptured: false,
      );
      expect(res.errorOrNull?.code, 'SELFIE_REQUIRED');
    });

    test('re-entering the same shift resumes instead of duplicating', () {
      final repo = repoAt(WibDateTime.wib(2026, 12, 7, 15, 38));
      final before = repo.attendances.length;
      final res = repo.startGuardShift(
        guardId: 'guard_darto',
        enteredPin: '123456',
        selfieCaptured: true,
      );
      expect(res.isSuccess, isTrue);
      expect(res.valueOrNull!.id, 'att_dec7_siang');
      expect(repo.attendances.length, before);
    });
  });

  group('Patrol round & attendance credit', () {
    test('active round belongs to the guard and completion is credited', () {
      var now = WibDateTime.wib(2026, 12, 7, 15, 38);
      final repo = KomplekRepository.createPilotDemo(clock: () => now);
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
      );
      final round = repo.activeRoundFor('guard_darto')!;
      expect(round.guardId, 'guard_darto');
      expect(round.status, PatrolRoundStatus.open);

      final attBefore = repo
          .activeAttendanceFor('guard_darto')!
          .completedRoundsCount;
      final remaining = repo.checkpoints.where((cp) {
        return round.photos.where((p) => p.checkpointId == cp.id).length <
            repo.config.patrolMinPhotosPerCheckpoint;
      }).toList();

      var seed = 1;
      for (final cp in remaining) {
        var have = round.photos.where((p) => p.checkpointId == cp.id).length;
        while (have < repo.config.patrolMinPhotosPerCheckpoint) {
          now = now.add(const Duration(seconds: 10));
          final res = repo.capturePatrolPhoto(
            roundId: round.id,
            checkpoint: cp,
            guardId: 'guard_darto',
            imageBytes: Uint8List.fromList(
              List<int>.generate(64, (i) => (seed * 97 + i * 31) % 256),
            ),
            latitude: cp.latitude,
            longitude: cp.longitude,
            gpsAccuracyMeters: 8,
            capturedAtWib: now,
          );
          expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
          seed++;
          have++;
        }
      }

      expect(
        repo.patrolRounds.firstWhere((r) => r.id == round.id).status,
        PatrolRoundStatus.valid,
      );
      expect(
        repo.activeAttendanceFor('guard_darto')!.completedRoundsCount,
        attBefore + 1,
      );
    });
  });

  group('Monthly attendance recap & payslip (S16 / P12)', () {
    test('recap is derived from November schedule and check-ins', () {
      final repo = repoAt(WibDateTime.wib(2026, 12, 7, 15, 38));
      const nov = BillingMonth(2026, 11);

      final darto = repo.attendanceRecapFor('guard_darto', nov);
      final ownShifts = repo.shiftAssignments
          .where(
            (a) =>
                a.guardId == 'guard_darto' &&
                !a.isWeeklyOffSlot &&
                a.shiftDateWib.month == 11,
          )
          .length;
      expect(darto.scheduledShifts, ownShifts.toDouble());
      expect(darto.attendedShifts, ownShifts - 1); // sick on 12 Nov
      expect(darto.absentShifts, 1);
      expect(darto.missedPatrolRounds, 1); // only 2 of 3 rounds on 25 Nov
      expect(darto.validPatrolRounds, (ownShifts - 1) * 3 - 1);

      final andi = repo.attendanceRecapFor('guard_andi', nov);
      expect(andi.scheduledShifts, greaterThan(0));
      expect(andi.attendedShifts, andi.scheduledShifts);
    });

    test('payslip uses the recap, so an absence lowers base pay', () {
      final repo = repoAt(WibDateTime.wib(2026, 12, 7, 15, 38));
      const nov = BillingMonth(2026, 11);
      final darto = repo.guards.firstWhere((g) => g.id == 'guard_darto');
      final slip = repo.payslipFor('guard_darto', nov);
      final recap = repo.attendanceRecapFor('guard_darto', nov);

      expect(slip.scheduledShifts, recap.scheduledShifts);
      expect(slip.attendedShifts, recap.attendedShifts);
      expect(slip.proratedBaseIdr, lessThan(darto.baseSalaryIdr));
      expect(
        slip.patrolDeductionAppliedIdr,
        recap.missedPatrolRounds * repo.config.missedRoundDeductionIdr,
      );
      expect(repo.lastClosedPayrollMonth, nov);
    });
  });
}

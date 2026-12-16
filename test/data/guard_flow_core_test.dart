import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Tahap A alur satpam: gaji bisa diatur, pengurus menunjuk pengganti di
/// jadwal, satpam mengakhiri shift (atau keluar otomatis 30 menit kemudian).
void main() {
  KomplekRepository asCoordinator(DateTime Function() clock) {
    final repo = KomplekRepository.createPilotDemo(clock: clock);
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere((u) => u.canManageGuards),
      mode: AppMode.pengurus,
    );
    return repo;
  }

  test('gaji satpam bisa diatur dan dipakai slip gaji', () {
    final repo = asCoordinator(() => WibDateTime.wib(2026, 12, 7, 15, 38));
    final res = repo.setGuardRates(
      guardId: 'guard_joko',
      baseSalaryIdr: 3100000,
      reserveShiftRateIdr: 120000,
    );
    expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
    final joko = repo.guards.firstWhere((g) => g.id == 'guard_joko');
    expect(joko.baseSalaryIdr, 3100000);
    expect(joko.reserveShiftRateIdr, 120000);

    final bad = repo.setGuardRates(
      guardId: 'guard_joko',
      baseSalaryIdr: -1,
      reserveShiftRateIdr: 0,
    );
    expect(bad.errorOrNull?.code, 'INVALID_AMOUNT');
  });

  test('pengurus menunjuk pengganti, lalu pengganti bisa masuk shift', () {
    var now = WibDateTime.wib(2026, 12, 7, 15, 38);
    final repo = asCoordinator(() => now);
    // Shift malam hari ini (22.00) atas nama Pak Slamet.
    final slot = repo.shiftAssignments.firstWhere(
      (a) =>
          a.shiftDateWib.day == 7 &&
          a.shiftDateWib.month == 12 &&
          a.shiftConfig.code == ShiftCode.malam,
    );
    final standIn = repo.guards.firstWhere(
      (g) => g.isActive && g.id != slot.guardId && g.id != 'guard_darto',
    );
    final res = repo.assignShiftGuard(
      assignmentId: slot.id,
      guardId: standIn.id,
    );
    expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
    expect(
      repo.shiftAssignments.firstWhere((a) => a.id == slot.id).guardId,
      standIn.id,
    );

    now = WibDateTime.wib(2026, 12, 7, 21, 45);
    final checkIn = repo.startGuardShift(
      guardId: standIn.id,
      enteredPin: '123456',
      selfieCaptured: true,
      skipLocalPinCheck: true,
    );
    expect(checkIn.isSuccess, isTrue, reason: checkIn.errorOrNull?.message);

    // Shift yang sudah dimasuki tidak bisa diganti lagi.
    final again = repo.assignShiftGuard(
      assignmentId: slot.id,
      guardId: slot.guardId!,
    );
    expect(again.errorOrNull?.code, 'SHIFT_LOCKED');
  });

  test('shift yang sudah selesai tidak bisa diganti', () {
    final repo = asCoordinator(() => WibDateTime.wib(2026, 12, 7, 15, 38));
    final pagi = repo.shiftAssignments.firstWhere(
      (a) =>
          a.shiftDateWib.day == 7 &&
          a.shiftDateWib.month == 12 &&
          a.shiftConfig.code == ShiftCode.pagi,
    );
    expect(repo.shiftReassignBlocker(pagi), isNotNull);
  });

  test('akhiri shift: HP pos kembali kosong, warga tidak melihatnya lagi', () {
    final repo = KomplekRepository.createPilotDemo(
      clock: () => WibDateTime.wib(2026, 12, 7, 21, 40),
    );
    final res = repo.startGuardShift(
      guardId: 'guard_slamet',
      enteredPin: '123456',
      selfieCaptured: true,
    );
    expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
    expect(repo.currentGuard?.id, 'guard_slamet');

    final end = repo.endGuardShift('guard_slamet');
    expect(end.valueOrNull, greaterThanOrEqualTo(1));
    expect(repo.currentGuard, isNull);
    expect(repo.activeAttendanceFor('guard_slamet'), isNull);
  });

  test('keluar otomatis 30 menit setelah shift berakhir', () {
    var now = WibDateTime.wib(2026, 12, 7, 21, 40);
    final repo = KomplekRepository.createPilotDemo(clock: () => now);
    expect(
      repo
          .startGuardShift(
            guardId: 'guard_slamet',
            enteredPin: '123456',
            selfieCaptured: true,
          )
          .isSuccess,
      isTrue,
    );
    // Shift malam berakhir 06.00; 06.20 masih tampil, 06.31 sudah keluar.
    now = WibDateTime.wib(2026, 12, 8, 6, 20);
    expect(repo.currentGuard?.id, 'guard_slamet');
    now = WibDateTime.wib(2026, 12, 8, 6, 31);
    expect(repo.currentGuard, isNull);
  });
}

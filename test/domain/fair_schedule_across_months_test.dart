import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/domain/engines/schedule_and_patrol_engine.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';

const _engine = ScheduleAndPatrolEngine();

GuardProfile _guard(int i) => GuardProfile(
  id: 'g$i',
  complexId: 'c1',
  userId: 'u$i',
  fullName: 'Satpam $i',
  initials: 'S$i',
  phone: '0812000$i',
  guardType: GuardType.permanent,
  phoneMode: GuardPhoneMode.postShared,
  baseSalaryIdr: 2000000,
  reserveShiftRateIdr: 50000,
  joinDateWib: DateTime.utc(2026),
);

ScheduleGenerationReport _month(
  int month, {
  required List<GuardProfile> guards,
  required List<ShiftConfig> shifts,
  List<ShiftAssignment> previous = const <ShiftAssignment>[],
}) => _engine
    .generateFairSchedule(
      complexId: 'c1',
      effectiveStartDate: DateTime.utc(2027, month),
      endDateInclusive: DateTime.utc(2027, month + 1, 0),
      todayWib: DateTime.utc(2027, month),
      orderedGuards: guards,
      shiftConfigs: shifts,
      previousAssignments: previous,
    )
    .valueOrNull!;

int _spread(
  Iterable<ShiftAssignment> all,
  List<GuardProfile> guards,
  bool Function(ShiftAssignment) where,
) {
  final counts = <String, int>{for (final g in guards) g.id: 0};
  for (final a in all.where(where)) {
    counts[a.guardId!] = counts[a.guardId!]! + 1;
  }
  final v = counts.values.toList()..sort();
  return v.last - v.first;
}

bool _isWeekend(ShiftAssignment a) => a.shiftDateWib.weekday >= 6;
bool _isNight(ShiftAssignment a) => a.shiftConfig.code == ShiftCode.malam;

void main() {
  final threeShifts = ShiftConfig.planFromStarts(const <int>[6, 14, 22]);
  final twoShifts = ShiftConfig.planFromStarts(const <int>[6, 18]);

  test('setahun jadwal bulanan tetap rata untuk 3 sampai 8 satpam', () {
    for (final shifts in <List<ShiftConfig>>[threeShifts, twoShifts]) {
      for (var n = 3; n <= 8; n++) {
        final guards = <GuardProfile>[for (var i = 0; i < n; i++) _guard(i)];
        var all = <ShiftAssignment>[];
        for (var m = 1; m <= 12; m++) {
          final report = _month(
            m,
            guards: guards,
            shifts: shifts,
            previous: all,
          );
          final reason = '${shifts.length} shift, $n satpam, bulan $m';
          expect(report.nightShiftDiff, lessThanOrEqualTo(2), reason: reason);
          expect(report.weekendShiftDiff, lessThanOrEqualTo(2), reason: reason);
          expect(report.openSlotsForReserve, isEmpty, reason: reason);
          expect(
            _spread(report.assignments, guards, (_) => true),
            lessThanOrEqualTo(3),
            reason: reason,
          );
          all = <ShiftAssignment>[...all, ...report.assignments];
        }
        final reason = '${shifts.length} shift, $n satpam, setahun';
        expect(_spread(all, guards, (_) => true), lessThan(3), reason: reason);
        expect(_spread(all, guards, _isNight), lessThan(4), reason: reason);
        expect(_spread(all, guards, _isWeekend), lessThan(4), reason: reason);
        for (var i = 1; i < all.length; i++) {
          expect(
            all[i].guardId,
            isNot(all[i - 1].guardId),
            reason: 'jaga beruntun, juga di pergantian bulan: $reason',
          );
        }
      }
    }
  });

  test('yang bulan lalu lebih banyak malam mendapat lebih sedikit', () {
    final guards = <GuardProfile>[for (var i = 0; i < 4; i++) _guard(i)];
    // Jadwal lama timpang: g0 selalu jaga malam.
    final old = <ShiftAssignment>[
      for (var day = 0; day < 31; day++)
        for (var s = 0; s < 3; s++)
          ShiftAssignment(
            id: 'old_${day}_$s',
            complexId: 'c1',
            shiftDateWib: DateTime.utc(2027, 1, 1 + day),
            shiftConfig: threeShifts[s],
            guardId: s == 2 ? 'g0' : 'g${1 + (day + s) % 3}',
          ),
    ];
    final feb = _month(2, guards: guards, shifts: threeShifts, previous: old);
    int nights(String id) =>
        feb.assignments.where((a) => _isNight(a) && a.guardId == id).length;
    for (final other in <String>['g1', 'g2', 'g3']) {
      expect(nights('g0'), lessThan(nights(other)));
    }
    // Tidak dibalas berlebihan: g0 tetap ikut jaga malam.
    expect(nights('g0'), greaterThanOrEqualTo(3));
    // Malam 31 Januari dijaga g0, jadi pagi 1 Februari orang lain.
    expect(feb.assignments.first.guardId, isNot('g0'));
  });

  test('satpam baru tidak disuruh mengejar bulan sebelum dia masuk', () {
    final before = <GuardProfile>[for (var i = 0; i < 3; i++) _guard(i)];
    final jan = _month(1, guards: before, shifts: threeShifts);
    final withNew = <GuardProfile>[...before, _guard(9)];
    final feb = _month(
      2,
      guards: withNew,
      shifts: threeShifts,
      previous: jan.assignments,
    );
    expect(_spread(feb.assignments, withNew, (_) => true), lessThan(3));
  });

  test('izin yang digantikan tidak dihitung sebagai utang shift', () {
    final guards = <GuardProfile>[for (var i = 0; i < 3; i++) _guard(i)];
    final jan = _month(1, guards: guards, shifts: threeShifts).assignments;
    // Lima shift g0 dijaga g1 karena izin.
    var swapped = 0;
    final withLeave = <ShiftAssignment>[
      for (final a in jan)
        if (a.guardId == 'g0' && swapped++ < 5) a.reassignedTo('g1') else a,
    ];
    List<String?> feb(List<ShiftAssignment> previous) => _month(
      2,
      guards: guards,
      shifts: threeShifts,
      previous: previous,
    ).assignments.map((a) => a.guardId).toList();
    expect(feb(withLeave), feb(jan));
  });

  test('2 satpam dan 2 shift: ditandai karena malam tidak bisa bergilir', () {
    final guards = <GuardProfile>[_guard(0), _guard(1)];
    final report = _month(1, guards: guards, shifts: twoShifts);
    expect(report.requiresBalanceReview, isTrue);
  });

  test('shift yang sedang berjalan tidak berpindah satpam', () {
    final guards = <GuardProfile>[for (var i = 0; i < 3; i++) _guard(i)];
    final day = DateTime.utc(2027, 1, 10);
    final running = ShiftAssignment(
      id: 'now',
      complexId: 'c1',
      shiftDateWib: day,
      shiftConfig: threeShifts[1],
      guardId: 'g2',
    );
    final report = _engine
        .generateFairSchedule(
          complexId: 'c1',
          effectiveStartDate: day,
          endDateInclusive: DateTime.utc(2027, 1, 31),
          todayWib: day,
          orderedGuards: guards,
          shiftConfigs: threeShifts,
          minEndAfterWib: DateTime.utc(2027, 1, 10, 15),
          previousAssignments: <ShiftAssignment>[running],
        )
        .valueOrNull!;
    expect(report.assignments.take(3).map((a) => a.guardId), <String>[
      'g2',
      'g0',
      'g1',
    ]);
  });
}

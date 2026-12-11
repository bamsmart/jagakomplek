import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/engines/schedule_and_patrol_engine.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

void main() {
  test(
    'S-22: generateMonthlySchedule with 1 guard never assigns 24h in a single day',
    () {
      const engine = ScheduleAndPatrolEngine();
      final guard = GuardProfile(
        id: 'g-1',
        complexId: 'cx-1',
        userId: 'u-g1',
        fullName: 'Pak Slamet',
        initials: 'PS',
        phone: '081234567890',
        guardType: GuardType.permanent,
        phoneMode: GuardPhoneMode.postShared,
        baseSalaryIdr: 2500000,
        reserveShiftRateIdr: 100000,
        joinDateWib: DateTime(2026),
      );
      const shifts = <ShiftConfig>[
        ShiftConfig(
          code: ShiftCode.pagi,
          label: 'Pagi',
          startHour: 6,
          endHour: 14,
        ),
        ShiftConfig(
          code: ShiftCode.siang,
          label: 'Siang',
          startHour: 14,
          endHour: 22,
        ),
        ShiftConfig(
          code: ShiftCode.malam,
          label: 'Malam',
          startHour: 22,
          endHour: 6,
        ),
      ];

      final res = engine.generateFairSchedule(
        complexId: 'cx-1',
        effectiveStartDate: DateTime.utc(2026, 12),
        endDateInclusive: DateTime.utc(2026, 12, 3),
        todayWib: DateTime.utc(2026, 12),
        orderedGuards: <GuardProfile>[guard],
        shiftConfigs: shifts,
      );
      expect(res.isSuccess, isTrue);
      // Day 1 can at most get 2 consecutive shifts (16h), never 3 (24h).
      final day1Shifts = res.valueOrNull!.assignments
          .where(
            (ShiftAssignment a) =>
                a.shiftDateWib == DateTime.utc(2026, 12) && a.guardId != null,
          )
          .length;
      expect(day1Shifts, lessThanOrEqualTo(2));
    },
  );

  test(
    'S-25: Dual-approval expense does not deduct balance until second approval',
    () {
      final repo = KomplekRepository.createPilotDemo();
      final bendahara = repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(CommitteePosition.bendahara),
      );
      final ketua = repo.demoAccounts.firstWhere(
        (u) =>
            u.committeePositions.contains(CommitteePosition.ketua) &&
            u.id != bendahara.id,
      );

      repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);
      final acc = repo.bankAccounts.firstWhere((a) => a.isActive);
      final balanceBefore = acc.balanceIdr;

      final expRes = repo.recordExpense(
        bankAccountId: acc.id,
        category: 'Perbaikan Gerbang',
        amountIdr: 1500000,
        description: 'Las pagar utama',
        hasReceiptPhoto: true,
      );
      expect(expRes.isSuccess, isTrue);
      final tx = expRes.valueOrNull!;
      expect(tx.requiresSecondApproval, isTrue);
      expect(tx.secondApprovedByUserId, isNull);

      // Balance must NOT be deducted yet while awaiting second approval!
      final balancePending = repo.bankAccounts
          .firstWhere((a) => a.id == acc.id)
          .balanceIdr;
      expect(balancePending, balanceBefore);

      // Second committee member approves -> balance is deducted now.
      repo.switchDemoAccount(ketua, mode: AppMode.pengurus);
      final approveRes = repo.approveSecondExpense(tx.id);
      expect(approveRes.isSuccess, isTrue);

      final balanceAfter = repo.bankAccounts
          .firstWhere((a) => a.id == acc.id)
          .balanceIdr;
      expect(balanceAfter, balanceBefore - 1500000);
    },
  );

  test('S-30: Hydrator maps null unique_code to 0 instead of 1', () {
    const profile = RemoteSessionProfile(
      hasActiveComplex: true,
      userId: 'u-1',
      complexId: 'cx-1',
      complexName: 'Komplek Test',
      fullName: 'Budi',
      phone: '081234567890',
      houseIds: <String>['h-1'],
    );
    const snapshot = RemoteComplexSnapshot(
      complexId: 'cx-1',
      houses: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'h-1',
          'block': 'A',
          'number': '01',
          'gang': 'Melati',
          'unique_code': null,
          'status': 'occupied',
        },
      ],
      registrationRequests: <Map<String, dynamic>>[],
      bankAccounts: <Map<String, dynamic>>[],
      feeComponents: <Map<String, dynamic>>[],
      guards: <Map<String, dynamic>>[],
      checkpoints: <Map<String, dynamic>>[],
      announcements: <Map<String, dynamic>>[],
      complaints: <Map<String, dynamic>>[],
      configurations: <String, dynamic>{},
    );

    final repo = SupabaseSnapshotHydrator.buildRepository(
      profile: profile,
      snapshot: snapshot,
    );
    expect(repo.houses.single.uniqueCode, 0);
  });
}

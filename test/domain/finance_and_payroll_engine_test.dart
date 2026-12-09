import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/config/complex_config.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/engines/finance_and_payroll_engine.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

void main() {
  const engine = FinanceAndPayrollEngine();
  const config = ComplexConfig(complexId: 'complex_1', complexName: 'Melati');

  final permanentGuard = GuardProfile(
    id: 'g_darto',
    complexId: 'complex_1',
    userId: 'u_darto',
    fullName: 'Pak Darto',
    initials: 'DS',
    phone: '0812',
    guardType: GuardType.permanent,
    phoneMode: GuardPhoneMode.postShared,
    baseSalaryIdr: 2600000,
    reserveShiftRateIdr: 100000,
    joinDateWib: WibDateTime.wib(2025, 1, 1),
  );

  final reserveGuard = GuardProfile(
    id: 'g_andi',
    complexId: 'complex_1',
    userId: 'u_andi',
    fullName: 'Pak Andi',
    initials: 'AN',
    phone: '0819',
    guardType: GuardType.reserve,
    phoneMode: GuardPhoneMode.personal,
    baseSalaryIdr: 0,
    reserveShiftRateIdr: 100000,
    joinDateWib: WibDateTime.wib(2026, 8, 1),
  );

  group('FinanceAndPayrollEngine (Task 5.11)', () {
    test(
      'expense requires receipt photo and dual approval > Rp1jt without self-approval',
      () {
        final noPhoto = TransactionEntry(
          id: 'tx_no',
          complexId: 'complex_1',
          bankAccountId: 'acc_1',
          type: TransactionType.expense,
          category: 'Operasional',
          amountIdr: 50000,
          txDateWib: WibDateTime.wib(2026, 12, 7),
          description: 'Beli kabel',
          inputByUserId: 'u_rina',
          inputByName: 'Rina',
          hasReceiptPhoto: false,
        );
        expect(
          engine.createExpense(entry: noPhoto, config: config).isFailure,
          isTrue,
        );

        final bigExpense = TransactionEntry(
          id: 'tx_big',
          complexId: 'complex_1',
          bankAccountId: 'acc_1',
          type: TransactionType.expense,
          category: 'Perbaikan',
          amountIdr: 1350000,
          txDateWib: WibDateTime.wib(2026, 12, 7),
          description: 'Pompa air pos',
          inputByUserId: 'u_rina',
          inputByName: 'Rina',
        );
        final created = engine
            .createExpense(entry: bigExpense, config: config)
            .valueOrNull!;
        expect(created.requiresSecondApproval, isTrue);

        const rina = UserAccount(
          id: 'u_rina',
          complexId: 'complex_1',
          fullName: 'Rina',
          phone: '0812',
          primaryRole: AppRole.warga,
          committeePositions: <CommitteePosition>[CommitteePosition.bendahara],
        );
        const hendra = UserAccount(
          id: 'u_hendra',
          complexId: 'complex_1',
          fullName: 'Hendra',
          phone: '0811',
          primaryRole: AppRole.warga,
          committeePositions: <CommitteePosition>[CommitteePosition.ketua],
        );

        final selfApprove = engine.approveExpenseSecond(
          expense: created,
          approver: rina,
        );
        expect(selfApprove.isFailure, isTrue);
        expect(selfApprove.errorOrNull!.code, 'SELF_APPROVAL_BLOCKED');

        final validApprove = engine.approveExpenseSecond(
          expense: created,
          approver: hendra,
        );
        expect(validApprove.isSuccess, isTrue);
        expect(validApprove.valueOrNull!.secondApprovedByUserId, 'u_hendra');
      },
    );

    test(
      'points cap at 2 activities/day, 20% salary deduction cap, rating fallback, bonus cap',
      () {
        final activities = <ExtraActivitySubmission>[
          ExtraActivitySubmission(
            id: 'a1',
            guardId: 'g_darto',
            activityType: 'Lampu',
            activityDateWib: WibDateTime.wib(2026, 12, 5, 9),
            pointsAwarded: 5,
            notes: '1',
            status: ApprovalStatus.approved,
          ),
          ExtraActivitySubmission(
            id: 'a2',
            guardId: 'g_darto',
            activityType: 'Pos',
            activityDateWib: WibDateTime.wib(2026, 12, 5, 11),
            pointsAwarded: 5,
            notes: '2',
            status: ApprovalStatus.approved,
          ),
          ExtraActivitySubmission(
            id: 'a3',
            guardId: 'g_darto',
            activityType: 'Ekstra ke-3 (harus diabaikan)',
            activityDateWib: WibDateTime.wib(2026, 12, 5, 15),
            pointsAwarded: 5,
            notes: '3',
            status: ApprovalStatus.approved,
          ),
        ];

        // 100 missed rounds = Rp1.000.000 uncapped, silently capped at 20% of 2.600.000 = 520.000
        final pts = engine.calculateGuardPointsAndDeductions(
          baseSalaryIdr: permanentGuard.baseSalaryIdr,
          validPatrolRoundsCount: 200,
          missedPatrolRoundsOnAttendedShifts: 100,
          approvedActivities: activities,
          config: config,
        );

        expect(pts.activityPoints, 10); // max 2/day
        expect(pts.totalPoints, 210);
        expect(pts.uncappedMissedRoundDeductionIdr, 1000000);
        expect(pts.cappedMissedRoundDeductionIdr, 520000);

        // Fewer than 5 citizen votes -> fallback 100% coordinator rating
        final fallbackRating = engine.calculateRatingMultiplier(
          rating: const GuardMonthlyRatingSummary(
            guardId: 'g_darto',
            periodMonth: BillingMonth(2026, 11),
            citizenStars: <int>[1, 1, 1], // only 3 votes -> ignored
            coordinatorStars: 4.5,
          ),
          config: config,
        );
        expect(fallbackRating.finalScore, 4.5);
        expect(fallbackRating.multiplier, 1.2);

        // 210 pts * Rp2000 * 1.2 = Rp504.000 -> capped at Rp300.000
        final slip = engine.calculateMonthlyPayslip(
          guard: permanentGuard,
          shiftLabel: 'Siang',
          periodMonth: const BillingMonth(2026, 11),
          scheduledShifts: 26,
          attendedShifts: 26,
          extraShiftsCount: 0,
          pointsSummary: pts,
          ratingSummary: const GuardMonthlyRatingSummary(
            guardId: 'g_darto',
            periodMonth: BillingMonth(2026, 11),
            citizenStars: <int>[5, 5, 5, 5, 5],
            coordinatorStars: 4.5,
          ),
          activeCashAdvance: null,
          config: config,
        );
        expect(slip.bonusIdr, 300000);
        expect(slip.netPayIdr, 2600000 + 300000 - 520000);
      },
    );

    test(
      'cash advance limits, carry-over when net <= 0, and THR allocation',
      () {
        expect(
          engine
              .validateCashAdvanceRequest(
                guard: permanentGuard,
                requestedAmountIdr: 1400000, // > 50% of 2.6jt
                existingAdvances: const <CashAdvance>[],
              )
              .isFailure,
          isTrue,
        );

        final carryOverSlip = engine.calculateMonthlyPayslip(
          guard: reserveGuard,
          shiftLabel: 'Cadangan',
          periodMonth: const BillingMonth(2026, 11),
          scheduledShifts: 0,
          attendedShifts: 0, // 0 shifts -> Rp0 gross
          extraShiftsCount: 0,
          pointsSummary: const PointsAndDeductionsSummary(
            patrolPoints: 0,
            activityPoints: 0,
            totalPoints: 0,
            uncappedMissedRoundDeductionIdr: 0,
            cappedMissedRoundDeductionIdr: 0,
          ),
          ratingSummary: const GuardMonthlyRatingSummary(
            guardId: 'g_andi',
            periodMonth: BillingMonth(2026, 11),
            citizenStars: <int>[],
            coordinatorStars: 4.0,
          ),
          activeCashAdvance: const CashAdvance(
            id: 'ca_1',
            guardId: 'g_andi',
            amountIdr: 300000,
            remainingIdr: 300000,
            reason: 'Sakit keluarga',
            isActive: true,
          ),
          config: config,
        );
        expect(carryOverSlip.netPayIdr, 0);
        expect(carryOverSlip.carryOverCashAdvanceIdr, 300000);

        final thr = engine.calculateThrAllocation(
          guards: <GuardProfile>[permanentGuard, reserveGuard],
          lebaranDateWib: WibDateTime.wib(2026, 3, 20),
          eligibleHouseCount: 40,
        );
        expect(thr.totalThrIdr, 2600000); // reserve excluded by default
        expect(thr.perHouseTotalIdr, 65000);
      },
    );

    test(
      'citizen activeness caps at 45, excludes anonymous complaints & cooldown houses',
      () {
        const house = House(
          id: 'h_a12',
          complexId: 'complex_1',
          block: 'A',
          number: '12',
          gang: 'Gang Melati',
          uniqueCode: 12,
          status: HouseStatus.occupied,
        );

        final complaints = <Complaint>[
          Complaint(
            id: 'c1',
            complexId: 'complex_1',
            houseId: 'h_a12',
            houseLabel: 'A-12',
            reporterUserId: 'u1',
            category: ComplaintCategory.lampuJalan,
            description: 'Anonim tidak boleh dapat poin',
            isAnonymous: true,
            status: ComplaintStatus.resolved,
            createdAtWib: WibDateTime.wib(2026, 12, 3),
          ),
          Complaint(
            id: 'c2',
            complexId: 'complex_1',
            houseId: 'h_a12',
            houseLabel: 'A-12',
            reporterUserId: 'u1',
            category: ComplaintCategory.sampah,
            description: 'Valid 1',
            isAnonymous: false,
            status: ComplaintStatus.resolved,
            createdAtWib: WibDateTime.wib(2026, 12, 4),
          ),
        ];

        final active = engine.calculateCitizenActiveness(
          house: house,
          periodMonth: const BillingMonth(2026, 12),
          ratedAllGuardsInWindow: true, // +10
          ratedWithinFirst24Hours: true, // +5
          ratingCompletedAtWib: WibDateTime.wib(2026, 12, 1, 9),
          houseComplaintsInMonth: complaints, // +5 (anon ignored)
          paidDuesByTenth: true, // +5
          attendedEventsCount: 5, // capped at +10
          isCommitteeHouse: false,
          recentWonMonths: const <BillingMonth>[],
          config: config,
        );

        expect(active.totalPoints, 35);
        expect(active.isEligibleForWin, isTrue);

        final inCooldown = engine.calculateCitizenActiveness(
          house: house,
          periodMonth: const BillingMonth(2026, 12),
          ratedAllGuardsInWindow: true,
          ratedWithinFirst24Hours: true,
          ratingCompletedAtWib: WibDateTime.wib(2026, 12, 1, 8),
          houseComplaintsInMonth: complaints,
          paidDuesByTenth: true,
          attendedEventsCount: 2,
          isCommitteeHouse: false,
          recentWonMonths: const <BillingMonth>[BillingMonth(2026, 10)],
          config: config,
        );
        expect(inCooldown.isEligibleForWin, isFalse);
      },
    );
  });
}

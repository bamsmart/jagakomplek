import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/config/complex_config.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/engines/billing_engine.dart';
import 'package:jaga_komplek/domain/engines/finance_and_payroll_engine.dart';
import 'package:jaga_komplek/domain/engines/schedule_and_patrol_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/widgets/hold_emergency_button.dart';

void main() {
  test(
    'S-17 & S-24: Payslip caps patrol deduction at prorated base, tracks carryOverDeficitIdr, and uses 1.0x neutral rating when unrated',
    () {
      const engine = FinanceAndPayrollEngine();
      final guard = GuardProfile(
        id: 'g-1',
        complexId: 'cx-1',
        userId: 'u-g1',
        fullName: 'Pak Slamet',
        initials: 'PS',
        phone: '081234567890',
        guardType: GuardType.permanent,
        phoneMode: GuardPhoneMode.postShared,
        baseSalaryIdr: 3000000,
        reserveShiftRateIdr: 100000,
        joinDateWib: DateTime(2026),
      );
      const config = ComplexConfig(complexId: 'cx-1', complexName: 'Komplek');
      const unrated = GuardMonthlyRatingSummary(
        guardId: 'g-1',
        periodMonth: BillingMonth(2026, 12),
        citizenStars: <int>[],
        coordinatorStars: 0,
      );

      final mult = engine.calculateRatingMultiplier(
        rating: unrated,
        config: config,
      );
      expect(mult.multiplier, 1.0);

      // 2 of 20 shifts attended -> proratedBase = 300,000; deduction 600,000 capped at 300,000.
      final slip = engine.calculateMonthlyPayslip(
        guard: guard,
        shiftLabel: 'Pagi',
        periodMonth: const BillingMonth(2026, 12),
        scheduledShifts: 20,
        attendedShifts: 2,
        extraShiftsCount: 0,
        pointsSummary: const PointsAndDeductionsSummary(
          patrolPoints: 0,
          activityPoints: 0,
          totalPoints: 0,
          uncappedMissedRoundDeductionIdr: 600000,
          cappedMissedRoundDeductionIdr: 600000,
        ),
        ratingSummary: unrated,
        activeCashAdvance: null,
        config: config,
        carryOverAdjustmentIdr: -100000,
      );
      expect(slip.patrolDeductionAppliedIdr, 300000);
      expect(slip.netPayIdr, 0);
      expect(slip.carryOverDeficitIdr, 100000);
    },
  );

  test(
    'S-19: allocateMultiMonthPayment flags underpayment even when some bills are paid',
    () {
      const engine = BillingEngine();
      const house = House(
        id: 'h-1',
        complexId: 'cx-1',
        block: 'A',
        gang: '1',
        number: '1',
        uniqueCode: 0,
        status: HouseStatus.occupied,
      );
      final bills = <BillItem>[
        const BillItem(
          id: 'b-1',
          complexId: 'cx-1',
          houseId: 'h-1',
          month: BillingMonth(2026, 10),
          componentId: 'c-1',
          label: 'Okt',
          amountIdr: 100000,
        ),
        const BillItem(
          id: 'b-2',
          complexId: 'cx-1',
          houseId: 'h-1',
          month: BillingMonth(2026, 11),
          componentId: 'c-1',
          label: 'Nov',
          amountIdr: 100000,
        ),
        const BillItem(
          id: 'b-3',
          complexId: 'cx-1',
          houseId: 'h-1',
          month: BillingMonth(2026, 12),
          componentId: 'c-1',
          label: 'Des',
          amountIdr: 100000,
        ),
      ];

      final res = engine.allocateMultiMonthPayment(
        house: house,
        allBills: bills,
        explicitMonthsOrder: const <BillingMonth>[
          BillingMonth(2026, 10),
          BillingMonth(2026, 11),
          BillingMonth(2026, 12),
        ],
        receivedTransferIdr: 250000,
      );
      expect(res.paidBillIds.length, 2);
      expect(res.isUnderpaid, isTrue);
      expect(res.shortfallIdr, 50000);
    },
  );

  test(
    'S-23: claimShiftOfferAtomic rejects expired and self-claimed offers',
    () {
      const engine = ScheduleAndPatrolEngine();
      const pagiCfg = ShiftConfig(
        code: ShiftCode.pagi,
        label: 'Pagi',
        startHour: 6,
        endHour: 14,
      );
      final assignment = ShiftAssignment(
        id: 'a-1',
        complexId: 'cx-1',
        guardId: 'g-1',
        shiftDateWib: DateTime.utc(2026, 12, 13),
        shiftConfig: pagiCfg,
      );
      final offer = ShiftOffer(
        id: 'off-1',
        assignmentId: 'a-1',
        shiftDateWib: DateTime.utc(2026, 12, 13),
        shiftConfig: pagiCfg,
        reason: 'Sakit',
        status: ShiftOfferStatus.open,
      );

      final selfClaim = engine.claimShiftOfferAtomic(
        offer: offer,
        guardId: 'g-1',
        nowWib: WibDateTime.wib(2026, 12, 13, 5),
        assignment: assignment,
      );
      expect(selfClaim.isFailure, isTrue);
      expect(selfClaim.errorOrNull?.code, 'SELF_CLAIM_FORBIDDEN');

      final expired = engine.claimShiftOfferAtomic(
        offer: offer,
        guardId: 'g-2',
        nowWib: WibDateTime.wib(2026, 12, 14, 10),
        assignment: assignment,
      );
      expect(expired.isFailure, isTrue);
      expect(expired.errorOrNull?.code, 'OFFER_EXPIRED');
    },
  );

  testWidgets('S-29: HoldEmergencyButton triggers via Semantics longPress', (
    WidgetTester tester,
  ) async {
    var triggers = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HoldEmergencyButton(onTriggered: () => triggers++),
        ),
      ),
    );

    tester.semantics.longPress(
      find.semantics.byAction(SemanticsAction.longPress),
    );
    await tester.pumpAndSettle();
    expect(triggers, 1);
  });
}

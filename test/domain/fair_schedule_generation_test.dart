import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/engines/schedule_and_patrol_engine.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';

void main() {
  test('generateFairSchedule rejects back-dated start date', () {
    final repo = KomplekRepository.createPilotDemo();
    final now = repo.nowWib;
    final yesterday = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: 1));
    final res = repo.draftFairScheduleForMonths(<BillingMonth>[
      BillingMonth(now.year, now.month),
    ], effectiveStartDate: yesterday);
    expect(res.isFailure, isTrue);
    expect(res.errorOrNull?.code, 'BACKDATE_NOT_ALLOWED');
  });

  test(
    'generateFairSchedule honors guard rotation order and distributes shifts fairly',
    () {
      const engine = ScheduleAndPatrolEngine();
      final guards = <GuardProfile>[
        for (final pair in <({String id, String name, String init})>[
          (id: 'g1', name: 'Budi', init: 'BD'),
          (id: 'g2', name: 'Surya', init: 'SY'),
          (id: 'g3', name: 'Kumis', init: 'KM'),
        ])
          GuardProfile(
            id: pair.id,
            complexId: 'c1',
            userId: 'u_${pair.id}',
            fullName: pair.name,
            initials: pair.init,
            phone: '0812000',
            guardType: GuardType.permanent,
            phoneMode: GuardPhoneMode.postShared,
            baseSalaryIdr: 2000000,
            reserveShiftRateIdr: 50000,
            joinDateWib: DateTime.utc(2026),
          ),
      ];
      final shifts = KomplekRepository.createPilotDemo().shiftConfigs;

      // Custom order: g3 (Pagi) -> g1 (Siang) -> g2 (Malam)
      final ordered = <GuardProfile>[guards[2], guards[0], guards[1]];
      final start = DateTime.utc(2026, 12, 15);
      final end = DateTime.utc(2027, 1, 13); // 30 days = 90 shifts

      final res = engine.generateFairSchedule(
        complexId: 'c1',
        effectiveStartDate: start,
        endDateInclusive: end,
        todayWib: start,
        orderedGuards: ordered,
        shiftConfigs: shifts,
      );
      expect(res.isSuccess, isTrue);
      final report = res.valueOrNull!;
      expect(report.assignments.length, 90);

      // Day 0 honors exact chosen order: Pagi=g3, Siang=g1, Malam=g2.
      expect(report.assignments[0].guardId, 'g3');
      expect(report.assignments[0].shiftConfig.code, ShiftCode.pagi);
      expect(report.assignments[1].guardId, 'g1');
      expect(report.assignments[1].shiftConfig.code, ShiftCode.siang);
      expect(report.assignments[2].guardId, 'g2');
      expect(report.assignments[2].shiftConfig.code, ShiftCode.malam);

      // Every guard gets equal total shifts (30 each) & balanced shift types.
      final totals = <String, int>{'g1': 0, 'g2': 0, 'g3': 0};
      for (final a in report.assignments) {
        totals[a.guardId!] = totals[a.guardId!]! + 1;
      }
      expect(totals.values.every((v) => v == 30), isTrue);
      expect(report.nightShiftDiff, lessThanOrEqualTo(1));
      expect(report.weekendShiftDiff, lessThanOrEqualTo(1));

      // No back-to-back consecutive shifts.
      for (var i = 1; i < report.assignments.length; i++) {
        expect(
          report.assignments[i].guardId,
          isNot(report.assignments[i - 1].guardId),
        );
      }

      // Empty shiftConfigs returns NO_SHIFTS failure.
      final noShiftRes = engine.generateFairSchedule(
        complexId: 'c1',
        effectiveStartDate: start,
        endDateInclusive: end,
        todayWib: start,
        orderedGuards: ordered,
        shiftConfigs: const <ShiftConfig>[],
      );
      expect(noShiftRes.isFailure, isTrue);
      expect(noShiftRes.errorOrNull?.code, 'NO_SHIFTS');
    },
  );

  testWidgets(
    'GuardScheduleCard lets coordinator choose start date and reorder guards',
    (tester) async {
      final repo = KomplekRepository.createPilotDemo();
      final ketua = repo.demoAccounts.firstWhere((u) => u.canManageGuards);
      repo.switchDemoAccount(ketua, mode: AppMode.pengurus);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: GuardScheduleCard(repository: repo),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('schedule_start_today_chip')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('schedule_start_tomorrow_chip')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('schedule_fairness_preview')),
        findsOneWidget,
      );

      // Select tomorrow and move the 2nd guard up to 1st (Pagi).
      await tester.tap(
        find.byKey(const ValueKey<String>('schedule_start_tomorrow_chip')),
      );
      await tester.pumpAndSettle();

      final secondGuardId = repo.guards
          .where((g) => g.isActive)
          .elementAt(1)
          .id;
      await tester.tap(
        find.byKey(ValueKey<String>('schedule_order_up_$secondGuardId')),
      );
      await tester.pumpAndSettle();

      final publishBtn = find.byKey(
        const ValueKey<String>('schedule_publish_btn'),
      );
      await tester.ensureVisible(publishBtn);
      await tester.pumpAndSettle();
      await tester.tap(publishBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('schedule_result_text')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/config/complex_config.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/engines/billing_engine.dart';
import 'package:jaga_komplek/domain/engines/receipt_likeness_checker.dart';
import 'package:jaga_komplek/domain/engines/schedule_and_patrol_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

void main() {
  test(
    'S-12: Hydrator does not expose activeGuardId to warga when another guard has open attendance',
    () {
      const profile = RemoteSessionProfile(
        hasActiveComplex: true,
        userId: 'u-warga-1',
        complexId: 'cx-1',
        complexName: 'Komplek Test',
        fullName: 'Budi Warga',
        phone: '081234567890',
        houseIds: <String>['h-1'],
      );
      const snapshot = RemoteComplexSnapshot(
        complexId: 'cx-1',
        houses: <Map<String, dynamic>>[],
        registrationRequests: <Map<String, dynamic>>[],
        bankAccounts: <Map<String, dynamic>>[],
        feeComponents: <Map<String, dynamic>>[],
        guards: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'g-1',
            'complex_id': 'cx-1',
            'user_id': 'u-guard-1',
            'full_name': 'Pak Slamet',
            'guard_type': 'permanent',
            'phone_mode': 'post_shared',
          },
        ],
        checkpoints: <Map<String, dynamic>>[],
        announcements: <Map<String, dynamic>>[],
        complaints: <Map<String, dynamic>>[],
        configurations: <String, dynamic>{},
        attendances: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'att-1',
            'assignment_id': 'assign-1',
            'guard_id': 'g-1',
            'login_at': '2026-12-14T10:00:00Z',
          },
        ],
      );

      final repo = SupabaseSnapshotHydrator.buildRepository(
        profile: profile,
        snapshot: snapshot,
      );
      expect(repo.currentGuard, isNull);
    },
  );

  test(
    'S-18: BillingEngine.verifyPayment generates distinct sanitized receipt numbers',
    () {
      const engine = BillingEngine();
      const verifier = UserAccount(
        id: 'u-bend',
        complexId: 'cx-1',
        fullName: 'Rina Bendahara',
        phone: '081234567890',
        primaryRole: AppRole.warga,
        committeePositions: <CommitteePosition>[CommitteePosition.bendahara],
      );
      final now = WibDateTime.wib(2026, 12, 14, 10);

      final p1 = PaymentSubmission(
        id: 'pay_100001',
        complexId: 'cx-1',
        houseId: 'h-1',
        houseLabel: 'Blok A / 07',
        submittedByUserId: 'u-1',
        submittedByName: 'Budi',
        months: const <BillingMonth>[BillingMonth(2026, 12)],
        baseAmountIdr: 150000,
        uniqueCodeIdr: 7,
        totalTransferIdr: 150007,
        bankAccountId: 'acc-1',
        submittedAtWib: now,
      );
      final p2 = PaymentSubmission(
        id: 'pay_100002',
        complexId: 'cx-1',
        houseId: 'h-1',
        houseLabel: 'Blok A / 07',
        submittedByUserId: 'u-1',
        submittedByName: 'Budi',
        months: const <BillingMonth>[BillingMonth(2026, 12)],
        baseAmountIdr: 150000,
        uniqueCodeIdr: 7,
        totalTransferIdr: 150007,
        bankAccountId: 'acc-1',
        submittedAtWib: now,
      );

      final r1 = engine.verifyPayment(
        verifier: verifier,
        payment: p1,
        approve: true,
        nowWib: now,
      );
      final r2 = engine.verifyPayment(
        verifier: verifier,
        payment: p2,
        approve: true,
        nowWib: now,
      );

      final kwt1 = r1.valueOrNull!.receiptNumber!;
      final kwt2 = r2.valueOrNull!.receiptNumber!;
      expect(kwt1, isNot(equals(kwt2)));
      expect(kwt1.contains(' '), isFalse);
      expect(kwt1.contains('/'), isFalse);
    },
  );

  test('S-20 & S-28: BankOcrNormalizer negations and reference regex', () {
    final failed = BankOcrNormalizer.parse('Transaksi tidak berhasil');
    expect(failed.status, OcrTransferStatus.failed);

    final noRef = BankOcrNormalizer.parse('Referensi: -\nTransfer Berhasil');
    expect(noRef.referenceNumber, isNull);
    expect(noRef.status, OcrTransferStatus.succeeded);
  });

  test(
    'S-21: ReceiptLikenessChecker awards date points and avoids substring amount false positives',
    () {
      final withDate = ReceiptLikenessChecker.check(
        ocrText: 'Transfer Berhasil\nBCA\n12 Des 2026\nNominal Rp 150.000',
        expectedAmountIdr: 50000,
        complexAccounts: const <BankAccount>[],
      );
      expect(
        withDate.reasons.any((String r) => r.contains('tanggal transaksi')),
        isTrue,
      );
      expect(
        withDate.reasons.any(
          (String r) => r.contains('Nominal tagihan sesuai'),
        ),
        isFalse,
      );
    },
  );

  test(
    'S-26: ComplexConfig & generatePatrolWindows clamp patrolIntervalHours >= 1',
    () {
      final cfg = ComplexConfig.fromJson(const <String, dynamic>{
        'patrolIntervalHours': 0,
      });
      expect(cfg.patrolIntervalHours, 1);

      const engine = ScheduleAndPatrolEngine();
      const malamCfg = ShiftConfig(
        code: ShiftCode.malam,
        label: 'Malam',
        startHour: 22,
        endHour: 6,
      );
      final assignment = ShiftAssignment(
        id: 'a-1',
        complexId: 'cx-1',
        guardId: 'g-1',
        shiftDateWib: DateTime.utc(2026, 12, 14),
        shiftConfig: malamCfg,
      );
      final windows = engine.generatePatrolWindows(
        assignment: assignment,
        config: const ComplexConfig(
          complexId: 'cx-1',
          complexName: 'Komplek',
          patrolIntervalHours: 0,
        ),
      );
      expect(windows.length, 8);
    },
  );

  test(
    'S-27: Active night shift after midnight still satisfies endWib.isAfter(now)',
    () {
      const malamCfg = ShiftConfig(
        code: ShiftCode.malam,
        label: 'Malam',
        startHour: 22,
        endHour: 6,
      );
      final nightShift = ShiftAssignment(
        id: 'a-night',
        complexId: 'cx-1',
        guardId: 'g-1',
        shiftDateWib: DateTime.utc(2026, 12, 14),
        shiftConfig: malamCfg,
      );
      final afterMidnight = WibDateTime.wib(2026, 12, 15, 2);
      expect(nightShift.endWib.isAfter(afterMidnight), isTrue);
    },
  );
}

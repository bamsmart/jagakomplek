import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/legacy_migration_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

KomplekRepository _demo() {
  final repo = KomplekRepository.createPilotDemo(
    clock: () => WibDateTime.wib(2026, 12, 10, 9),
  );
  repo.switchDemoAccount(
    repo.demoAccounts.firstWhere((u) => u.id == 'user_rina'),
    mode: AppMode.pengurus,
  );
  return repo;
}

void main() {
  group('ML-12: KomplekRepository tunggakan lama (demo)', () {
    test('hapus lunas di muka menagih ulang bulan itu', () {
      final repo = _demo();
      final b02 = repo.houses.firstWhere((h) => h.displayLabel == 'B-02');
      // Bulan depan: belum dibayar, tagihan rutinnya sudah terbit.
      final m = repo.currentBillingMonth.addMonths(1);
      bool hasRoutine() => repo.bills.any(
        (b) =>
            b.houseId == b02.id &&
            b.month == m &&
            b.origin == BillOrigin.routine,
      );
      final hadRoutine = hasRoutine();
      final saved = repo.localSaveHouseLegacy(
        houseId: b02.id,
        items: <LegacyBillInput>[
          LegacyBillInput(
            origin: BillOrigin.legacyPrepaid,
            month: m,
            amountIdr: 150000,
          ),
        ],
      );
      expect(saved.isSuccess, isTrue, reason: '${saved.errorOrNull?.code}');
      expect(hasRoutine(), isFalse);
      final prepaid = repo
          .legacyBillsForHouse(b02.id)
          .singleWhere((b) => b.origin == BillOrigin.legacyPrepaid);
      final del = repo.localAdjustLegacyBill(
        billId: prepaid.id,
        action: LegacyAdjustAction.delete,
        reason: 'Salah input',
      );
      expect(del.isSuccess, isTrue);
      expect(hasRoutine(), hadRoutine);
    });

    test('seed demo: C-09 menunggak bolong 2025 sebelum aplikasi', () {
      final repo = _demo();
      expect(repo.appStartMonth, const BillingMonth(2026, 1));
      expect(repo.legacySettings.isExplicitStart, isTrue);
      final c09 = repo.houses.firstWhere((h) => h.displayLabel == 'C-09');
      final s = repo.arrearsForHouse(c09.id);
      expect(s.priorMonths.first, const BillingMonth(2025, 8));
      expect(s.priorMonths, contains(const BillingMonth(2025, 11)));
      expect(s.priorMonths, isNot(contains(const BillingMonth(2025, 10))));
      expect(repo.billingYearsForHouse(c09.id), <int>[2025, 2026, 2027]);
      expect(repo.houseHasAnyOpenBill(c09.id), isTrue);
      expect(repo.legacyReviewOpen, isTrue);
    });

    test('simpan tunggakan per rumah: aturan bulan & konflik', () {
      final repo = _demo();
      final b02 = repo.houses.firstWhere((h) => h.displayLabel == 'B-02');
      final bad = repo.localSaveHouseLegacy(
        houseId: b02.id,
        items: const <LegacyBillInput>[
          LegacyBillInput(
            origin: BillOrigin.legacyArrears,
            month: BillingMonth(2026, 3),
            amountIdr: 150000,
          ),
        ],
      );
      expect(bad.errorOrNull?.code, 'LEGACY_MONTH_NOT_PAST');

      final ok = repo.localSaveHouseLegacy(
        houseId: b02.id,
        items: const <LegacyBillInput>[
          LegacyBillInput(
            origin: BillOrigin.legacyArrears,
            month: BillingMonth(2025, 11),
            amountIdr: 150000,
          ),
          LegacyBillInput(origin: BillOrigin.legacyLumpsum, amountIdr: 450000),
        ],
      );
      expect(ok.isSuccess, isTrue);
      expect(ok.valueOrNull!.inserted, 2);
      final legacy = repo.legacyBillsForHouse(b02.id);
      expect(legacy.map((b) => b.month), <BillingMonth>[
        const BillingMonth(2025, 11),
        const BillingMonth(2025, 12),
      ]);
      // Simpan ulang tanpa ganti: dilewati, tidak dobel.
      final again = repo.localSaveHouseLegacy(
        houseId: b02.id,
        items: const <LegacyBillInput>[
          LegacyBillInput(
            origin: BillOrigin.legacyArrears,
            month: BillingMonth(2025, 11),
            amountIdr: 200000,
          ),
        ],
      );
      expect(again.valueOrNull!.skipped, 1);
      expect(repo.legacyBillsForHouse(b02.id), hasLength(2));
      // Mode ganti: nominal diperbarui, gelondongan yang tak disebut dihapus.
      final replace = repo.localSaveHouseLegacy(
        houseId: b02.id,
        replace: true,
        items: const <LegacyBillInput>[
          LegacyBillInput(
            origin: BillOrigin.legacyArrears,
            month: BillingMonth(2025, 11),
            amountIdr: 200000,
          ),
        ],
      );
      expect(replace.valueOrNull!.updated, 1);
      expect(replace.valueOrNull!.deleted, 1);
      expect(repo.legacyBillsForHouse(b02.id).single.amountIdr, 200000);
    });

    test('bulan mulai: tidak bisa dimundurkan melewati pembayaran', () {
      final repo = _demo();
      final res = repo.localSetCutoffMonth(
        startMonth: const BillingMonth(2026, 6),
      );
      expect(res.errorOrNull?.code, 'CUTOFF_LOCKED');
      final conflict = repo.localSetCutoffMonth(
        startMonth: const BillingMonth(2025, 9),
      );
      expect(conflict.errorOrNull?.code, 'CUTOFF_CONFLICT');
    });

    test('sanggahan warga → pengurus setujui → bebas tanpa kas', () {
      final repo = _demo();
      final c09 = repo.houses.firstWhere((h) => h.displayLabel == 'C-09');
      final bill = repo.legacyBillsForHouse(c09.id).first;

      // Pengurus bukan penghuni C-09: tidak boleh menyanggah.
      final notMine = repo.localSubmitLegacyDispute(
        billId: bill.id,
        reason: 'Sudah bayar tunai',
      );
      expect(notMine.errorOrNull?.code, 'FORBIDDEN');

      final resident = repo.demoAccounts
          .firstWhere((u) => !u.hasCommitteeRole)
          .copyWith(houseIds: <String>[c09.id]);
      final committee = repo.currentUser;
      repo.switchDemoAccount(resident, mode: AppMode.warga);
      final sent = repo.localSubmitLegacyDispute(
        billId: bill.id,
        reason: 'Sudah bayar tunai ke bendahara lama',
      );
      expect(sent.isSuccess, isTrue, reason: sent.errorOrNull?.message);
      final dup = repo.localSubmitLegacyDispute(
        billId: bill.id,
        reason: 'Sudah bayar tunai ke bendahara lama',
      );
      expect(dup.errorOrNull?.code, 'DISPUTE_ALREADY_PENDING');

      repo.switchDemoAccount(committee, mode: AppMode.pengurus);
      expect(
        repo.lockInitialSetupAndOpen().errorOrNull?.code,
        'PENDING_LEGACY_DISPUTES',
      );
      final txBefore = repo.transactions.length;
      final decided = repo.localDecideLegacyDispute(
        disputeId: repo.pendingLegacyDisputes.single.id,
        approve: true,
      );
      expect(decided.isSuccess, isTrue);
      final after = repo.bills.firstWhere((b) => b.id == bill.id);
      expect(after.status, BillStatus.exempt);
      expect(repo.transactions.length, txBefore);
      expect(repo.pendingLegacyDisputes, isEmpty);
      expect(repo.lockInitialSetupAndOpen().isSuccess, isTrue);
      expect(repo.legacySettings.isLocked, isTrue);
      expect(repo.legacyReviewOpen, isFalse);
      expect(
        repo
            .localSetCutoffMonth(startMonth: const BillingMonth(2026, 2))
            .errorOrNull
            ?.code,
        'LEGACY_LOCKED',
      );
    });

    test('koreksi: bebaskan, ubah nominal, hapus', () {
      final repo = _demo();
      final c09 = repo.houses.firstWhere((h) => h.displayLabel == 'C-09');
      final bills = repo.legacyBillsForHouse(c09.id);
      expect(
        repo
            .localAdjustLegacyBill(
              billId: bills[0].id,
              action: LegacyAdjustAction.exempt,
              reason: '',
            )
            .errorOrNull
            ?.code,
        'REASON_REQUIRED',
      );
      expect(
        repo
            .localAdjustLegacyBill(
              billId: bills[0].id,
              action: LegacyAdjustAction.exempt,
              reason: 'Rapat RT',
            )
            .isSuccess,
        isTrue,
      );
      repo.localAdjustLegacyBill(
        billId: bills[1].id,
        action: LegacyAdjustAction.adjust,
        newAmountIdr: 100000,
        reason: 'Tarif lama 100 ribu',
      );
      repo.localAdjustLegacyBill(
        billId: bills[2].id,
        action: LegacyAdjustAction.delete,
        reason: 'Salah catat',
      );
      final now = repo.legacyBillsForHouse(c09.id);
      expect(now, hasLength(2));
      expect(now[0].status, BillStatus.exempt);
      expect(now[1].amountIdr, 100000);
      final routine = repo.bills.firstWhere(
        (b) => b.houseId == c09.id && !b.isLegacy,
      );
      expect(
        repo
            .localAdjustLegacyBill(
              billId: routine.id,
              action: LegacyAdjustAction.exempt,
              reason: 'Coba',
            )
            .errorOrNull
            ?.code,
        'NOT_LEGACY_BILL',
      );
    });

    test('matriks tahunan lokal tanpa nominal', () {
      final repo = _demo();
      final rows = repo.localYearlyStatusMatrix(2025);
      final c09 = rows.where((r) => r.block == 'C' && r.number == '09');
      expect(c09, hasLength(12));
      expect(
        c09.firstWhere((r) => r.month == const BillingMonth(2025, 8)).status,
        YearlyHouseStatus.unpaid,
      );
      expect(
        c09.firstWhere((r) => r.month == const BillingMonth(2025, 10)).status,
        YearlyHouseStatus.none,
      );
      expect(c09.every((r) => r.isPreApp), isTrue);
    });
  });

  group('ML-10: hydrator memetakan kolom & config migrasi', () {
    test('bill_origin, legacy_note, sanggahan, dan kunci setup awal', () {
      final row = SupabaseSnapshotHydrator.mapBillRow(
        <String, dynamic>{
          'id': 'b1',
          'house_id': 'h1',
          'billing_month': '2026-10-01',
          'component_id': null,
          'item_label': 'IPL pra-aplikasi',
          'amount_idr': 150000,
          'paid_amount_idr': 0,
          'status': 'unpaid',
          'bill_origin': 'legacy_arrears',
          'legacy_note': ' rekap WA ',
          'created_by': 'u1',
        },
        complexId: 'c',
        nowWib: WibDateTime.wib(2027, 1, 5),
      );
      expect(row.origin, BillOrigin.legacyArrears);
      expect(row.legacyNote, 'rekap WA');
      expect(row.createdBy, 'u1');
      expect(row.componentId, '');

      final disputes = SupabaseSnapshotHydrator.mapLegacyDisputes(
        <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'd1',
            'house_id': 'h1',
            'bill_id': 'b1',
            'reason': 'Sudah bayar',
            'status': 'pending',
            'created_at': '2027-01-03T02:00:00Z',
          },
          <String, dynamic>{'id': 'broken'},
        ],
      );
      expect(disputes.single.isPending, isTrue);
      expect(
        SupabaseDataGateway.sliceForTable('legacy_bill_disputes'),
        SnapshotSlice.paymentsAndBills,
      );
      expect(
        SupabaseDataGateway.liveTablesForRole(
          primaryRole: 'warga',
          isCommittee: false,
          isPosDevice: false,
        ),
        contains('legacy_bill_disputes'),
      );
    });
  });
}

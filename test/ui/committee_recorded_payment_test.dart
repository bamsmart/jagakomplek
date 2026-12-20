import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_finance_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_residents_billing_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_payment_dialogs.dart';
import 'package:jaga_komplek/ui/features/warga/bills_and_payment_views.dart';
import 'package:jaga_komplek/ui/features/warga/kas_and_status_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_home_view.dart';
import 'package:jaga_komplek/ui/features/warga/warga_secondary_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

Widget _wrapApp(
  Widget home, {
  Locale locale = const Locale('id'),
  double textScale = 1.0,
}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: appLocalizationsDelegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: home,
  );
}

void main() {
  group('CI-17 Catat Pembayaran Warga — End-to-End & 360 dp', () {
    testWidgets(
      'Sheet terpadu: Transfer Bank (via WA), multi-bulan, validasi KP-1, & banner saldo kredit',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 920));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final now = DateTime(2026, 12, 21, 10);
        final repo = KomplekRepository.createPilotDemo(clock: () => now);
        final bendahara = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);

        final houseA12 = repo.houses.firstWhere(
          (h) => h.displayLabel == 'A-12',
        );
        final bank = repo.bankAccounts.firstWhere(
          (a) => !a.isCashRegister && a.isActive,
        );
        final initialBalance = bank.balanceIdr;

        // Buat saldo kredit aktif pada B-11 agar banner kredit teruji.
        final houseB11 = repo.houses.firstWhere(
          (h) => h.displayLabel == 'B-11',
        );
        final seedCredit = await repo.recordCommitteePayment(
          houseId: houseB11.id,
          billingMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: bank.id,
          amountIdr: 250000,
          bankReference: 'TRF-SEED-CREDIT',
        );
        expect(seedCredit.isSuccess, isTrue);

        CommitteePaymentSheetResult? sheetResult;
        await tester.pumpWidget(
          _wrapApp(
            Scaffold(
              body: Builder(
                builder: (ctx) => Column(
                  children: <Widget>[
                    ElevatedButton(
                      key: const ValueKey<String>('open_a12_sheet'),
                      onPressed: () async {
                        sheetResult = await showRecordCommitteePaymentSheet(
                          context: ctx,
                          repository: repo,
                          initialHouse: houseA12,
                          allowHouseSelection: false,
                          allowSaveAndNext: false,
                        );
                      },
                      child: const Text('Buka A-12'),
                    ),
                    ElevatedButton(
                      key: const ValueKey<String>('open_b11_sheet'),
                      onPressed: () async {
                        await showRecordCommitteePaymentSheet(
                          context: ctx,
                          repository: repo,
                          initialHouse: repo.houses.firstWhere(
                            (h) => h.id == houseB11.id,
                          ),
                          allowHouseSelection: false,
                          allowSaveAndNext: false,
                        );
                      },
                      child: const Text('Buka B-11'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Cek banner saldo kredit aktif pada rumah B-11.
        await tester.tap(find.byKey(const ValueKey<String>('open_b11_sheet')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('committee_payment_credit_banner')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('dialog_close_btn')),
        );
        await tester.pumpAndSettle();

        // 2. Buka sheet untuk A-12 (Transfer WA multi-bulan + KP-1).
        await tester.tap(find.byKey(const ValueKey<String>('open_a12_sheet')));
        await tester.pumpAndSettle();

        // Default method adalah Transfer Bank (via WA).
        final transferChip = tester.widget<ChoiceChip>(
          find.byKey(
            const ValueKey<String>('committee_payment_method_transfer'),
          ),
        );
        expect(transferChip.selected, isTrue);

        // KP-1: tanpa foto & tanpa ref, hint tampil & tombol konfirmasi nonaktif.
        expect(
          find.byKey(const ValueKey<String>('committee_payment_kp1_hint')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('cash_payment_confirm_btn')),
              )
              .onPressed,
          isNull,
        );

        // Pilih bulan kedua (Januari 2027) agar menjadi multi-bulan (2 bulan = Rp 400.000).
        final janCheckbox = find.byKey(
          const ValueKey<String>('committee_payment_month_2027_1'),
        );
        if (janCheckbox.evaluate().isNotEmpty) {
          await tester.ensureVisible(janCheckbox);
          await tester.tap(janCheckbox);
          await tester.pumpAndSettle();
        } else {
          final toggleAll = find.byKey(
            const ValueKey<String>('committee_payment_toggle_all_months_btn'),
          );
          if (toggleAll.evaluate().isNotEmpty) {
            await tester.ensureVisible(toggleAll);
            await tester.tap(toggleAll);
            await tester.pumpAndSettle();
          }
        }

        // Isi nomor referensi mutasi bank >= 3 karakter & nama pengirim.
        final refField = find.byKey(
          const ValueKey<String>('committee_payment_bank_ref_field'),
        );
        await tester.ensureVisible(refField);
        await tester.enterText(refField, 'TRF-BCA-WA-1201');
        await tester.pumpAndSettle();

        final senderField = find.byKey(
          const ValueKey<String>('committee_payment_sender_field'),
        );
        await tester.ensureVisible(senderField);
        await tester.enterText(senderField, 'Siti (istri Pak Budi)');
        await tester.pumpAndSettle();

        // Hint KP-1 hilang dan tombol simpan aktif.
        expect(
          find.byKey(const ValueKey<String>('committee_payment_kp1_hint')),
          findsNothing,
        );
        final confirmBtnFinder = find.byKey(
          const ValueKey<String>('cash_payment_confirm_btn'),
        );
        expect(
          tester.widget<FilledButton>(confirmBtnFinder).onPressed,
          isNotNull,
        );

        await tester.ensureVisible(confirmBtnFinder);
        await tester.tap(confirmBtnFinder);
        await tester.pumpAndSettle();

        expect(sheetResult, isNotNull);
        expect(sheetResult!.recordedCount, 1);
        final recorded = sheetResult!.lastOutcome!.payment;
        expect(recorded.paymentChannel, PaymentChannel.committeeTransfer);
        expect(recorded.bankReference, 'TRF-BCA-WA-1201');
        expect(recorded.senderName, 'Siti (istri Pak Budi)');
        expect(recorded.months.contains(const BillingMonth(2026, 12)), isTrue);
        final updatedBank = repo.bankAccounts.firstWhere(
          (a) => a.id == bank.id,
        );
        expect(
          updatedBank.balanceIdr,
          greaterThan(initialBalance + 250000),
        );
        expect(
          repo.houseStatusForMonth(houseA12.id, const BillingMonth(2026, 12)),
          BillStatus.paid,
        );
      },
    );

    testWidgets(
      'Tab Keuangan quick entry: Simpan & Catat Berikutnya mencatat 2 rumah berurutan tanpa tutup sheet',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 920));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final now = DateTime(2026, 12, 21, 10);
        final repo = KomplekRepository.createPilotDemo(clock: () => now);
        final bendahara = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);

        final houseB05 = repo.houses.firstWhere(
          (h) => h.displayLabel == 'B-05',
        );
        final houseB11 = repo.houses.firstWhere(
          (h) => h.displayLabel == 'B-11',
        );

        await tester.pumpWidget(
          _wrapApp(
            Scaffold(
              body: SingleChildScrollView(
                child: AdminFinanceReportsSection(repository: repo),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Ketuk tombol cepat di Tab Keuangan.
        final quickBtn = find.byKey(
          const ValueKey<String>('finance_record_committee_payment_btn'),
        );
        await tester.ensureVisible(quickBtn);
        await tester.tap(quickBtn);
        await tester.pumpAndSettle();

        // Rumah pertama: B-05
        final searchField = find.byKey(
          const ValueKey<String>('committee_payment_house_search_field'),
        );
        await tester.enterText(searchField, 'B-05');
        await tester.pumpAndSettle();

        final pickB05 = find.byKey(
          ValueKey<String>('committee_payment_pick_house_${houseB05.id}'),
        );
        await tester.ensureVisible(pickB05);
        await tester.tap(pickB05);
        await tester.pumpAndSettle();

        final refField = find.byKey(
          const ValueKey<String>('committee_payment_bank_ref_field'),
        );
        await tester.ensureVisible(refField);
        await tester.enterText(refField, 'TRF-BATCH-001');
        await tester.pumpAndSettle();

        final saveAndNextBtn = find.byKey(
          const ValueKey<String>('committee_payment_save_and_next_btn'),
        );
        await tester.ensureVisible(saveAndNextBtn);
        await tester.tap(saveAndNextBtn);
        await tester.pumpAndSettle();

        // Sheet tetap terbuka, banner batch tampil, dan pencarian rumah kembali muncul.
        expect(
          find.byKey(const ValueKey<String>('committee_payment_batch_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Total sesi ini: 1 rumah'), findsOneWidget);
        expect(
          find.byKey(
            const ValueKey<String>('committee_payment_house_search_field'),
          ),
          findsOneWidget,
        );

        // Rumah kedua: B-11
        await tester.enterText(
          find.byKey(
            const ValueKey<String>('committee_payment_house_search_field'),
          ),
          'B-11',
        );
        await tester.pumpAndSettle();

        final pickB11 = find.byKey(
          ValueKey<String>('committee_payment_pick_house_${houseB11.id}'),
        );
        await tester.ensureVisible(pickB11);
        await tester.tap(pickB11);
        await tester.pumpAndSettle();

        final refField2 = find.byKey(
          const ValueKey<String>('committee_payment_bank_ref_field'),
        );
        await tester.ensureVisible(refField2);
        await tester.enterText(refField2, 'TRF-BATCH-002');
        await tester.pumpAndSettle();

        await tester.ensureVisible(saveAndNextBtn);
        await tester.tap(saveAndNextBtn);
        await tester.pumpAndSettle();

        expect(find.textContaining('Total sesi ini: 2 rumah'), findsOneWidget);

        // Tutup sesi batch lewat tombol Selesai.
        final doneBtn = find.text('Selesai');
        await tester.ensureVisible(doneBtn);
        await tester.tap(doneBtn);
        await tester.pumpAndSettle();

        expect(
          repo.payments.any((p) => p.bankReference == 'TRF-BATCH-001'),
          isTrue,
        );
        expect(
          repo.payments.any((p) => p.bankReference == 'TRF-BATCH-002'),
          isTrue,
        );
      },
    );

    testWidgets(
      'P04 & FinanceApprovalsCard: pembatalan <24 jam vs >24 jam (AB-26) dengan badge persetujuan',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 920));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var currentTime = DateTime(2026, 12, 21, 10);
        final repo = KomplekRepository.createPilotDemo(
          clock: () => currentTime,
        );
        final bendahara = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);

        final houseB05 = repo.houses.firstWhere(
          (h) => h.displayLabel == 'B-05',
        );
        final bank = repo.bankAccounts.firstWhere(
          (a) => !a.isCashRegister && a.isActive,
        );

        // 1. Catat transfer WA untuk Desember 2026 lalu majukan waktu 25 jam (>24 jam).
        final oldRec = await repo.recordCommitteePayment(
          houseId: houseB05.id,
          billingMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: bank.id,
          bankReference: 'TRF-OLD-25H',
        );
        expect(oldRec.isSuccess, isTrue);
        final oldPayId = oldRec.valueOrNull!.payment.id;

        currentTime = DateTime(2026, 12, 22, 11);

        // 2. Catat pembayaran tunai baru (<24 jam) untuk Januari 2027.
        final freshRec = await repo.recordCommitteePayment(
          houseId: houseB05.id,
          billingMonths: const <BillingMonth>[BillingMonth(2027, 1)],
          method: CommitteePaymentMethod.cash,
          notes: 'Tunai baru',
        );
        expect(freshRec.isSuccess, isTrue);
        final freshPayId = freshRec.valueOrNull!.payment.id;

        await tester.pumpWidget(
          _wrapApp(
            Scaffold(
              body: SingleChildScrollView(
                child: AdminHousesResidentsSection(repository: repo),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Buka detail rumah B-05 di P04.
        final b05Finder = find.textContaining('B-05').first;
        await tester.ensureVisible(b05Finder);
        await tester.pumpAndSettle();
        await tester.tap(b05Finder);
        await tester.pumpAndSettle();

        // Verifikasi tombol <24 jam dan tombol >24 jam keduanya tampil sesuai aturan.
        final freshBtn = find.byKey(
          ValueKey<String>('reverse_cash_btn_$freshPayId'),
        );
        final oldBtn = find.byKey(
          ValueKey<String>('request_reverse_btn_$oldPayId'),
        );
        await tester.ensureVisible(freshBtn);
        expect(freshBtn, findsOneWidget);
        await tester.ensureVisible(oldBtn);
        expect(oldBtn, findsOneWidget);
        expect(
          find.text('Ajukan Pembatalan (Perlu Persetujuan Pengurus Lain)'),
          findsOneWidget,
        );

        // 1. Ajukan pembatalan >24 jam (AB-26): status pembayaran belum langsung reversed.
        await tester.tap(oldBtn);
        await tester.pumpAndSettle();

        expect(find.text('Lewat 24 jam · Perlu pengurus lain'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey<String>('reverse_cash_reason_field')),
          'Duplikat mutasi rekening',
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('reverse_cash_confirm_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          repo.payments.firstWhere((p) => p.id == oldPayId).status,
          PaymentStatus.approved,
        );
        expect(
          find.textContaining('dikirim ke Persetujuan Keuangan (AB-26)'),
          findsOneWidget,
        );

        // 2. Batalkan pencatatan <24 jam: langsung dibalikkan.
        await tester.ensureVisible(freshBtn);
        await tester.tap(freshBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('reverse_cash_reason_field')),
          'Salah nominal tunai',
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('reverse_cash_confirm_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          repo.payments.firstWhere((p) => p.id == freshPayId).status,
          PaymentStatus.reversed,
        );
      },
    );

    testWidgets(
      'UI Warga (W08, W01, W02, W11): Transfer Bank vs Tunai, badge KP-5, bukti transfer, bayar sebagian, lunas & batal',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 920));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final now = DateTime(2026, 12, 21, 10);
        final repo = KomplekRepository.createPilotDemo(clock: () => now);
        final bendahara = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        final wargaA12 = repo.demoAccounts.firstWhere(
          (u) => u.id == 'user_budi',
        );
        final houseA12 = repo.houses.firstWhere(
          (h) => h.displayLabel == 'A-12',
        );
        final bank = repo.bankAccounts.firstWhere(
          (a) => !a.isCashRegister && a.isActive,
        );

        // Pengurus mencatat Transfer WA sebagian (Rp 100.000 dari Rp 200.000) + bukti foto.
        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);
        final partialRes = await repo.recordCommitteePayment(
          houseId: houseA12.id,
          billingMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: bank.id,
          amountIdr: 100000,
          proofImageBytes: Uint8List.fromList(<int>[137, 80, 78, 71, 13, 10]),
          bankReference: 'TRF-WA-A12-PARTIAL',
          senderName: 'Ibu Budi',
          notes: 'Cicilan pertama via WA',
        );
        expect(partialRes.isSuccess, isTrue);
        final partialPayId = partialRes.valueOrNull!.payment.id;

        // Pindah ke akun warga A-12.
        repo.switchDemoAccount(wargaA12, mode: AppMode.warga);
        final nav = AppNavigationController();

        // 1. Cek W08 PaymentHistoryView: Transfer Bank, badge KP-5, ref, tombol bukti transfer.
        await tester.pumpWidget(
          _wrapApp(PaymentHistoryView(repository: repo, nav: nav)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(ValueKey<String>('w08_payment_method_$partialPayId')),
          findsOneWidget,
        );
        expect(find.textContaining('Transfer Bank'), findsWidgets);
        expect(
          find.byKey(ValueKey<String>('w08_committee_badge_$partialPayId')),
          findsOneWidget,
        );
        expect(
          find.text('Dicatat oleh Rina Wulandari · Transfer via WhatsApp'),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('w08_bank_ref_$partialPayId')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('w08_view_proof_btn_$partialPayId')),
          findsOneWidget,
        );
        expect(find.text('Lihat bukti transfer'), findsOneWidget);

        // 2. Cek W01 WargaHomeView menampilkan ringkasan bayar sebagian.
        await tester.pumpWidget(
          _wrapApp(WargaHomeView(repository: repo, nav: nav)),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Sudah dibayar ${RupiahFormatter.format(100000)} · Sisa tagihan belum lunas',
          ),
          findsOneWidget,
        );

        // 3. Cek W02 BillsCalendarView: status Bayar sebagian + rincian sudah dibayar & sisa.
        final draft = PaymentDraftController.forRepository(repo);
        await tester.pumpWidget(
          _wrapApp(
            BillsCalendarView(repository: repo, nav: nav, draft: draft),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Bayar sebagian'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('w02_partial_paid_amt')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('w02_partial_rem_amt')),
          findsOneWidget,
        );

        // Buka kuitansi / rincian pembayaran di W02 -> pastikan tombol bukti & pencatat tampil.
        final receiptBtn = find.byKey(
          const ValueKey<String>('w02_view_receipt_btn'),
        );
        await tester.ensureVisible(receiptBtn);
        await tester.tap(receiptBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('w02_receipt_view_proof_btn')),
          findsOneWidget,
        );
        expect(find.text('Dicatat oleh: Rina Wulandari'), findsOneWidget);
        Navigator.of(tester.element(find.byType(BillsCalendarView))).pop();
        await tester.pumpAndSettle();

        // 4. Cek W11 AllHousesStatusView menampilkan "Bayar sebagian · Sisa Rp100.000".
        await tester.pumpWidget(
          _wrapApp(AllHousesStatusView(repository: repo, nav: nav)),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Bayar sebagian · Sisa ${RupiahFormatter.format(100000)}',
          ),
          findsOneWidget,
        );

        // 5. Pengurus melunasi sisa Rp 100.000 via Tunai -> cek W02 langsung Lunas & W08 bedakan Tunai vs Transfer Bank.
        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);
        final restRes = await repo.recordCommitteePayment(
          houseId: houseA12.id,
          billingMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          method: CommitteePaymentMethod.cash,
          amountIdr: 100000,
          notes: 'Pelunasan tunai',
        );
        expect(restRes.isSuccess, isTrue);
        final cashPayId = restRes.valueOrNull!.payment.id;

        repo.switchDemoAccount(wargaA12, mode: AppMode.warga);
        await tester.pumpWidget(
          _wrapApp(
            BillsCalendarView(repository: repo, nav: nav, draft: draft),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Lunas'), findsWidgets);

        await tester.pumpWidget(
          _wrapApp(PaymentHistoryView(repository: repo, nav: nav)),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Dicatat tunai oleh Rina Wulandari'),
          findsOneWidget,
        );

        // 6. Pengurus membatalkan pelunasan tunai (<24 jam) -> W08 menampilkan alasan pembatalan (bukan sanggah tolak).
        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);
        final revRes = await repo.reverseCommitteePayment(
          paymentId: cashPayId,
          reason: 'Salah nominal tunai',
        );
        expect(revRes.isSuccess, isTrue);

        repo.switchDemoAccount(wargaA12, mode: AppMode.warga);
        await tester.pumpWidget(
          _wrapApp(PaymentHistoryView(repository: repo, nav: nav)),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Alasan pembatalan: Salah nominal tunai'),
          findsOneWidget,
        );
        expect(find.text('Sanggah penolakan (W12)'), findsNothing);
      },
    );

    testWidgets(
      'Layout sempit 360 dp + skala teks 1.3x: bebas RenderFlex overflow (Pengurus & Warga, multi-bahasa)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final now = DateTime(2026, 12, 21, 10);
        final repo = KomplekRepository.createPilotDemo(clock: () => now);
        final bendahara = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        final wargaA12 = repo.demoAccounts.firstWhere(
          (u) => u.id == 'user_budi',
        );
        final houseA12 = repo.houses.firstWhere(
          (h) => h.displayLabel == 'A-12',
        );
        final bank = repo.bankAccounts.firstWhere(
          (a) => !a.isCashRegister && a.isActive,
        );

        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);
        await repo.recordCommitteePayment(
          houseId: houseA12.id,
          billingMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: bank.id,
          amountIdr: 250000,
          proofImageBytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
          bankReference: 'TRF-360DP-LONG-REF-001',
          senderName: 'Siti Aminah (istri Pak Budi)',
          notes: 'Transfer via WhatsApp grup RT',
        );

        // 1. Uji bottom sheet pengurus pada 360 dp + 1.3x text scale.
        await tester.pumpWidget(
          _wrapApp(
            Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    key: const ValueKey<String>('open_narrow_sheet'),
                    onPressed: () {
                      showRecordCommitteePaymentSheet(
                        context: ctx,
                        repository: repo,
                        initialHouse: repo.houses.firstWhere(
                          (h) => h.id == houseA12.id,
                        ),
                        allowHouseSelection: true,
                        allowSaveAndNext: true,
                      );
                    },
                    child: const Text('Buka'),
                  ),
                ),
              ),
            ),
            textScale: 1.3,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('open_narrow_sheet')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 2. Uji W08 PaymentHistoryView pada 360 dp + 1.3x untuk ID, EN, dan JV.
        repo.switchDemoAccount(wargaA12, mode: AppMode.warga);
        final nav = AppNavigationController();
        for (final locale in const <Locale>[
          Locale('id'),
          Locale('en'),
          Locale('jv'),
          Locale('su'),
          Locale('bew'),
        ]) {
          await tester.pumpWidget(
            _wrapApp(
              PaymentHistoryView(repository: repo, nav: nav),
              locale: locale,
              textScale: 1.3,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        // Pastikan lokalisasi EN merender teks Inggris dengan benar.
        await tester.pumpWidget(
          _wrapApp(
            PaymentHistoryView(repository: repo, nav: nav),
            locale: const Locale('en'),
            textScale: 1.3,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('View transfer proof'), findsOneWidget);
        expect(
          find.text('Recorded by Rina Wulandari · Transfer via WhatsApp'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}

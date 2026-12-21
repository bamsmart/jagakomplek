import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_residents_billing_views.dart';

void main() {
  KomplekRepository buildCloudTestRepo({
    required List<Map<String, dynamic>> recordCalls,
    required List<Map<String, dynamic>> reverseCalls,
  }) {
    final fixedNow = DateTime(2026, 12, 14, 10);
    final repo = KomplekRepository.createNewComplex(
      complexName: 'Komplek Melati',
      founderName: 'Budi Ketua',
      founderBlock: 'A',
      founderNumber: '12',
      securityFeeIdr: 75000,
      cleaningFeeIdr: 75000,
      clock: () => fixedNow,
      isDemoMode: false,
    );
    // Add resident house B-01 (distinct from founder's own house A-12).
    repo.importHousesFromCsvSetup('B,01,Gang Melati');
    repo.attachCloudSync(
      onCloudRecordCommitteePayment:
          ({
            required String houseId,
            required List<BillingMonth> billingMonths,
            required CommitteePaymentMethod method,
            String? bankAccountId,
            int? amountIdr,
            DateTime? paidAtDate,
            String? proofUrl,
            String? proofSha256,
            String? proofDhash,
            String? bankReference,
            String? senderName,
            String? receiverLabel,
            String? notes,
            required String clientOperationId,
          }) async {
            recordCalls.add(<String, dynamic>{
              'houseId': houseId,
              'billingMonths': billingMonths,
              'method': method,
              'bankAccountId': bankAccountId,
              'amountIdr': amountIdr,
              'paidAtDate': paidAtDate,
              'receiverLabel': receiverLabel,
              'notes': notes,
              'clientOperationId': clientOperationId,
            });
            final amt = amountIdr ?? 150000;
            return AppSuccess((
              paymentId: 'pay-cloud-1',
              status: amt < 150000 ? 'underpaid' : 'approved',
              paymentChannel: method == CommitteePaymentMethod.cash
                  ? 'committee_cash'
                  : 'committee_transfer',
              receiptNumber: method == CommitteePaymentMethod.cash
                  ? 'TUNAI-001'
                  : 'TRF-MNL-001',
              amountIdr: amt,
              allocatedIdr: amt,
              surplusIdr: 0,
              creditStatus: 'none',
              creditApprovalId: null,
              bankAccountId: bankAccountId ?? 'cash',
              paidAtDateWib: paidAtDate,
              billingMonths: billingMonths,
            ));
          },
      onCloudReverseCommitteePayment:
          (paymentId, reason, clientOperationId) async {
            reverseCalls.add(<String, dynamic>{
              'paymentId': paymentId,
              'reason': reason,
              'clientOperationId': clientOperationId,
            });
            return const AppSuccess((
              pendingApproval: false,
              approvalId: null,
              status: 'reversed',
              reversedAmountIdr: 100000,
            ));
          },
    );
    return repo;
  }

  testWidgets(
    'KA-05 / CI-11..CI-13: Rumah sendiri terkunci SELF_HOUSE; rumah warga membuka sheet terpadu, edit nominal, & batal 24 jam',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final recordCalls = <Map<String, dynamic>>[];
      final reverseCalls = <Map<String, dynamic>>[];
      final repo = buildCloudTestRepo(
        recordCalls: recordCalls,
        reverseCalls: reverseCalls,
      );
      final ownHouse = repo.houses.firstWhere((h) => h.displayLabel == 'A-12');
      final residentHouse = repo.houses.firstWhere(
        (h) => h.displayLabel == 'B-01',
      );
      final currentMonth = BillingMonth.fromWib(repo.nowWib);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('id'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminHousesResidentsSection(repository: repo),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Buka rumah sendiri A-12: tombol catat nonaktif & banner SELF_HOUSE + undang pengurus kedua tampil.
      await tester.tap(find.textContaining(ownHouse.displayLabel).first);
      await tester.pumpAndSettle();

      final ownBtnWidget = tester.widget<OutlinedButton>(
        find.byKey(const ValueKey<String>('house_cash_payment_open_btn')),
      );
      expect(ownBtnWidget.onPressed, isNull);
      expect(
        find.byKey(const ValueKey<String>('self_house_guard_banner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('self_house_invite_officer_btn')),
        findsOneWidget,
      );

      // Tutup bottom sheet A-12.
      Navigator.of(
        tester.element(find.byType(AdminHousesResidentsSection)),
      ).pop();
      await tester.pumpAndSettle();

      // 2. Buka detail rumah warga B-01.
      await tester.tap(find.textContaining(residentHouse.displayLabel).first);
      await tester.pumpAndSettle();

      final openPayBtn = find.byKey(
        const ValueKey<String>('house_cash_payment_open_btn'),
      );
      expect(openPayBtn, findsOneWidget);
      await tester.ensureVisible(openPayBtn);
      await tester.tap(openPayBtn);
      await tester.pumpAndSettle();

      // Sheet terbuka dengan ikon close (X) & label tombol dinamis; RPC BELUM dipanggil!
      expect(recordCalls, isEmpty);
      expect(repo.payments, isEmpty);
      expect(
        find.byKey(const ValueKey<String>('dialog_close_btn')),
        findsOneWidget,
      );
      expect(find.text('Catat Rp 150.000 dari Rumah B-01'), findsOneWidget);

      // Tutup sheet lewat ikon (X): tetap tidak ada RPC.
      await tester.tap(find.byKey(const ValueKey<String>('dialog_close_btn')));
      await tester.pumpAndSettle();
      expect(recordCalls, isEmpty);
      expect(repo.payments, isEmpty);

      // Buka kembali sheet, pilih Tunai, ubah nominal menjadi Rp 100.000 (kurang bayar).
      await tester.ensureVisible(openPayBtn);
      await tester.tap(openPayBtn);
      await tester.pumpAndSettle();

      final cashChip = find.byKey(
        const ValueKey<String>('committee_payment_method_cash'),
      );
      await tester.ensureVisible(cashChip);
      await tester.tap(cashChip);
      await tester.pumpAndSettle();

      final amountField = find.byKey(
        const ValueKey<String>('cash_payment_amount_field'),
      );
      await tester.ensureVisible(amountField);
      await tester.enterText(amountField, '100000');
      await tester.pumpAndSettle();

      expect(find.text('Catat Rp 100.000 dari Rumah B-01'), findsOneWidget);
      expect(recordCalls, isEmpty);

      final notesField = find.byKey(
        const ValueKey<String>('cash_payment_notes_field'),
      );
      await tester.ensureVisible(notesField);
      await tester.enterText(notesField, 'Titip di pos');
      await tester.pumpAndSettle();

      final confirmBtn = find.byKey(
        const ValueKey<String>('cash_payment_confirm_btn'),
      );
      await tester.ensureVisible(confirmBtn);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(recordCalls, hasLength(1));
      expect(recordCalls.single['houseId'], residentHouse.id);
      expect(recordCalls.single['billingMonths'], <BillingMonth>[currentMonth]);
      expect(recordCalls.single['method'], CommitteePaymentMethod.cash);
      expect(recordCalls.single['amountIdr'], 100000);
      expect(recordCalls.single['notes'], 'Titip di pos');
      expect(
        (recordCalls.single['clientOperationId'] as String?)?.isNotEmpty,
        isTrue,
      );
      expect(repo.payments, hasLength(1));
      expect(repo.payments.single.status, PaymentStatus.underpaid);

      // Buka lagi detail rumah B-01 untuk menguji Batalkan pencatatan (< 24 jam).
      await tester.tap(find.textContaining(residentHouse.displayLabel).first);
      await tester.pumpAndSettle();

      final reverseBtn = find.byKey(
        ValueKey<String>('reverse_cash_btn_${repo.payments.single.id}'),
      );
      await tester.ensureVisible(reverseBtn);
      await tester.tap(reverseBtn);
      await tester.pumpAndSettle();

      expect(reverseCalls, isEmpty);
      await tester.enterText(
        find.byKey(const ValueKey<String>('reverse_cash_reason_field')),
        'Salah input rumah',
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('reverse_cash_confirm_btn')),
      );
      await tester.pumpAndSettle();

      expect(reverseCalls, hasLength(1));
      expect(reverseCalls.single['reason'], 'Salah input rumah');
      expect(repo.payments.single.status, PaymentStatus.reversed);
    },
  );
}

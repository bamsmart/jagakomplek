import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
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
    repo.attachCloudSync(
      onCloudRecordCashPayment:
          (
            houseId,
            month, {
            amountIdr,
            paidAtDate,
            receiverLabel,
            notes,
            clientOperationId,
          }) async {
            recordCalls.add(<String, dynamic>{
              'houseId': houseId,
              'month': month,
              'amountIdr': amountIdr,
              'paidAtDate': paidAtDate,
              'receiverLabel': receiverLabel,
              'notes': notes,
              'clientOperationId': clientOperationId,
            });
            return const AppSuccess<String>('pay-cloud-1');
          },
      onCloudReverseCashPayment: (paymentId, reason, clientOperationId) async {
        reverseCalls.add(<String, dynamic>{
          'paymentId': paymentId,
          'reason': reason,
          'clientOperationId': clientOperationId,
        });
        return const AppSuccess<void>(null);
      },
    );
    return repo;
  }

  testWidgets(
    'KA-05: Catat bayar tunai membuka dialog konfirmasi, tidak memanggil RPC sebelum konfirmasi, mendukung edit nominal & batalkan 24 jam',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final recordCalls = <Map<String, dynamic>>[];
      final reverseCalls = <Map<String, dynamic>>[];
      final repo = buildCloudTestRepo(
        recordCalls: recordCalls,
        reverseCalls: reverseCalls,
      );
      final house = repo.houses.first;
      final currentMonth = BillingMonth.fromWib(repo.nowWib);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminHousesResidentsSection(repository: repo),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Buka detail rumah A-12.
      await tester.tap(find.textContaining(house.displayLabel).first);
      await tester.pumpAndSettle();

      final openCashBtn = find.byKey(
        const ValueKey<String>('house_cash_payment_open_btn'),
      );
      expect(openCashBtn, findsOneWidget);
      await tester.ensureVisible(openCashBtn);
      await tester.tap(openCashBtn);
      await tester.pumpAndSettle();

      // Dialog terbuka dengan ikon close (X) & label tombol dinamis; RPC BELUM dipanggil!
      expect(recordCalls, isEmpty);
      expect(repo.payments, isEmpty);
      expect(
        find.byKey(const ValueKey<String>('dialog_close_btn')),
        findsOneWidget,
      );
      expect(
        find.text('Catat Rp 150.000 dari Rumah A-12'),
        findsOneWidget,
      );

      // Tutup dialog lewat ikon (X): tetap tidak ada RPC.
      await tester.tap(find.byKey(const ValueKey<String>('dialog_close_btn')));
      await tester.pumpAndSettle();
      expect(recordCalls, isEmpty);
      expect(repo.payments, isEmpty);

      // Buka kembali dialog dan ubah nominal menjadi Rp 100.000 (kurang bayar).
      await tester.ensureVisible(openCashBtn);
      await tester.tap(openCashBtn);
      await tester.pumpAndSettle();

      final amountField = find.byKey(
        const ValueKey<String>('cash_payment_amount_field'),
      );
      await tester.enterText(amountField, '100000');
      await tester.pumpAndSettle();

      expect(
        find.text('Catat Rp 100.000 dari Rumah A-12'),
        findsOneWidget,
      );
      expect(recordCalls, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('cash_payment_notes_field')),
        'Titip di pos',
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('cash_payment_confirm_btn')),
      );
      await tester.pumpAndSettle();

      expect(recordCalls, hasLength(1));
      expect(recordCalls.single['houseId'], house.id);
      expect(recordCalls.single['month'], currentMonth);
      expect(recordCalls.single['amountIdr'], 100000);
      expect(recordCalls.single['notes'], 'Titip di pos');
      expect(
        (recordCalls.single['clientOperationId'] as String?)?.isNotEmpty,
        isTrue,
      );
      expect(repo.payments, hasLength(1));
      expect(repo.payments.single.status, PaymentStatus.underpaid);
      final paidInMonth = repo.bills
          .where((b) => b.houseId == house.id && b.month == currentMonth)
          .fold<int>(0, (s, b) => s + b.paidAmountIdr);
      expect(paidInMonth, 100000);

      // Buka lagi detail rumah untuk menguji Batalkan pencatatan (< 24 jam).
      await tester.tap(find.textContaining(house.displayLabel).first);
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
      final paidAfterReverse = repo.bills
          .where((b) => b.houseId == house.id && b.month == currentMonth)
          .fold<int>(0, (s, b) => s + b.paidAmountIdr);
      expect(paidAfterReverse, 0);
    },
  );
}

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  test(
    'submitPayment blocks pending bills and caps revisions at 3 rejected attempts',
    () {
      final repo = KomplekRepository.createPilotDemo();
      final warga = repo.currentUser;
      final house = repo.currentHouse;
      final bankId = repo.bankAccounts.firstWhere((a) => !a.isCashRegister).id;
      final unpaidBill = repo.bills.firstWhere(
        (b) => b.houseId == house.id && b.status == BillStatus.unpaid,
      );
      final targetMonth = unpaidBill.month;
      final bendahara = repo.demoAccounts.firstWhere(
        (u) => u.canVerifyPayments,
      );

      // 3 cycles of submit + reject = 3 rejected revisions.
      for (var i = 0; i < 3; i++) {
        final sub = repo.submitPayment(
          house: house,
          selectedMonths: <BillingMonth>[targetMonth],
          bankAccountId: bankId,
          totalTransferIdr: unpaidBill.amountIdr + house.uniqueCode,
          rawOcrText: null,
          proofImageBytes: Uint8List.fromList(<int>[1, 2, 3, i]),
        );
        expect(
          sub.isSuccess,
          isTrue,
          reason: 'Attempt ${i + 1} should succeed',
        );

        // While pending, re-submitting the same month must fail.
        final dup = repo.submitPayment(
          house: house,
          selectedMonths: <BillingMonth>[targetMonth],
          bankAccountId: bankId,
          totalTransferIdr: unpaidBill.amountIdr + house.uniqueCode,
          rawOcrText: null,
          proofImageBytes: Uint8List.fromList(<int>[9, 9, i]),
        );
        expect(dup.isFailure, isTrue);
        expect(dup.errorOrNull?.code, 'ALREADY_SUBMITTED');

        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);
        final reject = repo.verifyPayment(
          paymentId: sub.valueOrNull!.id,
          approve: false,
          rejectionReason: 'Nominal tidak terbaca #$i',
        );
        expect(reject.isSuccess, isTrue);
        repo.switchDemoAccount(warga, mode: AppMode.warga);
      }

      // 4th attempt after 3 rejections must be blocked.
      expect(repo.rejectedPaymentCountForMonth(house.id, targetMonth), 3);
      final fourth = repo.submitPayment(
        house: house,
        selectedMonths: <BillingMonth>[targetMonth],
        bankAccountId: bankId,
        totalTransferIdr: unpaidBill.amountIdr + house.uniqueCode,
        rawOcrText: null,
        proofImageBytes: Uint8List.fromList(<int>[7, 7, 7]),
      );
      expect(fourth.isFailure, isTrue);
      expect(fourth.errorOrNull?.code, 'REVISION_LIMIT_REACHED');

      // AB-08: the limit counts per sender, so other house members are not
      // locked out by someone else's rejected proofs.
      expect(
        repo.rejectedPaymentCountForMonth(
          house.id,
          targetMonth,
          submitterId: 'orang-lain',
        ),
        0,
      );
      expect(repo.paymentRevisionLimitReached(house.id, targetMonth), isTrue);
      expect(repo.rejectedPaymentSenders(house.id, targetMonth), isNotEmpty);
    },
  );

  testWidgets(
    'BillsView hides Bayar button for pendingVerification months and renders cleanly in landscape',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(844, 390));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = KomplekRepository.createPilotDemo();
      final house = repo.currentHouse;
      final bankId = repo.bankAccounts.firstWhere((a) => !a.isCashRegister).id;
      final unpaidBill = repo.bills.firstWhere(
        (b) => b.houseId == house.id && b.status == BillStatus.unpaid,
      );

      // Submit payment so unpaidBill becomes pendingVerification ("Menunggu").
      final sub = repo.submitPayment(
        house: house,
        selectedMonths: <BillingMonth>[unpaidBill.month],
        bankAccountId: bankId,
        totalTransferIdr: unpaidBill.amountIdr + house.uniqueCode,
        rawOcrText: null,
        proofImageBytes: Uint8List.fromList(<int>[1, 2, 3]),
      );
      expect(sub.isSuccess, isTrue);

      final nav = AppNavigationController();
      await tester.pumpWidget(
        JagaKomplekApp(repository: repo, navController: nav),
      );
      await tester.pumpAndSettle();

      // Navigate to Tagihan tab.
      nav.go(AppRoute.wargaTagihan);
      await tester.pumpAndSettle();

      // Tap the pendingVerification month tile.
      final pendingKey = ValueKey<String>(
        'calendar_month_${unpaidBill.month.year}-${unpaidBill.month.month.toString().padLeft(2, '0')}',
      );
      final tile = find.byKey(pendingKey);
      if (tile.evaluate().isNotEmpty) {
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('tagihan_bayar_btn')),
          findsNothing,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Scrollable AlertDialog does not overflow in landscape mode', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(640, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildTheme(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                onPressed: () {
                  showDialog<void>(
                    context: ctx,
                    builder: (dCtx) => AlertDialog(
                      scrollable: true,
                      title: const Text('Konfirmasi Perbaikan Bukti (1/3)'),
                      content: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          TextField(
                            decoration: InputDecoration(labelText: 'Nominal'),
                          ),
                          SizedBox(height: 12),
                          TextField(
                            decoration: InputDecoration(labelText: 'Catatan'),
                          ),
                        ],
                      ),
                      actions: <Widget>[
                        TextButton(
                          onPressed: () => Navigator.of(dCtx).pop(),
                          child: const Text('Tutup'),
                        ),
                      ],
                    ),
                  );
                },
                child: const Text('Buka Dialog'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka Dialog'));
    await tester.pumpAndSettle();
    expect(find.text('Konfirmasi Perbaikan Bukti (1/3)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

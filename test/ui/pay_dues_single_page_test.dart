import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/features/warga/bills_and_payment_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Single-page "Bayar iuran": pick months, copy the nominal, attach proof
/// and send, with the submit gate (proof AND amount >= billed subtotal).
void main() {
  Future<(KomplekRepository, AppNavigationController)> openPay(
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = KomplekRepository.createPilotDemo();
    final nav = AppNavigationController(initialRoute: AppRoute.wargaBayar);
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    await tester.pumpAndSettle();
    return (repo, nav);
  }

  /// Oldest unpaid month subtotal for the demo house (1-month chip).
  int oneMonthSubtotal(KomplekRepository repo) {
    final house = repo.currentHouse;
    final unpaid =
        repo.bills
            .where(
              (b) => b.houseId == house.id && b.status == BillStatus.unpaid,
            )
            .toList()
          ..sort((a, b) => a.month.compareTo(b.month));
    final first = unpaid.first.month;
    return unpaid
        .where((b) => b.month == first)
        .fold<int>(0, (s, b) => s + b.remainingIdr);
  }

  bool submitEnabled(WidgetTester tester) {
    final button = tester.widget(
      find.descendant(
        of: find.byKey(const ValueKey<String>('submit_proof_btn')),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    return (button as ButtonStyleButton).onPressed != null;
  }

  Future<void> enterAmount(WidgetTester tester, String text) async {
    final field = find.byKey(
      const ValueKey<String>('pay_transfer_amount_field'),
    );
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pumpAndSettle();
  }

  testWidgets('Bayar iuran shows nominal, proof and send on one page', (
    tester,
  ) async {
    await openPay(tester);
    expect(find.text('Transfer persis nominal ini'), findsOneWidget);
    expect(find.text('Bukti transfer & nominal'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('pay_transfer_amount_field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('pay_to_upload_btn')),
      findsNothing,
    );
  });

  testWidgets('Send is disabled without proof and explains why', (
    tester,
  ) async {
    await openPay(tester);
    final demoSwitch = find.byKey(
      const ValueKey<String>('pay_demo_proof_switch'),
    );
    await tester.ensureVisible(demoSwitch);
    await tester.tap(demoSwitch);
    await tester.pumpAndSettle();

    expect(submitEnabled(tester), isFalse);
    expect(find.textContaining('Lampirkan bukti transfer'), findsWidgets);
  });

  testWidgets('Send needs amount >= billed subtotal; unique code optional', (
    tester,
  ) async {
    final (repo, _) = await openPay(tester);
    final subtotal = oneMonthSubtotal(repo);

    // Demo proof is attached and the amount is auto-filled from OCR.
    expect(submitEnabled(tester), isTrue);

    await enterAmount(tester, RupiahFormatter.formatDigits(subtotal - 1));
    expect(submitEnabled(tester), isFalse);
    expect(
      find.byKey(const ValueKey<String>('pay_validation_hint')),
      findsOneWidget,
    );
    expect(find.textContaining('Jumlah transfer minimal'), findsOneWidget);

    // Exactly the subtotal (forgot the unique code): allowed with a warning.
    await enterAmount(tester, RupiahFormatter.formatDigits(subtotal));
    expect(submitEnabled(tester), isTrue);
    expect(find.textContaining('Tanpa kode unik'), findsOneWidget);
  });

  testWidgets('A month already waiting for verification is not billed again', (
    tester,
  ) async {
    final (repo, nav) = await openPay(tester);
    final firstUnpaid =
        (repo.bills
                .where(
                  (b) =>
                      b.houseId == repo.currentHouse.id &&
                      b.status == BillStatus.unpaid,
                )
                .map((b) => b.month)
                .toList()
              ..sort())
            .first;

    final submit = find.byKey(const ValueKey<String>('submit_proof_btn'));
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(
      repo.bills.any(
        (b) =>
            b.houseId == repo.currentHouse.id &&
            b.month == firstUnpaid &&
            b.status == BillStatus.pendingVerification,
      ),
      isTrue,
    );

    nav.push(AppRoute.wargaBayar);
    await tester.pumpAndSettle();
    final note = find.byKey(const ValueKey<String>('pay_months_note'));
    final nothingDue = find.byKey(
      const ValueKey<String>('pay_nothing_due_card'),
    );
    expect(
      note.evaluate().isNotEmpty || nothingDue.evaluate().isNotEmpty,
      isTrue,
    );
    expect(find.textContaining('sedang diverifikasi'), findsWidgets);
  });

  testWidgets('Amount far above the bill asks for confirmation first', (
    tester,
  ) async {
    final (repo, _) = await openPay(tester);
    final before = repo.payments.length;
    await enterAmount(
      tester,
      RupiahFormatter.formatDigits(oneMonthSubtotal(repo) * 10),
    );
    await tester.tap(find.byKey(const ValueKey<String>('submit_proof_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Jumlah transfer jauh di atas tagihan'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('pay_overpay_fix_btn')));
    await tester.pumpAndSettle();
    expect(repo.payments.length, before);
  });

  test('Pasting "Rp 200.012,00" keeps Rp200.012, not 100x', () {
    TextEditingValue run(String oldText, String newText) {
      var value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: newText.length),
      );
      final old = TextEditingValue(text: oldText);
      for (final f in const <TextInputFormatter>[
        PastedRupiahDecimalFormatter(),
        RupiahInputFormatter(),
      ]) {
        value = f.formatEditUpdate(old, value);
      }
      return value;
    }

    expect(RupiahFormatter.parseDigits(run('', 'Rp 200.012,00').text), 200012);
    expect(RupiahFormatter.parseDigits(run('', '200.012.00').text), 200012);
    expect(RupiahFormatter.parseDigits(run('', '200012').text), 200012);
    // Typing/deleting one character keeps thousand groups intact.
    expect(RupiahFormatter.parseDigits(run('20.001', '20.00').text), 2000);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/domain/engines/payment_proof_checks.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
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

  testWidgets('Copy button on a bank card copies the full account number', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final (repo, _) = await openPay(tester);
    final mandiri = repo.bankAccounts.firstWhere(
      (a) => a.accountNumberMasked.endsWith('7730'),
    );
    // The card shows the whole number, grouped for reading ...
    expect(find.text('Mandiri 1370.0077.30'), findsOneWidget);
    expect(find.text('Hendra Saputra (Ketua)'), findsOneWidget);
    await tester.tap(
      find.byKey(ValueKey<String>('pay_copy_account_${mandiri.id}')),
    );
    await tester.pump();
    // ... but the clipboard gets the whole number, digits only.
    expect(copied, '1370007730');
    expect(find.text('Nomor rekening Mandiri disalin.'), findsOneWidget);
    // Copying never changes the selected destination account.
    expect(find.textContaining('Tujuan: BCA'), findsOneWidget);
  });

  testWidgets(
    'Bank cards show the full number and name on a narrow phone at large text',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repo = KomplekRepository.createPilotDemo();
      final nav = AppNavigationController(initialRoute: AppRoute.wargaBayar);
      await tester.pumpWidget(
        JagaKomplekApp(repository: repo, navController: nav),
      );
      await tester.pumpAndSettle();

      // No RenderFlex overflow, and nothing on the cards is ellipsised.
      expect(tester.takeException(), isNull);
      expect(find.text('BCA 0123.4548.21'), findsOneWidget);
      expect(find.text('Rina Wulandari (Bendahara)'), findsOneWidget);
      for (final key in <String>['pay_bank_number_', 'pay_months_label']) {
        for (final e
            in find
                .byWidgetPredicate(
                  (w) =>
                      w.key is ValueKey<String> &&
                      (w.key! as ValueKey<String>).value.startsWith(key),
                )
                .evaluate()) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.byWidget(e.widget),
              matching: find.byType(RichText),
            ),
          );
          expect(paragraph.didExceedMaxLines, isFalse);
        }
      }
    },
  );

  testWidgets('A masked account number shows no copy button', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = KomplekRepository.createPilotDemo();
    final bca = repo.bankAccounts.firstWhere((a) => a.bankName == 'BCA');
    // Same path a cloud snapshot takes when the server sends a masked number.
    repo.applySlicePatch(
      bankAccounts: <BankAccount>[
        for (final a in repo.bankAccounts)
          if (a.id == bca.id)
            BankAccount(
              id: a.id,
              complexId: a.complexId,
              holderUserId: a.holderUserId,
              bankName: a.bankName,
              accountNumberMasked: '•••• 4821',
              holderName: a.holderName,
              holderRoleLabel: a.holderRoleLabel,
              balanceIdr: a.balanceIdr,
            )
          else
            a,
      ],
    );
    final nav = AppNavigationController(initialRoute: AppRoute.wargaBayar);
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    await tester.pumpAndSettle();
    expect(find.text('BCA ··4821'), findsOneWidget);
    expect(
      find.byKey(ValueKey<String>('pay_copy_account_${bca.id}')),
      findsNothing,
    );
  });

  testWidgets('Send is disabled without proof and explains why', (
    tester,
  ) async {
    await openPay(tester);
    final removeProof = find.byKey(
      const ValueKey<String>('pay_clear_proof_btn'),
    );
    await tester.ensureVisible(removeProof);
    await tester.tap(removeProof);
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

  group('PaymentProofChecks', () {
    test('parses OCR receipt dates', () {
      expect(
        PaymentProofChecks.parseReceiptDate('7 Des 2026'),
        DateTime(2026, 12, 7),
      );
      expect(
        PaymentProofChecks.parseReceiptDate('07/12/2026'),
        DateTime(2026, 12, 7),
      );
      expect(
        PaymentProofChecks.parseReceiptDate('07-12-26'),
        DateTime(2026, 12, 7),
      );
      expect(
        PaymentProofChecks.parseReceiptDate('2026-12-07'),
        DateTime(2026, 12, 7),
      );
      expect(PaymentProofChecks.parseReceiptDate('31/02/2026'), isNull);
      expect(PaymentProofChecks.parseReceiptDate(null), isNull);
    });

    test('flags future and very old receipt dates only', () {
      final now = DateTime(2026, 12, 10, 9);
      const dec = BillingMonth(2026, 12);
      expect(
        PaymentProofChecks.checkReceiptDate(
          receiptDate: DateTime(2026, 12, 11),
          now: now,
          oldestBilledMonth: dec,
        ),
        ReceiptDateIssue.future,
      );
      expect(
        PaymentProofChecks.checkReceiptDate(
          receiptDate: DateTime(2026, 9, 2),
          now: now,
          oldestBilledMonth: dec,
        ),
        ReceiptDateIssue.tooOld,
      );
      expect(
        PaymentProofChecks.checkReceiptDate(
          receiptDate: DateTime(2026, 12, 10),
          now: now,
          oldestBilledMonth: dec,
        ),
        isNull,
      );
    });

    test('detects a receipt sent to another complex account', () {
      final repo = KomplekRepository.createPilotDemo();
      final accounts = repo.bankAccounts
          .where((a) => !a.isCashRegister && a.isActive)
          .toList();
      final bca = accounts.firstWhere(
        (a) => a.accountNumberMasked.contains('4821'),
      );
      final mandiri = accounts.firstWhere(
        (a) => a.accountNumberMasked.contains('7730'),
      );
      const toMandiri =
          'Transfer Berhasil\nKe: MANDIRI ****7730\nHENDRA SAPUTRA\nRp 200.012';
      expect(
        PaymentProofChecks.otherAccountOnReceipt(
          ocrText: toMandiri,
          selected: bca,
          accounts: accounts,
        )?.id,
        mandiri.id,
      );
      // Receipt to the selected account, or without account info: no warning.
      expect(
        PaymentProofChecks.otherAccountOnReceipt(
          ocrText: 'Ke rekening 0123454821 RINA WULANDARI',
          selected: bca,
          accounts: accounts,
        ),
        isNull,
      );
      expect(
        PaymentProofChecks.otherAccountOnReceipt(
          ocrText: 'Transfer Berhasil\nRp 200.012\nRef 99887766',
          selected: bca,
          accounts: accounts,
        ),
        isNull,
      );
    });
  });

  testWidgets('Receipt to another account warns and offers to switch', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = KomplekRepository.createPilotDemo(
      mediaOcrService: _ScriptedOcr(
        'Transfer Berhasil\nRp 200.012\nKe: MANDIRI ****7730\nRef 99887766',
      ),
    );
    final nav = AppNavigationController(initialRoute: AppRoute.wargaBayar);
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    await tester.pumpAndSettle();

    final gallery = find.byKey(
      const ValueKey<String>('upload_pick_gallery_btn'),
    );
    await tester.ensureVisible(gallery);
    await tester.tap(gallery);
    await tester.pumpAndSettle();

    final switchBtn = find.byKey(
      const ValueKey<String>('pay_notice_action_btn'),
    );
    await tester.ensureVisible(switchBtn);
    expect(find.textContaining('1370.0077.30'), findsWidgets);
    await tester.tap(switchBtn);
    await tester.pumpAndSettle();
    expect(switchBtn, findsNothing);
    expect(find.textContaining('Tujuan: Mandiri'), findsOneWidget);
  });

  testWidgets('Receipt dated in the future is flagged for the treasurer', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final probe = KomplekRepository.createPilotDemo();
    final future = probe.nowWib.add(const Duration(days: 20));
    final futureText =
        '${future.day.toString().padLeft(2, '0')}/${future.month.toString().padLeft(2, '0')}/${future.year}';
    final repo = KomplekRepository.createPilotDemo(
      mediaOcrService: _ScriptedOcr(
        'Transfer Berhasil\nRp 200.012\n$futureText\nRef 99887766',
      ),
    );
    final nav = AppNavigationController(initialRoute: AppRoute.wargaBayar);
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    await tester.pumpAndSettle();

    final gallery = find.byKey(
      const ValueKey<String>('upload_pick_gallery_btn'),
    );
    await tester.ensureVisible(gallery);
    await tester.tap(gallery);
    await tester.pumpAndSettle();
    expect(find.textContaining('masa depan'), findsOneWidget);

    await enterAmount(
      tester,
      RupiahFormatter.formatDigits(oneMonthSubtotal(repo)),
    );
    final unknownCheckbox = find.byKey(
      const ValueKey<String>('confirm_unknown_receipt_checkbox'),
    );
    if (unknownCheckbox.evaluate().isNotEmpty) {
      await tester.ensureVisible(unknownCheckbox);
      await tester.tap(unknownCheckbox);
      await tester.pumpAndSettle();
      final box = tester.widget<Checkbox>(
        find.descendant(of: unknownCheckbox, matching: find.byType(Checkbox)),
      );
      expect(box.value, isTrue);
    }
    final submitBtn = find.byKey(const ValueKey<String>('submit_proof_btn'));
    await tester.ensureVisible(submitBtn);
    await tester.tap(submitBtn);
    await tester.pumpAndSettle();
    final payment = repo.payments.first;
    expect(payment.isFlaggedSuspicious, isTrue);
    expect(payment.suspiciousReason, contains('masa depan'));
  });
}

class _ScriptedOcr implements DeviceMediaOcrService {
  _ScriptedOcr(this.text);

  final String text;
  int _calls = 0;

  CapturedMediaResult _result() {
    _calls++;
    return CapturedMediaResult(
      bytes: Uint8List.fromList(
        List<int>.generate(64, (i) => (_calls * 37 + i * 11) % 256),
      ),
      filePath: '/tmp/scripted_$_calls.jpg',
      ocrRawText: text,
    );
  }

  @override
  Future<CapturedMediaResult?> capturePhoto({
    bool preferFrontCamera = false,
    bool runOcr = false,
    int maxDimension = DeviceMediaOcrService.defaultMaxDimension,
    int jpegQuality = DeviceMediaOcrService.defaultJpegQuality,
  }) async => _result();

  @override
  Future<CapturedMediaResult?> pickImageFromGallery({
    bool runOcr = false,
  }) async => _result();

  @override
  Future<List<CapturedMediaResult>> pickMultipleImagesFromGallery({
    bool runOcr = true,
    int maxCount = 10,
  }) async => <CapturedMediaResult>[_result()];

  @override
  Future<PickedContact?> pickContact() async => null;

  @override
  Future<String> recognizeText({
    required Uint8List imageBytes,
    String? filePath,
  }) async => text;

  @override
  Future<CapturedMediaResult?> recoverLostPhoto() async => null;
}

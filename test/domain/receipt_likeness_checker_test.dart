import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/domain/engines/receipt_likeness_checker.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

void main() {
  const bcaAccount = BankAccount(
    id: 'acc_bca',
    complexId: 'complex_test',
    bankName: 'BCA',
    accountNumberMasked: '1234567890',
    holderName: 'Bendahara Melati',
    holderRoleLabel: 'Bendahara',
    holderUserId: 'u_bendahara',
    balanceIdr: 5000000,
  );

  group('ReceiptLikenessChecker', () {
    test('apiValue matches Postgres CHECK constraint values', () {
      expect(ReceiptVerdict.likelyReceipt.apiValue, 'likely');
      expect(ReceiptVerdict.unknown.apiValue, 'unknown');
      expect(ReceiptVerdict.notReceipt.apiValue, 'not_receipt');
    });

    test('rejects empty or too-short OCR text as notReceipt', () {
      final res = ReceiptLikenessChecker.check(
        ocrText: 'Halo foto',
        expectedAmountIdr: 150000,
        complexAccounts: const <BankAccount>[bcaAccount],
      );
      expect(res.verdict, ReceiptVerdict.notReceipt);
      expect(res.isRejected, isTrue);
      expect(res.score, 0);
    });

    test(
      'accepts real m-banking transfer receipt with formatted Rupiah amount',
      () {
        final res = ReceiptLikenessChecker.check(
          ocrText:
              'm-BCA Transfer Berhasil\n'
              'Tanggal 12/12/2026 09:15\n'
              'Rekening Tujuan 1234567890 Bendahara Melati\n'
              'Nominal Rp 150.105\n'
              'No. Ref 9988776655',
          expectedAmountIdr: 150105,
          complexAccounts: const <BankAccount>[bcaAccount],
          selectedAccount: bcaAccount,
        );
        expect(res.verdict, ReceiptVerdict.likelyReceipt);
        expect(res.score, greaterThanOrEqualTo(75));
      },
    );

    test(
      'does not false-positive on ordinary Indonesian words containing bri/bca/dana',
      () {
        final res = ReceiptLikenessChecker.check(
          ocrText:
              'Halo pak tolong berikan kabar setelah dibaca untuk pendanaan acara warga besok pagi',
          expectedAmountIdr: 150000,
          complexAccounts: const <BankAccount>[bcaAccount],
        );
        expect(res.verdict, ReceiptVerdict.notReceipt);
        expect(res.score, lessThan(25));
      },
    );

    test(
      'flags ambiguous partial receipt as unknown requiring confirmation',
      () {
        final res = ReceiptLikenessChecker.check(
          ocrText: 'Transfer BCA selesai hari ini oleh warga blok A',
          expectedAmountIdr: 150000,
          complexAccounts: const <BankAccount>[bcaAccount],
        );
        expect(res.verdict, ReceiptVerdict.unknown);
        expect(res.needsConfirmation, isTrue);
      },
    );

    test(
      'returns unknown (not hard-rejected) when OCR is unavailable on Web/PWA',
      () {
        final res = ReceiptLikenessChecker.check(
          ocrText: '',
          expectedAmountIdr: 150000,
          complexAccounts: const <BankAccount>[bcaAccount],
          ocrAvailable: false,
        );
        expect(res.verdict, ReceiptVerdict.unknown);
        expect(res.isRejected, isFalse);
        expect(res.needsConfirmation, isTrue);
      },
    );
  });
}

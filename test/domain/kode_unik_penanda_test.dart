import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/engines/billing_engine.dart';
import 'package:jaga_komplek/domain/engines/receipt_likeness_checker.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Kode unik hanya penanda: yang wajib hanya nominal tidak kurang dari tagihan.
void main() {
  const engine = BillingEngine();
  const house = House(
    id: 'h1',
    complexId: 'c1',
    block: 'A',
    number: '01',
    gang: 'Gang Melati',
    uniqueCode: 12,
    status: HouseStatus.occupied,
  );
  const bill = BillItem(
    id: 'b1',
    complexId: 'c1',
    houseId: 'h1',
    month: BillingMonth(2026, 12),
    componentId: 'iuran',
    label: 'Iuran',
    amountIdr: 150000,
  );

  group('splitUniqueCode', () {
    test('transfer dengan kode unik memisahkan kodenya', () {
      final s = engine.splitUniqueCode(
        totalTransferIdr: 150012,
        dueIdr: 150000,
        uniqueCode: 12,
      );
      expect(s.baseAmountIdr, 150000);
      expect(s.uniqueCodeIdr, 12);
    });

    test('transfer sebesar tagihan tanpa kode unik tidak dianggap kurang', () {
      final s = engine.splitUniqueCode(
        totalTransferIdr: 150000,
        dueIdr: 150000,
        uniqueCode: 12,
      );
      expect(s.baseAmountIdr, 150000);
      expect(s.uniqueCodeIdr, 0);
    });

    test('transfer kurang dari tagihan tetap kurang', () {
      final s = engine.splitUniqueCode(
        totalTransferIdr: 100000,
        dueIdr: 150000,
        uniqueCode: 12,
      );
      expect(s.baseAmountIdr, 100000);
      expect(s.uniqueCodeIdr, 0);
    });
  });

  test('alokasi transfer tanpa kode unik melunasi tagihan', () {
    final res = engine.allocateMultiMonthPayment(
      house: house,
      allBills: const <BillItem>[bill],
      receivedTransferIdr: 150000,
    );
    expect(res.isUnderpaid, isFalse);
    expect(res.paidBillIds, <String>['b1']);
    expect(res.uniqueCodeIncomeIdr, 0);
  });

  test('alokasi tidak mengurangi kode unik bila membuat kurang bayar', () {
    // Nominal kebetulan berakhiran kode unik, tapi tanpa kode pun pas tagihan.
    const odd = BillItem(
      id: 'b2',
      complexId: 'c1',
      houseId: 'h1',
      month: BillingMonth(2026, 12),
      componentId: 'iuran',
      label: 'Iuran',
      amountIdr: 150012,
    );
    final res = engine.allocateMultiMonthPayment(
      house: house,
      allBills: const <BillItem>[odd],
      receivedTransferIdr: 150012,
    );
    expect(res.isUnderpaid, isFalse);
    expect(res.paidBillIds, <String>['b2']);
  });

  test('bukti tanpa kode unik tidak ditandai mencurigakan', () {
    final candidate = PaymentSubmission(
      id: 'p1',
      complexId: 'c1',
      houseId: 'h1',
      houseLabel: 'A-01',
      submittedByUserId: 'u1',
      submittedByName: 'Warga',
      bankAccountId: 'acc_1',
      months: const <BillingMonth>[BillingMonth(2026, 12)],
      baseAmountIdr: 150000,
      uniqueCodeIdr: 0,
      totalTransferIdr: 150000,
      submittedAtWib: WibDateTime.wib(2026, 12, 7, 10),
    );
    final check = engine.evaluateProofAndMutationMatch(
      candidate: candidate,
      historicalSubmissions: const <PaymentSubmission>[],
      bankMutations: const <BankMutationEntry>[],
    );
    expect(check.isFlaggedSuspicious, isFalse);
  });

  test('struk sebesar tagihan tanpa kode unik dihitung nominal sesuai', () {
    const acc = BankAccount(
      id: 'acc_bca',
      complexId: 'c1',
      bankName: 'BCA',
      accountNumberMasked: '1234567890',
      holderName: 'Bendahara Melati',
      holderRoleLabel: 'Bendahara',
      holderUserId: 'u_b',
      balanceIdr: 0,
    );
    const ocr =
        'm-BCA Transfer Berhasil\nRp 150.000\n07 Des 2026\nKe 1234567890 Bendahara Melati';
    final strict = ReceiptLikenessChecker.check(
      ocrText: ocr,
      expectedAmountIdr: 150012,
      complexAccounts: const <BankAccount>[acc],
    );
    final relaxed = ReceiptLikenessChecker.check(
      ocrText: ocr,
      expectedAmountIdr: 150012,
      minAcceptedAmountIdr: 150000,
      complexAccounts: const <BankAccount>[acc],
    );
    expect(relaxed.score, greaterThan(strict.score));
    expect(relaxed.reasons, contains('Nominal tagihan sesuai.'));
  });
}

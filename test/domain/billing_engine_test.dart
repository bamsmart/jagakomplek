import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/engines/billing_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

void main() {
  const engine = BillingEngine();
  const complexId = 'complex_1';

  const securityComp = FeeComponent(
    id: 'comp_sec',
    complexId: complexId,
    name: 'Keamanan',
    isRoutine: true,
    isSecurityComponent: true,
    billableStatuses: <HouseStatus>{HouseStatus.occupied, HouseStatus.rented},
    rates: <FeeRate>[
      FeeRate(
        id: 'r1',
        componentId: 'comp_sec',
        amountIdr: 100000,
        effectiveMonth: BillingMonth(2026, 1),
      ),
    ],
  );

  const cleanComp = FeeComponent(
    id: 'comp_clean',
    complexId: complexId,
    name: 'Kebersihan',
    isRoutine: true,
    billableStatuses: <HouseStatus>{HouseStatus.occupied, HouseStatus.rented},
    rates: <FeeRate>[
      FeeRate(
        id: 'r2',
        componentId: 'comp_clean',
        amountIdr: 100000,
        effectiveMonth: BillingMonth(2026, 1),
      ),
    ],
  );

  const cctvAdHoc = FeeComponent(
    id: 'comp_cctv',
    complexId: complexId,
    name: 'CCTV gerbang',
    isRoutine: false,
    startMonth: BillingMonth(2026, 5),
    installmentMonths: 6,
    billableStatuses: <HouseStatus>{HouseStatus.occupied, HouseStatus.rented},
    rates: <FeeRate>[
      FeeRate(
        id: 'r3',
        componentId: 'comp_cctv',
        amountIdr: 50000,
        effectiveMonth: BillingMonth(2026, 5),
      ),
    ],
  );

  group('BillingEngine (Task 3.18)', () {
    test(
      'idempotent monthly bill generation + empty, merged, and ad-hoc rules',
      () {
        const occupied = House(
          id: 'h_occ',
          complexId: complexId,
          block: 'A',
          number: '01',
          gang: 'Gang Melati',
          uniqueCode: 1,
          status: HouseStatus.occupied,
        );
        const emptySecurityOnly = House(
          id: 'h_emp_sec',
          complexId: complexId,
          block: 'A',
          number: '02',
          gang: 'Gang Melati',
          uniqueCode: 2,
          status: HouseStatus.vacant,
        );
        const emptyExempt = House(
          id: 'h_emp_ex',
          complexId: complexId,
          block: 'A',
          number: '03',
          gang: 'Gang Melati',
          uniqueCode: 3,
          status: HouseStatus.vacant,
          vacantFeeMode: VacantFeeMode.exempt,
        );
        const mergedChild = House(
          id: 'h_merged',
          complexId: complexId,
          block: 'A',
          number: '04',
          gang: 'Gang Melati',
          uniqueCode: 4,
          status: HouseStatus.occupied,
          mergedIntoHouseId: 'h_occ',
        );

        final firstRun = engine.generateBillsForMonth(
          houses: const <House>[
            occupied,
            emptySecurityOnly,
            emptyExempt,
            mergedChild,
          ],
          components: <FeeComponent>[securityComp, cleanComp, cctvAdHoc],
          month: const BillingMonth(2026, 6),
          existingBills: const <BillItem>[],
        );

        // Re-running on same month must be idempotent (no duplicate bills)
        final secondRun = engine.generateBillsForMonth(
          houses: const <House>[
            occupied,
            emptySecurityOnly,
            emptyExempt,
            mergedChild,
          ],
          components: <FeeComponent>[securityComp, cleanComp, cctvAdHoc],
          month: const BillingMonth(2026, 6),
          existingBills: firstRun,
        );

        expect(secondRun.length, firstRun.length);

        final occBills = secondRun
            .where((b) => b.houseId == occupied.id)
            .toList();
        expect(occBills.length, 3);
        expect(
          occBills
              .firstWhere((b) => b.componentId == 'comp_cctv')
              .installmentNote,
          'cicilan 2 dari 6',
        );

        final empSecBills = secondRun
            .where((b) => b.houseId == emptySecurityOnly.id)
            .toList();
        expect(empSecBills.length, 1);
        expect(empSecBills.single.componentId, 'comp_sec');

        expect(secondRun.where((b) => b.houseId == emptyExempt.id), isEmpty);
        expect(secondRun.where((b) => b.houseId == mergedChild.id), isEmpty);
      },
    );

    test(
      'rate hike diff bills current-year prepaid months and defers future years',
      () {
        const house = House(
          id: 'h_a12',
          complexId: complexId,
          block: 'A',
          number: '12',
          gang: 'Gang Melati',
          uniqueCode: 12,
          status: HouseStatus.occupied,
        );

        final existing = <BillItem>[
          const BillItem(
            id: 'b_aug',
            complexId: complexId,
            houseId: 'h_a12',
            month: BillingMonth(2026, 8),
            componentId: 'comp_sec',
            label: 'Keamanan',
            amountIdr: 100000,
            paidAmountIdr: 100000,
            status: BillStatus.paid,
          ),
          const BillItem(
            id: 'b_dec',
            complexId: complexId,
            houseId: 'h_a12',
            month: BillingMonth(2026, 12),
            componentId: 'comp_sec',
            label: 'Keamanan',
            amountIdr: 100000,
            paidAmountIdr: 100000,
            status: BillStatus.paid,
          ),
          const BillItem(
            id: 'b_jan27',
            complexId: complexId,
            houseId: 'h_a12',
            month: BillingMonth(2027, 1),
            componentId: 'comp_sec',
            label: 'Keamanan',
            amountIdr: 100000,
            paidAmountIdr: 100000,
            status: BillStatus.paid,
          ),
        ];

        final withDiffsIn2026 = engine.generateRateHikeDiffBills(
          house: house,
          component: securityComp,
          effectiveMonth: const BillingMonth(2026, 10),
          newRateIdr: 125000,
          currentYear: 2026,
          existingBills: existing,
        );

        final diffBills = withDiffsIn2026
            .where((b) => b.isRateHikeDiff)
            .toList();
        expect(diffBills.length, 1);
        expect(diffBills.single.month, const BillingMonth(2026, 12));
        expect(diffBills.single.amountIdr, 25000);
        // Old paid bills remain untouched
        expect(
          withDiffsIn2026.firstWhere((b) => b.id == 'b_dec').amountIdr,
          100000,
        );

        // Once 2027 begins, 2027 prepaid diff becomes due
        final withDiffsIn2027 = engine.generateRateHikeDiffBills(
          house: house,
          component: securityComp,
          effectiveMonth: const BillingMonth(2026, 10),
          newRateIdr: 125000,
          currentYear: 2027,
          existingBills: withDiffsIn2026,
        );
        expect(withDiffsIn2027.where((b) => b.isRateHikeDiff).length, 2);
      },
    );

    test(
      'cross-year allocation, overpayment saldo titipan, and underpayment handling',
      () {
        const house = House(
          id: 'h_a12',
          complexId: complexId,
          block: 'A',
          number: '12',
          gang: 'Gang Melati',
          uniqueCode: 12,
          status: HouseStatus.occupied,
        );

        final bills = <BillItem>[
          const BillItem(
            id: 'b_dec26',
            complexId: complexId,
            houseId: 'h_a12',
            month: BillingMonth(2026, 12),
            componentId: 'comp_sec',
            label: 'Keamanan',
            amountIdr: 200000,
          ),
          const BillItem(
            id: 'b_jan27',
            complexId: complexId,
            houseId: 'h_a12',
            month: BillingMonth(2027, 1),
            componentId: 'comp_sec',
            label: 'Keamanan',
            amountIdr: 200000,
          ),
        ];

        // Overpayment of Rp50.000 beyond 2 months + unique code 12
        final overpay = engine.allocateMultiMonthPayment(
          house: house,
          allBills: bills,
          receivedTransferIdr: 450012,
        );
        expect(overpay.paidMonths, const <BillingMonth>[
          BillingMonth(2026, 12),
          BillingMonth(2027, 1),
        ]);
        expect(overpay.uniqueCodeIncomeIdr, 12);
        expect(overpay.remainingCreditBalanceIdr, 50000);
        expect(overpay.isUnderpaid, isFalse);

        // Underpayment of Rp150.012 leaves oldest bill partial & unpaid
        final underpay = engine.allocateMultiMonthPayment(
          house: house,
          allBills: bills,
          receivedTransferIdr: 150012,
        );
        expect(underpay.isUnderpaid, isTrue);
        expect(underpay.paidBillIds, isEmpty);
        expect(
          underpay.updatedBills
              .firstWhere((b) => b.id == 'b_dec26')
              .paidAmountIdr,
          150000,
        );
      },
    );

    test(
      'proof duplicate SHA/perceptual detection, OCR normalization & non-self verification',
      () {
        final rawBytes = Uint8List.fromList(
          utf8.encode('bukti_transfer_bca_448'),
        );
        final sha = ImageHasher.sha256Hex(rawBytes);
        final sig = ImageHasher.perceptualSignatureHex(rawBytes);

        final parsed = BankOcrNormalizer.parse(
          'Transfer Dalam Proses\nIDR 200,012.00\n7 Des 2026\nRef: REF8891',
        );
        expect(parsed.amountIdr, 200012);
        expect(parsed.referenceNumber, 'REF8891');
        expect(parsed.status, OcrTransferStatus.inProgress);

        final oldSubmission = PaymentSubmission(
          id: 'p_old',
          complexId: complexId,
          houseId: 'house_A07',
          houseLabel: 'A-07',
          submittedByUserId: 'u_yono',
          submittedByName: 'Pak Yono',
          bankAccountId: 'acc_1',
          months: const <BillingMonth>[BillingMonth(2026, 12)],
          baseAmountIdr: 200000,
          uniqueCodeIdr: 7,
          totalTransferIdr: 200007,
          submittedAtWib: WibDateTime.wib(2026, 12, 7, 10),
          proofSha256: sha,
          proofPerceptualSig: sig,
          bankReference: 'REF8891',
        );

        final duplicateCandidate = PaymentSubmission(
          id: 'p_new',
          complexId: complexId,
          houseId: 'house_B01',
          houseLabel: 'B-01',
          submittedByUserId: 'u_rina',
          submittedByName: 'Rina',
          bankAccountId: 'acc_1',
          months: const <BillingMonth>[BillingMonth(2026, 12)],
          baseAmountIdr: 200000,
          uniqueCodeIdr: 1,
          totalTransferIdr: 200001,
          submittedAtWib: WibDateTime.wib(2026, 12, 7, 11),
          proofSha256: sha,
          proofPerceptualSig: sig,
          bankReference: 'REF8891',
          ocrStatusLabel: 'Dalam proses',
        );

        final proofCheck = engine.evaluateProofAndMutationMatch(
          candidate: duplicateCandidate,
          historicalSubmissions: <PaymentSubmission>[oldSubmission],
          bankMutations: const <BankMutationEntry>[],
        );
        expect(proofCheck.isFlaggedSuspicious, isTrue);
        expect(proofCheck.mutationMatched, isFalse);

        // Bendahara Rina lives at house_B01 -> blocked from verifying her own house
        const rina = UserAccount(
          id: 'u_rina',
          complexId: complexId,
          fullName: 'Rina',
          phone: '0812',
          primaryRole: AppRole.warga,
          houseIds: <String>['house_B01'],
          committeePositions: <CommitteePosition>[CommitteePosition.bendahara],
        );
        final selfResult = engine.verifyPayment(
          payment: duplicateCandidate,
          verifier: rina,
          approve: true,
          nowWib: WibDateTime.wib(2026, 12, 7, 12),
        );
        expect(selfResult.isFailure, isTrue);
        expect(selfResult.errorOrNull!.code, 'SELF_APPROVAL_BLOCKED');

        // Ketua Hendra (house_A01) can approve house_B01
        const hendra = UserAccount(
          id: 'u_hendra',
          complexId: complexId,
          fullName: 'Hendra',
          phone: '0811',
          primaryRole: AppRole.warga,
          houseIds: <String>['house_A01'],
          committeePositions: <CommitteePosition>[CommitteePosition.ketua],
        );
        final validResult = engine.verifyPayment(
          payment: duplicateCandidate,
          verifier: hendra,
          approve: true,
          nowWib: WibDateTime.wib(2026, 12, 7, 12),
        );
        expect(validResult.isSuccess, isTrue);
        expect(validResult.valueOrNull!.status, PaymentStatus.approved);
        expect(
          validResult.valueOrNull!.receiptNumber,
          startsWith('KWT-202612-'),
        );
      },
    );

    test('RupiahFormatter displays thousand dot separators cleanly', () {
      expect(RupiahFormatter.format(10000), 'Rp10.000');
      expect(RupiahFormatter.format(10000, withSpace: true), 'Rp 10.000');
      expect(RupiahFormatter.formatDigits(10000), '10.000');
      expect(RupiahFormatter.formatDigits(1250000), '1.250.000');
      expect(RupiahFormatter.formatDigits(0), '0');
      expect(RupiahFormatter.formatDigits(-10000), '−10.000');
      expect(RupiahFormatter.parseDigits('10.000'), 10000);
      expect(RupiahFormatter.parseDigits('Rp 1.250.000'), 1250000);
      expect(RupiahFormatter.tryParseDigits(''), isNull);
    });

    test(
      'AppInputValidators validates phone, email, plate, PIN, and Rupiah',
      () {
        // Indonesian phone numbers
        expect(
          AppInputValidators.validateIndonesianPhone('081234567890'),
          isNull,
        );
        expect(
          AppInputValidators.validateIndonesianPhone('+62 812-3456-7890'),
          isNull,
        );
        expect(
          AppInputValidators.validateIndonesianPhone('6281355667788'),
          isNull,
        );
        expect(
          AppInputValidators.normalizeIndonesianPhone('+62 812-3456-7890'),
          '081234567890',
        );
        expect(AppInputValidators.validateIndonesianPhone('12345'), isNotNull);
        expect(
          AppInputValidators.validateIndonesianPhone('0812abc6789'),
          isNotNull,
        );

        // Email
        expect(AppInputValidators.validateEmail(''), isNull);
        expect(AppInputValidators.validateEmail('', required: true), isNotNull);
        expect(AppInputValidators.validateEmail('budi@komplek.id'), isNull);
        expect(AppInputValidators.validateEmail('budi@invalid'), isNotNull);
        expect(
          AppInputValidators.validateEmail('budi..a@gmail.com'),
          isNotNull,
        );

        // Name, license plate, PIN, and Rupiah
        expect(AppInputValidators.validateFullName('Ibu Ratna'), isNull);
        expect(AppInputValidators.validateFullName('12345'), isNotNull);
        expect(AppInputValidators.validateLicensePlate('B 1234 ABC'), isNull);
        expect(AppInputValidators.validateLicensePlate('12345'), isNotNull);
        expect(AppInputValidators.validatePin('123456'), isNull);
        expect(AppInputValidators.validatePin('1234'), isNotNull);
        expect(
          AppInputValidators.validateRupiahAmount('10.000', minIdr: 10000),
          isNull,
        );
        expect(
          AppInputValidators.validateRupiahAmount('5.000', minIdr: 10000),
          isNotNull,
        );
      },
    );

    test('BankOcrNormalizer parses real BCA/Mandiri/BRI receipt formats', () {
      const bcaReceipt = '''
m-Transfer : BERHASIL
07/12/2026 14:22:05
Biaya Admin Rp. 2.500
Total Transfer
Rp. 200.012,00
No. Referensi
2026120714229901
''';
      final parsedBca = BankOcrNormalizer.parse(bcaReceipt);
      expect(parsedBca.status, OcrTransferStatus.succeeded);
      expect(parsedBca.amountIdr, 200012);
      expect(parsedBca.dateText, '07/12/2026');
      expect(parsedBca.referenceNumber, '2026120714229901');

      const mandiriReceipt = '''
Transaksi Dalam Proses
Tanggal 07-12-2026
Saldo Rp 5.000.000
Nominal Transfer IDR 250,012.00
ID Transaksi: MND-884422
''';
      final parsedMandiri = BankOcrNormalizer.parse(mandiriReceipt);
      expect(parsedMandiri.status, OcrTransferStatus.inProgress);
      expect(parsedMandiri.amountIdr, 250012);
      expect(parsedMandiri.dateText, '07-12-2026');
      expect(parsedMandiri.referenceNumber, 'MND-884422');
    });

    test('Flip receipt: savings slogan is not the transferred amount', () {
      // Text order of a real Flip screenshot (names and numbers replaced).
      const flipReceipt = '''
17:19
Status Transaksi
Singkat, padat, hemat
Rp6.500
ID Transaksi #ST2612281719000000ABC1
Transaksi berhasil diproses
28 Desember 2026 17:19 WIB
Rp300.000
Penerima
Bank Penerima
Nomor Rekening
Budi Santoso
Mandiri
1234567890123
Transfer melalui
PT Fliptech Lentera
''';
      final parsed = BankOcrNormalizer.parse(flipReceipt);
      expect(parsed.amountIdr, 300000);
      expect(parsed.status, OcrTransferStatus.succeeded);
      expect(parsed.dateText, '28 Desember 2026');
      expect(parsed.referenceNumber, 'ST2612281719000000ABC1');

      // A slogan without any known promo word is still skipped.
      expect(
        BankOcrNormalizer.parse(
          flipReceipt.replaceFirst('Singkat, padat, hemat', 'Mantap!'),
        ).amountIdr,
        300000,
      );
    });

    test('Unlabeled amount ignores fees, balances and promos', () {
      int? amountOf(String text) => BankOcrNormalizer.parse(text).amountIdr;

      expect(
        amountOf('Transfer Berhasil\nBiaya Admin\nRp2.500\nRp150.000'),
        150000,
      );
      expect(
        amountOf('Rp300.000\nTransfer Berhasil\nBiaya\nPenerima\nRp2.500'),
        300000,
      );
      expect(
        amountOf('Rp300.000\nTransfer Berhasil\nCashback hingga Rp1.000.000'),
        300000,
      );
      // Labels and values read as two separate columns.
      expect(
        amountOf('Transfer Berhasil\nBiaya admin\nRp300.000\nRp2.500'),
        300000,
      );
      // A fee is still reported when it is the only amount.
      expect(amountOf('Transfer Berhasil\nBiaya admin Rp2.500'), 2500);
    });

    test('"diproses" without "berhasil" stays in progress', () {
      OcrTransferStatus statusOf(String text) =>
          BankOcrNormalizer.parse(text).status;

      expect(
        statusOf('Transaksi sedang diproses'),
        OcrTransferStatus.inProgress,
      );
      expect(
        statusOf('Transaksi berhasil\ndiproses'),
        OcrTransferStatus.succeeded,
      );
      expect(
        statusOf('Transaksi tidak berhasil diproses'),
        OcrTransferStatus.failed,
      );
    });
  });
}

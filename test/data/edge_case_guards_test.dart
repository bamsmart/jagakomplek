import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';

KomplekRepository _repoAs(CommitteePosition position) {
  final repo = KomplekRepository.createPilotDemo();
  final user = repo.demoAccounts.firstWhere(
    (u) => u.committeePositions.contains(position),
  );
  repo.switchDemoAccount(user, mode: AppMode.pengurus);
  return repo;
}

const _dec = BillingMonth(2026, 12);

void main() {
  group('Pembayaran warga', () {
    test('kirim bukti dua kali untuk bulan yang sama ditolak', () {
      final repo = KomplekRepository.createPilotDemo();
      final c02 = repo.houses.firstWhere((h) => h.displayLabel == 'C-02');
      AppResult<Object?> submit() => repo.submitPayment(
        house: c02,
        selectedMonths: const <BillingMonth>[_dec],
        bankAccountId: 'acc_bca_rina',
        totalTransferIdr: 200000 + c02.uniqueCode,
        rawOcrText: null,
        proofImageBytes: null,
      );
      final paymentsBefore = repo.payments.length;
      expect(submit().isSuccess, isTrue);
      final second = submit();
      expect(second.isFailure, isTrue);
      expect(second.errorOrNull!.code, 'ALREADY_SUBMITTED');
      expect(repo.payments.length, paymentsBefore + 1);
    });

    test('bulan kosong, nominal 0, dan rekening asing ditolak', () {
      final repo = KomplekRepository.createPilotDemo();
      final c02 = repo.houses.firstWhere((h) => h.displayLabel == 'C-02');
      expect(
        repo
            .submitPayment(
              house: c02,
              selectedMonths: const <BillingMonth>[],
              bankAccountId: 'acc_bca_rina',
              totalTransferIdr: 200000,
              rawOcrText: null,
              proofImageBytes: null,
            )
            .errorOrNull!
            .code,
        'NO_MONTH_SELECTED',
      );
      expect(
        repo
            .submitPayment(
              house: c02,
              selectedMonths: const <BillingMonth>[_dec],
              bankAccountId: 'acc_bca_rina',
              totalTransferIdr: 0,
              rawOcrText: null,
              proofImageBytes: null,
            )
            .errorOrNull!
            .code,
        'INVALID_AMOUNT',
      );
      expect(
        repo
            .submitPayment(
              house: c02,
              selectedMonths: const <BillingMonth>[_dec],
              bankAccountId: 'acc_tidak_ada',
              totalTransferIdr: 200000,
              rawOcrText: null,
              proofImageBytes: null,
            )
            .errorOrNull!
            .code,
        'ACCOUNT_NOT_FOUND',
      );
    });

    test('status rumah per bulan ikut berubah setelah kirim bukti', () {
      final repo = KomplekRepository.createPilotDemo();
      final c02 = repo.houses.firstWhere((h) => h.displayLabel == 'C-02');
      expect(repo.houseStatusForMonth(c02.id, _dec), BillStatus.unpaid);
      final before = repo.collectionProgressForMonth(_dec);
      repo.submitPayment(
        house: c02,
        selectedMonths: const <BillingMonth>[_dec],
        bankAccountId: 'acc_bca_rina',
        totalTransferIdr: 200000 + c02.uniqueCode,
        rawOcrText: null,
        proofImageBytes: null,
      );
      expect(
        repo.houseStatusForMonth(c02.id, _dec),
        BillStatus.pendingVerification,
      );
      final after = repo.collectionProgressForMonth(_dec);
      expect(after.pendingCount, before.pendingCount + 1);
      expect(after.unpaidCount, before.unpaidCount - 1);
      expect(
        repo.houseStatusForMonth('house_tidak_ada', _dec),
        BillStatus.exempt,
      );
    });

    test('sanggahan hanya untuk pembayaran ditolak dan hanya sekali', () {
      final repo = _repoAs(CommitteePosition.bendahara);
      expect(
        repo
            .submitPaymentDispute(
              paymentId: 'pay_tidak_ada',
              reason: 'Saya sudah transfer kemarin sore',
            )
            .errorOrNull!
            .code,
        'NOT_FOUND',
      );
      final pending = repo.payments.firstWhere(
        (p) => p.status == PaymentStatus.pending,
      );
      expect(
        repo
            .submitPaymentDispute(
              paymentId: pending.id,
              reason: 'Saya sudah transfer kemarin sore',
            )
            .errorOrNull!
            .code,
        'NOT_REJECTED',
      );
      final rejectRes = repo.verifyPayment(
        paymentId: 'pay_c15_des',
        approve: false,
        rejectionReason: 'Mutasi tidak ditemukan',
      );
      expect(rejectRes.isSuccess, isTrue);
      expect(
        repo
            .submitPaymentDispute(paymentId: 'pay_c15_des', reason: 'pendek')
            .isFailure,
        isTrue,
      );
      expect(
        repo
            .submitPaymentDispute(
              paymentId: 'pay_c15_des',
              reason: 'Saya sudah transfer kemarin sore',
            )
            .isSuccess,
        isTrue,
      );
      expect(
        repo
            .submitPaymentDispute(
              paymentId: 'pay_c15_des',
              reason: 'Saya sudah transfer kemarin sore',
            )
            .errorOrNull!
            .code,
        'DUPLICATE_DISPUTE',
      );
    });

    test('bayar tunai untuk rumah yang tidak ada tidak membuat crash', () {
      final repo = _repoAs(CommitteePosition.bendahara);
      final res = repo.recordCashPaymentByCommittee(
        houseId: 'house_tidak_ada',
        month: _dec,
      );
      expect(res.errorOrNull!.code, 'HOUSE_NOT_FOUND');
    });
  });

  group('Pendaftaran warga', () {
    test('rumah tidak dikenal ditolak, bukan dialihkan ke rumah pertama', () {
      final repo = KomplekRepository.createPilotDemo();
      final res = repo.submitResidentRegistration(
        fullName: 'Ibu Ratna',
        phone: '081355667788',
        houseId: 'house_Z99',
        memberType: HouseMemberType.owner,
      );
      expect(res.errorOrNull!.code, 'HOUSE_NOT_FOUND');
    });

    test('daftar ganda ditolak, persetujuan tidak bisa diulang', () {
      final repo = KomplekRepository.createPilotDemo();
      AppResult<Object?> register() => repo.submitResidentRegistration(
        fullName: 'Ibu Ratna',
        phone: '+62 813-5566-7788',
        houseId: 'house_A03',
        memberType: HouseMemberType.owner,
      );
      final first = register();
      expect(first.isSuccess, isTrue);
      expect(register().errorOrNull!.code, 'DUPLICATE_REGISTRATION');

      final ketua = repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(CommitteePosition.ketua),
      );
      repo.switchDemoAccount(ketua, mode: AppMode.pengurus);
      final id = (first.valueOrNull! as ResidentRegistrationRequest).id;
      expect(
        repo.reviewResidentRegistration(requestId: id, approve: true).isSuccess,
        isTrue,
      );
      expect(
        repo
            .reviewResidentRegistration(requestId: id, approve: false)
            .errorOrNull!
            .code,
        'ALREADY_REVIEWED',
      );
    });

    test('tanggal akhir sewa yang sudah lewat ditolak', () {
      final repo = KomplekRepository.createPilotDemo();
      final res = repo.registerTenantByOwner(
        tenantName: 'Mas Dimas',
        tenantPhone: '081399887766',
        leaseEndDateWib: WibDateTime.wib(2025, 1, 1),
      );
      expect(res.errorOrNull!.code, 'INVALID_LEASE_END');
    });
  });

  group('Keuangan pengurus', () {
    test('transfer antar rekening tidak boleh melebihi saldo', () {
      final repo = _repoAs(CommitteePosition.bendahara);
      final kas = repo.bankAccounts.firstWhere((a) => a.id == 'acc_kas_tunai');
      final res = repo.createAccountTransfer(
        fromAccountId: kas.id,
        toAccountId: 'acc_bca_rina',
        amountIdr: kas.balanceIdr + 1,
        note: 'Setor',
      );
      expect(res.errorOrNull!.code, 'INSUFFICIENT_BALANCE');
      expect(
        repo.bankAccounts.firstWhere((a) => a.id == kas.id).balanceIdr,
        kas.balanceIdr,
      );
    });

    test('nominal mutasi bank berdesimal dibaca sebagai rupiah utuh', () {
      expect(KomplekRepository.parseMutationAmount('1.250.000,00'), 1250000);
      expect(KomplekRepository.parseMutationAmount('1,250,000.00'), 1250000);
      expect(KomplekRepository.parseMutationAmount('Rp 150.123'), 150123);
      expect(KomplekRepository.parseMutationAmount('200033'), 200033);
      expect(KomplekRepository.parseMutationAmount('200.033 CR'), 200033);
      expect(KomplekRepository.parseMutationAmount('abc'), isNull);
      expect(KomplekRepository.parseMutationAmount('9' * 20), isNull);
    });

    test('impor CSV tanpa baris valid memberi pesan jelas', () {
      final repo = _repoAs(CommitteePosition.bendahara);
      final res = repo.importBankMutationsCsv(
        bankAccountId: 'acc_bca_rina',
        csvText: 'tanggal;keterangan\nabc;xyz',
      );
      expect(res.errorOrNull!.code, 'NO_VALID_ROW');
    });

    test('iuran tambahan dibatasi maksimal 24 bulan', () {
      final repo = _repoAs(CommitteePosition.bendahara);
      final res = repo.createAdHocFee(
        name: 'Renovasi pos',
        monthlyAmountIdr: 50000,
        startMonth: const BillingMonth(2027, 1),
        installmentMonths: 120,
        targetStatuses: const <HouseStatus>{HouseStatus.occupied},
      );
      expect(res.errorOrNull!.code, 'INVALID_ADHOC');
    });
  });

  group('Satpam & penilaian', () {
    test('aktivitas tambahan tidak bisa disetujui dua kali (poin ganda)', () {
      final repo = _repoAs(CommitteePosition.koordinatorKeamanan);
      final ledgerBefore = repo.pointLedger.length;
      expect(
        repo
            .decideExtraActivity(activityId: 'act_seed_1', approve: true)
            .isSuccess,
        isTrue,
      );
      final again = repo.decideExtraActivity(
        activityId: 'act_seed_1',
        approve: true,
      );
      expect(again.errorOrNull!.code, 'ALREADY_DECIDED');
      expect(repo.pointLedger.length, ledgerBefore + 1);
    });

    test(
      'sanggahan patroli tidak bisa ganda dan keputusan tidak bisa dibalik',
      () {
        final repo = _repoAs(CommitteePosition.koordinatorKeamanan);
        AppResult<Object?> dispute() => repo.submitPatrolDispute(
          roundId: 'round_dec6_siang_3',
          guardId: 'guard_darto',
          reasonCategory: 'Menangani tamu darurat',
          explanation: 'Mengantar tamu medis ke rumah A-09.',
        );
        final first = dispute();
        expect(first.isSuccess, isTrue);
        expect(dispute().errorOrNull!.code, 'DUPLICATE_DISPUTE');
        final id = (first.valueOrNull! as PatrolDispute).id;
        expect(
          repo.decidePatrolDispute(disputeId: id, accept: true).isSuccess,
          isTrue,
        );
        expect(
          repo
              .decidePatrolDispute(disputeId: id, accept: false)
              .errorOrNull!
              .code,
          'ALREADY_DECIDED',
        );
        expect(
          repo
              .submitPatrolDispute(
                roundId: 'round_x',
                guardId: 'guard_tidak_ada',
                reasonCategory: 'Lain',
                explanation: 'Penjelasan',
              )
              .errorOrNull!
              .code,
          'GUARD_NOT_FOUND',
        );
      },
    );

    test('warga hanya bisa menilai satpam sekali per periode, 1–5 bintang', () {
      final repo = KomplekRepository.createPilotDemo();
      final guardId = repo.guards.first.id;
      expect(
        repo
            .submitGuardRatings(starsByGuardId: <String, int>{guardId: 9})
            .errorOrNull!
            .code,
        'INVALID_STARS',
      );
      expect(repo.hasRatedGuardsThisPeriod, isFalse);
      expect(
        repo
            .submitGuardRatings(starsByGuardId: <String, int>{guardId: 5})
            .isSuccess,
        isTrue,
      );
      expect(repo.hasRatedGuardsThisPeriod, isTrue);
      expect(
        repo
            .submitGuardRatings(starsByGuardId: <String, int>{guardId: 1})
            .errorOrNull!
            .code,
        'ALREADY_RATED',
      );
    });

    test('nilai koordinator di luar 1–5 ditolak', () {
      final repo = _repoAs(CommitteePosition.koordinatorKeamanan);
      final res = repo.updateCoordinatorRating(
        guardId: repo.guards.first.id,
        month: _dec,
        stars: 7,
      );
      expect(res.errorOrNull!.code, 'INVALID_STARS');
    });
  });

  group('Keluhan & setup', () {
    test('keluhan terlalu pendek ditolak dan teks dibersihkan', () {
      final repo = KomplekRepository.createPilotDemo();
      expect(
        repo
            .submitComplaint(
              category: ComplaintCategory.sampah,
              description: '  ok  ',
              isAnonymous: false,
            )
            .errorOrNull!
            .code,
        'INVALID_COMPLAINT',
      );
      final res = repo.submitComplaint(
        category: ComplaintCategory.sampah,
        description: 'Sampah   menumpuk\n\n\n\ndi gang   Melati​',
        isAnonymous: false,
      );
      expect(res.valueOrNull!.description, 'Sampah menumpuk\n\ndi gang Melati');
    });

    test('impor data rumah menolak kolom kosong & rumah ganda', () {
      final repo = _repoAs(CommitteePosition.ketua);
      expect(
        repo.importHousesFromCsvSetup('A,,Gang Melati').errorOrNull!.code,
        'INVALID_ROW',
      );
      expect(
        repo
            .importHousesFromCsvSetup('A,15,Gang Melati\na,15,Gang Melati')
            .errorOrNull!
            .code,
        'DUPLICATE_ROW',
      );
      final ok = repo.importHousesFromCsvSetup(
        'Blok,Nomor,Gang\nA,15,Gang Melati\nA,15A,Gang Melati',
      );
      expect(ok.valueOrNull, 2);
    });
  });

  group('Validasi input', () {
    test('sanitizeText membuang karakter tak terlihat & memotong panjang', () {
      expect(
        AppInputValidators.sanitizeText('  a\u0000b   c \r\n\r\n\r\nd  '),
        'ab c\n\nd',
      );
      expect(
        AppInputValidators.sanitizeText('x' * 500, maxLength: 10).length,
        10,
      );
    });

    test('nama tidak boleh berisi angka/simbol dan dibatasi panjangnya', () {
      expect(AppInputValidators.validateFullName("Siti Nur'aini"), isNull);
      expect(AppInputValidators.validateFullName('Hj. Siti, S.Pd'), isNull);
      expect(AppInputValidators.validateFullName('Budi123'), isNotNull);
      expect(AppInputValidators.validateFullName('a' * 61), isNotNull);
    });

    test('nominal lebih dari 12 digit ditolak', () {
      expect(
        AppInputValidators.validateRupiahAmount('1.000.000.000.000'),
        isNotNull,
      );
      expect(
        AppInputValidators.validateRupiahAmount('999.999.999.999'),
        isNull,
      );
    });

    test('RupiahInputFormatter menolak digit ke-13', () {
      const formatter = RupiahInputFormatter();
      const old = TextEditingValue(text: '999.999.999.999');
      final next = formatter.formatEditUpdate(
        old,
        const TextEditingValue(
          text: '999.999.999.9999',
          selection: TextSelection.collapsed(offset: 16),
        ),
      );
      expect(next.text, old.text);
    });

    test('daftar dari repository tidak bisa diubah dari luar', () {
      final repo = KomplekRepository.createPilotDemo();
      expect(() => repo.houses.clear(), throwsUnsupportedError);
      expect(() => repo.bills.removeLast(), throwsUnsupportedError);
    });
  });
}

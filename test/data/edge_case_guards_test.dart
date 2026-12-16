import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/geo_math.dart';
import 'package:jaga_komplek/core/utils/idempotency_key.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/domain/engines/billing_engine.dart';
import 'package:jaga_komplek/domain/engines/schedule_and_patrol_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/features/warga/bills_and_payment_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

KomplekRepository _repoAs(CommitteePosition position) {
  final repo = KomplekRepository.createPilotDemo();
  final user = repo.demoAccounts.firstWhere(
    (u) => u.committeePositions.contains(position),
  );
  repo.switchDemoAccount(user, mode: AppMode.pengurus);
  return repo;
}

const _dec = BillingMonth(2026, 12);

/// AB-22: penilaian satpam hanya dibuka tanggal 20 sampai akhir bulan.
DateTime _ratingOpenClock() => DateTime(2026, 12, 22, 9);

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
      final repo = KomplekRepository.createPilotDemo(clock: _ratingOpenClock);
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

    test(
      'SA-05: Backspace tepat di belakang titik menghapus digit di depannya',
      () {
        const formatter = RupiahInputFormatter();
        const old = TextEditingValue(
          text: '1.250.000',
          selection: TextSelection.collapsed(offset: 2),
        );
        final next = formatter.formatEditUpdate(
          old,
          const TextEditingValue(
            text: '1250.000',
            selection: TextSelection.collapsed(offset: 1),
          ),
        );
        expect(next.text, '250.000');
        expect(next.selection.extentOffset, 0);
      },
    );

    test('SA-05: Backspace di tengah angka menjaga kursor', () {
      const formatter = RupiahInputFormatter();
      const old = TextEditingValue(
        text: '1.250.000',
        selection: TextSelection.collapsed(offset: 6),
      );
      final next = formatter.formatEditUpdate(
        old,
        const TextEditingValue(
          text: '1.25.000',
          selection: TextSelection.collapsed(offset: 5),
        ),
      );
      expect(next.text, '125.000');
      expect(next.selection.extentOffset, 3);
    });

    test(
      'SA-05: Delete tepat di depan titik menghapus digit di belakangnya',
      () {
        const formatter = RupiahInputFormatter();
        const old = TextEditingValue(
          text: '1.250.000',
          selection: TextSelection.collapsed(offset: 1),
        );
        final next = formatter.formatEditUpdate(
          old,
          const TextEditingValue(
            text: '1250.000',
            selection: TextSelection.collapsed(offset: 1),
          ),
        );
        expect(next.text, '150.000');
        expect(next.selection.extentOffset, 1);
      },
    );

    test('daftar dari repository tidak bisa diubah dari luar', () {
      final repo = KomplekRepository.createPilotDemo();
      expect(() => repo.houses.clear(), throwsUnsupportedError);
      expect(() => repo.bills.removeLast(), throwsUnsupportedError);
    });
  });

  group('Regresi sanitasi utilitas & domain', () {
    test('RupiahFormatter.formatCompact tidak memangkas nol angka bulat', () {
      expect(RupiahFormatter.formatCompact(10000000), '10 jt');
      expect(RupiahFormatter.formatCompact(20000000), '20 jt');
      expect(RupiahFormatter.formatCompact(100000000), '100 jt');
      expect(RupiahFormatter.formatCompact(7200000), '7,2 jt');
      expect(RupiahFormatter.formatCompact(12450000), '12,45 jt');
      expect(RupiahFormatter.formatCompact(-10000000), '−10 jt');
      expect(RupiahFormatter.formatCompact(100000), '100 rb');
    });

    test(
      'BillingMonth.fromWib tidak menggeser +7 jam ganda dan fromIso memvalidasi bulan',
      () {
        final akhirBulanMalamWib = WibDateTime.wib(2026, 12, 31, 20, 30);
        expect(
          BillingMonth.fromWib(akhirBulanMalamWib),
          const BillingMonth(2026, 12),
        );
        expect(
          () => BillingMonth.fromIso('2026-13'),
          throwsA(isA<FormatException>()),
        );
        expect(
          () => BillingMonth.fromIso('2026-00'),
          throwsA(isA<FormatException>()),
        );
      },
    );

    test(
      'GeoMath.distanceMeters aman untuk koordinat antipodal (tanpa NaN)',
      () {
        final dist = GeoMath.distanceMeters(
          lat1: 0,
          lon1: 0,
          lat2: 0,
          lon2: 180,
        );
        expect(dist.isFinite, isTrue);
        expect(dist, greaterThan(20000000));
      },
    );

    test('ImageHasher.hammingDistance aman untuk string non-hex', () {
      expect(
        ImageHasher.hammingDistance('zzzzzzzzzzzzzzzz', '0000000000000000'),
        64,
      );
    });

    test(
      'BillingEngine menandai bukti OCR Gagal dan duplikat ref lintas huruf besar/kecil',
      () {
        const engine = BillingEngine();
        final now = WibDateTime.wib(2026, 12, 7, 10);
        final old = PaymentSubmission(
          id: 'pay_old',
          complexId: 'cx',
          houseId: 'h1',
          houseLabel: 'A-01',
          submittedByUserId: 'u1',
          submittedByName: 'Warga 1',
          bankAccountId: 'acc_1',
          months: const <BillingMonth>[_dec],
          baseAmountIdr: 200000,
          uniqueCodeIdr: 1,
          totalTransferIdr: 200001,
          submittedAtWib: now,
          bankReference: 'ref-9988',
        );
        final candidate = PaymentSubmission(
          id: 'pay_new',
          complexId: 'cx',
          houseId: 'h2',
          houseLabel: 'A-02',
          submittedByUserId: 'u2',
          submittedByName: 'Warga 2',
          bankAccountId: 'acc_1',
          months: const <BillingMonth>[_dec],
          baseAmountIdr: 200000,
          uniqueCodeIdr: 2,
          totalTransferIdr: 200002,
          submittedAtWib: now,
          bankReference: ' REF-9988 ',
          ocrStatusLabel: 'Gagal',
        );
        final check = engine.evaluateProofAndMutationMatch(
          candidate: candidate,
          historicalSubmissions: <PaymentSubmission>[old],
          bankMutations: const <BankMutationEntry>[],
        );
        expect(check.isFlaggedSuspicious, isTrue);
        expect(
          check.reasons.any(
            (r) => r.contains('Nomor referensi pernah dipakai'),
          ),
          isTrue,
        );
        expect(check.reasons.any((r) => r.contains('gagal')), isTrue);
      },
    );

    test(
      'ScheduleAndPatrolEngine menolak shift bertumpuk (OVERLAPPING_SHIFT)',
      () {
        const engine = ScheduleAndPatrolEngine();
        const pagi = ShiftConfig(
          code: ShiftCode.pagi,
          label: 'Pagi',
          startHour: 6,
          endHour: 14,
        );
        final day = WibDateTime.wib(2026, 12, 10);
        final existing = ShiftAssignment(
          id: 's1',
          complexId: 'cx',
          shiftDateWib: day,
          shiftConfig: pagi,
          guardId: 'g1',
        );
        final overlapping = ShiftAssignment(
          id: 's2',
          complexId: 'cx',
          shiftDateWib: day,
          shiftConfig: pagi,
          guardId: 'g1',
        );
        final res = engine.validateAssignmentLimits(
          guardId: 'g1',
          candidate: overlapping,
          existingAssignments: <ShiftAssignment>[existing],
        );
        expect(res.isFailure, isTrue);
        expect(res.errorOrNull!.code, 'OVERLAPPING_SHIFT');
      },
    );

    test(
      'submitPayment foto nyata tanpa OCR tidak mendaur ulang ref demo dan menandai OCR Gagal',
      () {
        final repo = KomplekRepository.createPilotDemo();
        final c02 = repo.houses.firstWhere((h) => h.displayLabel == 'C-02');
        final first = repo.submitPayment(
          house: c02,
          selectedMonths: const <BillingMonth>[_dec],
          bankAccountId: 'acc_bca_rina',
          totalTransferIdr: 200000 + c02.uniqueCode,
          rawOcrText: '',
          proofImageBytes: Uint8List.fromList(const <int>[1, 2, 3, 4, 5, 6]),
        );
        expect(first.isSuccess, isTrue);
        expect(first.valueOrNull!.bankReference, isNull);
        expect(first.valueOrNull!.ocrStatusLabel, 'Perlu cek manual');

        final c09 = repo.houses.firstWhere((h) => h.displayLabel == 'C-09');
        final failedOcr = repo.submitPayment(
          house: c09,
          selectedMonths: const <BillingMonth>[_dec],
          bankAccountId: 'acc_bca_rina',
          totalTransferIdr: 200000 + c09.uniqueCode,
          rawOcrText: 'TRANSAKSI GAGAL Rp 200.000',
          proofImageBytes: Uint8List.fromList(const <int>[9, 8, 7, 6, 5, 4]),
        );
        expect(failedOcr.isSuccess, isTrue);
        expect(failedOcr.valueOrNull!.ocrStatusLabel, 'Gagal');
        expect(failedOcr.valueOrNull!.isFlaggedSuspicious, isTrue);
      },
    );

    test(
      'impor CSV rumah mendeteksi duplikat setelah normalisasi (A-1 vs A-01)',
      () {
        final repo = _repoAs(CommitteePosition.ketua);
        final res = repo.importHousesFromCsvSetup(
          'A,1,Gang Melati\nA,01,Gang Melati',
        );
        expect(res.isFailure, isTrue);
        expect(res.errorOrNull!.code, 'DUPLICATE_ROW');
      },
    );

    test(
      'submitGuardRatings tetap tersimpan pada komplek baru tanpa seed rating',
      () {
        final repo = KomplekRepository.createNewComplex(
          complexName: 'Komplek Baru',
          founderName: 'Pak Ketua',
          founderBlock: 'A',
          founderNumber: '01',
          clock: _ratingOpenClock,
        );
        final guardRes = repo.addGuardProfile(
          fullName: 'Pak Budi',
          phone: '081234567890',
          guardType: GuardType.permanent,
          baseSalaryIdr: 2000000,
          reserveShiftRateIdr: 120000,
        );
        expect(guardRes.isSuccess, isTrue);
        final guardId = guardRes.valueOrNull!.id;
        final rateRes = repo.submitGuardRatings(
          starsByGuardId: <String, int>{guardId: 5},
        );
        expect(rateRes.isSuccess, isTrue);
        final summary = repo.guardRatings.where((r) => r.guardId == guardId);
        expect(summary.length, 1);
        expect(summary.first.citizenStars, const <int>[5]);
        expect(summary.first.citizenComments, isEmpty);
      },
    );

    test('komentar rating tersimpan per satpam, komentar kosong diabaikan', () {
      final repo = KomplekRepository.createPilotDemo(clock: _ratingOpenClock);
      expect(repo.guards.length, greaterThanOrEqualTo(2));
      final a = repo.guards[0].id;
      final b = repo.guards[1].id;
      final res = repo.submitGuardRatings(
        starsByGuardId: <String, int>{a: 5, b: 3},
        commentsByGuardId: <String, String>{a: '  Sigap buka portal ', b: ' '},
      );
      expect(res.isSuccess, isTrue);
      GuardMonthlyRatingSummary of(String id) => repo.guardRatings.firstWhere(
        (r) => r.guardId == id && r.periodMonth == repo.guardRatingMonth,
      );
      expect(of(a).citizenComments.last, 'Sigap buka portal');
      expect(of(b).citizenComments, isNot(contains(' ')));
      expect(of(b).citizenComments, isNot(contains('')));
    });

    test('AppNavigationController.push menduplikasi-bersih rute yang sama', () {
      final nav = AppNavigationController();
      nav.push(AppRoute.wargaKas);
      nav.push(AppRoute.wargaInfo);
      nav.push(AppRoute.wargaKas);
      expect(nav.stack.where((r) => r == AppRoute.wargaKas).length, 1);
      expect(nav.currentRoute, AppRoute.wargaKas);
      nav.dispose();
    });

    test(
      'AppRouteGuard memblokir akses /pengurus & /satpam non-otorisasi di mode produksi',
      () {
        const warga = UserAccount(
          id: 'u_warga',
          complexId: 'cx',
          fullName: 'Warga Biasa',
          phone: '081200000001',
          primaryRole: AppRole.warga,
        );
        const pengurus = UserAccount(
          id: 'u_pengurus',
          complexId: 'cx',
          fullName: 'Bendahara',
          phone: '081200000002',
          primaryRole: AppRole.warga,
          committeePositions: <CommitteePosition>[CommitteePosition.bendahara],
        );

        expect(
          AppRouteGuard.canAccess(
            AppRoute.pengurusDashboard,
            user: warga,
            isDemoMode: false,
          ),
          isFalse,
        );
        expect(
          AppRouteGuard.canAccess(
            AppRoute.pengurusAudit,
            user: warga,
            isDemoMode: false,
          ),
          isFalse,
        );
        expect(
          AppRouteGuard.canAccess(
            AppRoute.satpamHome,
            user: warga,
            isDemoMode: false,
          ),
          isFalse,
        );
        expect(
          AppRouteGuard.canAccess(
            AppRoute.satpamMasukShift,
            user: warga,
            isDemoMode: false,
          ),
          isTrue,
        );
        expect(
          AppRouteGuard.canAccess(
            AppRoute.pengurusDashboard,
            user: pengurus,
            isDemoMode: false,
          ),
          isTrue,
        );
        // Mode demo tetap terbuka untuk eksplorasi & audit visual.
        expect(
          AppRouteGuard.canAccess(
            AppRoute.pengurusDashboard,
            user: warga,
            isDemoMode: true,
          ),
          isTrue,
        );
      },
    );

    test('IdempotencyKeyGenerator menghasilkan kunci unik & aman URL', () {
      final keys = <String>{
        for (var i = 0; i < 100; i++) IdempotencyKeyGenerator.next('pay'),
      };
      expect(keys.length, 100);
      for (final key in keys) {
        expect(
          RegExp(r'^pay_[a-z0-9]+_[a-z0-9]{4}_[0-9a-f]{12}$').hasMatch(key),
          isTrue,
        );
      }
    });

    test(
      'guardsEligibleForRating hanya menampilkan satpam yang benar-benar bertugas pada bulan itu',
      () {
        final demo = KomplekRepository.createPilotDemo();
        final nov = demo.lastClosedPayrollMonth;
        final eligibleDemo = demo.guardsEligibleForRating(nov);
        expect(eligibleDemo, isNotEmpty);
        for (final item in eligibleDemo) {
          expect(
            item.recap.attendedShifts + item.recap.extraShifts,
            greaterThan(0),
          );
        }

        // Komplek baru belum punya catatan kehadiran -> daftar rating kosong.
        final fresh = KomplekRepository.createNewComplex(
          complexName: 'Komplek Kosong',
          founderName: 'Pak Ketua',
          founderBlock: 'A',
          founderNumber: '01',
        );
        fresh.addGuardProfile(
          fullName: 'Pak Baru',
          phone: '081234567899',
          guardType: GuardType.permanent,
          baseSalaryIdr: 2000000,
          reserveShiftRateIdr: 120000,
        );
        expect(
          fresh.guardsEligibleForRating(fresh.lastClosedPayrollMonth),
          isEmpty,
        );
      },
    );

    test(
      'PaymentDraftController.forRepository memakai jam aktif & rekening komplek (tanpa tanggal tertanam)',
      () {
        final demo = KomplekRepository.createPilotDemo();
        final draft = PaymentDraftController.forRepository(demo);
        expect(draft.selectedMonths, <BillingMonth>[
          BillingMonth.fromWib(demo.nowWib),
        ]);
        expect(draft.selectedBankAccountId, demo.bankAccounts.first.id);
        draft.dispose();
      },
    );

    test('BackendEnvironment membedakan mode demo vs produksi dengan aman', () {
      const unconfigured = BackendEnvironment(
        supabaseUrl: '',
        supabasePublishableKey: '',
        demoModeFlag: false,
      );
      expect(unconfigured.isConfigured, isFalse);
      expect(unconfigured.isDemoMode, isTrue);
      expect(unconfigured.isProductionBackendReady, isFalse);

      const production = BackendEnvironment(
        supabaseUrl: 'https://example.supabase.co',
        supabasePublishableKey: 'sb_publishable_test',
        demoModeFlag: false,
      );
      expect(production.isConfigured, isTrue);
      expect(production.isDemoMode, isFalse);
      expect(production.isProductionBackendReady, isTrue);
      expect(production.supabaseAnonKey, 'sb_publishable_test');
    });
  });
}

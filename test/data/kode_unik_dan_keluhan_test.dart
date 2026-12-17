import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

void main() {
  KomplekRepository bendaharaRepo() {
    final repo = KomplekRepository.createPilotDemo();
    final user = repo.demoAccounts.firstWhere(
      (u) => u.committeePositions.contains(CommitteePosition.bendahara),
    );
    repo.switchDemoAccount(user, mode: AppMode.pengurus);
    return repo;
  }

  group('Kode unik hanya penanda', () {
    test('transfer sebesar tagihan tanpa kode unik tetap diterima & lunas', () {
      final repo = bendaharaRepo();
      final c02 = repo.houses.firstWhere((h) => h.displayLabel == 'C-02');
      const month = BillingMonth(2026, 12);
      final due = repo.bills
          .where(
            (b) =>
                b.houseId == c02.id &&
                b.month == month &&
                b.status == BillStatus.unpaid,
          )
          .fold<int>(0, (s, b) => s + b.remainingIdr);
      expect(due, greaterThan(0));

      final sub = repo.submitPayment(
        house: c02,
        selectedMonths: const <BillingMonth>[month],
        bankAccountId: 'acc_bca_rina',
        totalTransferIdr: due,
        rawOcrText: 'Transfer Berhasil Rp$due',
        proofImageBytes: null,
      );
      expect(sub.isSuccess, isTrue);
      final payment = sub.valueOrNull!;
      // Bagian kode unik 0: server tidak lagi menganggapnya kurang bayar.
      expect(payment.uniqueCodeIdr, 0);
      expect(payment.baseAmountIdr, due);
      expect(payment.suspiciousReason ?? '', isNot(contains('kode unik')));

      final verify = repo.verifyPayment(paymentId: payment.id, approve: true);
      expect(verify.isSuccess, isTrue);
      final after = repo.bills.where(
        (b) => b.houseId == c02.id && b.month == month,
      );
      expect(after.every((b) => b.status == BillStatus.paid), isTrue);
    });

    test('transfer dengan kode unik tetap memisahkan kodenya', () {
      final repo = bendaharaRepo();
      final c02 = repo.houses.firstWhere((h) => h.displayLabel == 'C-02');
      const month = BillingMonth(2026, 12);
      final due = repo.bills
          .where(
            (b) =>
                b.houseId == c02.id &&
                b.month == month &&
                b.status == BillStatus.unpaid,
          )
          .fold<int>(0, (s, b) => s + b.remainingIdr);
      final sub = repo.submitPayment(
        house: c02,
        selectedMonths: const <BillingMonth>[month],
        bankAccountId: 'acc_bca_rina',
        totalTransferIdr: due + c02.uniqueCode,
        rawOcrText: 'Transfer Berhasil Rp${due + c02.uniqueCode}',
        proofImageBytes: null,
      );
      expect(sub.valueOrNull!.uniqueCodeIdr, c02.uniqueCode);
      expect(sub.valueOrNull!.baseAmountIdr, due);
    });
  });

  group('Keluhan gagal di server', () {
    test('pesan galat menyebut keluhan, bukan pembayaran', () async {
      final repo = KomplekRepository.createPilotDemo();
      final errors = <AppException>[];
      repo.attachCloudSync(
        onCloudSubmitComplaint: (_) async => const AppFailure<String>(
          AppException(
            code: 'SERVER_ERROR',
            message: 'Terjadi kendala pada server.',
          ),
        ),
        onCloudWriteFailure: errors.add,
      );
      final res = repo.submitComplaint(
        category: ComplaintCategory.lampuJalan,
        description: 'Lampu depan blok B mati sejak semalam.',
        isAnonymous: false,
      );
      expect(res.isSuccess, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(errors, hasLength(1));
      expect(errors.single.message, startsWith('Keluhan belum terkirim'));
      expect(errors.single.message.toLowerCase(), isNot(contains('transfer')));
    });

    test('INVALID_COMPLAINT dari server punya pesan sendiri', () {
      final err = SupabaseErrorMapper.map(
        const PostgrestException(message: 'INVALID_COMPLAINT', code: 'P0001'),
      );
      expect(err.code, 'INVALID_COMPLAINT');
      expect(err.message, contains('keluhan'));
    });
  });
}

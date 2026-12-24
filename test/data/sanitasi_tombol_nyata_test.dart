import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Tombol dan sakelar yang dulu terlihat bekerja padahal tidak.
void main() {
  KomplekRepository demo({bool isDemoMode = true}) =>
      KomplekRepository.createPilotDemo(isDemoMode: isDemoMode);

  void asChairman(KomplekRepository repo) => repo.switchDemoAccount(
    repo.demoAccounts.firstWhere(
      (u) => u.committeePositions.contains(CommitteePosition.ketua),
    ),
    mode: AppMode.pengurus,
  );

  group('Sakelar notifikasi', () {
    test('gagal disimpan: sakelar kembali seperti semula', () async {
      final repo = demo(isDemoMode: false);
      final sent = <bool>[];
      repo.attachCloudSync(
        onCloudSetAnnouncementPush: (enabled) async {
          sent.add(enabled);
          return const AppFailure<void>(AppException(code: 'X', message: 'x'));
        },
      );
      expect(repo.currentUser.announcementPushEnabled, isTrue);
      repo.setAnnouncementPush(false);
      expect(repo.currentUser.announcementPushEnabled, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(sent, <bool>[false]);
      expect(repo.currentUser.announcementPushEnabled, isTrue);
    });

    test('berhasil disimpan: hanya sakelar itu yang berubah', () async {
      final repo = demo(isDemoMode: false);
      repo.attachCloudSync(
        onCloudUpdateNotificationPrefs: (_) async =>
            const AppSuccess<void>(null),
      );
      final before = repo.currentUser;
      repo.toggleWhatsappReminder(false);
      await Future<void>.delayed(Duration.zero);
      final after = repo.currentUser;
      expect(after.whatsappReminderEnabled, isFalse);
      expect(after.announcementPushEnabled, before.announcementPushEnabled);
      expect(after.auditorCanManage, before.auditorCanManage);
      expect(after.houseIds, before.houseIds);
    });
  });

  group('Mutasi bank', () {
    PaymentSubmission pending(
      String id,
      String house, {
      int amount = 150123,
      PaymentStatus status = PaymentStatus.pending,
    }) => PaymentSubmission(
      id: id,
      complexId: 'cx',
      houseId: 'house_${house.replaceAll('-', '')}',
      houseLabel: house,
      submittedByUserId: 'u_$id',
      submittedByName: id,
      bankAccountId: 'acc_bca_rina',
      months: const <BillingMonth>[BillingMonth(2026, 12)],
      baseAmountIdr: amount,
      uniqueCodeIdr: 0,
      totalTransferIdr: amount,
      submittedAtWib: WibDateTime.wib(2026, 12, 7, 9),
      status: status,
    );
    bool matched(KomplekRepository repo, String id) =>
        repo.payments.firstWhere((p) => p.id == id).mutationMatched;
    KomplekRepository withPayments(List<PaymentSubmission> payments) {
      final repo = demo();
      asChairman(repo);
      repo.applySlicePatch(payments: payments);
      return repo;
    }

    test('satu transfer tidak mencocokkan dua pembayaran', () {
      final repo = withPayments(<PaymentSubmission>[
        pending('p1', 'A-01'),
        pending('p2', 'A-12'),
      ]);
      final none = repo.importBankMutationsCsv(
        bankAccountId: 'acc_bca_rina',
        csvText: '150123;TRSF DARI BUDI',
      );
      expect(none.valueOrNull?.matchedCount, 0);
      expect(matched(repo, 'p1') || matched(repo, 'p2'), isFalse);

      // Nomor rumah di keterangan menentukan pasangannya; A1 bukan A12.
      final one = repo.importBankMutationsCsv(
        bankAccountId: 'acc_bca_rina',
        csvText: '150123;IPL RUMAH A12',
      );
      expect(one.isSuccess, isTrue, reason: one.errorOrNull?.message);
      expect(matched(repo, 'p2'), isTrue);
    });

    test('baris yang sama diimpor dua kali tidak dihitung lagi', () {
      final repo = withPayments(<PaymentSubmission>[pending('p1', 'A-01')]);
      const csv = '150123;IPL A1';
      expect(
        repo
            .importBankMutationsCsv(bankAccountId: 'acc_bca_rina', csvText: csv)
            .valueOrNull
            ?.matchedCount,
        1,
      );
      expect(
        repo
            .importBankMutationsCsv(bankAccountId: 'acc_bca_rina', csvText: csv)
            .errorOrNull
            ?.code,
        'ALREADY_IMPORTED',
      );
    });

    test('tanda cocok bertahan setelah data dimuat ulang', () {
      final repo = withPayments(<PaymentSubmission>[pending('p1', 'A-01')]);
      repo.importBankMutationsCsv(
        bankAccountId: 'acc_bca_rina',
        csvText: '150123;IPL A1',
      );
      repo.applySlicePatch(
        payments: <PaymentSubmission>[pending('p1', 'A-01')],
      );
      expect(matched(repo, 'p1'), isTrue);

      // Bukti ditolak: transfernya boleh dipakai bukti yang dikirim ulang.
      repo.applySlicePatch(
        payments: <PaymentSubmission>[
          pending('p1', 'A-01', status: PaymentStatus.rejected),
          pending('p3', 'A-01'),
        ],
      );
      expect(matched(repo, 'p3'), isTrue);
    });
  });

  group('Pengurus bisa memperbaiki data yang salah', () {
    test('info komplek bisa diubah dan dihapus', () {
      final repo = demo();
      asChairman(repo);
      final link = repo
          .addComplexLinkLocally(
            category: 'emergency_number',
            title: 'Polsek',
            targetValue: '021500110',
          )
          .valueOrNull!;
      final count = repo.links.length;
      final res = repo.addComplexLinkLocally(
        linkId: link.id,
        category: 'emergency_number',
        title: 'Polsek',
        targetValue: '021500111',
      );
      expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
      expect(repo.links.length, count);
      expect(
        repo.links.firstWhere((l) => l.id == link.id).targetValue,
        '021500111',
      );
      expect(repo.removeComplexLinkLocally(link.id).isSuccess, isTrue);
      expect(repo.links.any((l) => l.id == link.id), isFalse);
    });

    test('titik patroli yang salah tempat bisa dihapus', () {
      final repo = demo();
      asChairman(repo);
      final first = repo.checkpoints.first;
      expect(repo.removeCheckpointLocally(first.id).isSuccess, isTrue);
      expect(repo.checkpoints.any((c) => c.id == first.id), isFalse);
    });

    test('rekening terakhir tidak bisa dinonaktifkan', () {
      final repo = demo();
      asChairman(repo);
      final banks = repo.activeBankAccounts
          .where((a) => !a.isCashRegister)
          .toList();
      for (final a in banks.skip(1)) {
        expect(repo.deactivateBankAccountLocally(a.id).isSuccess, isTrue);
      }
      expect(
        repo.deactivateBankAccountLocally(banks.first.id).errorOrNull?.code,
        'LAST_ACCOUNT',
      );
      expect(repo.activeBankAccounts.where((a) => !a.isCashRegister).length, 1);
    });
  });

  test('skor warga aktif hanya dari yang benar-benar tercatat', () {
    final repo = demo();
    // Pindah ke bulan yang belum ada apa-apa: tidak ada poin kehadiran bawaan.
    final empty = KomplekRepository.createNewComplex(
      complexName: 'Komplek Baru',
      founderName: 'Pak Budi',
      founderPhone: '081234567890',
      founderBlock: 'A',
      founderNumber: '1',
      cleaningFeeIdr: 0,
      mediaOcrService: repo.mediaOcrService,
      locationService: repo.locationService,
    );
    expect(empty.currentHouseActiveness.totalPoints, 0);
  });
}

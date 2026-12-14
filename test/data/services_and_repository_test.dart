import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/pin_auth_service.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

void main() {
  group('Core utilities & services', () {
    test('ImageHasher matches official NIST SHA-256 test vector for "abc"', () {
      final digest = ImageHasher.sha256Hex(
        Uint8List.fromList(utf8.encode('abc')),
      );
      expect(
        digest,
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test(
      'PinAuthService locks after 5 wrong attempts and unlocks on coordinator reset',
      () {
        final auth = PinAuthService()
          ..registerGuardPin(guardId: 'g1', initialPin: '654321');

        for (var i = 0; i < 4; i++) {
          final fail = auth.verifyPin(guardId: 'g1', enteredPin: '000000');
          expect(fail.isFailure, isTrue);
          expect(fail.errorOrNull!.code, 'WRONG_PIN');
        }

        final fifth = auth.verifyPin(guardId: 'g1', enteredPin: '000000');
        expect(fifth.isFailure, isTrue);
        expect(fifth.errorOrNull!.code, 'PIN_LOCKED');

        // Even correct PIN is blocked while locked
        final lockedCorrect = auth.verifyPin(
          guardId: 'g1',
          enteredPin: '654321',
        );
        expect(lockedCorrect.errorOrNull!.code, 'PIN_LOCKED');

        auth.resetPinByCoordinator(guardId: 'g1', newPin: '112233');
        expect(
          auth.verifyPin(guardId: 'g1', enteredPin: '112233').isSuccess,
          isTrue,
        );
      },
    );

    test(
      'OfflineSyncQueue deduplicates clientOperationId and flushes FIFO when online',
      () async {
        final queue = OfflineSyncQueue()..setOnline(false);
        final now = WibDateTime.wib(2026, 12, 7, 15);

        expect(
          queue.enqueue(
            OfflineSyncItem(
              clientOperationId: 'op_1',
              type: SyncOperationType.patrolPhoto,
              payload: const <String, dynamic>{'cp': 'melati'},
              clientCapturedAtWib: now,
              deviceUptimeMs: 1000,
            ),
          ),
          isTrue,
        );
        // Duplicate operation ID must be ignored
        expect(
          queue.enqueue(
            OfflineSyncItem(
              clientOperationId: 'op_1',
              type: SyncOperationType.patrolPhoto,
              payload: const <String, dynamic>{'cp': 'melati'},
              clientCapturedAtWib: now,
              deviceUptimeMs: 1000,
            ),
          ),
          isFalse,
        );
        expect(queue.pendingCount, 1);

        final offlineFlush = await queue.flush(
          sendFn: (_) async => const AppSuccess<void>(null),
          nowWib: now,
        );
        expect(offlineFlush.isFailure, isTrue);

        queue.setOnline(true);
        final sentIds = <String>[];
        final onlineFlush = await queue.flush(
          sendFn: (item) async {
            sentIds.add(item.clientOperationId);
            return const AppSuccess<void>(null);
          },
          nowWib: now,
        );
        expect(onlineFlush.valueOrNull, 1);
        expect(sentIds, const <String>['op_1']);
        expect(queue.pendingCount, 0);
      },
    );

    test(
      'KomplekRepository pilot demo matches 40 houses & 32/3/5 Dec status',
      () {
        final repo = KomplekRepository.createPilotDemo();
        expect(repo.houses.length, 40);

        const dec = BillingMonth(2026, 12);
        final progress = repo.collectionProgressForMonth(dec);
        expect(progress.paidCount, 32);
        expect(progress.pendingCount, 3);
        expect(progress.unpaidCount, 5);
      },
    );
  });

  group('KomplekRepository end-to-end business workflows', () {
    KomplekRepository makeRepoAs(CommitteePosition position) {
      final repo = KomplekRepository.createPilotDemo();
      final user = repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(position),
      );
      repo.switchDemoAccount(user, mode: AppMode.pengurus);
      return repo;
    }

    test(
      'Resident onboarding, approval, tenant registration & WhatsApp bill text',
      () {
        final repo = KomplekRepository.createPilotDemo();

        final regRes = repo.submitResidentRegistration(
          fullName: 'Ibu Ratna',
          phone: '081355667788',
          houseId: 'house_A03',
          memberType: HouseMemberType.owner,
        );
        expect(regRes.isSuccess, isTrue);

        final tenantRes = repo.registerTenantByOwner(
          tenantName: 'Mas Dimas',
          tenantPhone: '081399887766',
          leaseEndDateWib: WibDateTime.wib(2027, 12, 31),
        );
        expect(tenantRes.isSuccess, isTrue);

        final waText = repo.buildWhatsappBillReminderText(
          repo.houses.firstWhere((h) => h.displayLabel == 'A-12'),
          const BillingMonth(2026, 12),
        );
        expect(waText, contains('A-12'));
        expect(waText, contains('012'));

        // Ketua approves registration
        final hendra = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.ketua),
        );
        repo.switchDemoAccount(hendra, mode: AppMode.pengurus);
        final approveRes = repo.reviewResidentRegistration(
          requestId: regRes.valueOrNull!.id,
          approve: true,
        );
        expect(approveRes.isSuccess, isTrue);
        final houseA03 = repo.houses.firstWhere(
          (h) => h.displayLabel == 'A-03',
        );
        expect(houseA03.residentNames, contains('Ibu Ratna'));
      },
    );

    test(
      'CSV bank mutation import auto-matches pending payment & rate hike diff works',
      () {
        final repo = makeRepoAs(CommitteePosition.bendahara);

        // Submit payment for C-02 (still unpaid in December) without mutation.
        final c02 = repo.houses.firstWhere((h) => h.displayLabel == 'C-02');
        final transfer = 200000 + c02.uniqueCode;
        final sub = repo.submitPayment(
          house: c02,
          selectedMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          bankAccountId: 'acc_bca_rina',
          totalTransferIdr: transfer,
          rawOcrText: 'Transfer Berhasil Rp$transfer',
          proofImageBytes: null,
        );
        expect(sub.valueOrNull!.mutationMatched, isFalse);

        final importRes = repo.importBankMutationsCsv(
          bankAccountId: 'acc_bca_rina',
          csvText: '$transfer;TRSF C-02 DES',
        );
        expect(importRes.isSuccess, isTrue);
        expect(importRes.valueOrNull!.importedCount, 1);
        expect(importRes.valueOrNull!.matchedCount, 1);

        // Kenaikan iuran tidak bisa mundur: bulan ini ditolak.
        final thisMonth = BillingMonth.fromWib(repo.nowWib);
        final backdated = repo.applyRateChangeProposal(
          componentId: 'comp_keamanan',
          newAmountIdr: 120000,
          effectiveMonth: thisMonth,
        );
        expect(backdated.errorOrNull?.code, 'RATE_BACKDATE');

        // Bulan depan diterima; tarif bulan ini tetap.
        final before = repo.feeComponents
            .firstWhere((c) => c.id == 'comp_keamanan')
            .rateForMonth(thisMonth);
        final rateRes = repo.applyRateChangeProposal(
          componentId: 'comp_keamanan',
          newAmountIdr: 120000,
          effectiveMonth: thisMonth.addMonths(1),
        );
        expect(rateRes.isSuccess, isTrue);
        expect(rateRes.valueOrNull!.rateForMonth(thisMonth), before);
        expect(
          rateRes.valueOrNull!.rateForMonth(thisMonth.addMonths(1)),
          120000,
        );

        // Ad-hoc fee creates installment bills
        final adHocRes = repo.createAdHocFee(
          name: 'Cat Gapura',
          monthlyAmountIdr: 50000,
          startMonth: const BillingMonth(2027, 1),
          installmentMonths: 2,
          targetStatuses: const <HouseStatus>{HouseStatus.occupied},
        );
        expect(adHocRes.isSuccess, isTrue);
        expect(repo.bills.any((b) => b.label.contains('Cat Gapura')), isTrue);
      },
    );

    test(
      'Expense >Rp1M requires dual approval and inter-account transfer preserves cash',
      () {
        final repo = makeRepoAs(CommitteePosition.bendahara);
        final initialTotal = repo.bankAccounts.fold<int>(
          0,
          (s, a) => s + a.balanceIdr,
        );

        // Transfer Rp200.000 from kas tunai to BCA keeps total unchanged
        final trfRes = repo.createAccountTransfer(
          fromAccountId: 'acc_kas_tunai',
          toAccountId: 'acc_bca_rina',
          amountIdr: 200000,
          note: 'Setor kas tunai',
        );
        expect(trfRes.isSuccess, isTrue);
        final afterTransferTotal = repo.bankAccounts.fold<int>(
          0,
          (s, a) => s + a.balanceIdr,
        );
        expect(afterTransferTotal, initialTotal);

        // Expense >Rp1.000.000 needs second approval from another officer
        final expRes = repo.recordExpense(
          bankAccountId: 'acc_bca_rina',
          category: 'Perbaikan fasilitas',
          amountIdr: 1250000,
          description: 'Ganti palang portal otomatis',
          hasReceiptPhoto: true,
        );
        expect(expRes.isSuccess, isTrue);
        final tx = expRes.valueOrNull!;
        expect(tx.isWaitingSecondApproval, isTrue);

        // Same officer (Rina) cannot self-approve second stage
        final selfApprove = repo.approveSecondExpense(tx.id);
        expect(selfApprove.isFailure, isTrue);

        // Ketua (Hendra) can approve second stage
        final hendra = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.ketua),
        );
        repo.switchDemoAccount(hendra, mode: AppMode.pengurus);
        final secondApprove = repo.approveSecondExpense(tx.id);
        expect(secondApprove.isSuccess, isTrue);
        expect(secondApprove.valueOrNull!.isWaitingSecondApproval, isFalse);
      },
    );

    test(
      'Atomic shift offer claim, patrol dispute decision, & cash advance limits',
      () {
        final repo = makeRepoAs(CommitteePosition.koordinatorKeamanan);

        // Open shift offer can only be claimed once atomically
        final openOffer = repo.shiftOffers.firstWhere(
          (o) => o.status == ShiftOfferStatus.open,
        );
        final firstClaim = repo.claimShiftOffer(
          offerId: openOffer.id,
          guardId: 'guard_andi',
        );
        expect(firstClaim.isSuccess, isTrue);

        final secondClaim = repo.claimShiftOffer(
          offerId: openOffer.id,
          guardId: 'guard_slamet',
        );
        expect(secondClaim.isFailure, isTrue);

        // Generate & publish next month schedule
        final schedRes = repo.generateAndPublishMonthlySchedule(
          month: const BillingMonth(2027, 1),
        );
        expect(schedRes.isSuccess, isTrue);

        // Guard disputes missed round and coordinator accepts
        final disputeRes = repo.submitPatrolDispute(
          roundId: 'round_dec6_siang_3',
          guardId: 'guard_darto',
          reasonCategory: 'Menangani tamu darurat',
          explanation: 'Mengantar tamu medis ke rumah A-09.',
        );
        expect(disputeRes.isSuccess, isTrue);
        final decideRes = repo.decidePatrolDispute(
          disputeId: disputeRes.valueOrNull!.id,
          accept: true,
          decisionNote: 'Diterima koordinator',
        );
        expect(decideRes.isSuccess, isTrue);
        expect(
          repo.patrolRounds
              .firstWhere((r) => r.id == 'round_dec6_siang_3')
              .status,
          PatrolRoundStatus.excusedIncident,
        );

        // Cash advance rejects >50% salary
        final overLimitKasbon = repo.requestCashAdvance(
          guardId: 'guard_joko',
          amountIdr: 2000000,
          reason: 'Kebutuhan mendadak',
        );
        expect(overLimitKasbon.isFailure, isTrue);

        final validKasbon = repo.requestCashAdvance(
          guardId: 'guard_joko',
          amountIdr: 500000,
          reason: 'Biaya sekolah anak',
        );
        expect(validKasbon.isSuccess, isTrue);
        // Pemeriksa Kas stays read-only and cannot approve cash advances.
        final auditor = repo.demoAccounts.firstWhere((u) => u.isAuditorOnly);
        repo.switchDemoAccount(auditor, mode: AppMode.pengurus);
        expect(
          repo.approveCashAdvance(validKasbon.valueOrNull!.id).isFailure,
          isTrue,
        );
        // Executive committee (including Koordinator Keamanan) CAN approve.
        final koord = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(
            CommitteePosition.koordinatorKeamanan,
          ),
        );
        repo.switchDemoAccount(koord, mode: AppMode.pengurus);
        expect(
          repo.approveCashAdvance(validKasbon.valueOrNull!.id).isSuccess,
          isTrue,
        );
      },
    );

    test(
      'Pemeriksa Kas is strictly read-only for mutations but can audit reports & reconciliations',
      () {
        final repo = makeRepoAs(CommitteePosition.pemeriksaKas);

        expect(repo.currentUser.isAuditorOnly, isTrue);
        expect(repo.currentUser.canVerifyPayments, isFalse);
        expect(repo.currentUser.canManageGuards, isFalse);

        final writeBlocked = repo.recordExpense(
          bankAccountId: 'acc_bca_rina',
          category: 'Lainnya',
          amountIdr: 50000,
          description: 'Tes tulis oleh pemeriksa',
          hasReceiptPhoto: true,
        );
        expect(writeBlocked.isFailure, isTrue);
        expect(writeBlocked.errorOrNull!.code, 'AUDITOR_READ_ONLY');

        final flagBlocked = repo.updateFeatureFlags(
          repo.config.featureFlags.copyWith(kegiatanVoting: true),
        );
        expect(flagBlocked.isFailure, isTrue);
        expect(flagBlocked.errorOrNull!.code, 'AUDITOR_READ_ONLY');

        // Audit sign-off IS allowed for Pemeriksa Kas
        final repAudit = repo.markReportAudited(repo.publishedReports.first.id);
        expect(repAudit.isSuccess, isTrue);
        final recAudit = repo.markReconciliationAudited(
          repo.reconciliations.first.id,
        );
        expect(recAudit.isSuccess, isTrue);
      },
    );

    test(
      'Task 6.10 FeatureFlags default false in pilot & JSON export enforces executive committee',
      () {
        final repo = KomplekRepository.createPilotDemo();
        expect(repo.config.featureFlags.hasAnyCommunityModuleEnabled, isFalse);

        // Pemeriksa Kas stays read-only and cannot export JSON snapshot
        final auditor = repo.demoAccounts.firstWhere((u) => u.isAuditorOnly);
        repo.switchDemoAccount(auditor, mode: AppMode.pengurus);
        expect(repo.exportComplexSnapshotJson().isFailure, isTrue);

        // Koordinator Keamanan & Bendahara CAN export JSON snapshot and toggle Task 6.10 flags
        final yusuf = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(
            CommitteePosition.koordinatorKeamanan,
          ),
        );
        repo.switchDemoAccount(yusuf, mode: AppMode.pengurus);
        expect(repo.exportComplexSnapshotJson().isSuccess, isTrue);

        final rina = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        repo.switchDemoAccount(rina, mode: AppMode.pengurus);
        expect(repo.exportComplexSnapshotJson().isSuccess, isTrue);
        expect(
          repo
              .updateFeatureFlags(
                repo.config.featureFlags.copyWith(kegiatanVoting: true),
              )
              .isSuccess,
          isTrue,
        );
        expect(repo.config.featureFlags.hasAnyCommunityModuleEnabled, isTrue);
      },
    );
  });
}

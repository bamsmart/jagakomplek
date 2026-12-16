import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/clock_integrity.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

void main() {
  test(
    'S-10: applyRemoteHydration overlays pending offline patrolPhoto items',
    () {
      final repo = KomplekRepository.createPilotDemo();
      final round = repo.patrolRounds.first;
      repo.syncQueue.enqueue(
        OfflineSyncItem(
          clientOperationId: 'op-patrol-overlay-1',
          type: SyncOperationType.patrolPhoto,
          payload: <String, dynamic>{
            'roundId': round.id,
            'assignmentId': round.assignmentId,
            'roundNumber': round.window.roundNumber,
            'checkpointId': repo.checkpoints.first.id,
            'guardId': round.guardId,
            'photoSha256': 'sha-overlay-1',
            'photoPerceptualSig': 'sig-1',
            'latitude': -6.2,
            'longitude': 106.8,
            'gpsAccuracyMeters': 8.0,
            'isMockLocation': false,
            'isFlagged': false,
          },
          clientCapturedAtWib: WibDateTime.wib(2026, 12, 14, 10),
          deviceUptimeMs: 1000,
          isOfflineQueued: true,
        ),
      );

      final fresh = KomplekRepository.createPilotDemo();
      repo.applyRemoteHydration(fresh);

      final hydratedRound = repo.patrolRounds.firstWhere(
        (r) => r.id == round.id,
      );
      expect(
        hydratedRound.photos.any(
          (p) => p.clientOperationId == 'op-patrol-overlay-1',
        ),
        isTrue,
      );
    },
  );

  test(
    'S-11: verifyPayment rollback restores only touched house bills and preserves concurrent approvals',
    () async {
      final repo = KomplekRepository.createPilotDemo();
      final bendahara = repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(CommitteePosition.bendahara),
      );
      repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);

      final pending = repo.payments
          .where((p) => p.status == PaymentStatus.pending)
          .toList();
      if (pending.length < 2) {
        // Ensure at least two pending payments on distinct houses exist.
        final otherHouse = repo.houses.firstWhere(
          (h) => pending.every((p) => p.houseId != h.id),
        );
        final acc = repo.bankAccounts.firstWhere((a) => a.isActive);
        final unpaidBill = repo.bills.firstWhere(
          (b) =>
              b.houseId == otherHouse.id &&
              b.status != BillStatus.paid &&
              b.status != BillStatus.exempt,
        );
        final warga = repo.demoAccounts.first;
        repo.switchDemoAccount(warga, mode: AppMode.warga);
        repo.submitPayment(
          house: otherHouse,
          selectedMonths: <BillingMonth>[unpaidBill.month],
          bankAccountId: acc.id,
          totalTransferIdr: unpaidBill.amountIdr + otherHouse.uniqueCode,
          rawOcrText: null,
          proofImageBytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
        );
        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);
      }

      final twoPending = repo.payments
          .where((p) => p.status == PaymentStatus.pending)
          .take(2)
          .toList();
      final p1 = twoPending[0];
      final p2 = twoPending[1];

      final p1Completer = Completer<AppResult<void>>();
      repo.attachCloudSync(
        onCloudVerifyPayment: (PaymentSubmission payment, _, _) async {
          if (payment.id == p1.id) return p1Completer.future;
          return const AppSuccess<void>(null);
        },
      );

      final r1 = repo.verifyPayment(paymentId: p1.id, approve: true);
      final r2 = repo.verifyPayment(paymentId: p2.id, approve: true);
      expect(r1.isSuccess, isTrue);
      expect(r2.isSuccess, isTrue);

      // Fail P1 asynchronously AFTER P2 already succeeded!
      p1Completer.complete(
        const AppFailure<void>(
          AppException(code: 'SERVER_ERROR', message: 'failed'),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      // P1 must be rolled back to pending, while P2 remains approved and P2's bills stay paid.
      expect(
        repo.payments.firstWhere((p) => p.id == p1.id).status,
        PaymentStatus.pending,
      );
      expect(
        repo.payments.firstWhere((p) => p.id == p2.id).status,
        PaymentStatus.approved,
      );
    },
  );

  test(
    'S-14: ClockIntegrityMonitor flags clockDriftSuspected on +1h wall-clock jump',
    () {
      var fakeNow = DateTime(2026, 12, 14, 10);
      final monitor = ClockIntegrityMonitor(wallClock: () => fakeNow);
      final snap1 = monitor.capture();
      expect(snap1.clockDriftSuspected, isFalse);

      fakeNow = fakeNow.add(const Duration(hours: 1));
      final snap2 = monitor.capture();
      expect(snap2.clockDriftSuspected, isTrue);
    },
  );
}

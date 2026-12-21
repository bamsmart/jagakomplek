import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_io.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/domain/engines/billing_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  group('T-06: Offline queue & photo blob cleanup + logout warning', () {
    test('InMemoryOfflinePhotoBlobStore.clear removes all blobs', () async {
      final store = InMemoryOfflinePhotoBlobStore();
      final ref = await store.writeBytes('op-1', Uint8List.fromList([1, 2, 3]));
      expect(await store.readBytes(ref), isNotNull);
      await store.clear();
      expect(await store.readBytes(ref), isNull);
    });

    testWidgets('switch_account_btn warns when syncQueue has unsynced items', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = KomplekRepository.createPilotDemo();
      repo.syncQueue.enqueue(
        OfflineSyncItem(
          clientOperationId: 'op-unsynced-1',
          type: SyncOperationType.patrolPhoto,
          payload: const <String, dynamic>{'roundId': 'r1'},
          clientCapturedAtWib: WibDateTime.wib(2026, 12, 14, 10),
          deviceUptimeMs: 100,
        ),
      );
      // No signal, so the item cannot be sent before signing out.
      repo.syncQueue.setOnline(false);
      final nav = AppNavigationController();
      await tester.pumpWidget(
        JagaKomplekApp(repository: repo, navController: nav),
      );
      await tester.pumpAndSettle();

      nav.go(AppRoute.wargaProfil);
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey<String>('switch_account_btn'));
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(find.text('Ada data belum terkirim'), findsOneWidget);
      expect(find.text('Batal'), findsOneWidget);
      expect(find.text('Tetap keluar'), findsOneWidget);

      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(repo.syncQueue.pendingCount, 1);
      expect(nav.currentRoute, AppRoute.wargaProfil);
    });
  });

  group('T-07: Photo blob protection & PHOTO_MISSING permanent error', () {
    test('PHOTO_MISSING is quarantined as a permanent error', () async {
      expect(
        OfflineSyncQueue.isPermanentError(
          const AppException(code: 'PHOTO_MISSING', message: 'missing'),
        ),
        isTrue,
      );

      final queue = OfflineSyncQueue();
      queue.setOnline(true);
      queue.enqueue(
        OfflineSyncItem(
          clientOperationId: 'op-missing-photo',
          type: SyncOperationType.patrolPhoto,
          payload: const <String, dynamic>{'photoBlobRef': 'opblob://missing'},
          clientCapturedAtWib: WibDateTime.wib(2026, 12, 14, 10),
          deviceUptimeMs: 100,
        ),
      );

      final res = await queue.flush(
        sendFn: (_) async => const AppFailure<void>(
          AppException(code: 'PHOTO_MISSING', message: 'missing'),
        ),
        nowWib: WibDateTime.wib(2026, 12, 14, 10),
      );

      expect(res.isSuccess, isTrue);
      expect(queue.pendingCount, 0);
      expect(queue.deadLetterCount, 1);
      expect(queue.failedItems.single.lastErrorCode, 'PHOTO_MISSING');
    });

    test(
      'FileOfflinePhotoBlobStore protects queued operation blobs during pruning',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('jk_blob_test_');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final protected = <String>{'op-queued'};
        final store = FileOfflinePhotoBlobStore(
          baseDirectory: tempDir,
          maxStoredFiles: 2,
          protectedOperationIds: () => protected,
        );

        await store.writeBytes('op-queued', Uint8List.fromList([10, 20, 30]));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await store.writeBytes('op-old', Uint8List.fromList([40, 50]));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        // Writing a 3rd file triggers _pruneIfOverCap (maxStoredFiles=2).
        // Even though 'op-queued' is oldest, it is protected, so 'op-old' is evicted.
        await store.writeBytes('op-new', Uint8List.fromList([60, 70]));

        expect(
          await store.readBytes(
            OfflinePhotoBlobStore.referenceForOperation('op-queued'),
          ),
          isNotNull,
        );
        expect(
          await store.readBytes(
            OfflinePhotoBlobStore.referenceForOperation('op-new'),
          ),
          isNotNull,
        );
        expect(
          await store.readBytes(
            OfflinePhotoBlobStore.referenceForOperation('op-old'),
          ),
          isNull,
        );

        await store.clear();
        expect(
          await store.readBytes(
            OfflinePhotoBlobStore.referenceForOperation('op-queued'),
          ),
          isNull,
        );
      },
    );
  });

  test(
    'T-15: BillingEngine.generateRateHikeDiffBills supports successive rate hikes',
    () {
      const engine = BillingEngine();
      const house = House(
        id: 'h-1',
        complexId: 'cx-1',
        block: 'A',
        gang: '1',
        number: '1',
        uniqueCode: 123,
        status: HouseStatus.occupied,
      );
      const month = BillingMonth(2026, 6);
      const paidBill = BillItem(
        id: 'b-1',
        complexId: 'cx-1',
        houseId: 'h-1',
        month: month,
        componentId: 'comp-sec',
        label: 'Keamanan Jun 2026',
        amountIdr: 100000,
        status: BillStatus.paid,
      );

      const compHike1 = FeeComponent(
        id: 'comp-sec',
        complexId: 'cx-1',
        name: 'Keamanan',
        isRoutine: true,
        isSecurityComponent: true,
        billableStatuses: <HouseStatus>{HouseStatus.occupied},
        rates: <FeeRate>[
          FeeRate(
            id: 'r1',
            componentId: 'comp-sec',
            amountIdr: 100000,
            effectiveMonth: BillingMonth(2026, 1),
          ),
          FeeRate(
            id: 'r2',
            componentId: 'comp-sec',
            amountIdr: 120000,
            effectiveMonth: month,
          ),
        ],
      );

      final afterHike1 = engine.generateRateHikeDiffBills(
        house: house,
        component: compHike1,
        effectiveMonth: month,
        newRateIdr: 120000,
        currentYear: 2026,
        existingBills: const <BillItem>[paidBill],
      );
      expect(afterHike1.where((b) => b.isRateHikeDiff).length, 1);
      expect(afterHike1.last.amountIdr, 20000);

      const compHike2 = FeeComponent(
        id: 'comp-sec',
        complexId: 'cx-1',
        name: 'Keamanan',
        isRoutine: true,
        isSecurityComponent: true,
        billableStatuses: <HouseStatus>{HouseStatus.occupied},
        rates: <FeeRate>[
          FeeRate(
            id: 'r1',
            componentId: 'comp-sec',
            amountIdr: 100000,
            effectiveMonth: BillingMonth(2026, 1),
          ),
          FeeRate(
            id: 'r2',
            componentId: 'comp-sec',
            amountIdr: 150000,
            effectiveMonth: month,
          ),
        ],
      );

      final afterHike2 = engine.generateRateHikeDiffBills(
        house: house,
        component: compHike2,
        effectiveMonth: month,
        newRateIdr: 150000,
        currentYear: 2026,
        existingBills: afterHike1,
      );
      final diffs = afterHike2.where((b) => b.isRateHikeDiff).toList();
      expect(diffs.length, 2);
      expect(diffs.map((d) => d.amountIdr), <int>[20000, 30000]);
    },
  );

  test(
    'T-17: evaluateProofAndMutationMatch enforces date window and unmatched status',
    () {
      const engine = BillingEngine();
      final submittedAt = WibDateTime.wib(2026, 12, 14, 12);
      final candidate = PaymentSubmission(
        id: 'pay-1',
        complexId: 'cx-1',
        houseId: 'h-1',
        houseLabel: 'Blok A1',
        submittedByUserId: 'u-1',
        submittedByName: 'Budi',
        months: const <BillingMonth>[BillingMonth(2026, 12)],
        baseAmountIdr: 150000,
        uniqueCodeIdr: 123,
        totalTransferIdr: 150123,
        bankAccountId: 'bank-1',
        submittedAtWib: submittedAt,
      );

      final staleMutation = BankMutationEntry(
        id: 'mut-stale',
        bankAccountId: 'bank-1',
        amountIdr: 150123,
        mutationDateWib: submittedAt.subtract(const Duration(days: 10)),
        description: 'TRSF LAMA',
      );
      final usedMutation = BankMutationEntry(
        id: 'mut-used',
        bankAccountId: 'bank-1',
        amountIdr: 150123,
        mutationDateWib: submittedAt,
        description: 'TRSF SUDAH DIPAKAI',
        matchedPaymentId: 'pay-prev',
      );

      final rejected = engine.evaluateProofAndMutationMatch(
        candidate: candidate,
        historicalSubmissions: const <PaymentSubmission>[],
        bankMutations: <BankMutationEntry>[staleMutation, usedMutation],
      );
      expect(rejected.mutationMatched, isFalse);

      final validMutation = BankMutationEntry(
        id: 'mut-ok',
        bankAccountId: 'bank-1',
        amountIdr: 150123,
        mutationDateWib: submittedAt.subtract(const Duration(hours: 2)),
        description: 'TRSF BUDI',
      );
      final matched = engine.evaluateProofAndMutationMatch(
        candidate: candidate,
        historicalSubmissions: const <PaymentSubmission>[],
        bankMutations: <BankMutationEntry>[
          staleMutation,
          usedMutation,
          validMutation,
        ],
      );
      expect(matched.mutationMatched, isTrue);
    },
  );
}

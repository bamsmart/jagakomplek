import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  group('Current guard card when no guard is logged in', () {
    testWidgets(
      'shows bright red Pos kosong and Tidak ada orang di pos until a guard checks in',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = KomplekRepository.createPilotDemo();
        // End the demo active shift so no guard is currently logged in.
        final activeGuard = repo.guards.firstWhere(
          (g) => g.fullName == repo.currentGuardDisplayState().guardName,
        );
        expect(repo.endGuardShift(activeGuard.id).isSuccess, isTrue);

        await tester.pumpWidget(
          JagaKomplekApp(
            repository: repo,
            navController: AppNavigationController(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Aktif di pos'), findsNothing);
        expect(find.text('Pos kosong'), findsOneWidget);
        expect(find.text('Tidak ada orang di pos'), findsOneWidget);
        expect(find.text('Belum ada satpam bertugas'), findsOneWidget);

        final dot = tester.widget<Container>(
          find.byKey(const ValueKey<String>('current_guard_status_dot')),
        );
        final dotDecoration = dot.decoration! as BoxDecoration;
        expect(dotDecoration.color, const Color(0xFFFF1744));

        final pill = tester.widget<Container>(
          find.byKey(const ValueKey<String>('current_guard_empty_pill')),
        );
        final pillDecoration = pill.decoration! as BoxDecoration;
        expect(pillDecoration.color, const Color(0xFFD90429));
      },
    );
  });

  group('Failed offline queue banner retry and detail sheet', () {
    testWidgets(
      'Coba Ulang flushes failed items even if isOnline was false and reports success',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = KomplekRepository.createPilotDemo();
        var shouldFail = true;
        repo.attachCloudSync(
          cloudOfflineFlusher: (item) async {
            if (shouldFail) {
              return const AppFailure<void>(
                AppException(
                  code: 'DUPLICATE_PATROL_PHOTO',
                  message: 'Foto yang sama sudah dikirim pada ronde ini.',
                ),
              );
            }
            return const AppSuccess<void>(null);
          },
        );

        repo.syncQueue.enqueue(
          OfflineSyncItem(
            clientOperationId: 'op_fail_1',
            type: SyncOperationType.patrolPhoto,
            payload: const <String, dynamic>{},
            clientCapturedAtWib: repo.nowWib,
            deviceUptimeMs: 1000,
            isOfflineQueued: true,
          ),
        );
        await repo.flushOfflineSync();
        expect(repo.syncQueue.failedItems.length, 1);

        // Simulate stale offline flag before user taps Coba Ulang.
        repo.syncQueue.setOnline(false);

        await tester.pumpWidget(
          JagaKomplekApp(
            repository: repo,
            navController: AppNavigationController(),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('cloud_resilience_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('gagal permanen'), findsOneWidget);

        // First retry: still fails permanently -> shows failure reason & Detail action.
        await tester.tap(
          find.byKey(const ValueKey<String>('cloud_resilience_retry_btn')),
        );
        await tester.pumpAndSettle();

        expect(repo.syncQueue.failedItems.length, 1);
        expect(
          find.textContaining('Foto yang sama sudah dikirim pada ronde ini.'),
          findsOneWidget,
        );
        expect(find.text('Detail'), findsOneWidget);

        // Open detail sheet and verify item can be retried to success.
        await tester.tap(find.text('Detail'));
        await tester.pumpAndSettle();
        expect(find.text('Kiriman offline gagal (1)'), findsOneWidget);

        shouldFail = false;
        await tester.tap(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Coba Ulang'),
          ),
        );
        await tester.pumpAndSettle();

        expect(repo.syncQueue.failedItems, isEmpty);
        expect(
          find.byKey(const ValueKey<String>('cloud_resilience_banner')),
          findsNothing,
        );
        expect(
          find.text('1 kiriman offline berhasil dikirim.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('Detail sheet allows discarding permanently failed items', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = KomplekRepository.createPilotDemo();
      repo.attachCloudSync(
        cloudOfflineFlusher: (_) async => const AppFailure<void>(
          AppException(
            code: 'ROUND_NOT_FOUND',
            message: 'Ronde patroli tidak ditemukan di server.',
          ),
        ),
      );
      repo.syncQueue.enqueue(
        OfflineSyncItem(
          clientOperationId: 'op_discard_1',
          type: SyncOperationType.patrolPhoto,
          payload: const <String, dynamic>{},
          clientCapturedAtWib: repo.nowWib,
          deviceUptimeMs: 1000,
          isOfflineQueued: true,
        ),
      );
      await repo.flushOfflineSync();

      await tester.pumpWidget(
        JagaKomplekApp(
          repository: repo,
          navController: AppNavigationController(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('1 kiriman offline gagal'));
      await tester.pumpAndSettle();
      expect(find.text('Kiriman offline gagal (1)'), findsOneWidget);

      await tester.tap(find.text('Hapus Semua'));
      await tester.pumpAndSettle();

      expect(repo.syncQueue.failedItems, isEmpty);
      expect(
        find.byKey(const ValueKey<String>('cloud_resilience_banner')),
        findsNothing,
      );
    });
  });
}

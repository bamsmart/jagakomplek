import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  group('Current guard card when no guard is logged in', () {
    testWidgets(
      'says once, in red, that no guard is on duty until one checks in',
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
        expect(find.text('Belum ada satpam bertugas'), findsOneWidget);
        expect(find.textContaining('Pos kosong'), findsNothing);
        expect(find.text('Tidak ada orang di pos'), findsNothing);

        // The button names whom it calls: not the missing guard beside it.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('guard_call_btn')),
            matching: find.text('Telepon koordinator keamanan'),
          ),
          findsOneWidget,
        );
        final card = tester.widget<AppSurfaceCard>(
          find
              .ancestor(
                of: find.byKey(
                  const ValueKey<String>('current_guard_portrait'),
                ),
                matching: find.byType(AppSurfaceCard),
              )
              .first,
        );
        expect(card.backgroundColor, AppColors.dangerSurface);
        expect(card.borderColor, AppColors.dangerBorder);
      },
    );

    testWidgets('the call button opens the phone app with the number', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 1500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const channel = MethodChannel('com.yubana.jagakomplek/media_ocr');
      final messenger = tester.binding.defaultBinaryMessenger;
      final dialled = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'openDialer') {
          dialled.add((call.arguments as Map<Object?, Object?>)['phone']);
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final repo = KomplekRepository.createPilotDemo();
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

      await tester.tap(find.byKey(const ValueKey<String>('guard_call_btn')));
      await tester.pumpAndSettle();
      expect(dialled, <String>[repo.currentGuardDisplayState().phoneToCall]);
      expect(find.byType(SnackBar), findsNothing);
    });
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

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Antrean offline: data tidak hilang saat keluar, tidak terkirim atas nama
/// akun lain, dan item milik akun/komplek lain tidak membuat indikator
/// "menunggu kirim" macet.
void main() {
  final capturedAt = WibDateTime.wib(2026, 12, 20, 22);

  OfflineSyncItem item(String id, {Map<String, dynamic>? payload}) =>
      OfflineSyncItem(
        clientOperationId: id,
        type: SyncOperationType.patrolPhoto,
        payload: payload ?? <String, dynamic>{'roundId': 'r1'},
        clientCapturedAtWib: capturedAt,
        deviceUptimeMs: 1,
      );

  Future<List<String>> flushIds(OfflineSyncQueue queue) async {
    final sent = <String>[];
    await queue.flush(
      sendFn: (i) async {
        sent.add(i.clientOperationId);
        return const AppSuccess<void>(null);
      },
      nowWib: capturedAt,
    );
    return sent;
  }

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Temuan 1: keluar akun tidak menghapus data yang belum terkirim', () {
    test('item tetap disimpan dan terkirim saat akun yang sama masuk lagi, '
        'tidak terlihat oleh akun lain', () async {
      final queue = OfflineSyncQueue()..setOnline(true);
      queue.setActiveScope(complexId: 'cx-a', authUid: 'satpam-1');
      queue.enqueue(item('op-foto'));

      final dropped = await queue.releaseForSignOut(now: capturedAt);
      expect(dropped, isEmpty);

      // Satpam lain masuk di HP yang sama.
      queue.setActiveScope(complexId: 'cx-a', authUid: 'satpam-2');
      expect(queue.pendingCount, 0);
      expect(queue.pendingItems, isEmpty);
      expect(queue.heldForOtherScopeCount, 1);
      expect(await flushIds(queue), isEmpty);

      // Satpam pertama masuk lagi: fotonya terkirim.
      await queue.releaseForSignOut(now: capturedAt);
      queue.setActiveScope(complexId: 'cx-a', authUid: 'satpam-1');
      expect(queue.pendingCount, 1);
      expect(await flushIds(queue), <String>['op-foto']);
      expect(queue.pendingCount, 0);
    });

    test('item yang disimpan juga bertahan setelah aplikasi ditutup', () async {
      const storage = SharedPrefsOfflineQueueStorage();
      final before = OfflineSyncQueue(storage: storage)..setOnline(true);
      before.setActiveScope(complexId: 'cx-a', authUid: 'satpam-1');
      before.enqueue(item('op-foto'));
      await before.releaseForSignOut(now: capturedAt);

      final after = OfflineSyncQueue(storage: storage)..setOnline(true);
      await after.restore();
      after.setActiveScope(complexId: 'cx-a', authUid: 'satpam-1');
      expect(await flushIds(after), <String>['op-foto']);
    });

    test('antrean baru dengan penyimpanan yang sama tidak menimpa item '
        'yang disimpan', () async {
      const storage = SharedPrefsOfflineQueueStorage();
      final before = OfflineSyncQueue(storage: storage)..setOnline(false);
      before.setActiveScope(complexId: 'cx-a', authUid: 'satpam-1');
      before.enqueue(item('op-foto'));
      await before.releaseForSignOut(now: capturedAt);

      // e.g. a repository built for a new complex, never restored.
      final fresh = OfflineSyncQueue(storage: storage)..setOnline(false);
      fresh.setActiveScope(complexId: 'cx-b', authUid: 'pengurus-1');
      fresh.enqueue(item('op-lain'));
      await fresh.pendingWrites;

      final later = OfflineSyncQueue(storage: storage)..setOnline(true);
      await later.restore();
      later.setActiveScope(complexId: 'cx-a', authUid: 'satpam-1');
      expect(await flushIds(later), <String>['op-foto']);
    });

    test('item tanpa pemilik dan item lebih dari 30 hari dibuang', () async {
      final queue = OfflineSyncQueue()..setOnline(false);
      queue.enqueue(item('op-tanpa-cap'));
      queue.setActiveScope(complexId: 'cx-a', authUid: 'satpam-1');
      queue.enqueue(item('op-baru'));

      final dropped = await queue.releaseForSignOut(
        now: capturedAt.add(const Duration(days: 31)),
      );
      // op-tanpa-cap diklaim satpam-1, jadi keduanya milik satpam-1 tetapi
      // sudah lewat 30 hari.
      expect(dropped.map((e) => e.clientOperationId).toSet(), <String>{
        'op-tanpa-cap',
        'op-baru',
      });
      expect(queue.heldForOtherScopeCount, 0);
    });

    test('foto milik item yang disimpan tidak ikut terhapus', () async {
      final store = InMemoryOfflinePhotoBlobStore();
      await store.writeBytes('op-simpan', Uint8List.fromList(<int>[1]));
      await store.writeBytes('op-yatim', Uint8List.fromList(<int>[2]));
      await store.clearExcept(<String>{
        OfflinePhotoBlobStore.referenceForOperation('op-simpan'),
      });
      expect(
        await store.readBytes(
          OfflinePhotoBlobStore.referenceForOperation('op-simpan'),
        ),
        isNotNull,
      );
      expect(
        await store.readBytes(
          OfflinePhotoBlobStore.referenceForOperation('op-yatim'),
        ),
        isNull,
      );
    });

    test('AppSession.signOutCloud menyimpan antrean dan fotonya; hapus akun '
        'menghapus semuanya', () async {
      final store = InMemoryOfflinePhotoBlobStore();
      final repo = SupabaseSnapshotHydrator.createAwaitingAuthRepository();
      final session = AppSession(repo, photoBlobStoreOverride: store);
      final ref = OfflinePhotoBlobStore.referenceForOperation('op-foto');
      await store.writeBytes('op-foto', Uint8List.fromList(<int>[9]));
      repo.syncQueue
        ..setOnline(false)
        ..setActiveScope(complexId: 'cx-a', authUid: 'satpam-1')
        ..enqueue(
          item('op-foto', payload: <String, dynamic>{'photoBlobRef': ref}),
        );

      await session.signOutCloud();
      // The login screen's repository keeps the same queue, so the items are
      // still there for the next sign-in of satpam-1.
      expect(identical(session.repository.syncQueue, repo.syncQueue), isTrue);
      expect(repo.syncQueue.pendingCount, 0);
      expect(repo.syncQueue.heldForOtherScopeCount, 1);
      expect(await store.readBytes(ref), isNotNull);

      await session.signOutCloud(keepUnsentOfflineData: false);
      expect(repo.syncQueue.heldForOtherScopeCount, 0);
      expect(repo.syncQueue.pendingCount, 0);
      expect(await store.readBytes(ref), isNull);
    });
  });

  group('Temuan 2: item tanpa cap tidak terkirim atas nama akun lain', () {
    test('item yang masuk sebelum setActiveScope diklaim akun pertama, lalu '
        'tidak bisa dikirim akun berikutnya', () async {
      final queue = OfflineSyncQueue()..setOnline(true);
      queue.enqueue(item('op-awal'));
      queue.setActiveScope(complexId: 'cx-a', authUid: 'warga-1');
      expect(queue.pendingItems.single.authUid, 'warga-1');
      expect(queue.pendingItems.single.complexId, 'cx-a');

      // Akun lain di komplek lain tidak bisa mengirimnya.
      queue.setActiveScope(complexId: 'cx-b', authUid: 'warga-9');
      expect(await flushIds(queue), isEmpty);
    });

    test('keluar sebelum ada akun aktif membuang item tanpa pemilik', () async {
      final queue = OfflineSyncQueue()..setOnline(true);
      queue.enqueue(item('op-yatim'));
      final dropped = await queue.releaseForSignOut(now: capturedAt);
      expect(dropped.single.clientOperationId, 'op-yatim');
      queue.setActiveScope(complexId: 'cx-b', authUid: 'warga-9');
      expect(await flushIds(queue), isEmpty);
    });

    test('item lama tanpa cap dari penyimpanan hanya diklaim akun pertama '
        'yang aktif', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'jk_offline_queue_v1':
            '{"items":[{"id":"op-lama","type":"patrolPhoto","payload":{},'
            '"capturedAt":"2026-12-20T22:00:00.000","uptimeMs":1}],'
            '"receipts":[]}',
      });
      final queue = OfflineSyncQueue(
        storage: const SharedPrefsOfflineQueueStorage(),
      )..setOnline(true);
      await queue.restore();
      queue.setActiveScope(complexId: 'cx-a', authUid: 'warga-1');
      expect(queue.pendingItems.single.authUid, 'warga-1');
      await queue.releaseForSignOut(now: capturedAt);
      queue.setActiveScope(complexId: 'cx-a', authUid: 'warga-2');
      expect(await flushIds(queue), isEmpty);
    });
  });

  group('Temuan 3: item akun/komplek lain tidak membuat antrean macet', () {
    test(
      'pendingCount, gagal, dan jeda coba ulang hanya melihat akun aktif',
      () async {
        final queue = OfflineSyncQueue(maxRetries: 1)..setOnline(true);
        queue.setActiveScope(complexId: 'cx-a', authUid: 'u1');
        queue.enqueue(item('op-a'));
        // op-a gagal sekali di komplek A (bukan masalah jaringan).
        await queue.flush(
          sendFn: (_) async => const AppFailure<void>(
            AppException(code: 'SERVER_ERROR', message: 'x'),
          ),
          nowWib: capturedAt,
        );
        expect(queue.deadLetterCount, 1);

        queue.setActiveScope(complexId: 'cx-b', authUid: 'u1');
        expect(queue.pendingCount, 0);
        expect(queue.deadLetterCount, 0);
        expect(queue.failedItems, isEmpty);
        expect(queue.retryFailedItems(), 0);
        expect(queue.discardAllFailedItems(), isEmpty);
        expect(queue.nextBackoffDelay, const Duration(seconds: 2));

        queue.setActiveScope(complexId: 'cx-a', authUid: 'u1');
        expect(queue.deadLetterCount, 1);
        expect(queue.retryFailedItems(), 1);
        expect(await flushIds(queue), <String>['op-a']);
      },
    );
  });
}

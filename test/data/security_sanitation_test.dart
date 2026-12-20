import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/data/services/client_error_reporter.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_io.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';

class _InMemoryQueueStorage implements OfflineQueueStorage {
  OfflineQueueSnapshot saved = const OfflineQueueSnapshot(
    items: <OfflineSyncItem>[],
    receipts: <String>[],
  );

  @override
  Future<OfflineQueueSnapshot> load() async => saved;

  @override
  Future<void> save(OfflineQueueSnapshot snapshot) async {
    saved = snapshot;
  }
}

void main() {
  group('Code Sanitation & Security Regressions', () {
    test(
      'ClientErrorReporter.redactSensitive masks tokens, keys, email, and phone',
      () {
        final sampleJwt = '${'ey'}J${'a' * 10}.${'b' * 10}.sig';
        final sampleKey = 'AI${'za'}${'x' * 24}';
        final raw =
            'Auth failed Bearer abc.def.ghi token=$sampleJwt '
            'key=$sampleKey user=warga@example.com hp=081234567890';
        final cleaned = ClientErrorReporter.redactSensitive(raw);

        expect(cleaned, isNot(contains('abc.def.ghi')));
        expect(cleaned, isNot(contains(sampleJwt)));
        expect(cleaned, isNot(contains(sampleKey)));
        expect(cleaned, isNot(contains('warga@example.com')));
        expect(cleaned, isNot(contains('081234567890')));
        expect(cleaned, contains('Bearer [REDACTED]'));
        expect(cleaned, contains('[JWT_REDACTED]'));
        expect(cleaned, contains('[API_KEY_REDACTED]'));
        expect(cleaned, contains('[EMAIL_REDACTED]'));
        expect(cleaned, contains('[PHONE_REDACTED]'));
      },
    );

    test(
      'SensitiveRedactor strips Supabase keys, URL credentials, and log breaks',
      () {
        final sbKey = 'sb_${'secret'}_${'a' * 12}';
        final raw =
            'https://admin:pw123@db.example.co/x\n'
            'apikey=$sbKey password=rahasiaku\u0000';
        final cleaned = SensitiveRedactor.redact(raw, singleLine: true);

        expect(cleaned, isNot(contains('pw123')));
        expect(cleaned, isNot(contains(sbKey)));
        expect(cleaned, isNot(contains('rahasiaku')));
        expect(cleaned, isNot(contains('\n')));
        expect(cleaned, isNot(contains('\u0000')));
        expect(cleaned, contains('https://[CREDENTIALS]@db.example.co/x'));
        expect(cleaned, contains('apikey=[KEY_REDACTED]'));
        expect(cleaned, contains('password=[REDACTED]'));
      },
    );

    test(
      'SupabaseStorageService.buildScopedPath sanitizes complexId, owner, and name',
      () {
        final path = SupabaseStorageService.buildScopedPath(
          complexId: '../evil-complex',
          ownerUserId: '../../u1',
          timestampUtc: DateTime.utc(2026, 12, 13),
          objectName: '../photo?.jpg',
        );

        expect(path, isNot(contains('..')));
        expect(path, isNot(contains('?')));
        expect(path.endsWith('/2026/12/__photo_.jpg'), isTrue);
      },
    );

    test(
      'FileOfflinePhotoBlobStore blocks path traversal outside its directory',
      () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'jk_sanitation_',
        );
        addTearDown(() async {
          if (await tempRoot.exists()) {
            await tempRoot.delete(recursive: true);
          }
        });

        final storeDir = Directory('${tempRoot.path}/blobs');
        final outsideFile = File('${tempRoot.path}/secret.txt')
          ..writeAsStringSync('top-secret');

        final store = FileOfflinePhotoBlobStore(baseDirectory: storeDir);

        // Reading or deleting an outside path must be ignored.
        expect(await store.readBytes(outsideFile.path), isNull);
        expect(await store.readBytes('${storeDir.path}/../secret.txt'), isNull);
        await store.delete(outsideFile.path);
        expect(await outsideFile.exists(), isTrue);

        // Legitimate opblob:// round-trip still works.
        await store.writeBytes('op-1', Uint8List.fromList(<int>[1, 2, 3, 4]));
        final readBack = await store.readBytes('opblob://op-1');
        expect(readBack, <int>[1, 2, 3, 4]);
      },
    );

    test(
      'OfflineSyncQueue.clear empties both memory and persisted storage',
      () async {
        final storage = _InMemoryQueueStorage();
        final queue = OfflineSyncQueue(storage: storage);
        queue.enqueue(
          OfflineSyncItem(
            clientOperationId: 'op-clear-1',
            type: SyncOperationType.patrolPhoto,
            payload: const <String, dynamic>{'roundId': 'r1'},
            clientCapturedAtWib: DateTime.utc(2026, 12, 13),
            deviceUptimeMs: 0,
          ),
        );
        expect(queue.pendingCount, 1);

        await queue.clear();
        expect(queue.pendingCount, 0);
        expect(storage.saved.items, isEmpty);
      },
    );

    test(
      'OfflineSyncQueue.restore aborts if clear() runs while storage load is pending',
      () async {
        final completer = Completer<OfflineQueueSnapshot>();
        final delayedStorage = _DelayedQueueStorage(completer.future);
        final queue = OfflineSyncQueue(storage: delayedStorage);

        final restoreFuture = queue.restore();
        await queue.clear();
        completer.complete(
          OfflineQueueSnapshot(
            items: <OfflineSyncItem>[
              OfflineSyncItem(
                clientOperationId: 'stale-op-1',
                type: SyncOperationType.patrolPhoto,
                payload: const <String, dynamic>{'roundId': 'r1'},
                clientCapturedAtWib: DateTime.utc(2026, 12, 13),
                deviceUptimeMs: 0,
              ),
            ],
            receipts: const <String>[],
          ),
        );

        final restoredCount = await restoreFuture;
        expect(restoredCount, 0);
        expect(queue.pendingCount, 0);
      },
    );

    test(
      'SupabaseStorageService.isInvalidStoragePath rejects traversal, queries, and control chars',
      () {
        expect(SupabaseStorageService.isInvalidStoragePath(''), isTrue);
        expect(
          SupabaseStorageService.isInvalidStoragePath('c1/2026/12/../secret'),
          isTrue,
        );
        expect(
          SupabaseStorageService.isInvalidStoragePath('c1/2026/12/%2E%2e/a'),
          isTrue,
        );
        expect(
          SupabaseStorageService.isInvalidStoragePath('c1\\2026\\a.jpg'),
          isTrue,
        );
        expect(
          SupabaseStorageService.isInvalidStoragePath('c1/2026/a.jpg?x=1'),
          isTrue,
        );
        expect(
          SupabaseStorageService.isInvalidStoragePath('c1/2026/a.jpg#frag'),
          isTrue,
        );
        expect(
          SupabaseStorageService.isInvalidStoragePath('c1/2026/a\u0000.jpg'),
          isTrue,
        );
        expect(
          SupabaseStorageService.isInvalidStoragePath('https://evil/a.jpg'),
          isTrue,
        );
        expect(
          SupabaseStorageService.isInvalidStoragePath('c1/u1/2026/12/a.jpg'),
          isFalse,
        );
      },
    );
  });
}

class _DelayedQueueStorage implements OfflineQueueStorage {
  const _DelayedQueueStorage(this._future);

  final Future<OfflineQueueSnapshot> _future;

  @override
  Future<OfflineQueueSnapshot> load() => _future;

  @override
  Future<void> save(OfflineQueueSnapshot snapshot) async {}
}

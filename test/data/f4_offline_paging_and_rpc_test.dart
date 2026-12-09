import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';

class _StubRpcTransport implements SupabaseRpcTransport {
  final Map<String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>
  handlers =
      <String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) => handlers[functionName]!(params);

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

void main() {
  group('F4.9 OfflineSyncQueue backoff & photo blob store', () {
    test(
      'backoffDelayForRetry meningkat eksponensial dan dibatasi 5 menit',
      () {
        expect(
          OfflineSyncQueue.backoffDelayForRetry(0),
          const Duration(seconds: 2),
        );
        expect(
          OfflineSyncQueue.backoffDelayForRetry(1),
          const Duration(seconds: 4),
        );
        expect(
          OfflineSyncQueue.backoffDelayForRetry(3),
          const Duration(seconds: 16),
        );
        expect(
          OfflineSyncQueue.backoffDelayForRetry(20),
          const Duration(seconds: 300),
        );
      },
    );

    test(
      'OfflineSyncItem menyimpan flag isOfflineQueued & tipe paymentProof',
      () {
        final original = OfflineSyncItem(
          clientOperationId: 'op-pay-1',
          type: SyncOperationType.paymentProof,
          payload: const <String, dynamic>{'houseId': 'house_A01'},
          clientCapturedAtWib: DateTime.utc(2026, 12, 9, 5),
          deviceUptimeMs: 12345,
          isOfflineQueued: true,
        );
        final restored = OfflineSyncItem.fromJson(original.toJson());
        expect(restored, isNotNull);
        expect(restored!.type, SyncOperationType.paymentProof);
        expect(restored.isOfflineQueued, isTrue);
        expect(restored.incrementRetry().isOfflineQueued, isTrue);
      },
    );

    test(
      'InMemoryOfflinePhotoBlobStore menulis, membaca, dan menghapus bytes',
      () async {
        final store = InMemoryOfflinePhotoBlobStore();
        final bytes = Uint8List.fromList(<int>[1, 2, 3, 4]);
        final ref = await store.writeBytes('op-1', bytes);
        expect(await store.readBytes(ref), bytes);
        await store.delete(ref);
        expect(await store.readBytes(ref), isNull);
      },
    );
  });

  group('F4.4 / F4.5 / F4.10 Idempotent RPCs & PagedResult', () {
    test(
      'submitPatrolPhotoIdempotent & verifyPaymentIdempotent parsing aman',
      () async {
        final stub = _StubRpcTransport();
        stub.handlers['submit_patrol_photo_idempotent'] = (_) async =>
            <String, dynamic>{
              'photo_id': 'photo-1',
              'server_received_at': '2026-12-09T00:10:00Z',
              'is_flagged': false,
            };
        stub.handlers['verify_payment_idempotent'] = (_) async =>
            <String, dynamic>{
              'success': true,
              'message': 'Pembayaran terverifikasi',
            };

        final gateway = SupabaseRpcGateway(stub);
        final photoRes = await gateway.submitPatrolPhotoIdempotent(
          clientOperationId: '11111111-1111-1111-1111-111111111111',
          roundId: '22222222-2222-2222-2222-222222222222',
          checkpointId: '33333333-3333-3333-3333-333333333333',
          guardId: '44444444-4444-4444-4444-444444444444',
          photoUrl: 'c/2026/12/a.jpg',
          photoSha256: 'abc',
          photoDhash: 'def',
          latitude: -6.2,
          longitude: 106.8,
          gpsAccuracyMeters: 8,
          isMockLocation: false,
          deviceUptimeMs: 90000,
          clientCapturedAtUtc: DateTime.utc(2026, 12, 9),
          isOfflineQueued: true,
        );
        expect(photoRes.isSuccess, isTrue);
        expect(photoRes.valueOrNull!.photoId, 'photo-1');
        expect(photoRes.valueOrNull!.isFlagged, isFalse);

        final payRes = await gateway.verifyPaymentIdempotent(
          paymentId: '55555555-5555-5555-5555-555555555555',
          approve: true,
        );
        expect(payRes.isSuccess, isTrue);
        expect(payRes.valueOrNull!.success, isTrue);
      },
    );

    test('PagedResult membawa metadata halaman & hasMore', () {
      const page = PagedResult<String>(
        items: <String>['a', 'b'],
        page: 0,
        pageSize: 2,
        hasMore: true,
      );
      expect(page.items.length, 2);
      expect(page.hasMore, isTrue);
    });
  });
}

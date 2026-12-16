import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

void main() {
  test(
    'S-08: Network errors do not increment retryCount or trigger dead-letter',
    () async {
      final queue = OfflineSyncQueue();
      queue.enqueue(
        OfflineSyncItem(
          clientOperationId: 'op-net-1',
          type: SyncOperationType.patrolPhoto,
          payload: const <String, dynamic>{'roundId': 'r1'},
          clientCapturedAtWib: WibDateTime.wib(2026, 12, 14, 10),
          deviceUptimeMs: 100,
        ),
      );

      for (var i = 0; i < 10; i++) {
        queue.setOnline(true);
        final res = await queue.flush(
          sendFn: (_) async => const AppFailure<void>(
            AppException(code: 'NETWORK_OFFLINE', message: 'offline'),
          ),
          nowWib: WibDateTime.wib(2026, 12, 14, 10),
        );
        expect(res.isFailure, isTrue);
        expect(queue.pendingCount, 1);
        expect(queue.deadLetterCount, 0);
        expect(queue.pendingItems.single.retryCount, 0);
      }
    },
  );

  test(
    'S-09: clear() during flush completes cleanly without RangeError',
    () async {
      final queue = OfflineSyncQueue();
      queue.setOnline(true);
      queue.enqueue(
        OfflineSyncItem(
          clientOperationId: 'op-clear-1',
          type: SyncOperationType.patrolPhoto,
          payload: const <String, dynamic>{'roundId': 'r1'},
          clientCapturedAtWib: WibDateTime.wib(2026, 12, 14, 10),
          deviceUptimeMs: 100,
        ),
      );

      final res = await queue.flush(
        sendFn: (_) async {
          await queue.clear();
          return const AppSuccess<void>(null);
        },
        nowWib: WibDateTime.wib(2026, 12, 14, 10),
      );

      expect(res.isSuccess, isTrue);
      expect(queue.pendingCount, 0);
      expect(queue.isSyncing, isFalse);
    },
  );

  test(
    'S-16 & S-13: PostgrestException with NETWORK in message is not NETWORK_OFFLINE; ClientException with 409 UUID is NETWORK_OFFLINE',
    () {
      final pgMapped = SupabaseErrorMapper.map(
        const PostgrestException(message: 'NETWORK_CONFIG_INVALID'),
      );
      expect(pgMapped.code, isNot('NETWORK_OFFLINE'));

      final clientMapped = SupabaseErrorMapper.map(
        const SocketException(
          'ClientException: Connection reset, uri=https://example.supabase.co/storage/v1/object/409a-uuid',
        ),
      );
      expect(clientMapped.code, 'NETWORK_OFFLINE');
    },
  );
}

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// P1.3: queued patrol photos survive an app restart while offline.
void main() {
  OfflineSyncItem item(String id) => OfflineSyncItem(
        clientOperationId: id,
        type: SyncOperationType.patrolPhoto,
        payload: <String, dynamic>{'roundId': 'r1', 'latitude': -6.2},
        clientCapturedAtWib: WibDateTime.wib(2026, 12, 7, 15, 40),
        deviceUptimeMs: 1234,
      );

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('pending items are restored after restart, in FIFO order', () async {
    const storage = SharedPrefsOfflineQueueStorage();
    final before = OfflineSyncQueue(storage: storage)..setOnline(false);
    before.enqueue(item('op_1'));
    before.enqueue(item('op_2'));
    await before.pendingWrites;

    final after = OfflineSyncQueue(storage: storage);
    expect(await after.restore(), 2);
    expect(after.pendingItems.map((e) => e.clientOperationId), <String>[
      'op_1',
      'op_2',
    ]);
    expect(after.pendingItems.first.payload['latitude'], -6.2);
    expect(
      after.pendingItems.first.clientCapturedAtWib,
      WibDateTime.wib(2026, 12, 7, 15, 40),
    );
  });

  test('items already sent are not restored or re-queued', () async {
    const storage = SharedPrefsOfflineQueueStorage();
    final queue = OfflineSyncQueue(storage: storage);
    queue.enqueue(item('op_1'));
    await queue.flush(
      sendFn: (_) async => const AppSuccess<void>(null),
      nowWib: WibDateTime.wib(2026, 12, 7, 16),
    );
    await queue.pendingWrites;

    final restarted = OfflineSyncQueue(storage: storage);
    expect(await restarted.restore(), 0);
    expect(restarted.enqueue(item('op_1')), isFalse);
  });

  test('corrupt storage never blocks the app', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'jk_offline_queue_v1': '{not json',
    });
    final queue = OfflineSyncQueue(
      storage: const SharedPrefsOfflineQueueStorage(),
    );
    expect(await queue.restore(), 0);
  });
}

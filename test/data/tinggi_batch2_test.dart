import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/domain/engines/billing_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

void main() {
  test(
    'T-09: OfflineSyncQueue isolates queued items per complexId and authUid',
    () async {
      final queue = OfflineSyncQueue();
      queue.setOnline(true);
      queue.setActiveScope(complexId: 'cx-a', authUid: 'uid-1');
      queue.enqueue(
        OfflineSyncItem(
          clientOperationId: 'op-a',
          type: SyncOperationType.patrolPhoto,
          payload: const <String, dynamic>{'roundId': 'r1'},
          clientCapturedAtWib: WibDateTime.wib(2026, 12, 14, 10),
          deviceUptimeMs: 100,
        ),
      );

      // Switch to complex B -> item for complex A must NOT be flushed to B.
      queue.setActiveScope(complexId: 'cx-b', authUid: 'uid-1');
      final sentToB = <String>[];
      final resB = await queue.flush(
        sendFn: (item) async {
          sentToB.add(item.clientOperationId);
          return const AppSuccess<void>(null);
        },
        nowWib: WibDateTime.wib(2026, 12, 14, 10),
      );
      expect(resB.valueOrNull, 0);
      expect(sentToB, isEmpty);
      // Complex A's item is held, not shown as "menunggu kirim" in B.
      expect(queue.pendingCount, 0);
      expect(queue.heldForOtherScopeCount, 1);
      expect(queue.nextBackoffDelay, const Duration(seconds: 2));

      // Switch back to complex A -> item flushes cleanly.
      queue.setActiveScope(complexId: 'cx-a', authUid: 'uid-1');
      final sentToA = <String>[];
      final resA = await queue.flush(
        sendFn: (item) async {
          sentToA.add(item.clientOperationId);
          return const AppSuccess<void>(null);
        },
        nowWib: WibDateTime.wib(2026, 12, 14, 10),
      );
      expect(resA.valueOrNull, 1);
      expect(sentToA, <String>['op-a']);
      expect(queue.pendingCount, 0);
    },
  );

  test(
    'T-14: BackendEnvironment.assertSafeReleaseConfig rejects release demo with Supabase keys',
    () {
      const unsafe = BackendEnvironment(
        supabaseUrl: 'https://example.supabase.co',
        supabasePublishableKey: 'sb_publishable_xxx',
        demoModeFlag: true,
      );
      expect(
        () =>
            BackendEnvironment.assertSafeReleaseConfig(unsafe, isRelease: true),
        throwsStateError,
      );

      const safe = BackendEnvironment(
        supabaseUrl: 'https://example.supabase.co',
        supabasePublishableKey: 'sb_publishable_xxx',
        demoModeFlag: false,
      );
      expect(
        () => BackendEnvironment.assertSafeReleaseConfig(safe, isRelease: true),
        returnsNormally,
      );
    },
  );

  test(
    'T-16: BillingEngine recognizes exact netDue + uniqueCode even with credit balance',
    () {
      const engine = BillingEngine();
      const month = BillingMonth(2026, 12);
      const house = House(
        id: 'h1',
        complexId: 'c1',
        block: 'A',
        number: '7',
        gang: 'Gang 1',
        status: HouseStatus.occupied,
        uniqueCode: 7,
        creditBalanceIdr: 20500,
      );
      const bill = BillItem(
        id: 'b1',
        complexId: 'c1',
        houseId: 'h1',
        month: month,
        componentId: 'comp1',
        label: 'Keamanan',
        amountIdr: 150000,
      );

      final result = engine.allocateMultiMonthPayment(
        house: house,
        allBills: <BillItem>[bill],
        receivedTransferIdr: 129507,
      );

      expect(result.uniqueCodeIncomeIdr, 7);
      expect(result.remainingCreditBalanceIdr, 0);
      expect(result.paidBillIds, <String>['b1']);
    },
  );
}

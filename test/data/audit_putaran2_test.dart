import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_io.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_readiness_actions.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Audit sinkron data putaran 2 (A1–A5).
class _RecordingTransport implements SupabaseRpcTransport {
  final List<(String, Map<String, dynamic>)> calls =
      <(String, Map<String, dynamic>)>[];
  final Map<String, Map<String, dynamic>> responses =
      <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((functionName, params));
    final res = responses[functionName];
    if (res == null) throw StateError('No RPC handler for $functionName');
    return res;
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

KomplekRepository _cloudRepo() {
  final repo = KomplekRepository.createPilotDemo(
    isDemoMode: false,
    clock: () => WibDateTime.wib(2026, 12, 8, 10),
  );
  repo.switchDemoAccount(
    repo.demoAccounts.firstWhere(
      (u) => u.committeePositions.contains(CommitteePosition.ketua),
    ),
  );
  return repo;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('A1: data satpam tersimpan di server', () {
    test('nonaktifkan satpam memanggil set_guard_active dulu', () async {
      final repo = _cloudRepo();
      final transport = _RecordingTransport()
        ..responses['set_guard_active'] = <String, dynamic>{
          'released_shifts': 2,
        };
      final session = AppSession(
        repo,
        rpcGatewayOverride: SupabaseRpcGateway(transport),
      );
      final guard = repo.guards.firstWhere((g) => g.isActive);

      final res = await setGuardActiveEverywhere(
        repository: repo,
        session: session,
        guardId: guard.id,
        active: false,
      );

      expect(res.valueOrNull, 2);
      final call = transport.calls.firstWhere(
        (c) => c.$1 == 'set_guard_active',
      );
      expect(call.$2['p_guard_id'], guard.id);
      expect(call.$2['p_active'], isFalse);
    });

    test('server menolak: data di HP tidak berubah', () async {
      final repo = _cloudRepo();
      final transport = _RecordingTransport();
      final session = AppSession(
        repo,
        rpcGatewayOverride: SupabaseRpcGateway(transport),
      );
      final guard = repo.guards.firstWhere((g) => g.isActive);

      final res = await deleteGuardEverywhere(
        repository: repo,
        session: session,
        guardId: guard.id,
      );

      expect(res.isFailure, isTrue);
      expect(repo.guards.any((g) => g.id == guard.id), isTrue);
    });

    test('ubah satpam mengirim nama, HP, jenis, dan gaji', () async {
      final repo = _cloudRepo();
      final transport = _RecordingTransport()
        ..responses['update_guard_profile'] = <String, dynamic>{
          'invite_code': 'ABCD1234',
        };
      final session = AppSession(
        repo,
        rpcGatewayOverride: SupabaseRpcGateway(transport),
      );
      final guard = repo.guards.firstWhere((g) => g.isActive);

      final res = await saveGuardProfileEverywhere(
        repository: repo,
        session: session,
        guardId: guard.id,
        fullName: 'Pak Budi Santoso',
        phone: '081299990000',
        phoneMode: guard.phoneMode,
        guardType: guard.guardType,
        baseSalaryIdr: 3200000,
        reserveShiftRateIdr: 120000,
      );

      expect(res.valueOrNull, 'ABCD1234');
      final params = transport.calls
          .firstWhere((c) => c.$1 == 'update_guard_profile')
          .$2;
      expect(params['p_full_name'], 'Pak Budi Santoso');
      expect(params['p_base_salary_idr'], 3200000);
      expect(
        repo.guards.firstWhere((g) => g.id == guard.id).fullName,
        'Pak Budi Santoso',
      );
    });
  });

  group('A5: tanpa koneksi server, perubahan ditolak', () {
    test('komplek nyata tanpa server tidak menyimpan di HP saja', () async {
      final repo = _cloudRepo();
      final guard = repo.guards.firstWhere((g) => g.isActive);
      final res = await setGuardActiveEverywhere(
        repository: repo,
        session: null,
        guardId: guard.id,
        active: false,
      );
      expect(res.errorOrNull?.code, 'SERVER_NOT_READY');
      expect(repo.guards.firstWhere((g) => g.id == guard.id).isActive, isTrue);
    });

    test('mode demo tetap menyimpan di HP', () async {
      final repo = KomplekRepository.createPilotDemo();
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.ketua),
        ),
      );
      final guard = repo.guards.firstWhere((g) => g.isActive);
      final res = await setGuardActiveEverywhere(
        repository: repo,
        session: null,
        guardId: guard.id,
        active: false,
      );
      expect(res.isSuccess, isTrue);
      expect(repo.guards.firstWhere((g) => g.id == guard.id).isActive, isFalse);
    });
  });

  group('A2: bukti bayar yang masih antre tetap "menunggu"', () {
    test('sinkron tagihan dari server tidak mengembalikan ke belum bayar', () {
      final repo = KomplekRepository.createPilotDemo();
      final bill = repo.bills.firstWhere((b) => b.status == BillStatus.unpaid);
      repo.syncQueue
        ..setOnline(false)
        ..enqueue(
          OfflineSyncItem(
            clientOperationId: 'op-bayar',
            type: SyncOperationType.paymentProof,
            payload: <String, dynamic>{
              'houseId': bill.houseId,
              'billingMonthsIso': <String>[
                '${bill.month.year}-${bill.month.month.toString().padLeft(2, '0')}-01',
              ],
            },
            clientCapturedAtWib: repo.nowWib,
            deviceUptimeMs: 0,
          ),
        );

      // The server still says unpaid: the proof has not arrived yet.
      repo.applySlicePatch(bills: List<BillItem>.of(repo.bills));

      expect(
        repo.bills.firstWhere((b) => b.id == bill.id).status,
        BillStatus.pendingVerification,
      );
    });
  });

  group('A3: foto antrean tidak terhapus saat penyimpanan penuh', () {
    test('Web: foto yang masih antre tidak dibuang', () async {
      final store = PersistentWebOfflinePhotoBlobStore(maxStoredBlobs: 2);
      final queuedRef = OfflinePhotoBlobStore.referenceForOperation('op-1');
      store.protectReferences(() => <String>{queuedRef});
      for (final id in <String>['op-1', 'op-2', 'op-3']) {
        await store.writeBytes(id, Uint8List.fromList(<int>[1, 2, 3]));
      }
      expect(await store.readBytes(queuedRef), isNotNull);
      expect(
        await store.readBytes(
          OfflinePhotoBlobStore.referenceForOperation('op-2'),
        ),
        isNull,
      );
    });

    test('Android: foto yang masih antre tidak dibuang', () async {
      final dir = await Directory.systemTemp.createTemp('jk_blob_test');
      addTearDown(() => dir.delete(recursive: true));
      final store = FileOfflinePhotoBlobStore(
        baseDirectory: dir,
        maxStoredFiles: 2,
      );
      final queuedRef = OfflinePhotoBlobStore.referenceForOperation('op-1');
      store.protectReferences(() => <String>{queuedRef});
      for (final id in <String>['op-1', 'op-2', 'op-3']) {
        await store.writeBytes(id, Uint8List.fromList(<int>[1, 2, 3]));
        // Distinct modification times so "oldest" is well defined.
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(await store.readBytes(queuedRef), isNotNull);
    });
  });

  group('A4: data server baru tidak ditimpa pengembalian data', () {
    test('patch dari server di antara aksi dan kegagalan RPC menang', () async {
      final repo = KomplekRepository.createPilotDemo(
        isDemoMode: false,
        clock: () => WibDateTime.wib(2026, 12, 8, 10),
      );
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        ),
      );
      final pending = repo.payments.firstWhere(
        (p) => p.status == PaymentStatus.pending,
      );
      final serverSaid = Completer<AppResult<void>>();
      repo.attachCloudSync(
        onCloudVerifyPayment: (_, _, _) => serverSaid.future,
        onCloudWriteFailure: (_) {},
      );

      repo.verifyPayment(paymentId: pending.id, approve: true);
      // Another committee phone approved it on the server meanwhile.
      final serverPayments = repo.payments
          .map(
            (p) => p.id == pending.id
                ? p.copyWith(status: PaymentStatus.approved)
                : p,
          )
          .toList();
      repo.applySlicePatch(payments: serverPayments);
      serverSaid.complete(
        const AppFailure<void>(
          AppException(
            code: 'ALREADY_VERIFIED',
            message: 'Sudah diverifikasi.',
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        repo.payments.firstWhere((p) => p.id == pending.id).status,
        PaymentStatus.approved,
      );
    });
  });
}

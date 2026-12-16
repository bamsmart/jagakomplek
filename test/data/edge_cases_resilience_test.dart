import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/connectivity_monitor.dart';
import 'package:jaga_komplek/data/services/local_snapshot_cache.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubRpcTransport implements SupabaseRpcTransport {
  final Map<String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>
  handlers =
      <String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) {
    final fn = handlers[functionName];
    if (fn == null) {
      throw StateError('No RPC handler for $functionName');
    }
    return fn(params);
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

RemoteSessionProfile _sampleProfile(String complexId) => RemoteSessionProfile(
  hasActiveComplex: true,
  complexId: complexId,
  complexName: 'Perumahan Cendana',
  joinCode: 'CENDAN',
  userId: 'u_ketua',
  fullName: 'Pak Arman',
  phone: '081233334444',
  email: 'arman@example.com',
  houseIds: const <String>['h_a01'],
  committeeRoles: const <String>['ketua'],
);

RemoteComplexSnapshot _sampleSnapshot(
  String complexId, {
  List<Map<String, dynamic>> emergencyAlerts = const <Map<String, dynamic>>[],
}) => RemoteComplexSnapshot(
  complexId: complexId,
  houses: const <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'h_a01',
      'block': 'A',
      'number': '01',
      'gang': 'Gang 1',
      'unique_code': 1,
      'status': 'occupied',
    },
  ],
  users: const <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'u_ketua',
      'full_name': 'Pak Arman',
      'phone': '081233334444',
    },
  ],
  houseMembers: const <Map<String, dynamic>>[
    <String, dynamic>{
      'house_id': 'h_a01',
      'user_id': 'u_ketua',
      'is_active': true,
    },
  ],
  registrationRequests: const <Map<String, dynamic>>[],
  bankAccounts: const <Map<String, dynamic>>[],
  feeComponents: const <Map<String, dynamic>>[],
  guards: const <Map<String, dynamic>>[],
  checkpoints: const <Map<String, dynamic>>[],
  announcements: const <Map<String, dynamic>>[],
  complaints: const <Map<String, dynamic>>[],
  configurations: const <String, dynamic>{},
  emergencyAlerts: emergencyAlerts,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Gelombang 1: Offline-first, Dead-letter Queue, & In-place Realtime', () {
    test(
      'OfflineSyncQueue mengkarantina error permanen agar tidak memblokir antrean berikutnya (anti head-of-line)',
      () async {
        final queue = OfflineSyncQueue(maxRetries: 3);
        final now = WibDateTime.wib(2026, 12, 9, 10);

        queue.enqueue(
          OfflineSyncItem(
            clientOperationId: 'op_poison_1',
            type: SyncOperationType.patrolPhoto,
            payload: const <String, dynamic>{'k': 1},
            clientCapturedAtWib: now,
            deviceUptimeMs: 1000,
            isOfflineQueued: true,
          ),
        );
        queue.enqueue(
          OfflineSyncItem(
            clientOperationId: 'op_good_2',
            type: SyncOperationType.patrolPhoto,
            payload: const <String, dynamic>{'k': 2},
            clientCapturedAtWib: now.add(const Duration(seconds: 10)),
            deviceUptimeMs: 11000,
            isOfflineQueued: true,
          ),
        );

        final sentIds = <String>[];
        final res = await queue.flush(
          sendFn: (item) async {
            if (item.clientOperationId == 'op_poison_1') {
              return const AppFailure<void>(
                AppException(
                  code: 'DUPLICATE_PATROL_PHOTO',
                  message: 'Foto duplikat',
                ),
              );
            }
            sentIds.add(item.clientOperationId);
            return const AppSuccess<void>(null);
          },
          nowWib: now,
        );

        expect(res.isSuccess, isTrue);
        expect(res.valueOrNull, 1);
        expect(sentIds, <String>['op_good_2']);
        expect(queue.pendingCount, 0);
        expect(queue.deadLetterCount, 1);
        expect(queue.failedItems.single.clientOperationId, 'op_poison_1');
        expect(
          queue.failedItems.single.lastErrorCode,
          'DUPLICATE_PATROL_PHOTO',
        );

        // Manual retry moves dead-letter item back into pending.
        expect(queue.retryFailedItems(), 1);
        expect(queue.pendingCount, 1);
        expect(queue.deadLetterCount, 0);
      },
    );

    test(
      'Error jaringan saat flush menandai isOnline=false dan mempertahankan antrean untuk auto-retry',
      () async {
        final queue = OfflineSyncQueue();
        final now = WibDateTime.wib(2026, 12, 9, 10);
        queue.enqueue(
          OfflineSyncItem(
            clientOperationId: 'op_net_1',
            type: SyncOperationType.paymentProof,
            payload: const <String, dynamic>{},
            clientCapturedAtWib: now,
            deviceUptimeMs: 500,
            isOfflineQueued: true,
          ),
        );

        final res = await queue.flush(
          sendFn: (_) async => const AppFailure<void>(
            AppException(code: 'NETWORK_OFFLINE', message: 'Offline'),
          ),
          nowWib: now,
        );

        expect(res.isFailure, isTrue);
        expect(queue.isOnline, isFalse);
        expect(queue.pendingCount, 1);
        expect(queue.deadLetterCount, 0);
        // S-08: Network errors must not consume retryCount toward dead-letter.
        expect(queue.pendingItems.single.retryCount, 0);
      },
    );

    test(
      'Cold start tanpa internet memuat LocalSnapshotCache terakhir (bukan placeholder kosong / demo)',
      () async {
        const complexId = 'dddddddd-1111-2222-3333-444444444444';
        const cache = LocalSnapshotCache();
        await cache.save(
          profile: _sampleProfile(complexId),
          snapshot: _sampleSnapshot(complexId),
        );

        final offlineTransport = _StubRpcTransport();
        offlineTransport.handlers['get_my_session_profile'] = (_) async {
          throw Exception('SocketException: Failed host lookup');
        };

        final monitor = ConnectivityMonitor(
          probeOverride: (_) async => false,
          offlinePollInterval: const Duration(hours: 1),
        );
        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(offlineTransport),
          fetchSnapshotOverride: (_) async => const AppFailure(
            AppException(code: 'NETWORK_OFFLINE', message: 'Offline'),
          ),
          connectivityMonitor: monitor,
          snapshotCache: cache,
        );

        final res = await session.hydrateActiveCloudComplex();
        expect(res.isSuccess, isTrue);
        expect(session.isUsingCachedOfflineSnapshot, isTrue);
        expect(session.repository.isDemoMode, isFalse);
        expect(session.repository.config.complexName, 'Perumahan Cendana');
        expect(session.repository.houses.single.displayLabel, 'A-01');
        expect(session.repository.syncQueue.isOnline, isFalse);

        session.dispose();
        monitor.dispose();
      },
    );

    test(
      'Event Realtime memperbarui repository IN-PLACE + debounce sehingga navigasi & form tidak ter-reset',
      () async {
        const complexId = 'eeeeeeee-1111-2222-3333-444444444444';
        final transport = _StubRpcTransport();
        transport.handlers['get_my_session_profile'] = (_) async =>
            <String, dynamic>{
              'has_active_complex': true,
              'complex_id': complexId,
              'complex_name': 'Perumahan Cendana',
              'join_code': 'CENDAN',
              'user_id': 'u_ketua',
              'full_name': 'Pak Arman',
              'phone': '081233334444',
              'primary_role': 'warga',
              'is_approved': true,
              'house_ids': <String>['h_a01'],
              'committee_roles': <String>['ketua'],
            };

        var fetchCount = 0;
        var alerts = const <Map<String, dynamic>>[];
        final liveCtrl = StreamController<ComplexLiveEvent>.broadcast();
        final monitor = ConnectivityMonitor(
          probeOverride: (_) async => true,
          offlinePollInterval: const Duration(hours: 1),
        );

        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(transport),
          fetchSnapshotOverride: (id) async {
            fetchCount++;
            return AppSuccess<RemoteComplexSnapshot>(
              _sampleSnapshot(id, emergencyAlerts: alerts),
            );
          },
          subscribeLiveEventsOverride: (_) => liveCtrl.stream,
          connectivityMonitor: monitor,
          realtimeDebounceDuration: const Duration(milliseconds: 40),
        );

        await session.hydrateActiveCloudComplex();
        final initialRepoRef = session.repository;
        expect(fetchCount, 1);
        expect(initialRepoRef.activeEmergencyAlert, isNull);

        // Fire 3 burst Realtime events inside the 40ms debounce window.
        alerts = const <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'emg_live_1',
            'house_id': 'h_a01',
            'incident_type': 'kebakaran',
            'status': 'sent',
            'created_at': '2026-12-09T03:00:00Z',
          },
        ];
        for (var i = 0; i < 3; i++) {
          liveCtrl.add(
            ComplexLiveEvent(
              kind: ComplexLiveEventKind.emergencyChanged,
              complexId: complexId,
              record: <String, dynamic>{'id': 'emg_live_1', 'seq': i},
            ),
          );
        }

        final deadline = DateTime.now().add(const Duration(milliseconds: 500));
        while (session.repository.activeEmergencyAlert == null &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        // Extra settle window to prove the 3 burst events didn't trigger >1 fetch.
        await Future<void>.delayed(const Duration(milliseconds: 60));

        // Debounced to 1 extra fetch AND exact same KomplekRepository instance!
        expect(fetchCount, 2);
        expect(identical(session.repository, initialRepoRef), isTrue);
        expect(session.repository.activeEmergencyAlert, isNotNull);
        expect(
          session.repository.activeEmergencyAlert!.incidentType,
          EmergencyType.kebakaran,
        );

        await liveCtrl.close();
        session.dispose();
        monitor.dispose();
      },
    );

    test(
      'ConnectivityMonitor otomatis mem-flush antrean offline saat sinyal kembali online',
      () async {
        const complexId = 'ffffffff-1111-2222-3333-444444444444';
        var online = false;
        final monitor = ConnectivityMonitor(
          probeOverride: (_) async => online,
          offlinePollInterval: const Duration(hours: 1),
        );
        final flushed = <String>[];
        final transport = _StubRpcTransport();
        transport.handlers['get_my_session_profile'] = (_) async =>
            <String, dynamic>{
              'has_active_complex': true,
              'complex_id': complexId,
              'complex_name': 'Perumahan Cendana',
              'join_code': 'CENDAN',
              'user_id': 'u_ketua',
              'full_name': 'Pak Arman',
              'phone': '081233334444',
              'primary_role': 'warga',
              'is_approved': true,
              'house_ids': <String>['h_a01'],
              'committee_roles': <String>['ketua'],
            };

        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(transport),
          fetchSnapshotOverride: (id) async =>
              AppSuccess<RemoteComplexSnapshot>(_sampleSnapshot(id)),
          flushOfflineItemOverride: (_, item) async {
            flushed.add(item.clientOperationId);
            return const AppSuccess<void>(null);
          },
          connectivityMonitor: monitor,
        );

        await session.hydrateActiveCloudComplex();
        await monitor.checkNow();
        expect(session.repository.syncQueue.isOnline, isFalse);

        session.repository.syncQueue.enqueue(
          OfflineSyncItem(
            clientOperationId: 'op_reconnect_1',
            type: SyncOperationType.logbook,
            payload: const <String, dynamic>{'summary': 'Gerbang terkunci'},
            clientCapturedAtWib: WibDateTime.wib(2026, 12, 9, 10, 5),
            deviceUptimeMs: 12345,
            isOfflineQueued: true,
          ),
        );
        expect(session.repository.syncQueue.pendingCount, 1);

        // Signal returns -> ConnectivityMonitor detects online & auto-flushes!
        online = true;
        await monitor.checkNow();
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(session.repository.syncQueue.isOnline, isTrue);
        expect(flushed, <String>['op_reconnect_1']);
        expect(session.repository.syncQueue.pendingCount, 0);

        session.dispose();
        monitor.dispose();
      },
    );

    test(
      'PersistentWebOfflinePhotoBlobStore bertahan setelah reload (instansiasi baru)',
      () async {
        final store1 = PersistentWebOfflinePhotoBlobStore();
        final bytes = Uint8List.fromList(<int>[10, 20, 30, 40, 50, 60]);
        final ref = await store1.writeBytes('op-web-99', bytes);
        expect(ref, OfflinePhotoBlobStore.referenceForOperation('op-web-99'));

        // Simulate full browser reload by creating a brand-new store instance.
        final store2 = PersistentWebOfflinePhotoBlobStore();
        final recovered = await store2.readBytes(ref);
        expect(recovered, bytes);

        await store2.delete(ref);
        expect(await store2.readBytes(ref), isNull);
      },
    );
  });

  group(
    'Gelombang 2: Cloud Check-in, Dynamic Phones, Persist Invite, & Error Mapping',
    () {
      test(
        'startGuardShift(skipLocalPinCheck: true) menerima check-in terverifikasi server tanpa plaintext PIN lokal',
        () {
          var now = WibDateTime.wib(2027, 4, 1, 5, 50);
          final repo = KomplekRepository.createNewComplex(
            complexName: 'Griya Sejahtera',
            founderName: 'Pak Budi',
            founderPhone: '081288887777',
            founderBlock: 'A',
            founderNumber: '1',
            cleaningFeeIdr: 50000,
            clock: () => now,
          );
          final guard = repo
              .addGuardProfile(
                fullName: 'Pak Slamet',
                phone: '081299991111',
                guardType: GuardType.permanent,
                baseSalaryIdr: 2200000,
                reserveShiftRateIdr: 90000,
              )
              .valueOrNull!;
          repo.addGuardProfile(
            fullName: 'Pak Hadi',
            phone: '081299991112',
            guardType: GuardType.permanent,
            baseSalaryIdr: 2200000,
            reserveShiftRateIdr: 90000,
          );
          repo.addGuardProfile(
            fullName: 'Pak Tono',
            phone: '081299991113',
            guardType: GuardType.permanent,
            baseSalaryIdr: 2200000,
            reserveShiftRateIdr: 90000,
          );
          repo.generateAndPublishMonthlySchedule(
            month: const BillingMonth(2027, 4),
          );
          final firstShift = repo.shiftAssignments
              .where((a) => a.guardId == guard.id && !a.isWeeklyOffSlot)
              .reduce((a, b) => a.startWib.isBefore(b.startWib) ? a : b);
          now = firstShift.startWib.add(const Duration(minutes: 2));

          // No local PIN registered -> normal check fails, cloud-verified succeeds.
          final localFail = repo.startGuardShift(
            guardId: guard.id,
            enteredPin: '948271',
            selfieCaptured: true,
          );
          expect(localFail.isFailure, isTrue);

          final cloudOk = repo.startGuardShift(
            guardId: guard.id,
            enteredPin: '948271',
            selfieCaptured: true,
            skipLocalPinCheck: true,
            serverAttendanceId: 'att-server-uuid-1',
          );
          expect(cloudOk.isSuccess, isTrue);
          expect(cloudOk.valueOrNull!.id, 'att-server-uuid-1');

          // Dynamic coordinator/post phone must NEVER fall back to pilot demo numbers.
          final guardCard = repo.currentGuardDisplayState();
          expect(guardCard.phoneToCall, '081299991111');
          expect(guardCard.phoneToCall, isNot('081200001111'));
          expect(guardCard.phoneToCall, isNot('081200000003'));
        },
      );

      test(
        'AppSession.pendingInviteCode bertahan setelah redirect OAuth (SharedPreferences)',
        () async {
          final session1 = AppSession(
            SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          );
          session1.pendingInviteCode = 'UNDANG99';
          await Future<void>.delayed(const Duration(milliseconds: 20));
          session1.dispose();

          final session2 = AppSession(
            SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          );
          await session2.restorePersistedInviteCode();
          expect(session2.pendingInviteCode, 'UNDANG99');
          session2.dispose();
        },
      );

      test(
        'reportUnauthorizedShiftCheckIn(notifyCloud: false) mengunci PIN tanpa double RPC',
        () async {
          final repo = KomplekRepository.createPilotDemo(
            isDemoMode: false,
            clock: () => WibDateTime.wib(2026, 12, 7, 15, 38),
          );
          var callbackCount = 0;
          repo.attachCloudSync(
            onCloudUnauthorizedShiftReported: (_) async {
              callbackCount++;
              return const AppSuccess<void>(null);
            },
          );

          final res = repo.reportUnauthorizedShiftCheckIn(notifyCloud: false);
          expect(res.isSuccess, isTrue);
          await Future<void>.delayed(Duration.zero);
          expect(callbackCount, 0);
          expect(
            repo.pinAuthService.recordFor('guard_darto')!.isLocked,
            isTrue,
          );
        },
      );

      test(
        'SupabaseErrorMapper memetakan HTTP 540/503, ROUND_NOT_FOUND, & POS_REVOKED ke Bahasa Indonesia',
        () {
          final paused = SupabaseErrorMapper.map(
            Exception('HTTP 540 Service Unavailable: project_paused'),
          );
          expect(paused.code, 'SUPABASE_PAUSED');
          expect(paused.message, contains('disinkronkan otomatis'));

          final roundMissing = SupabaseErrorMapper.map(
            Exception('PostgrestException: ROUND_NOT_FOUND'),
          );
          expect(roundMissing.code, 'ROUND_NOT_FOUND');

          final posRevoked = SupabaseErrorMapper.map(
            Exception('PostgrestException: POS_REVOKED'),
          );
          expect(posRevoked.code, 'POS_REVOKED');
          expect(posRevoked.message, contains('dicabut pengurus'));
        },
      );
    },
  );

  group('Gelombang 3: Optimistic rollback, cloud writes (0013), & POS_REVOKED', () {
    test(
      'verifyPayment melakukan rollback penuh (status, tagihan, saldo, transaksi) saat cloud RPC gagal',
      () async {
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
        final accountBefore = repo.bankAccounts
            .firstWhere((a) => a.id == pending.bankAccountId)
            .balanceIdr;
        final txCountBefore = repo.transactions.length;
        AppException? reportedError;

        repo.attachCloudSync(
          onCloudVerifyPayment: (_, _, _) async => const AppFailure<void>(
            AppException(
              code: 'FORBIDDEN',
              message: 'Akses bendahara sudah dicabut.',
            ),
          ),
          onCloudWriteFailure: (err) => reportedError = err,
        );

        final res = repo.verifyPayment(paymentId: pending.id, approve: true);
        expect(res.isSuccess, isTrue);
        // Optimistically approved immediately:
        expect(
          repo.payments.firstWhere((p) => p.id == pending.id).status,
          PaymentStatus.approved,
        );

        // Wait for async cloud rejection & rollback:
        await Future<void>.delayed(Duration.zero);

        expect(
          repo.payments.firstWhere((p) => p.id == pending.id).status,
          PaymentStatus.pending,
        );
        expect(
          repo.bankAccounts
              .firstWhere((a) => a.id == pending.bankAccountId)
              .balanceIdr,
          accountBefore,
        );
        expect(repo.transactions.length, txCountBefore);
        expect(reportedError?.code, 'FORBIDDEN');
      },
    );

    test(
      'reviewResidentRegistration, recordExpense, publishAnnouncement, & submitComplaint rollback saat gagal & promosi UUID saat sukses',
      () async {
        final repo = KomplekRepository.createPilotDemo(
          isDemoMode: false,
          clock: () => WibDateTime.wib(2026, 12, 8, 11),
        );
        repo.switchDemoAccount(
          repo.demoAccounts.firstWhere(
            (u) => u.committeePositions.contains(CommitteePosition.ketua),
          ),
        );

        final pendingReg = repo.registrationRequests.firstWhere(
          (r) => r.status == RegistrationStatus.pending,
        );
        final account = repo.bankAccounts.first;
        final balanceBefore = account.balanceIdr;
        final errors = <String>[];

        repo.attachCloudSync(
          onCloudReviewRegistration: (_, _, _) async => const AppFailure<void>(
            AppException(code: 'SERVER_ERROR', message: 'Gagal simpan'),
          ),
          onCloudRecordExpense: (_, _) async => const AppFailure<String>(
            AppException(code: 'FORBIDDEN', message: 'Tidak diizinkan'),
          ),
          onCloudPublishAnnouncement: (_) async =>
              const AppSuccess<PublishedAnnouncement>(
                PublishedAnnouncement(id: 'ann-server-uuid-99'),
              ),
          onCloudSubmitComplaint: (_) async => const AppFailure<String>(
            AppException(code: 'ANON_LIMIT_REACHED', message: 'Batas tercapai'),
          ),
          onCloudWriteFailure: (err) => errors.add(err.code),
        );

        // 1. Registration approval fails -> rolls back to pending.
        final regRes = repo.reviewResidentRegistration(
          requestId: pendingReg.id,
          approve: true,
        );
        expect(regRes.isSuccess, isTrue);

        // 2. Expense fails -> rolls back transaction & account balance.
        final expRes = repo.recordExpense(
          bankAccountId: account.id,
          category: 'Operasional',
          amountIdr: 75000,
          description: 'Beli baterai senter pos',
          hasReceiptPhoto: true,
        );
        expect(expRes.isSuccess, isTrue);

        // 3. Announcement succeeds -> temp ID promoted to server UUID.
        final annRes = repo.publishAnnouncement(
          title: 'Kerja Bakti Minggu',
          body: 'Mulai jam 07.00 WIB di pos depan.',
          audienceLabel: 'Semua warga',
        );
        expect(annRes.isSuccess, isTrue);

        // 4. Complaint fails -> removed from local list.
        final compBefore = repo.complaints.length;
        final compRes = repo.submitComplaint(
          category: ComplaintCategory.lampuJalan,
          description: 'Lampu depan blok B mati sejak semalam.',
          isAnonymous: true,
        );
        expect(compRes.isSuccess, isTrue);

        await Future<void>.delayed(Duration.zero);

        expect(
          repo.registrationRequests
              .firstWhere((r) => r.id == pendingReg.id)
              .status,
          RegistrationStatus.pending,
        );
        expect(
          repo.bankAccounts.firstWhere((a) => a.id == account.id).balanceIdr,
          balanceBefore,
        );
        expect(
          repo.transactions.any((t) => t.id == expRes.valueOrNull!.id),
          isFalse,
        );
        expect(
          repo.announcements.any((a) => a.id == 'ann-server-uuid-99'),
          isTrue,
        );
        expect(repo.complaints.length, compBefore);
        expect(
          errors,
          containsAll(<String>[
            'SERVER_ERROR',
            'FORBIDDEN',
            'ANON_LIMIT_REACHED',
          ]),
        );
      },
    );

    test(
      'triggerEmergency mempertahankan layar darurat saat gagal cloud & resolveEmergencyIncident rollback saat gagal',
      () async {
        final repo = KomplekRepository.createPilotDemo(
          isDemoMode: false,
          clock: () => WibDateTime.wib(2026, 12, 8, 22, 10),
        );
        var failTrigger = false;
        final errors = <String>[];
        repo.attachCloudSync(
          onCloudTriggerEmergency: (_) async => failTrigger
              ? const AppFailure<String>(
                  AppException(
                    code: 'NETWORK_OFFLINE',
                    message: 'Koneksi terputus.',
                  ),
                )
              : const AppSuccess<String>('emg-server-uuid-7'),
          onCloudResolveEmergency: (_, _, _) async => const AppFailure<void>(
            AppException(code: 'SERVER_ERROR', message: 'Gagal tutup alarm'),
          ),
          onCloudWriteFailure: (err) => errors.add(err.code),
        );

        // Trigger succeeds -> ID upgraded to server UUID.
        repo.triggerEmergency(type: EmergencyType.maling);
        await Future<void>.delayed(Duration.zero);
        expect(repo.activeEmergencyAlert?.id, 'emg-server-uuid-7');

        // Resolve fails -> activeEmergencyAlert restored so incident isn't silently lost.
        repo.resolveEmergencyIncident(
          category: EmergencyType.maling,
          notes: 'Aman',
        );
        await Future<void>.delayed(Duration.zero);
        expect(repo.activeEmergencyAlert?.id, 'emg-server-uuid-7');
        expect(errors, contains('SERVER_ERROR'));

        // Trigger while offline -> alert stays visible for direct Phone/WA action + error emitted.
        repo.activeEmergencyAlert = null;
        failTrigger = true;
        repo.triggerEmergency(type: EmergencyType.medis);
        await Future<void>.delayed(Duration.zero);
        expect(repo.activeEmergencyAlert, isNotNull);
        expect(errors, contains('NETWORK_OFFLINE'));
      },
    );

    test(
      'AppSession menangani POS_REVOKED dari server dengan membersihkan sesi dan mengarahkan ke Login',
      () async {
        final transport = _StubRpcTransport();
        transport.handlers['get_my_session_profile'] = (_) async {
          throw Exception('PostgrestException: POS_REVOKED');
        };

        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(transport),
          fetchSnapshotOverride: (id) async =>
              AppSuccess<RemoteComplexSnapshot>(_sampleSnapshot(id)),
        );

        final res = await session.hydrateActiveCloudComplex();
        expect(res.isFailure, isTrue);
        expect(res.errorOrNull!.code, 'POS_REVOKED');
        expect(session.initialRoute, AppRoute.login);
        expect(session.posRevokedReason, contains('dicabut pengurus'));
        final toast = session.consumePendingCloudError();
        expect(toast?.code, 'POS_REVOKED');
        expect(session.consumePendingCloudError(), isNull);
        session.dispose();
      },
    );
  });
}

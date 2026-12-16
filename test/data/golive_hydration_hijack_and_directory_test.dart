import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

class _FakeRpcTransport implements SupabaseRpcTransport {
  final Map<String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>
  handlers =
      <String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>{};
  final Map<
    String,
    Future<List<Map<String, dynamic>>> Function(Map<String, dynamic>)
  >
  listHandlers =
      <
        String,
        Future<List<Map<String, dynamic>>> Function(Map<String, dynamic>)
      >{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) {
    final fn = handlers[functionName];
    if (fn == null) {
      throw StateError('Missing RPC handler for $functionName');
    }
    return fn(params);
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) {
    final fn = listHandlers[functionName];
    if (fn == null) {
      return Future<List<Map<String, dynamic>>>.value(
        const <Map<String, dynamic>>[],
      );
    }
    return fn(params);
  }
}

Uint8List _distinctPhotoBytes(int seed) => Uint8List.fromList(
  List<int>.generate(128, (i) => ((i * 31) + (seed * 17)) & 0xff),
);

void main() {
  group('P0.10 & F4.3–F4.8: Cloud snapshot hydration & Realtime sync', () {
    test(
      'createAwaitingAuthRepository bersih tanpa bocoran data demo Komplek Melati Asri',
      () {
        final repo = SupabaseSnapshotHydrator.createAwaitingAuthRepository();
        expect(repo.isDemoMode, isFalse);
        expect(repo.houses, isEmpty);
        expect(repo.guards, isEmpty);
        expect(repo.payments, isEmpty);
        expect(repo.transactions, isEmpty);
        expect(repo.config.complexName, 'Jaga Komplek');
        expect(
          repo.demoAccounts.any((u) => u.fullName.contains('Budi')),
          isFalse,
        );
      },
    );

    test(
      'AppSession.hydrateActiveCloudComplex memuat data nyata & merespons ComplexLiveEvent',
      () async {
        const complexId = 'cccccccc-1111-2222-3333-444444444444';
        final rpcTransport = _FakeRpcTransport();
        rpcTransport.handlers['get_my_session_profile'] = (_) async =>
            <String, dynamic>{
              'has_active_complex': true,
              'complex_id': complexId,
              'complex_name': 'Griya Harmoni',
              'join_code': 'GRIYAH',
              'is_setup_locked': false,
              'is_pos_device': false,
              'user_id': 'u_sari',
              'full_name': 'Ibu Sari',
              'phone': '081277778888',
              'email': 'sari@example.com',
              'primary_role': 'warga',
              'is_approved': true,
              'whatsapp_reminder_enabled': true,
              'house_ids': <String>['h_d05'],
              'committee_roles': <String>['bendahara'],
            };

        var emergencyRows = <Map<String, dynamic>>[];
        var fetchCount = 0;
        Future<AppResult<RemoteComplexSnapshot>> fetchSnapshot(
          String id,
        ) async {
          fetchCount++;
          return AppSuccess<RemoteComplexSnapshot>(
            RemoteComplexSnapshot(
              complexId: id,
              houses: const <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'h_d05',
                  'block': 'D',
                  'number': '05',
                  'gang': 'Gang Cempaka',
                  'unique_code': 5,
                  'status': 'occupied',
                },
              ],
              users: const <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'u_sari',
                  'full_name': 'Ibu Sari',
                  'phone': '081277778888',
                },
                <String, dynamic>{
                  'id': 'u_guard_agus',
                  'full_name': 'Pak Agus',
                  'phone': '081299990000',
                },
              ],
              houseMembers: const <Map<String, dynamic>>[
                <String, dynamic>{
                  'house_id': 'h_d05',
                  'user_id': 'u_sari',
                  'is_active': true,
                },
              ],
              registrationRequests: const <Map<String, dynamic>>[],
              bankAccounts: const <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'acc_bri',
                  'holder_user_id': 'u_sari',
                  'bank_name': 'BRI',
                  'account_number_masked': '•••• 9912',
                  'holder_name': 'Ibu Sari',
                  'holder_role_label': 'Bendahara',
                  'is_cash_register': false,
                  'is_active': true,
                },
              ],
              openingBalances: const <Map<String, dynamic>>[
                <String, dynamic>{
                  'bank_account_id': 'acc_bri',
                  'amount_idr': 3500000,
                },
              ],
              transactions: const <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'tx_1',
                  'bank_account_id': 'acc_bri',
                  'tx_type': 'income',
                  'category': 'Iuran warga',
                  'amount_idr': 200005,
                  'tx_date': '2026-12-08',
                  'description': 'Iuran D-05',
                  'input_by': 'u_sari',
                },
              ],
              feeComponents: const <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'fc_sec',
                  'name': 'Keamanan',
                  'is_routine': true,
                  'billable_statuses': <String>['occupied', 'rented'],
                  'is_active': true,
                },
              ],
              feeRates: const <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'fr_sec',
                  'component_id': 'fc_sec',
                  'amount_idr': 150000,
                  'effective_month': '2026-12-01',
                },
              ],
              guards: const <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'g_agus',
                  'user_id': 'u_guard_agus',
                  'guard_type': 'permanent',
                  'phone_mode': 'post_shared',
                  'join_date': '2026-01-01',
                  'is_active': true,
                },
              ],
              checkpoints: const <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'cp_cempaka',
                  'name': 'Gang Cempaka',
                  'latitude': -6.201,
                  'longitude': 106.801,
                  'radius_meters': 30,
                  'sort_order': 1,
                },
              ],
              announcements: const <Map<String, dynamic>>[],
              complaints: const <Map<String, dynamic>>[],
              configurations: const <String, dynamic>{},
              emergencyAlerts: emergencyRows,
            ),
          );
        }

        final liveCtrl = StreamController<ComplexLiveEvent>.broadcast();
        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(rpcTransport),
          fetchSnapshotOverride: fetchSnapshot,
          subscribeLiveEventsOverride: (_) => liveCtrl.stream,
          realtimeDebounceDuration: Duration.zero,
        );

        final res = await session.hydrateActiveCloudComplex();
        expect(res.isSuccess, isTrue);
        expect(session.initialRoute, AppRoute.wargaHome);
        expect(session.repository.isDemoMode, isFalse);
        expect(session.repository.config.complexName, 'Griya Harmoni');
        expect(session.repository.joinCode, 'GRIYAH');
        expect(session.repository.houses.single.displayLabel, 'D-05');
        expect(session.repository.houses.single.residentNames, <String>[
          'Ibu Sari',
        ]);
        expect(session.repository.bankAccounts.single.balanceIdr, 3700005);
        expect(session.repository.guards.single.fullName, 'Pak Agus');
        expect(session.repository.activeEmergencyAlert, isNull);

        // Emit live emergency event -> session auto-rehydrates activeEmergencyAlert.
        emergencyRows = <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'emg_99',
            'house_id': 'h_d05',
            'incident_type': 'medis',
            'status': 'sent',
            'created_at': '2026-12-09T02:00:00Z',
          },
        ];
        liveCtrl.add(
          const ComplexLiveEvent(
            kind: ComplexLiveEventKind.emergencyChanged,
            complexId: complexId,
            record: <String, dynamic>{'id': 'emg_99'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(session.repository.activeEmergencyAlert, isNotNull);
        expect(
          session.repository.activeEmergencyAlert!.incidentType,
          EmergencyType.medis,
        );

        // Any other table change (bills, houses, ...) also reloads.
        final afterEmergency = fetchCount;
        liveCtrl.add(
          const ComplexLiveEvent(
            kind: ComplexLiveEventKind.dataChanged,
            complexId: complexId,
            record: <String, dynamic>{'id': 'bill_1'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(fetchCount, afterEmergency + 1);

        // Opening a screen right after a load does not load again ...
        session.refreshOnScreenOpen();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(fetchCount, afterEmergency + 1);
        // ... but coming back to the app always does.
        session.refreshOnScreenOpen(minInterval: Duration.zero);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(fetchCount, afterEmergency + 2);

        await liveCtrl.close();
        session.dispose();
      },
    );
  });

  group('F4.4, F4.9 & Storage RLS: Offline queue flush for payment & patrol', () {
    test(
      'SupabaseStorageService.buildScopedPath menyertakan userId pada payment-proofs RLS',
      () {
        final ts = DateTime.utc(2026, 12, 9);
        expect(
          SupabaseStorageService.buildScopedPath(
            complexId: 'cmp_1',
            ownerUserId: 'usr_9',
            timestampUtc: ts,
            objectName: 'proof.jpg',
          ),
          'cmp_1/usr_9/2026/12/proof.jpg',
        );
        expect(
          SupabaseStorageService.buildScopedPath(
            complexId: 'cmp_1',
            timestampUtc: ts,
            objectName: 'patrol.jpg',
          ),
          'cmp_1/2026/12/patrol.jpg',
        );
      },
    );

    test(
      'submitPayment & capturePatrolPhoto saat offline mengantre opblob:// dan flush dengan UUID valid',
      () async {
        final repo = KomplekRepository.createPilotDemo(isDemoMode: false);
        final blobStore = InMemoryOfflinePhotoBlobStore();
        final flushedItems = <OfflineSyncItem>[];
        final blobSizesAtFlush = <int>[];

        repo.attachCloudSync(
          offlinePhotoBlobStore: blobStore,
          cloudOfflineFlusher: (item) async {
            flushedItems.add(item);
            final ref = item.payload['photoBlobRef'] as String?;
            if (ref != null) {
              final bytes = await blobStore.readBytes(ref);
              blobSizesAtFlush.add(bytes?.length ?? 0);
              await blobStore.delete(ref);
            }
            return const AppSuccess<void>(null);
          },
        );

        repo.syncQueue.setOnline(false);

        // 1. Offline citizen payment proof submission.
        final unpaidHouse = repo.houses.firstWhere(
          (h) => h.block == 'A' && h.number == '03',
        );
        final unpaidBill = repo.bills.firstWhere(
          (b) => b.houseId == unpaidHouse.id && b.status == BillStatus.unpaid,
        );
        final proofBytes = _distinctPhotoBytes(1);
        final payRes = repo.submitPayment(
          house: unpaidHouse,
          selectedMonths: <BillingMonth>[unpaidBill.month],
          bankAccountId: repo.bankAccounts.first.id,
          totalTransferIdr: 200000 + unpaidHouse.uniqueCode,
          rawOcrText: 'Transfer Berhasil Rp 200.003',
          proofImageBytes: proofBytes,
        );
        expect(payRes.isSuccess, isTrue);

        // 2. Offline guard patrol photo capture.
        final round = repo.patrolRounds.first;
        final cp = repo.checkpoints.last;
        final patrolBytes = _distinctPhotoBytes(2);
        final photoRes = repo.capturePatrolPhoto(
          roundId: round.id,
          checkpoint: cp,
          guardId: round.guardId,
          imageBytes: patrolBytes,
          latitude: cp.latitude,
          longitude: cp.longitude,
          gpsAccuracyMeters: 6.0,
          capturedAtWib: repo.nowWib.add(const Duration(seconds: 25)),
        );
        expect(photoRes.isSuccess, isTrue);
        expect(repo.syncQueue.pendingCount, 2);

        // Flush when back online -> both blobs readable & UUID-normalized.
        final flushRes = await repo.flushOfflineSync();
        expect(flushRes.isSuccess, isTrue);
        expect(flushRes.valueOrNull, 2);
        expect(repo.syncQueue.pendingCount, 0);
        expect(flushedItems.map((e) => e.type).toList(), <SyncOperationType>[
          SyncOperationType.paymentProof,
          SyncOperationType.patrolPhoto,
        ]);
        expect(blobSizesAtFlush, <int>[proofBytes.length, patrolBytes.length]);
        for (final item in flushedItems) {
          final normalized = SupabaseDataGateway.normalizeOperationUuid(
            item.clientOperationId,
          );
          expect(
            normalized,
            matches(
              RegExp(
                r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
              ),
            ),
          );
        }
      },
    );
  });

  group(
    'F3.7 & F5.8: Bukan saya PIN lock, notification action, & complex_directory',
    () {
      test(
        'reportUnauthorizedShiftCheckIn menghentikan shift aktif, mengunci PIN, dan memanggil RPC',
        () async {
          final repo = KomplekRepository.createPilotDemo(
            isDemoMode: false,
            clock: () => WibDateTime.wib(2026, 12, 7, 15, 38),
          );
          String? reportedAttendanceId;
          repo.attachCloudSync(
            onCloudUnauthorizedShiftReported: (attId) async {
              reportedAttendanceId = attId;
              return const AppSuccess<void>(null);
            },
          );

          final activeGuard = repo.currentGuardDisplayState();
          expect(activeGuard.guardName, isNotNull);
          final darto = repo.guards.firstWhere((g) => g.id == 'guard_darto');
          expect(repo.activeAttendanceFor(darto.id), isNotNull);

          final res = repo.reportUnauthorizedShiftCheckIn();
          expect(res.isSuccess, isTrue);
          await Future<void>.delayed(Duration.zero);

          expect(reportedAttendanceId, res.valueOrNull!.id);
          expect(repo.activeAttendanceFor(darto.id), isNull);
          expect(res.valueOrNull!.shiftFraction, 0);

          // Even the previously valid PIN ('123456') must now fail with PIN_LOCKED!
          final verifyAfterHijack = repo.pinAuthService.verifyPin(
            guardId: darto.id,
            enteredPin: '123456',
          );
          expect(verifyAfterHijack.isFailure, isTrue);
          expect(verifyAfterHijack.errorOrNull!.code, 'PIN_LOCKED');

          // Coordinator reset unlocks PIN with a brand-new 6-digit PIN.
          repo.pinAuthService.resetPinByCoordinator(
            guardId: darto.id,
            newPin: '739184',
          );
          expect(
            repo.pinAuthService
                .verifyPin(guardId: darto.id, enteredPin: '739184')
                .isSuccess,
            isTrue,
          );
        },
      );

      test(
        'PushNotificationService decodeNotificationPayload & action not_me memicu sanggahan shift',
        () async {
          final payload = PushNotificationService.encodeNotificationPayload(
            <String, dynamic>{
              'type': 'shift_started',
              'attendance_id': 'att-hijack-77',
            },
          );
          expect(payload, 'shift_started::att-hijack-77');

          final rpcTransport = _FakeRpcTransport();
          String? rpcReportedAtt;
          rpcTransport.handlers['report_unauthorized_shift_checkin'] =
              (params) async {
                rpcReportedAtt = params['p_attendance_id'] as String?;
                return <String, dynamic>{
                  'ok': true,
                  'attendance_id': rpcReportedAtt ?? 'att-hijack-77',
                  'guard_id': 'guard-1',
                  'pin_locked': true,
                };
              };

          final gateway = SupabaseRpcGateway(rpcTransport);
          final rpcRes = await gateway.reportUnauthorizedShiftCheckIn(
            attendanceId: 'att-hijack-77',
          );
          expect(rpcRes.isSuccess, isTrue);
          expect(rpcRes.valueOrNull!.pinLocked, isTrue);
          expect(rpcReportedAtt, 'att-hijack-77');

          final decoded = PushNotificationService.decodeNotificationPayload(
            payload,
          );
          expect(decoded.type, 'shift_started');
          expect(decoded.attendanceId, 'att-hijack-77');
        },
      );

      test(
        'lookupComplexServer (F5.8) membaca metadata server khusus maupun bersama',
        () async {
          final rpcTransport = _FakeRpcTransport();
          rpcTransport.handlers['lookup_complex_server'] = (params) async {
            final code = params['p_join_code'] as String?;
            if (code == 'DEDIC1') {
              return <String, dynamic>{
                'found': true,
                'join_code': 'DEDIC1',
                'complex_id': 'cmp-dedicated',
                'complex_name': 'Bukit Hijau',
                'supabase_url': 'https://bukithijau.supabase.co',
                'supabase_publishable_key': 'sb_publishable_xyz',
                'is_dedicated_server': true,
              };
            }
            return <String, dynamic>{'found': false};
          };

          final gateway = SupabaseRpcGateway(rpcTransport);
          final hit = await gateway.lookupComplexServer('dedic1');
          expect(hit.isSuccess, isTrue);
          expect(hit.valueOrNull!.found, isTrue);
          expect(hit.valueOrNull!.isDedicatedServer, isTrue);
          expect(
            hit.valueOrNull!.supabaseUrl,
            'https://bukithijau.supabase.co',
          );

          final miss = await gateway.lookupComplexServer('UNKNOWN');
          expect(miss.isSuccess, isTrue);
          expect(miss.valueOrNull!.found, isFalse);
        },
      );
    },
  );
}

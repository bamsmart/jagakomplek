import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/services/connectivity_monitor.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubRpcTransport implements SupabaseRpcTransport {
  final Map<String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>
  handlers =
      <String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>{};

  final List<String> calls = <String>[];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) {
    calls.add(functionName);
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
  ) async {
    calls.add(functionName);
    return const <Map<String, dynamic>>[];
  }
}

class _FixedRandom implements Random {
  _FixedRandom(this.value);
  final int value;

  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0.5;

  @override
  int nextInt(int max) => value.clamp(0, max - 1);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('TA-02: Incremental Realtime & Delta Sync', () {
    test(
      'sliceForTable & sliceFromServerName memetakan tabel ke slice tepat',
      () {
        expect(
          SupabaseDataGateway.sliceForTable('attendance'),
          SnapshotSlice.attendance,
        );
        expect(
          SupabaseDataGateway.sliceForTable('emergency_alerts'),
          SnapshotSlice.emergency,
        );
        expect(
          SupabaseDataGateway.sliceForTable('payments'),
          SnapshotSlice.paymentsAndBills,
        );
        expect(
          SupabaseDataGateway.sliceForTable('bills'),
          SnapshotSlice.paymentsAndBills,
        );
        expect(
          SupabaseDataGateway.sliceForTable('transactions'),
          SnapshotSlice.finance,
        );
        expect(
          SupabaseDataGateway.sliceForTable('patrol_rounds'),
          SnapshotSlice.patrol,
        );
        expect(
          SupabaseDataGateway.sliceForTable('houses'),
          SnapshotSlice.residents,
        );
        expect(
          SupabaseDataGateway.sliceForTable('shift_assignments'),
          SnapshotSlice.schedule,
        );
        expect(
          SupabaseDataGateway.sliceForTable('guards'),
          SnapshotSlice.governance,
        );
        expect(
          SupabaseDataGateway.sliceForTable('house_watches'),
          SnapshotSlice.houseWatch,
        );
        expect(
          SupabaseDataGateway.sliceForTable('announcements'),
          SnapshotSlice.community,
        );
        expect(SupabaseDataGateway.sliceForTable('unknown_table'), isNull);
        expect(
          SupabaseDataGateway.sliceFromServerName('houseWatch'),
          SnapshotSlice.houseWatch,
        );
      },
    );

    test('liveTablesForRole membatasi tabel sesuai peran pengguna', () {
      final wargaTables = SupabaseDataGateway.liveTablesForRole(
        primaryRole: 'warga',
        isCommittee: false,
        isPosDevice: false,
      );
      expect(wargaTables.contains('bills'), isTrue);
      expect(wargaTables.contains('registration_requests'), isFalse);
      expect(wargaTables.contains('transactions'), isFalse);
      expect(wargaTables.contains('shift_offers'), isFalse);

      final posTables = SupabaseDataGateway.liveTablesForRole(
        primaryRole: 'satpam',
        isCommittee: false,
        isPosDevice: true,
      );
      expect(posTables.contains('patrol_rounds'), isTrue);
      expect(posTables.contains('house_watches'), isTrue);
      expect(posTables.contains('bills'), isFalse);
      expect(posTables.contains('transactions'), isFalse);

      final committeeTables = SupabaseDataGateway.liveTablesForRole(
        primaryRole: 'warga',
        isCommittee: true,
        isPosDevice: false,
      );
      expect(committeeTables, SupabaseDataGateway.liveDataTables);
    });

    test(
      'Realtime attendance & emergency hanya memanggil 1 slice (bukan full snapshot) IN-PLACE',
      () async {
        const complexId = 'aaaaaaaa-1111-2222-3333-444444444444';
        final transport = _StubRpcTransport();
        transport.handlers['get_my_session_profile'] = (_) async =>
            <String, dynamic>{
              'has_active_complex': true,
              'complex_id': complexId,
              'complex_name': 'Komplek Melati',
              'join_code': 'MELATI',
              'user_id': 'u_pos',
              'full_name': 'HP Pos',
              'phone': '',
              'primary_role': 'satpam',
              'is_approved': true,
              'is_pos_device': true,
              'house_ids': const <String>[],
              'committee_roles': const <String>[],
            };

        var fullFetchCount = 0;
        final fetchedSlices = <SnapshotSlice>[];
        final liveCtrl = StreamController<ComplexLiveEvent>.broadcast();
        final monitor = ConnectivityMonitor(
          probeOverride: (_) async => true,
          offlinePollInterval: const Duration(hours: 1),
        );

        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(transport),
          fetchSnapshotOverride: (id) async {
            fullFetchCount++;
            return AppSuccess<RemoteComplexSnapshot>(
              RemoteComplexSnapshot(
                complexId: id,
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
                registrationRequests: const <Map<String, dynamic>>[],
                bankAccounts: const <Map<String, dynamic>>[],
                feeComponents: const <Map<String, dynamic>>[],
                guards: const <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'g_1',
                    'user_id': 'u_g1',
                    'guard_type': 'permanent',
                    'phone_mode': 'post_shared',
                    'is_active': true,
                  },
                ],
                users: const <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'u_g1',
                    'full_name': 'Pak Joko',
                    'phone': '081200000001',
                  },
                ],
                checkpoints: const <Map<String, dynamic>>[],
                announcements: const <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'ann_1',
                    'title': 'Kerja Bakti',
                    'body': 'Minggu pagi jam 07.00',
                    'published_at': '2026-12-10T01:00:00Z',
                  },
                ],
                complaints: const <Map<String, dynamic>>[],
                configurations: const <String, dynamic>{},
              ),
            );
          },
          fetchSliceOverride: (id, slice) async {
            fetchedSlices.add(slice);
            if (slice == SnapshotSlice.attendance) {
              return AppSuccess<RemoteComplexSlice>(
                RemoteComplexSlice(
                  slice: slice,
                  complexId: id,
                  attendances: <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': 'att_1',
                      'assignment_id': 'asg_1',
                      'guard_id': 'g_1',
                      'login_at': DateTime.now().toUtc().toIso8601String(),
                      'selfie_url': 'complex/selfie.jpg',
                    },
                  ],
                ),
              );
            }
            if (slice == SnapshotSlice.emergency) {
              return AppSuccess<RemoteComplexSlice>(
                RemoteComplexSlice(
                  slice: slice,
                  complexId: id,
                  emergencyAlerts: const <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': 'emg_1',
                      'house_id': 'h_a01',
                      'incident_type': 'kebakaran',
                      'status': 'sent',
                      'created_at': '2026-12-14T01:00:00Z',
                    },
                  ],
                ),
              );
            }
            return AppSuccess<RemoteComplexSlice>(
              RemoteComplexSlice(slice: slice, complexId: id),
            );
          },
          subscribeLiveEventsOverride: (_) => liveCtrl.stream,
          connectivityMonitor: monitor,
          realtimeDebounceDuration: Duration.zero,
          realtimeJitterMax: Duration.zero,
        );

        await session.hydrateActiveCloudComplex();
        final repoRef = session.repository;
        expect(fullFetchCount, 1);
        expect(repoRef.attendances, isEmpty);
        expect(repoRef.currentGuard, isNull);
        expect(repoRef.announcements.single.title, 'Kerja Bakti');

        // 1. Attendance event -> fetches ONLY attendance slice.
        liveCtrl.add(
          const ComplexLiveEvent(
            kind: ComplexLiveEventKind.activeGuardChanged,
            complexId: complexId,
            table: 'attendance',
            record: <String, dynamic>{'id': 'att_1'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(fullFetchCount, 1);
        expect(fetchedSlices, <SnapshotSlice>[SnapshotSlice.attendance]);
        expect(identical(session.repository, repoRef), isTrue);
        expect(repoRef.attendances.length, 1);
        expect(repoRef.currentGuard?.id, 'g_1');
        expect(repoRef.announcements.single.title, 'Kerja Bakti');

        // 2. Emergency event -> fetches ONLY emergency slice.
        liveCtrl.add(
          const ComplexLiveEvent(
            kind: ComplexLiveEventKind.emergencyChanged,
            complexId: complexId,
            table: 'emergency_alerts',
            record: <String, dynamic>{'id': 'emg_1'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(fullFetchCount, 1);
        expect(fetchedSlices, <SnapshotSlice>[
          SnapshotSlice.attendance,
          SnapshotSlice.emergency,
        ]);
        expect(
          repoRef.activeEmergencyAlert?.incidentType,
          EmergencyType.kebakaran,
        );
        expect(repoRef.activeEmergencyAlert?.houseLabel, 'A-01');

        await liveCtrl.close();
        session.dispose();
        monitor.dispose();
      },
    );

    test(
      'syncDeltaSinceLastSync memanggil get_changes_since dan hanya memuat slice berubah',
      () async {
        const complexId = 'bbbbbbbb-1111-2222-3333-444444444444';
        final transport = _StubRpcTransport();
        transport.handlers['get_my_session_profile'] = (_) async =>
            <String, dynamic>{
              'has_active_complex': true,
              'complex_id': complexId,
              'complex_name': 'Komplek Melati',
              'join_code': 'MELATI',
              'user_id': 'u_ketua',
              'full_name': 'Pak Ketua',
              'phone': '081233334444',
              'primary_role': 'warga',
              'is_approved': true,
              'house_ids': const <String>['h_a01'],
              'committee_roles': const <String>['ketua'],
            };

        var changedSlicesResponse = <String>['houseWatch'];
        transport.handlers['get_changes_since'] = (_) async =>
            <String, dynamic>{
              'server_time': '2026-12-14T12:00:00Z',
              'changed_tables': const <String>['house_watches'],
              'changed_slices': changedSlicesResponse,
            };

        var fullFetchCount = 0;
        final fetchedSlices = <SnapshotSlice>[];
        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(transport),
          fetchSnapshotOverride: (id) async {
            fullFetchCount++;
            return AppSuccess<RemoteComplexSnapshot>(
              RemoteComplexSnapshot(
                complexId: id,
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
                registrationRequests: const <Map<String, dynamic>>[],
                bankAccounts: const <Map<String, dynamic>>[],
                feeComponents: const <Map<String, dynamic>>[],
                guards: const <Map<String, dynamic>>[],
                checkpoints: const <Map<String, dynamic>>[],
                announcements: const <Map<String, dynamic>>[],
                complaints: const <Map<String, dynamic>>[],
                configurations: const <String, dynamic>{},
              ),
            );
          },
          fetchSliceOverride: (id, slice) async {
            fetchedSlices.add(slice);
            return AppSuccess<RemoteComplexSlice>(
              RemoteComplexSlice(
                slice: slice,
                complexId: id,
                houseWatches: const <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'hw_1',
                    'house_id': 'h_a01',
                    'start_date': '2026-12-15',
                    'end_date': '2026-12-20',
                    'status': 'active',
                    'emergency_contact': '0811112222',
                    'notes': 'Titip cek gerbang',
                  },
                ],
              ),
            );
          },
          realtimeDebounceDuration: Duration.zero,
          realtimeJitterMax: Duration.zero,
        );

        await session.hydrateActiveCloudComplex();
        expect(fullFetchCount, 1);
        expect(session.repository.entrustedHouses, isEmpty);

        // Delta sync with 1 changed slice -> 0 full fetches, 1 slice fetch.
        final delta1 = await session.syncDeltaSinceLastSync();
        expect(delta1.isSuccess, isTrue);
        expect(fullFetchCount, 1);
        expect(fetchedSlices, <SnapshotSlice>[SnapshotSlice.houseWatch]);
        expect(session.repository.entrustedHouses.length, 1);
        expect(session.repository.entrustedHouses.single.houseLabel, 'A-01');

        // Delta sync with no changes -> 0 slice fetches!
        changedSlicesResponse = const <String>[];
        final delta2 = await session.syncDeltaSinceLastSync();
        expect(delta2.isSuccess, isTrue);
        expect(fetchedSlices.length, 1);
        expect(
          transport.calls.where((c) => c == 'get_changes_since').length,
          3,
          reason: 'sekali untuk jam server saat muat penuh, dua kali delta',
        );

        session.dispose();
      },
    );

    test(
      'non-urgent Realtime event memakai jitter acak dalam batas 0..realtimeJitterMax',
      () async {
        const complexId = 'cccccccc-1111-2222-3333-444444444444';
        final transport = _StubRpcTransport();
        transport.handlers['get_my_session_profile'] = (_) async =>
            <String, dynamic>{
              'has_active_complex': true,
              'complex_id': complexId,
              'complex_name': 'Komplek Melati',
              'join_code': 'MELATI',
              'user_id': 'u_warga',
              'full_name': 'Bu Sari',
              'phone': '081233334444',
              'primary_role': 'warga',
              'is_approved': true,
              'house_ids': const <String>['h_a01'],
              'committee_roles': const <String>[],
            };

        final liveCtrl = StreamController<ComplexLiveEvent>.broadcast();
        final fetchedSlices = <SnapshotSlice>[];
        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(transport),
          fetchSnapshotOverride: (id) async =>
              AppSuccess<RemoteComplexSnapshot>(
                RemoteComplexSnapshot(
                  complexId: id,
                  houses: const <Map<String, dynamic>>[],
                  registrationRequests: const <Map<String, dynamic>>[],
                  bankAccounts: const <Map<String, dynamic>>[],
                  feeComponents: const <Map<String, dynamic>>[],
                  guards: const <Map<String, dynamic>>[],
                  checkpoints: const <Map<String, dynamic>>[],
                  announcements: const <Map<String, dynamic>>[],
                  complaints: const <Map<String, dynamic>>[],
                  configurations: const <String, dynamic>{},
                ),
              ),
          fetchSliceOverride: (id, slice) async {
            fetchedSlices.add(slice);
            return AppSuccess<RemoteComplexSlice>(
              RemoteComplexSlice(slice: slice, complexId: id),
            );
          },
          subscribeLiveEventsOverride: (_) => liveCtrl.stream,
          realtimeDebounceDuration: const Duration(milliseconds: 20),
          realtimeJitterMax: const Duration(milliseconds: 60),
          jitterRandom: _FixedRandom(60),
        );

        await session.hydrateActiveCloudComplex();
        liveCtrl.add(
          const ComplexLiveEvent(
            kind: ComplexLiveEventKind.dataChanged,
            complexId: complexId,
            table: 'announcements',
            record: <String, dynamic>{'id': 'ann_1'},
          ),
        );

        // Should not fire immediately (minRefreshGap or jitter holds it back).
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(fetchedSlices, isEmpty);

        await liveCtrl.close();
        session.dispose();
      },
    );
  });
}

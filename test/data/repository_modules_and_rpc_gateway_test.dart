import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/repositories/modules/repository_modules.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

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

  final List<({String fn, Map<String, dynamic> params})> calls =
      <({String fn, Map<String, dynamic> params})>[];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((fn: functionName, params: params));
    final handler = handlers[functionName];
    if (handler == null) {
      throw StateError('Unhandled RPC: $functionName');
    }
    return handler(params);
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((fn: functionName, params: params));
    final handler = listHandlers[functionName];
    if (handler == null) {
      throw StateError('Unhandled list RPC: $functionName');
    }
    return handler(params);
  }
}

void main() {
  group('KomplekRepositoryModules (F4.1)', () {
    test(
      'membungkus seluruh 6 modul repository tanpa mengubah perilaku lama',
      () {
        final repo = KomplekRepository.createNewComplex(
          complexName: 'Komplek Harmoni',
          founderName: 'Pak Ketua',
          founderBlock: 'A',
          founderNumber: '01',
        );
        final modules = KomplekRepositoryModules.inMemory(repo);

        // 1. Onboarding
        expect(modules.onboarding.joinCode, isNotEmpty);
        final inviteRes = modules.onboarding.createCommitteeInvite(
          CommitteePosition.bendahara,
        );
        expect(inviteRes.isSuccess, isTrue);

        // 2. Rumah & Warga
        expect(modules.rumahWarga.houses.length, 1);
        expect(modules.rumahWarga.findHouseByAddress('A', '01'), isNotNull);

        // 3. Iuran
        expect(modules.iuran.feeComponents, isNotEmpty);

        // 4. Satpam
        final guardRes = modules.onboarding.addGuardQuick(fullName: 'Pak Jaga');
        expect(guardRes.isSuccess, isTrue);
        expect(modules.satpam.guards.length, 1);

        // 5. Keuangan
        final snapshot = modules.keuangan.exportComplexSnapshotJson();
        expect(snapshot.isSuccess, isTrue);

        // 6. Komunitas
        final ann = modules.komunitas.publishAnnouncement(
          title: 'Kerja bakti',
          body: 'Minggu pagi pukul 07.00 WIB di pos satpam.',
          audienceLabel: 'Semua warga',
        );
        expect(ann.isSuccess, isTrue);
        expect(modules.komunitas.announcements.length, 1);
      },
    );
  });

  group('SupabaseRpcGateway & SupabaseErrorMapper (F4.2 / F4.12 / F10.1)', () {
    test(
      'createComplex & pairPosDevice mem-parsing respon RPC dengan aman',
      () async {
        final fake = _FakeRpcTransport();
        fake.handlers['create_complex'] = (_) async => <String, dynamic>{
          'complex_id': '11111111-1111-1111-1111-111111111111',
          'join_code': 'HARM99',
          'founder_user_id': '22222222-2222-2222-2222-222222222222',
        };
        fake.handlers['pair_pos_device'] = (_) async => <String, dynamic>{
          'pos_device_id': '33333333-3333-3333-3333-333333333333',
          'complex_id': '11111111-1111-1111-1111-111111111111',
          'complex_name': 'Komplek Harmoni',
        };

        final gateway = SupabaseRpcGateway(fake);

        final created = await gateway.createComplex(
          complexName: 'Komplek Harmoni',
          founderName: 'Pak Ketua',
        );
        expect(created.isSuccess, isTrue);
        expect(created.valueOrNull!.joinCode, 'HARM99');

        final paired = await gateway.pairPosDevice(
          code: 'ABCD1234',
          deviceFingerprint: 'fp-pos-1',
        );
        expect(paired.isSuccess, isTrue);
        expect(paired.valueOrNull!.complexName, 'Komplek Harmoni');
      },
    );

    test(
      'guardCheckIn mengembalikan AppFailure ramah saat PIN terkunci',
      () async {
        final fake = _FakeRpcTransport()
          ..handlers['guard_check_in'] = (_) async => <String, dynamic>{
            'ok': false,
            'code': 'PIN_LOCKED',
            'attempts': 5,
            'message': 'PIN salah 5 kali dan sekarang terkunci.',
          };

        final gateway = SupabaseRpcGateway(fake);
        final res = await gateway.guardCheckIn(
          guardId: 'g-1',
          pin: '000000',
          selfieUrl: 'selfie.jpg',
          lat: -6.2,
          lng: 106.8,
          clientOperationId: 'op-1',
        );
        expect(res.isFailure, isTrue);
        expect(res.errorOrNull!.code, 'PIN_LOCKED');
        expect(res.errorOrNull!.message, contains('terkunci'));
      },
    );

    test(
      'getSystemCapacityMetrics menghitung persentase kuota & warning >= 80%',
      () async {
        final fake = _FakeRpcTransport()
          ..handlers['get_system_capacity_metrics'] = (_) async =>
              <String, dynamic>{
                'db_size_bytes': 450000000,
                'db_free_limit_bytes': 524288000,
                'complex_count': 4,
                'active_users_count': 160,
                'pending_notifications': 2,
                'patrol_photos_unarchived': 1200,
              };

        final gateway = SupabaseRpcGateway(fake);
        final res = await gateway.getSystemCapacityMetrics();
        expect(res.isSuccess, isTrue);
        expect(res.valueOrNull!.isWarning80Percent, isTrue);
        expect(res.valueOrNull!.complexCount, 4);
      },
    );

    test(
      'SupabaseErrorMapper menerjemahkan kode error Postgres & jaringan ke bahasa awam',
      () {
        expect(
          SupabaseErrorMapper.map('SocketException: Failed host lookup').code,
          'NETWORK_OFFLINE',
        );
        expect(
          SupabaseErrorMapper.map(
            'PostgrestException(code: 42501, message: new row violates row-level security)',
          ).code,
          'FORBIDDEN',
        );
        expect(
          SupabaseErrorMapper.map('Exception: JWT expired (401)').code,
          'SESSION_EXPIRED',
        );
        expect(
          SupabaseErrorMapper.map('Exception: PAIR_CODE_EXPIRED').code,
          'PAIR_CODE_EXPIRED',
        );
        // 0026: bukti ganda dari HP lain ditolak permanen (tidak diulang).
        final alreadySubmitted = SupabaseErrorMapper.map(
          'PostgrestException(message: ALREADY_SUBMITTED, code: P0001)',
        );
        expect(alreadySubmitted.code, 'ALREADY_SUBMITTED');
        expect(OfflineSyncQueue.isPermanentError(alreadySubmitted), isTrue);
      },
    );

    test(
      'myComplexes mem-parsing daftar komplek keanggotaan dari RPC',
      () async {
        final fake = _FakeRpcTransport();
        fake.listHandlers['my_complexes'] = (_) async => <Map<String, dynamic>>[
          <String, dynamic>{
            'complex_id': '11111111-1111-1111-1111-111111111111',
            'complex_name': 'Komplek Harmoni',
            'is_active_choice': true,
          },
        ];

        final gateway = SupabaseRpcGateway(fake);
        final res = await gateway.myComplexes();
        expect(res.isSuccess, isTrue);
        expect(res.valueOrNull!.length, 1);
        expect(res.valueOrNull!.first.complexName, 'Komplek Harmoni');
        expect(res.valueOrNull!.first.isActiveChoice, isTrue);
      },
    );

    test(
      'onboarding RPCs (createCommitteeInvite, submitRegistrationV2, addGuardQuick, resetGuardPin) berjalan aman',
      () async {
        final fake = _FakeRpcTransport();
        Map<String, dynamic>? inviteParams;
        fake.handlers['create_committee_invite'] = (params) async {
          inviteParams = params;
          return <String, dynamic>{'value': 'ABCD1234'};
        };
        fake.handlers['submit_registration_v2'] = (_) async =>
            <String, dynamic>{'error': 'COMPLEX_NOT_FOUND'};
        fake.handlers['add_guard_quick'] = (_) async => <String, dynamic>{
          'guard_id': 'guard-1',
          'initial_pin': '482917',
          'invite_code': null,
        };
        fake.handlers['reset_guard_pin'] = (_) async => <String, dynamic>{
          'value': '739154',
        };

        final gateway = SupabaseRpcGateway(fake);

        final invite = await gateway.createCommitteeInvite(
          'bendahara',
          targetEmail: ' Rina@Example.com ',
        );
        expect(invite.valueOrNull, 'ABCD1234');
        expect(inviteParams?['p_target_email'], 'Rina@Example.com');

        final reg = await gateway.submitRegistrationV2(
          joinCode: 'SALAH1',
          fullName: 'Pak Hendro',
          phone: '081288990011',
          block: 'A',
          number: '12',
          memberType: 'owner',
          houseRented: false,
        );
        expect(reg.isFailure, isTrue);
        expect(reg.errorOrNull!.code, 'COMPLEX_NOT_FOUND');

        final guard = await gateway.addGuardQuick(fullName: 'Pak Joko');
        expect(guard.isSuccess, isTrue);
        expect(guard.valueOrNull!.initialPin, '482917');

        final resetPin = await gateway.resetGuardPin('guard-1');
        expect(resetPin.isSuccess, isTrue);
        expect(resetPin.valueOrNull, '739154');
      },
    );
  });
}

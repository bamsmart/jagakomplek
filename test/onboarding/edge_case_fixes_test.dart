// Celah dari analisis edge case (Desember 2026): rute setelah masuk Google
// tidak boleh melompati persetujuan atau peran, keluar akun membersihkan
// pilihan orang sebelumnya, dan jam shift wajib bersambung.
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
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
    if (fn == null) throw StateError('No RPC handler for $functionName');
    return fn(params);
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

const String _complexId = 'abababab-1111-2222-3333-444444444444';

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

AppSession _session({
  bool hasComplex = true,
  bool approved = true,
  List<String> committeeRoles = const <String>[],
  String primaryRole = 'warga',
}) {
  final transport = _StubRpcTransport();
  transport.handlers['get_my_session_profile'] = (_) async => <String, dynamic>{
    'has_active_complex': hasComplex,
    'is_pos_device': false,
    if (hasComplex) ...<String, dynamic>{
      'complex_id': _complexId,
      'complex_name': 'Perumahan Cendana',
      'join_code': 'CENDAN',
      'user_id': 'u_ketua',
      'full_name': 'Pak Arman',
      'phone': '081233334444',
      'primary_role': primaryRole,
      'is_approved': approved,
      'house_ids': <String>['h_a01'],
      'committee_roles': committeeRoles,
    },
  };
  return AppSession(
    SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
    rpcGatewayOverride: SupabaseRpcGateway(transport),
    fetchSnapshotOverride: (id) async =>
        AppSuccess<RemoteComplexSnapshot>(_sampleSnapshot(id)),
    realtimeDebounceDuration: Duration.zero,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Rute yang diminta sebelum masuk Google', () {
    test('warga yang masih menunggu persetujuan tidak bisa melompat ke '
        'tagihan lewat link', () async {
      final session = _session(approved: false)
        ..postLoginIntent = AppRoute.wargaTagihan;
      await session.hydrateActiveCloudComplex();
      expect(session.initialRoute, AppRoute.wargaMenunggu);
      expect(session.postLoginIntent, isNull);
    });

    test('warga biasa tidak diarahkan ke layar pengurus', () async {
      final session = _session()..postLoginIntent = AppRoute.pengurusDashboard;
      await session.hydrateActiveCloudComplex();
      expect(session.initialRoute, AppRoute.wargaHome);
    });

    test('pengurus tetap dibawa ke layar pengurus yang diminta', () async {
      final session = _session(committeeRoles: const <String>['ketua'])
        ..postLoginIntent = AppRoute.pengurusPersiapan;
      await session.hydrateActiveCloudComplex();
      expect(session.initialRoute, AppRoute.pengurusPersiapan);
    });

    test(
      'anggota komplek tidak dikembalikan ke "Baru pertama kali?"',
      () async {
        final session = _session()..postLoginIntent = AppRoute.startChoice;
        await session.hydrateActiveCloudComplex();
        expect(session.initialRoute, AppRoute.wargaHome);
      },
    );

    test('akun tanpa komplek tidak dibawa ke layar di dalam komplek', () async {
      final session = _session(hasComplex: false)
        ..postLoginIntent = AppRoute.wargaTagihan;
      await session.hydrateActiveCloudComplex();
      expect(session.initialRoute, AppRoute.startChoice);
    });

    test('keluar akun menghapus pilihan dan jawaban undangan akun '
        'sebelumnya', () async {
      final session = _session()
        ..postLoginIntent = AppRoute.joinInvite
        ..inviteAcceptedBeforeSignIn = true;
      await session.signOutCloud();
      expect(session.postLoginIntent, isNull);
      expect(session.inviteAcceptedBeforeSignIn, isFalse);
    });
  });

  group('Jam shift wajib bersambung', () {
    ShiftConfig shift(ShiftCode code, int start, int end) => ShiftConfig(
      code: code,
      label: ShiftConfig.labelFor(code),
      startHour: start,
      endHour: end,
    );

    test('total 24 jam tetapi tumpang tindih ditolak', () {
      expect(
        ShiftConfig.validatePlan(<ShiftConfig>[
          shift(ShiftCode.pagi, 6, 14),
          shift(ShiftCode.siang, 6, 14),
          shift(ShiftCode.malam, 14, 22),
        ]),
        isNotNull,
      );
    });

    test('total 24 jam tetapi ada jam kosong ditolak', () {
      expect(
        ShiftConfig.validatePlan(<ShiftConfig>[
          shift(ShiftCode.pagi, 6, 14),
          shift(ShiftCode.siang, 15, 23),
          shift(ShiftCode.malam, 23, 6),
        ]),
        isNotNull,
      );
    });

    test('shift bersambung melewati tengah malam diterima', () {
      expect(
        ShiftConfig.validatePlan(
          ShiftConfig.planFromStarts(const <int>[7, 15, 23]),
        ),
        isNull,
      );
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/server_clock.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ServerTransport implements SupabaseRpcTransport {
  _ServerTransport(this.serverUtc);

  DateTime? serverUtc;
  final List<DateTime> since = <DateTime>[];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async => switch (functionName) {
    'get_my_session_profile' => <String, dynamic>{
      'has_active_complex': true,
      'complex_id': 'dddddddd-1111-2222-3333-444444444444',
      'complex_name': 'Komplek Uji',
      'join_code': 'UJI',
      'user_id': 'u_ketua',
      'full_name': 'Pak Ketua',
      'phone': '081233334444',
      'primary_role': 'warga',
      'is_approved': true,
      'house_ids': const <String>[],
      'committee_roles': const <String>['ketua'],
    },
    'get_changes_since' => () {
      since.add(DateTime.parse(params['p_since'] as String).toUtc());
      return <String, dynamic>{
        'server_time': ?serverUtc?.toIso8601String(),
        'changed_tables': const <String>[],
        'changed_slices': const <String>[],
      };
    }(),
    _ => throw StateError('No RPC handler for $functionName'),
  };

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

AppSession _session(_ServerTransport transport) => AppSession(
  SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
  rpcGatewayOverride: SupabaseRpcGateway(transport),
  fetchSnapshotOverride: (id) async => AppSuccess<RemoteComplexSnapshot>(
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
);

void _expectNear(DateTime actual, DateTime expected) => expect(
  actual.difference(expected).abs(),
  lessThan(const Duration(seconds: 30)),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ServerClock.reset();
  });
  tearDown(ServerClock.reset);

  test('selisih kecil memakai jam HP, selisih besar memakai jam server', () {
    ServerClock.sync(DateTime.now().add(const Duration(seconds: 90)));
    expect(ServerClock.isDeviceClockWrong, isFalse);

    final server = DateTime.now().toUtc().subtract(const Duration(hours: 5));
    ServerClock.sync(server);
    expect(ServerClock.isDeviceClockWrong, isTrue);
    _expectNear(ServerClock.nowUtc(), server);
    _expectNear(ServerClock.nowWib(), WibDateTime.toWib(server));

    // Jam HP sudah dibetulkan: koreksi lama tidak boleh tertinggal.
    ServerClock.sync(DateTime.now());
    expect(ServerClock.isDeviceClockWrong, isFalse);
  });

  test('HP yang jamnya salah tetap memakai jam server setelah data dimuat, '
      'untuk jam foto patroli dan titik sinkron', () async {
    final server = DateTime.now().toUtc().subtract(const Duration(hours: 5));
    final transport = _ServerTransport(server);
    final session = _session(transport);
    addTearDown(session.dispose);

    await session.hydrateActiveCloudComplex();
    _expectNear(session.repository.nowWib, WibDateTime.toWib(server));

    await session.syncDeltaSinceLastSync();
    // Bukan jam HP: kalau tidak, perubahan 5 jam terakhir terlewat.
    _expectNear(transport.since.last, server);
  });

  test('server tanpa server_time tidak mengubah koreksi yang ada', () async {
    final server = DateTime.now().toUtc().add(const Duration(hours: 3));
    ServerClock.sync(server);
    final session = _session(_ServerTransport(null));
    addTearDown(session.dispose);

    await session.hydrateActiveCloudComplex();
    _expectNear(ServerClock.nowUtc(), server);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/services/client_error_reporter.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

class _RecordingRpcTransport implements SupabaseRpcTransport {
  final List<({String fn, Map<String, dynamic> params})> calls =
      <({String fn, Map<String, dynamic> params})>[];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((fn: functionName, params: params));
    return const <String, dynamic>{'ok': true};
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

void main() {
  group('PushRouteResolver (F6.6)', () {
    test('memetakan payload notifikasi FCM ke rute layar yang tepat', () {
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'channel': PushChannels.darurat,
        }),
        AppRoute.wargaDarurat,
      );
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'type': 'payment_verified',
        }),
        AppRoute.wargaRiwayatBayar,
      );
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'type': 'patrol_late',
        }),
        AppRoute.satpamPatroli,
      );
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'type': 'shift_started',
        }),
        AppRoute.satpamJadwal,
      );
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'type': 'announcement',
        }),
        AppRoute.wargaPengumuman,
      );
      expect(PushRouteResolver.resolveRoute(const <String, dynamic>{}), isNull);
    });
  });

  group('ClientErrorReporter & UU PDP Account Deletion (F10.8 / F10.10)', () {
    test(
      'menahan duplikasi error cepat dalam 10 detik agar tidak spam server',
      () async {
        final transport = _RecordingRpcTransport();
        var now = DateTime.utc(2026, 12, 9, 7);
        final reporter = ClientErrorReporter(
          rpcGateway: SupabaseRpcGateway(transport),
          clock: () => now,
        );

        await reporter.report(error: StateError('Boom'), route: '/warga');
        await reporter.report(error: StateError('Boom'), route: '/warga');
        expect(transport.calls.length, 1);

        now = now.add(const Duration(seconds: 15));
        await reporter.report(error: StateError('Boom'), route: '/warga');
        expect(transport.calls.length, 2);
        expect(transport.calls.first.fn, 'log_client_error');
      },
    );

    test(
      'requestAccountDeletion memanggil RPC request_account_deletion',
      () async {
        final transport = _RecordingRpcTransport();
        final gateway = SupabaseRpcGateway(transport);
        final res = await gateway.requestAccountDeletion();
        expect(res.isSuccess, isTrue);
        expect(transport.calls.single.fn, 'request_account_deletion');
      },
    );
  });
}

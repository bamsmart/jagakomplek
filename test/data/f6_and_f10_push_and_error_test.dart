import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/services/client_error_reporter.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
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
          'type': 'payment_submitted',
        }),
        AppRoute.pengurusDashboard,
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
          'type': 'shift_assigned',
        }),
        AppRoute.satpamJadwal,
      );
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'type': 'registration_submitted',
        }),
        AppRoute.pengurusDashboard,
      );
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'type': 'phone_change_requested',
        }),
        AppRoute.pengurusDashboard,
      );
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'type': 'registration_approved',
        }),
        AppRoute.wargaHome,
      );
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'type': 'registration_rejected',
        }),
        AppRoute.wargaMenunggu,
      );
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'type': 'rating_reminder',
        }),
        AppRoute.wargaRating,
      );
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'type': 'announcement',
        }),
        AppRoute.wargaPengumuman,
      );
      expect(PushRouteResolver.resolveRoute(const <String, dynamic>{}), isNull);
    });

    test(
      'resolveForUser menyesuaikan rute agar tidak jatuh ke unauthorized',
      () {
        const guardUser = UserAccount(
          id: 'g-1',
          complexId: 'cx-1',
          fullName: 'Pak Slamet',
          phone: '08123456789',
          primaryRole: AppRole.satpam,
        );
        const committeeUser = UserAccount(
          id: 'c-1',
          complexId: 'cx-1',
          fullName: 'Pak Ketua',
          phone: '08123456788',
          primaryRole: AppRole.warga,
          committeePositions: <CommitteePosition>[CommitteePosition.ketua],
        );
        const residentUser = UserAccount(
          id: 'w-1',
          complexId: 'cx-1',
          fullName: 'Bu Sari',
          phone: '08123456787',
          primaryRole: AppRole.warga,
        );

        expect(
          PushRouteResolver.resolveForUser(
            AppRoute.wargaDarurat,
            user: guardUser,
            isDemoMode: false,
            hasActiveGuard: true,
          ),
          AppRoute.satpamDarurat,
        );
        expect(
          PushRouteResolver.resolveForUser(
            AppRoute.satpamPatroli,
            user: committeeUser,
            isDemoMode: false,
          ),
          AppRoute.pengurusDashboard,
        );
        expect(
          PushRouteResolver.resolveForUser(
            AppRoute.pengurusDashboard,
            user: residentUser,
            isDemoMode: false,
          ),
          AppRoute.wargaHome,
        );
        expect(
          PushRouteResolver.resolveForUser(
            AppRoute.wargaPengumuman,
            user: residentUser,
            isDemoMode: false,
          ),
          AppRoute.wargaPengumuman,
        );
      },
    );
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

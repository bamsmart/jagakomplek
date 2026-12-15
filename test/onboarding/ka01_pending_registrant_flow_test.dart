import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/ui/features/warga/warga_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Ka01FakeRpcTransport implements SupabaseRpcTransport {
  final Map<String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>
  handlers =
      <String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>{};
  final List<(String, Map<String, dynamic>)> calls =
      <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((functionName, params));
    final fn = handlers[functionName];
    if (fn == null) return <String, dynamic>{};
    return fn(params);
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('KA-01: alur warga menunggu & ditolak', () {
    test(
      'hydrateActiveCloudComplex mengarahkan profil pending ke wargaMenunggu tanpa fetchSnapshot',
      () async {
        final rpc = _Ka01FakeRpcTransport();
        rpc.handlers['get_my_session_profile'] = (_) async => <String, dynamic>{
          'has_active_complex': false,
          'is_pos_device': false,
          'registration_status': 'pending',
          'registration_request_id': 'req-1',
          'registration_complex_id': 'cx-1',
          'registration_complex_name': 'Komplek Mawar',
          'registration_join_code': 'MAWAR123',
          'registration_block': 'B',
          'registration_number': '7',
          'registration_member_type': 'owner',
          'registration_house_status': 'occupied',
        };

        var snapshotCalled = false;
        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(rpc),
          fetchSnapshotOverride: (_) async {
            snapshotCalled = true;
            return const AppFailure<RemoteComplexSnapshot>(
              AppException(code: 'UNEXPECTED', message: 'Should not fetch'),
            );
          },
          realtimeDebounceDuration: Duration.zero,
        );
        addTearDown(session.dispose);

        final res = await session.hydrateActiveCloudComplex();
        expect(res.isSuccess, isTrue);
        expect(snapshotCalled, isFalse);
        expect(session.initialRoute, AppRoute.wargaMenunggu);
        expect(session.activeJoinCode, 'MAWAR123');
        expect(
          session.pendingOrRejectedRegistration?.status,
          RemoteRegistrationStatus.pending,
        );
      },
    );

    test(
      'hydrateActiveCloudComplex mengarahkan profil rejected ke wargaMenunggu dengan alasan penolakan',
      () async {
        final rpc = _Ka01FakeRpcTransport();
        rpc.handlers['get_my_session_profile'] = (_) async => <String, dynamic>{
          'has_active_complex': false,
          'is_pos_device': false,
          'registration_status': 'rejected',
          'registration_request_id': 'req-2',
          'registration_complex_id': 'cx-1',
          'registration_complex_name': 'Komplek Mawar',
          'registration_join_code': 'MAWAR123',
          'registration_block': 'B',
          'registration_number': '7',
          'registration_member_type': 'owner',
          'registration_house_status': 'occupied',
          'registration_rejection_note': 'Blok tidak sesuai',
        };

        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(rpc),
          realtimeDebounceDuration: Duration.zero,
        );
        addTearDown(session.dispose);

        final res = await session.hydrateActiveCloudComplex();
        expect(res.isSuccess, isTrue);
        expect(session.initialRoute, AppRoute.wargaMenunggu);
        expect(
          session.pendingOrRejectedRegistration?.status,
          RemoteRegistrationStatus.rejected,
        );
        expect(
          session.pendingOrRejectedRegistration?.rejectionNote,
          'Blok tidak sesuai',
        );
      },
    );

    testWidgets(
      'PendingApprovalView menampilkan aksi batalkan pendaftaran dan memanggil cancel_my_registration setelah konfirmasi',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final rpc = _Ka01FakeRpcTransport();
        rpc.handlers['get_my_onboarding_state'] = (_) async =>
            <String, dynamic>{
              'registration': <String, dynamic>{
                'request_id': 'req-pending-1',
                'status': 'pending',
                'complex_name': 'Komplek Mawar',
                'join_code': 'MAWAR123',
                'block': 'B',
                'number': '7',
                'member_type': 'owner',
                'house_status': 'occupied',
              },
              'is_approved': false,
              'has_house': false,
              'profile_completed': false,
            };
        rpc.handlers['cancel_my_registration'] = (_) async => <String, dynamic>{
          'request_id': 'req-pending-1',
          'status': 'cancelled',
        };

        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(rpc),
          realtimeDebounceDuration: Duration.zero,
        );
        addTearDown(session.dispose);
        final nav = AppNavigationController(
          initialRoute: AppRoute.wargaMenunggu,
        );

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            home: AppSessionScope(
              session: session,
              child: PendingApprovalView(
                repository: session.repository,
                nav: nav,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Komplek Mawar'), findsOneWidget);
        final cancelBtn = find.byKey(
          const ValueKey<String>('registration_cancel_btn'),
        );
        expect(cancelBtn, findsOneWidget);

        await tester.ensureVisible(cancelBtn);
        await tester.tap(cancelBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('registration_cancel_dialog')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('dialog_close_btn')),
          findsWidgets,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('registration_cancel_confirm_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          rpc.calls.any(
            (c) =>
                c.$1 == 'cancel_my_registration' &&
                c.$2['p_registration_id'] == 'req-pending-1',
          ),
          isTrue,
        );
        expect(nav.currentRoute, AppRoute.startChoice);
      },
    );
  });
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/onboarding/session_loading_view.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRpcTransport implements SupabaseRpcTransport {
  final Map<String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>
  handlers =
      <String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>{};
  final Map<String, int> calls = <String, int>{};
  final Map<String, Map<String, dynamic>> lastParams =
      <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) {
    calls[functionName] = (calls[functionName] ?? 0) + 1;
    lastParams[functionName] = params;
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
  ) async {
    calls[functionName] = (calls[functionName] ?? 0) + 1;
    return const <Map<String, dynamic>>[];
  }
}

AppSession _sessionWithoutComplex(_FakeRpcTransport rpc) {
  rpc.handlers['get_my_session_profile'] = (_) async => <String, dynamic>{
    'has_active_complex': false,
    'is_pos_device': false,
  };
  return AppSession(
    SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
    rpcGatewayOverride: SupabaseRpcGateway(rpc),
    realtimeDebounceDuration: Duration.zero,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Tahap 1.1: layar Memuat & satu penentu rute', () {
    test('rute /memuat terdaftar, publik, dan dianggap beranda', () {
      expect(AppRoute.fromPath('/memuat'), AppRoute.loading);
      expect(AppRoute.isPublicRoute(AppRoute.loading), isTrue);
      expect(AppRoute.isPublicRoute(AppRoute.login), isTrue);
      expect(AppRoute.isPublicRoute(AppRoute.satpamMasukShift), isTrue);
      expect(AppRoute.isPublicRoute(AppRoute.createComplex), isFalse);
      expect(AppRoute.isPublicRoute(AppRoute.wargaHome), isFalse);
      final nav = AppNavigationController(initialRoute: AppRoute.loading);
      expect(nav.isHomeRoute, isTrue);
      expect(nav.hasCustomInitialRoute, isTrue);
    });

    test('akun tanpa komplek masuk ke "Baru pertama kali?" (Buat/Gabung), '
        'bukan langsung ke Buat komplek', () async {
      final rpc = _FakeRpcTransport();
      final session = _sessionWithoutComplex(rpc);
      final res = await session.hydrateActiveCloudComplex();
      expect(res.isSuccess, isTrue);
      expect(session.initialRoute, AppRoute.startChoice);
    });

    test(
      'pilihan sebelum masuk Google dipakai sekali setelah sesi pulih',
      () async {
        final rpc = _FakeRpcTransport();
        final session = _sessionWithoutComplex(rpc)
          ..postLoginIntent = AppRoute.createComplex;
        await session.hydrateActiveCloudComplex();
        expect(session.initialRoute, AppRoute.createComplex);
        expect(session.postLoginIntent, isNull);

        // Dipakai sekali saja: pemulihan berikutnya ke "Baru pertama kali?".
        session.openComplex(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          initialRoute: AppRoute.wargaHome,
        );
        await session.hydrateActiveCloudComplex();
        expect(session.initialRoute, AppRoute.startChoice);
      },
    );

    test(
      'link undangan yang dibuka sebelum masuk diarahkan ke Gabung',
      () async {
        final rpc = _FakeRpcTransport();
        final session = _sessionWithoutComplex(rpc)
          ..pendingInviteCode = 'ABCD1234';
        await session.hydrateActiveCloudComplex();
        expect(session.initialRoute, AppRoute.joinInvite);
      },
    );

    test(
      'restoreCloudSession single-flight: dua pemanggil berbagi satu proses',
      () async {
        final rpc = _FakeRpcTransport();
        final gate = Completer<void>();
        rpc.handlers['get_my_session_profile'] = (_) async {
          await gate.future;
          return <String, dynamic>{
            'has_active_complex': false,
            'is_pos_device': false,
          };
        };
        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(rpc),
          realtimeDebounceDuration: Duration.zero,
        );
        final a = session.restoreCloudSession();
        final b = session.restoreCloudSession();
        expect(identical(a, b), isTrue);
        expect(session.isRestoringCloudSession, isTrue);
        gate.complete();
        await Future.wait(<Future<Object?>>[a, b]);
        expect(session.isRestoringCloudSession, isFalse);
        expect(rpc.calls['get_my_session_profile'], 1);
        expect(session.restoreError, isNull);
      },
    );

    test(
      'gagal memuat profil tercatat sebagai restoreError untuk dicoba lagi',
      () async {
        final rpc = _FakeRpcTransport();
        rpc.handlers['get_my_session_profile'] = (_) async =>
            throw Exception('FORBIDDEN');
        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(rpc),
          realtimeDebounceDuration: Duration.zero,
        );
        final res = await session.restoreCloudSession();
        expect(res.isFailure, isTrue);
        expect(session.restoreError?.code, 'FORBIDDEN');
      },
    );

    testWidgets('layar Memuat menampilkan Coba lagi saat pemulihan gagal', (
      WidgetTester tester,
    ) async {
      final rpc = _FakeRpcTransport();
      rpc.handlers['get_my_session_profile'] = (_) async =>
          throw Exception('FORBIDDEN');
      final session = AppSession(
        SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
        rpcGatewayOverride: SupabaseRpcGateway(rpc),
        realtimeDebounceDuration: Duration.zero,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AppSessionScope(
            session: session,
            child: SessionLoadingView(
              nav: AppNavigationController(initialRoute: AppRoute.loading),
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(
        find.byKey(const ValueKey<String>('session_loading_retry_btn')),
        findsOneWidget,
      );
      expect(find.text('Data belum bisa dimuat'), findsOneWidget);
      expect(rpc.calls['get_my_session_profile'], 1);

      await tester.tap(
        find.byKey(const ValueKey<String>('session_loading_retry_btn')),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(rpc.calls['get_my_session_profile'], 2);
      await tester.pump(SessionLoadingView.slowAfter);
    });
  });

  group('Tahap 1.3–1.4: buat komplek v2', () {
    test(
      'createComplexWithHouse mengirim rumah, rekening & kunci idempoten',
      () async {
        final rpc = _FakeRpcTransport();
        rpc.handlers['create_complex_v2'] = (_) async => <String, dynamic>{
          'complex_id': '11111111-1111-1111-1111-111111111111',
          'join_code': 'GRIYA1',
          'founder_user_id': '22222222-2222-2222-2222-222222222222',
          'house_id': '33333333-3333-3333-3333-333333333333',
        };
        final res = await SupabaseRpcGateway(rpc).createComplexWithHouse(
          complexName: 'Griya Asri',
          founderName: 'Ibu Ratna',
          founderPhone: '081234567890',
          houseBlock: 'B',
          houseNumber: '7',
          houseRented: true,
          bankName: 'BCA',
          bankAccountNumber: '1234567890',
          bankAccountHolder: 'Ratna Dewi',
          securityFeeIdr: 100000,
          cleaningFeeIdr: 50000,
          clientOperationId: 'cx_test_1',
        );
        expect(res.isSuccess, isTrue);
        expect(
          res.valueOrNull!.founderHouseId,
          '33333333-3333-3333-3333-333333333333',
        );
        final sent = rpc.lastParams['create_complex_v2']!;
        expect(sent['p_house_status'], 'rented');
        expect(sent['p_bank_account_number'], '1234567890');
        expect(sent['p_client_op_id'], 'cx_test_1');
        expect(sent['p_founder_phone'], '081234567890');
      },
    );

    test('pesan error form dari server berbahasa awam', () async {
      final rpc = _FakeRpcTransport();
      rpc.handlers['create_complex_v2'] = (_) async =>
          throw Exception('P0001: INVALID_ACCOUNT');
      final res = await SupabaseRpcGateway(rpc).createComplexWithHouse(
        complexName: 'Griya Asri',
        founderName: 'Ibu Ratna',
        founderPhone: '081234567890',
        houseBlock: 'B',
        houseNumber: '7',
        houseRented: false,
        bankName: 'BCA',
        bankAccountNumber: '12',
        bankAccountHolder: 'Ratna',
        securityFeeIdr: 100000,
        cleaningFeeIdr: 0,
        clientOperationId: 'cx_test_2',
      );
      expect(res, isA<AppFailure<RemoteCreatedComplex>>());
      expect(res.errorOrNull!.code, 'INVALID_ACCOUNT');
      expect(res.errorOrNull!.message, contains('6 sampai 20'));
    });

    test('komplek lokal: rumah ketua disewakan & tagihan mulai bulan ini', () {
      final repo = KomplekRepository.createNewComplex(
        complexName: 'Griya Asri',
        founderName: 'Ibu Ratna',
        founderBlock: 'B',
        founderNumber: '7',
        founderHouseRented: true,
        clock: () => WibDateTime.wib(2027, 3, 20, 9),
      );
      expect(repo.houses.single.status, HouseStatus.rented);
      final months = repo.bills.map((b) => b.month).toSet();
      expect(months, contains(const BillingMonth(2027, 3)));
    });
  });
}

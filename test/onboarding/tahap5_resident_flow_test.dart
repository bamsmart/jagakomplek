import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/warga/warga_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRpcTransport implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> lastParams =
      <String, Map<String, dynamic>>{};
  final Map<String, Map<String, dynamic>> responses =
      <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastParams[functionName] = params;
    return responses[functionName] ?? <String, dynamic>{};
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

KomplekRepository _newComplex() => KomplekRepository.createNewComplex(
  complexName: 'Griya Asri',
  founderName: 'Ibu Ratna',
  founderBlock: 'B',
  founderNumber: '7',
  clock: () => WibDateTime.wib(2026, 12, 10, 9),
);

Future<(AppSession, AppNavigationController)> _pump(
  WidgetTester tester,
  _FakeRpcTransport rpc,
  Widget Function(KomplekRepository, AppNavigationController) build, {
  AppRoute initialRoute = AppRoute.wargaMenunggu,
}) async {
  await tester.binding.setSurfaceSize(const Size(390, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final session = AppSession(
    SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
    rpcGatewayOverride: SupabaseRpcGateway(rpc),
    realtimeDebounceDuration: Duration.zero,
  );
  final nav = AppNavigationController(initialRoute: initialRoute);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      home: AppSessionScope(
        session: session,
        child: build(session.repository, nav),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (session, nav);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Tahap 5.1-5.3: daftar dan persetujuan', () {
    test('RPC daftar v2 mengirim status rumah', () async {
      final rpc = _FakeRpcTransport()
        ..responses['submit_registration_v2'] = <String, dynamic>{
          'request_id': 'r1',
          'owner_conflict': true,
        };
      final res = await SupabaseRpcGateway(rpc).submitRegistrationV2(
        joinCode: 'ABC123',
        fullName: 'Bu Sari',
        phone: '081299990000',
        block: 'B',
        number: '2',
        memberType: 'tenant',
        houseRented: true,
      );
      expect(res.valueOrNull!.ownerConflict, isTrue);
      expect(
        rpc.lastParams['submit_registration_v2']!['p_house_status'],
        'rented',
      );
    });

    test('penolakan wajib beralasan; disewa menjadikan rumah disewa', () {
      final repo = _newComplex();
      final reject = repo
          .submitResidentRegistrationByAddress(
            fullName: 'Pak Hendro',
            phone: '081234567890',
            block: 'C',
            number: '3',
            memberType: HouseMemberType.owner,
          )
          .valueOrNull!;
      expect(
        repo
            .reviewResidentRegistration(requestId: reject.id, approve: false)
            .errorOrNull!
            .code,
        'REJECT_REASON_REQUIRED',
      );
      expect(
        repo
            .reviewResidentRegistration(
              requestId: reject.id,
              approve: false,
              rejectionNote: 'Nomor rumah salah, cek lagi.',
            )
            .isSuccess,
        isTrue,
      );

      final rented = repo
          .submitResidentRegistrationByAddress(
            fullName: 'Bu Wati',
            phone: '081234567891',
            block: 'C',
            number: '4',
            memberType: HouseMemberType.owner,
            houseRented: true,
          )
          .valueOrNull!;
      expect(rented.houseRented, isTrue);
      expect(
        repo
            .reviewResidentRegistration(requestId: rented.id, approve: true)
            .isSuccess,
        isTrue,
      );
      final house = repo.houses.firstWhere((h) => h.displayLabel == 'C-04');
      expect(house.status, HouseStatus.rented);
      // Keputusan 2: tagihan bulan berjalan langsung ada.
      expect(
        repo.bills.any(
          (b) =>
              b.houseId == house.id &&
              b.month.year == 2026 &&
              b.month.month == 12,
        ),
        isTrue,
      );
    });

    test('kode galat 0021 punya pesan sendiri', () {
      for (final code in <String>[
        'REGISTRATION_PENDING',
        'REJECT_REASON_REQUIRED',
      ]) {
        expect(SupabaseErrorMapper.map(Exception(code)).code, code);
      }
    });
  });

  group('Tahap 5.4: Menunggu dan Ditolak', () {
    test('status pengajuan dibaca dari server', () {
      final state = RemoteOnboardingState.fromJson(<String, dynamic>{
        'registration': <String, dynamic>{
          'request_id': 'r1',
          'status': 'rejected',
          'block': 'B',
          'number': '2',
          'member_type': 'tenant',
          'house_status': 'rented',
          'rejection_note': 'Nomor rumah salah',
        },
        'is_approved': false,
        'profile_completed': false,
        'missing': <String>[],
      });
      expect(state.registration!.status, RemoteRegistrationStatus.rejected);
      expect(state.registration!.houseRented, isTrue);
      expect(state.needsProfilePage, isFalse);
      expect(
        RemoteOnboardingState.fromJson(<String, dynamic>{
          'is_approved': true,
          'profile_completed': false,
        }).needsProfilePage,
        isTrue,
      );
    });

    testWidgets('ditolak: alasan tampil dan bisa ajukan ulang', (
      WidgetTester tester,
    ) async {
      final rpc = _FakeRpcTransport()
        ..responses['get_my_onboarding_state'] = <String, dynamic>{
          'registration': <String, dynamic>{
            'request_id': 'r1',
            'status': 'rejected',
            'block': 'B',
            'number': '2',
            'member_type': 'owner',
            'house_status': 'occupied',
            'rejection_note': 'Nomor rumah salah, cek lagi.',
          },
          'is_approved': false,
        };
      final (session, nav) = await _pump(
        tester,
        rpc,
        (repo, nav) => PendingApprovalView(repository: repo, nav: nav),
      );
      expect(find.text('Nomor rumah salah, cek lagi.'), findsOneWidget);
      // Notifikasi langsung muncul dengan alasannya.
      expect(
        find.byKey(const ValueKey<String>('registration_rejected_dialog')),
        findsOneWidget,
      );
      expect(find.textContaining('Alasan: Nomor rumah salah'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('registration_rejected_fix_btn')),
      );
      await tester.pumpAndSettle();
      expect(session.rejectedRegistration?.houseLabel, 'B-2');
      expect(nav.currentRoute, AppRoute.wargaDaftar);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'ditolak: pilih ke halaman awal untuk buat atau gabung komplek',
      (WidgetTester tester) async {
        final rpc = _FakeRpcTransport()
          ..responses['get_my_onboarding_state'] = <String, dynamic>{
            'registration': <String, dynamic>{
              'request_id': 'r2',
              'status': 'rejected',
              'block': 'C',
              'number': '3',
              'rejection_note': 'Bukan warga komplek ini.',
            },
            'is_approved': false,
          };
        final (_, nav) = await _pump(
          tester,
          rpc,
          (repo, nav) => PendingApprovalView(repository: repo, nav: nav),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('registration_rejected_home_btn')),
        );
        await tester.pumpAndSettle();
        expect(nav.currentRoute, AppRoute.startChoice);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('menunggu: tombol Cek status bertanya ke server', (
      WidgetTester tester,
    ) async {
      final rpc = _FakeRpcTransport()
        ..responses['get_my_onboarding_state'] = <String, dynamic>{
          'registration': <String, dynamic>{
            'request_id': 'r1',
            'status': 'pending',
            'block': 'B',
            'number': '2',
            'owner_conflict': true,
          },
          'is_approved': false,
        };
      await _pump(
        tester,
        rpc,
        (repo, nav) => PendingApprovalView(repository: repo, nav: nav),
      );
      expect(
        find.textContaining('sudah punya pemilik terdaftar'),
        findsOneWidget,
      );
      rpc.lastParams.clear();
      await tester.tap(
        find.byKey(const ValueKey<String>('registration_check_btn')),
      );
      await tester.pumpAndSettle();
      expect(rpc.lastParams.containsKey('get_my_onboarding_state'), isTrue);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Tahap 5.6: Lengkapi data diri', () {
    testWidgets('data opsional disimpan, ganti WA jadi pengajuan', (
      WidgetTester tester,
    ) async {
      final rpc = _FakeRpcTransport()
        ..responses['get_my_onboarding_state'] = <String, dynamic>{
          'is_approved': true,
          'profile_completed': false,
          'missing': <String>[],
          'full_name': 'Bu Sari',
          'phone': '081299990000',
        }
        ..responses['update_my_profile'] = <String, dynamic>{
          'phone_change_requested': true,
        };
      final (_, nav) = await _pump(
        tester,
        rpc,
        (repo, nav) => ProfileCompletionView(repository: repo, nav: nav),
        initialRoute: AppRoute.wargaDataDiri,
      );
      expect(
        find.byKey(const ValueKey<String>('profile_skip_btn')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('profile_phone_field')),
        '081311112222',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('profile_emergency_name')),
        'Pak Adi',
      );
      await tester.tap(find.byKey(const ValueKey<String>('profile_save_btn')));
      await tester.pumpAndSettle();
      final sent = rpc.lastParams['update_my_profile']!;
      expect(sent['p_new_phone'], '081311112222');
      expect(sent['p_emergency_name'], 'Pak Adi');
      expect(sent['p_mark_complete'], isTrue);
      expect(nav.currentRoute, AppRoute.wargaHome);
    });

    testWidgets('data wajib kosong: tidak bisa dilewati', (
      WidgetTester tester,
    ) async {
      final rpc = _FakeRpcTransport()
        ..responses['get_my_onboarding_state'] = <String, dynamic>{
          'is_approved': true,
          'profile_completed': false,
          'missing': <String>['phone'],
          'full_name': 'Pak Joko',
          'phone': '',
        };
      await _pump(
        tester,
        rpc,
        (repo, nav) => ProfileCompletionView(repository: repo, nav: nav),
        initialRoute: AppRoute.wargaDataDiri,
      );
      expect(
        find.byKey(const ValueKey<String>('profile_skip_btn')),
        findsNothing,
      );
    });
  });
}

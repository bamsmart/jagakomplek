// 0140: pendaftaran warga tidak buntu. Kode komplek tidak tampil di formulir,
// status menunggu/diterima jelas, dan warga yang sudah diterima selalu sampai
// ke beranda (link lama, link kedaluwarsa, notifikasi).
import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/connectivity_monitor.dart';
import 'package:jaga_komplek/data/services/firebase_supabase_bootstrap.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_residents_billing_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _Fake implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> answers =
      <String, Map<String, dynamic>>{};
  final Map<String, List<Map<String, dynamic>>> listAnswers =
      <String, List<Map<String, dynamic>>>{};
  final Map<String, Map<String, dynamic>> lastParams =
      <String, Map<String, dynamic>>{};
  final Map<String, int> calls = <String, int>{};
  final Map<String, PostgrestException> errors = <String, PostgrestException>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastParams[functionName] = params;
    calls[functionName] = (calls[functionName] ?? 0) + 1;
    final error = errors[functionName];
    if (error != null) throw error;
    final answer = answers[functionName];
    if (answer == null) throw StateError('Unhandled RPC: $functionName');
    return answer;
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastParams[functionName] = params;
    calls[functionName] = (calls[functionName] ?? 0) + 1;
    return listAnswers[functionName] ?? const <Map<String, dynamic>>[];
  }
}

class _FakePushService extends Fake implements PushNotificationService {
  final StreamController<Map<String, dynamic>> foregroundController =
      StreamController<Map<String, dynamic>>.broadcast();
  final List<({String? complexId, bool force})> syncCalls =
      <({String? complexId, bool force})>[];
  bool _disposed = false;
  int permissionAsked = 0;

  @override
  Future<bool> askPermission() async {
    permissionAsked++;
    return true;
  }

  @override
  final ValueNotifier<String?> tokenListenable = ValueNotifier<String?>(null);

  @override
  Stream<Map<String, dynamic>> get foregroundMessages =>
      foregroundController.stream;

  @override
  Future<bool> syncTokenIfPermitted({
    String? complexId,
    bool force = false,
  }) async {
    syncCalls.add((complexId: complexId, force: force));
    return true;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    tokenListenable.dispose();
    await foregroundController.close();
  }
}

class _NoopPhotoBlobStore extends Fake implements OfflinePhotoBlobStore {
  @override
  void protectReferences(Set<String> Function() keepReferences) {}
}

class _FakeDataGateway extends Fake implements SupabaseDataGateway {
  @override
  final OfflinePhotoBlobStore photoBlobStore = _NoopPhotoBlobStore();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #fetchPaymentsForHouse
      ? Future<AppResult<List<Map<String, dynamic>>>>.value(
          const AppSuccess<List<Map<String, dynamic>>>(
            <Map<String, dynamic>>[],
          ),
        )
      : super.noSuchMethod(invocation);

  @override
  Stream<ComplexLiveEvent> subscribeComplexLiveEvents(
    String complexId, {
    String primaryRole = 'warga',
    bool isCommittee = true,
    bool isPosDevice = false,
  }) => const Stream<ComplexLiveEvent>.empty();
}

class _FakeUser extends Fake implements fb_auth.User {
  @override
  String get uid => 'u_test';

  @override
  bool get isAnonymous => false;

  @override
  String? get email => 'rina@example.com';

  @override
  String? get displayName => 'Rina Lestari';
}

class _FakeCloudAuth extends Fake implements FirebaseSupabaseSessionService {
  _FakeCloudAuth({required this.pushService, required this.rpcGateway});

  @override
  final PushNotificationService pushService;

  @override
  final SupabaseRpcGateway rpcGateway;

  @override
  final SupabaseDataGateway dataGateway = _FakeDataGateway();

  @override
  Stream<fb_auth.User?> get authStateChanges =>
      const Stream<fb_auth.User?>.empty();

  @override
  final fb_auth.User? currentFirebaseUser = _FakeUser();
}

class _NoopConnectivityMonitor extends Fake implements ConnectivityMonitor {
  @override
  bool get isOnline => true;

  @override
  Stream<bool> get onStatusChanged => const Stream<bool>.empty();

  @override
  void start() {}

  @override
  void reportNetworkSuccess() {}

  @override
  void reportNetworkFailure() {}

  @override
  void dispose() {}
}

Future<void> _loadAppFonts() async {
  final loaders = <String, FontLoader>{};
  String? family;
  for (final line in File('pubspec.yaml').readAsLinesSync()) {
    final name = RegExp(r'^    - family: (.+)$').firstMatch(line);
    if (name != null) family = name[1];
    final asset = RegExp(r'- asset: (assets/fonts/.+)$').firstMatch(line);
    if (asset == null || family == null) continue;
    final bytes = File(asset[1]!).readAsBytesSync();
    loaders
        .putIfAbsent(family, () => FontLoader(family!))
        .addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  }
  await Future.wait(loaders.values.map((l) => l.load()));
}

RemoteComplexSnapshot _snapshot(
  String complexId, {
  Map<String, dynamic> myOnboarding = const <String, dynamic>{},
}) => RemoteComplexSnapshot(
  complexId: complexId,
  houses: const <Map<String, dynamic>>[],
  registrationRequests: const <Map<String, dynamic>>[],
  bankAccounts: const <Map<String, dynamic>>[],
  feeComponents: const <Map<String, dynamic>>[],
  guards: const <Map<String, dynamic>>[],
  checkpoints: const <Map<String, dynamic>>[],
  announcements: const <Map<String, dynamic>>[],
  complaints: const <Map<String, dynamic>>[],
  configurations: const <String, dynamic>{},
  myOnboarding: myOnboarding,
);

const Map<String, dynamic> _acceptedProfile = <String, dynamic>{
  'has_active_complex': true,
  'complex_id': 'c1',
  'complex_name': 'Griya Asri',
  'join_code': 'WDARTT',
  'user_id': 'u1',
  'full_name': 'Taufik',
  'phone': '08112271009',
  'primary_role': 'warga',
  'is_approved': true,
  'house_ids': <String>['h1'],
  'committee_roles': <String>[],
};

/// The server now says this account is accepted in Griya Asri.
void _acceptOnServer(_Fake fake) {
  fake.listAnswers['my_complexes'] = <Map<String, dynamic>>[
    <String, dynamic>{
      'complex_id': 'c1',
      'complex_name': 'Griya Asri',
      'is_active_choice': true,
    },
  ];
  fake.answers['get_my_session_profile'] = _acceptedProfile;
}

typedef _Env = ({_Fake fake, _FakePushService push, AppSession session});

_Env _env({
  KomplekRepository? repository,
  Map<String, dynamic> myOnboarding = const <String, dynamic>{},
}) {
  final fake = _Fake();
  final push = _FakePushService();
  final rpc = SupabaseRpcGateway(fake);
  final session = AppSession(
    repository ?? SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
    cloudAuth: _FakeCloudAuth(pushService: push, rpcGateway: rpc),
    rpcGatewayOverride: rpc,
    connectivityMonitor: _NoopConnectivityMonitor(),
    realtimeDebounceDuration: Duration.zero,
    fetchSnapshotOverride: (id) async => AppSuccess<RemoteComplexSnapshot>(
      _snapshot(id, myOnboarding: myOnboarding),
    ),
  );
  addTearDown(session.dispose);
  return (fake: fake, push: push, session: session);
}

KomplekRepository _acceptedRepo() => SupabaseSnapshotHydrator.buildRepository(
  profile: RemoteSessionProfile.fromJson(_acceptedProfile),
  snapshot: _snapshot('c1'),
);

const RemoteMyRegistration _pending = RemoteMyRegistration(
  requestId: 'r1',
  status: RemoteRegistrationStatus.pending,
  block: 'F',
  number: '12',
  memberType: 'owner',
  complexName: 'Griya Asri',
  joinCode: 'WDARTT',
);

Future<AppNavigationController> _show(
  WidgetTester tester,
  AppSession session,
  Widget Function(KomplekRepository repo, AppNavigationController nav) build, {
  AppRoute route = AppRoute.joinInvite,
}) async {
  await tester.binding.setSurfaceSize(const Size(390, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final nav = AppNavigationController(initialRoute: route);
  addTearDown(nav.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.buildTheme(),
      debugShowCheckedModeBanner: false,
      locale: const Locale('id'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: appLocalizationsDelegates,
      home: AppSessionScope(
        session: session,
        child: build(session.repository, nav),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return nav;
}

Finder _key(String key) => find.byKey(ValueKey<String>(key));

void main() {
  setUpAll(_loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Widget form(KomplekRepository repo, AppNavigationController nav) =>
      RegisterHouseView(repository: repo, nav: nav);
  Widget join(KomplekRepository repo, AppNavigationController nav) =>
      JoinWithCodeView(repository: repo, nav: nav);

  group('Formulir daftar rumah', () {
    testWidgets(
      'dari link undangan: kode tidak tampil, blok jadi kapital, error utuh',
      (tester) async {
        final e = _env();
        e.session
          ..activeJoinCode = 'WDARTT'
          ..activeJoinComplexName = 'Griya Asri';
        await _show(tester, e.session, form, route: AppRoute.wargaDaftar);

        expect(_key('reg_join_code_field'), findsNothing);
        expect(find.text('WDARTT'), findsNothing);
        expect(find.text('Griya Asri'), findsOneWidget);

        await tester.enterText(_key('reg_block_field'), 'f');
        await tester.enterText(_key('reg_number_field'), '12a');
        await tester.pump();
        expect(find.text('F'), findsOneWidget);
        expect(find.text('12A'), findsOneWidget);

        await tester.enterText(_key('reg_number_field'), '');
        await tester.pumpAndSettle();
        expect(find.text('Isi nomor rumah'), findsOneWidget);
        await tester.enterText(_key('reg_number_field'), 'abc');
        await tester.pumpAndSettle();
        final error = tester.renderObject<RenderParagraph>(
          find.text('Contoh 12 atau 12A'),
        );
        expect(error.didExceedMaxLines, isFalse);
      },
    );

    testWidgets('pertanyaan penghuni hanya untuk pemilik dan keluarga', (
      tester,
    ) async {
      final e = _env();
      e.session.activeJoinCode = 'WDARTT';
      await _show(tester, e.session, form, route: AppRoute.wargaDaftar);
      expect(find.text('Anda di rumah ini sebagai'), findsOneWidget);
      expect(find.text('Siapa yang menempati rumah ini?'), findsOneWidget);

      await tester.tap(_key('reg_member_tenant'));
      await tester.pumpAndSettle();
      expect(find.text('Siapa yang menempati rumah ini?'), findsNothing);

      // Kembali ke pemilik tidak menyisakan "disewa" dari pilihan penyewa.
      await tester.tap(_key('reg_member_owner'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ChoiceChip>(_key('reg_house_occupied')).selected,
        isTrue,
      );
    });

    testWidgets('tanpa link undangan kolom kode tetap ada', (tester) async {
      final e = _env();
      await _show(tester, e.session, form, route: AppRoute.wargaDaftar);
      expect(_key('reg_join_code_field'), findsOneWidget);
    });

    Future<AppNavigationController> submit(WidgetTester tester, _Env e) async {
      e.session
        ..activeJoinCode = 'WDARTT'
        ..activeJoinComplexName = 'Griya Asri';
      final nav = await _show(
        tester,
        e.session,
        form,
        route: AppRoute.wargaDaftar,
      );
      await tester.enterText(_key('reg_phone_field'), '08112271009');
      await tester.enterText(_key('reg_block_field'), 'f');
      await tester.enterText(_key('reg_number_field'), '12');
      await tester.pumpAndSettle();
      await tester.ensureVisible(_key('reg_submit_btn'));
      await tester.pumpAndSettle();
      await tester.tap(_key('reg_submit_btn'));
      await tester.pumpAndSettle();
      return nav;
    }

    testWidgets('kirim: izin notifikasi diminta dan token dicatat', (
      tester,
    ) async {
      final e = _env();
      e.fake.answers['submit_registration_v2'] = <String, dynamic>{
        'request_id': 'r1',
      };
      final nav = await submit(tester, e);

      expect(
        e.fake.lastParams['submit_registration_v2']!['p_join_code'],
        'WDARTT',
      );
      expect(e.push.permissionAsked, 1);
      expect(e.push.syncCalls.last, (complexId: 'pending:r1', force: true));
      expect(nav.currentRoute, AppRoute.wargaMenunggu);
      expect(e.session.currentHomeRoute, AppRoute.wargaMenunggu);
    });

    testWidgets('penyewa selalu dikirim sebagai rumah disewa', (tester) async {
      final e = _env();
      e.fake.answers['submit_registration_v2'] = <String, dynamic>{
        'request_id': 'r1',
      };
      e.session.activeJoinCode = 'WDARTT';
      await _show(tester, e.session, form, route: AppRoute.wargaDaftar);
      await tester.enterText(_key('reg_phone_field'), '08112271009');
      await tester.enterText(_key('reg_block_field'), 'f');
      await tester.enterText(_key('reg_number_field'), '12');
      // "Dihuni pemilik" dipilih dulu, lalu berubah menjadi penyewa.
      await tester.ensureVisible(_key('reg_house_occupied'));
      await tester.tap(_key('reg_house_occupied'));
      await tester.tap(_key('reg_member_tenant'));
      await tester.pumpAndSettle();
      expect(_key('reg_house_occupied'), findsNothing);
      expect(_key('reg_house_rented'), findsNothing);
      await tester.ensureVisible(_key('reg_submit_btn'));
      await tester.pumpAndSettle();
      await tester.tap(_key('reg_submit_btn'));
      await tester.pumpAndSettle();

      final sent = e.fake.lastParams['submit_registration_v2']!;
      expect(sent['p_member_type'], 'tenant');
      expect(sent['p_house_status'], 'rented');
    });

    testWidgets('ajukan ulang penyewa lama tanpa status rumah tidak buntu', (
      tester,
    ) async {
      final e = _env();
      e.fake.answers['resubmit_registration'] = <String, dynamic>{
        'request_id': 'r2',
      };
      e.session.rejectedRegistration = const RemoteMyRegistration(
        requestId: 'r1',
        status: RemoteRegistrationStatus.rejected,
        block: 'F',
        number: '12',
        memberType: 'tenant',
      );
      await _show(tester, e.session, form, route: AppRoute.wargaDaftar);
      await tester.enterText(_key('reg_phone_field'), '08112271009');
      await tester.pumpAndSettle();
      await tester.ensureVisible(_key('reg_submit_btn'));
      await tester.pumpAndSettle();
      await tester.tap(_key('reg_submit_btn'));
      await tester.pumpAndSettle();

      final sent = e.fake.lastParams['resubmit_registration']!;
      expect(sent['p_member_type'], 'tenant');
      expect(sent['p_house_status'], 'rented');
    });

    testWidgets('ajukan ulang membawa nama dan nomor yang dulu diketik', (
      tester,
    ) async {
      final e = _env();
      e.session.rejectedRegistration = const RemoteMyRegistration(
        requestId: 'r1',
        status: RemoteRegistrationStatus.rejected,
        block: 'F',
        number: '12',
        memberType: 'owner',
        fullName: 'Taufik Al',
        phone: '08112271009',
      );
      await _show(tester, e.session, form, route: AppRoute.wargaDaftar);
      expect(find.text('Taufik Al'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(_key('reg_phone_field'))
            .controller!
            .text
            .replaceAll(RegExp(r'[^0-9]'), ''),
        '08112271009',
      );
    });

    testWidgets('warga komplek lain: komplek lamanya tetap terbuka', (
      tester,
    ) async {
      final e = _env(repository: _acceptedRepo());
      e.fake.answers['submit_registration_v2'] = <String, dynamic>{
        'request_id': 'r9',
      };
      e.session
        ..activeJoinCode = 'LAIN22'
        ..activeJoinComplexName = 'Komplek Lain';
      expect(e.session.hasActiveCloudComplex, isTrue);
      final nav = await _show(
        tester,
        e.session,
        form,
        route: AppRoute.wargaDaftar,
      );
      await tester.enterText(_key('reg_phone_field'), '08112271009');
      await tester.enterText(_key('reg_block_field'), 'z');
      await tester.enterText(_key('reg_number_field'), '9');
      await tester.pumpAndSettle();
      await tester.ensureVisible(_key('reg_submit_btn'));
      await tester.pumpAndSettle();
      await tester.tap(_key('reg_submit_btn'));
      await tester.pumpAndSettle();

      expect(nav.currentRoute, AppRoute.wargaHome);
      expect(e.session.pendingOrRejectedRegistration, isNull);
      expect(
        find.textContaining('Pendaftaran Anda di Komplek Lain menunggu'),
        findsOneWidget,
      );
    });

    testWidgets('kode sudah diganti pengurus: kolom kode muncul', (
      tester,
    ) async {
      final e = _env();
      e.fake.errors['submit_registration_v2'] = const PostgrestException(
        message: 'COMPLEX_NOT_FOUND',
        code: 'P0001',
        hint: 'Kode komplek tidak ditemukan.',
      );
      final nav = await submit(tester, e);
      expect(_key('reg_join_code_field'), findsOneWidget);
      expect(nav.currentRoute, AppRoute.wargaDaftar);
    });
  });

  group('Sudah diterima: link apa pun menuju beranda', () {
    testWidgets('link komplek sendiri tidak membuka formulir lagi', (
      tester,
    ) async {
      final e = _env(repository: _acceptedRepo());
      e.session.pendingInviteCode = 'WDARTT';
      final nav = await _show(tester, e.session, join);
      expect(nav.currentRoute, AppRoute.wargaHome);
      expect(find.text('Anda sudah terdaftar di Griya Asri.'), findsOneWidget);
      expect(e.fake.calls['preview_invite'], isNull);
      expect(e.session.pendingInviteCode, isNull);
    });

    testWidgets('link lama yang tidak berlaku tidak menghalangi', (
      tester,
    ) async {
      final e = _env(repository: _acceptedRepo());
      e.fake.answers['preview_invite'] = <String, dynamic>{
        'status': 'not_found',
        'code': 'LAMA99',
      };
      e.session.pendingInviteCode = 'LAMA99';
      final nav = await _show(tester, e.session, join);
      expect(nav.currentRoute, AppRoute.wargaHome);
      expect(find.textContaining('Undangan tidak berlaku'), findsNothing);
    });

    testWidgets(
      'diterima setelah aplikasi dimuat: link kedaluwarsa membuka komplek',
      (tester) async {
        final e = _env();
        _acceptOnServer(e.fake);
        e.fake.answers['preview_invite'] = <String, dynamic>{
          'status': 'expired',
          'code': 'LAMA99',
        };
        e.session
          ..pendingOrRejectedRegistration = _pending
          ..pendingInviteCode = 'LAMA99';
        await _show(tester, e.session, join);
        expect(e.session.hasActiveCloudComplex, isTrue);
        expect(e.session.initialRoute, AppRoute.wargaHome);
        expect(e.session.pendingInviteCode, isNull);
      },
    );

    testWidgets('server menjawab approved: komplek langsung dibuka', (
      tester,
    ) async {
      final e = _env();
      _acceptOnServer(e.fake);
      e.fake.answers['preview_invite'] = <String, dynamic>{
        'status': 'active',
        'kind': 'warga',
        'code': 'WDARTT',
        'complex_name': 'Griya Asri',
        'complex_id': 'c1',
        'my_status': 'approved',
      };
      e.session.pendingInviteCode = 'WDARTT';
      await _show(tester, e.session, join);
      expect(e.session.initialRoute, AppRoute.wargaHome);
      expect(
        e.session.consumePendingNotice(),
        'Anda sudah terdaftar di Griya Asri.',
      );
    });

    testWidgets('masih menunggu: link membuka status, bukan formulir', (
      tester,
    ) async {
      final e = _env();
      e.fake.answers['preview_invite'] = <String, dynamic>{
        'status': 'active',
        'kind': 'warga',
        'code': 'WDARTT',
        'complex_name': 'Griya Asri',
        'complex_id': 'c1',
        'my_status': 'pending',
      };
      e.session.pendingInviteCode = 'WDARTT';
      final nav = await _show(tester, e.session, join);
      expect(nav.currentRoute, AppRoute.wargaMenunggu);
    });

    test('aplikasi dibuka dari link komplek sendiri langsung ke beranda, '
        'tanpa halaman data opsional', () async {
      final e = _env(
        myOnboarding: <String, dynamic>{
          'is_approved': true,
          'profile_completed': false,
          'missing': <String>[],
        },
      );
      _acceptOnServer(e.fake);
      e.session.pendingInviteCode = 'WDARTT';
      await e.session.hydrateActiveCloudComplex();
      expect(e.session.initialRoute, AppRoute.wargaHome);
      expect(e.session.pendingInviteCode, isNull);
    });

    test('data wajib kosong tetap diminta dulu', () async {
      final e = _env(
        myOnboarding: <String, dynamic>{
          'is_approved': true,
          'profile_completed': false,
          'missing': <String>['phone'],
        },
      );
      _acceptOnServer(e.fake);
      await e.session.hydrateActiveCloudComplex();
      expect(e.session.initialRoute, AppRoute.wargaDataDiri);
    });
  });

  group('Notifikasi keputusan', () {
    test('push disetujui membuka beranda dari layar mana pun', () async {
      final e = _env();
      _acceptOnServer(e.fake);
      await e.session.onPushMessage(<String, dynamic>{
        'type': 'registration_approved',
      });
      expect(e.session.initialRoute, AppRoute.wargaHome);
      expect(
        e.session.consumePendingNotice(),
        AppSession.registrationApprovedNotice,
      );
    });

    test('ketuk notifikasi: diterima ke beranda, belum ke status', () async {
      final e = _env();
      e.session.pendingOrRejectedRegistration = _pending;
      expect(
        await e.session.resolvePushWithoutComplex(AppRoute.wargaMenunggu),
        AppRoute.wargaMenunggu,
      );
      expect(e.session.hasActiveCloudComplex, isFalse);

      _acceptOnServer(e.fake);
      expect(
        await e.session.resolvePushWithoutComplex(AppRoute.wargaHome),
        isNull,
      );
      expect(e.session.initialRoute, AppRoute.wargaHome);
    });

    test('notifikasi terlewat: aplikasi dibuka lagi tetap masuk', () async {
      final e = _env();
      e.session.pendingOrRejectedRegistration = _pending;
      _acceptOnServer(e.fake);
      await e.session.checkAcceptanceOnResume();
      expect(e.session.hasActiveCloudComplex, isTrue);
    });

    test('dua pemicu bersamaan hanya membuka komplek sekali', () async {
      final e = _env();
      _acceptOnServer(e.fake);
      await Future.wait(<Future<void>>[
        e.session.enterApprovedComplex(),
        e.session.enterApprovedComplex(),
      ]);
      expect(e.fake.calls['get_my_session_profile'], 1);
    });

    testWidgets('layar menunggu: ajakan notifikasi, lalu push memindahkan', (
      tester,
    ) async {
      final e = _env();
      Map<String, dynamic> state(String status) => <String, dynamic>{
        'registration': <String, dynamic>{
          'request_id': 'r1',
          'status': status,
          'block': 'F',
          'number': '12',
          'complex_name': 'Griya Asri',
        },
        'is_approved': status == 'approved',
      };
      e.fake.answers['get_my_onboarding_state'] = state('pending');
      await _show(
        tester,
        e.session,
        (repo, nav) => PendingApprovalView(repository: repo, nav: nav),
        route: AppRoute.wargaMenunggu,
      );
      expect(_key('activate_push_btn'), findsOneWidget);
      e.push.tokenListenable.value = 'token';
      await tester.pumpAndSettle();
      expect(_key('activate_push_btn'), findsNothing);
      expect(_key('registration_push_active'), findsOneWidget);

      _acceptOnServer(e.fake);
      e.fake.answers['get_my_onboarding_state'] = state('approved');
      e.push.foregroundController.add(<String, dynamic>{
        'type': 'registration_approved',
      });
      await tester.pumpAndSettle();
      expect(e.session.initialRoute, AppRoute.wargaHome);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('pendaftaran sudah ditutup: layar menunggu tidak macet', (
      tester,
    ) async {
      final e = _env();
      e.session.pendingOrRejectedRegistration = _pending;
      e.fake.answers['get_my_onboarding_state'] = <String, dynamic>{
        'registration': null,
        'is_approved': false,
      };
      final nav = await _show(
        tester,
        e.session,
        (repo, nav) => PendingApprovalView(repository: repo, nav: nav),
        route: AppRoute.wargaMenunggu,
      );
      expect(nav.currentRoute, AppRoute.startChoice);
      expect(e.session.pendingOrRejectedRegistration, isNull);
      await tester.pumpWidget(const SizedBox());
    });

    Map<String, dynamic> memberState(String status) => <String, dynamic>{
      'registration': <String, dynamic>{
        'request_id': 'r2',
        'status': status,
        'block': 'G',
        'number': '7',
        'complex_name': 'Griya Asri',
        'rejection_note': status == 'rejected' ? 'Bukan rumah Anda' : null,
      },
      'is_approved': true,
    };

    Future<AppNavigationController> openStatus(WidgetTester tester, _Env e) =>
        _show(
          tester,
          e.session,
          (repo, nav) => PendingApprovalView(repository: repo, nav: nav),
          route: AppRoute.wargaMenunggu,
        );

    testWidgets('warga lama, rumah kedua ditolak: alasan tampil, bukan '
        '"disetujui"', (tester) async {
      final e = _env(repository: _acceptedRepo());
      e.fake.answers['get_my_onboarding_state'] = memberState('rejected');
      final nav = await openStatus(tester, e);
      expect(_key('registration_approved_snackbar'), findsNothing);
      expect(_key('registration_rejected_dialog'), findsOneWidget);
      expect(find.textContaining('Bukan rumah Anda'), findsWidgets);
      await tester.tap(_key('registration_rejected_home_btn'));
      await tester.pumpAndSettle();
      expect(nav.currentRoute, AppRoute.wargaHome);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('warga lama, rumah kedua masih menunggu: tidak dianggap '
        'disetujui, tutup kembali ke beranda', (tester) async {
      final e = _env(repository: _acceptedRepo());
      e.fake.answers['get_my_onboarding_state'] = memberState('pending');
      final nav = await openStatus(tester, e);
      expect(nav.currentRoute, AppRoute.wargaMenunggu);
      expect(_key('registration_approved_snackbar'), findsNothing);
      expect(_key('registration_cancel_btn'), findsOneWidget);
      await tester.tap(_key('registration_close_btn'));
      await tester.pumpAndSettle();
      expect(nav.currentRoute, AppRoute.wargaHome);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('notifikasi lama dibuka warga yang sudah diterima: beranda '
        'tanpa ucapan selamat lagi', (tester) async {
      final e = _env(repository: _acceptedRepo());
      e.fake.answers['get_my_onboarding_state'] = memberState('approved');
      final nav = await openStatus(tester, e);
      expect(nav.currentRoute, AppRoute.wargaHome);
      expect(_key('registration_approved_snackbar'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('link komplek lain tidak memakai data penolakan komplek lama', (
      tester,
    ) async {
      final e = _env();
      e.session
        ..rejectedRegistration = _pending
        ..activeJoinCode = 'LAINXX'
        ..activeJoinComplexName = 'Komplek Lain';
      await _show(tester, e.session, form, route: AppRoute.wargaDaftar);
      expect(find.text('Komplek Lain'), findsOneWidget);
      expect(find.text('Griya Asri'), findsNothing);
      expect(e.session.rejectedRegistration, isNull);
    });

    testWidgets('dikeluarkan pengurus: alasannya tampil, bukan "ditolak"', (
      tester,
    ) async {
      final e = _env();
      final state = memberState('rejected');
      (state['registration'] as Map<String, dynamic>)
        ..['removed'] = true
        ..['rejection_note'] = 'Sudah pindah';
      e.fake.answers['get_my_onboarding_state'] = <String, dynamic>{
        ...state,
        'is_approved': false,
      };
      await openStatus(tester, e);
      expect(find.text('Anda dikeluarkan dari rumah'), findsOneWidget);
      expect(find.textContaining('Sudah pindah'), findsWidgets);
      expect(find.textContaining('menolak pendaftaran'), findsNothing);
      expect(find.text('Daftar lagi'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    void takeOutOnServer(_Fake fake) {
      fake.answers['get_my_session_profile'] = <String, dynamic>{
        'has_active_complex': false,
        'registration_status': 'rejected',
        'registration_request_id': 'r3',
        'registration_complex_name': 'Griya Asri',
        'registration_block': 'F',
        'registration_number': '12',
        'registration_rejection_note': 'Sudah pindah',
      };
    }

    test('dikeluarkan saat aplikasi terbuka: komplek ditutup', () async {
      final e = _env(repository: _acceptedRepo());
      expect(e.session.hasActiveCloudComplex, isTrue);
      takeOutOnServer(e.fake);
      await e.session.onPushMessage(<String, dynamic>{
        'type': 'house_member_removed',
      });
      expect(e.session.hasActiveCloudComplex, isFalse);
      expect(e.session.initialRoute, AppRoute.wargaMenunggu);
    });

    testWidgets('notifikasi dikeluarkan diketuk: komplek lama ditutup', (
      tester,
    ) async {
      final e = _env(repository: _acceptedRepo());
      takeOutOnServer(e.fake);
      e.fake.answers['get_my_onboarding_state'] = <String, dynamic>{
        ...memberState('rejected'),
        'is_approved': false,
      };
      await openStatus(tester, e);
      expect(e.session.hasActiveCloudComplex, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('pengurus mengeluarkan warga dengan alasan', (tester) async {
      final repo = SupabaseSnapshotHydrator.buildRepository(
        profile: RemoteSessionProfile.fromJson(<String, dynamic>{
          ..._acceptedProfile,
          'committee_roles': <String>['ketua'],
        }),
        snapshot: const RemoteComplexSnapshot(
          complexId: 'c1',
          houses: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'h1',
              'block': 'F',
              'number': '12',
              'gang': 'F',
              'unique_code': 1,
              'status': 'occupied',
            },
          ],
          houseMembers: <Map<String, dynamic>>[
            <String, dynamic>{
              'house_id': 'h1',
              'user_id': 'u1',
              'member_type': 'owner',
              'is_active': true,
            },
            <String, dynamic>{
              'house_id': 'h1',
              'user_id': 'u2',
              'member_type': 'family',
              'is_active': true,
            },
          ],
          users: <Map<String, dynamic>>[
            <String, dynamic>{'id': 'u1', 'full_name': 'Taufik'},
            <String, dynamic>{'id': 'u2', 'full_name': 'Rina'},
          ],
          registrationRequests: <Map<String, dynamic>>[],
          bankAccounts: <Map<String, dynamic>>[],
          feeComponents: <Map<String, dynamic>>[],
          guards: <Map<String, dynamic>>[],
          checkpoints: <Map<String, dynamic>>[],
          announcements: <Map<String, dynamic>>[],
          complaints: <Map<String, dynamic>>[],
          configurations: <String, dynamic>{},
        ),
      );
      final e = _env(repository: repo);
      e.fake.answers['remove_house_member'] = <String, dynamic>{
        'keeps_access': false,
      };
      await _show(
        tester,
        e.session,
        (repo, nav) => Scaffold(
          body: SingleChildScrollView(
            child: AdminHousesResidentsSection(repository: repo),
          ),
        ),
      );
      await tester.tap(find.textContaining('Rina (Keluarga)').first);
      await tester.pumpAndSettle();
      // Diri sendiri tidak punya tombol.
      expect(_key('house_remove_resident_u1'), findsNothing);
      await tester.tap(_key('house_remove_resident_u2'));
      await tester.pumpAndSettle();
      final confirm = _key('remove_resident_confirm');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(find.text('Sudah pindah'));
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(e.fake.lastParams['remove_house_member'], <String, dynamic>{
        'p_house_id': 'h1',
        'p_user_id': 'u2',
        'p_reason': 'Sudah pindah',
      });
      expect(find.text('Rina dikeluarkan dari Rumah F-12.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    test('kabar penyewa membawa pemilik ke beranda, bukan layar menunggu', () {
      for (final type in <String>[
        'tenant_registration_approved',
        'tenant_registration_rejected',
      ]) {
        expect(
          PushRouteResolver.resolveRoute(<String, dynamic>{'type': type}),
          AppRoute.wargaHome,
        );
      }
    });

    test('registration_received membuka status', () {
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{
          'type': 'registration_received',
        }),
        AppRoute.wargaMenunggu,
      );
    });
  });
}

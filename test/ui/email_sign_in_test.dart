import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/connectivity_monitor.dart';
import 'package:jaga_komplek/data/services/firebase_supabase_bootstrap.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/ui/features/auth/login_and_pin_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Rpc extends Fake implements SupabaseRpcTransport {}

class _Storage extends Fake implements SupabaseStorageService {}

class _Data extends Fake implements SupabaseDataGateway {
  @override
  final OfflinePhotoBlobStore photoBlobStore = InMemoryOfflinePhotoBlobStore();

  @override
  Stream<ComplexLiveEvent> subscribeComplexLiveEvents(
    String complexId, {
    String primaryRole = 'warga',
    bool isCommittee = true,
    bool isPosDevice = false,
  }) => const Stream<ComplexLiveEvent>.empty();
}

class _Push extends Fake implements PushNotificationService {
  @override
  Future<void> dispose() async {}
}

class _User extends Fake implements fb_auth.User {}

class _CloudAuth extends Fake implements FirebaseSupabaseSessionService {
  AppResult<fb_auth.User> answer = AppSuccess<fb_auth.User>(_User());
  final List<(String, String)> calls = <(String, String)>[];

  @override
  final SupabaseRpcGateway rpcGateway = SupabaseRpcGateway(_Rpc());

  @override
  late final SupabaseStorageService storageService = _Storage();

  @override
  late final SupabaseDataGateway dataGateway = _Data();

  @override
  late final PushNotificationService pushService = _Push();

  @override
  Stream<fb_auth.User?> get authStateChanges => const Stream.empty();

  @override
  fb_auth.User? get currentFirebaseUser => null;

  /// Pemulihan sesi dibiarkan menunggu: tes ini hanya memeriksa layar masuk.
  @override
  Future<AppResult<fb_auth.User?>> consumePendingWebRedirect() =>
      Completer<AppResult<fb_auth.User?>>().future;

  @override
  Future<AppResult<fb_auth.User>> signInWithEmail({
    required String email,
    required String password,
  }) async {
    calls.add((email, password));
    return answer;
  }
}

class _Online extends Fake implements ConnectivityMonitor {
  @override
  Stream<bool> get onStatusChanged => const Stream.empty();
  @override
  void start() {}
  @override
  void dispose() {}
}

/// Isian acak dengan spasi di kedua ujung; bukan kata sandi sungguhan.
final String _typed = ' ${DateTime.now().microsecondsSinceEpoch} ';

Finder _key(String k) => find.byKey(ValueKey<String>(k));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<AppNavigationController> pump(
    WidgetTester tester, {
    _CloudAuth? cloud,
  }) async {
    tester.view.physicalSize = const Size(1170, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = KomplekRepository.createPilotDemo(isDemoMode: cloud == null);
    final session = AppSession(
      repo,
      cloudAuth: cloud,
      connectivityMonitor: _Online(),
    );
    addTearDown(session.dispose);
    final nav = AppNavigationController(initialRoute: AppRoute.login);
    addTearDown(nav.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('id'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppSessionScope(
          session: session,
          child: LoginView(repository: repo, nav: nav),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    return nav;
  }

  Future<void> fillAndSubmit(WidgetTester tester) async {
    await tester.tap(_key('login_email_btn'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('email_sign_in_email'), 'uji@contoh.com');
    await tester.enterText(_key('email_sign_in_password'), _typed);
    await tester.pump();
    await tester.tap(_key('email_sign_in_submit'));
    await tester.pumpAndSettle();
  }

  testWidgets('email dan kata sandi benar melanjutkan ke layar memuat', (
    tester,
  ) async {
    final cloud = _CloudAuth();
    final nav = await pump(tester, cloud: cloud);
    await fillAndSubmit(tester);
    // Spasi di kata sandi tidak boleh dibuang.
    expect(cloud.calls, <(String, String)>[('uji@contoh.com', _typed)]);
    expect(nav.currentRoute, AppRoute.loading);
  });

  testWidgets('kata sandi salah: tetap di layar masuk, email tidak hilang', (
    tester,
  ) async {
    final cloud = _CloudAuth()
      ..answer = const AppFailure<fb_auth.User>(
        AppException(
          code: FirebaseSupabaseSessionService.emailSignInWrongCode,
          message: 'x',
        ),
      );
    final nav = await pump(tester, cloud: cloud);
    await fillAndSubmit(tester);
    expect(nav.currentRoute, AppRoute.login);
    expect(find.text('Email atau kata sandi salah.'), findsOneWidget);

    await tester.tap(_key('login_email_btn'));
    await tester.pumpAndSettle();
    expect(find.text('uji@contoh.com'), findsOneWidget);
  });

  testWidgets('tombol Masuk mati selama isian belum lengkap', (tester) async {
    await pump(tester, cloud: _CloudAuth());
    await tester.tap(_key('login_email_btn'));
    await tester.pumpAndSettle();
    FilledButton submit() =>
        tester.widget<FilledButton>(_key('email_sign_in_submit'));
    expect(submit().onPressed, isNull);
    await tester.enterText(_key('email_sign_in_email'), 'bukan-email');
    await tester.enterText(_key('email_sign_in_password'), 'abc');
    await tester.pump();
    expect(submit().onPressed, isNull);
  });

  testWidgets('versi demo tanpa server tidak menampilkan login email', (
    tester,
  ) async {
    await pump(tester);
    expect(_key('login_email_btn'), findsNothing);
  });

  test('akun email yang tidak didaftarkan di server mendapat pesan jelas', () {
    final err = SupabaseErrorMapper.map(
      Exception('FunctionException(status: 403, error: EMAIL_NOT_ALLOWED)'),
    );
    expect(err.code, 'EMAIL_NOT_ALLOWED');
  });

  test('email tidak dikenal dan kata sandi salah memberi jawaban sama', () {
    AppException map(String code) =>
        FirebaseSupabaseSessionService.mapEmailSignInError(
          fb_auth.FirebaseAuthException(code: code),
        );
    for (final code in <String>[
      'invalid-credential',
      'wrong-password',
      'user-not-found',
      'user-disabled',
    ]) {
      expect(
        map(code).code,
        FirebaseSupabaseSessionService.emailSignInWrongCode,
      );
    }
    expect(
      map('operation-not-allowed').code,
      FirebaseSupabaseSessionService.emailSignInDisabledCode,
    );
    expect(
      map('too-many-requests').code,
      FirebaseSupabaseSessionService.emailSignInTooManyCode,
    );
    expect(map('network-request-failed').code, 'NETWORK_OFFLINE');
  });
}

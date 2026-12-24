import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/client_error_reporter.dart';
import 'package:jaga_komplek/data/services/connectivity_monitor.dart';
import 'package:jaga_komplek/data/services/firebase_supabase_bootstrap.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/core/widgets/push_activation_card.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

NotificationSettings _settings(AuthorizationStatus status) =>
    NotificationSettings(
      alert: AppleNotificationSetting.enabled,
      announcement: AppleNotificationSetting.disabled,
      authorizationStatus: status,
      badge: AppleNotificationSetting.enabled,
      carPlay: AppleNotificationSetting.disabled,
      lockScreen: AppleNotificationSetting.enabled,
      notificationCenter: AppleNotificationSetting.enabled,
      showPreviews: AppleShowPreviewSetting.always,
      timeSensitive: AppleNotificationSetting.disabled,
      criticalAlert: AppleNotificationSetting.disabled,
      sound: AppleNotificationSetting.enabled,
      providesAppNotificationSettings: AppleNotificationSetting.disabled,
    );

class _FakeFirebaseMessaging extends Fake implements FirebaseMessaging {
  AuthorizationStatus permissionStatus = AuthorizationStatus.authorized;
  AuthorizationStatus requestPermissionResult = AuthorizationStatus.authorized;
  String? tokenToReturn = 'fcm-token-123';
  int requestPermissionCalls = 0;
  int getTokenCalls = 0;
  int deleteTokenCalls = 0;
  final StreamController<String> tokenRefreshController =
      StreamController<String>.broadcast();

  @override
  Future<NotificationSettings> getNotificationSettings() async =>
      _settings(permissionStatus);

  @override
  Future<NotificationSettings> requestPermission({
    bool alert = true,
    bool announcement = false,
    bool badge = true,
    bool carPlay = false,
    bool criticalAlert = false,
    bool provisional = false,
    bool sound = true,
    bool providesAppNotificationSettings = false,
  }) async {
    requestPermissionCalls++;
    permissionStatus = requestPermissionResult;
    return _settings(requestPermissionResult);
  }

  /// Errors thrown by the next `getToken()` calls, in order.
  final List<Object> getTokenErrors = <Object>[];

  @override
  Future<String?> getToken({
    String? vapidKey,
    String? serviceWorkerScriptPath,
  }) async {
    getTokenCalls++;
    if (getTokenErrors.isNotEmpty) {
      throw getTokenErrors.removeAt(0);
    }
    return tokenToReturn;
  }

  @override
  Stream<String> get onTokenRefresh => tokenRefreshController.stream;

  @override
  Future<RemoteMessage?> getInitialMessage() async => null;

  @override
  Future<void> deleteToken() async {
    deleteTokenCalls++;
  }

  Future<void> dispose() => tokenRefreshController.close();
}

class _FakeCloudAuth extends Fake implements FirebaseSupabaseSessionService {
  _FakeCloudAuth({required this.pushService, required this.rpcGateway});

  @override
  final PushNotificationService pushService;

  @override
  final SupabaseRpcGateway rpcGateway;

  @override
  Stream<fb_auth.User?> get authStateChanges => const Stream.empty();

  @override
  fb_auth.User? get currentFirebaseUser => null;
}

class _NoopConnectivityMonitor extends Fake implements ConnectivityMonitor {
  @override
  Stream<bool> get onStatusChanged => const Stream.empty();

  @override
  void start() {}

  @override
  void dispose() {}
}

void main() {
  group('PushNotificationService FCM Token Flow', () {
    test(
      'requestPermissionAndRegister menggunakan getToken dan menyimpan token ke push_tokens',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final transport = _RecordingRpcTransport();
        final messaging = _FakeFirebaseMessaging();
        final push = PushNotificationService(
          rpcGateway: SupabaseRpcGateway(transport),
          messaging: messaging,
        );
        addTearDown(() async {
          await push.dispose();
          await messaging.dispose();
        });

        final res = await push.requestPermissionAndRegister();
        expect(res.isSuccess, isTrue);
        expect(res.valueOrNull, 'fcm-token-123');
        expect(push.registeredToken, 'fcm-token-123');
        expect(messaging.requestPermissionCalls, 1);
        expect(messaging.getTokenCalls, 1);
        expect(transport.calls.single.fn, 'upsert_push_token');
        expect(transport.calls.single.params['p_token'], 'fcm-token-123');
      },
    );

    test(
      'requestPermissionAndRegister menolak saat izin ditolak atau token kosong',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final transport = _RecordingRpcTransport();
        final messaging = _FakeFirebaseMessaging()
          ..requestPermissionResult = AuthorizationStatus.denied;
        final push = PushNotificationService(
          rpcGateway: SupabaseRpcGateway(transport),
          messaging: messaging,
        );
        addTearDown(() async {
          await push.dispose();
          await messaging.dispose();
        });

        final denied = await push.requestPermissionAndRegister();
        expect(denied.isFailure, isTrue);
        expect(denied.errorOrNull?.code, 'NOTIF_DENIED');
        expect(messaging.getTokenCalls, 0);

        messaging
          ..requestPermissionResult = AuthorizationStatus.authorized
          ..tokenToReturn = '   ';
        final empty = await push.requestPermissionAndRegister();
        expect(empty.isFailure, isTrue);
        expect(empty.errorOrNull?.code, 'FCM_TOKEN_EMPTY');
        expect(transport.calls, isEmpty);
      },
    );

    test(
      'requestPermissionAndRegister mengulang getToken sekali saat service worker belum aktif',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final transport = _RecordingRpcTransport();
        final messaging = _FakeFirebaseMessaging()
          ..getTokenErrors.add(
            FirebaseException(
              plugin: 'firebase_messaging',
              code: 'token-subscribe-failed',
              message:
                  "AbortError: Failed to execute 'subscribe' on 'PushManager': "
                  'Subscription failed - no active Service Worker',
            ),
          );
        final push = PushNotificationService(
          rpcGateway: SupabaseRpcGateway(transport),
          messaging: messaging,
          retryDelay: Duration.zero,
        );
        addTearDown(() async {
          await push.dispose();
          await messaging.dispose();
        });

        final res = await push.requestPermissionAndRegister();
        expect(res.isSuccess, isTrue);
        expect(messaging.getTokenCalls, 2);
        expect(transport.calls.single.fn, 'upsert_push_token');
      },
    );

    test(
      'requestPermissionAndRegister tidak menampilkan "kendala pada server" untuk error FCM',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final transport = _RecordingRpcTransport();
        final messaging = _FakeFirebaseMessaging()
          ..getTokenErrors.addAll(<Object>[
            FirebaseException(
              plugin: 'firebase_messaging',
              code: 'token-subscribe-failed',
              message: 'Registration failed - push service error',
            ),
            FirebaseException(
              plugin: 'firebase_messaging',
              code: 'token-subscribe-failed',
              message: 'Registration failed - push service error',
            ),
          ]);
        final push = PushNotificationService(
          rpcGateway: SupabaseRpcGateway(transport),
          messaging: messaging,
          retryDelay: Duration.zero,
        );
        addTearDown(() async {
          await push.dispose();
          await messaging.dispose();
        });

        final res = await push.requestPermissionAndRegister();
        expect(res.isFailure, isTrue);
        expect(res.errorOrNull?.code, 'NOTIF_PUSH_SERVICE');
        expect(res.errorOrNull?.message, isNot(contains('server')));
        expect(res.errorOrNull?.message, contains('token-subscribe-failed'));
        expect(transport.calls, isEmpty);
      },
    );

    test('normalizeVapidKey hanya menerima kunci publik VAPID', () {
      const valid =
          'BAABAgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhscHR4fICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8';
      expect(PushNotificationService.normalizeVapidKey(valid), valid);
      expect(PushNotificationService.normalizeVapidKey(' "$valid" '), valid);
      // Kunci privat (43 karakter), terpotong, atau kosong ditolak.
      expect(
        PushNotificationService.normalizeVapidKey(
          'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8',
        ),
        isNull,
      );
      expect(
        PushNotificationService.normalizeVapidKey(valid.substring(0, 60)),
        isNull,
      );
      expect(PushNotificationService.normalizeVapidKey('  '), isNull);
      expect(PushNotificationService.normalizeVapidKey('bukan kunci!'), isNull);
    });

    test('PushErrorMapper: InvalidAccessError berarti kunci VAPID salah', () {
      final err = PushErrorMapper.map(
        Exception(
          "InvalidAccessError: Failed to execute 'subscribe' on 'PushManager': "
          'The provided applicationServerKey is not valid.',
        ),
      );
      expect(err.code, 'NOTIF_CONFIG_INVALID');
      expect(err.message, contains('InvalidAccessError'));
    });

    test('PushErrorMapper memetakan izin diblokir dan error tak dikenal', () {
      final blocked = PushErrorMapper.map(
        FirebaseException(
          plugin: 'firebase_messaging',
          code: 'permission-blocked',
          message: 'The notification permission was not granted and blocked.',
        ),
      );
      expect(blocked.code, 'NOTIF_DENIED');

      final unknown = PushErrorMapper.map(Exception('weird'));
      expect(unknown.code, 'FCM_TOKEN_FAILED');
      expect(unknown.message, isNot(contains('server')));
      expect(PushErrorMapper.isRetryable(Exception('weird')), isFalse);
    });

    test(
      'syncTokenIfPermitted menyinkronkan token setelah login tanpa memunculkan prompt izin',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final transport = _RecordingRpcTransport();
        final messaging = _FakeFirebaseMessaging()
          ..permissionStatus = AuthorizationStatus.notDetermined;
        final push = PushNotificationService(
          rpcGateway: SupabaseRpcGateway(transport),
          messaging: messaging,
        );
        addTearDown(() async {
          await push.dispose();
          await messaging.dispose();
        });

        // Started logged out -> nothing uploaded yet.
        await push.initialize(hasSignedInUser: false);
        expect(transport.calls, isEmpty);

        // User was already granted OS permission -> syncTokenIfPermitted uploads
        // token once signed in without triggering requestPermission().
        messaging.permissionStatus = AuthorizationStatus.authorized;
        final synced = await push.syncTokenIfPermitted();
        expect(synced, isTrue);
        expect(messaging.requestPermissionCalls, 0);
        expect(push.registeredToken, 'fcm-token-123');
        expect(transport.calls.length, 1);
        expect(transport.calls.single.fn, 'upsert_push_token');

        // Calling again in same session with same token avoids duplicate RPC.
        final syncedAgain = await push.syncTokenIfPermitted();
        expect(syncedAgain, isTrue);
        expect(transport.calls.length, 1);

        // Switching complex or forcing re-sync ensures push_tokens attaches cleanly.
        final syncedSwitch = await push.syncTokenIfPermitted(complexId: 'cx-2');
        expect(syncedSwitch, isTrue);
        expect(transport.calls.length, 2);

        final syncedSameComplex = await push.syncTokenIfPermitted(
          complexId: 'cx-2',
        );
        expect(syncedSameComplex, isTrue);
        expect(transport.calls.length, 2);

        final syncedForced = await push.syncTokenIfPermitted(
          complexId: 'cx-2',
          force: true,
        );
        expect(syncedForced, isTrue);
        expect(transport.calls.length, 3);

        // Rotated token on onTokenRefresh uploads automatically.
        messaging.tokenRefreshController.add('fcm-token-456');
        await Future<void>.delayed(Duration.zero);
        expect(push.registeredToken, 'fcm-token-456');
        expect(transport.calls.length, 4);
        expect(transport.calls.last.params['p_token'], 'fcm-token-456');
      },
    );
  });

  group('PushOptInBanner', () {
    setUp(() {
      PushOptInBanner.resetDismissedForTest();
    });

    testWidgets(
      'tampil di mode produksi saat token kosong dan hilang setelah diaktifkan',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final transport = _RecordingRpcTransport();
        final messaging = _FakeFirebaseMessaging();
        final rpc = SupabaseRpcGateway(transport);
        final push = PushNotificationService(
          rpcGateway: rpc,
          messaging: messaging,
        );
        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          cloudAuth: _FakeCloudAuth(pushService: push, rpcGateway: rpc),
          connectivityMonitor: _NoopConnectivityMonitor(),
        );
        addTearDown(() async {
          await push.dispose();
          await messaging.dispose();
          session.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AppSessionScope(
              session: session,
              child: const Scaffold(body: PushOptInBanner()),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey<String>('push_opt_in_banner')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('push_banner_activate_btn')),
        );
        await tester.pumpAndSettle();

        expect(push.registeredToken, 'fcm-token-123');
        expect(
          find.byKey(const ValueKey<String>('push_opt_in_banner')),
          findsNothing,
        );
      },
    );

    testWidgets('sembunyi saat tombol Nanti ditekan dan saat Demo Mode', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final transport = _RecordingRpcTransport();
      final messaging = _FakeFirebaseMessaging();
      final rpc = SupabaseRpcGateway(transport);
      final push = PushNotificationService(
        rpcGateway: rpc,
        messaging: messaging,
      );
      final prodSession = AppSession(
        SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
        cloudAuth: _FakeCloudAuth(pushService: push, rpcGateway: rpc),
        connectivityMonitor: _NoopConnectivityMonitor(),
      );
      addTearDown(() async {
        await push.dispose();
        await messaging.dispose();
        prodSession.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AppSessionScope(
            session: prodSession,
            child: const Scaffold(body: PushOptInBanner()),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('push_opt_in_banner')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('push_banner_dismiss_btn')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('push_opt_in_banner')),
        findsNothing,
      );

      // Demo mode never shows the banner.
      PushOptInBanner.resetDismissedForTest();
      final demoSession = AppSession(
        KomplekRepository.createPilotDemo(),
        cloudAuth: _FakeCloudAuth(pushService: push, rpcGateway: rpc),
        connectivityMonitor: _NoopConnectivityMonitor(),
      );
      addTearDown(demoSession.dispose);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AppSessionScope(
            session: demoSession,
            child: const Scaffold(body: PushOptInBanner()),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('push_opt_in_banner')),
        findsNothing,
      );
    });
  });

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

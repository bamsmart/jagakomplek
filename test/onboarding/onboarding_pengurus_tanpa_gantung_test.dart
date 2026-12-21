// 0118 & 0123: undangan pengurus tidak boleh menggantung, satu rumah hanya
// boleh satu pengurus, undangan link tanpa wajib nomor HP, dan kelancaran
// alur pembuatan komplek + FCM. Lihat docs/usecase/Onboarding.md.
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/app_version.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/connectivity_monitor.dart';
import 'package:jaga_komplek/data/services/firebase_supabase_bootstrap.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/main.dart' show AppRouterDelegate;
import 'package:jaga_komplek/ui/features/auth/login_and_pin_views.dart';
import 'package:jaga_komplek/ui/features/onboarding/intro_splash_view.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';
import 'package:jaga_komplek/ui/features/onboarding/start_choice_view.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/warga/bills_and_payment_views.dart'
    show PaymentDraftController;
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

Map<String, dynamic> _request({String? conflict}) => <String, dynamic>{
  'id': 'req-1',
  'role_code': 'bendahara',
  'role_label': 'Bendahara',
  'full_name': 'Rina',
  'house_label': 'A-02',
  'invited_by_name': 'Pak Ketua',
  'status': 'menunggu',
  'is_open': true,
  'requested_at': '2026-12-16T10:00:00Z',
  'house_conflict': ?conflict,
};

ComplexInvite _waitingInvite() => RemoteInviteRow.fromJson(<String, dynamic>{
  'code': 'ABCD2345',
  'kind': 'pengurus',
  'role_code': 'bendahara',
  'inviter_name': 'Pak Ketua',
  'created_at': '2026-12-16T09:55:00Z',
  'expires_at': '2026-12-16T10:05:00Z',
  'join_request_id': 'req-1',
  'join_request_status': 'menunggu',
  'join_request_name': 'Rina',
}).toComplexInvite();

Future<void> _openCommitteeLink(WidgetTester tester, _Fake fake) async {
  await tester.binding.setSurfaceSize(const Size(390, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  fake.answers['preview_invite'] = <String, dynamic>{
    'status': 'active',
    'kind': 'pengurus',
    'code': 'ABCD2345',
    'complex_name': 'Griya Asri',
    'role_code': 'bendahara',
    'inviter_name': 'Pak Ketua',
  };
  final session = AppSession(
    SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
    rpcGatewayOverride: SupabaseRpcGateway(fake),
    realtimeDebounceDuration: Duration.zero,
  )..pendingInviteCode = 'ABCD2345';
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      home: AppSessionScope(
        session: session,
        child: JoinWithCodeView(
          repository: session.repository,
          nav: AppNavigationController(initialRoute: AppRoute.joinInvite),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byKey(const ValueKey<String>('join_name_field')),
    'Rina Lestari',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('join_phone_field')),
    '081200000001',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('join_block_field')),
    'A',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('join_number_field')),
    '1',
  );
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey<String>('join_accept_btn')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Pratinjau dan pesan link yang sudah tutup', () {
    test('status permintaan dibaca dari request_status', () {
      RemoteInvitePreview preview(String? requestStatus) =>
          RemoteInvitePreview.fromJson(<String, dynamic>{
            'status': 'rejected',
            'kind': 'pengurus',
            'code': 'ABCD2345',
            'request_status': ?requestStatus,
          });
      expect(preview('kedaluwarsa').requestOutcome, JoinRequestOutcome.expired);
      expect(
        preview('dibatalkan').requestOutcome,
        JoinRequestOutcome.cancelled,
      );
      expect(preview('ditolak').requestOutcome, JoinRequestOutcome.rejected);
      // Server lama tanpa request_status tetap terbaca sebagai ditolak.
      expect(preview(null).requestOutcome, JoinRequestOutcome.rejected);
    });

    test('ditolak, kedaluwarsa, dan dibatalkan punya pesan sendiri', () {
      final messages = <String>{
        for (final outcome in JoinRequestOutcome.values)
          inviteStatusMessage(
            RemoteInviteStatus.rejected,
            InviteKind.pengurus,
            outcome: outcome,
          ),
      };
      expect(messages, hasLength(3));
      expect(
        inviteStatusMessage(
          RemoteInviteStatus.rejected,
          InviteKind.pengurus,
          outcome: JoinRequestOutcome.expired,
        ),
        contains('24 jam'),
      );
    });
  });

  group('Daftar undangan memberi tahu siapa yang menunggu', () {
    test('baris undangan membawa status permintaan', () {
      final invite = _waitingInvite();
      expect(invite.joinRequestId, 'req-1');
      expect(invite.joinRequestName, 'Rina');
      expect(invite.waitsForCommitteeApproval, isTrue);
      final approved = RemoteInviteRow.fromJson(<String, dynamic>{
        'code': 'ABCD2345',
        'kind': 'pengurus',
        'created_at': '2026-12-16T09:55:00Z',
        'expires_at': '2026-12-16T10:05:00Z',
        'used_at': '2026-12-16T10:10:00Z',
        'used_by_name': 'Rina',
        'join_request_status': 'disetujui',
      }).toComplexInvite();
      expect(approved.waitsForCommitteeApproval, isFalse);
    });

    test('HP satpam yang menunggu konfirmasi dihitung selama link berlaku', () {
      final guard = RemoteInviteRow.fromJson(<String, dynamic>{
        'code': 'SATP2345',
        'kind': 'satpam',
        'inviter_name': 'Pak Ketua',
        'created_at': '2026-12-16T09:00:00Z',
        'expires_at': '2026-12-17T09:00:00Z',
        'pending_at': '2026-12-16T09:30:00Z',
      }).toComplexInvite();
      expect(
        guard.waitsForGuardConfirmationAt(WibDateTime.wib(2026, 12, 16, 17)),
        isTrue,
      );
      expect(
        guard.waitsForGuardConfirmationAt(WibDateTime.wib(2026, 12, 18, 9)),
        isFalse,
      );
    });

    test('bentrok rumah ikut terbaca di permintaan', () {
      final row = RemoteCommitteeJoinRequest.fromJson(
        _request(conflict: 'Rumah A-02 sudah dipakai Bendahara Lama.'),
      );
      expect(row.houseConflict, contains('A-02'));
    });
  });

  group('Batal dan error rumah sama', () {
    test('batalkan permintaan memanggil RPC dengan kodenya', () async {
      final fake = _Fake()
        ..answers['cancel_my_committee_join_request'] = <String, dynamic>{
          'status': 'dibatalkan',
        };
      final res = await SupabaseRpcGateway(
        fake,
      ).cancelMyCommitteeJoinRequest('ABCD2345');
      expect(res.isSuccess, isTrue);
      expect(
        fake.lastParams['cancel_my_committee_join_request']?['p_code'],
        'ABCD2345',
      );
    });

    test('HOUSE_HAS_COMMITTEE memakai pesan dari server', () {
      const hint =
          'Rumah A-01 sudah dipakai pengurus lain. Satu rumah hanya boleh '
          'satu pengurus.';
      final mapped = SupabaseErrorMapper.map(
        const PostgrestException(
          message: 'HOUSE_HAS_COMMITTEE',
          code: 'P0001',
          hint: hint,
        ),
      );
      expect(mapped.code, 'HOUSE_HAS_COMMITTEE');
      expect(mapped.message, hint);
      // Tanpa hint tetap ada pesan yang jelas.
      final fallback = SupabaseErrorMapper.map(
        Exception('HOUSE_HAS_COMMITTEE'),
      );
      expect(fallback.message, contains('Satu rumah hanya boleh satu'));
    });
  });

  group('Notifikasi membuka layar yang benar', () {
    test('notifikasi onboarding diarahkan', () {
      AppRoute? route(String type) =>
          PushRouteResolver.resolveRoute(<String, dynamic>{'type': type});
      expect(route('committee_join_request'), AppRoute.pengurusDashboard);
      expect(route('guard_link_pending'), AppRoute.pengurusDashboard);
      expect(route('committee_join_approved'), AppRoute.pengurusDashboard);
      expect(route('committee_join_rejected'), AppRoute.wargaHome);
      expect(route('guard_link_approved'), AppRoute.satpamMasukShift);
    });
  });

  group('Layar gabung calon pengurus', () {
    testWidgets('rumah yang sudah dipakai pengurus lain memunculkan peringatan '
        'dan isian tetap terbuka', (tester) async {
      const hint =
          'Rumah A-01 sudah dipakai pengurus lain. Satu rumah hanya boleh '
          'satu pengurus. Periksa lagi blok dan nomor rumah Anda, atau '
          'hubungi ketua yang mengundang Anda.';
      final fake = _Fake()
        ..errors['accept_committee_invite_v2'] = const PostgrestException(
          message: 'HOUSE_HAS_COMMITTEE',
          code: 'P0001',
          hint: hint,
        );
      await _openCommitteeLink(tester, fake);

      final dialog = find.byKey(
        const ValueKey<String>('house_has_committee_dialog'),
      );
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.textContaining(hint)),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('house_has_committee_ok')),
      );
      await tester.pumpAndSettle();
      // Link belum terpakai: isian masih ada untuk membetulkan rumah.
      expect(
        find.byKey(const ValueKey<String>('join_accept_btn')),
        findsOneWidget,
      );
      expect(find.textContaining('Satu rumah hanya boleh'), findsWidgets);
      final session = AppSessionScope.maybeOf(
        tester.element(find.byType(JoinWithCodeView)),
      )!;
      expect(session.pendingInviteCode, 'ABCD2345');
    });

    testWidgets('menunggu persetujuan bisa dibatalkan sendiri', (tester) async {
      final fake = _Fake()
        ..answers['accept_committee_invite_v2'] = <String, dynamic>{
          'status': 'pending_approval',
          'complex_id': 'c1',
          'role_code': 'bendahara',
        }
        ..answers['cancel_my_committee_join_request'] = <String, dynamic>{
          'status': 'dibatalkan',
        };
      await _openCommitteeLink(tester, fake);

      expect(
        find.byKey(const ValueKey<String>('join_waiting_title')),
        findsOneWidget,
      );
      final session = AppSessionScope.maybeOf(
        tester.element(find.byType(JoinWithCodeView)),
      )!;
      // Kode disimpan supaya layar menunggu kembali setelah aplikasi ditutup.
      expect(session.pendingInviteCode, 'ABCD2345');

      await tester.tap(
        find.byKey(const ValueKey<String>('join_waiting_cancel_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('join_cancel_dialog')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('join_cancel_confirm')),
      );
      await tester.pumpAndSettle();

      expect(
        fake.lastParams['cancel_my_committee_join_request']?['p_code'],
        'ABCD2345',
      );
      expect(session.pendingInviteCode, isNull);
      expect(
        find.byKey(const ValueKey<String>('join_code_field')),
        findsOneWidget,
      );
    });

    testWidgets(
      'nomor HP dari undangan ketua tidak perlu diisi lagi oleh calon pengurus',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final fake = _Fake()
          ..answers['preview_invite'] = <String, dynamic>{
            'status': 'active',
            'kind': 'pengurus',
            'code': 'ABCD2345',
            'complex_name': 'Griya Asri',
            'role_code': 'bendahara',
            'inviter_name': 'Pak Ketua',
            'target_phone': '6281200000099',
          }
          ..answers['accept_committee_invite_v2'] = <String, dynamic>{
            'status': 'pending_approval',
            'complex_id': 'c1',
            'role_code': 'bendahara',
          };
        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(fake),
          realtimeDebounceDuration: Duration.zero,
        )..pendingInviteCode = 'ABCD2345';

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            home: AppSessionScope(
              session: session,
              child: JoinWithCodeView(
                repository: session.repository,
                nav: AppNavigationController(initialRoute: AppRoute.joinInvite),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('join_phone_field')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('join_invited_phone_display')),
          findsOneWidget,
        );
        expect(find.textContaining('0812-0000-0099'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey<String>('join_name_field')),
          'Yuliani',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('join_block_field')),
          'B',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('join_number_field')),
          '03',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('join_accept_btn')));
        await tester.pumpAndSettle();

        expect(
          fake.lastParams['accept_committee_invite_v2']?['p_phone'],
          '081200000099',
        );
        expect(
          find.byKey(const ValueKey<String>('join_waiting_title')),
          findsOneWidget,
        );
      },
    );
  });

  group('Kartu persetujuan ketua', () {
    testWidgets('muncul sendiri saat undangan berubah jadi menunggu', (
      tester,
    ) async {
      final fake = _Fake()
        ..listAnswers['list_committee_join_requests'] =
            const <Map<String, dynamic>>[];
      final repo = SupabaseSnapshotHydrator.buildRepository(
        profile: const RemoteSessionProfile(
          hasActiveComplex: true,
          complexId: 'c1',
          complexName: 'Griya Asri',
          userId: 'u_ketua',
          fullName: 'Pak Ketua',
          isApproved: true,
          committeeRoles: <String>['ketua'],
        ),
        snapshot: const RemoteComplexSnapshot(
          complexId: 'c1',
          houses: <Map<String, dynamic>>[],
          registrationRequests: <Map<String, dynamic>>[],
          bankAccounts: <Map<String, dynamic>>[],
          feeComponents: <Map<String, dynamic>>[],
          guards: <Map<String, dynamic>>[],
          checkpoints: <Map<String, dynamic>>[],
          announcements: <Map<String, dynamic>>[],
          complaints: <Map<String, dynamic>>[],
          configurations: <String, dynamic>{},
        ),
        clock: () => WibDateTime.wib(2026, 12, 16, 17),
      );
      final session = AppSession(
        repo,
        rpcGatewayOverride: SupabaseRpcGateway(fake),
        realtimeDebounceDuration: Duration.zero,
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          home: AppSessionScope(
            session: session,
            child: Scaffold(
              body: SingleChildScrollView(
                child: CommitteeJoinRequestsCard(repository: repo),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pump();
      expect(fake.calls['list_committee_join_requests'], 1);
      expect(
        find.byKey(const ValueKey<String>('join_request_card')),
        findsNothing,
      );

      // Calon pengurus membuka link: undangan berubah lewat realtime.
      fake.listAnswers['list_committee_join_requests'] = <Map<String, dynamic>>[
        _request(),
      ];
      repo.replaceInvitesFromServer(<ComplexInvite>[_waitingInvite()]);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();

      expect(fake.calls['list_committee_join_requests'], 2);
      expect(
        find.byKey(const ValueKey<String>('join_request_card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('join_request_approve_req-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('join_request_reject_req-1')),
        findsOneWidget,
      );
      expect(find.textContaining('Rina'), findsWidgets);
      expect(repo.onboardingApprovalsWaiting, 1);
    });

    testWidgets(
      'panel Ajak pengurus menampilkan tombol Setujui di atas daftar',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final fake = _Fake()
          ..listAnswers['list_committee_join_requests'] =
              <Map<String, dynamic>>[_request()]
          ..listAnswers['list_invites'] = <Map<String, dynamic>>[
            <String, dynamic>{
              'code': '5WTJ9JNW',
              'kind': 'pengurus',
              'role_code': 'bendahara',
              'inviter_name': 'Pak Ketua',
              'created_at': '2026-12-16T09:55:00Z',
              'expires_at': '2026-12-16T10:05:00Z',
              'used_at': '2026-12-16T09:57:00Z',
              'join_request_id': 'req-1',
              'join_request_status': 'menunggu',
              'join_request_name': 'Rina',
            },
          ];
        final repo = SupabaseSnapshotHydrator.buildRepository(
          profile: const RemoteSessionProfile(
            hasActiveComplex: true,
            complexId: 'c1',
            complexName: 'Griya Asri',
            userId: 'u_ketua',
            fullName: 'Pak Ketua',
            isApproved: true,
            committeeRoles: <String>['ketua'],
          ),
          snapshot: const RemoteComplexSnapshot(
            complexId: 'c1',
            houses: <Map<String, dynamic>>[],
            registrationRequests: <Map<String, dynamic>>[],
            bankAccounts: <Map<String, dynamic>>[],
            feeComponents: <Map<String, dynamic>>[],
            guards: <Map<String, dynamic>>[],
            checkpoints: <Map<String, dynamic>>[],
            announcements: <Map<String, dynamic>>[],
            complaints: <Map<String, dynamic>>[],
            configurations: <String, dynamic>{},
          ),
          clock: () => WibDateTime.wib(2026, 12, 16, 17),
        );
        final session = AppSession(
          repo,
          rpcGatewayOverride: SupabaseRpcGateway(fake),
          realtimeDebounceDuration: Duration.zero,
        );
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            home: AppSessionScope(
              session: session,
              child: Scaffold(
                body: SingleChildScrollView(child: InviteCommitteePanel(repo)),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();

        expect(
          find.byKey(const ValueKey<String>('join_request_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('join_request_approve_req-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('invite_row_5WTJ9JNW')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('invite_time_5WTJ9JNW')),
          findsOneWidget,
        );
        expect(find.textContaining('16 Des 2026 · 16.55 WIB'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('invite_approve_5WTJ9JNW')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('invite_reject_5WTJ9JNW')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'baris riwayat menampilkan ikon sesuai status, tanggal WIB, dan aksi inline Setujui/Tolak/Batalkan',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final fake = _Fake()
          ..answers['decide_committee_join_request'] = <String, dynamic>{
            'status': 'disetujui',
          }
          ..answers['revoke_invite'] = <String, dynamic>{}
          ..listAnswers['list_committee_join_requests'] =
              <Map<String, dynamic>>[_request()]
          ..listAnswers['list_invites'] = <Map<String, dynamic>>[
            <String, dynamic>{
              'code': 'JOINED11',
              'kind': 'pengurus',
              'role_code': 'bendahara',
              'inviter_name': 'Pak Ketua',
              'created_at': '2026-12-16T08:10:00Z',
              'expires_at': '2026-12-16T08:20:00Z',
              'used_at': '2026-12-16T08:12:00Z',
              'used_by_name': 'Yuliani',
              'join_request_id': 'req-0',
              'join_request_status': 'disetujui',
              'join_request_name': 'Yuliani',
            },
            <String, dynamic>{
              'code': '5WTJ9JNW',
              'kind': 'pengurus',
              'role_code': 'bendahara',
              'inviter_name': 'Pak Ketua',
              'created_at': '2026-12-16T09:55:00Z',
              'expires_at': '2026-12-16T10:05:00Z',
              'used_at': '2026-12-16T09:57:00Z',
              'join_request_id': 'req-1',
              'join_request_status': 'menunggu',
              'join_request_name': 'Rina',
            },
            <String, dynamic>{
              'code': 'CANC1234',
              'kind': 'pengurus',
              'role_code': 'bendahara',
              'inviter_name': 'Pak Ketua',
              'created_at': '2026-12-16T07:00:00Z',
              'expires_at': '2026-12-16T07:10:00Z',
              'used_at': '2026-12-16T07:02:00Z',
              'join_request_id': 'req-2',
              'join_request_status': 'dibatalkan',
              'join_request_name': 'Budi',
            },
            <String, dynamic>{
              'code': 'ACTIVE12',
              'kind': 'pengurus',
              'role_code': 'sekretaris',
              'inviter_name': 'Pak Ketua',
              'created_at': '2026-12-16T09:58:00Z',
              'expires_at': '2026-12-16T10:08:00Z',
            },
          ];
        final repo = SupabaseSnapshotHydrator.buildRepository(
          profile: const RemoteSessionProfile(
            hasActiveComplex: true,
            complexId: 'c1',
            complexName: 'Griya Asri',
            userId: 'u_ketua',
            fullName: 'Pak Ketua',
            isApproved: true,
            committeeRoles: <String>['ketua'],
          ),
          snapshot: const RemoteComplexSnapshot(
            complexId: 'c1',
            houses: <Map<String, dynamic>>[],
            registrationRequests: <Map<String, dynamic>>[],
            bankAccounts: <Map<String, dynamic>>[],
            feeComponents: <Map<String, dynamic>>[],
            guards: <Map<String, dynamic>>[],
            checkpoints: <Map<String, dynamic>>[],
            announcements: <Map<String, dynamic>>[],
            complaints: <Map<String, dynamic>>[],
            configurations: <String, dynamic>{},
          ),
          clock: () => WibDateTime.wib(2026, 12, 16, 17),
        );
        final session = AppSession(
          repo,
          rpcGatewayOverride: SupabaseRpcGateway(fake),
          realtimeDebounceDuration: Duration.zero,
        );
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            home: AppSessionScope(
              session: session,
              child: Scaffold(
                body: SingleChildScrollView(child: InviteCommitteePanel(repo)),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();

        // Hanya baris yang benar-benar disetujui memakai ikon centang hijau.
        expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('invite_row_CANC1234')),
            matching: find.byIcon(Icons.check_circle_rounded),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('invite_row_5WTJ9JNW')),
            matching: find.byIcon(Icons.hourglass_top_rounded),
          ),
          findsOneWidget,
        );

        // Baris aktif menampilkan tombol Batalkan (revoke) dan waktu WIB.
        expect(
          find.byKey(const ValueKey<String>('invite_revoke_ACTIVE12')),
          findsOneWidget,
        );
        expect(find.textContaining('16 Des 2026 · 16.58 WIB'), findsOneWidget);

        // Menekan Batalkan di baris aktif memanggil revoke_invite.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_revoke_ACTIVE12')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('invite_revoke_ACTIVE12')),
        );
        await tester.pumpAndSettle();
        expect(fake.calls['revoke_invite'], 1);
        expect(fake.lastParams['revoke_invite']?['p_code'], 'ACTIVE12');

        // Menekan Setujui langsung di baris menunggu memanggil decide_committee_join_request.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('invite_approve_5WTJ9JNW')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('invite_approve_5WTJ9JNW')),
        );
        await tester.pumpAndSettle();
        expect(fake.calls['decide_committee_join_request'], 1);
        expect(
          fake.lastParams['decide_committee_join_request'],
          <String, dynamic>{'p_request_id': 'req-1', 'p_approve': true},
        );
      },
    );
  });

  group('Pengurus yang sudah login tidak terjebak di undangan tidak berlaku', () {
    KomplekRepository cloudCommitteeRepo({required List<String> houseIds}) =>
        SupabaseSnapshotHydrator.buildRepository(
          profile: RemoteSessionProfile(
            hasActiveComplex: true,
            complexId: 'c1',
            complexName: 'Griya Asri',
            userId: 'u_pengurus',
            fullName: 'Pak Pengurus',
            isApproved: true,
            committeeRoles: const <String>['ketua'],
            houseIds: houseIds,
          ),
          snapshot: const RemoteComplexSnapshot(
            complexId: 'c1',
            houses: <Map<String, dynamic>>[],
            registrationRequests: <Map<String, dynamic>>[],
            bankAccounts: <Map<String, dynamic>>[],
            feeComponents: <Map<String, dynamic>>[],
            guards: <Map<String, dynamic>>[],
            checkpoints: <Map<String, dynamic>>[],
            announcements: <Map<String, dynamic>>[],
            complaints: <Map<String, dynamic>>[],
            configurations: <String, dynamic>{},
          ),
          clock: () => WibDateTime.wib(2026, 12, 16, 17),
        );

    testWidgets(
      'link tidak berlaku (cold start) mengembalikan pengurus ke beranda',
      (tester) async {
        final fake = _Fake()
          ..answers['preview_invite'] = <String, dynamic>{
            'status': 'expired',
            'kind': 'pengurus',
            'code': 'DEAD1234',
          };
        final repo = cloudCommitteeRepo(houseIds: const <String>['h1']);
        final session = AppSession(
          repo,
          rpcGatewayOverride: SupabaseRpcGateway(fake),
          realtimeDebounceDuration: Duration.zero,
        )..pendingInviteCode = 'DEAD1234';
        final nav = AppNavigationController(initialRoute: AppRoute.joinInvite);

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            home: AppSessionScope(
              session: session,
              child: JoinWithCodeView(repository: repo, nav: nav),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(session.pendingInviteCode, isNull);
        expect(nav.currentRoute, AppRoute.wargaHome);
        expect(find.textContaining('Undangan tidak berlaku'), findsOneWidget);
      },
    );

    testWidgets(
      'pengurus tanpa rumah diarahkan ke dasbor saat membuka link tidak berlaku',
      (tester) async {
        final fake = _Fake()
          ..answers['preview_invite'] = <String, dynamic>{
            'status': 'used',
            'kind': 'pengurus',
            'code': 'DEAD1234',
          };
        final repo = cloudCommitteeRepo(houseIds: const <String>[]);
        final session = AppSession(
          repo,
          rpcGatewayOverride: SupabaseRpcGateway(fake),
          realtimeDebounceDuration: Duration.zero,
        )..pendingInviteCode = 'DEAD1234';
        final nav = AppNavigationController(initialRoute: AppRoute.joinInvite);

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            home: AppSessionScope(
              session: session,
              child: JoinWithCodeView(repository: repo, nav: nav),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(session.pendingInviteCode, isNull);
        expect(nav.currentRoute, AppRoute.pengurusDashboard);
      },
    );

    test(
      'deep link saat sudah di dasbor menumpuk halaman gabung tanpa menghapus riwayat',
      () async {
        final repo = cloudCommitteeRepo(houseIds: const <String>['h1']);
        final session = AppSession(
          repo,
          realtimeDebounceDuration: Duration.zero,
        );
        final nav = AppNavigationController(
          initialRoute: AppRoute.pengurusDashboard,
        );
        final draft = PaymentDraftController.forRepository(repo);
        final delegate = AppRouterDelegate(
          session: session,
          repository: repo,
          nav: nav,
          paymentDraft: draft,
        );
        addTearDown(() {
          delegate.dispose();
          draft.dispose();
          nav.dispose();
          session.dispose();
        });

        await delegate.setNewRoutePath(AppRoute.joinInvite);
        expect(nav.stack, <AppRoute>[
          AppRoute.pengurusDashboard,
          AppRoute.joinInvite,
        ]);
      },
    );

    testWidgets(
      'tombol kembali dari halaman gabung mengembalikan pengurus ke beranda',
      (tester) async {
        final repo = cloudCommitteeRepo(houseIds: const <String>['h1']);
        final session = AppSession(
          repo,
          realtimeDebounceDuration: Duration.zero,
        );
        final nav = AppNavigationController(initialRoute: AppRoute.joinInvite);

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            home: AppSessionScope(
              session: session,
              child: JoinWithCodeView(repository: repo, nav: nav),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Kembali'));
        await tester.pumpAndSettle();

        expect(nav.currentRoute, AppRoute.wargaHome);
      },
    );
  });

  group(
    'Alur mulus pembuatan komplek, share link in-app, dan FCM persetujuan (0123)',
    () {
      test(
        'membuka persiapan komplek baru menghapus pendingInviteCode lama agar tidak memicu undangan tidak berlaku',
        () async {
          final fake = _Fake()
            ..answers['get_my_session_profile'] = <String, dynamic>{
              'has_active_complex': true,
              'complex_id': 'c_new',
              'complex_name': 'Griya Baru',
              'user_id': 'u_ketua',
              'full_name': 'Pak Ketua',
              'is_approved': true,
              'committee_roles': <String>['ketua'],
              'house_ids': <String>['h1'],
            };
          final push = _FakePushService();
          final rpc = SupabaseRpcGateway(fake);
          final session =
              AppSession(
                  SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
                  cloudAuth: _FakeCloudAuth(pushService: push, rpcGateway: rpc),
                  rpcGatewayOverride: rpc,
                  connectivityMonitor: _NoopConnectivityMonitor(),
                  realtimeDebounceDuration: Duration.zero,
                  fetchSnapshotOverride: (complexId) async =>
                      AppSuccess<RemoteComplexSnapshot>(
                        RemoteComplexSnapshot(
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
                        ),
                      ),
                )
                ..pendingInviteCode = 'DEAD9999'
                ..postLoginIntent = AppRoute.pengurusPersiapan;
          addTearDown(() async {
            await push.dispose();
            session.dispose();
          });

          final res = await session.hydrateActiveCloudComplex();
          expect(res.isSuccess, isTrue);
          expect(session.pendingInviteCode, isNull);
          expect(session.initialRoute, AppRoute.pengurusPersiapan);
          expect(push.syncCalls.any((c) => c.complexId == 'c_new'), isTrue);
        },
      );

      testWidgets(
        'InviteCommitteePanel mode cloud membuat link tanpa nomor WhatsApp dan menampilkan Salin link / Bagikan',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(390, 1200));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final fake = _Fake()
            ..answers['create_committee_invite'] = <String, dynamic>{
              'value': 'LINK7788',
            }
            ..listAnswers['list_invites'] = const <Map<String, dynamic>>[]
            ..listAnswers['list_committee_join_requests'] =
                const <Map<String, dynamic>>[];
          final repo = SupabaseSnapshotHydrator.buildRepository(
            profile: const RemoteSessionProfile(
              hasActiveComplex: true,
              complexId: 'c1',
              complexName: 'Griya Asri',
              userId: 'u_ketua',
              fullName: 'Pak Ketua',
              isApproved: true,
              committeeRoles: <String>['ketua'],
            ),
            snapshot: const RemoteComplexSnapshot(
              complexId: 'c1',
              houses: <Map<String, dynamic>>[],
              registrationRequests: <Map<String, dynamic>>[],
              bankAccounts: <Map<String, dynamic>>[],
              feeComponents: <Map<String, dynamic>>[],
              guards: <Map<String, dynamic>>[],
              checkpoints: <Map<String, dynamic>>[],
              announcements: <Map<String, dynamic>>[],
              complaints: <Map<String, dynamic>>[],
              configurations: <String, dynamic>{},
            ),
            clock: () => WibDateTime.wib(2026, 12, 16, 17),
          );
          final session = AppSession(
            repo,
            rpcGatewayOverride: SupabaseRpcGateway(fake),
            realtimeDebounceDuration: Duration.zero,
          );

          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: appLocalizationsDelegates,
              home: AppSessionScope(
                session: session,
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: InviteCommitteePanel(repo),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 20));
          await tester.pump();

          expect(
            find.byKey(const ValueKey<String>('invite_phone_field')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey<String>('invite_create_btn')),
            findsOneWidget,
          );

          await tester.tap(
            find.byKey(const ValueKey<String>('invite_create_btn')),
          );
          await tester.pumpAndSettle();

          expect(
            fake.lastParams['create_committee_invite']?.containsKey(
              'p_target_phone',
            ),
            isFalse,
          );
          expect(
            find.byKey(const ValueKey<String>('invite_code_text')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('invite_copy_btn')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('invite_share_btn')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'layar menunggu merespons FCM committee_join_approved dan preview status approved tanpa Undangan tidak berlaku',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(390, 1400));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final fake = _Fake()
            ..answers['preview_invite'] = <String, dynamic>{
              'status': 'active',
              'kind': 'pengurus',
              'code': 'ABCD2345',
              'complex_id': 'c1',
              'complex_name': 'Griya Asri',
              'role_code': 'bendahara',
              'inviter_name': 'Pak Ketua',
            }
            ..answers['accept_committee_invite_v2'] = <String, dynamic>{
              'status': 'pending_approval',
              'complex_id': 'c1',
              'role_code': 'bendahara',
            }
            ..listAnswers['my_complexes'] = <Map<String, dynamic>>[
              <String, dynamic>{
                'complex_id': 'c1',
                'complex_name': 'Griya Asri',
                'is_active_choice': true,
              },
            ]
            ..answers['switch_active_complex'] = const <String, dynamic>{}
            ..answers['get_my_session_profile'] = <String, dynamic>{
              'has_active_complex': true,
              'complex_id': 'c1',
              'complex_name': 'Griya Asri',
              'user_id': 'u_bendahara',
              'full_name': 'Rina Lestari',
              'is_approved': true,
              'committee_roles': <String>['bendahara'],
              'house_ids': <String>['h_a2'],
            };
          final push = _FakePushService();
          final rpc = SupabaseRpcGateway(fake);
          final session = AppSession(
            SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
            cloudAuth: _FakeCloudAuth(pushService: push, rpcGateway: rpc),
            rpcGatewayOverride: rpc,
            connectivityMonitor: _NoopConnectivityMonitor(),
            realtimeDebounceDuration: Duration.zero,
            fetchSnapshotOverride: (complexId) async =>
                AppSuccess<RemoteComplexSnapshot>(
                  RemoteComplexSnapshot(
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
                    myOnboarding: const <String, dynamic>{
                      'profile_completed': false,
                      'missing': <String>[],
                    },
                  ),
                ),
          )..pendingInviteCode = 'ABCD2345';
          final nav = AppNavigationController(
            initialRoute: AppRoute.joinInvite,
          );
          addTearDown(() async {
            nav.dispose();
            await push.dispose();
            session.dispose();
          });

          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('id'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              home: AppSessionScope(
                session: session,
                child: JoinWithCodeView(
                  repository: session.repository,
                  nav: nav,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey<String>('join_name_field')),
            'Rina Lestari',
          );
          await tester.enterText(
            find.byKey(const ValueKey<String>('join_phone_field')),
            '081200000001',
          );
          await tester.enterText(
            find.byKey(const ValueKey<String>('join_block_field')),
            'A',
          );
          await tester.enterText(
            find.byKey(const ValueKey<String>('join_number_field')),
            '2',
          );
          await tester.pump();
          await tester.tap(
            find.byKey(const ValueKey<String>('join_accept_btn')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey<String>('join_waiting_title')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('activate_push_btn')),
            findsOneWidget,
          );
          expect(
            push.syncCalls.any((c) => c.complexId == 'c1' && c.force),
            isTrue,
          );

          // Ketua approves -> server preview now returns 'approved' and FCM arrives.
          fake.answers['preview_invite'] = <String, dynamic>{
            'status': 'approved',
            'request_status': 'disetujui',
            'kind': 'pengurus',
            'code': 'ABCD2345',
            'complex_id': 'c1',
            'complex_name': 'Griya Asri',
            'role_code': 'bendahara',
          };
          push.foregroundController.add(<String, dynamic>{
            'type': 'committee_join_approved',
            'complex_id': 'c1',
          });
          await tester.pumpAndSettle();

          expect(session.pendingInviteCode, isNull);
          expect(session.initialRoute, AppRoute.pengurusDashboard);
          expect(nav.currentRoute, AppRoute.pengurusDashboard);
          expect(find.textContaining('Undangan tidak berlaku'), findsNothing);
          expect(
            find.textContaining(
              'Selamat! Anda resmi bergabung sebagai Bendahara',
            ),
            findsOneWidget,
          );
        },
      );

      test(
        'hydrateActiveCloudComplex bersamaan menunggu hidrasi aktif lalu mengambil data terbaru',
        () async {
          final fake = _Fake()
            ..answers['get_my_session_profile'] = <String, dynamic>{
              'has_active_complex': false,
            };
          final firstSnapshot = Completer<void>();
          var fetchCalls = 0;
          final rpc = SupabaseRpcGateway(fake);
          final session = AppSession(
            SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
            rpcGatewayOverride: rpc,
            realtimeDebounceDuration: Duration.zero,
            fetchSnapshotOverride: (complexId) async {
              fetchCalls++;
              if (fetchCalls == 1) {
                await firstSnapshot.future;
              }
              return AppSuccess<RemoteComplexSnapshot>(
                RemoteComplexSnapshot(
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
                  myOnboarding: const <String, dynamic>{
                    'profile_completed': false,
                    'missing': <String>[],
                  },
                ),
              );
            },
          );
          addTearDown(session.dispose);

          // First call starts with no active complex, then switches to approved
          // committee while an explicit hydration is queued behind it.
          fake.answers['get_my_session_profile'] = <String, dynamic>{
            'has_active_complex': true,
            'complex_id': 'c1',
            'complex_name': 'Griya Asri',
            'user_id': 'u_bendahara',
            'full_name': 'Rina Lestari',
            'is_approved': true,
            'committee_roles': const <String>[],
            'house_ids': const <String>[],
          };
          final bgHydrate = session.hydrateActiveCloudComplex(
            preserveRoute: true,
          );
          await Future<void>.delayed(Duration.zero);

          fake.answers['get_my_session_profile'] = <String, dynamic>{
            'has_active_complex': true,
            'complex_id': 'c1',
            'complex_name': 'Griya Asri',
            'user_id': 'u_bendahara',
            'full_name': 'Rina Lestari',
            'is_approved': true,
            'committee_roles': <String>['bendahara'],
            'house_ids': <String>['h_a2'],
          };
          session.postLoginIntent = AppRoute.pengurusDashboard;
          final explicitHydrate = session.hydrateActiveCloudComplex();
          firstSnapshot.complete();

          await bgHydrate;
          final explicitRes = await explicitHydrate;
          expect(explicitRes.isSuccess, isTrue);
          expect(fetchCalls, 2);
          expect(session.initialRoute, AppRoute.pengurusDashboard);
          expect(session.repository.config.complexId, 'c1');
        },
      );

      testWidgets(
        'jika hidrasi gagal setelah disetujui, layar menunggu menampilkan Muat ulang & masuk lalu masuk saat dicoba lagi',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(390, 1400));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final fake = _Fake()
            ..answers['preview_invite'] = <String, dynamic>{
              'status': 'active',
              'kind': 'pengurus',
              'code': 'ABCD2345',
              'complex_id': 'c1',
              'complex_name': 'Griya Asri',
              'role_code': 'bendahara',
              'inviter_name': 'Pak Ketua',
            }
            ..answers['accept_committee_invite_v2'] = <String, dynamic>{
              'status': 'pending_approval',
              'complex_id': 'c1',
              'role_code': 'bendahara',
            }
            ..listAnswers['my_complexes'] = <Map<String, dynamic>>[
              <String, dynamic>{
                'complex_id': 'c1',
                'complex_name': 'Griya Asri',
                'is_active_choice': true,
              },
            ]
            ..answers['switch_active_complex'] = const <String, dynamic>{}
            ..answers['get_my_session_profile'] = <String, dynamic>{
              'has_active_complex': true,
              'complex_id': 'c1',
              'complex_name': 'Griya Asri',
              'user_id': 'u_bendahara',
              'full_name': 'Rina Lestari',
              'is_approved': true,
              'committee_roles': <String>['bendahara'],
              'house_ids': <String>['h_a2'],
            };
          var failSnapshot = true;
          final push = _FakePushService();
          final rpc = SupabaseRpcGateway(fake);
          final session = AppSession(
            SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
            cloudAuth: _FakeCloudAuth(pushService: push, rpcGateway: rpc),
            rpcGatewayOverride: rpc,
            connectivityMonitor: _NoopConnectivityMonitor(),
            realtimeDebounceDuration: Duration.zero,
            fetchSnapshotOverride: (complexId) async {
              if (failSnapshot) {
                return const AppFailure<RemoteComplexSnapshot>(
                  AppException(
                    code: 'NETWORK_ERROR',
                    message: 'Koneksi terputus sementara.',
                  ),
                );
              }
              return AppSuccess<RemoteComplexSnapshot>(
                RemoteComplexSnapshot(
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
                ),
              );
            },
          )..pendingInviteCode = 'ABCD2345';
          final nav = AppNavigationController(
            initialRoute: AppRoute.joinInvite,
          );
          addTearDown(() async {
            nav.dispose();
            await push.dispose();
            session.dispose();
          });

          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('id'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              home: AppSessionScope(
                session: session,
                child: JoinWithCodeView(
                  repository: session.repository,
                  nav: nav,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey<String>('join_name_field')),
            'Rina Lestari',
          );
          await tester.enterText(
            find.byKey(const ValueKey<String>('join_phone_field')),
            '081200000001',
          );
          await tester.enterText(
            find.byKey(const ValueKey<String>('join_block_field')),
            'A',
          );
          await tester.enterText(
            find.byKey(const ValueKey<String>('join_number_field')),
            '2',
          );
          await tester.pump();
          await tester.tap(
            find.byKey(const ValueKey<String>('join_accept_btn')),
          );
          await tester.pumpAndSettle();

          fake.answers['preview_invite'] = <String, dynamic>{
            'status': 'approved',
            'request_status': 'disetujui',
            'kind': 'pengurus',
            'code': 'ABCD2345',
            'complex_id': 'c1',
            'complex_name': 'Griya Asri',
            'role_code': 'bendahara',
          };
          await tester.tap(
            find.byKey(const ValueKey<String>('join_waiting_check_btn')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey<String>('join_waiting_title')),
            findsOneWidget,
          );
          expect(find.text('Permintaan Anda sudah disetujui'), findsOneWidget);
          expect(find.text('Muat ulang & masuk'), findsOneWidget);
          expect(session.pendingInviteCode, 'ABCD2345');
          expect(nav.currentRoute, AppRoute.joinInvite);

          final previewCallsBeforeRetry = fake.calls['preview_invite'] ?? 0;
          failSnapshot = false;
          await tester.tap(
            find.byKey(const ValueKey<String>('join_waiting_check_btn')),
          );
          await tester.pumpAndSettle();

          expect(fake.calls['preview_invite'], previewCallsBeforeRetry);
          expect(session.pendingInviteCode, isNull);
          expect(session.initialRoute, AppRoute.pengurusDashboard);
          expect(nav.currentRoute, AppRoute.pengurusDashboard);
        },
      );

      testWidgets(
        'AppVersionFooter tampil di halaman onboarding dan autentikasi',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(390, 1400));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          AppVersionInfo.debugReset(override: '2.1.0+42');
          addTearDown(() => AppVersionInfo.debugReset());

          final demoRepo = KomplekRepository.createPilotDemo();
          final session = AppSession(demoRepo);
          final nav = AppNavigationController(initialRoute: AppRoute.login);
          addTearDown(() {
            nav.dispose();
            session.dispose();
          });

          Future<void> expectFooterOn(Widget page) async {
            await tester.pumpWidget(
              MaterialApp(
                locale: const Locale('id'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: appLocalizationsDelegates,
                home: AppSessionScope(session: session, child: page),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey<String>('app_version_footer')),
              findsOneWidget,
            );
            expect(find.text('Versi 2.1.0+42'), findsOneWidget);
          }

          await expectFooterOn(LoginView(repository: demoRepo, nav: nav));
          await expectFooterOn(StartChoiceView(nav: nav));
          await expectFooterOn(
            CreateComplexView(repository: demoRepo, nav: nav),
          );
          await expectFooterOn(
            JoinWithCodeView(repository: demoRepo, nav: nav),
          );
          await expectFooterOn(
            RegisterHouseView(repository: demoRepo, nav: nav),
          );
          await expectFooterOn(
            PendingApprovalView(repository: demoRepo, nav: nav),
          );
          await expectFooterOn(IntroSplashView(onFinished: () {}));
        },
      );
    },
  );
}

// 0118: undangan pengurus tidak boleh menggantung, dan satu rumah hanya
// boleh satu pengurus. Lihat docs/usecase/Onboarding.md.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _Fake implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> answers =
      <String, Map<String, dynamic>>{};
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
    return const <Map<String, dynamic>>[];
  }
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
        contains('7 hari'),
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
  });

  group('Kartu persetujuan ketua', () {
    testWidgets('muncul sendiri saat undangan berubah jadi menunggu', (
      tester,
    ) async {
      final fake = _Fake()
        ..answers['list_committee_join_requests'] = <String, dynamic>{
          'value': <Map<String, dynamic>>[],
        };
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
      fake.answers['list_committee_join_requests'] = <String, dynamic>{
        'value': <Map<String, dynamic>>[_request()],
      };
      repo.replaceInvitesFromServer(<ComplexInvite>[_waitingInvite()]);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();

      expect(fake.calls['list_committee_join_requests'], 2);
      expect(
        find.byKey(const ValueKey<String>('join_request_card')),
        findsOneWidget,
      );
      expect(find.textContaining('Rina'), findsWidgets);
      expect(repo.onboardingApprovalsWaiting, 1);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRpcTransport implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> responses =
      <String, Map<String, dynamic>>{};
  final Map<String, List<Map<String, dynamic>>> listResponses =
      <String, List<Map<String, dynamic>>>{};
  final Map<String, Map<String, dynamic>> lastParams =
      <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastParams[functionName] = params;
    final res = responses[functionName];
    if (res == null) throw StateError('Missing RPC handler for $functionName');
    return res;
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastParams[functionName] = params;
    return listResponses[functionName] ?? const <Map<String, dynamic>>[];
  }
}

Future<void> _pumpJoin(
  WidgetTester tester,
  _FakeRpcTransport rpc, {
  String? pendingCode,
}) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final session = AppSession(
    SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
    rpcGatewayOverride: SupabaseRpcGateway(rpc),
    realtimeDebounceDuration: Duration.zero,
  );
  if (pendingCode != null) session.pendingInviteCode = pendingCode;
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
}

Future<void> _enterCode(WidgetTester tester, String code) async {
  await tester.enterText(
    find.byKey(const ValueKey<String>('join_code_field')),
    code,
  );
  await tester.tap(find.byKey(const ValueKey<String>('join_next_btn')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Tahap 2.1: pratinjau undangan', () {
    test('respons aktif dan mati dibaca dengan benar', () {
      final active = RemoteInvitePreview.fromJson(<String, dynamic>{
        'status': 'active',
        'kind': 'pengurus',
        'code': 'ABCD2345',
        'complex_name': 'Griya Asri',
        'role_code': 'koordinator_keamanan',
        'inviter_name': 'Ibu Ratna',
      });
      expect(active.isActive, isTrue);
      expect(active.kind, InviteKind.pengurus);
      expect(
        CommitteePosition.fromServerCode(active.roleCode),
        CommitteePosition.koordinatorKeamanan,
      );
      final used = RemoteInvitePreview.fromJson(<String, dynamic>{
        'status': 'used',
        'kind': 'satpam',
        'code': 'X',
      });
      expect(used.isActive, isFalse);
      expect(used.complexName, isNull);
      expect(
        RemoteInvitePreview.fromJson(<String, dynamic>{
          'status': 'not_found',
          'code': 'ZZ',
        }).status,
        RemoteInviteStatus.notFound,
      );
    });

    test('status approved membawa complexId untuk masuk dasbor mulus', () {
      final approved = RemoteInvitePreview.fromJson(<String, dynamic>{
        'status': 'approved',
        'kind': 'pengurus',
        'code': 'ABCD2345',
        'complex_id': 'cx-approved-1',
        'complex_name': 'Griya Asri',
        'role_code': 'bendahara',
      });
      expect(approved.status, RemoteInviteStatus.approved);
      expect(approved.complexId, 'cx-approved-1');
      expect(approved.isActive, isFalse);
      expect(
        inviteStatusMessage(RemoteInviteStatus.approved, InviteKind.pengurus),
        isEmpty,
      );
    });

    test('setiap status punya pesan sendiri', () {
      final messages = <String>{
        for (final s in RemoteInviteStatus.values)
          if (s != RemoteInviteStatus.active &&
              s != RemoteInviteStatus.pendingApproval &&
              s != RemoteInviteStatus.approved)
            inviteStatusMessage(s, InviteKind.pengurus),
      };
      expect(messages.length, 5);
      expect(
        inviteStatusMessage(RemoteInviteStatus.used, InviteKind.satpam),
        contains('koordinator keamanan'),
      );
    });

    test('kesalahan undangan v2 dipetakan ke pesan yang jelas', () {
      expect(
        SupabaseErrorMapper.map(Exception('INVITE_REVOKED')).code,
        'INVITE_REVOKED',
      );
      expect(
        SupabaseErrorMapper.map(Exception('TOO_MANY_ATTEMPTS')).code,
        'TOO_MANY_ATTEMPTS',
      );
      expect(
        SupabaseErrorMapper.map(Exception('SELF_APPROVAL')).code,
        'SELF_APPROVAL',
      );
      expect(
        SupabaseErrorMapper.map(Exception('GUARD_ALREADY_LINKED')).code,
        'GUARD_ALREADY_LINKED',
      );
    });
  });

  group('Tahap 2.2–2.3: undangan & pengurus dari server', () {
    test('acceptCommitteeInviteV2 mengirim rumah dan status sewa', () async {
      final rpc = _FakeRpcTransport()
        ..responses['accept_committee_invite_v2'] = <String, dynamic>{
          'complex_id': 'c1',
          'house_pending': true,
        };
      final res = await SupabaseRpcGateway(rpc).acceptCommitteeInviteV2(
        code: 'ABCD2345',
        fullName: 'Bu Bendahara',
        phone: '081233334444',
        houseBlock: 'B',
        houseNumber: '3',
        houseRented: true,
      );
      expect(res.valueOrNull!.housePending, isTrue);
      final p = rpc.lastParams['accept_committee_invite_v2']!;
      expect(p['p_house_block'], 'B');
      expect(p['p_house_number'], '3');
      expect(p['p_house_status'], 'rented');
    });

    test('snapshot mengisi daftar pengurus dan undangan, langkah Ajak '
        'pengurus tercentang', () {
      final repo = SupabaseSnapshotHydrator.buildRepository(
        profile: const RemoteSessionProfile(
          hasActiveComplex: true,
          complexId: 'c1',
          complexName: 'Griya Asri',
          userId: 'u_ketua',
          fullName: 'Ibu Ratna',
          isApproved: true,
          committeeRoles: <String>['ketua'],
        ),
        snapshot: const RemoteComplexSnapshot(
          complexId: 'c1',
          houses: <Map<String, dynamic>>[],
          registrationRequests: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'r1',
              'user_id': 'u_bendahara',
              'proposed_block': 'B',
              'proposed_number': '3',
              'member_type': 'tenant',
              'status': 'pending',
            },
          ],
          bankAccounts: <Map<String, dynamic>>[],
          feeComponents: <Map<String, dynamic>>[],
          guards: <Map<String, dynamic>>[],
          checkpoints: <Map<String, dynamic>>[],
          announcements: <Map<String, dynamic>>[],
          complaints: <Map<String, dynamic>>[],
          configurations: <String, dynamic>{},
          committeeMembers: <Map<String, dynamic>>[
            <String, dynamic>{
              'user_id': 'u_ketua',
              'full_name': 'Ibu Ratna',
              'role_codes': <String>['ketua'],
              'has_house': true,
            },
            <String, dynamic>{
              'user_id': 'u_bendahara',
              'full_name': 'Bu Sari',
              'role_codes': <String>['bendahara'],
              'house_pending': true,
            },
          ],
          invites: <Map<String, dynamic>>[
            <String, dynamic>{
              'code': 'ABCD2345',
              'kind': 'pengurus',
              'role_code': 'bendahara',
              'inviter_name': 'Ibu Ratna',
              'used_by_name': 'Bu Sari',
              'created_at': '2026-12-01T01:00:00Z',
              'expires_at': '2026-12-08T01:00:00Z',
              'used_at': '2026-12-02T01:00:00Z',
            },
          ],
        ),
        clock: () => WibDateTime.wib(2026, 12, 10, 9),
      );
      expect(repo.readiness.isDone(ReadinessItem.pengurusBergabung), isTrue);
      expect(
        repo.filledCommitteePositions,
        containsAll(<CommitteePosition>[
          CommitteePosition.ketua,
          CommitteePosition.bendahara,
        ]),
      );
      expect(repo.invites.single.isUsed, isTrue);
      expect(repo.invites.single.position, CommitteePosition.bendahara);
      expect(repo.registrationRequests.single.requesterUserId, 'u_bendahara');
    });
  });

  group('Tahap 2.4: layar Gabung memilih jalur dari pratinjau', () {
    testWidgets('kode pengurus menampilkan jabatan, komplek, dan isian rumah', (
      WidgetTester tester,
    ) async {
      final rpc = _FakeRpcTransport()
        ..responses['preview_invite'] = <String, dynamic>{
          'status': 'active',
          'kind': 'pengurus',
          'code': 'ABCD2345',
          'complex_name': 'Griya Asri',
          'role_code': 'bendahara',
          'inviter_name': 'Ibu Ratna',
        };
      await _pumpJoin(tester, rpc);
      await _enterCode(tester, 'ABCD2345');
      expect(find.textContaining('Bendahara di Griya Asri'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('join_block_field')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('join_house_rented')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('pengurus yang menyewakan rumahnya dikirim sebagai pemilik', (
      WidgetTester tester,
    ) async {
      final rpc = _FakeRpcTransport()
        ..responses['preview_invite'] = <String, dynamic>{
          'status': 'active',
          'kind': 'pengurus',
          'code': 'ABCD2345',
          'complex_name': 'Griya Asri',
          'role_code': 'bendahara',
          'inviter_name': 'Ibu Ratna',
        }
        ..responses['accept_committee_invite_v2'] = <String, dynamic>{
          'status': 'pending_approval',
          'complex_id': 'c1',
          'role_code': 'bendahara',
        };
      await _pumpJoin(tester, rpc);
      await _enterCode(tester, 'ABCD2345');
      Finder key(String k) => find.byKey(ValueKey<String>(k));
      await tester.enterText(key('join_name_field'), 'Bu Bendahara');
      await tester.enterText(key('join_phone_field'), '081233334444');
      await tester.enterText(key('join_block_field'), 'b');
      await tester.enterText(key('join_number_field'), '3');
      await tester.ensureVisible(key('join_member_tenant'));
      await tester.tap(key('join_member_tenant'));
      await tester.pumpAndSettle();
      expect(key('join_house_rented'), findsNothing);
      await tester.tap(key('join_member_owner'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(key('join_house_rented'));
      await tester.tap(key('join_house_rented'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(key('join_accept_btn'));
      await tester.pumpAndSettle();
      await tester.tap(key('join_accept_btn'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final sent = rpc.lastParams['accept_committee_invite_v2']!;
      expect(sent['p_member_type'], 'owner');
      expect(sent['p_house_status'], 'rented');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('kode satpam menampilkan nama satpam dan isian PIN', (
      WidgetTester tester,
    ) async {
      final rpc = _FakeRpcTransport()
        ..responses['preview_invite'] = <String, dynamic>{
          'status': 'active',
          'kind': 'satpam',
          'code': 'SATP2345',
          'complex_name': 'Griya Asri',
          'guard_name': 'Pak Budi',
          'inviter_name': 'Pak Yusuf',
        };
      await _pumpJoin(tester, rpc);
      await _enterCode(tester, 'SATP2345');
      expect(find.textContaining('Halo Pak Budi'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('join_pin_field')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('kode kedaluwarsa memberi pesan dan menghapus kode tersimpan', (
      WidgetTester tester,
    ) async {
      final rpc = _FakeRpcTransport()
        ..responses['preview_invite'] = <String, dynamic>{
          'status': 'expired',
          'kind': 'pengurus',
          'code': 'OLDC2345',
        };
      await _pumpJoin(tester, rpc, pendingCode: 'OLDC2345');
      // The saved link is checked on open (Tahap 2.7).
      expect(rpc.lastParams['preview_invite']?['p_code'], 'OLDC2345');
      // Kartu jelas di halaman plus notifikasi, dan kotak kode dikosongkan
      // untuk kode baru.
      expect(find.textContaining('sudah kedaluwarsa'), findsWidgets);
      expect(
        find.byKey(const ValueKey<String>('invite_inactive_card')),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsOneWidget);
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('join_code_field')),
      );
      expect(field.controller!.text, isEmpty);
      final session = AppSessionScope.maybeOf(
        tester.element(find.byType(JoinWithCodeView)),
      )!;
      expect(session.pendingInviteCode, isNull);
    });

    testWidgets('kode terpakai dan tidak dikenal tidak membuat crash', (
      WidgetTester tester,
    ) async {
      final rpc = _FakeRpcTransport()
        ..responses['preview_invite'] = <String, dynamic>{
          'status': 'used',
          'kind': 'satpam',
          'code': 'USED2345',
        };
      await _pumpJoin(tester, rpc);
      await _enterCode(tester, 'USED2345');
      expect(find.textContaining('sudah dipakai'), findsWidgets);
      rpc.responses['preview_invite'] = <String, dynamic>{
        'status': 'not_found',
        'code': 'NOPE2345',
      };
      await _enterCode(tester, 'NOPE2345');
      expect(find.textContaining('tidak ditemukan'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('Tahap 2.5: pengurus tidak menyetujui rumahnya sendiri', () {
    test('repositori menolak persetujuan atas pengajuan sendiri', () {
      final repo = SupabaseSnapshotHydrator.buildRepository(
        profile: const RemoteSessionProfile(
          hasActiveComplex: true,
          complexId: 'c1',
          complexName: 'Griya Asri',
          userId: 'u_bendahara',
          fullName: 'Bu Sari',
          isApproved: true,
          committeeRoles: <String>['bendahara'],
        ),
        snapshot: const RemoteComplexSnapshot(
          complexId: 'c1',
          houses: <Map<String, dynamic>>[],
          registrationRequests: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'r1',
              'user_id': 'u_bendahara',
              'proposed_block': 'B',
              'proposed_number': '3',
              'member_type': 'tenant',
              'status': 'pending',
            },
          ],
          bankAccounts: <Map<String, dynamic>>[],
          feeComponents: <Map<String, dynamic>>[],
          guards: <Map<String, dynamic>>[],
          checkpoints: <Map<String, dynamic>>[],
          announcements: <Map<String, dynamic>>[],
          complaints: <Map<String, dynamic>>[],
          configurations: <String, dynamic>{},
        ),
        clock: () => WibDateTime.wib(2026, 12, 10, 9),
      );
      final res = repo.reviewResidentRegistration(
        requestId: 'r1',
        approve: true,
      );
      expect(res.isFailure, isTrue);
      expect(res.errorOrNull!.code, 'SELF_APPROVAL');
    });
  });
}

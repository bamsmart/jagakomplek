import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/committee_access_backend.dart';
import 'package:jaga_komplek/domain/models/committee_access.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_access_card.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ResignBackend implements CommitteeAccessBackend {
  _ResignBackend(this.members, {this.fail = false});

  final List<CommitteeAccessMember> members;
  final bool fail;
  int resignCalls = 0;

  @override
  bool get supportsRemoval => true;

  @override
  Future<AppResult<List<CommitteeAccessMember>>> listMembers() async =>
      AppSuccess(members);

  @override
  Future<AppResult<List<CommitteeRemovalRequest>>>
  listRemovalRequests() async => const AppSuccess(<CommitteeRemovalRequest>[]);

  @override
  Future<AppResult<bool>> setAuditorCanManage(bool enabled) async =>
      AppSuccess(enabled);

  @override
  Future<AppResult<void>> requestRemoval({
    required String targetUserId,
    required String reason,
  }) async => const AppSuccess<void>(null);

  @override
  Future<AppResult<void>> approveRemoval(String requestId) async =>
      const AppSuccess<void>(null);

  @override
  Future<AppResult<void>> cancelRemoval(
    String requestId, {
    String? reason,
  }) async => const AppSuccess<void>(null);

  @override
  Future<AppResult<void>> resign({String? reason}) async {
    resignCalls++;
    if (fail) {
      return const AppFailure(
        AppException(code: 'LAST_COMMITTEE', message: 'Pengurus terakhir.'),
      );
    }
    return const AppSuccess<void>(null);
  }
}

Widget _host(
  KomplekRepository repo,
  CommitteeAccessBackend backend,
  Future<void> Function() onResigned,
) {
  return MaterialApp(
    locale: const Locale('id'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: appLocalizationsDelegates,
    home: Scaffold(
      body: SingleChildScrollView(
        child: CommitteeAccessCard(
          repository: repo,
          backend: backend,
          onResigned: onResigned,
        ),
      ),
    ),
  );
}

void main() {
  group('Keluar dari aplikasi', () {
    testWidgets('selalu bertanya "Yakin Anda keluar?" lalu ke halaman masuk', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = KomplekRepository.createPilotDemo();
      final nav = AppNavigationController();
      await tester.pumpWidget(
        JagaKomplekApp(repository: repo, navController: nav),
      );
      await tester.pumpAndSettle();
      nav.go(AppRoute.wargaProfil);
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey<String>('switch_account_btn'));
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(find.text('Yakin Anda keluar?'), findsOneWidget);
      expect(find.textContaining('Semua sesi di HP ini'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('sign_out_cancel_btn')),
      );
      await tester.pumpAndSettle();
      expect(nav.currentRoute, AppRoute.wargaProfil);

      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sign_out_confirm_btn')),
      );
      await tester.pumpAndSettle();
      expect(nav.currentRoute, AppRoute.login);
    });

    test('hapus sesi membuang draf & undangan, tema tetap', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'jk_pending_invite_code_v1': 'ABC123',
        'jk_signed_in_v1': true,
        'jk_push_banner_dismissed_v1': true,
        'create_complex_draft_v1_user-1': '{}',
        'app_theme_variant': 'kawung',
        'jk_intro_splash_seen_v1': true,
      });
      await AppSession.wipeLocalSessionPrefs();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('jk_pending_invite_code_v1'), isNull);
      expect(prefs.getBool('jk_signed_in_v1'), isNull);
      expect(prefs.getBool('jk_push_banner_dismissed_v1'), isNull);
      expect(prefs.getString('create_complex_draft_v1_user-1'), isNull);
      expect(prefs.getString('app_theme_variant'), 'kawung');
      expect(prefs.getBool('jk_intro_splash_seen_v1'), isTrue);
    });

    test(
      'Ganti akun bisa mempertahankan undangan yang sedang dibuka',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'jk_pending_invite_code_v1': 'ABC123',
          'create_complex_draft_v1_x': '{}',
        });
        await AppSession.wipeLocalSessionPrefs(keepPendingInvite: true);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('jk_pending_invite_code_v1'), 'ABC123');
        expect(prefs.getString('create_complex_draft_v1_x'), isNull);
      },
    );
  });

  group('Berhenti jadi pengurus', () {
    KomplekRepository ketuaRepo() {
      final repo = KomplekRepository.createPilotDemo();
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.ketua),
        ),
      );
      return repo;
    }

    List<CommitteeAccessMember> membersOf(KomplekRepository repo) =>
        <CommitteeAccessMember>[
          CommitteeAccessMember(
            userId: repo.currentUser.id,
            fullName: repo.currentUser.fullName,
            positions: const <CommitteePosition>[CommitteePosition.ketua],
            canManage: true,
            isMe: true,
          ),
        ];

    testWidgets('bertanya dulu, lalu keluar & hapus sesi setelah berhasil', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(420, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = ketuaRepo();
      final backend = _ResignBackend(membersOf(repo));
      var signedOut = 0;
      await tester.pumpWidget(_host(repo, backend, () async => signedOut++));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('committee_resign_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Yakin mau berhenti jadi pengurus?'), findsOneWidget);
      expect(find.textContaining('otomatis keluar'), findsOneWidget);

      // Batal: tidak ada yang terjadi.
      await tester.tap(
        find.byKey(const ValueKey<String>('committee_resign_cancel')),
      );
      await tester.pumpAndSettle();
      expect(backend.resignCalls, 0);
      expect(signedOut, 0);

      await tester.tap(
        find.byKey(const ValueKey<String>('committee_resign_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('committee_resign_confirm')),
      );
      await tester.pumpAndSettle();
      expect(backend.resignCalls, 1);
      expect(signedOut, 1);
    });

    testWidgets('gagal mundur: tetap masuk dan pesan server tampil', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(420, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = ketuaRepo();
      final backend = _ResignBackend(membersOf(repo), fail: true);
      var signedOut = 0;
      await tester.pumpWidget(_host(repo, backend, () async => signedOut++));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('committee_resign_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('committee_resign_confirm')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pengurus terakhir.'), findsOneWidget);
      expect(signedOut, 0);
    });
  });
}

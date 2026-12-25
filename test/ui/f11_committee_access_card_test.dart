import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/config/complex_config.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/committee_access_backend.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/committee_access.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_access_card.dart';

class _FakeBackend implements CommitteeAccessBackend {
  _FakeBackend({required this.members, this.requests = const []});

  List<CommitteeAccessMember> members;
  List<CommitteeRemovalRequest> requests;
  final List<String> calls = <String>[];

  @override
  bool get supportsRemoval => true;

  @override
  Future<AppResult<List<CommitteeAccessMember>>> listMembers() async =>
      AppSuccess(members);

  @override
  Future<AppResult<List<CommitteeRemovalRequest>>>
  listRemovalRequests() async => AppSuccess(requests);

  @override
  Future<AppResult<bool>> setAuditorCanManage(bool enabled) async {
    calls.add('toggle:$enabled');
    return AppSuccess(enabled);
  }

  @override
  Future<AppResult<void>> requestRemoval({
    required String targetUserId,
    required String reason,
  }) async {
    calls.add('remove:$targetUserId:$reason');
    return const AppSuccess<void>(null);
  }

  @override
  Future<AppResult<void>> approveRemoval(String requestId) async {
    calls.add('approve:$requestId');
    return const AppSuccess<void>(null);
  }

  @override
  Future<AppResult<void>> cancelRemoval(
    String requestId, {
    String? reason,
  }) async {
    calls.add(
      reason == null ? 'cancel:$requestId' : 'cancel:$requestId:$reason',
    );
    return const AppSuccess<void>(null);
  }

  @override
  Future<AppResult<void>> resign({String? reason}) async {
    calls.add('resign');
    return const AppFailure(
      AppException(
        code: 'LAST_COMMITTEE',
        message: 'Undang pengurus lain dulu sebelum mundur.',
      ),
    );
  }
}

Widget _host(KomplekRepository repo, CommitteeAccessBackend backend) {
  return MaterialApp(
    locale: const Locale('id'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: appLocalizationsDelegates,
    home: Scaffold(
      body: SingleChildScrollView(
        child: CommitteeAccessCard(repository: repo, backend: backend),
      ),
    ),
  );
}

void main() {
  group('F-11 UserAccount', () {
    const auditor = UserAccount(
      id: 'u-a',
      complexId: 'c',
      fullName: 'Pemeriksa',
      phone: '0812',
      primaryRole: AppRole.warga,
      committeePositions: <CommitteePosition>[CommitteePosition.pemeriksaKas],
    );

    test('pemeriksa kas baca saja sampai komplek menyalakan haknya', () {
      expect(auditor.isReadOnlyCommittee, isTrue);
      expect(auditor.canManageCommitteeFeatures, isFalse);
      final enabled = auditor.copyWith(auditorCanManage: true);
      expect(enabled.isReadOnlyCommittee, isFalse);
      expect(enabled.canManageCommitteeFeatures, isTrue);
      expect(enabled.canVerifyPayments, isTrue);
      expect(UserAccount.fromJson(enabled.toJson()).auditorCanManage, isTrue);
    });

    test('ComplexConfig menyimpan auditorCanManage', () {
      const cfg = ComplexConfig(complexId: 'c', complexName: 'K');
      expect(cfg.auditorCanManage, isFalse);
      final on = ComplexConfig.fromJson(
        cfg.copyWith(auditorCanManage: true).toJson(),
      );
      expect(on.auditorCanManage, isTrue);
    });

    test('RemoteCommitteeMember membaca is_me dan can_manage', () {
      final m = RemoteCommitteeMember.fromJson(<String, dynamic>{
        'user_id': 'u1',
        'full_name': 'Sari',
        'role_codes': <String>['pemeriksa_kas'],
        'is_me': true,
        'can_manage': true,
      });
      expect(m.isMe, isTrue);
      expect(m.canManage, isTrue);
      final access = m.toAccessMember();
      expect(access.positions, <CommitteePosition>[
        CommitteePosition.pemeriksaKas,
      ]);
      // Server lama tanpa can_manage: pemeriksa kas tunggal dianggap baca saja.
      final legacy = RemoteCommitteeMember.fromJson(<String, dynamic>{
        'user_id': 'u2',
        'role_codes': <String>['pemeriksa_kas'],
      });
      expect(legacy.canManage, isFalse);
    });

    test('repository menyamakan hak pemeriksa kas saat config berubah', () {
      final repo = KomplekRepository.createPilotDemo();
      final auditorAccount = repo.demoAccounts.firstWhere(
        (u) => u.isAuditorOnly,
      );
      repo.switchDemoAccount(auditorAccount);
      expect(repo.currentUser.canManageCommitteeFeatures, isFalse);
      repo.applySlicePatch(
        config: repo.config.copyWith(auditorCanManage: true),
      );
      expect(repo.currentUser.canManageCommitteeFeatures, isTrue);
    });
  });

  testWidgets('F-11: kartu Akses pengurus menampilkan hak, saklar, usulan', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = KomplekRepository.createPilotDemo();
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(CommitteePosition.ketua),
      ),
    );
    final me = repo.currentUser;
    expect(me.canManageCommitteeFeatures, isTrue);
    final backend = _FakeBackend(
      members: <CommitteeAccessMember>[
        CommitteeAccessMember(
          userId: me.id,
          fullName: me.fullName,
          positions: me.committeePositions,
          canManage: true,
          isMe: true,
        ),
        const CommitteeAccessMember(
          userId: 'u-bendahara',
          fullName: 'Rina Bendahara',
          positions: <CommitteePosition>[CommitteePosition.bendahara],
          canManage: true,
        ),
        const CommitteeAccessMember(
          userId: 'u-auditor',
          fullName: 'Dedi Pemeriksa',
          positions: <CommitteePosition>[CommitteePosition.pemeriksaKas],
          canManage: false,
        ),
      ],
      requests: const <CommitteeRemovalRequest>[
        CommitteeRemovalRequest(
          id: 'rq-1',
          targetUserId: 'u-auditor',
          targetName: 'Dedi Pemeriksa',
          requestedByUserId: 'u-bendahara',
          requestedByName: 'Rina Bendahara',
          reason: 'Pindah rumah',
        ),
      ],
    );

    await tester.pumpWidget(_host(repo, backend));
    await tester.pumpAndSettle();

    expect(find.text('Akses pengurus'), findsOneWidget);
    expect(find.text('Bisa mengatur semua fitur'), findsNWidgets(2));
    expect(find.text('Baca saja'), findsOneWidget);
    expect(find.text('${me.fullName} (Anda)'), findsOneWidget);
    // Tidak ada tombol berhentikan untuk diri sendiri.
    expect(
      find.byKey(ValueKey<String>('committee_remove_${me.id}')),
      findsNothing,
    );

    // Saklar pemeriksa kas.
    await tester.tap(
      find.byKey(const ValueKey<String>('auditor_can_manage_switch')),
    );
    await tester.pumpAndSettle();
    expect(backend.calls, contains('toggle:true'));

    // Setujui usulan orang lain.
    await tester.tap(
      find.byKey(const ValueKey<String>('removal_approve_rq-1')),
    );
    await tester.pumpAndSettle();
    expect(backend.calls, contains('approve:rq-1'));

    // Usulkan memberhentikan bendahara: alasan terlalu pendek ditolak di dialog.
    await tester.tap(
      find.byKey(const ValueKey<String>('committee_remove_u-bendahara')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('dialog_close_btn')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('committee_removal_reason')),
      'ok',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('committee_removal_send')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tulis alasan minimal 5 huruf.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('committee_removal_reason')),
      'Tidak aktif tiga bulan',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('committee_removal_send')),
    );
    await tester.pumpAndSettle();
    expect(
      backend.calls,
      contains('remove:u-bendahara:Tidak aktif tiga bulan'),
    );

    // Mundur: pesan dari server tampil.
    await tester.tap(
      find.byKey(const ValueKey<String>('committee_resign_btn')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('committee_resign_confirm')),
    );
    await tester.pumpAndSettle();
    expect(backend.calls, contains('resign'));
    expect(
      find.text('Undang pengurus lain dulu sebelum mundur.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'AB-21: ketua melihat masa tunggu dan bisa membatalkan dengan alasan',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = KomplekRepository.createPilotDemo();
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.ketua),
        ),
      );
      final me = repo.currentUser;
      final backend = _FakeBackend(
        members: <CommitteeAccessMember>[
          CommitteeAccessMember(
            userId: me.id,
            fullName: me.fullName,
            positions: me.committeePositions,
            canManage: true,
            isMe: true,
          ),
        ],
        requests: <CommitteeRemovalRequest>[
          CommitteeRemovalRequest(
            id: 'rq-k',
            targetUserId: me.id,
            targetName: me.fullName,
            requestedByUserId: 'u-bendahara',
            requestedByName: 'Rina Bendahara',
            reason: 'Kas tidak dibagikan',
            approvalsRequired: 2,
            approvalsCount: 2,
            targetIsKetua: true,
            effectiveAtUtc: DateTime.utc(2026, 12, 18, 3),
          ),
          const CommitteeRemovalRequest(
            id: 'rq-2',
            targetUserId: 'u-sekre',
            targetName: 'Sekretaris',
            requestedByUserId: 'u-bendahara',
            requestedByName: 'Rina Bendahara',
            reason: 'Pindah rumah',
            approvalsRequired: 2,
            approvalsCount: 1,
            approvedByMe: true,
          ),
        ],
      );

      await tester.pumpWidget(_host(repo, backend));
      await tester.pumpAndSettle();

      expect(
        find.text('Berlaku 18 Des 2026 10.00 WIB kecuali dibatalkan ketua.'),
        findsOneWidget,
      );
      expect(find.text('Sudah 1 dari 2 persetujuan.'), findsOneWidget);
      // Tidak ada tombol setujui untuk usulan diri sendiri atau yang sudah disetujui.
      expect(
        find.byKey(const ValueKey<String>('removal_approve_rq-k')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('removal_approve_rq-2')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('removal_cancel_rq-k')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Batalkan pemberhentian Anda?'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey<String>('committee_removal_reason')),
        'Laporan kas sudah dibagikan',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('committee_removal_send')),
      );
      await tester.pumpAndSettle();
      expect(
        backend.calls,
        contains('cancel:rq-k:Laporan kas sudah dibagikan'),
      );
    },
  );

  test('AB-21: data usulan membaca jumlah persetujuan dan masa tunggu', () {
    final r = CommitteeRemovalRequest.fromJson(<String, dynamic>{
      'id': 'rq',
      'approvals_required': 2,
      'approvals_count': 1,
      'approved_by_me': true,
      'target_is_ketua': true,
      'effective_at': '2026-12-18T03:00:00Z',
    });
    expect(r.approvalsRequired, 2);
    expect(r.approvalsCount, 1);
    expect(r.approvedByMe, isTrue);
    expect(r.targetIsKetua, isTrue);
    expect(r.isWaitingPeriod, isTrue);
    expect(r.isLastApprovalNeeded, isTrue);
    expect(
      SupabaseErrorMapper.map('APPROVER_TOO_NEW').message,
      contains('30 hari'),
    );
  });
}

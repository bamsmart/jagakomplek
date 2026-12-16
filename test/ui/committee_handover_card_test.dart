import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/committee_handover_backend.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/committee_handover.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_handover_card.dart';

class _FakeBackend implements CommitteeHandoverBackend {
  _FakeBackend(this.items, {this.candidates = const <HandoverCandidate>[]});

  List<CommitteeHandover> items;
  List<HandoverCandidate> candidates;
  final List<String> calls = <String>[];

  @override
  bool get isLive => true;

  @override
  Future<AppResult<List<CommitteeHandover>>> listHandovers() async =>
      AppSuccess(items);

  @override
  Future<AppResult<List<HandoverCandidate>>> listCandidates(
    CommitteePosition position,
  ) async {
    calls.add('candidates:${position.serverCode}');
    return AppSuccess(candidates);
  }

  @override
  Future<AppResult<String>> initiate({
    required CommitteePosition position,
    required String toUserId,
    String? note,
  }) async {
    calls.add('initiate:${position.serverCode}:$toUserId:$note');
    return const AppSuccess('h-new');
  }

  @override
  Future<AppResult<String>> respond({
    required String handoverId,
    required bool accept,
    String? reason,
  }) async {
    calls.add('respond:$handoverId:$accept:$reason');
    return const AppSuccess('menunggu_saldo');
  }

  @override
  Future<AppResult<String>> addSuccessorAccount({
    required String handoverId,
    required String bankName,
    required String accountNumber,
    required String holderName,
  }) async {
    calls.add('account:$handoverId:$bankName:$accountNumber:$holderName');
    return const AppSuccess('menunggu_saldo');
  }

  @override
  Future<AppResult<String>> recordTransfer({
    required String handoverId,
    required String fromAccountId,
    String? toAccountId,
    required int amountIdr,
    required Uint8List proofBytes,
  }) async {
    calls.add('record:$fromAccountId:$toAccountId:$amountIdr');
    return const AppSuccess('menunggu_konfirmasi_saldo');
  }

  @override
  Future<AppResult<String>> confirmBalance({
    required String handoverId,
    required String accountId,
    required int receivedIdr,
  }) async {
    calls.add('confirm:$accountId:$receivedIdr');
    return const AppSuccess('siap_selesai');
  }

  @override
  Future<AppResult<String>> explainVariance({
    required String handoverId,
    required String accountId,
    required String note,
  }) async {
    calls.add('explain:$accountId:$note');
    return const AppSuccess('siap_selesai');
  }

  @override
  Future<AppResult<void>> complete(String handoverId) async {
    calls.add('complete:$handoverId');
    return const AppSuccess<void>(null);
  }

  @override
  Future<AppResult<void>> cancel(String handoverId, {String? reason}) async {
    calls.add('cancel:$handoverId:$reason');
    return const AppFailure(
      AppException(
        code: 'BALANCE_MOVED',
        message: 'Saldo sudah dipindah. Serah terima tidak bisa dibatalkan.',
      ),
    );
  }
}

Map<String, dynamic> _json({
  String id = 'h1',
  String status = 'menunggu_penerus',
  String side = 'to',
  List<Map<String, dynamic>> accounts = const <Map<String, dynamic>>[],
  List<Map<String, dynamic>> successor = const <Map<String, dynamic>>[],
}) => <String, dynamic>{
  'id': id,
  'role_code': 'bendahara',
  'role_label': 'Bendahara',
  'status': status,
  'from_user_id': 'user_rina',
  'from_name': 'Rina Wulandari',
  'to_user_id': 'user_budi',
  'to_name': 'Keluarga Budi',
  'my_side': side,
  'note': 'Buku kas di lemari',
  'created_at': '2026-12-15T02:00:00Z',
  'expires_at': '2026-12-22T02:00:00Z',
  'will_end_auditor': false,
  'variance_tolerance_idr': 10000,
  'report': <String, dynamic>{
    'total_balance_idr': 2500000,
    'pending_payments_count': 3,
    'pending_expenses_count': 1,
    'houses_in_arrears_count': 4,
  },
  'accounts': accounts,
  'successor_accounts': successor,
};

const _bankLine = <String, dynamic>{
  'account_id': 'acc-bank',
  'label': 'BCA a.n. Rina',
  'is_cash': false,
  'app_balance_idr': 2000000,
};

const _cashLine = <String, dynamic>{
  'account_id': 'acc-cash',
  'label': 'Kas tunai',
  'is_cash': true,
  'app_balance_idr': 500000,
};

Widget _host(
  KomplekRepository repo,
  CommitteeHandoverBackend backend, {
  bool successorOnly = false,
}) {
  return MaterialApp(
    locale: const Locale('id'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: appLocalizationsDelegates,
    home: Scaffold(
      body: SingleChildScrollView(
        child: CommitteeHandoverCard(
          repository: repo,
          backend: backend,
          successorOnly: successorOnly,
        ),
      ),
    ),
  );
}

KomplekRepository _repoAs(String userId) {
  final repo = KomplekRepository.createPilotDemo();
  repo.switchDemoAccount(repo.demoAccounts.firstWhere((u) => u.id == userId));
  return repo;
}

void main() {
  group('CommitteeHandover.fromJson', () {
    test('membaca status, sisi, laporan, dan baris saldo', () {
      final h = CommitteeHandover.fromJson(
        _json(
          status: 'menunggu_saldo',
          accounts: <Map<String, dynamic>>[_bankLine, _cashLine],
        ),
      );
      expect(h.status, HandoverStatus.menungguSaldo);
      expect(h.side, HandoverSide.to);
      expect(h.position, CommitteePosition.bendahara);
      expect(h.report.pendingPaymentsCount, 3);
      expect(h.totalAppBalanceIdr, 2500000);
      expect(h.hasBankLines, isTrue);
      expect(h.needsSuccessorAccount, isTrue);
      expect(h.balanceMoved, isFalse);
      expect(h.expiresAt, DateTime.utc(2026, 12, 22, 2));
    });

    test('saldo bank yang sudah dikonfirmasi menutup pembatalan', () {
      final h = CommitteeHandover.fromJson(
        _json(
          status: 'menunggu_penjelasan',
          accounts: <Map<String, dynamic>>[
            <String, dynamic>{
              ..._bankLine,
              'transferred_idr': 2000000,
              'recorded_at': '2026-12-16T01:00:00Z',
              'received_idr': 1950000,
              'confirmed_at': '2026-12-16T02:00:00Z',
              'variance_idr': -50000,
              'needs_explanation': true,
            },
          ],
          successor: <Map<String, dynamic>>[
            <String, dynamic>{'account_id': 'acc-new', 'label': 'BRI'},
          ],
        ),
      );
      expect(h.balanceMoved, isTrue);
      expect(h.accounts.single.awaitsExplanation, isTrue);
      expect(h.needsSuccessorAccount, isFalse);
    });

    test('status tak dikenal tidak membuat aplikasi berhenti', () {
      expect(HandoverStatus.fromServer('aneh'), HandoverStatus.menungguPenerus);
      expect(HandoverStatus.selesaiPaksa.isDone, isTrue);
      expect(HandoverStatus.kedaluwarsa.isActive, isFalse);
    });
  });

  group('HandoverErrorMapper', () {
    test('memetakan kode serah terima dengan batas kata', () {
      expect(HandoverErrorMapper.map('P0001: LAST_KETUA')?.code, 'LAST_KETUA');
      expect(
        HandoverErrorMapper.map('HANDOVER_IN_PROGRESS')?.code,
        'HANDOVER_IN_PROGRESS',
      );
      // NOT_ACTIVE tidak boleh cocok di dalam kode lain.
      expect(HandoverErrorMapper.map('XNOT_ACTIVE_Y'), isNull);
      expect(HandoverErrorMapper.map('PGRST202 NOT_FOUND'), isNull);
      expect(HandoverErrorMapper.map('koneksi putus'), isNull);
    });
  });

  group('DemoCommitteeHandoverBackend', () {
    test('mulai lalu batalkan; langkah server memberi DEMO_ONLY', () async {
      final repo = _repoAs('user_rina');
      final demo = DemoCommitteeHandoverBackend(repo);
      final candidates = (await demo.listCandidates(
        CommitteePosition.bendahara,
      )).valueOrNull!;
      expect(candidates.any((c) => c.userId == 'user_rina'), isFalse);
      expect(candidates.any((c) => c.userId == 'user_darto'), isFalse);
      final pemeriksa = candidates.firstWhere(
        (c) => c.userId == 'user_pemeriksa',
      );
      expect(pemeriksa.willEndAuditor, isTrue);

      final id = (await demo.initiate(
        position: CommitteePosition.bendahara,
        toUserId: 'user_budi',
      )).valueOrNull!;
      final again = await demo.initiate(
        position: CommitteePosition.bendahara,
        toUserId: 'user_budi',
      );
      expect(again.errorOrNull?.code, 'HANDOVER_IN_PROGRESS');

      final respond = await demo.respond(handoverId: id, accept: true);
      expect(respond.errorOrNull?.code, 'DEMO_ONLY');

      expect((await demo.cancel(id)).isSuccess, isTrue);
      final list = (await demo.listHandovers()).valueOrNull!;
      expect(list.single.status, HandoverStatus.dibatalkan);

      final notMine = await demo.initiate(
        position: CommitteePosition.ketua,
        toUserId: 'user_budi',
      );
      expect(notMine.errorOrNull?.code, 'INVALID_ROLE');
    });
  });

  group('CommitteeHandoverCard', () {
    testWidgets('penerus melihat tawaran dan laporan, lalu menerima', (
      tester,
    ) async {
      final backend = _FakeBackend(<CommitteeHandover>[
        CommitteeHandover.fromJson(_json()),
      ]);
      await tester.pumpWidget(
        _host(_repoAs('user_budi'), backend, successorOnly: true),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('handover_successor_card')), findsOne);
      expect(
        find.text(
          'Rina Wulandari ingin menyerahkan jabatan Bendahara kepada Anda.',
        ),
        findsOneWidget,
      );
      expect(find.text('3 pembayaran warga belum diverifikasi'), findsOne);
      expect(find.text('4 rumah menunggak'), findsOne);
      // Penerus tidak bisa membatalkan tawaran orang lain.
      expect(find.byKey(const ValueKey('handover_cancel_h1')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('handover_accept_h1')));
      await tester.pumpAndSettle();
      expect(backend.calls, contains('respond:h1:true:null'));
    });

    testWidgets('penerus menolak dengan alasan', (tester) async {
      final backend = _FakeBackend(<CommitteeHandover>[
        CommitteeHandover.fromJson(_json()),
      ]);
      await tester.pumpWidget(
        _host(_repoAs('user_budi'), backend, successorOnly: true),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('handover_reject_h1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('handover_reject_field')),
        'Sedang dinas luar kota',
      );
      await tester.tap(find.byKey(const ValueKey('handover_reject_confirm')));
      await tester.pumpAndSettle();
      expect(
        backend.calls,
        contains('respond:h1:false:Sedang dinas luar kota'),
      );
    });

    testWidgets('kartu beranda kosong bila tidak ada tawaran', (tester) async {
      final backend = _FakeBackend(<CommitteeHandover>[
        CommitteeHandover.fromJson(_json(side: 'committee')),
      ]);
      await tester.pumpWidget(
        _host(_repoAs('user_budi'), backend, successorOnly: true),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('handover_successor_card')),
        findsNothing,
      );
    });

    testWidgets('pengurus lama mulai serah terima lewat daftar calon', (
      tester,
    ) async {
      final backend = _FakeBackend(
        <CommitteeHandover>[],
        candidates: const <HandoverCandidate>[
          HandoverCandidate(userId: 'user_budi', fullName: 'Keluarga Budi'),
          HandoverCandidate(
            userId: 'user_hendra',
            fullName: 'Hendra Saputra',
            positions: <CommitteePosition>[CommitteePosition.ketua],
            auditorConflict: true,
          ),
        ],
      );
      await tester.pumpWidget(_host(_repoAs('user_rina'), backend));
      await tester.pumpAndSettle();
      expect(find.text('Belum ada serah terima.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('handover_start_bendahara')));
      await tester.pumpAndSettle();
      expect(backend.calls, contains('candidates:bendahara'));
      // Tombol kirim mati sampai penerus dipilih.
      final send = find.byKey(const ValueKey('handover_send'));
      expect(tester.widget<FilledButton>(send).onPressed, isNull);

      await tester.tap(
        find.byKey(const ValueKey('handover_candidate_user_budi')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('handover_note')),
        'Kunci brankas di Pak RT',
      );
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(
        backend.calls,
        contains('initiate:bendahara:user_budi:Kunci brankas di Pak RT'),
      );
    });

    testWidgets('langkah saldo: rekening penerus dulu, lalu catat tunai', (
      tester,
    ) async {
      final backend = _FakeBackend(<CommitteeHandover>[
        CommitteeHandover.fromJson(
          _json(
            status: 'menunggu_saldo',
            side: 'from',
            accounts: <Map<String, dynamic>>[_bankLine, _cashLine],
          ),
        ),
      ]);
      await tester.binding.setSurfaceSize(const Size(420, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(_repoAs('user_rina'), backend));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Penerus perlu mendaftarkan rekening penerima sebelum saldo bank dipindah.',
        ),
        findsOneWidget,
      );
      // Rekening bank menunggu rekening penerus; kas tunai bisa dicatat.
      expect(
        find.byKey(const ValueKey('handover_record_acc-bank')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('handover_record_acc-cash')),
        findsOneWidget,
      );
      // Pengurus lama masih bisa membatalkan sebelum saldo berpindah.
      expect(find.byKey(const ValueKey('handover_cancel_h1')), findsOneWidget);
    });

    testWidgets('penerus mengonfirmasi saldo yang sudah dicatat', (
      tester,
    ) async {
      final backend = _FakeBackend(<CommitteeHandover>[
        CommitteeHandover.fromJson(
          _json(
            status: 'menunggu_konfirmasi_saldo',
            accounts: <Map<String, dynamic>>[
              <String, dynamic>{
                ..._bankLine,
                'to_account_id': 'acc-new',
                'to_label': 'BRI a.n. Budi',
                'transferred_idr': 2000000,
                'has_proof': true,
                'recorded_at': '2026-12-16T01:00:00Z',
              },
            ],
            successor: <Map<String, dynamic>>[
              <String, dynamic>{
                'account_id': 'acc-new',
                'label': 'BRI a.n. Budi',
              },
            ],
          ),
        ),
      ]);
      await tester.binding.setSurfaceSize(const Size(420, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _host(_repoAs('user_budi'), backend, successorOnly: true),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('handover_confirm_acc-bank')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('handover_received')),
        '1995000',
      );
      await tester.tap(find.byKey(const ValueKey('handover_received_save')));
      await tester.pumpAndSettle();
      expect(backend.calls, contains('confirm:acc-bank:1995000'));
    });

    testWidgets('siap selesai: tombol selesaikan, batal ditolak server', (
      tester,
    ) async {
      final backend = _FakeBackend(<CommitteeHandover>[
        CommitteeHandover.fromJson(
          _json(status: 'siap_selesai', side: 'committee'),
        ),
      ]);
      await tester.pumpWidget(_host(_repoAs('user_hendra'), backend));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('handover_complete_h1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('handover_complete_confirm')));
      await tester.pumpAndSettle();
      expect(backend.calls, contains('complete:h1'));

      await tester.tap(find.byKey(const ValueKey('handover_cancel_h1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('handover_cancel_confirm')));
      await tester.pumpAndSettle();
      expect(
        find.text('Saldo sudah dipindah. Serah terima tidak bisa dibatalkan.'),
        findsOneWidget,
      );
    });

    testWidgets('layar sempit 360 dp tidak meluap', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final backend = _FakeBackend(<CommitteeHandover>[
        CommitteeHandover.fromJson(
          _json(
            status: 'menunggu_penjelasan',
            side: 'from',
            accounts: <Map<String, dynamic>>[
              <String, dynamic>{
                ..._bankLine,
                'label': 'Bank Pembangunan Daerah Jawa Barat a.n. Rina',
                'transferred_idr': 2000000,
                'recorded_at': '2026-12-16T01:00:00Z',
                'received_idr': 1950000,
                'confirmed_at': '2026-12-16T02:00:00Z',
                'variance_idr': -50000,
                'needs_explanation': true,
              },
            ],
            successor: <Map<String, dynamic>>[
              <String, dynamic>{'account_id': 'acc-new', 'label': 'BRI'},
            ],
          ),
        ),
      ]);
      await tester.pumpWidget(_host(_repoAs('user_rina'), backend));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('handover_explain_acc-bank')),
        findsOneWidget,
      );
      // Saldo sudah berpindah: tidak ada tombol batal.
      expect(find.byKey(const ValueKey('handover_cancel_h1')), findsNothing);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/second_approval_actions.dart';

class _Transport implements SupabaseRpcTransport {
  _Transport(this.respond);

  final Map<String, dynamic> Function(String name) respond;
  final List<(String, Map<String, dynamic>)> calls =
      <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((functionName, params));
    return respond(functionName);
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

/// Temuan saat menelusuri skenario UAT dari awal sampai akhir (0137).
void main() {
  UserAccount bendaharaOf(KomplekRepository repo) =>
      repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(CommitteePosition.bendahara),
      );
  UserAccount ketuaOf(KomplekRepository repo) => repo.demoAccounts.firstWhere(
    (u) =>
        u.committeePositions.contains(CommitteePosition.ketua) &&
        u.id != bendaharaOf(repo).id,
  );

  (KomplekRepository, TransactionEntry) withPending({bool demo = true}) {
    final repo = KomplekRepository.createPilotDemo(
      isDemoMode: demo,
      clock: () => WibDateTime.wib(2026, 12, 24, 10),
    );
    repo.switchDemoAccount(bendaharaOf(repo), mode: AppMode.pengurus);
    final res = repo.recordExpense(
      bankAccountId: repo.bankAccounts.firstWhere((a) => a.isActive).id,
      category: 'Perbaikan Gerbang',
      amountIdr: 1500000,
      description: 'Las pagar utama',
      hasReceiptPhoto: true,
    );
    expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
    return (repo, res.valueOrNull!);
  }

  group('Tolak atau batalkan pengeluaran yang menunggu', () {
    test('ditolak pengurus lain: hilang dari daftar, kas tetap', () {
      final (repo, tx) = withPending();
      int balance() => repo.bankAccounts
          .firstWhere((a) => a.id == tx.bankAccountId)
          .balanceIdr;
      final before = balance();
      repo.switchDemoAccount(ketuaOf(repo), mode: AppMode.pengurus);

      expect(
        repo.rejectSecondExpense(tx.id, reason: ' ').errorOrNull?.code,
        'REASON_REQUIRED',
      );
      expect(
        repo.rejectSecondExpense(tx.id, reason: 'Nominal salah').isSuccess,
        isTrue,
      );
      expect(repo.transactions.any((t) => t.id == tx.id), isFalse);
      expect(balance(), before);
      expect(
        repo.auditLogs.any((l) => l.action.contains('Nominal salah')),
        isTrue,
      );
      expect(
        repo.approveSecondExpense(tx.id).isFailure,
        isTrue,
        reason: 'yang sudah ditolak tidak bisa disetujui',
      );
    });

    test('yang sudah masuk kas tidak bisa ditolak', () {
      final (repo, tx) = withPending();
      repo.switchDemoAccount(ketuaOf(repo), mode: AppMode.pengurus);
      expect(repo.approveSecondExpense(tx.id).isSuccess, isTrue);
      expect(
        repo.rejectSecondExpense(tx.id, reason: 'Terlambat').errorOrNull?.code,
        'ALREADY_APPROVED',
      );
      expect(repo.transactions.any((t) => t.id == tx.id), isTrue);
    });

    test('server menolak: pengeluaran kembali ke daftar', () async {
      final (repo, tx) = withPending(demo: false);
      final sent = <(String, String)>[];
      repo.attachCloudSync(
        onCloudRejectSecondExpense: (id, reason) async {
          sent.add((id, reason));
          return const AppFailure<void>(
            AppException(code: 'ALREADY_APPROVED', message: 'Sudah disetujui.'),
          );
        },
      );
      expect(
        repo.rejectSecondExpense(tx.id, reason: 'Salah ketik').isSuccess,
        isTrue,
      );
      expect(repo.transactions.any((t) => t.id == tx.id), isFalse);
      await pumpEventQueue();
      expect(sent, <(String, String)>[(tx.id, 'Salah ketik')]);
      expect(repo.transactions.where((t) => t.id == tx.id), hasLength(1));
    });

    Widget host(KomplekRepository repo, TransactionEntry tx) => MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      home: Scaffold(
        body: SecondApprovalActions(repository: repo, tx: tx),
      ),
    );

    testWidgets('pencatat hanya bisa membatalkan', (tester) async {
      final (repo, tx) = withPending();
      await tester.pumpWidget(host(repo, tx));
      expect(find.text('Batalkan'), findsOneWidget);
      expect(find.text('Setujui'), findsNothing);
      await tester.tap(find.byKey(ValueKey<String>('reject_expense_${tx.id}')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('note_dialog_field')),
        'Salah nominal',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('note_dialog_confirm')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pengeluaran dibatalkan.'), findsOneWidget);
      expect(repo.transactions.any((t) => t.id == tx.id), isFalse);
    });

    testWidgets('pengurus lain bisa menolak atau menyetujui', (tester) async {
      final (repo, tx) = withPending();
      repo.switchDemoAccount(ketuaOf(repo), mode: AppMode.pengurus);
      await tester.pumpWidget(host(repo, tx));
      expect(find.text('Tolak'), findsOneWidget);
      await tester.tap(
        find.byKey(ValueKey<String>('approve_expense_${tx.id}')),
      );
      await tester.pumpAndSettle();
      expect(
        repo.transactions
            .firstWhere((t) => t.id == tx.id)
            .isWaitingSecondApproval,
        isFalse,
      );
    });
  });

  test(
    'data server: yang ditolak tidak tampil, iuran rumah kosong terbaca',
    () {
      Map<String, dynamic> house(String id, String status, String? mode) =>
          <String, dynamic>{
            'id': id,
            'complex_id': 'cx',
            'block': 'A',
            'number': id,
            'status': status,
            'vacant_fee_mode': ?mode,
          };
      Map<String, dynamic> tx(String id, String? rejectedAt) =>
          <String, dynamic>{
            'id': id,
            'complex_id': 'cx',
            'bank_account_id': 'b1',
            'tx_type': 'expense',
            'category': 'Ops',
            'amount_idr': 1500000,
            'tx_date': '2026-12-20',
            'description': id,
            'input_by': 'u2',
            'requires_second_approval': true,
            'rejected_at': rejectedAt,
          };
      final repo = SupabaseSnapshotHydrator.buildRepository(
        profile: const RemoteSessionProfile(
          hasActiveComplex: true,
          complexId: 'cx',
          userId: 'u1',
          fullName: 'Bu Sari',
          committeeRoles: <String>['ketua'],
        ),
        snapshot: RemoteComplexSnapshot(
          complexId: 'cx',
          houses: <Map<String, dynamic>>[
            house('1', 'vacant', 'security_only'),
            house('2', 'vacant', 'full'),
            house('3', 'vacant', null),
          ],
          registrationRequests: const <Map<String, dynamic>>[],
          bankAccounts: const <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'b1',
              'complex_id': 'cx',
              'bank_name': 'BCA',
              'account_number': '1234567890',
              'holder_name': 'Bu Sari',
              'is_active': true,
            },
          ],
          feeComponents: const <Map<String, dynamic>>[],
          guards: const <Map<String, dynamic>>[],
          checkpoints: const <Map<String, dynamic>>[],
          announcements: const <Map<String, dynamic>>[],
          complaints: const <Map<String, dynamic>>[],
          configurations: const <String, dynamic>{},
          transactions: <Map<String, dynamic>>[
            tx('t1', null),
            tx('t2', '2026-12-21T02:00:00Z'),
          ],
        ),
        clock: () => WibDateTime.wib(2026, 12, 24, 9),
      );
      expect(repo.transactions.map((t) => t.id), <String>['t1']);
      expect(
        <String, VacantFeeMode>{
          for (final h in repo.houses) h.id: h.vacantFeeMode,
        },
        <String, VacantFeeMode>{
          '1': VacantFeeMode.securityOnly,
          '2': VacantFeeMode.full,
          '3': VacantFeeMode.exempt,
        },
      );
    },
  );

  test(
    'server: pilihan iuran rumah kosong dan alasan tolak ikut terkirim',
    () async {
      final transport = _Transport(
        (name) => name == 'update_house_details'
            ? <String, dynamic>{'pending_approval': true}
            : <String, dynamic>{},
      );
      final gateway = SupabaseRpcGateway(transport);
      final res = await gateway.updateHouseDetails(
        houseId: 'h1',
        block: 'A',
        number: '1',
        status: 'vacant',
        vacantFeeMode: 'securityOnly',
      );
      expect(res.valueOrNull?['pending_approval'], isTrue);
      expect(transport.calls.single.$2['p_vacant_fee_mode'], 'securityOnly');

      await gateway.updateHouseDetails(houseId: 'h1', block: 'A', number: '1');
      expect(transport.calls.last.$2.containsKey('p_vacant_fee_mode'), isFalse);

      await gateway.rejectSecondExpense(txId: 't1', reason: 'Salah');
      expect(transport.calls.last.$1, 'reject_second_expense');
      expect(transport.calls.last.$2, <String, dynamic>{
        'p_tx_id': 't1',
        'p_reason': 'Salah',
      });
    },
  );

  test(
    'menyetujui penyewa dari pemilik tidak menandai rumah sudah punya akun',
    () {
      final repo = KomplekRepository.createPilotDemo();
      final owner = repo.demoAccounts.firstWhere(
        (u) =>
            !u.hasCommitteeRole &&
            u.houseIds.isNotEmpty &&
            repo.houses.any((h) => h.id == u.houseIds.first),
      );
      repo.switchDemoAccount(owner, mode: AppMode.warga);
      final houseId = owner.houseIds.first;
      final before = repo.houses
          .firstWhere((h) => h.id == houseId)
          .isRegisteredInApp;
      final res = repo.registerTenantByOwner(
        leaseEndDateWib: repo.nowWib.add(const Duration(days: 90)),
        tenantName: 'Penyewa Baru',
        tenantPhone: '081377778888',
      );
      expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
      final req = repo.registrationRequests.firstWhere((r) => r.isOwnerInvited);
      repo.switchDemoAccount(ketuaOf(repo), mode: AppMode.pengurus);
      final approved = repo.reviewResidentRegistration(
        requestId: req.id,
        approve: true,
      );
      expect(approved.isSuccess, isTrue, reason: approved.errorOrNull?.message);
      expect(
        repo.houses.firstWhere((h) => h.id == houseId).isRegisteredInApp,
        before,
      );
    },
  );
}

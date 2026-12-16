import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

class _FakeRpcTransport implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> lastParams =
      <String, Map<String, dynamic>>{};
  final Map<String, Map<String, dynamic>> responses =
      <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastParams[functionName] = params;
    return responses[functionName] ?? <String, dynamic>{};
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

KomplekRepository _newComplex() => KomplekRepository.createNewComplex(
  complexName: 'Griya Asri',
  founderName: 'Ibu Ratna',
  founderBlock: 'B',
  founderNumber: '7',
  clock: () => WibDateTime.wib(2026, 12, 10, 9),
);

void main() {
  group('Tahap 4: status kesiapan', () {
    test('status dari server dibaca per kunci, lewati hanya yang opsional', () {
      final r = ComplexReadiness.fromJson(<String, dynamic>{
        'pengurus_bergabung': true,
        'rekening': true,
        'saldo_awal': false,
        'info_komplek': false,
        'dismissed': <String>['tunggakan_lama', 'rekening'],
      });
      expect(r.isDone(ReadinessItem.pengurusBergabung), isTrue);
      expect(r.isDone(ReadinessItem.saldoAwal), isFalse);
      expect(r.isSkipped(ReadinessItem.tunggakanLama), isTrue);
      // Item wajib tidak bisa "dilewati" walau server mengirimnya.
      expect(r.isSkipped(ReadinessItem.rekening), isFalse);
      expect(r.requiredDoneCount, 2);
      expect(r.requiredTotal, 10);
      expect(r.allRequiredDone, isFalse);
    });

    test('komplek baru: kartu tampil, item wajib tidak bisa dilewati', () {
      final repo = _newComplex();
      expect(ComplexReadinessCard.shouldShowOnHome(repo), isTrue);
      expect(
        repo
            .dismissReadinessItemLocally(ReadinessItem.saldoAwal)
            .errorOrNull!
            .code,
        'INVALID_SETUP_ITEM',
      );
      expect(
        repo.dismissReadinessItemLocally(ReadinessItem.tunggakanLama).isSuccess,
        isTrue,
      );
      expect(repo.readiness.isSkipped(ReadinessItem.tunggakanLama), isTrue);
    });

    test('data contoh pilot sudah siap seluruhnya', () {
      final repo = KomplekRepository.createPilotDemo();
      expect(repo.readiness.allRequiredDone, isTrue);
      expect(ComplexReadinessCard.shouldShowOnHome(repo), isFalse);
    });

    test('saldo awal dan link warga tercentang setelah diisi', () {
      final repo = _newComplex();
      final acc = repo
          .addBankAccount(
            bankName: 'BCA',
            accountNumber: '1234567890',
            holderName: 'Ibu Ratna',
          )
          .valueOrNull!;
      expect(repo.readiness.isDone(ReadinessItem.rekening), isTrue);
      expect(
        repo
            .setOpeningBalanceLocally(bankAccountId: acc.id, amountIdr: -1)
            .errorOrNull!
            .code,
        'INVALID_AMOUNT',
      );
      expect(
        repo
            .setOpeningBalanceLocally(bankAccountId: acc.id, amountIdr: 2500000)
            .isSuccess,
        isTrue,
      );
      expect(repo.readiness.isDone(ReadinessItem.saldoAwal), isTrue);
      repo.markResidentLinkSharedLocally();
      expect(repo.readiness.isDone(ReadinessItem.linkWarga), isTrue);
    });

    test('info komplek: link wajib https, nomor penting boleh angka', () {
      final repo = _newComplex();
      expect(
        repo
            .addComplexLinkLocally(
              category: 'whatsapp',
              title: 'Grup WA',
              targetValue: 'http://chat.whatsapp.com/x',
            )
            .errorOrNull!
            .code,
        'INVALID_LINK',
      );
      expect(
        repo
            .addComplexLinkLocally(
              category: 'emergency_number',
              title: 'Polsek',
              targetValue: '021-555 1234',
            )
            .isSuccess,
        isTrue,
      );
      expect(repo.readiness.isDone(ReadinessItem.infoKomplek), isTrue);
    });
  });

  group('Tahap 4: RPC kesiapan', () {
    test('parameter RPC sesuai migrasi 0020', () async {
      final rpc = _FakeRpcTransport()
        ..responses['request_bank_account_change'] = <String, dynamic>{
          'status': 'berlaku',
          'bank_account_id': 'b1',
        }
        ..responses['set_opening_balance'] = <String, dynamic>{'value': 'o1'};
      final gw = SupabaseRpcGateway(rpc);
      expect(
        (await gw.upsertBankAccount(
          bankName: 'BCA',
          accountNumber: '123',
          holderName: 'Ratna',
        )).valueOrNull?.bankAccountId,
        'b1',
      );
      expect(
        rpc.lastParams['request_bank_account_change']!['p_bank_account_id'],
        null,
      );
      await gw.setOpeningBalance(
        bankAccountId: 'b1',
        amountIdr: 1000,
        balanceDate: DateTime(2026, 12, 2),
        isEstimated: true,
      );
      expect(rpc.lastParams['set_opening_balance'], <String, dynamic>{
        'p_bank_account_id': 'b1',
        'p_amount_idr': 1000,
        'p_balance_date': '2026-12-02',
        'p_is_estimated': true,
      });
      await gw.setSetupItemDismissed('tunggakan_lama');
      expect(rpc.lastParams['set_setup_item_dismissed'], <String, dynamic>{
        'p_item': 'tunggakan_lama',
        'p_dismissed': true,
      });
    });

    test('kode galat 0020 punya pesan sendiri', () {
      for (final code in <String>[
        'LAST_ACCOUNT',
        'DUPLICATE_ACCOUNT',
        'INVALID_AMOUNT',
        'INVALID_DATE',
        'BALANCE_LOCKED',
        'INVALID_LINK',
        'INVALID_SETUP_ITEM',
      ]) {
        expect(
          SupabaseErrorMapper.map(Exception(code)).code,
          code,
          reason: code,
        );
      }
    });

    test('snapshot membawa status kesiapan ke repositori', () {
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
          registrationRequests: <Map<String, dynamic>>[],
          bankAccounts: <Map<String, dynamic>>[],
          feeComponents: <Map<String, dynamic>>[],
          guards: <Map<String, dynamic>>[],
          checkpoints: <Map<String, dynamic>>[],
          announcements: <Map<String, dynamic>>[],
          complaints: <Map<String, dynamic>>[],
          configurations: <String, dynamic>{},
          readiness: <String, dynamic>{
            'rekening': true,
            'saldo_awal': true,
            'dismissed': <String>['impor_excel'],
          },
        ),
        clock: () => WibDateTime.wib(2026, 12, 10, 9),
      );
      // Server menang atas hitungan lokal.
      expect(repo.readiness.isDone(ReadinessItem.saldoAwal), isTrue);
      expect(repo.readiness.isSkipped(ReadinessItem.imporExcel), isTrue);
      expect(repo.readiness.requiredDoneCount, 2);
    });
  });

  testWidgets('kartu kesiapan: Lewati menandai item opsional', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _newComplex();
    final nav = AppNavigationController(
      initialRoute: AppRoute.pengurusDashboard,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: repo,
              builder: (context, _) =>
                  ComplexReadinessCard(repository: repo, nav: nav),
            ),
          ),
        ),
      ),
    );
    expect(find.text('0 dari 10 wajib'), findsOneWidget);
    final optional = find.byKey(const ValueKey<String>('readiness_optional'));
    await tester.ensureVisible(optional);
    await tester.pumpAndSettle();
    await tester.tap(optional);
    await tester.pumpAndSettle();
    final skip = find.byKey(
      const ValueKey<String>('readiness_skip_tunggakanLama'),
    );
    await tester.ensureVisible(skip);
    await tester.pumpAndSettle();
    await tester.tap(skip);
    await tester.pumpAndSettle();
    expect(repo.readiness.isSkipped(ReadinessItem.tunggakanLama), isTrue);
    expect(
      find.byKey(const ValueKey<String>('readiness_skip_tunggakanLama')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('readiness_skip_saldoAwal')),
      findsNothing,
    );
  });
}

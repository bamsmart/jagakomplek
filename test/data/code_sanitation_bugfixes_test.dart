import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/domain/engines/cashflow_analytics_engine.dart';
import 'package:jaga_komplek/domain/engines/finance_and_payroll_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Accounting & Analytics sanitation', () {
    test(
      'CashflowAnalyticsEngine excludes reversed transactions, handles monthCount <= 0, and supports large balances safely',
      () {
        const engine = CashflowAnalyticsEngine();
        final now = DateTime.utc(2026, 12, 15);
        final accounts = <BankAccount>[
          const BankAccount(
            id: 'b1',
            complexId: 'c1',
            holderUserId: 'u1',
            bankName: 'BCA',
            accountNumberMasked: '****7890',
            holderName: 'RT 01',
            holderRoleLabel: 'Bendahara',
            balanceIdr: 350000000,
          ),
        ];
        final txs = <TransactionEntry>[
          TransactionEntry(
            id: 'tx_inc',
            complexId: 'c1',
            bankAccountId: 'b1',
            type: TransactionType.income,
            category: 'Iuran',
            amountIdr: 5000000,
            txDateWib: DateTime.utc(2026, 12, 2),
            description: 'Iuran Desember',
            inputByUserId: 'u1',
            inputByName: 'Bendahara',
          ),
          TransactionEntry(
            id: 'tx_err_exp',
            complexId: 'c1',
            bankAccountId: 'b1',
            type: TransactionType.expense,
            category: 'Salah Input',
            amountIdr: 4000000,
            txDateWib: DateTime.utc(2026, 12, 3),
            description: 'Typo nominal',
            inputByUserId: 'u1',
            inputByName: 'Bendahara',
            hasReceiptPhoto: false,
          ),
          TransactionEntry(
            id: 'tx_rev',
            complexId: 'c1',
            bankAccountId: 'b1',
            type: TransactionType.income,
            category: 'Koreksi',
            amountIdr: 4000000,
            txDateWib: DateTime.utc(2026, 12, 3),
            description: 'Reversal salah input',
            inputByUserId: 'u1',
            inputByName: 'Bendahara',
            reversesTransactionId: 'tx_err_exp',
          ),
        ];

        final report = engine.analyze(
          accounts: accounts,
          transactions: txs,
          bills: const <BillItem>[],
          nowWib: now,
          monthCount: 0, // Must safely clamp to 1 instead of throwing.
        );

        expect(report.points, hasLength(1));
        expect(report.points.first.incomeIdr, 5000000);
        expect(report.points.first.expenseIdr, 0);
        expect(report.points.first.endingBalanceIdr, 350000000);
        expect(report.anomalies, isEmpty);
      },
    );

    test(
      'FinanceAndPayrollEngine.summarizeFinances excludes reversed pair from period totals',
      () {
        const engine = FinanceAndPayrollEngine();
        final config = KomplekRepository.createPilotDemo().config;
        final accounts = <BankAccount>[
          const BankAccount(
            id: 'b1',
            complexId: 'c1',
            holderUserId: 'u1',
            bankName: 'BCA',
            accountNumberMasked: '****7890',
            holderName: 'RT 01',
            holderRoleLabel: 'Bendahara',
            balanceIdr: 10000000,
          ),
        ];
        final txs = <TransactionEntry>[
          TransactionEntry(
            id: 'inc_1',
            complexId: 'c1',
            bankAccountId: 'b1',
            type: TransactionType.income,
            category: 'Iuran',
            amountIdr: 2000000,
            txDateWib: DateTime.utc(2026, 12),
            description: 'Iuran',
            inputByUserId: 'u1',
            inputByName: 'Bendahara',
          ),
          TransactionEntry(
            id: 'exp_mistake',
            complexId: 'c1',
            bankAccountId: 'b1',
            type: TransactionType.expense,
            category: 'Typo',
            amountIdr: 1500000,
            txDateWib: DateTime.utc(2026, 12, 5),
            description: 'Double entry',
            inputByUserId: 'u1',
            inputByName: 'Bendahara',
          ),
          TransactionEntry(
            id: 'exp_reversal',
            complexId: 'c1',
            bankAccountId: 'b1',
            type: TransactionType.income,
            category: 'Koreksi',
            amountIdr: 1500000,
            txDateWib: DateTime.utc(2026, 12, 5),
            description: 'Batal double entry',
            inputByUserId: 'u1',
            inputByName: 'Bendahara',
            reversesTransactionId: 'exp_mistake',
          ),
        ];

        final summary = engine.summarizeFinances(
          accounts: accounts,
          transactions: txs,
          periodMonth: const BillingMonth(2026, 12),
          prepaidFutureDuesIdr: 0,
          config: config,
        );

        expect(summary.incomeInPeriodIdr, 2000000);
        expect(summary.expenseInPeriodIdr, 0);
      },
    );
  });

  group('Phone validator & normalization sanitation', () {
    test('normalizes +62 08xx and 6208xx cleanly without double zero', () {
      expect(
        AppInputValidators.normalizeIndonesianPhone('+62 0812-3456-7890'),
        '081234567890',
      );
      expect(
        AppInputValidators.normalizeIndonesianPhone('62081234567890'),
        '081234567890',
      );
      expect(
        AppInputValidators.normalizeIndonesianPhone('+62 812-3456-7890'),
        '081234567890',
      );
      expect(
        AppInputValidators.validateIndonesianPhone('+62 0812-3456-7890'),
        isNull,
      );
    });
  });

  group('Repository & Batch Payment sanitation', () {
    test('currentHouse returns safe placeholder when complex has 0 houses', () {
      final repo = KomplekRepository.createNewComplex(
        complexName: 'Komplek Baru Kosong',
        founderName: 'Pak Ketua',
      );
      expect(repo.houses, isEmpty);
      expect(repo.currentHouse.id, 'house_unassigned');
      expect(repo.currentHouse.status, HouseStatus.vacant);
    });

    test(
      'submitBatchPayment auto-allocation produces distinct months on multi-category complexes',
      () {
        final repo = KomplekRepository.createPilotDemo();
        final house = repo.currentHouse;
        final bankId = repo.bankAccounts.first.id;
        final b1 = Uint8List.fromList(<int>[1, 2, 3, 4]);
        final b2 = Uint8List.fromList(<int>[5, 6, 7, 8]);

        final res = repo.submitBatchPayment(
          house: house,
          bankAccountId: bankId,
          receipts: <ReceiptProofItem>[
            ReceiptProofItem(
              id: 'r1',
              imageBytes: b1,
              sha256: ImageHasher.sha256Hex(b1),
              userAmountIdr: 200000,
              ocrStatusLabel: 'Berhasil',
            ),
            ReceiptProofItem(
              id: 'r2',
              imageBytes: b2,
              sha256: ImageHasher.sha256Hex(b2),
              userAmountIdr: 200000,
              ocrStatusLabel: 'Berhasil',
            ),
          ],
        );

        expect(res.isSuccess, isTrue);
        final payment = res.valueOrNull!;
        final uniqueIsoMonths = payment.months.map((m) => m.isoMonth).toSet();
        expect(uniqueIsoMonths.length, payment.months.length);
      },
    );
  });

  group('Storage & Lifecycle sanitation', () {
    test(
      'PersistentWebOfflinePhotoBlobStore hydrates and prunes stale keys across reload',
      () async {
        // Simulate 3 blobs left behind by a previous browser session.
        SharedPreferences.setMockInitialValues(<String, Object>{
          'jk_opblob_v1_old1': 'AQID',
          'jk_opblob_v1_old2': 'BAUG',
          'jk_opblob_v1_old3': 'BwgJ',
        });
        final store = PersistentWebOfflinePhotoBlobStore(maxStoredBlobs: 2);
        await store.writeBytes('new1', Uint8List.fromList(<int>[10, 11, 12]));

        final prefs = await SharedPreferences.getInstance();
        final remainingKeys = prefs
            .getKeys()
            .where((k) => k.startsWith('jk_opblob_v1_'))
            .toList();
        expect(remainingKeys.length, lessThanOrEqualTo(2));
        expect(remainingKeys, contains('jk_opblob_v1_new1'));
      },
    );

    test('AppSession ignores notifyListeners safely after dispose()', () {
      final session = AppSession(KomplekRepository.createPilotDemo());
      session.dispose();
      // Must not throw FlutterError("A AppSession was used after being disposed").
      expect(session.notifyListeners, returnsNormally);
    });
  });

  group('Satpam UI empty-checkpoint guard', () {
    testWidgets(
      'SatpamHomeView renders safely when complex has zero checkpoints',
      (tester) async {
        final repo = KomplekRepository.createNewComplex(
          complexName: 'Komplek Tanpa Pos',
          founderName: 'Pak Ketua',
        );
        final addedGuard = repo.addGuardProfile(
          fullName: 'Pak Budi',
          phone: '081233445566',
          guardType: GuardType.permanent,
          baseSalaryIdr: 2500000,
          reserveShiftRateIdr: 100000,
        );
        expect(addedGuard.isSuccess, isTrue);
        repo.attachCloudSync(activeGuardId: addedGuard.valueOrNull!.id);

        final nav = AppNavigationController(initialRoute: AppRoute.satpamHome);
        addTearDown(nav.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: SatpamHomeView(repository: repo, nav: nav),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey<String>('satpam_foto_patroli_btn')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}

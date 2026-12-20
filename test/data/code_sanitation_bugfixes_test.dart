import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/analytics_export_service.dart';
import 'package:jaga_komplek/data/services/local_snapshot_cache.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/engines/cashflow_analytics_engine.dart';
import 'package:jaga_komplek/domain/engines/finance_and_payroll_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_analytics_models.dart';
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

  group('Sanitation & Bugfix Batch 2', () {
    test(
      'RupiahFormatter.tryParseDigits parses compact Rp/IDR prefixes and rejects invalid letters',
      () {
        expect(RupiahFormatter.tryParseDigits('Rp10.000'), 10000);
        expect(RupiahFormatter.tryParseDigits('Rp.10.000'), 10000);
        expect(RupiahFormatter.tryParseDigits('IDR10000'), 10000);
        expect(RupiahFormatter.tryParseDigits('10.000 IDR'), 10000);
        expect(RupiahFormatter.tryParseDigits('Rp 1.500.000,00'), 1500000);
        expect(RupiahFormatter.tryParseDigits('Rp100abc'), isNull);
        expect(RupiahFormatter.tryParseDigits('100rp'), isNull);
        expect(RupiahFormatter.tryParseDigits('1,5 jt'), isNull);
      },
    );

    test(
      'LocalSnapshotCache persists and restores extended snapshot slices',
      () async {
        const cache = LocalSnapshotCache(
          storageKey: 'jk_test_extended_snapshot_cache',
        );
        await cache.save(
          authUid: 'uid-ext',
          profile: const RemoteSessionProfile(
            hasActiveComplex: true,
            complexId: 'cx-ext',
            userId: 'u-ext',
            isApproved: true,
          ),
          snapshot: const RemoteComplexSnapshot(
            complexId: 'cx-ext',
            houses: <Map<String, dynamic>>[],
            registrationRequests: <Map<String, dynamic>>[],
            bankAccounts: <Map<String, dynamic>>[],
            feeComponents: <Map<String, dynamic>>[],
            guards: <Map<String, dynamic>>[],
            checkpoints: <Map<String, dynamic>>[],
            announcements: <Map<String, dynamic>>[],
            complaints: <Map<String, dynamic>>[],
            configurations: <String, dynamic>{},
            extraActivities: <Map<String, dynamic>>[
              <String, dynamic>{'id': 'ea1'},
            ],
            pointLedger: <Map<String, dynamic>>[
              <String, dynamic>{'id': 'pl1'},
            ],
            complaintHistory: <Map<String, dynamic>>[
              <String, dynamic>{'id': 'ch1'},
            ],
            vehicles: <Map<String, dynamic>>[
              <String, dynamic>{'id': 'veh1'},
            ],
            cashAdvances: <Map<String, dynamic>>[
              <String, dynamic>{'id': 'ca1'},
            ],
            payslips: <Map<String, dynamic>>[
              <String, dynamic>{'id': 'ps1'},
            ],
            ratings: <Map<String, dynamic>>[
              <String, dynamic>{'id': 'rt1'},
            ],
            houseWatches: <Map<String, dynamic>>[
              <String, dynamic>{'id': 'hw1'},
            ],
            houseWatchChecks: <Map<String, dynamic>>[
              <String, dynamic>{'id': 'hwc1'},
            ],
          ),
        );

        final loaded = await cache.load(expectedAuthUid: 'uid-ext');
        expect(loaded, isNotNull);
        expect(loaded!.snapshot.extraActivities, hasLength(1));
        expect(loaded.snapshot.pointLedger, hasLength(1));
        expect(loaded.snapshot.complaintHistory, hasLength(1));
        expect(loaded.snapshot.vehicles, hasLength(1));
        expect(loaded.snapshot.cashAdvances, hasLength(1));
        expect(loaded.snapshot.payslips, hasLength(1));
        expect(loaded.snapshot.ratings, hasLength(1));
        expect(loaded.snapshot.houseWatches, hasLength(1));
        expect(loaded.snapshot.houseWatchChecks, hasLength(1));
      },
    );

    test(
      'recordCashPaymentByCommittee and reverseCashPaymentByCommittee roll back state on cloud failure',
      () async {
        final repoProd = KomplekRepository.createNewComplex(
          complexName: 'Komplek Uji Rollback',
          founderName: 'Pak Ketua',
          founderBlock: 'A',
          founderNumber: '1',
          isDemoMode: false,
        );
        final house = repoProd.houses.first;
        final firstBillMonth = repoProd.bills.first.month;
        final cashAccBefore = repoProd.bankAccounts.firstWhere(
          (a) => a.isCashRegister,
        );
        var failCashWrite = true;
        repoProd.attachCloudSync(
          onCloudRecordCashPayment:
              (
                _,
                _, {
                amountIdr,
                paidAtDate,
                receiverLabel,
                notes,
                clientOperationId,
              }) async {
                if (failCashWrite) {
                  return const AppFailure<String>(
                    AppException(code: 'SERVER_ERROR', message: 'Gagal test'),
                  );
                }
                return const AppSuccess<String>('pay_srv_1');
              },
          onCloudReverseCashPayment: (_, _, _) async => const AppFailure<void>(
            AppException(code: 'SERVER_ERROR', message: 'Gagal batal test'),
          ),
        );

        final payRes = repoProd.recordCashPaymentByCommittee(
          houseId: house.id,
          month: firstBillMonth,
          receiverLabel: 'Pak\u0000 Ketua\n',
          notes: 'Bayar\r\ntunai',
        );
        expect(payRes.isSuccess, isTrue);
        expect(payRes.valueOrNull!.verifiedByName, 'Pak Ketua');
        expect(payRes.valueOrNull!.note, 'Bayar\ntunai');

        // Let unawaited cloud callback complete rollback.
        await Future<void>.delayed(Duration.zero);

        expect(repoProd.payments, isEmpty);
        expect(
          repoProd.bankAccounts
              .firstWhere((a) => a.isCashRegister)
              .balanceIdr,
          cashAccBefore.balanceIdr,
        );
        expect(
          repoProd.bills
              .where((b) => b.houseId == house.id && b.month == firstBillMonth)
              .every((b) => b.status == BillStatus.unpaid),
          isTrue,
        );
        expect(repoProd.transactions, isEmpty);

        // Now test successful cash payment followed by failed reversal rollback.
        failCashWrite = false;
        final okRes = repoProd.recordCashPaymentByCommittee(
          houseId: house.id,
          month: firstBillMonth,
        );
        expect(okRes.isSuccess, isTrue);
        await Future<void>.delayed(Duration.zero);

        final paidAccBalance = repoProd.bankAccounts
            .firstWhere((a) => a.isCashRegister)
            .balanceIdr;
        expect(paidAccBalance, greaterThan(0));

        final revRes = repoProd.reverseCashPaymentByCommittee(
          paymentId: 'pay_srv_1',
          reason: 'Salah\u0000 input',
        );
        expect(revRes.isSuccess, isTrue);
        await Future<void>.delayed(Duration.zero);

        expect(repoProd.payments.single.status, PaymentStatus.approved);
        expect(
          repoProd.bankAccounts
              .firstWhere((a) => a.isCashRegister)
              .balanceIdr,
          paidAccBalance,
        );
        expect(
          repoProd.bills
              .where((b) => b.houseId == house.id && b.month == firstBillMonth)
              .every((b) => b.status == BillStatus.paid),
          isTrue,
        );
      },
    );

    test(
      'KomplekOnboarding sanitizes bank accounts and blocks duplicate/phone-suffix guard PINs',
      () {
        final repo = KomplekRepository.createNewComplex(
          complexName: 'Komplek PIN',
          founderName: 'Pak Ketua',
        );
        final bankRes = repo.addBankAccount(
          bankName: 'BCA\u0000\n',
          accountNumber: '1234567890',
          holderName: 'Ketua\r\n Komplek',
        );
        expect(bankRes.isSuccess, isTrue);
        expect(bankRes.valueOrNull!.bankName, 'BCA');
        expect(bankRes.valueOrNull!.holderName, 'Ketua Komplek');

        final guard1 = repo.addGuardQuick(
          fullName: 'Satpam Satu',
          phone: '081234567890',
          initialPin: '492817',
        );
        expect(guard1.isSuccess, isTrue);

        final guard2 = repo.addGuardQuick(
          fullName: 'Satpam Dua',
          phone: '081299887766',
          phoneMode: GuardPhoneMode.personal,
        );
        expect(guard2.isSuccess, isTrue);
        final inviteCode = guard2.valueOrNull!.invite!.code;

        // Reject 6 trailing phone digits of guard2.
        final weakPhonePin = repo.acceptGuardInvite(
          code: inviteCode,
          newPin: '887766',
        );
        expect(weakPhonePin.isFailure, isTrue);
        expect(weakPhonePin.errorOrNull!.code, 'WEAK_PIN');

        // Reject PIN already used by guard1.
        final dupPin = repo.acceptGuardInvite(
          code: inviteCode,
          newPin: '492817',
        );
        expect(dupPin.isFailure, isTrue);
        expect(dupPin.errorOrNull!.code, 'PIN_IN_USE');
      },
    );

    test('ImageHasher.sha256Hex matches standard FIPS 180-4 test vectors', () {
      expect(
        ImageHasher.sha256Hex(Uint8List(0)),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        ImageHasher.sha256Hex(Uint8List.fromList(utf8.encode('abc'))),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test(
      'AppNavigationController.selectWargaTab preserves root wargaHome safely',
      () {
        final nav = AppNavigationController(initialRoute: AppRoute.login);
        addTearDown(nav.dispose);

        nav.selectWargaTab(1);
        expect(nav.currentRoute, AppRoute.wargaTagihan);
        expect(nav.stack.first, AppRoute.wargaHome);

        nav.selectWargaTab(0);
        expect(nav.currentRoute, AppRoute.wargaHome);
        expect(nav.stack, <AppRoute>[AppRoute.wargaHome]);
      },
    );
  });

  group('Sanitation & Bugfix Batch 3', () {
    test('AppInputValidators.sanitizeText respects singleLine option', () {
      expect(
        AppInputValidators.sanitizeText('Baris 1\r\n\r\n\r\nBaris 2'),
        'Baris 1\n\nBaris 2',
      );
      expect(
        AppInputValidators.sanitizeText(
          'Ketua\r\n\u0000  Komplek\nUtama',
          singleLine: true,
        ),
        'Ketua Komplek Utama',
      );
    });

    test(
      'createAccountTransfer and lockInitialSetupAndOpen roll back on cloud failure',
      () async {
        final repo = KomplekRepository.createNewComplex(
          complexName: 'Komplek Transfer',
          founderName: 'Pak Ketua',
          isDemoMode: false,
        );
        final bankRes = repo.addBankAccount(
          bankName: 'BCA',
          accountNumber: '1234567890',
          holderName: 'Kas Komplek',
        );
        expect(bankRes.isSuccess, isTrue);
        final fromAcc = bankRes.valueOrNull!;
        final seedRes = repo.recordOtherIncome(
          bankAccountId: fromAcc.id,
          category: 'Saldo awal',
          amountIdr: 500000,
          description: 'Saldo awal',
        );
        expect(seedRes.isSuccess, isTrue);
        final txCountBeforeTransfer = repo.transactions.length;
        final cashAcc = repo.bankAccounts.firstWhere((a) => a.isCashRegister);
        final initialCash = cashAcc.balanceIdr;

        repo.attachCloudSync(
          onCloudCreateAccountTransfer: (_, _, _, _) async =>
              const AppFailure<void>(
                AppException(code: 'SERVER_ERROR', message: 'Transfer gagal'),
              ),
          onCloudLockInitialSetup: () async => const AppFailure<void>(
            AppException(code: 'SERVER_ERROR', message: 'Kunci setup gagal'),
          ),
        );

        final trfRes = repo.createAccountTransfer(
          fromAccountId: fromAcc.id,
          toAccountId: cashAcc.id,
          amountIdr: 150000,
          note: 'Setoran\u0000 kas',
        );
        expect(trfRes.isSuccess, isTrue);
        expect(repo.transactions, hasLength(txCountBeforeTransfer + 1));

        await Future<void>.delayed(Duration.zero);

        expect(repo.transactions, hasLength(txCountBeforeTransfer));
        expect(
          repo.bankAccounts.firstWhere((a) => a.id == fromAcc.id).balanceIdr,
          500000,
        );
        expect(
          repo.bankAccounts.firstWhere((a) => a.id == cashAcc.id).balanceIdr,
          initialCash,
        );

        expect(repo.initialSetupLocked, isFalse);
        final lockRes = repo.lockInitialSetupAndOpen();
        expect(lockRes.isSuccess, isTrue);
        expect(repo.initialSetupLocked, isTrue);

        await Future<void>.delayed(Duration.zero);

        expect(repo.initialSetupLocked, isFalse);
      },
    );

    test(
      'createAdHocFee rejects control-char-only name and sanitizes single-line label',
      () {
        final repo = KomplekRepository.createNewComplex(
          complexName: 'Komplek Iuran',
          founderName: 'Pak Ketua',
        );
        final emptyRes = repo.createAdHocFee(
          name: '\u0000\r\n   ',
          monthlyAmountIdr: 50000,
          startMonth: const BillingMonth(2026, 6),
          installmentMonths: 2,
          targetStatuses: const <HouseStatus>{HouseStatus.occupied},
        );
        expect(emptyRes.isFailure, isTrue);
        expect(emptyRes.errorOrNull!.code, 'INVALID_ADHOC');

        final okRes = repo.createAdHocFee(
          name: 'Iuran\r\n Portal\u0000 Baru',
          monthlyAmountIdr: 50000,
          startMonth: const BillingMonth(2026, 6),
          installmentMonths: 2,
          targetStatuses: const <HouseStatus>{HouseStatus.occupied},
        );
        expect(okRes.isSuccess, isTrue);
        expect(okRes.valueOrNull!.name, 'Iuran Portal Baru');
      },
    );

    test(
      'closeMonthlyBookAndPublish restores previous report on cloud failure',
      () async {
        final repo = KomplekRepository.createNewComplex(
          complexName: 'Komplek Tutup Buku',
          founderName: 'Pak Ketua',
          isDemoMode: false,
        );
        const month = BillingMonth(2026, 5);
        var failCloud = false;
        repo.attachCloudSync(
          onCloudCloseMonthlyBook: (_, _) async {
            if (failCloud) {
              return const AppFailure<String>(
                AppException(code: 'SERVER_ERROR', message: 'Gagal simpan'),
              );
            }
            return const AppSuccess<String>('rep_srv_1');
          },
        );

        final first = repo.closeMonthlyBookAndPublish(
          month: month,
          notes: 'Catatan\u0000 pertama',
        );
        expect(first.isSuccess, isTrue);
        expect(first.valueOrNull!.notes, 'Catatan pertama');
        await Future<void>.delayed(Duration.zero);

        failCloud = true;
        final second = repo.closeMonthlyBookAndPublish(
          month: month,
          notes: 'Catatan kedua gagal',
        );
        expect(second.isSuccess, isTrue);
        await Future<void>.delayed(Duration.zero);

        expect(repo.publishedReports, hasLength(1));
        expect(repo.publishedReports.single.notes, 'Catatan pertama');
      },
    );

    test(
      'generateAndPublishMonthlySchedule ignores inactive guards for reserve slots',
      () {
        final repo = KomplekRepository.createNewComplex(
          complexName: 'Komplek Jadwal',
          founderName: 'Pak Ketua',
        );
        final g1 = repo.addGuardQuick(
          fullName: 'Satpam Aktif',
          phone: '081211112222',
          initialPin: '482913',
        );
        final g2 = repo.addGuardQuick(
          fullName: 'Satpam Nonaktif',
          phone: '081233334444',
          initialPin: '593824',
          guardType: GuardType.reserve,
        );
        expect(g1.isSuccess, isTrue);
        expect(g2.isSuccess, isTrue);
        final inactiveId = g2.valueOrNull!.guard.id;
        final deactivateRes = repo.deactivateGuard(inactiveId);
        expect(deactivateRes.isSuccess, isTrue);
        // Future starter auto-schedule shifts must no longer include inactive guard.
        expect(
          repo.shiftAssignments.any(
            (a) => a.guardId == inactiveId && a.startWib.isAfter(repo.nowWib),
          ),
          isFalse,
        );

        const targetMonth = BillingMonth(2026, 7);
        final schedRes = repo.generateAndPublishMonthlySchedule(
          month: targetMonth,
        );
        expect(schedRes.isSuccess, isTrue);
        final generatedMonthShifts = repo.shiftAssignments
            .where(
              (a) =>
                  a.shiftDateWib.year == targetMonth.year &&
                  a.shiftDateWib.month == targetMonth.month,
            )
            .toList();
        expect(generatedMonthShifts, isNotEmpty);
        expect(
          generatedMonthShifts.any((a) => a.guardId == inactiveId),
          isFalse,
        );
      },
    );

    test(
      'AnalyticsExportService clamps missed checkpoint photos to zero when extra photos exist',
      () {
        final bytes = AnalyticsExportService.createAnalyticsExcel(
          complexName: 'Komplek Analitik',
          month: DateTime(2026, 6),
          summaries: const <GuardMonthlySummary>[],
          rows: <GuardShiftAnalyticsRow>[
            GuardShiftAnalyticsRow(
              guardId: 'g1',
              guardName: 'Satpam Rajin',
              guardType: 'permanent',
              shiftDate: DateTime(2026, 6),
              shiftCode: 'pagi',
              shiftLabel: 'Shift Pagi',
              planned: true,
              attendedFraction: 1.0,
              isSubstitute: false,
              lateMinutes: 0,
              status: 'hadir',
              roundsExpected: 4,
              roundsValid: 4,
              roundsMissed: 0,
              checkpointPhotosExpected: 10,
              checkpointPhotosDone: 14,
              tasksAssigned: 1,
              tasksDone: 1,
            ),
          ],
        );
        final decoded = Excel.decodeBytes(bytes);
        final daily = decoded['Detail Harian'];
        // Row 0 = header, Row 1 = data, Col 9 = 'Foto Gang Kurang'.
        final missedCell = daily.rows[1][9]?.value;
        expect(missedCell, isA<IntCellValue>());
        expect((missedCell! as IntCellValue).value, 0);
      },
    );
  });
}

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/domain/engines/cashflow_analytics_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main_demo.dart';
import 'package:jaga_komplek/ui/core/formatters/plate_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/cashflow_chart_card.dart';
import 'package:jaga_komplek/ui/core/widgets/contact_picker_button.dart';
import 'package:jaga_komplek/ui/features/onboarding/intro_splash_view.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubMediaService implements DeviceMediaOcrService {
  _StubMediaService({this.contactToReturn});

  final PickedContact? contactToReturn;

  @override
  Future<CapturedMediaResult?> capturePhoto({
    bool preferFrontCamera = false,
    bool runOcr = false,
    int maxDimension = DeviceMediaOcrService.defaultMaxDimension,
    int jpegQuality = DeviceMediaOcrService.defaultJpegQuality,
  }) async => null;

  @override
  Future<CapturedMediaResult?> pickImageFromGallery({
    bool runOcr = false,
  }) async => null;

  @override
  Future<List<CapturedMediaResult>> pickMultipleImagesFromGallery({
    bool runOcr = true,
    int maxCount = 10,
  }) async => const <CapturedMediaResult>[];

  @override
  Future<PickedContact?> pickContact() async => contactToReturn;

  @override
  Future<String> recognizeText({
    required Uint8List imageBytes,
    String? filePath,
  }) async => '';

  @override
  Future<CapturedMediaResult?> recoverLostPhoto() async => null;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('#14 PlateNumberInputFormatter', () {
    test(
      'formats Indonesian vehicle plates live into PREFIX NUMBER SUFFIX',
      () {
        expect(PlateNumberInputFormatter.format('b1026ezp'), 'B 1026 EZP');
        expect(PlateNumberInputFormatter.format('d 1234 ab'), 'D 1234 AB');
        expect(PlateNumberInputFormatter.format('ab9999xyz'), 'AB 9999 XYZ');
        expect(PlateNumberInputFormatter.format('b-1026-ezp!'), 'B 1026 EZP');
        expect(PlateNumberInputFormatter.format('b12'), 'B 12');
        expect(PlateNumberInputFormatter.format(''), '');
      },
    );
  });

  group('#5 ContactPickerIconButton', () {
    testWidgets('fills formatted phone & empty name from picked contact', (
      tester,
    ) async {
      final phoneCtrl = TextEditingController();
      final nameCtrl = TextEditingController();
      addTearDown(() {
        phoneCtrl.dispose();
        nameCtrl.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ContactPickerIconButton(
              mediaService: _StubMediaService(
                contactToReturn: const PickedContact(
                  name: 'Pak Hendro',
                  phone: '+62 812 8899 8737',
                ),
              ),
              phoneController: phoneCtrl,
              nameController: nameCtrl,
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.contacts_rounded));
      await tester.pumpAndSettle();

      expect(phoneCtrl.text, '0812-8899-8737');
      expect(nameCtrl.text, 'Pak Hendro');
    });
  });

  group('#6 IntroSplashView', () {
    testWidgets('cycles through 3 slides and marks seen on finish', (
      tester,
    ) async {
      var finished = false;
      await tester.pumpWidget(
        MaterialApp(
          home: IntroSplashView(
            onFinished: () => finished = true,
            isDemoMode: true,
          ),
        ),
      );

      expect(find.textContaining('Patroli Satpam Terpantau'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('intro_dot_0')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('intro_dot_1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('intro_dot_2')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('intro_next_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Arus Kas Transparan'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('intro_next_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Mulai Sekarang'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('intro_next_btn')));
      await tester.pumpAndSettle();
      expect(finished, isTrue);
      expect(await IntroSplashView.hasBeenSeen(), isTrue);
    });
  });

  group('#7 CashflowAnalyticsEngine & CashflowChartCard', () {
    test(
      'detects expense spike, deficit, missing receipt & low collection',
      () {
        final nowWib = DateTime(2026, 12, 15, 10);
        final accounts = <BankAccount>[
          const BankAccount(
            id: 'acc_1',
            complexId: 'c1',
            holderUserId: 'u1',
            bankName: 'BCA',
            accountNumberMasked: '1234',
            holderName: 'Bendahara',
            holderRoleLabel: 'Bendahara',
            balanceIdr: 8500000,
          ),
        ];
        final transactions = <TransactionEntry>[
          TransactionEntry(
            id: 'tx_1',
            complexId: 'c1',
            bankAccountId: 'acc_1',
            type: TransactionType.expense,
            category: 'Operasional',
            amountIdr: 1000000,
            txDateWib: DateTime(2026, 10, 5),
            description: 'Oktober normal',
            inputByUserId: 'u1',
            inputByName: 'Bendahara',
          ),
          TransactionEntry(
            id: 'tx_2',
            complexId: 'c1',
            bankAccountId: 'acc_1',
            type: TransactionType.expense,
            category: 'Operasional',
            amountIdr: 1000000,
            txDateWib: DateTime(2026, 11, 5),
            description: 'November normal',
            inputByUserId: 'u1',
            inputByName: 'Bendahara',
          ),
          TransactionEntry(
            id: 'tx_3',
            complexId: 'c1',
            bankAccountId: 'acc_1',
            type: TransactionType.income,
            category: 'Iuran',
            amountIdr: 1500000,
            txDateWib: DateTime(2026, 12, 5),
            description: 'Iuran Des',
            inputByUserId: 'u1',
            inputByName: 'Bendahara',
          ),
          TransactionEntry(
            id: 'tx_4',
            complexId: 'c1',
            bankAccountId: 'acc_1',
            type: TransactionType.expense,
            category: 'Perbaikan',
            amountIdr: 3000000,
            txDateWib: DateTime(2026, 12, 10),
            description: 'Pengeluaran mendadak tanpa nota',
            inputByUserId: 'u1',
            inputByName: 'Bendahara',
            hasReceiptPhoto: false,
          ),
        ];
        final bills = <BillItem>[
          const BillItem(
            id: 'b1',
            complexId: 'c1',
            houseId: 'h1',
            month: BillingMonth(2026, 12),
            componentId: 'f1',
            label: 'Iuran',
            amountIdr: 200000,
          ),
          const BillItem(
            id: 'b2',
            complexId: 'c1',
            houseId: 'h2',
            month: BillingMonth(2026, 12),
            componentId: 'f1',
            label: 'Iuran',
            amountIdr: 200000,
          ),
        ];

        final report = const CashflowAnalyticsEngine().analyze(
          accounts: accounts,
          transactions: transactions,
          bills: bills,
          nowWib: nowWib,
        );

        expect(report.points.length, 6);
        expect(report.points.last.endingBalanceIdr, 8500000);
        final types = report.anomalies.map((a) => a.type).toSet();
        expect(types, contains(CashflowAnomalyType.expenseSpike));
        expect(types, contains(CashflowAnomalyType.monthlyDeficit));
        expect(
          types,
          contains(CashflowAnomalyType.unapprovedOrNoReceiptExpense),
        );
        expect(types, contains(CashflowAnomalyType.collectionDrop));
      },
    );

    testWidgets('CashflowChartCard renders and allows tapping months', (
      tester,
    ) async {
      final repo = KomplekRepository.createPilotDemo();
      final report = const CashflowAnalyticsEngine().analyze(
        accounts: repo.bankAccounts,
        transactions: repo.transactions,
        bills: repo.bills,
        nowWib: repo.nowWib,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CashflowChartCard(report: report),
            ),
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('cashflow_chart_card')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('cashflow_month_btn_0')),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Ringkasan ${report.points.first.month.fullName}'),
        findsOneWidget,
      );
    });
  });

  group('#13 Multi-Struk Batch OCR & Smart Reconcile', () {
    test(
      'groups multiple receipts, rejects duplicates, flags manual edits, approves in 1 tap',
      () {
        final repo = KomplekRepository.createPilotDemo();
        final house = repo.currentHouse;
        final accId = repo.bankAccounts.first.id;
        final bytes1 = Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6]);
        final bytes2 = Uint8List.fromList(<int>[7, 8, 9, 10, 11, 12]);
        final sha1 = ImageHasher.sha256Hex(bytes1);
        final sha2 = ImageHasher.sha256Hex(bytes2);

        // Duplicate photo inside same batch must be rejected.
        final dupRes = repo.submitBatchPayment(
          house: house,
          bankAccountId: accId,
          receipts: <ReceiptProofItem>[
            ReceiptProofItem(
              id: 'r1',
              imageBytes: bytes1,
              sha256: sha1,
              ocrAmountIdr: 100000,
              userAmountIdr: 100000,
            ),
            ReceiptProofItem(
              id: 'r2',
              imageBytes: bytes1,
              sha256: sha1,
              ocrAmountIdr: 100000,
              userAmountIdr: 100000,
            ),
          ],
        );
        expect(dupRes.isFailure, isTrue);
        expect(dupRes.errorOrNull!.code, 'DUPLICATE_IN_BATCH');

        // Valid 2-receipt batch where receipt #2 was edited from OCR nominal.
        final batchRes = repo.submitBatchPayment(
          house: house,
          bankAccountId: accId,
          receipts: <ReceiptProofItem>[
            ReceiptProofItem(
              id: 'r1',
              imageBytes: bytes1,
              sha256: sha1,
              ocrAmountIdr: 100000,
              userAmountIdr: 100000,
              bankReference: 'REF001',
            ),
            ReceiptProofItem(
              id: 'r2',
              imageBytes: bytes2,
              sha256: sha2,
              ocrAmountIdr: 95000,
              userAmountIdr: 100012,
              bankReference: 'REF002',
            ),
          ],
        );
        expect(batchRes.isSuccess, isTrue);
        final sub = batchRes.valueOrNull!;
        expect(sub.isMultiReceipt, isTrue);
        expect(sub.receiptCount, 2);
        expect(sub.totalTransferIdr, 200012);
        expect(sub.hasManualOcrEdits, isTrue);
        expect(sub.isFlaggedSuspicious, isTrue);
        expect(sub.suspiciousReason, contains('diubah manual'));

        // Switch to Bendahara and approve the entire grouped bundle in 1 tap.
        final committee = repo.demoAccounts.firstWhere(
          (u) => u.hasCommitteeRole,
        );
        repo.switchDemoAccount(committee);
        final verifyRes = repo.verifyPayment(paymentId: sub.id, approve: true);
        expect(verifyRes.isSuccess, isTrue);
        expect(verifyRes.valueOrNull!.status, PaymentStatus.approved);
      },
    );
  });

  group('#2/#3/#4 CSV Excel Backup & Offline Photo Quota Cap', () {
    test('exportFullBackupCsv includes UTF-8 BOM and all 3 sections', () {
      final repo = KomplekRepository.createPilotDemo();
      final csv = repo.exportFullBackupCsv();
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, contains('SECTION,RUMAH_DAN_TAGIHAN'));
      expect(csv, contains('SECTION,TRANSAKSI_KAS'));
      expect(csv, contains('SECTION,ABSENSI_SATPAM'));
    });

    test(
      'PersistentWebOfflinePhotoBlobStore enforces maxStoredBlobs cap',
      () async {
        final store = PersistentWebOfflinePhotoBlobStore(
          maxStoredBlobs: 3,
          maxTotalBytes: 1024 * 1024,
        );
        for (var i = 0; i < 5; i++) {
          await store.writeBytes('op_$i', Uint8List.fromList(<int>[i, i + 1]));
        }
        expect(store.storedBlobCount, 3);
        expect(await store.readBytes('op_0'), isNull);
        expect(await store.readBytes('op_1'), isNull);
        expect(await store.readBytes('op_4'), isNotNull);
      },
    );
  });

  group('#15 Daily 12:30 WIB Payment Reminder', () {
    test(
      'routes bill_daily_noon_reminder to tagihan & computes next 12:30 WIB',
      () {
        expect(
          PushRouteResolver.resolveRoute(<String, dynamic>{
            'type': 'bill_daily_noon_reminder',
          }),
          AppRoute.wargaTagihan,
        );

        final beforeNoon = DateTime(2026, 12, 10, 10);
        expect(
          PushNotificationService.nextNoonWibDelay(beforeNoon),
          const Duration(hours: 2, minutes: 30),
        );

        final afterNoon = DateTime(2026, 12, 10, 13);
        expect(
          PushNotificationService.nextNoonWibDelay(afterNoon),
          const Duration(hours: 23, minutes: 30),
        );
      },
    );
  });

  group('#9 Dedicated Demo App (lib/main_demo.dart)', () {
    testWidgets('boots demo app, switches roles & resets state cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(const JagaKomplekDemoApp(showIntro: false));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('demo_control_bar')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('demo_switch_pengurus')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Panel Pengurus'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('demo_reset_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('demo_control_bar')),
        findsOneWidget,
      );
    });
  });
}

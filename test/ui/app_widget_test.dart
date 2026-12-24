import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_governance_setup_views.dart';
import 'package:jaga_komplek/ui/features/satpam/patrol_qr_scan_page.dart';
import 'package:jaga_komplek/ui/features/warga/kas_and_status_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_home_view.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  group('Jaga Komplek Widget & Responsive Tests', () {
    testWidgets('Warga 3-tap payment flow updates home status to Menunggu', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = KomplekRepository.createPilotDemo();
      final nav = AppNavigationController();
      await tester.pumpWidget(
        JagaKomplekApp(repository: repo, navController: nav),
      );
      await tester.pumpAndSettle();

      expect(find.text('Keluarga Budi'), findsOneWidget);
      expect(find.textContaining('A-12'), findsWidgets);
      expect(find.text('32 dari 40 rumah sudah lunas'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('home_bayar_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Transfer persis nominal ini'), findsOneWidget);

      final submitBtn = find.byKey(const ValueKey<String>('submit_proof_btn'));
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(find.text('Menunggu'), findsOneWidget);
      expect(
        find.text(
          'Bukti transfer Anda sedang dicocokkan dengan mutasi rekening.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'Emergency button ignores short tap and triggers only on 2-second hold',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = KomplekRepository.createPilotDemo();
        final nav = AppNavigationController();
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        final emergencyBtn = find.byKey(
          const ValueKey<String>('home_emergency_button'),
        );
        await tester.ensureVisible(emergencyBtn);
        await tester.pumpAndSettle();

        // Short tap should NOT trigger emergency
        await tester.tap(emergencyBtn);
        await tester.pump(const Duration(milliseconds: 250));
        expect(repo.activeEmergencyAlert, isNull);

        // Continuous 2-second hold SHOULD trigger emergency screen
        final gesture = await tester.startGesture(
          tester.getCenter(emergencyBtn),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 2200));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(repo.activeEmergencyAlert, isNotNull);
        expect(find.text('Panggilan darurat aktif'), findsOneWidget);
      },
    );

    testWidgets(
      'Satpam offline capture queues locally and guard screens hide 20% cap rule',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = KomplekRepository.createPilotDemo(
          mediaOcrService: _FakeDeviceMediaOcrService(),
          locationService: const _FakeLocationService(),
        );
        repo.switchDemoAccount(
          repo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
        );
        repo.syncQueue.setOnline(false);
        final nav = AppNavigationController(initialRoute: AppRoute.satpamHome);

        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        expect(find.text('Offline · 0 antre'), findsOneWidget);

        final patrolBtn = find.byKey(
          const ValueKey<String>('satpam_foto_patroli_btn'),
        );
        await tester.ensureVisible(patrolBtn);
        await tester.pumpAndSettle();
        await tester.tap(patrolBtn);
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('patrol_shutter_btn')),
        );
        await tester.pumpAndSettle();
        expect(repo.syncQueue.pendingCount, 1);

        // Payslip, Points & Rules screens must NEVER leak the internal 20% deduction cap
        for (final route in <AppRoute>[
          AppRoute.satpamSlip,
          AppRoute.satpamPoin,
          AppRoute.satpamAturan,
        ]) {
          nav.push(route);
          await tester.pumpAndSettle();
          expect(find.textContaining('20%'), findsNothing);
          expect(find.textContaining('batas potongan'), findsNothing);
        }

        // Guard can claim an open shift offer in 1 tap
        nav.go(AppRoute.satpamJadwal);
        await tester.pumpAndSettle();
        final claimBtn = find.text('Ambil shift ini');
        expect(claimBtn, findsOneWidget);
        await tester.ensureVisible(claimBtn);
        await tester.tap(claimBtn);
        await tester.pumpAndSettle();
        expect(find.text('Ambil shift ini'), findsNothing);
      },
    );

    testWidgets(
      'Warga secondary routes & Task 6.10 FeatureFlags gate work cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = KomplekRepository.createPilotDemo();
        final nav = AppNavigationController(
          initialRoute: AppRoute.wargaKomunitas,
        );
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        // Pilot default: optional modules are turned off
        expect(find.text('Mode Pilot Inti Aktif'), findsOneWidget);

        // Enable Kegiatan & Voting as Bendahara
        final rina = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        repo.switchDemoAccount(rina, mode: AppMode.pengurus);
        repo.updateFeatureFlags(
          repo.config.featureFlags.copyWith(kegiatanVoting: true),
        );
        await tester.pumpAndSettle();
        expect(find.text('Kegiatan & Voting Warga'), findsOneWidget);

        // Visit Warga secondary views and ensure zero exceptions/overflows
        for (final route in <AppRoute>[
          AppRoute.wargaDaftar,
          AppRoute.wargaRiwayatBayar,
          AppRoute.wargaLaporan,
          AppRoute.wargaPengumuman,
          AppRoute.wargaKeaktifan,
          AppRoute.wargaSaran,
          AppRoute.wargaPasang,
        ]) {
          nav.go(route);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'Pengurus desktop layout (1280x860) verifies payments, navigates all 8 sections & honors auditor mode',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = KomplekRepository.createPilotDemo();
        final rina = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        repo.switchDemoAccount(rina, mode: AppMode.pengurus);

        // Submit a payment for Rina's own house (B-01) so we verify UI blocks self-approval
        repo.submitPayment(
          house: repo.houses.firstWhere((h) => h.displayLabel == 'B-01'),
          selectedMonths: const <BillingMonth>[BillingMonth(2027, 1)],
          bankAccountId: 'acc_bca_rina',
          totalTransferIdr: 200015,
          rawOcrText: 'Transfer Berhasil Rp200.015',
          proofImageBytes: null,
        );

        final nav = AppNavigationController(
          initialRoute: AppRoute.pengurusDashboard,
        );
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        // Sidebar visible on wide viewport
        expect(find.text('Beralih ke mode warga'), findsOneWidget);

        // 1-tap accept matched payments (A-07 and B-03)
        await tester.tap(
          find.byKey(const ValueKey<String>('accept_matched_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('2 pembayaran yang cocok mutasi berhasil diterima.'),
          findsOneWidget,
        );

        // Rina attempting to approve her own house B-01 must show error snackbar
        final ownPay = repo.payments.firstWhere((p) => p.houseLabel == 'B-01');
        final approveOwnBtn = find.byKey(
          ValueKey<String>('approve_payment_${ownPay.id}'),
        );
        await tester.ensureVisible(approveOwnBtn);
        await tester.tap(approveOwnBtn);
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Pengurus tidak dapat memverifikasi pembayaran rumahnya sendiri',
          ),
          findsOneWidget,
        );

        // Navigate across all remaining Pengurus console sections cleanly
        for (final sectionLabel in <String>[
          'Rumah & warga',
          'Iuran & mutasi',
          'Jadwal & patroli',
          'Keuangan & laporan',
          'Keluhan & pengumuman',
          'Pengurus & pengaturan',
          'Sistem & setup',
        ]) {
          final item = find.text(sectionLabel).first;
          await tester.ensureVisible(item);
          await tester.tap(item);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        // Switch to Pemeriksa Kas (read-only auditor)
        final auditor = repo.demoAccounts.firstWhere((u) => u.isAuditorOnly);
        repo.switchDemoAccount(auditor, mode: AppMode.pengurus);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Mode Baca Saja (Pemeriksa Kas)'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Android 17 edge-to-edge bottom navigation insets keep modal sheet and Satpam CTA unclipped',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const bottomSystemNavLogical = 48.0;
        final dpr = tester.view.devicePixelRatio;
        tester.view.padding = FakeViewPadding(
          top: 32.0 * dpr,
          bottom: bottomSystemNavLogical * dpr,
        );
        tester.view.viewPadding = FakeViewPadding(
          top: 32.0 * dpr,
          bottom: bottomSystemNavLogical * dpr,
        );
        addTearDown(() {
          tester.view.resetPadding();
          tester.view.resetViewPadding();
        });

        final repo = KomplekRepository.createPilotDemo();
        final nav = AppNavigationController(
          initialRoute: AppRoute.wargaTagihan,
        );
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Open October (paid) and tap digital receipt modal sheet. The
        // pinned "Bayar sekarang" bar sits under the grid, so scroll first.
        final octTile = find.byKey(
          const ValueKey<String>('calendar_month_2026-10'),
        );
        await tester.ensureVisible(octTile);
        await tester.pumpAndSettle();
        await tester.tap(octTile);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final receiptBtn = find.text('Lihat kuitansi digital');
        await tester.ensureVisible(receiptBtn);
        await tester.tap(receiptBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final closeBtn = find.widgetWithText(FilledButton, 'Tutup');
        expect(closeBtn, findsOneWidget);
        final closeRect = tester.getRect(closeBtn);
        expect(
          closeRect.bottom,
          lessThanOrEqualTo(844.0 - bottomSystemNavLogical),
        );

        await tester.tap(closeBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Verify non-shell screen (Satpam) respects bottom system bar inset via MobileResponsiveFrame
        nav.go(AppRoute.satpamHome);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('RupiahInputFormatter formats 10000 as 10.000 while typing', (
      WidgetTester tester,
    ) async {
      final ctrl = TextEditingController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(
              controller: ctrl,
              inputFormatters: const <TextInputFormatter>[
                RupiahInputFormatter(),
              ],
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), '10000');
      expect(ctrl.text, '10.000');

      await tester.enterText(find.byType(TextField), 'Rp 1250000');
      expect(ctrl.text, '1.250.000');
    });

    testWidgets(
      'Registration form validates phone & email and Tolak button uses red border',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = KomplekRepository.createPilotDemo();
        final nav = AppNavigationController(initialRoute: AppRoute.wargaDaftar);
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('reg_name_field')),
          'Pak Hendro',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('reg_phone_field')),
          '12345',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('reg_email_field')),
          'salah-email',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('reg_block_field')),
          'a',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('reg_number_field')),
          '7',
        );
        final submitBtn = find.byKey(const ValueKey<String>('reg_submit_btn'));
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Format Nomor WhatsApp tidak valid'),
          findsOneWidget,
        );
        expect(find.textContaining('Format Email tidak valid'), findsOneWidget);
        expect(nav.currentRoute, AppRoute.wargaDaftar);

        // Enter valid phone & email -> navigates to PendingApprovalView
        await tester.enterText(
          find.byKey(const ValueKey<String>('reg_phone_field')),
          '+62 812-3456-7890',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('reg_email_field')),
          'hendro@komplek.id',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('reg_submit_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(nav.currentRoute, AppRoute.wargaMenunggu);

        // Verify Pengurus "Tolak" button renders a red danger border
        final rina = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        repo.switchDemoAccount(rina, mode: AppMode.pengurus);
        nav.go(AppRoute.pengurusDashboard);
        await tester.pumpAndSettle();

        final rejectFinder = find.widgetWithText(OutlinedButton, 'Tolak').first;
        expect(rejectFinder, findsOneWidget);
        final rejectBtn = tester.widget<OutlinedButton>(rejectFinder);
        final side = rejectBtn.style?.side?.resolve(<WidgetState>{});
        final bg = rejectBtn.style?.backgroundColor?.resolve(<WidgetState>{});
        expect(side?.color, AppColors.dangerBorder);
        expect(bg, AppColors.dangerSurface);

        // Warga "Ganti akun / keluar": white outlined pill with red text
        // (Melati Asri design system).
        nav.go(AppRoute.wargaProfil);
        await tester.pumpAndSettle();
        final logoutFinder = find.byKey(
          const ValueKey<String>('switch_account_btn'),
        );
        await tester.ensureVisible(logoutFinder);
        final logoutOutlined = tester.widget<OutlinedButton>(logoutFinder);
        expect(
          logoutOutlined.style?.backgroundColor?.resolve(<WidgetState>{}),
          AppColors.surface,
        );
        expect(
          logoutOutlined.style?.foregroundColor?.resolve(<WidgetState>{}),
          AppColors.dangerText,
        );
      },
    );

    testWidgets(
      'OCR upload proof & Patrol camera integrate cleanly with DeviceMediaOcrService',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeMedia = _FakeDeviceMediaOcrService();
        final repo = KomplekRepository.createPilotDemo(
          mediaOcrService: fakeMedia,
          locationService: const _FakeLocationService(),
        );
        final nav = AppNavigationController(
          initialRoute: AppRoute.wargaUploadBukti,
        );

        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        // Pick receipt from gallery and verify ML Kit OCR output is parsed
        final galleryBtn = find.byKey(
          const ValueKey<String>('upload_pick_gallery_btn'),
        );
        await tester.ensureVisible(galleryBtn);
        await tester.tap(galleryBtn);
        await tester.pumpAndSettle();
        expect(fakeMedia.galleryCalls, 1);
        expect(find.textContaining('99887766'), findsWidgets);

        // Rescan OCR
        final rescanBtn = find.byKey(const ValueKey<String>('rescan_ocr_btn'));
        await tester.ensureVisible(rescanBtn);
        await tester.tap(rescanBtn);
        await tester.pumpAndSettle();
        expect(fakeMedia.recognizeCalls, 1);

        // Submit payment proof with real scanned bytes & OCR reference
        final submitBtn = find.byKey(
          const ValueKey<String>('submit_proof_btn'),
        );
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(repo.payments.first.bankReference, '99887766');

        // Switch to Satpam patrol camera and verify native camera capture path
        repo.switchDemoAccount(
          repo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
        );
        nav.go(AppRoute.satpamPatroli);
        await tester.pumpAndSettle();
        final beforeCount = repo.patrolRounds.first.photos.length;
        await tester.tap(
          find.byKey(const ValueKey<String>('patrol_shutter_btn')),
        );
        await tester.pumpAndSettle();
        expect(fakeMedia.cameraCalls, 1);
        expect(repo.patrolRounds.first.photos.length, beforeCount + 1);
      },
    );

    test(
      'PlatformMediaOcrService communicates over native MethodChannel',
      () async {
        const channel = MethodChannel(PlatformMediaOcrService.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'capturePhoto' || call.method == 'pickImage') {
            return <String, dynamic>{
              'bytes': Uint8List.fromList(<int>[1, 2, 3, 4]),
              'filePath': '/cache/photo.jpg',
              'ocrText': 'Transfer Berhasil Rp. 200.012 Ref: ABC12345',
            };
          }
          if (call.method == 'recognizeText') {
            return <String, dynamic>{'rawText': 'Nominal Rp 200.012'};
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        const service = PlatformMediaOcrService();
        final captured = await service.capturePhoto(runOcr: true);
        expect(captured, isNotNull);
        expect(captured!.bytes, hasLength(4));
        expect(captured.ocrRawText, contains('200.012'));

        final text = await service.recognizeText(
          imageBytes: captured.bytes,
          filePath: captured.filePath,
        );
        expect(text, 'Nominal Rp 200.012');
      },
    );

    testWidgets(
      'PhoneInputFormatter & formatIndonesianPhone format numbers as 0812-8899-8737',
      (WidgetTester tester) async {
        expect(
          AppInputValidators.formatIndonesianPhone('081288998737'),
          '0812-8899-8737',
        );
        expect(
          AppInputValidators.formatIndonesianPhone('+62 812 8899 8737'),
          '0812-8899-8737',
        );
        expect(AppInputValidators.formatIndonesianPhone('112'), '112');

        final ctrl = TextEditingController();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TextField(
                controller: ctrl,
                inputFormatters: AppInputFormatters.phone,
              ),
            ),
          ),
        );

        await tester.enterText(find.byType(TextField), '081288998737');
        expect(ctrl.text, '0812-8899-8737');

        await tester.enterText(find.byType(TextField), '+6281288998737');
        expect(ctrl.text, '0812-8899-8737');
      },
    );

    testWidgets(
      'Back navigation pops 1 screen at a time without double-pop and asks confirmation before exiting',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = KomplekRepository.createPilotDemo();
        final nav = AppNavigationController();
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        // Build a 3-deep stack: Beranda -> Bayar -> Upload Bukti
        nav.push(AppRoute.wargaBayar);
        await tester.pumpAndSettle();
        nav.push(AppRoute.wargaUploadBukti);
        await tester.pumpAndSettle();
        expect(nav.stack.length, 3);

        // First system back pops ONLY Upload Bukti -> Bayar (no double-pop!)
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(nav.currentRoute, AppRoute.wargaBayar);
        expect(nav.stack.length, 2);

        // Second system back pops Bayar -> Beranda
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(nav.currentRoute, AppRoute.wargaHome);
        expect(nav.stack.length, 1);

        // Switching bottom tabs preserves full backstack:
        // Beranda -> Tagihan -> Lapor -> Lainnya
        nav.selectWargaTab(1);
        await tester.pumpAndSettle();
        nav.selectWargaTab(2);
        await tester.pumpAndSettle();
        nav.selectWargaTab(3);
        await tester.pumpAndSettle();
        expect(nav.stack, <AppRoute>[
          AppRoute.wargaHome,
          AppRoute.wargaTagihan,
          AppRoute.wargaKeluhan,
          AppRoute.wargaProfil,
        ]);

        // Back pops in reverse visited order without showing exit dialog
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(nav.currentRoute, AppRoute.wargaKeluhan);
        expect(
          find.byKey(const ValueKey<String>('exit_app_dialog')),
          findsNothing,
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(nav.currentRoute, AppRoute.wargaTagihan);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(nav.currentRoute, AppRoute.wargaHome);
        expect(
          find.byKey(const ValueKey<String>('exit_app_dialog')),
          findsNothing,
        );

        // Deep-linked non-home screen (depth 1) returns to Home instead of exit dialog
        nav.go(AppRoute.wargaKas);
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(nav.currentRoute, AppRoute.wargaHome);
        expect(
          find.byKey(const ValueKey<String>('exit_app_dialog')),
          findsNothing,
        );

        // Pengurus section switching preserves section backstack; exit dialog only on Home section
        repo.switchDemoAccount(
          repo.demoAccounts.firstWhere((u) => u.hasCommitteeRole),
          mode: AppMode.pengurus,
        );
        nav.go(AppRoute.pengurusDashboard);
        await tester.pumpAndSettle();
        nav.selectAdminSection('Keuangan & laporan');
        await tester.pumpAndSettle();
        nav.selectAdminSection('Rumah & warga');
        await tester.pumpAndSettle();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(nav.currentAdminSection, 'Keuangan & laporan');
        expect(
          find.byKey(const ValueKey<String>('exit_app_dialog')),
          findsNothing,
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          nav.currentAdminSection,
          AppNavigationController.defaultAdminSection,
        );
        expect(
          find.byKey(const ValueKey<String>('exit_app_dialog')),
          findsNothing,
        );

        // Return to Warga Home and verify exit confirmation dialog appears ONLY on Home
        repo.switchDemoAccount(
          repo.demoAccounts.firstWhere((u) => u.id == 'user_budi'),
          mode: AppMode.warga,
        );
        nav.go(AppRoute.wargaHome);
        await tester.pumpAndSettle();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('exit_app_dialog')),
          findsOneWidget,
        );
        expect(find.text('Keluar dari aplikasi?'), findsOneWidget);
        expect(
          find.text('Yakin mau keluar dari aplikasi Jaga Komplek?'),
          findsOneWidget,
        );

        // Cancel stays in app
        await tester.tap(find.byKey(const ValueKey<String>('exit_cancel_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('exit_app_dialog')),
          findsNothing,
        );
        expect(nav.currentRoute, AppRoute.wargaHome);
      },
    );

    testWidgets(
      'Push and pop transitions use opaque Cupertino slide without FadeTransition ghosting',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = KomplekRepository.createPilotDemo();
        final nav = AppNavigationController();
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        // Push Kas komplek from Beranda
        nav.push(AppRoute.wargaKas);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        // Mid-push: strictly ONE persistent bottom NavigationBar (never 2 sliding
        // copies!), and it sits OUTSIDE the inner Navigator's transition!
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ClipRect).first,
            matching: find.byType(NavigationBar),
          ),
          findsNothing,
        );

        // Mid-push route wrapper uses opaque Cupertino slide, never FadeTransition
        expect(
          find.ancestor(
            of: find.byType(ComplexCashView),
            matching: find.byType(CupertinoPageTransition),
          ),
          findsAtLeastNWidgets(1),
        );
        expect(
          find.ancestor(
            of: find.byType(ComplexCashView),
            matching: find.byType(FadeTransition),
          ),
          findsNothing,
        );
        expect(
          find.ancestor(
            of: find.byType(WargaHomeView),
            matching: find.byType(FadeTransition),
          ),
          findsNothing,
        );

        await tester.pumpAndSettle();
        expect(find.text('Kas komplek'), findsOneWidget);
        expect(find.byType(NavigationBar), findsOneWidget);

        // Hardware Back pops Kas komplek declaratively (identical to AppBar back)
        // so nav.stack updates IMMEDIATELY and mid-transition rebuilds never re-push it.
        await tester.binding.handlePopRoute();
        expect(nav.stack.length, 1);
        expect(nav.currentRoute, AppRoute.wargaHome);

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        // Mid-pop: still strictly ONE stationary NavigationBar
        expect(find.byType(NavigationBar), findsOneWidget);

        // Trigger a mid-transition repository rebuild; must NOT re-push Kas komplek
        repo.toggleWhatsappReminder(!repo.currentUser.whatsappReminderEnabled);
        await tester.pump(const Duration(milliseconds: 60));

        expect(
          find.ancestor(
            of: find.byType(ComplexCashView),
            matching: find.byType(CupertinoPageTransition),
          ),
          findsAtLeastNWidgets(1),
        );
        expect(
          find.ancestor(
            of: find.byType(ComplexCashView),
            matching: find.byType(FadeTransition),
          ),
          findsNothing,
        );
        expect(
          find.ancestor(
            of: find.byType(WargaHomeView),
            matching: find.byType(FadeTransition),
          ),
          findsNothing,
        );

        await tester.pumpAndSettle();
        expect(nav.currentRoute, AppRoute.wargaHome);
        expect(find.byType(ComplexCashView), findsNothing);

        // Hardware Back on Home opens exit dialog; pressing Back again dismisses ONLY the dialog
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('exit_app_dialog')),
          findsOneWidget,
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('exit_app_dialog')),
          findsNothing,
        );
        expect(nav.currentRoute, AppRoute.wargaHome);
      },
    );

    testWidgets(
      'Photographed gang rows on SatpamHome open Gang Photo Gallery & full-screen viewer',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeMedia = _FakeDeviceMediaOcrService();
        final repo = KomplekRepository.createPilotDemo(
          mediaOcrService: fakeMedia,
          locationService: const _FakeLocationService(),
        );
        repo.switchDemoAccount(
          repo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
        );
        final nav = AppNavigationController(initialRoute: AppRoute.satpamHome);
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        // Tap photographed gang (Gang Melati has 3/3 demo photos)
        final melatiRow = find.byKey(
          const ValueKey<String>('gang_row_cp_melati'),
        );
        await tester.ensureVisible(melatiRow);
        await tester.tap(melatiRow);
        await tester.pumpAndSettle();

        expect(find.text('Foto Patroli · Gang Melati'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('gang_photos_grid_cp_melati')),
          findsOneWidget,
        );

        // Tap first photo thumbnail to open full-screen zoom viewer
        final firstPhoto = repo.patrolRounds.first.photos.firstWhere(
          (p) => p.checkpointId == 'cp_melati',
        );
        await tester.tap(
          find.byKey(
            ValueKey<String>(
              'gang_sheet_thumb_${firstPhoto.clientOperationId}',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('photo_viewer_dialog')),
          findsOneWidget,
        );

        // Close viewer cleanly
        await tester.tap(
          find.byKey(const ValueKey<String>('photo_viewer_close_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('photo_viewer_dialog')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Photo-required menus capture & persist photos (ExtraActivity, ReportComplaint, GuardComplaintTask)',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeMedia = _FakeDeviceMediaOcrService();
        final repo = KomplekRepository.createPilotDemo(
          mediaOcrService: fakeMedia,
          locationService: const _FakeLocationService(),
        );
        repo.switchDemoAccount(
          repo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
        );
        final nav = AppNavigationController(
          initialRoute: AppRoute.satpamAktivitas,
        );
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        // Capture Before & After photos for ExtraActivity
        await tester.tap(
          find.byKey(
            const ValueKey<String>('extra_activity_before_camera_btn'),
          ),
        );
        await tester.pumpAndSettle();
        final afterBtn = find.byKey(
          const ValueKey<String>('extra_activity_after_camera_btn'),
        );
        await tester.ensureVisible(afterBtn);
        await tester.tap(afterBtn);
        await tester.pumpAndSettle();

        final submitActBtn = find.byKey(
          const ValueKey<String>('extra_activity_submit_btn'),
        );
        await tester.ensureVisible(submitActBtn);
        await tester.tap(submitActBtn);
        await tester.pumpAndSettle();

        expect(repo.extraActivities.first.beforePhotoBytes, isNotNull);
        expect(repo.extraActivities.first.afterPhotoBytes, isNotNull);

        // Allow floating snackbar to dismiss before switching screens
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Switch to Warga ReportComplaint -> attach before photo & submit
        repo.switchDemoAccount(
          repo.demoAccounts.firstWhere((u) => u.id == 'user_budi'),
        );
        nav.go(AppRoute.wargaLapor);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('complaint_desc_field')),
          'Lampu taman blok A mati sejak semalam.',
        );
        final compPhotoBtn = find.byKey(
          const ValueKey<String>('complaint_photo_camera_btn'),
        );
        await tester.ensureVisible(compPhotoBtn);
        await tester.tap(compPhotoBtn);
        await tester.pumpAndSettle();

        final compSubmitBtn = find.byKey(
          const ValueKey<String>('complaint_submit_btn'),
        );
        await tester.ensureVisible(compSubmitBtn);
        await tester.tap(compSubmitBtn);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('terms_accept_btn')),
        );
        await tester.pumpAndSettle();

        final createdComplaint = repo.complaints.first;
        expect(createdComplaint.beforePhotoBytes, isNotNull);

        // Switch to Satpam GuardComplaintTasks -> capture real after photo & resolve
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        repo.switchDemoAccount(
          repo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
        );
        nav.go(AppRoute.satpamTugasKeluhan);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ambil foto sesudah & selesaikan').first);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            ValueKey<String>(
              'guard_complaint_after_cam_${createdComplaint.id}',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            ValueKey<String>('guard_complaint_submit_${createdComplaint.id}'),
          ),
        );
        await tester.pumpAndSettle();

        final resolved = repo.complaints.firstWhere(
          (c) => c.id == createdComplaint.id,
        );
        expect(resolved.afterPhotoBytes, isNotNull);
        expect(resolved.hasAfterPhoto, isTrue);
      },
    );
  });

  group('Pemindai QR patroli', () {
    Future<KomplekRepository> openPatrolWithQr(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(() => PatrolQrScanPage.debugCameraOverride = null);

      final repo = KomplekRepository.createPilotDemo(
        mediaOcrService: _FakeDeviceMediaOcrService(),
        locationService: const _FakeLocationService(),
      );
      final rina = repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(CommitteePosition.bendahara),
      );
      repo.switchDemoAccount(rina, mode: AppMode.pengurus);
      repo.updateFeatureFlags(
        repo.config.featureFlags.copyWith(qrCheckpoint: true),
      );
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
      );
      repo.syncQueue.setOnline(false);
      final nav = AppNavigationController(initialRoute: AppRoute.satpamPatroli);
      await tester.pumpWidget(
        JagaKomplekApp(repository: repo, navController: nav),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('satpam scan QR pos dulu, baru tombol foto muncul', (
      WidgetTester tester,
    ) async {
      String? scanned;
      PatrolQrScanPage.debugCameraOverride = (onCode) => TextButton(
        key: const ValueKey<String>('fake_camera_scan'),
        onPressed: () => onCode(scanned!),
        child: const Text('scan'),
      );
      final repo = await openPatrolWithQr(tester);
      final round = repo.activeRoundFor('guard_darto')!;
      final minPhotos = repo.config.patrolMinPhotosPerCheckpoint;
      final target = repo.checkpoints.firstWhere(
        (cp) =>
            round.photos.where((p) => p.checkpointId == cp.id).length <
            minPhotos,
      );
      final other = repo.checkpoints.firstWhere((cp) => cp.id != target.id);

      expect(
        find.byKey(const ValueKey<String>('patrol_shutter_btn')),
        findsNothing,
      );
      final scanBtn = find.byKey(const ValueKey<String>('patrol_scan_qr_btn'));
      expect(scanBtn, findsOneWidget);

      // Stiker pos lain: layar pindah ke pos itu.
      scanned = 'jagakomplek:cp:${other.id}:${'ab' * 32}';
      await tester.ensureVisible(scanBtn);
      await tester.tap(scanBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('fake_camera_scan')));
      await tester.pumpAndSettle();
      expect(find.textContaining('QR ${other.name} terbaca'), findsOneWidget);

      final shutter = find.byKey(const ValueKey<String>('patrol_shutter_btn'));
      expect(shutter, findsOneWidget);
      await tester.ensureVisible(shutter);
      await tester.tap(shutter);
      await tester.pumpAndSettle();
      final queued = repo.syncQueue.pendingItems.single;
      expect(queued.payload['checkpointId'], other.id);
      expect(queued.payload['qrToken'], scanned);
    });

    testWidgets('kamera bermasalah: satpam bisa ketik kode cadangan', (
      WidgetTester tester,
    ) async {
      PatrolQrScanPage.debugCameraOverride = (_) => const SizedBox();
      final repo = await openPatrolWithQr(tester);
      final scanBtn = find.byKey(const ValueKey<String>('patrol_scan_qr_btn'));
      await tester.ensureVisible(scanBtn);
      await tester.tap(scanBtn);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('qr_scan_type_code_btn')),
      );
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey<String>('qr_manual_code_field'));
      await tester.enterText(field, '12');
      await tester.tap(
        find.byKey(const ValueKey<String>('qr_manual_code_submit')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('8 huruf atau angka'), findsOneWidget);

      await tester.enterText(field, '3fa9-0c1b');
      await tester.tap(
        find.byKey(const ValueKey<String>('qr_manual_code_submit')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('dicatat'), findsOneWidget);

      final shutter = find.byKey(const ValueKey<String>('patrol_shutter_btn'));
      await tester.ensureVisible(shutter);
      await tester.tap(shutter);
      await tester.pumpAndSettle();
      expect(repo.syncQueue.pendingItems.single.payload['qrToken'], '3FA90C1B');
    });

    testWidgets('pengurus diminta yakin sebelum mewajibkan QR', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = KomplekRepository.createPilotDemo();
      final rina = repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(CommitteePosition.bendahara),
      );
      repo.switchDemoAccount(rina, mode: AppMode.pengurus);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('id'),
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminGovernanceSettingsSection(repository: repo),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey<String>('flag_qr_checkpoint'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Wajibkan scan QR?'), findsOneWidget);
      expect(repo.config.featureFlags.qrCheckpoint, isFalse);

      await tester.tap(
        find.byKey(const ValueKey<String>('qr_turn_on_confirm')),
      );
      await tester.pumpAndSettle();
      expect(repo.config.featureFlags.qrCheckpoint, isTrue);

      final stickers = find.byKey(const ValueKey<String>('qr_stickers_btn'));
      await tester.ensureVisible(stickers);
      await tester.tap(stickers);
      await tester.pumpAndSettle();
      expect(find.text('QR pos patroli'), findsWidgets);
      expect(find.textContaining('Kode cadangan:'), findsWidgets);
    });
  });
}

class _FakeDeviceMediaOcrService implements DeviceMediaOcrService {
  int cameraCalls = 0;
  int galleryCalls = 0;
  int recognizeCalls = 0;

  @override
  Future<CapturedMediaResult?> capturePhoto({
    bool preferFrontCamera = false,
    bool runOcr = false,
    int maxDimension = DeviceMediaOcrService.defaultMaxDimension,
    int jpegQuality = DeviceMediaOcrService.defaultJpegQuality,
  }) async {
    cameraCalls++;
    return CapturedMediaResult(
      bytes: Uint8List.fromList(
        List<int>.generate(64, (i) => (cameraCalls * 41 + i * 19) % 256),
      ),
      filePath: '/tmp/cam_$cameraCalls.jpg',
      ocrRawText: runOcr
          ? 'Transfer Berhasil\nRp. 200.012,00\n07/12/2026\nNo. Referensi 99887766'
          : null,
    );
  }

  @override
  Future<CapturedMediaResult?> pickImageFromGallery({
    bool runOcr = false,
  }) async {
    galleryCalls++;
    return CapturedMediaResult(
      bytes: Uint8List.fromList(
        List<int>.generate(64, (i) => (galleryCalls * 31 + i * 13) % 256),
      ),
      filePath: '/tmp/gal_$galleryCalls.jpg',
      ocrRawText: runOcr
          ? 'Transfer Berhasil\nRp. 200.012,00\n07/12/2026\nNo. Referensi 99887766'
          : null,
    );
  }

  @override
  Future<List<CapturedMediaResult>> pickMultipleImagesFromGallery({
    bool runOcr = true,
    int maxCount = 10,
  }) async {
    final first = await pickImageFromGallery(runOcr: runOcr);
    return first == null
        ? const <CapturedMediaResult>[]
        : <CapturedMediaResult>[first];
  }

  @override
  Future<PickedContact?> pickContact() async =>
      const PickedContact(name: 'Budi Santoso', phone: '081288998737');

  @override
  Future<String> recognizeText({
    required Uint8List imageBytes,
    String? filePath,
  }) async {
    recognizeCalls++;
    return 'Transfer Berhasil\nRp. 200.012,00\n07/12/2026\nNo. Referensi 99887766';
  }

  @override
  Future<CapturedMediaResult?> recoverLostPhoto() async => null;
}

/// GPS fix standing in Gang Kenanga (the gang still missing photos in the demo).
class _FakeLocationService implements DeviceLocationService {
  const _FakeLocationService();

  @override
  Future<LocationFix> currentFix() async => const LocationFix(
    latitude: -6.209400,
    longitude: 106.846200,
    accuracyMeters: 6,
  );
}

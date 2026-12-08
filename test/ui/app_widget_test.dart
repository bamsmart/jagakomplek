import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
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

      expect(find.text('Keluarga Budi · Rumah A-12'), findsOneWidget);
      expect(find.text('32 dari 40 rumah sudah lunas'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('home_bayar_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Transfer persis nominal ini'), findsOneWidget);

      final toUpload = find.byKey(const ValueKey<String>('pay_to_upload_btn'));
      await tester.ensureVisible(toUpload);
      await tester.tap(toUpload);
      await tester.pumpAndSettle();

      final submitBtn = find.byKey(const ValueKey<String>('submit_proof_btn'));
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(find.text('Menunggu verifikasi bendahara'), findsOneWidget);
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

        await tester.tap(
          find.byKey(const ValueKey<String>('satpam_foto_patroli_btn')),
        );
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

        // Open October (paid) and tap digital receipt modal sheet
        await tester.tap(
          find.byKey(const ValueKey<String>('calendar_month_2026-10')),
        );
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
        expect(side?.color, AppColors.dangerBorder);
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
        await tester.tap(
          find.byKey(const ValueKey<String>('upload_pick_gallery_btn')),
        );
        await tester.pumpAndSettle();
        expect(fakeMedia.galleryCalls, 1);
        expect(find.textContaining('99887766'), findsWidgets);

        // Rescan OCR
        await tester.tap(find.byKey(const ValueKey<String>('rescan_ocr_btn')));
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
  Future<String> recognizeText({
    required Uint8List imageBytes,
    String? filePath,
  }) async {
    recognizeCalls++;
    return 'Transfer Berhasil\nRp. 200.012,00\n07/12/2026\nNo. Referensi 99887766';
  }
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

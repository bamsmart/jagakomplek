// ignore_for_file: avoid_redundant_argument_values
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/biometric_unlock_service.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/features/auth/login_and_pin_views.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

class _FakeBiometric extends BiometricUnlockService {
  @override
  Future<bool> isAvailable() async => false;
  @override
  Future<bool> hasSavedPin(String guardId) async => false;
  @override
  Future<void> savePin({required String guardId, required String pin}) async {}
  @override
  Future<String?> unlockPin(String guardId) async => null;
  @override
  Future<void> clear(String guardId) async {}
}

class _FakeDeviceMediaOcrService implements DeviceMediaOcrService {
  const _FakeDeviceMediaOcrService();

  @override
  Future<CapturedMediaResult?> capturePhoto({
    bool preferFrontCamera = false,
    bool runOcr = false,
    int maxDimension = DeviceMediaOcrService.defaultMaxDimension,
    int jpegQuality = DeviceMediaOcrService.defaultJpegQuality,
  }) async {
    return CapturedMediaResult(
      bytes: Uint8List.fromList(List<int>.generate(64, (i) => i * 3)),
      filePath: '/tmp/test_selfie.jpg',
    );
  }

  @override
  Future<CapturedMediaResult?> pickImageFromGallery({bool runOcr = false}) async => null;

  @override
  Future<List<CapturedMediaResult>> pickMultipleImagesFromGallery({
    bool runOcr = true,
    int maxCount = 10,
  }) async => const <CapturedMediaResult>[];

  @override
  Future<PickedContact?> pickContact() async => null;

  @override
  Future<String> recognizeText({
    required Uint8List imageBytes,
    String? filePath,
  }) async => '';

  @override
  Future<CapturedMediaResult?> recoverLostPhoto() async => null;
}

void main() {
  final originalBio = BiometricUnlockService.instance;
  setUp(() => BiometricUnlockService.instance = _FakeBiometric());
  tearDown(() => BiometricUnlockService.instance = originalBio);

  group('Satpam PIN Login Navigation Bugfix Test', () {
    testWidgets(
      'Setelah satpam login pakai PIN & selfie, berhasil diarahkan ke beranda satpam (satpamHome)',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        final now = WibDateTime.wib(2026, 12, 7, 7, 0);
        final repo = KomplekRepository.createPilotDemo(
          clock: () => now,
          mediaOcrService: const _FakeDeviceMediaOcrService(),
        );
        // Pastikan belum ada guard aktif yang ter-select
        repo.endGuardShift('guard_darto');
        repo.endGuardShift('guard_joko');

        final nav = AppNavigationController(initialRoute: AppRoute.satpamMasukShift);

        await tester.pumpWidget(
          JagaKomplekApp(
            repository: repo,
            navController: nav,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(GuardShiftCheckInView), findsOneWidget);

        // Pilih satpam Pak Joko.
        final jokoOption = find.text('Pak Joko');
        expect(jokoOption, findsOneWidget);
        await tester.tap(jokoOption);
        await tester.pumpAndSettle();

        // Satpam Pak Joko masuk shift dengan PIN 123456 & selfie.
        final pinField = find.byKey(const ValueKey<String>('guard_pin_field'));
        expect(pinField, findsOneWidget);
        await tester.enterText(pinField, '123456');

        final selfieBtn = find.byKey(const ValueKey<String>('capture_selfie_btn'));
        expect(selfieBtn, findsOneWidget);
        await tester.ensureVisible(selfieBtn);
        await tester.tap(selfieBtn);
        await tester.pumpAndSettle();

        final submitBtn = find.byKey(const ValueKey<String>('start_shift_btn'));
        expect(submitBtn, findsOneWidget);
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        // Verifikasi bahwa satpam diarahkan ke SatpamHomeView dan bukan ke LoginView.
        expect(nav.currentRoute.path, AppRoute.satpamHome.path);
        expect(find.byType(SatpamHomeView), findsOneWidget);
        expect(find.byType(LoginView), findsNothing);
      },
    );

    testWidgets(
      'Jika satpam sudah tercatat masuk pada shift ini, membuka halaman langsung mengarahkan otomatis ke beranda satpam',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        final now = WibDateTime.wib(2026, 12, 7, 13, 45);
        final repo = KomplekRepository.createPilotDemo(
          clock: () => now,
          mediaOcrService: const _FakeDeviceMediaOcrService(),
        );

        // Pre-start shift untuk Pak Darto sehingga statusnya sudah tercatat masuk.
        repo.startGuardShift(
          guardId: 'guard_darto',
          enteredPin: '123456',
          selfieCaptured: true,
        );

        final nav = AppNavigationController(initialRoute: AppRoute.satpamMasukShift);

        await tester.pumpWidget(
          JagaKomplekApp(
            repository: repo,
            navController: nav,
          ),
        );
        await tester.pumpAndSettle();

        // Karena Pak Darto sudah tercatat aktif di shift ini, otomatis langsung diarahkan ke home satpam!
        expect(nav.currentRoute.path, AppRoute.satpamHome.path);
        expect(find.byType(SatpamHomeView), findsOneWidget);
      },
    );
  });
}

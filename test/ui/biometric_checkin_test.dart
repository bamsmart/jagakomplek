import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/biometric_unlock_service.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/auth/login_and_pin_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// 1.9 / P3.2: sidik jari/wajah untuk satpam di HP pribadi saja.
class _FakeBiometric extends BiometricUnlockService {
  _FakeBiometric({this.available = true, this.savedPin});

  final bool available;
  String? savedPin;
  int unlockCalls = 0;
  final List<String> cleared = <String>[];

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> hasSavedPin(String guardId) async => savedPin != null;

  @override
  Future<void> savePin({required String guardId, required String pin}) async {
    savedPin = pin;
  }

  @override
  Future<String?> unlockPin(String guardId) async {
    unlockCalls++;
    return savedPin;
  }

  @override
  Future<void> clear(String guardId) async {
    cleared.add(guardId);
    savedPin = null;
  }
}

KomplekRepository _repoWithPersonalGuard() {
  final repo = KomplekRepository.createNewComplex(
    complexName: 'Griya Asri',
    founderName: 'Ibu Ratna',
    founderBlock: 'b',
    founderNumber: '7',
    clock: () => WibDateTime.wib(2027, 1, 15, 9),
  );
  final res = repo
      .addGuardQuick(
        fullName: 'Darto Wibowo',
        phone: '081234567890',
        phoneMode: GuardPhoneMode.personal,
      )
      .valueOrNull!;
  repo.acceptGuardInvite(code: res.invite!.code, newPin: '482915');
  return repo;
}

Future<void> _pump(WidgetTester tester, KomplekRepository repo) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.buildTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('id'),
      home: GuardShiftCheckInView(
        repository: repo,
        nav: AppNavigationController(initialRoute: AppRoute.satpamMasukShift),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final original = BiometricUnlockService.instance;
  tearDown(() => BiometricUnlockService.instance = original);

  testWidgets(
    'HP pribadi dengan PIN tersimpan: tombol sidik jari mengisi PIN',
    (tester) async {
      final fake = _FakeBiometric(savedPin: '482915');
      BiometricUnlockService.instance = fake;
      await _pump(tester, _repoWithPersonalGuard());

      final btn = find.byKey(const ValueKey<String>('biometric_unlock_btn'));
      expect(btn, findsOneWidget);
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(fake.unlockCalls, 1);
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('guard_pin_field')),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller!.text, '482915');
    },
  );

  testWidgets('belum tersimpan: tawarkan simpan, tanpa tombol sidik jari', (
    tester,
  ) async {
    BiometricUnlockService.instance = _FakeBiometric();
    await _pump(tester, _repoWithPersonalGuard());

    expect(
      find.byKey(const ValueKey<String>('biometric_unlock_btn')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('biometric_remember_tile')),
      findsOneWidget,
    );
  });

  testWidgets('HP pos bersama tidak pernah menawarkan biometrik', (
    tester,
  ) async {
    BiometricUnlockService.instance = _FakeBiometric(savedPin: '482915');
    final repo = KomplekRepository.createNewComplex(
      complexName: 'Griya Asri',
      founderName: 'Ibu Ratna',
      founderBlock: 'b',
      founderNumber: '7',
      clock: () => WibDateTime.wib(2027, 1, 15, 9),
    )..addGuardQuick(fullName: 'Slamet Riyadi');
    await _pump(tester, repo);

    expect(
      find.byKey(const ValueKey<String>('biometric_unlock_btn')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('biometric_remember_tile')),
      findsNothing,
    );
  });

  testWidgets('HP tanpa sidik jari terdaftar: tampilan PIN biasa', (
    tester,
  ) async {
    BiometricUnlockService.instance = _FakeBiometric(available: false);
    await _pump(tester, _repoWithPersonalGuard());

    expect(
      find.byKey(const ValueKey<String>('biometric_remember_tile')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('guard_pin_field')),
      findsOneWidget,
    );
  });

  testWidgets(
    'PIN tersimpan ditolak (sudah diganti) -> dihapus, minta PIN baru',
    (tester) async {
      final fake = _FakeBiometric(savedPin: '731946');
      BiometricUnlockService.instance = fake;
      await _pump(tester, _repoWithPersonalGuard());

      final btn = find.byKey(const ValueKey<String>('biometric_unlock_btn'));
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(fake.cleared, hasLength(1));
      expect(fake.savedPin, isNull);
      expect(find.textContaining('sudah tidak berlaku'), findsOneWidget);
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/house_scene.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ceria draws its houses inside the dues card. They must stay clear of every
/// text in it, and step aside when the words need the room.
void main() {
  const amount = ValueKey<String>('home_hero_amount');
  const subtitle = ValueKey<String>('home_hero_subtitle');
  const pill = ValueKey<String>('home_month_status_pill');
  const progress = ValueKey<String>('home_all_houses_progress');
  const bell = ValueKey<String>('home_announcement_bell');

  Future<void> pumpHome(
    WidgetTester tester, {
    AppThemeVariant variant = AppThemeVariant.ceria,
    required double width,
    double textScale = 1,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AppThemeController.instance.debugSet(variant);
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    addTearDown(
      () => AppThemeController.instance.debugSet(AppThemeVariant.fallback),
    );
    final repo = KomplekRepository.createPilotDemo();
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere(
        (u) => u.primaryRole != AppRole.satpam && !u.hasCommitteeRole,
      ),
    );
    repo.setAppMode(AppMode.warga);
    final nav = AppNavigationController();
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    nav.go(AppRoute.wargaHome);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(tester.takeException(), isNull);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  for (final width in <double>[360, 390, 900]) {
    testWidgets('gambar rumah tidak menimpa teks di lebar $width', (
      tester,
    ) async {
      await pumpHome(tester, width: width);

      final scene = tester.getRect(find.byType(HouseScene));
      for (final key in <Key>[amount, subtitle, pill, progress]) {
        expect(
          scene.overlaps(tester.getRect(find.byKey(key))),
          isFalse,
          reason: '$key tertimpa gambar',
        );
      }
      // Greeting and bell come first, on their own.
      expect(
        tester.getRect(find.byKey(bell)).bottom,
        lessThan(tester.getRect(find.byKey(pill)).top),
      );
      await close(tester);
    });
  }

  testWidgets('nominal iuran tetap satu baris di HP kecil', (tester) async {
    await pumpHome(tester, width: 360);

    final text = tester.widget<Text>(find.byKey(amount));
    expect(
      tester.getSize(find.byKey(amount)).height,
      lessThan(text.style!.fontSize! * 1.5),
    );
    await close(tester);
  });

  testWidgets('gambar mengalah saat teks diperbesar', (tester) async {
    await pumpHome(tester, width: 360, textScale: 1.6);

    expect(find.byType(HouseScene), findsNothing);
    await close(tester);
  });

  testWidgets('tema lain tidak memakai gambar rumah', (tester) async {
    await pumpHome(tester, variant: AppThemeVariant.hijau, width: 390);

    expect(find.byType(HouseScene), findsNothing);
    await close(tester);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/home_street_scene.dart';
import 'package:jaga_komplek/ui/core/widgets/house_scene.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ceria draws its houses inside the dues card. They must stay clear of every
/// text in it, and step aside when the words need the room.
void main() {
  const amount = ValueKey<String>('home_hero_amount');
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
      for (final key in <Key>[amount, pill, progress]) {
        expect(
          scene.overlaps(tester.getRect(find.byKey(key))),
          isFalse,
          reason: '$key tertimpa gambar',
        );
      }
      // The paid houses fill the room beside the drawing, not a row below it.
      expect(tester.getRect(find.byKey(progress)).top, lessThan(scene.bottom));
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

  testWidgets('rumah menyala setelah iuran dikirim lalu disetujui', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppThemeController.instance.debugSet(AppThemeVariant.hijau);
    addTearDown(
      () => AppThemeController.instance.debugSet(AppThemeVariant.fallback),
    );
    final repo = KomplekRepository.createPilotDemo();
    final resident = repo.currentUser;
    await tester.pumpWidget(
      JagaKomplekApp(
        repository: repo,
        navController: AppNavigationController(),
      ),
    );
    await tester.pumpAndSettle();
    HouseLights lights() =>
        tester.widget<DuesHouseScene>(find.byType(DuesHouseScene)).lights;
    expect(lights(), HouseLights.lampOnly);
    expect(
      tester
          .getRect(find.byType(DuesHouseScene))
          .overlaps(tester.getRect(find.byKey(amount))),
      isFalse,
    );

    final house = repo.currentHouse;
    final open = repo.bills
        .where((b) => b.houseId == house.id && b.status == BillStatus.unpaid)
        .toList();
    final sent = repo.submitPayment(
      house: house,
      selectedMonths: open.map((b) => b.month).toList(),
      bankAccountId: 'acc_bca_rina',
      totalTransferIdr:
          open.fold<int>(0, (s, b) => s + b.remainingIdr) + house.uniqueCode,
      rawOcrText: null,
      proofImageBytes: null,
    );
    await tester.pumpAndSettle();
    expect(lights(), HouseLights.door);

    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere(
        (u) => u.hasCommitteeRole && u.houseIds.isNotEmpty,
      ),
      mode: AppMode.pengurus,
    );
    repo.verifyPayment(paymentId: sent.valueOrNull!.id, approve: true);
    repo.switchDemoAccount(resident, mode: AppMode.warga);
    await tester.pumpAndSettle();
    expect(lights(), HouseLights.all);
  });
}

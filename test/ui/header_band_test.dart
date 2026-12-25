import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_signature.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  tearDown(
    () => AppThemeController.instance.debugSet(AppThemeVariant.fallback),
  );

  Future<AppNavigationController> open(
    WidgetTester tester, {
    double width = 390,
    double height = 1500,
    AppThemeVariant variant = AppThemeVariant.hijau,
  }) async {
    AppThemeController.instance.debugSet(variant);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    addTearDown(tester.view.reset);
    final nav = AppNavigationController();
    await tester.pumpWidget(
      JagaKomplekApp(
        repository: KomplekRepository.createPilotDemo(),
        navController: nav,
      ),
    );
    await tester.pumpAndSettle();
    return nav;
  }

  Finder panelBoxes() => find.descendant(
    of: find.byType(HeaderBandOverlap),
    matching: find.byWidgetPredicate(
      (w) => w is ColoredBox && w.color == AppColors.panel,
    ),
  );

  testWidgets('the band and light status icons show on a phone', (
    tester,
  ) async {
    await open(tester);
    expect(panelBoxes(), findsOneWidget);
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);
  });

  testWidgets('no band on a tablet or in the other themes', (tester) async {
    await open(tester, width: 1000);
    expect(panelBoxes(), findsNothing);
    await open(tester, variant: AppThemeVariant.ceria);
    expect(panelBoxes(), findsNothing);
  });

  testWidgets('home goes from what must be done now to what can wait', (
    tester,
  ) async {
    await open(tester);
    double top(String key) =>
        tester.getTopLeft(find.byKey(ValueKey<String>(key))).dy;
    final order = <double>[
      top('home_bayar_btn'),
      top('quick_kas'),
      top('current_guard_portrait'),
      top('home_announcements'),
      top('home_emergency_button'),
    ];
    expect(order, orderedEquals(<double>[...order]..sort()));
  });

  testWidgets('the alarm stays in reach above the bottom bar', (tester) async {
    await open(tester, height: 700);
    final alarm = find.byKey(const ValueKey<String>('home_emergency_button'));
    final before = tester.getRect(alarm);
    final bar = tester.getRect(find.byType(NavigationBar));
    expect(before.bottom, lessThanOrEqualTo(bar.top));
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(alarm), before);
  });

  testWidgets('a short tap on SOS explains the hold and sends nothing', (
    tester,
  ) async {
    await open(tester, width: 320, height: 700);
    final alarm = find.byKey(const ValueKey<String>('home_emergency_button'));
    expect(find.text('Tahan 2 detik tanpa dilepas'), findsNothing);
    final gesture = await tester.startGesture(tester.getCenter(alarm));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pump();
    final hint = tester.getRect(find.text('Tahan 2 detik tanpa dilepas'));
    expect(hint.left, greaterThanOrEqualTo(0));
    expect(hint.right, lessThan(tester.getRect(alarm).left));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Tahan 2 detik tanpa dilepas'), findsNothing);
    expect(find.text('Panggilan darurat aktif'), findsNothing);
  });

  testWidgets('dues move to the top once the guest is allowed in', (
    tester,
  ) async {
    await open(tester);
    double top(Finder f) => tester.getTopLeft(f).dy;
    final pay = find.byKey(const ValueKey<String>('home_bayar_btn'));
    expect(top(find.textContaining('Tamu: ')), lessThan(top(pay)));
    await tester.tap(find.text('Izinkan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tamu: '), findsNothing);
    // Saldo Kas stays right below the dues card.
    final cash = find.byKey(const ValueKey<String>('quick_kas'));
    expect(top(cash), greaterThan(top(pay)));
    expect(top(find.textContaining('Tamu diizinkan')), greaterThan(top(cash)));
  });

  testWidgets('every tab page carries the flower on its header', (
    tester,
  ) async {
    final nav = await open(tester);
    final flower = find.byWidgetPredicate(
      (w) => w is BrandRingsMotif && w.headerBand,
    );
    for (final route in <AppRoute>[
      AppRoute.wargaHome,
      AppRoute.wargaTagihan,
      AppRoute.wargaKeluhan,
      AppRoute.wargaProfil,
    ]) {
      nav.go(route);
      await tester.pumpAndSettle();
      expect(flower, findsWidgets, reason: route.path);
    }
  });
}

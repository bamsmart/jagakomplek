import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/warga/year_house.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Tagihan menggambar setahun sebagai rumah 12 jendela: lunas berarti menyala.
void main() {
  const december = BillingMonth(2026, 12);

  Future<void> open(
    WidgetTester tester, {
    AppThemeVariant variant = AppThemeVariant.fallback,
    Size size = const Size(360, 780),
    double textScale = 1,
    bool Function(BillingMonth month)? keep,
  }) async {
    AppThemeController.instance.debugSet(variant);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    addTearDown(
      () => AppThemeController.instance.debugSet(AppThemeVariant.fallback),
    );
    final repo = KomplekRepository.createPilotDemo();
    final houseId = repo.currentHouse.id;
    if (keep != null) {
      repo.debugKeepBills((b) => b.houseId != houseId || keep(b.month));
    }
    await tester.pumpWidget(
      JagaKomplekApp(
        repository: repo,
        navController: AppNavigationController(
          initialRoute: AppRoute.wargaTagihan,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  YearHouseWindow window(WidgetTester tester, BillingMonth m) => tester.widget(
    find.byKey(ValueKey<String>('calendar_month_${m.isoMonth}')),
  );

  testWidgets('bulan lunas menyala, bulan ini gelap dan terpilih', (
    tester,
  ) async {
    await open(tester);
    expect(window(tester, const BillingMonth(2026, 10)).look, MonthWindow.paid);
    expect(window(tester, december).look, MonthWindow.due);
    expect(window(tester, december).selected, isTrue);
    expect(find.text('11 dari 12 bulan lunas'), findsOneWidget);
  });

  testWidgets('bulan sebelum warga bergabung tidak dihitung belum lunas', (
    tester,
  ) async {
    await open(tester, keep: (m) => m == december);
    expect(find.text('0 dari 1 bulan lunas'), findsOneWidget);
    expect(
      window(tester, const BillingMonth(2026, 1)).look,
      MonthWindow.closed,
    );
    expect(find.text('Belum terbit'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey<String>('calendar_month_2026-01')),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Rumah Anda tidak punya tagihan di bulan ini.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('tagihan_bayar_btn')),
      findsNothing,
    );
  });

  testWidgets('nominal hanya di struk, tidak diulang di tombol bayar', (
    tester,
  ) async {
    await open(tester);
    expect(find.textContaining('200.000'), findsOneWidget);
    expect(find.text('Bayar sekarang'), findsOneWidget);
  });

  testWidgets('pembaca layar mendengar bulan dan statusnya', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(find.bySemanticsLabel('Desember 2026: Belum bayar'), findsOne);
    expect(find.bySemanticsLabel('Oktober 2026: Lunas'), findsOne);
    handle.dispose();
  });

  for (final variant in AppThemeVariant.values) {
    testWidgets('muat di HP kecil dengan huruf besar: ${variant.label}', (
      tester,
    ) async {
      await open(
        tester,
        variant: variant,
        size: const Size(360, 640),
        textScale: 1.6,
      );
    });
  }

  testWidgets('Riwayat berupa ikon, tetap mudah ditekan dan bernama', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Riwayat'), findsNothing);
    final button = find.byTooltip('Riwayat');
    expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(44));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Tagihan rumah'), findsNothing);
  });

  testWidgets('jumlah lunas ada di rumah, tidak sejajar dengan judul', (
    tester,
  ) async {
    await open(tester);
    final sign = tester.getRect(find.text('11 dari 12 bulan lunas'));
    expect(sign.top, greaterThan(tester.getRect(find.byType(YearHouse)).top));
    expect(sign.center.dx, closeTo(180, 1));
  });

  testWidgets('belum bayar ditandai silang merah dan label merah tegas', (
    tester,
  ) async {
    await open(tester);
    expect(MonthWindow.due.icon, Icons.close_rounded);
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    expect(
      tester
          .widget<StatusPill>(
            find.byKey(const ValueKey<String>('w02_month_status_pill')),
          )
          .strong,
      isTrue,
    );
  });

  testWidgets('jendela cukup besar untuk jempol', (tester) async {
    await open(tester);
    final size = tester.getSize(
      find.byKey(const ValueKey<String>('calendar_month_2026-12')),
    );
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(48));
  });
}

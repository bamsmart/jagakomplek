import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/house_street_meter.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Deretan rumah di kartu iuran Beranda dan petak pintasan di bawahnya.
void main() {
  Future<void> pumpMeter(
    WidgetTester tester, {
    required int count,
    required int total,
    double width = 300,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            child: HouseStreetMeter(
              count: count,
              total: total,
              color: Colors.amber,
              trackColor: Colors.grey,
              windowColor: Colors.black,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  double height(WidgetTester tester) =>
      tester.getSize(find.byType(HouseStreetMeter)).height;

  testWidgets('komplek kecil satu deret, komplek besar beberapa deret', (
    tester,
  ) async {
    await pumpMeter(tester, count: 2, total: 5);
    expect(find.byType(AppCellMeter), findsNothing);
    // Satu rumah tidak lebih tinggi dari batasnya.
    expect(height(tester), closeTo(48, 0.1));

    await pumpMeter(tester, count: 33, total: 40);
    expect(find.byType(AppCellMeter), findsNothing);
    // 40 rumah di 300 px: dua deret berisi 20.
    expect(height(tester), closeTo(2 * 15 * 0.84 + 7, 0.1));
  });

  testWidgets('ratusan rumah atau data kosong kembali ke bilah biasa', (
    tester,
  ) async {
    await pumpMeter(tester, count: 100, total: 300);
    expect(find.byType(AppCellMeter), findsOneWidget);

    await pumpMeter(tester, count: 0, total: 0);
    expect(find.byType(AppCellMeter), findsOneWidget);
  });

  testWidgets('petak Kas di Beranda memuat saldo dan membuka halaman Kas', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = KomplekRepository.createPilotDemo();
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere(
        (u) => u.primaryRole != AppRole.satpam && !u.hasCommitteeRole,
      ),
      mode: AppMode.warga,
    );
    final nav = AppNavigationController();
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    nav.go(AppRoute.wargaHome);
    await tester.pumpAndSettle();

    final tile = find.byKey(const ValueKey<String>('quick_kas'));
    expect(
      find.descendant(of: tile, matching: find.text('Rp12.450.000')),
      findsOneWidget,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(nav.currentRoute, AppRoute.wargaKas);
  });
}

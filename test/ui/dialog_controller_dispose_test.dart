import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Regression: sheets and dialogs used to dispose their text controllers as
/// soon as the route was popped, while the exit animation still rebuilt the
/// fields. On a phone that showed the red
/// `'_dependents.isEmpty': is not true` screen.
void main() {
  Future<(KomplekRepository, AppNavigationController)> openAdmin(
    WidgetTester tester,
    String section,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = KomplekRepository.createPilotDemo();
    final nav = AppNavigationController();
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    await tester.pumpAndSettle();
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere((u) => u.hasCommitteeRole),
      mode: AppMode.pengurus,
    );
    nav.go(AppRoute.pengurusDashboard);
    await tester.pumpAndSettle();
    nav.selectAdminSection(section);
    await tester.pumpAndSettle();
    return (repo, nav);
  }

  testWidgets('house detail sheet opens, refreshes and saves without crash', (
    tester,
  ) async {
    final (repo, _) = await openAdmin(tester, 'Rumah & warga');
    final item = find.textContaining('· Gang').first;
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('house_edit_save_btn')), findsOneWidget);

    // A realtime refresh while the sheet is open.
    repo.notifyListeners();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('house_edit_save_btn')));
    // Data changes mid exit-animation, like a realtime refetch would.
    await tester.pump(const Duration(milliseconds: 50));
    repo.notifyListeners();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('house_edit_save_btn')), findsNothing);

    // Opening it again still works.
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('house_edit_save_btn')), findsOneWidget);
  });

  testWidgets('add guard sheet saves without crash', (tester) async {
    final (repo, _) = await openAdmin(tester, 'Jadwal & patroli');
    // Only ketua / koordinator keamanan may add guards.
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere((u) => u.canManageGuards),
      mode: AppMode.pengurus,
    );
    await tester.pumpAndSettle();
    final guardsBefore = repo.guards.length;
    await tester.tap(find.text('Satpam & Slip gaji'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('admin_add_guard_btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('guard_quick_name_field')),
      'Joko Santoso',
    );
    await tester.tap(find.byKey(const ValueKey('guard_type_reserve')));
    await tester.enterText(
      find.byKey(const ValueKey('guard_quick_pay_field')),
      '120000',
    );
    await tester.pumpAndSettle();
    final add = find.byKey(const ValueKey('guard_quick_add_btn'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pump(const Duration(milliseconds: 50));
    repo.notifyListeners();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(repo.guards.length, guardsBefore + 1);
    final added = repo.guards.last;
    expect(added.fullName, 'Joko Santoso');
    expect(added.guardType.name, 'reserve');
    expect(added.reserveShiftRateIdr, 120000);
    expect(find.byKey(const ValueKey('guard_new_pin_text')), findsOneWidget);
  });

  testWidgets('salary dialog saves without crash', (tester) async {
    final (repo, _) = await openAdmin(tester, 'Jadwal & patroli');
    await tester.tap(find.text('Satpam & Slip gaji'));
    await tester.pumpAndSettle();
    final btn = find.byKey(const ValueKey('admin_guard_rate_btn_guard_joko'));
    await tester.ensureVisible(btn);
    await tester.tap(btn);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('guard_rate_base_field')),
      '3000000',
    );
    await tester.tap(find.byKey(const ValueKey('guard_rate_save_btn')));
    await tester.pump(const Duration(milliseconds: 50));
    repo.notifyListeners();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      repo.guards.firstWhere((g) => g.id == 'guard_joko').baseSalaryIdr,
      3000000,
    );
    expect(find.byKey(const ValueKey('guard_rate_save_btn')), findsNothing);
  });
}

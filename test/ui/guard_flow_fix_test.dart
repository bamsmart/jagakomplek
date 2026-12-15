import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_management_pages.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  testWidgets(
    'Satpam terdaftar "Lihat" membuka daftar satpam di tab Jadwal & patroli',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = KomplekRepository.createPilotDemo();
      final ketua = repo.demoAccounts.firstWhere((u) => u.canManageGuards);
      repo.switchDemoAccount(ketua);

      final nav = AppNavigationController(
        initialRoute: AppRoute.pengurusDashboard,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ListenableBuilder(
                listenable: repo,
                builder: (context, _) =>
                    ComplexReadinessCard(repository: repo, nav: nav),
              ),
            ),
          ),
        ),
      );

      final lihatBtn = find.byKey(
        const ValueKey<String>('readiness_open_satpamTerdaftar'),
      );
      await tester.ensureVisible(lihatBtn);
      await tester.tap(lihatBtn);
      await tester.pumpAndSettle();

      expect(nav.currentAdminSection, 'Jadwal & patroli');
      expect(nav.adminGuardSubTab, 'satpam');
    },
  );

  testWidgets(
    'Ubah jam shift di Terbitkan Jadwal membuka sheet Pengaturan Shift',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = KomplekRepository.createPilotDemo();
      final ketua = repo.demoAccounts.firstWhere((u) => u.canManageGuards);
      repo.switchDemoAccount(ketua);

      final nav = AppNavigationController(
        initialRoute: AppRoute.pengurusTerbitkanJadwal,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AdminPublishScheduleView(repository: repo, nav: nav),
        ),
      );

      final editShiftBtn = find.byKey(
        const ValueKey<String>('publish_schedule_edit_shift_btn'),
      );
      await tester.ensureVisible(editShiftBtn);
      await tester.tap(editShiftBtn);
      await tester.pumpAndSettle();

      expect(find.text('Pengaturan shift'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('shift_setup_save_btn')),
        findsOneWidget,
      );
    },
  );
}

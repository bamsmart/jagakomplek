import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';

void main() {
  late KomplekRepository repository;

  setUp(() {
    repository = KomplekRepository.createPilotDemo();
    final chairman = repository.demoAccounts.firstWhere(
      (u) => u.committeePositions.contains(CommitteePosition.ketua),
    );
    repository.switchDemoAccount(chairman, mode: AppMode.pengurus);
  });

  testWidgets(
    'GuardSetupPanel closes dialog and shows SnackBar on success when isSheet is true',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showGuardSetupSheet(context, repository),
                child: const Text('Open Sheet'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();

      expect(find.byType(GuardSetupPanel), findsOneWidget);

      // Enter guard name
      await tester.enterText(
        find.byKey(const ValueKey<String>('guard_quick_name_field')),
        'Satpam Tester Baroe',
      );
      await tester.pumpAndSettle();

      // Tap Add Guard
      await tester.tap(
        find.byKey(const ValueKey<String>('guard_quick_add_btn')),
      );
      await tester.pumpAndSettle();

      // Sheet should be closed and SnackBar shown
      expect(find.byType(GuardSetupPanel), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.text('Satpam Satpam Tester Baroe berhasil ditambahkan.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('showEditGuardDialog updates satpam name and shows SnackBar', (
    tester,
  ) async {
    final targetGuard = repository.guards.first;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () =>
                  showEditGuardDialog(context, repository, targetGuard),
              child: const Text('Edit Guard'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Edit Guard'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('edit_guard_name_field')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('edit_guard_name_field')),
      'Pak Joko Edit',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('edit_guard_save_btn')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(
      repository.guards.firstWhere((g) => g.id == targetGuard.id).fullName,
      equals('Pak Joko Edit'),
    );
  });

  testWidgets(
    'showDeleteOrDeactivateGuardDialog prompts deactivate for scheduled guard',
    (tester) async {
      final scheduledGuard = repository.guards.first;
      expect(repository.hasActiveGuardSchedule(scheduledGuard.id), isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showDeleteOrDeactivateGuardDialog(
                  context,
                  repository,
                  scheduledGuard,
                ),
                child: const Text('Manage Guard'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Manage Guard'));
      await tester.pumpAndSettle();

      expect(find.text('Nonaktifkan Satpam?'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('confirm_deactivate_guard_btn')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('confirm_deactivate_guard_btn')),
      );
      await tester.pumpAndSettle();

      expect(
        repository.guards.firstWhere((g) => g.id == scheduledGuard.id).isActive,
        isFalse,
      );
      expect(find.byType(SnackBar), findsOneWidget);
    },
  );
}

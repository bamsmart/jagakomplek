import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/engines/schedule_and_patrol_engine.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_portrait.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAAEElEQVR4nGOoiLKBIwbiOAC6wxDhRfiofQAAAABJRU5ErkJggg==',
);

GuardProfile _onDutyGuard(KomplekRepository repo) {
  final name = repo.currentGuardDisplayState().guardName;
  return repo.guards.firstWhere((g) => g.fullName == name);
}

void main() {
  group('Foto satpam bertugas', () {
    test('only pengurus or the guard themself can set the photo', () {
      final repo = KomplekRepository.createPilotDemo();
      final guard = _onDutyGuard(repo);

      // Warga (default account) cannot change it.
      expect(
        repo.setGuardPhoto(guardId: guard.id, photoBytes: _png).isFailure,
        isTrue,
      );

      final rina = repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(CommitteePosition.bendahara),
      );
      repo.switchDemoAccount(rina, mode: AppMode.pengurus);
      expect(
        repo.setGuardPhoto(guardId: guard.id, photoBytes: _png).isSuccess,
        isTrue,
      );
      expect(repo.currentGuardDisplayState().guardPhotoBytes, _png);
      expect(repo.currentGuardDisplayState().guardPhotoCaption, 'Foto profil');

      repo.setGuardPhoto(guardId: guard.id, photoBytes: null);
      expect(repo.currentGuardDisplayState().guardPhotoBytes, isNull);
    });

    test('today\'s check-in selfie wins over the profile photo', () {
      const engine = ScheduleAndPatrolEngine();
      final selfie = base64Decode(base64Encode(_png));
      final guard = GuardProfile(
        id: 'g1',
        complexId: 'c',
        userId: 'u',
        fullName: 'Darto',
        initials: 'DA',
        phone: '081200000001',
        guardType: GuardType.permanent,
        phoneMode: GuardPhoneMode.personal,
        baseSalaryIdr: 0,
        reserveShiftRateIdr: 0,
        joinDateWib: DateTime(2026),
        photoBytes: _png,
      );
      final state = engine.resolveCurrentGuardCard(
        currentAssignment: null,
        activeAttendance: ShiftAttendance(
          id: 'a',
          assignmentId: 'x',
          guardId: 'g1',
          loginAtWib: DateTime(2026, 12, 8, 6, 2),
          selfieCaptured: true,
          selfieBytes: selfie,
        ),
        activeGuard: guard,
        holdingPreviousGuard: null,
        coordinatorPhone: '0812',
        postPhone: '0813',
        emergencyNumber: '112',
      );
      expect(identical(state.guardPhotoBytes, selfie), isTrue);
      expect(state.guardPhotoCaption, 'Foto masuk shift 06.02');
    });

    for (final variant in AppThemeVariant.values) {
      testWidgets('info komplek shows the on-duty face (${variant.id})', (
        tester,
      ) async {
        AppThemeController.instance.debugSet(variant);
        addTearDown(
          () => AppThemeController.instance.debugSet(AppThemeVariant.fallback),
        );
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = KomplekRepository.createPilotDemo();
        final rina = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        final budi = repo.currentUser;
        repo.switchDemoAccount(rina, mode: AppMode.pengurus);
        repo.setGuardPhoto(guardId: _onDutyGuard(repo).id, photoBytes: _png);
        repo.switchDemoAccount(budi);

        final nav = AppNavigationController();
        addTearDown(nav.dispose);
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();
        // The on-duty card lives on Info komplek (Beranda only shows it
        // when nobody is at the post).
        nav.push(AppRoute.wargaInfo);
        await tester.pumpAndSettle();

        final portrait = find.byKey(const Key('current_guard_portrait'));
        expect(portrait, findsOneWidget);
        expect(
          find.descendant(of: portrait, matching: find.byType(Image)),
          findsOneWidget,
        );
        expect(tester.widget<GuardPortrait>(portrait).hasPhoto, isTrue);

        await tester.ensureVisible(portrait);
        await tester.tap(portrait);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_residents_billing_views.dart';
import 'package:jaga_komplek/ui/features/warga/titip_rumah_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

KomplekRepository _makeExecutiveRepo(CommitteePosition position) {
  final repo = KomplekRepository.createPilotDemo();
  final existing = repo.demoAccounts
      .where((u) => u.committeePositions.contains(position))
      .firstOrNull;
  if (existing != null) {
    repo.switchDemoAccount(existing, mode: AppMode.pengurus);
    return repo;
  }
  final synthetic = UserAccount(
    id: 'user_${position.name}',
    complexId: repo.config.complexId,
    fullName: 'Pengurus ${position.label}',
    phone: '081299900011',
    primaryRole: AppRole.warga,
    houseIds: <String>[repo.houses.first.id],
    committeePositions: <CommitteePosition>[position],
  );
  repo.switchDemoAccount(synthetic, mode: AppMode.pengurus);
  return repo;
}

void main() {
  group('Fitur 1: PIN satpam dapat diatur oleh pengurus', () {
    test('addGuardQuick mendukung PIN 6 angka manual & menolak PIN lemah', () {
      final repo = _makeExecutiveRepo(CommitteePosition.sekretaris);

      final weak = repo.addGuardQuick(
        fullName: 'Satpam Lemah',
        initialPin: '123456',
      );
      expect(weak.isFailure, isTrue);
      expect(weak.errorOrNull!.code, 'WEAK_PIN');

      final shortPin = repo.addGuardQuick(
        fullName: 'Satpam Pendek',
        initialPin: '12345',
      );
      expect(shortPin.isFailure, isTrue);
      expect(shortPin.errorOrNull!.code, 'INVALID_PIN_FORMAT');

      final ok = repo.addGuardQuick(
        fullName: 'Slamet Custom',
        initialPin: '739204',
      );
      expect(ok.isSuccess, isTrue);
      final enrolled = ok.valueOrNull!;
      expect(enrolled.initialPin, '739204');
      expect(
        repo.pinAuthService
            .verifyPin(guardId: enrolled.guard.id, enteredPin: '739204')
            .isSuccess,
        isTrue,
      );
    });

    test(
      'regenerateGuardPin menerima customPin, membuka kunci, atau acak otomatis',
      () {
        final repo = _makeExecutiveRepo(CommitteePosition.bendahara);
        final guard = repo.guards.first;

        repo.pinAuthService.lockGuardPin(guard.id);
        expect(
          repo.pinAuthService.recordFor(guard.id)?.isCurrentlyLocked,
          isTrue,
        );

        final bad = repo.regenerateGuardPin(guard.id, customPin: '012345');
        expect(bad.isFailure, isTrue);
        expect(bad.errorOrNull!.code, 'WEAK_PIN');

        final custom = repo.regenerateGuardPin(guard.id, customPin: '482916');
        expect(custom.isSuccess, isTrue);
        expect(custom.valueOrNull, '482916');
        expect(
          repo.pinAuthService.recordFor(guard.id)?.isCurrentlyLocked,
          isFalse,
        );
        expect(
          repo.pinAuthService
              .verifyPin(guardId: guard.id, enteredPin: '482916')
              .isSuccess,
          isTrue,
        );

        final auto = repo.regenerateGuardPin(guard.id);
        expect(auto.isSuccess, isTrue);
        expect(auto.valueOrNull, matches(RegExp(r'^\d{6}$')));
      },
    );

    testWidgets('showSetGuardPinDialog menyimpan PIN manual pilihan pengurus', (
      tester,
    ) async {
      final repo = _makeExecutiveRepo(CommitteePosition.sekretaris);
      final guard = repo.guards.first;
      String? savedPin;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  final res = await showSetGuardPinDialog(
                    context,
                    repository: repo,
                    guard: guard,
                  );
                  savedPin = res?.valueOrNull;
                },
                child: const Text('Buka Dialog'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Dialog'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('guard_custom_pin_field')),
        '123456',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('guard_save_custom_pin_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('guard_custom_pin_error')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('guard_custom_pin_field')),
        '846291',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('guard_save_custom_pin_btn')),
      );
      await tester.pumpAndSettle();

      expect(savedPin, '846291');
      expect(
        repo.pinAuthService
            .verifyPin(guardId: guard.id, enteredPin: '846291')
            .isSuccess,
        isTrue,
      );
    });
  });

  group('Fitur 2: Titip Rumah (rumah ditinggal)', () {
    test(
      'warga lapor, cegah overlap & >60 hari, satpam cek, lalu tandai pulang',
      () {
        final repo = KomplekRepository.createPilotDemo();
        final ownHouse = repo.currentHouse;
        final otherHouse = repo.houses.firstWhere((h) => h.id != ownHouse.id);
        final today = repo.nowWib;

        // Resident cannot submit for another resident's house.
        final foreign = repo.submitEntrustedHouse(
          houseId: otherHouse.id,
          startDateWib: today,
          endDateWib: today.add(const Duration(days: 3)),
        );
        expect(foreign.isFailure, isTrue);
        expect(foreign.errorOrNull!.code, 'FORBIDDEN');

        // Reject duration > 60 days (F-10).
        final tooLong = repo.submitEntrustedHouse(
          houseId: ownHouse.id,
          startDateWib: today,
          endDateWib: today.add(const Duration(days: 190)),
        );
        expect(tooLong.isFailure, isTrue);
        expect(tooLong.errorOrNull!.code, 'DURATION_TOO_LONG');

        // Submit valid house watch.
        final submitted = repo.submitEntrustedHouse(
          houseId: ownHouse.id,
          startDateWib: today,
          endDateWib: today.add(const Duration(days: 4)),
          notes: 'Lampu teras otomatis',
          emergencyContact: '081200009999',
        );
        expect(submitted.isSuccess, isTrue);
        final watch = submitted.valueOrNull!;
        expect(watch.status, HouseWatchStatus.active);
        expect(watch.emergencyContact, '081200009999');

        // Overlapping date range rejected.
        final overlap = repo.submitEntrustedHouse(
          houseId: ownHouse.id,
          startDateWib: today.add(const Duration(days: 2)),
          endDateWib: today.add(const Duration(days: 6)),
        );
        expect(overlap.isFailure, isTrue);
        expect(overlap.errorOrNull!.code, 'WATCH_OVERLAP');

        // Guard marks house checked with photo.
        repo.markEntrustedHouseChecked(
          entryId: watch.id,
          guardName: 'Pak Joko',
          photoBytes: Uint8List.fromList(<int>[1, 2, 3]),
          notes: 'Pagar terkunci rapi',
        );
        final checked = repo
            .entrustedHousesForHouse(ownHouse.id)
            .firstWhere((e) => e.id == watch.id);
        expect(checked.checkCount, 1);
        expect(checked.lastCheckedByGuardName, 'Pak Joko');

        // Resident marks returned ("Sudah pulang").
        final completed = repo.updateEntrustedHouseStatus(
          watchId: watch.id,
          newStatus: HouseWatchStatus.completed,
        );
        expect(completed.isSuccess, isTrue);
        expect(completed.valueOrNull!.status, HouseWatchStatus.completed);
      },
    );

    testWidgets('WargaTitipRumahView dan tab Titip rumah pengurus merender', (
      tester,
    ) async {
      final repo = KomplekRepository.createPilotDemo();
      final nav = AppNavigationController(
        initialRoute: AppRoute.wargaTitipRumah,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: WargaTitipRumahView(repository: repo, nav: nav),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Titip Rumah'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('titip_rumah_add_btn')),
        findsOneWidget,
      );

      // Submit through bottom sheet.
      await tester.tap(
        find.byKey(const ValueKey<String>('titip_rumah_add_btn')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('titip_rumah_notes_field')),
        'Mudik 3 hari',
      );
      final submitBtn = find.byKey(
        const ValueKey<String>('titip_rumah_submit_btn'),
      );
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(find.text('Mudik 3 hari'), findsOneWidget);

      // Admin Titip rumah tab lists active watches cleanly.
      final ketuaRepo = _makeExecutiveRepo(CommitteePosition.ketua);
      ketuaRepo.submitEntrustedHouse(
        houseId: ketuaRepo.houses.first.id,
        startDateWib: ketuaRepo.nowWib,
        endDateWib: ketuaRepo.nowWib.add(const Duration(days: 2)),
        notes: 'Catatan admin',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminHousesResidentsSection(repository: ketuaRepo),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final titipTab = find.textContaining('Titip rumah');
      expect(titipTab, findsOneWidget);
      await tester.tap(titipTab);
      await tester.pumpAndSettle();
      expect(find.text('Catatan admin'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('admin_add_titip_rumah_btn')),
        findsOneWidget,
      );
    });
  });

  group(
    'Fitur 3: Semua pengurus eksekutif setara; Pemeriksa Kas baca-saja',
    () {
      const executiveRoles = <CommitteePosition>[
        CommitteePosition.ketua,
        CommitteePosition.bendahara,
        CommitteePosition.koordinatorKeamanan,
        CommitteePosition.sekretaris,
      ];

      for (final role in executiveRoles) {
        test('${role.label} dapat mengelola seluruh fitur pengurus', () {
          final repo = _makeExecutiveRepo(role);
          final u = repo.currentUser;

          expect(u.canManageCommitteeFeatures, isTrue);
          expect(u.canVerifyPayments, isTrue);
          expect(u.canManageGuards, isTrue);
          expect(
            AppRouteGuard.canAccess(
              AppRoute.pengurusPersiapan,
              user: u,
              isDemoMode: false,
            ),
            isTrue,
          );
          expect(AppRouteGuard.canAccessPayroll(u, isDemoMode: false), isTrue);
          expect(
            repo.createCommitteeInvite(CommitteePosition.sekretaris).isSuccess,
            isTrue,
          );
          expect(repo.rotateJoinCodeLocally().isSuccess, isTrue);
          expect(repo.exportComplexSnapshotJson().isSuccess, isTrue);
          expect(
            repo
                .regenerateGuardPin(repo.guards.first.id, customPin: '629174')
                .isSuccess,
            isTrue,
          );
        });
      }

      test('Pemeriksa Kas tetap baca-saja namun dapat menandai audit', () {
        final repo = _makeExecutiveRepo(CommitteePosition.pemeriksaKas);
        final u = repo.currentUser;

        expect(u.isAuditorOnly, isTrue);
        expect(u.canManageCommitteeFeatures, isFalse);
        expect(u.canVerifyPayments, isFalse);
        expect(u.canManageGuards, isFalse);
        expect(
          AppRouteGuard.canAccess(
            AppRoute.pengurusPersiapan,
            user: u,
            isDemoMode: false,
          ),
          isFalse,
        );
        expect(AppRouteGuard.canAccessPayroll(u, isDemoMode: false), isFalse);
        expect(
          repo.createCommitteeInvite(CommitteePosition.bendahara).isFailure,
          isTrue,
        );
        expect(repo.rotateJoinCodeLocally().isFailure, isTrue);
        expect(repo.exportComplexSnapshotJson().isFailure, isTrue);
        expect(
          repo
              .regenerateGuardPin(repo.guards.first.id, customPin: '629174')
              .isFailure,
          isTrue,
        );
        expect(
          repo.markReportAudited(repo.publishedReports.first.id).isSuccess,
          isTrue,
        );
        expect(
          repo
              .markReconciliationAudited(repo.reconciliations.first.id)
              .isSuccess,
          isTrue,
        );
      });
    },
  );
}

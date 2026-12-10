import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/features/auth/login_and_pin_views.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

KomplekRepository _newComplex() => KomplekRepository.createNewComplex(
  complexName: 'Griya Asri',
  founderName: 'Ibu Ratna',
  founderBlock: 'b',
  founderNumber: '7',
  clock: () => WibDateTime.wib(2027, 1, 15, 9),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Atur shift satpam', () {
    test(
      '2 shift: Pagi dan Malam, tiap shift selesai saat berikutnya mulai',
      () {
        final plan = ShiftConfig.planFromStarts(const <int>[6, 18]);
        expect(plan.map((s) => s.code), <ShiftCode>[
          ShiftCode.pagi,
          ShiftCode.malam,
        ]);
        expect(plan.first.endHour, 18);
        expect(plan.last.endHour, 6);
        expect(ShiftConfig.validatePlan(plan), isNull);
      },
    );

    test('jam yang tidak berurutan atau tidak menutup 24 jam ditolak', () {
      expect(
        ShiftConfig.validatePlan(
          ShiftConfig.planFromStarts(const <int>[14, 6, 22]),
        ),
        isNotNull,
      );
      expect(
        ShiftConfig.validatePlan(ShiftConfig.planFromStarts(const <int>[6, 6])),
        isNotNull,
      );
      expect(
        ShiftConfig.validatePlan(<ShiftConfig>[
          ShiftConfig.planFromStarts(const <int>[6, 18]).first,
        ]),
        isNotNull,
      );
    });

    test('mengubah jumlah shift memperbarui jadwal ke depan', () {
      final repo = _newComplex();
      repo.addGuardQuick(fullName: 'Pak Andi');
      final res = repo.setShiftConfigsLocally(
        ShiftConfig.planFromStarts(const <int>[7, 19]),
      );
      expect(res.isSuccess, isTrue);
      expect(repo.shiftConfigs, hasLength(2));
      final upcoming = repo.shiftAssignments.where(
        (a) => a.startWib.isAfter(repo.nowWib),
      );
      expect(upcoming, isNotEmpty);
      expect(
        upcoming.every((a) => a.shiftConfig.code != ShiftCode.siang),
        isTrue,
      );
      expect(
        upcoming
            .where((a) => a.shiftConfig.code == ShiftCode.pagi)
            .every((a) => a.shiftConfig.startHour == 7),
        isTrue,
      );
    });

    test('jadwal cukup menunggu satpam, tidak menunggu titik patroli', () {
      final repo = _newComplex();
      expect(repo.hasGuardSchedule, isFalse);
      expect(repo.scheduleBlocker, isNotNull);
      repo.addGuardQuick(fullName: 'Pak Andi');
      expect(repo.scheduleBlocker, isNull);
      expect(repo.hasGuardSchedule, isTrue);
    });
  });

  test('tombol Lanjutkan persiapan tampil selama langkahnya belum selesai', () {
    final repo = _newComplex();
    expect(ComplexReadinessCard.showSetupButton(repo), isTrue);
    final pilot = KomplekRepository.createPilotDemo();
    expect(ComplexReadinessCard.showSetupButton(pilot), isFalse);
  });

  testWidgets('beranda warga menyembunyikan info satpam sebelum ada jadwal', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _newComplex();
    final nav = AppNavigationController();
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('current_guard_portrait')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey<String>('quick_rating')), findsNothing);

    repo.addGuardQuick(fullName: 'Pak Andi');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('current_guard_portrait')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('quick_rating')), findsOneWidget);
  });

  testWidgets('link undangan: landing menawarkan Terima atau Tolak', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _newComplex();
    final session = AppSession(repo)..pendingInviteCode = 'ABCD2345';
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        home: AppSessionScope(
          session: session,
          child: LoginView(
            repository: repo,
            nav: AppNavigationController(initialRoute: AppRoute.login),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('login_invite_card')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('login_invite_decline_btn')),
    );
    await tester.pumpAndSettle();
    expect(session.pendingInviteCode, isNull);
    expect(
      find.byKey(const ValueKey<String>('login_invite_card')),
      findsNothing,
    );
  });

  testWidgets('undangan warga: terima lanjut ke daftar rumah, tolak keluar', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _newComplex();
    final session = AppSession(repo);
    final nav = AppNavigationController(initialRoute: AppRoute.joinInvite);
    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          home: AppSessionScope(
            session: session,
            child: JoinWithCodeView(
              key: UniqueKey(),
              repository: repo,
              nav: nav,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('join_code_field')),
        repo.joinLink,
      );
      await tester.tap(find.byKey(const ValueKey<String>('join_next_btn')));
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.textContaining('Griya Asri'), findsWidgets);
    await tester.tap(
      find.byKey(const ValueKey<String>('join_warga_accept_btn')),
    );
    await tester.pumpAndSettle();
    expect(nav.currentRoute, AppRoute.wargaDaftar);

    nav.go(AppRoute.joinInvite);
    await open();
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('join_decline_btn')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('join_decline_btn')));
    await tester.pumpAndSettle();
    expect(nav.currentRoute, AppRoute.startChoice);
  });
}

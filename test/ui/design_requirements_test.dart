import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart' show clampAppTextScaler;
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/language_picker.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_picker.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_guards_patrol_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_management_pages.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  tearDown(() async {
    AppThemeController.instance.debugSet(AppThemeVariant.kawung);
    await AppLocaleController.instance.select(AppLanguage.id);
  });

  test('semua AlertDialog di lib/ memakai AppDialogTitle (ikon X)', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));

    final violations = <String>[];
    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final trimmed = line.trimLeft();
        if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
        if (line.contains('AlertDialog(')) {
          final windowEnd = (i + 15).clamp(0, lines.length);
          final snippet = lines.sublist(i, windowEnd).join('\n');
          if (!snippet.contains('AppDialogTitle(') &&
              !snippet.contains('Icons.close')) {
            violations.add('${file.path}:${i + 1}');
          }
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason:
          'AlertDialog tanpa AppDialogTitle / ikon close (X):\n${violations.join('\n')}',
    );
  });

  testWidgets('AppDialogTitle menampilkan ikon close (X) dan menutup dialog', (
    tester,
  ) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<bool>(
                  context: context,
                  builder: (_) => const AlertDialog(
                    title: AppDialogTitle(
                      title: 'Judul Dialog',
                      closeResult: false,
                    ),
                    content: Text('Isi dialog'),
                  ),
                );
              },
              child: const Text('Buka'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('dialog_close_btn')));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(find.text('Judul Dialog'), findsNothing);
  });

  testWidgets('LanguagePickerCard & ThemePickerCard memakai dropdown ringkas', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildTheme(),
        localizationsDelegates: appLocalizationsDelegates,
        home: const Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: <Widget>[
                LanguagePickerCard(),
                SizedBox(height: 12),
                ThemePickerCard(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('language_dropdown')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('theme_dropdown')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey<String>('language_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('language_option_en')).last,
    );
    await tester.pumpAndSettle();
    expect(AppLocaleController.instance.language, AppLanguage.en);

    await tester.tap(find.byKey(const ValueKey<String>('theme_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('theme_option_buku_kas')).last,
    );
    await tester.pumpAndSettle();
    expect(AppThemeController.instance.variant, AppThemeVariant.bukuKas);
  });

  testWidgets('opening_amount_field memakai RupiahInputFormatter otomatis', (
    tester,
  ) async {
    final repo = KomplekRepository.createPilotDemo();
    final ketua = repo.demoAccounts.firstWhere((u) => u.canManageGuards);
    repo.switchDemoAccount(ketua, mode: AppMode.pengurus);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildTheme(),
        localizationsDelegates: appLocalizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showOpeningBalanceSheet(context, repo),
              child: const Text('Saldo awal'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Saldo awal'));
    await tester.pumpAndSettle();

    final field = find.byKey(const ValueKey<String>('opening_amount_field'));
    await tester.enterText(field, '2500000');
    await tester.pumpAndSettle();

    expect(find.text('2.500.000'), findsOneWidget);
  });

  testWidgets(
    'Tambah Satpam, QR HP Pos, dan Terbitkan Jadwal terpisah di halamannya masing-masing',
    (tester) async {
      final repo = KomplekRepository.createPilotDemo();
      final ketua = repo.demoAccounts.firstWhere((u) => u.canManageGuards);
      repo.switchDemoAccount(ketua, mode: AppMode.pengurus);
      final nav = AppNavigationController();
      addTearDown(nav.dispose);

      // 1. Tambah Satpam page: only add-guard controls.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          home: AdminAddGuardView(repository: repo, nav: nav),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('guard_quick_name_field')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('post_device_switch')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('generate_pos_qr_btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('schedule_publish_btn')),
        findsNothing,
      );

      // 2. Buat QR HP Pos page: only POS QR pairing controls.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          home: AdminPosQrView(repository: repo, nav: nav),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('post_device_switch')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('guard_quick_name_field')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('schedule_publish_btn')),
        findsNothing,
      );

      // 3. Terbitkan Jadwal page: only schedule publishing controls.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          home: AdminPublishScheduleView(repository: repo, nav: nav),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('schedule_publish_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('guard_quick_name_field')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('post_device_switch')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'AdminGuardsAndPatrolSection membuka halaman terpisah untuk jadwal, tambah satpam, dan QR HP Pos',
    (tester) async {
      final repo = KomplekRepository.createPilotDemo();
      final ketua = repo.demoAccounts.firstWhere((u) => u.canManageGuards);
      repo.switchDemoAccount(ketua, mode: AppMode.pengurus);
      final nav = AppNavigationController(
        initialRoute: AppRoute.pengurusDashboard,
      );
      addTearDown(nav.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminGuardsAndPatrolSection(repository: repo, nav: nav),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Jadwal sub-tab navigates to separate Terbitkan Jadwal page.
      await tester.tap(find.text('Jadwal'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('schedule_publish_btn')),
        findsNothing,
      );
      final openScheduleBtn = find.byKey(
        const ValueKey<String>('open_publish_schedule_page_btn'),
      );
      await tester.ensureVisible(openScheduleBtn);
      await tester.tap(openScheduleBtn);
      await tester.pumpAndSettle();
      expect(nav.currentRoute, AppRoute.pengurusTerbitkanJadwal);

      // Satpam & Slip gaji sub-tab navigates to Tambah Satpam and QR HP Pos pages.
      final guardTab = find.text('Satpam & Slip gaji');
      await tester.ensureVisible(guardTab);
      await tester.pumpAndSettle();
      await tester.tap(guardTab);
      await tester.pumpAndSettle();

      final addGuardBtn = find.byKey(
        const ValueKey<String>('admin_add_guard_btn'),
      );
      await tester.ensureVisible(addGuardBtn);
      await tester.pumpAndSettle();
      await tester.tap(addGuardBtn);
      await tester.pumpAndSettle();
      expect(nav.currentRoute, AppRoute.pengurusTambahSatpam);

      final posQrBtn = find.byKey(const ValueKey<String>('admin_pos_qr_btn'));
      await tester.ensureVisible(posQrBtn);
      await tester.pumpAndSettle();
      await tester.tap(posQrBtn);
      await tester.pumpAndSettle();
      expect(nav.currentRoute, AppRoute.pengurusQrHpPos);
    },
  );

  testWidgets(
    'showDatePicker di GuardScheduleCard tidak crash pada skala teks sistem kecil (0.85) maupun besar (2.0)',
    (tester) async {
      final repo = KomplekRepository.createPilotDemo();
      final ketua = repo.demoAccounts.firstWhere((u) => u.canManageGuards);
      repo.switchDemoAccount(ketua, mode: AppMode.pengurus);

      for (final rawScale in <double>[0.85, 1.0, 2.0]) {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('id'),
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.buildTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            builder: (context, child) {
              final mq = MediaQuery.of(context);
              return MediaQuery(
                data: mq.copyWith(
                  textScaler: clampAppTextScaler(TextScaler.linear(rawScale)),
                ),
                child: child ?? const SizedBox.shrink(),
              );
            },
            home: Scaffold(
              body: SingleChildScrollView(
                child: GuardScheduleCard(repository: repo),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final pickBtn = find.byKey(
          const ValueKey<String>('schedule_start_pick_btn'),
        );
        await tester.ensureVisible(pickBtn);
        await tester.tap(pickBtn);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(DatePickerDialog), findsOneWidget);

        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );
}

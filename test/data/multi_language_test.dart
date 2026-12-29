import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/main_demo.dart';
import 'package:jaga_komplek/ui/features/onboarding/intro_splash_view.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AppLocaleController.instance.debugSet(AppLanguage.id);
  });

  tearDown(() {
    AppLocaleController.instance.debugSet(AppLanguage.id);
  });

  group('AppLanguage & AppStrings (ID, EN, JV, SU, BEW)', () {
    test('supports 5 languages with distinct greetings and cycling', () {
      expect(AppLanguage.values, const <AppLanguage>[
        AppLanguage.id,
        AppLanguage.en,
        AppLanguage.jv,
        AppLanguage.su,
        AppLanguage.bew,
      ]);

      expect(AppLanguage.id.next, AppLanguage.en);
      expect(AppLanguage.en.next, AppLanguage.jv);
      expect(AppLanguage.jv.next, AppLanguage.su);
      expect(AppLanguage.su.next, AppLanguage.bew);
      expect(AppLanguage.bew.next, AppLanguage.id);

      expect(AppLanguage.fromCode('EN'), AppLanguage.en);
      expect(AppLanguage.fromCode(' jv '), AppLanguage.jv);
      expect(AppLanguage.fromCode('su'), AppLanguage.su);
      expect(AppLanguage.fromCode('bew'), AppLanguage.bew);
      expect(AppLanguage.fromCode('btw'), AppLanguage.bew);
      expect(AppLanguage.fromCode('betawi'), AppLanguage.bew);
      expect(AppLanguage.fromCode('unknown'), AppLanguage.id);
      expect(AppLanguage.fromCode(null), AppLanguage.id);

      final morningGreetings = <String>{
        for (final lang in AppLanguage.values)
          AppStrings.forLanguage(lang).greetingForHour(8),
      };
      expect(morningGreetings, const <String>{
        'Selamat pagi,',
        'Good morning,',
        'Sugeng enjang,',
        'Wilujeng enjing,',
        'Met pagi,',
      });

      final navHomeLabels = <String>{
        for (final lang in AppLanguage.values)
          AppStrings.forLanguage(lang).navHome,
      };
      expect(navHomeLabels, const <String>{
        'Beranda',
        'Home',
        'Ngarep',
        'Tepas',
        'Depan',
      });
    });

    test('every language provides complete non-empty core strings', () {
      for (final lang in AppLanguage.values) {
        final s = AppStrings.forLanguage(lang);
        expect(s.introSlide1Title, isNotEmpty);
        expect(s.introSlide2Title, isNotEmpty);
        expect(s.introSlide3Title, isNotEmpty);
        expect(s.introSlide1Highlights.length, 2);
        expect(s.introSlide2Highlights.length, 2);
        expect(s.introSlide3Highlights.length, 2);
        expect(s.loginTagline, isNotEmpty);
        expect(s.cashflowChartTitle, isNotEmpty);
        expect(s.cashInLabel, isNotEmpty);
        expect(s.cashOutLabel, isNotEmpty);
        expect(s.emergencyIdleLabel(2), isNotEmpty);
        expect(s.languageChangedToast(lang), isNotEmpty);
      }
    });

    test('AppLocaleController persists and restores selection', () async {
      final ctrl = AppLocaleController.instance;
      expect(ctrl.language, AppLanguage.id);

      await ctrl.select(AppLanguage.jv);
      expect(ctrl.language, AppLanguage.jv);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppLocaleController.prefsKey), 'jv');

      // Reset in-memory state back to ID, then verify restore() loads JV.
      ctrl.debugSet(AppLanguage.id);
      await ctrl.restore();
      expect(ctrl.language, AppLanguage.jv);

      await ctrl.cycleNext();
      expect(ctrl.language, AppLanguage.su);
    });
  });

  group('Multi-language live UI switching', () {
    testWidgets(
      'IntroSplashView switches live across ID, EN, JV, SU, BEW via chip bar',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(home: IntroSplashView(onFinished: () {})),
        );

        expect(find.text('Patroli Satpam Terpantau Real-Time'), findsOneWidget);
        expect(find.text('Lanjut'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('compact_language_chip_bar')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('lang_chip_en')));
        await tester.pumpAndSettle();
        expect(find.text('Real-Time Security Patrol Tracking'), findsOneWidget);
        expect(find.text('Next'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('compact_language_chip_bar')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('lang_chip_jv')));
        await tester.pumpAndSettle();
        expect(find.text('Patroli Satpam Kepantau Langsung'), findsOneWidget);
        expect(find.text('Terusake'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('compact_language_chip_bar')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('lang_chip_su')));
        await tester.pumpAndSettle();
        expect(find.text('Patroli Satpam Kapantau Langsung'), findsOneWidget);
        expect(find.text('Lajeng'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('compact_language_chip_bar')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('lang_chip_bew')));
        await tester.pumpAndSettle();
        expect(find.text('Patroli Satpam Ketauan Langsung'), findsOneWidget);
        expect(find.text('Lanjut nyok'), findsOneWidget);
      },
    );

    testWidgets(
      'WargaHomeView & bottom nav rebuild live via LanguagePickerRow in Profile',
      (tester) async {
        final repo = KomplekRepository.createPilotDemo();
        final nav = AppNavigationController();
        addTearDown(nav.dispose);

        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        expect(find.text('Beranda'), findsOneWidget);

        // Open Warga Profile -> LanguagePickerRow is right beside ThemePickerRow.
        nav.push(AppRoute.wargaProfil);
        await tester.pumpAndSettle();

        final langDropdown = find.byKey(
          const ValueKey<String>('language_dropdown'),
        );
        await tester.scrollUntilVisible(
          langDropdown,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(langDropdown);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('language_option_jv')).last,
        );
        await tester.pumpAndSettle();

        expect(AppLocaleController.instance.language, AppLanguage.jv);
        expect(find.text('Ngarep'), findsOneWidget);
        expect(find.text('Liyane'), findsOneWidget);

        // Switch to Sundanese and verify live update.
        await tester.scrollUntilVisible(
          langDropdown,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(langDropdown);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('language_option_su')).last,
        );
        await tester.pumpAndSettle();

        expect(AppLocaleController.instance.language, AppLanguage.su);
        expect(find.text('Tepas'), findsOneWidget);
        expect(find.text('Sejenna'), findsOneWidget);

        // Pop back to Warga Home and verify Sundanese greeting & CTA.
        nav.pop();
        await tester.pumpAndSettle();
        expect(find.textContaining('Wilujeng'), findsWidgets);
        expect(find.text('Bayar ayeuna'), findsOneWidget);
      },
    );

    testWidgets(
      'Demo App quick control bar cycles ID -> EN -> JV -> SU in 1 tap',
      (tester) async {
        await tester.pumpWidget(const JagaKomplekDemoApp(showIntro: false));
        await tester.pumpAndSettle();

        final langBtn = find.byKey(
          const ValueKey<String>('demo_cycle_language_btn'),
        );
        expect(langBtn, findsOneWidget);
        expect(find.text('ID'), findsOneWidget);

        await tester.tap(langBtn);
        await tester.pumpAndSettle();
        expect(AppLocaleController.instance.language, AppLanguage.en);
        expect(find.text('EN'), findsOneWidget);
        expect(find.text('Home'), findsOneWidget);

        await tester.tap(langBtn);
        await tester.pumpAndSettle();
        expect(AppLocaleController.instance.language, AppLanguage.jv);
        expect(find.text('JV'), findsOneWidget);
        expect(find.text('Ngarep'), findsOneWidget);

        await tester.tap(langBtn);
        await tester.pumpAndSettle();
        expect(AppLocaleController.instance.language, AppLanguage.su);
        expect(find.text('SU'), findsOneWidget);
        expect(find.text('Tepas'), findsOneWidget);

        await tester.tap(langBtn);
        await tester.pumpAndSettle();
        expect(AppLocaleController.instance.language, AppLanguage.bew);
        expect(find.text('BTW'), findsOneWidget);
        expect(find.text('Depan'), findsOneWidget);
      },
    );

    testWidgets(
      'Official AppLocalizations & RegionalMaterialLocalizationsDelegate render Material & DatePicker safely for jv, su, and bew',
      (tester) async {
        for (final lang in <AppLanguage>[
          AppLanguage.jv,
          AppLanguage.su,
          AppLanguage.bew,
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              locale: lang.locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              localeResolutionCallback: appLocaleResolutionCallback,
              home: Builder(
                builder: (context) {
                  return Scaffold(
                    appBar: AppBar(title: Text(context.l10n.billsHouseTitle)),
                    body: Column(
                      children: <Widget>[
                        const TextField(),
                        Expanded(
                          child: CalendarDatePicker(
                            initialDate: DateTime(2026, 4, 15),
                            firstDate: DateTime(2025),
                            lastDate: DateTime(2027, 12, 31),
                            onDateChanged: (_) {},
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(
            find.text(lookupAppLocalizations(lang.locale).billsHouseTitle),
            findsOneWidget,
          );
        }
      },
    );

    test(
      'appLocaleResolutionCallback maps legacy Android jw -> jv and safeIntlLocale guards jv/su',
      () {
        expect(AppLanguage.fromCode('jw'), AppLanguage.jv);
        expect(
          appLocaleResolutionCallback(
            const Locale('jw'),
            AppLocalizations.supportedLocales,
          ),
          const Locale('jv'),
        );
        expect(
          appLocaleResolutionCallback(
            const Locale('su', 'ID'),
            AppLocalizations.supportedLocales,
          ),
          const Locale('su'),
        );
        expect(
          appLocaleResolutionCallback(
            const Locale('btw'),
            AppLocalizations.supportedLocales,
          ),
          const Locale('bew'),
        );
        expect(
          appLocaleResolutionCallback(
            const Locale('fr'),
            AppLocalizations.supportedLocales,
          ),
          const Locale('id'),
        );
        expect(safeIntlLocale(const Locale('jv')), 'id');
        expect(safeIntlLocale(const Locale('su')), 'id');
        expect(safeIntlLocale(const Locale('bew')), 'id');
        expect(safeIntlLocale(const Locale('en')), 'en');
        expect(safeIntlLocale(const Locale('id')), 'id');
      },
    );

    testWidgets(
      'Newly localized Warga, Satpam & Onboarding screens render in EN, JV, SU',
      (tester) async {
        final repo = KomplekRepository.createPilotDemo();
        final nav = AppNavigationController();
        addTearDown(nav.dispose);

        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        // Switch to English and check BillsCalendarView & SatpamHomeView & CreateComplexView.
        AppLocaleController.instance.debugSet(AppLanguage.en);
        await tester.pumpAndSettle();

        nav.push(AppRoute.wargaTagihan);
        await tester.pumpAndSettle();
        expect(find.text('House bills'), findsOneWidget);
        expect(find.byTooltip('History'), findsOneWidget);

        repo.switchDemoAccount(
          repo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
        );
        nav.go(AppRoute.satpamHome);
        await tester.pumpAndSettle();
        expect(find.text('Guard Post'), findsOneWidget);
        expect(find.text('Monthly payslip'), findsOneWidget);

        nav.go(AppRoute.createComplex);
        await tester.pumpAndSettle();
        expect(find.text('Create new complex'), findsOneWidget);

        // Switch to Javanese on CreateComplexView & SatpamHomeView.
        AppLocaleController.instance.debugSet(AppLanguage.jv);
        await tester.pumpAndSettle();
        expect(find.text('Gawe komplek anyar'), findsOneWidget);

        nav.go(AppRoute.satpamHome);
        await tester.pumpAndSettle();
        expect(find.text('Pos Satpam'), findsOneWidget);
        expect(find.text('Slip gaji saben wulan'), findsOneWidget);

        // Switch to Sundanese on SatpamHomeView & BillsCalendarView.
        AppLocaleController.instance.debugSet(AppLanguage.su);
        await tester.pumpAndSettle();
        expect(find.text('Slip gajih sasihan'), findsOneWidget);

        repo.switchDemoAccount(repo.demoAccounts.first);
        nav.go(AppRoute.wargaTagihan);
        await tester.pumpAndSettle();
        expect(find.text('Tagihan bumi'), findsOneWidget);
        expect(find.byTooltip('Riwayat'), findsOneWidget);
      },
    );

    testWidgets(
      'CreateComplexView form labels, hints, and validators switch live across ID, EN, JV, SU, BEW',
      (tester) async {
        final repo = KomplekRepository.createPilotDemo();
        final nav = AppNavigationController();
        addTearDown(nav.dispose);

        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        nav.go(AppRoute.createComplex);
        await tester.pumpAndSettle();

        // Trigger validation error on short complex name ("ab").
        final nameField = find.byKey(
          const ValueKey<String>('create_name_field'),
        );
        await tester.enterText(nameField, 'ab');
        await tester.pumpAndSettle();

        expect(find.text('Nama komplek'), findsOneWidget);
        expect(find.text('Nama Anda'), findsOneWidget);
        expect(find.text('Nama komplek minimal 3 huruf.'), findsOneWidget);

        // Switch to English & re-trigger field validation
        AppLocaleController.instance.debugSet(AppLanguage.en);
        await tester.pumpAndSettle();
        await tester.enterText(nameField, 'a');
        await tester.pumpAndSettle();
        expect(find.text('Complex name'), findsOneWidget);
        expect(find.text('Your name'), findsOneWidget);
        expect(
          find.text('Complex name must be at least 3 letters.'),
          findsOneWidget,
        );

        // Switch to Javanese & re-trigger field validation
        AppLocaleController.instance.debugSet(AppLanguage.jv);
        await tester.pumpAndSettle();
        await tester.enterText(nameField, 'ab');
        await tester.pumpAndSettle();
        expect(find.text('Jeneng komplek'), findsOneWidget);
        expect(find.text('Jeneng Panjenengan'), findsOneWidget);
        expect(find.text('Jeneng komplek minimal 3 huruf.'), findsOneWidget);

        // Switch to Sundanese & re-trigger field validation
        AppLocaleController.instance.debugSet(AppLanguage.su);
        await tester.pumpAndSettle();
        await tester.enterText(nameField, 'a');
        await tester.pumpAndSettle();
        expect(find.text('Nami komplek'), findsOneWidget);
        expect(find.text('Nami Anjeun'), findsOneWidget);
        expect(find.text('Nami komplek minimal 3 huruf.'), findsOneWidget);

        // Switch to Betawi Jakarte & re-trigger field validation
        AppLocaleController.instance.debugSet(AppLanguage.bew);
        await tester.pumpAndSettle();
        await tester.enterText(nameField, 'ab');
        await tester.pumpAndSettle();
        expect(find.text('Name komplek'), findsOneWidget);
        expect(find.text('Name ente'), findsOneWidget);
        expect(find.text('Name komplek paling kagak 3 huruf.'), findsOneWidget);
      },
    );
  });

  group('Localization audit & AppInputValidators parity', () {
    test(
      'AppInputValidators returns distinct localized messages for id/en/jv/su/bew',
      () {
        final phoneErrors = <String>{};
        final plateErrors = <String>{};
        final pinErrors = <String>{};
        final nameErrors = <String>{};
        final amountErrors = <String>{};

        for (final lang in AppLanguage.values) {
          AppLocaleController.instance.debugSet(lang);
          final phoneErr = AppInputValidators.validateIndonesianPhone('123');
          final plateErr = AppInputValidators.validateLicensePlate(
            'INVALID!!!',
          );
          final pinErr = AppInputValidators.validatePin('12');
          final nameErr = AppInputValidators.validateFullName('12345');
          final amountErr = AppInputValidators.validateRupiahAmount('0');

          expect(phoneErr, isNotNull);
          expect(plateErr, isNotNull);
          expect(pinErr, isNotNull);
          expect(nameErr, isNotNull);
          expect(amountErr, isNotNull);

          phoneErrors.add(phoneErr!);
          plateErrors.add(plateErr!);
          pinErrors.add(pinErr!);
          nameErrors.add(nameErr!);
          amountErrors.add(amountErr!);
        }

        expect(phoneErrors.length, 5);
        expect(plateErrors.length, 5);
        expect(pinErrors.length, 5);
        expect(nameErrors.length, 5);
        expect(amountErrors.length, 5);
      },
    );

    test(
      'ARB files (id, en, jv, su, bew) have 100% key and placeholder parity',
      () {
        final locales = <String>['id', 'en', 'jv', 'su', 'bew'];
        final maps = <String, Map<String, String>>{};
        for (final code in locales) {
          final file = File('lib/l10n/app_$code.arb');
          expect(file.existsSync(), isTrue, reason: 'Missing ${file.path}');
          final raw =
              jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
          final strings = <String, String>{};
          for (final entry in raw.entries) {
            if (entry.key.startsWith('@')) continue;
            expect(entry.value, isA<String>());
            final value = entry.value as String;
            expect(
              value.trim(),
              isNotEmpty,
              reason: '[$code] key "${entry.key}" is empty',
            );
            strings[entry.key] = value;
          }
          maps[code] = strings;
        }

        final template = maps['id']!;
        final placeholderRegex = RegExp(r'\{([a-zA-Z0-9_]+)\}');
        // ICU select: bandingkan variabel pemilih dan daftar pilihannya, bukan
        // teks tiap pilihan (teks satu kata seperti {Rumah} bukan placeholder).
        final selectRegex = RegExp(
          r'^\{([a-zA-Z0-9_]+), select, (.*)\}$',
          dotAll: true,
        );
        final selectCaseRegex = RegExp(r'([a-zA-Z0-9_]+)\{[^{}]*\}');
        Set<String> placeholdersOf(String message) {
          final select = selectRegex.firstMatch(message.trim());
          if (select != null) {
            return <String>{
              select.group(1)!,
              for (final m in selectCaseRegex.allMatches(select.group(2)!))
                'case:${m.group(1)}',
            };
          }
          return placeholderRegex
              .allMatches(message)
              .map((m) => m.group(1)!)
              .toSet();
        }

        for (final code in <String>['en', 'jv', 'su', 'bew']) {
          final target = maps[code]!;
          expect(
            target.keys.toSet(),
            equals(template.keys.toSet()),
            reason: '[$code] ARB keys differ from app_id.arb',
          );
          for (final key in template.keys) {
            final expectedPh = placeholdersOf(template[key]!);
            final actualPh = placeholdersOf(target[key]!);
            expect(
              actualPh,
              equals(expectedPh),
              reason: '[$code] placeholder mismatch on "$key"',
            );
          }
        }
      },
    );

    test(
      'lib/ui/ has zero hardcoded labelText, hintText, or title: const Text',
      () {
        final uiDir = Directory('lib/ui');
        expect(uiDir.existsSync(), isTrue);

        final labelHintRegex = RegExp(r'''\b(labelText|hintText)\s*:\s*['"]''');
        final constTitleRegex = RegExp(
          r'''\btitle\s*:\s*const\s+Text\s*\(\s*['"]''',
        );
        final violations = <String>[];

        final files = uiDir
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'));

        for (final file in files) {
          final lines = file.readAsLinesSync();
          for (var i = 0; i < lines.length; i++) {
            final line = lines[i];
            final trimmed = line.trimLeft();
            if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
            if (labelHintRegex.hasMatch(line)) {
              violations.add(
                '${file.path}:${i + 1} labelText/hintText: $trimmed',
              );
            }
            if (constTitleRegex.hasMatch(line)) {
              violations.add(
                '${file.path}:${i + 1} title const Text: $trimmed',
              );
            }
          }
        }

        expect(
          violations,
          isEmpty,
          reason:
              'Hardcoded UI labels/hints/titles found:\n${violations.join('\n')}',
        );
      },
    );
  });
}

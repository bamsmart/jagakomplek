import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/warga/info_rating_profile_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  testWidgets(
    'HouseProfileView menampilkan header tunggal ringkas, ikon jenis kendaraan, '
    'dan dialog tambah kendaraan dengan jenis & merek/model',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = KomplekRepository.createPilotDemo();
      final committeeUser = repo.demoAccounts.firstWhere(
        (u) => u.houseIds.contains('house_A12'),
      );
      repo.switchDemoAccount(committeeUser, mode: AppMode.warga);
      final nav = AppNavigationController(initialRoute: AppRoute.wargaProfil);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('id'),
          home: ListenableBuilder(
            listenable: repo,
            builder: (context, _) =>
                HouseProfileView(repository: repo, nav: nav),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Unified header card without redundant stacked MyHouseCard.
      expect(
        find.byKey(const ValueKey<String>('profile_header_card')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('my_house_card')), findsNothing);
      expect(find.text('Rumah A-12'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('my_profile_edit_btn')),
        findsOneWidget,
      );
      expect(find.text('Ubah'), findsOneWidget);
      expect(find.textContaining('Dihuni · Gang Melati'), findsOneWidget);
      expect(find.text('Kendaraan terdaftar (2)'), findsOneWidget);
      expect(find.text('B4128XYZ · Avanza'), findsOneWidget);
      expect(find.text('B6092JKT · Beat'), findsOneWidget);
      expect(find.byIcon(Icons.directions_car_outlined), findsOneWidget);
      expect(find.byIcon(Icons.two_wheeler_outlined), findsOneWidget);

      // Tap "+ Tambah" to open vehicle dialog with jenis kendaraan + merek/model.
      await tester.tap(find.byKey(const ValueKey<String>('add_vehicle_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Jenis kendaraan'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('vehicle_type_mobil_chip')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('vehicle_type_motor_chip')),
        findsOneWidget,
      );

      // Select Motor, enter plate and merek/model, save.
      await tester.tap(
        find.byKey(const ValueKey<String>('vehicle_type_motor_chip')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('vehicle_plate_field')),
        'B 9988 ZZZ',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('vehicle_model_field')),
        'Vario 160',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('vehicle_save_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Kendaraan terdaftar (3)'), findsOneWidget);
      expect(find.text('B9988ZZZ · Vario 160'), findsOneWidget);
      final added = repo.vehicles.firstWhere(
        (v) => v.plateNormalized == 'B9988ZZZ',
      );
      expect(added.vehicleType, 'Motor');
      expect(added.label, 'Vario 160');

      // Tap chip to remove vehicle.
      await tester.tap(
        find.byKey(const ValueKey<String>('vehicle_chip_B9988ZZZ')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('vehicle_remove_confirm_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kendaraan terdaftar (2)'), findsOneWidget);
      expect(find.text('B9988ZZZ · Vario 160'), findsNothing);
    },
  );

  testWidgets('kode unik berada paling kanan di kartu rumah, juga di HP kecil '
      'dengan huruf besar', (tester) async {
    // The header band looks at the screen size, so size the view itself.
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (width, textScale) in <(double, double)>[
      (390, 1),
      (320, 1.3),
      (360, 2),
      (1000, 1),
    ]) {
      tester.view.physicalSize = Size(width, 900);
      final repo = KomplekRepository.createPilotDemo();
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere((u) => u.houseIds.contains('house_A12')),
        mode: AppMode.warga,
      );
      final nav = AppNavigationController(initialRoute: AppRoute.wargaProfil);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('id'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: HouseProfileView(repository: repo, nav: nav),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$width x$textScale');

      final code = find.byKey(const ValueKey<String>('profile_unique_code'));
      expect(
        find.descendant(
          of: code,
          matching: find.text(repo.currentHouse.uniqueCodeFormatted),
        ),
        findsOneWidget,
      );
      final card = tester.getRect(
        find.byKey(const ValueKey<String>('profile_header_card')),
      );
      final codeRect = tester.getRect(code);
      final title = tester.getRect(find.text('Rumah A-12'));
      // On a phone it stands on the header, flush with the page margin; on a
      // tablet on the 18 px inset of the card. Nothing is to the right of it.
      final onHeader = width < AppSpacing.tabletBreakpoint;
      expect(card.right - codeRect.right, closeTo(onHeader ? 0 : 18, 2));
      expect(codeRect.bottom < card.top, onHeader);
      expect(codeRect.left, greaterThan(title.right));
    }
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(
    () => AppThemeController.instance.debugSet(AppThemeVariant.fallback),
  );

  test('Kawung is the default theme and unknown ids fall back to it', () {
    expect(AppThemeController.instance.variant, AppThemeVariant.hijau);
    expect(AppThemeVariant.fromId('tidak-ada'), AppThemeVariant.hijau);
    expect(AppThemeVariant.fromId('buku_kas'), AppThemeVariant.bukuKas);
  });

  test('tokens follow the selected theme', () {
    final c = AppThemeController.instance;
    c.debugSet(AppThemeVariant.kawung);
    expect(AppColors.primary, AppPalette.kawung.primary);
    expect(AppTheme.fontFamily, 'Geist');

    c.debugSet(AppThemeVariant.bukuKas);
    expect(AppColors.primary, AppPalette.bukuKas.primary);
    expect(AppTypography.displayFont, 'Newsreader');
    expect(AppSpacing.r(18), lessThan(18));

    c.debugSet(AppThemeVariant.papanPos);
    expect(AppColors.accent, AppPalette.papanPos.accent);
    expect(AppTypography.displayFont, 'Barlow Condensed');
  });

  testWidgets('picking a theme applies it and saves it on the device', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildTheme(),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: <Widget>[
                ThemePickerCard(),
                StatusPill(label: 'Lunas', tone: SemanticTone.success),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey<String>('theme_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('theme_option_papan_pos')).last,
    );
    await tester.pumpAndSettle();
    expect(AppThemeController.instance.variant, AppThemeVariant.papanPos);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('app_theme_variant'), 'papan_pos');

    // A fresh restore reads the saved value back.
    AppThemeController.instance.debugSet(AppThemeVariant.kawung);
    await AppThemeController.instance.restore();
    expect(AppThemeController.instance.variant, AppThemeVariant.papanPos);
  });
}

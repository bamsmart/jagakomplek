import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_palettes.dart';
import 'package:jaga_komplek/core/theme/app_theme_controller.dart';

/// P2.3: kontras teks memenuhi WCAG AA (4,5:1) di ketiga tema, termasuk
/// panel gelap layar satpam yang dibaca saat jaga malam (target 7:1 untuk
/// teks utama di atas panel gelap).
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  const white = Color(0xFFFFFFFF);

  for (final variant in AppThemeVariant.values) {
    final p = AppThemeController.paletteOf(variant);

    group('kontras tema ${variant.id}', () {
      test('panel gelap satpam (malam)', () {
        for (final bg in <Color>[
          p.darkInk,
          p.darkInkElevated,
          p.darkSurfaceSecondary,
        ]) {
          expect(_contrast(white, bg), greaterThanOrEqualTo(7));
          expect(_contrast(p.textOnDarkMuted, bg), greaterThanOrEqualTo(4.5));
          expect(_contrast(p.accent, bg), greaterThanOrEqualTo(4.5));
          expect(_contrast(p.amountOnDark, bg), greaterThanOrEqualTo(4.5));
          // Titik status (bukan teks): cukup 3:1.
          expect(_contrast(p.onlineDot, bg), greaterThanOrEqualTo(3));
        }
        expect(
          _contrast(p.textOnDarkMuted, p.darkInk),
          greaterThanOrEqualTo(7),
        );
      });

      test('teks di permukaan terang', () {
        for (final bg in <Color>[p.background, p.surface, p.surfaceSubtle]) {
          for (final fg in <Color>[
            p.textPrimary,
            p.textSecondary,
            p.textMuted,
            p.primary,
          ]) {
            expect(_contrast(fg, bg), greaterThanOrEqualTo(4.5));
          }
        }
      });

      test('label status di latar berwarna', () {
        expect(
          _contrast(p.warningText, p.warningBg),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrast(p.successText, p.successBg),
          greaterThanOrEqualTo(4.5),
        );
        expect(_contrast(p.dangerText, p.dangerBg), greaterThanOrEqualTo(4.5));
        expect(
          _contrast(p.dangerText, p.dangerSurface),
          greaterThanOrEqualTo(4.5),
        );
        expect(_contrast(white, p.dangerCard), greaterThanOrEqualTo(4.5));
        expect(
          _contrast(p.dangerOnCardMuted, p.dangerCard),
          greaterThanOrEqualTo(4.5),
        );
      });
    });
  }
}

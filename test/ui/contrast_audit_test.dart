import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Walks every rendered text and icon on the main screens, in every theme,
/// and checks its color against the background it is actually painted on
/// (WCAG 2.x: 4.5:1 for body text, 3:1 for large/bold text and icons).
///
/// This guards against "ink on ink" mistakes when a token means different
/// things in different themes (e.g. a dark card in Buku Kas).
void main() {
  const wargaRoutes = <AppRoute>[
    AppRoute.wargaHome,
    AppRoute.wargaTagihan,
    AppRoute.wargaBayar,
    AppRoute.wargaUploadBukti,
    AppRoute.wargaRiwayatBayar,
    AppRoute.wargaKas,
    AppRoute.wargaLaporan,
    AppRoute.wargaStatusRumah,
    AppRoute.wargaLapor,
    AppRoute.wargaKeluhan,
    AppRoute.wargaDarurat,
    AppRoute.wargaInfo,
    AppRoute.wargaPengumuman,
    AppRoute.wargaRating,
    AppRoute.wargaKeaktifan,
    AppRoute.wargaProfil,
    AppRoute.wargaSaran,
    AppRoute.wargaPasang,
    AppRoute.wargaKomunitas,
    AppRoute.wargaNotifikasi,
    AppRoute.wargaSewa,
    AppRoute.wargaDaftar,
    AppRoute.wargaMenunggu,
    AppRoute.login,
  ];
  const satpamRoutes = <AppRoute>[
    AppRoute.satpamHome,
    AppRoute.satpamRiwayatPatroli,
    AppRoute.satpamRumahTitipan,
    AppRoute.satpamTugasKeluhan,
    AppRoute.satpamDarurat,
    AppRoute.satpamJadwal,
    AppRoute.satpamAktivitas,
    AppRoute.satpamIzin,
    AppRoute.satpamPoin,
    AppRoute.satpamSlip,
    AppRoute.satpamKasbon,
    AppRoute.satpamAturan,
    AppRoute.satpamPos,
    AppRoute.satpamMasukShift,
  ];
  const adminSections = <String>[
    'Perlu tindakan',
    'Rumah & warga',
    'Iuran & mutasi',
    'Jadwal & patroli',
    'Keuangan & laporan',
    'Keluhan & pengumuman',
    'Pengurus & pengaturan',
    'Sistem & setup',
  ];

  tearDown(
    () => AppThemeController.instance.debugSet(AppThemeVariant.fallback),
  );

  for (final variant in AppThemeVariant.values) {
    testWidgets('text & icon contrast holds in ${variant.label}', (
      tester,
    ) async {
      AppThemeController.instance.debugSet(variant);
      _checked = 0;
      final failures = <String>{};
      // Layout overflows with the square test font are not what this test is
      // about (the regular widget tests cover layout); keep other errors.
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed')) return;
        previousOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = previousOnError);

      Future<void> audit(String where) async {
        await tester.pumpAndSettle();
        failures.addAll(_auditContrast(tester, where));
      }

      for (final size in <Size>[const Size(390, 844), const Size(1280, 860)]) {
        // The view, not only the surface: the header band asks MediaQuery.
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);

        // Warga & pengurus (demo account Budi is both).
        final repo = KomplekRepository.createPilotDemo();
        final nav = AppNavigationController();
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();
        if (size.width < 600) {
          for (final route in wargaRoutes) {
            nav.go(route);
            await audit(route.path);
          }
        }
        nav.go(AppRoute.pengurusDashboard);
        await audit('/pengurus');
        for (final section in adminSections) {
          nav.selectAdminSection(section);
          await audit('/pengurus · $section');
        }

        if (size.width < 600) {
          // Satpam screens need a guard on shift.
          final guardRepo = KomplekRepository.createPilotDemo();
          guardRepo.switchDemoAccount(
            guardRepo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
          );
          final guardNav = AppNavigationController(
            initialRoute: AppRoute.satpamHome,
          );
          await tester.pumpWidget(
            JagaKomplekApp(
              key: UniqueKey(),
              repository: guardRepo,
              navController: guardNav,
            ),
          );
          await tester.pumpAndSettle();
          for (final route in satpamRoutes) {
            guardNav.go(route);
            await audit(route.path);
          }
        }
      }
      final dump = Platform.environment['CONTRAST_DUMP'];
      if (dump != null) {
        File('$dump/${variant.id}.txt').writeAsStringSync(failures.join('\n'));
      }

      // Guard against a vacuous pass if screens stop rendering.
      expect(_checked, greaterThan(1000));
      expect(
        failures,
        isEmpty,
        reason:
            'Low-contrast text in ${variant.label}:\n${failures.join('\n')}',
      );
    });
  }
}

int _checked = 0;

Iterable<String> _auditContrast(WidgetTester tester, String where) sync* {
  for (final element in find.byType(RichText).evaluate()) {
    final widget = element.widget as RichText;
    final span = widget.text;
    final text = span.toPlainText().trim();
    if (text.isEmpty) continue;
    final style = _firstStyle(span);
    final fg = style?.color;
    if (fg == null || fg.a < 0.5) continue; // disabled / decorative

    final bg = _backgroundOf(element);
    if (bg == null) continue;
    _checked++;
    final fgOnBg = Color.alphaBlend(fg, bg);
    final ratio = _contrast(fgOnBg, bg);

    final isIcon =
        (style?.fontFamily ?? '').contains('MaterialIcons') ||
        (style?.fontFamily ?? '').contains('Cupertino');
    final size = style?.fontSize ?? 14;
    final bold = (style?.fontWeight ?? FontWeight.w400).value >= 700;
    final large = size >= 18 || (size >= 14 && bold);
    final min = (isIcon || large) ? 3.0 : 4.5;
    if (ratio + 0.05 < min) {
      final label = isIcon
          ? 'icon'
          : '"${text.length > 40 ? '${text.substring(0, 40)}…' : text}"';
      yield '$where · $label · fg ${_hex(fgOnBg)} on ${_hex(bg)} = '
          '${ratio.toStringAsFixed(2)} (need $min)';
    }
  }
}

TextStyle? _firstStyle(InlineSpan span) {
  TextStyle? found;
  span.visitChildren((child) {
    if (child is TextSpan &&
        (child.text?.trim().isNotEmpty ?? false) &&
        child.style?.color != null) {
      found = child.style;
      return false;
    }
    return true;
  });
  return found ?? span.style;
}

/// The opaque color the element is painted on, compositing translucent
/// layers on the way up.
Color? _backgroundOf(Element element) {
  // Text inside a selected chip sits on the chip's selected fill.
  Color? chipFill;
  element.visitAncestorElements((ancestor) {
    final w = ancestor.widget;
    if (w is RawChip) {
      if (w.selected) {
        chipFill = w.selectedColor ?? ChipTheme.of(ancestor).selectedColor;
      }
      return false;
    }
    return true;
  });
  if (chipFill != null) return chipFill!.withValues(alpha: 1);
  final layers = <Color>[];
  element.visitAncestorElements((ancestor) {
    final w = ancestor.widget;
    Color? c;
    if (w is ColoredBox) {
      c = w.color;
    } else if (w is DecoratedBox &&
        w.position == DecorationPosition.background) {
      final d = w.decoration;
      if (d is BoxDecoration) {
        c = d.color ?? d.gradient?.colors.first;
      } else if (d is ShapeDecoration) {
        c = d.color ?? d.gradient?.colors.first;
      }
    } else if (w is ChipAttributes &&
        (w as ChipAttributes).backgroundColor != null) {
      c = (w as ChipAttributes).backgroundColor;
    } else if (w is NavigationDestination) {
      // The selected destination sits on the indicator pill, a sibling of
      // the icon rather than an ancestor.
      final theme = NavigationBarTheme.of(ancestor);
      final fg = _firstStyle((element.widget as RichText).text)?.color;
      final selectedIcon = w.selectedIcon;
      final isSelectedIcon =
          selectedIcon is Icon &&
          fg != null &&
          fg ==
              (selectedIcon.color ??
                  theme.iconTheme?.resolve(<WidgetState>{
                    WidgetState.selected,
                  })?.color);
      if (theme.indicatorColor != null && isSelectedIcon) {
        c = theme.indicatorColor;
      }
    } else if (w is HeaderBandOverlap && HeaderBand.isActive(ancestor)) {
      // The band is a sibling behind the header; cards on it are opaque.
      c = AppColors.panel;
    } else if (w is Material && w.type != MaterialType.transparency) {
      c = w.color ?? AppColors.background;
    }
    if (c != null && c.a > 0) {
      layers.add(c);
      if (c.a >= 0.999) return false;
    }
    return true;
  });
  if (layers.isEmpty) return null;
  var out = layers.last.withValues(alpha: 1);
  for (final c in layers.reversed.skip(1)) {
    out = Color.alphaBlend(c, out);
  }
  return out;
}

double _lum(Color c) {
  double ch(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double _contrast(Color a, Color b) {
  final la = _lum(a), lb = _lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

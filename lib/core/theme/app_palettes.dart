import 'package:flutter/material.dart';

/// The three visual directions a household can pick in Pengaturan.
///
/// * [kawung]  — C · Kawung (default): batik dyes nila, soga & kunyit on mori.
/// * [bukuKas] — A · Buku Kas RT: paper, ink rules, serif numbers, stamps.
/// * [papanPos] — B · Papan Pos: road-sign black & yellow, condensed type.
enum AppThemeVariant {
  kawung(
    id: 'kawung',
    label: 'Kawung',
    tagline: 'Hangat dan tenang: nila, soga dan kunyit di atas kain mori.',
  ),
  bukuKas(
    id: 'buku_kas',
    label: 'Buku Kas',
    tagline: 'Rapi seperti buku kas bendahara: kertas, tinta, stempel.',
  ),
  papanPos(
    id: 'papan_pos',
    label: 'Papan Pos',
    tagline: 'Tegas seperti rambu jalan, mudah dibaca di bawah terik.',
  );

  const AppThemeVariant({
    required this.id,
    required this.label,
    required this.tagline,
  });

  final String id;
  final String label;
  final String tagline;

  static AppThemeVariant fromId(String? id) {
    for (final v in AppThemeVariant.values) {
      if (v.id == id) return v;
    }
    return AppThemeVariant.kawung;
  }
}

/// How small status labels are drawn in a variant.
enum PillStyle {
  /// Soft tinted capsule (Kawung).
  soft,

  /// Outlined, slightly rotated rubber stamp (Buku Kas).
  stamp,

  /// Solid block with white condensed caps (Papan Pos).
  solid,
}

/// Every semantic color token used by the app, per variant.
@immutable
class AppPalette {
  const AppPalette({
    required this.background,
    required this.surface,
    required this.surfaceSubtle,
    required this.primary,
    required this.primaryDeep,
    required this.primarySoft,
    required this.primaryTint,
    required this.onPrimary,
    required this.darkInk,
    required this.darkInkElevated,
    required this.darkSurfaceSecondary,
    required this.darkBorder,
    required this.textSecondary,
    required this.textMuted,
    required this.textOnDarkMuted,
    required this.border,
    required this.inputBorder,
    required this.accent,
    required this.accentInk,
    required this.successBg,
    required this.successBorder,
    required this.successText,
    required this.onlineDot,
    required this.warningBg,
    required this.warningBorder,
    required this.warningText,
    required this.dangerCard,
    required this.dangerCardDeep,
    required this.dangerBg,
    required this.dangerSurface,
    required this.dangerBorderSoft,
    required this.dangerBorder,
    required this.dangerText,
    required this.dangerOnCardMuted,
    required this.dangerPillBg,
    required this.dangerPillText,
    required this.heroUnpaid,
    required this.heroPaid,
    required this.heroPending,
    required this.heroAmount,
    required this.heroMuted,
    required this.motif,
    required this.heroOn,
    required this.heroBorder,
    required this.heroCta,
    required this.heroCtaInk,
    required this.amountOnDark,
    required this.rating,
    required this.tertiary,
    required this.tertiarySoft,
    required this.iconPlate,
    required this.iconPlateInk,
    required this.textPrimary,
  });

  final Color background;
  final Color surface;
  final Color surfaceSubtle;
  final Color primary;
  final Color primaryDeep;
  final Color primarySoft;
  final Color primaryTint;
  final Color onPrimary;
  final Color darkInk;
  final Color darkInkElevated;
  final Color darkSurfaceSecondary;
  final Color darkBorder;
  final Color textSecondary;
  final Color textMuted;
  final Color textOnDarkMuted;
  final Color border;
  final Color inputBorder;
  final Color accent;
  final Color accentInk;
  final Color successBg;
  final Color successBorder;
  final Color successText;
  final Color onlineDot;
  final Color warningBg;
  final Color warningBorder;
  final Color warningText;
  final Color dangerCard;
  final Color dangerCardDeep;
  final Color dangerBg;
  final Color dangerSurface;
  final Color dangerBorderSoft;
  final Color dangerBorder;
  final Color dangerText;
  final Color dangerOnCardMuted;
  final Color dangerPillBg;
  final Color dangerPillText;

  /// Flat hero-card fills for the dues card (no gradients).
  final Color heroUnpaid;
  final Color heroPaid;
  final Color heroPending;

  /// Big amount color on hero cards.
  final Color heroAmount;

  /// Secondary text on hero cards.
  final Color heroMuted;

  /// Decorative motif ink (kawung petals, hazard stripe, ledger rule).
  final Color motif;

  /// Primary text / icons on hero cards.
  final Color heroOn;

  /// Hero card outline (transparent when the fill carries the edge).
  final Color heroBorder;

  /// Call-to-action button on hero cards.
  final Color heroCta;
  final Color heroCtaInk;

  /// Money amounts on dark (ink) panels, e.g. the transfer amount card.
  final Color amountOnDark;

  /// Filled rating stars on light surfaces (>= 3:1).
  final Color rating;

  /// House-number chip (soga brown on cream in Kawung).
  final Color tertiary;
  final Color tertiarySoft;

  /// Neutral square behind menu / quick-action icons.
  final Color iconPlate;
  final Color iconPlateInk;

  /// Body text and headings on light surfaces. Kept separate from
  /// [darkInk], which fills dark hero panels.
  final Color textPrimary;

  /// Melati Asri design system: nila #021141, soga #5C3D2E, kunyit #D9A144
  /// on a warm mori surface #FCF9F2, charcoal #1C1C18 text.
  static const AppPalette kawung = AppPalette(
    background: Color(0xFFFCF9F2),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFF1EEE7),
    primary: Color(0xFF021141),
    primaryDeep: Color(0xFF020A2B),
    primarySoft: Color(0xFFE0E6FF),
    primaryTint: Color(0xFFC6CADC),
    onPrimary: Color(0xFFFFFFFF),
    darkInk: Color(0xFF1A2756),
    darkInkElevated: Color(0xFF2A3462),
    darkSurfaceSecondary: Color(0xFF2E3866),
    darkBorder: Color(0xFF424C7B),
    textSecondary: Color(0xFF45464F),
    textMuted: Color(0xFF6A6A72),
    textOnDarkMuted: Color(0xFFC6CADC),
    border: Color(0xFFDDDAD2),
    inputBorder: Color(0xFFC6C5D0),
    accent: Color(0xFFD9A144),
    accentInk: Color(0xFF281800),
    successBg: Color(0xFFE3F5EB),
    successBorder: Color(0xFF1E7B4C),
    successText: Color(0xFF0F4D2D),
    onlineDot: Color(0xFF6DCB8C),
    warningBg: Color(0xFFFFF0D6),
    warningBorder: Color(0xFF8C5D00),
    warningText: Color(0xFF6B4700),
    dangerCard: Color(0xFFBA1A1A),
    dangerCardDeep: Color(0xFF93000A),
    dangerBg: Color(0xFFFFDAD6),
    dangerSurface: Color(0xFFFCEDEB),
    dangerBorderSoft: Color(0xFFEDB3AC),
    dangerBorder: Color(0xFFBA1A1A),
    dangerText: Color(0xFF93000A),
    dangerOnCardMuted: Color(0xFFF7D6D2),
    dangerPillBg: Color(0xFFFFDAD6),
    dangerPillText: Color(0xFF93000A),
    heroUnpaid: Color(0xFF1A2756),
    heroPaid: Color(0xFF175E3A),
    heroPending: Color(0xFF6E4F14),
    heroAmount: Color(0xFFFFFFFF),
    heroMuted: Color(0xFFE0E6FF),
    motif: Color(0xFFFFFFFF),
    heroOn: Color(0xFFFFFFFF),
    heroBorder: Color(0x00000000),
    heroCta: Color(0xFFD9A144),
    heroCtaInk: Color(0xFF281800),
    amountOnDark: Color(0xFFD9A144),
    rating: Color(0xFF8F6514),
    tertiary: Color(0xFF5C3D2E),
    tertiarySoft: Color(0xFFF7E6DA),
    iconPlate: Color(0xFFF1EEE7),
    iconPlateInk: Color(0xFF021141),
    textPrimary: Color(0xFF1C1C18),
  );

  static const AppPalette bukuKas = AppPalette(
    background: Color(0xFFF3EFE6),
    surface: Color(0xFFFFFDF8),
    surfaceSubtle: Color(0xFFEAE4D6),
    primary: Color(0xFF1C1B17),
    primaryDeep: Color(0xFF000000),
    primarySoft: Color(0xFFE8E2D2),
    primaryTint: Color(0xFFD9D2C3),
    onPrimary: Color(0xFFF3EFE6),
    darkInk: Color(0xFF1C1B17),
    darkInkElevated: Color(0xFF2A2823),
    darkSurfaceSecondary: Color(0xFF34312A),
    darkBorder: Color(0xFF46423A),
    textSecondary: Color(0xFF5A554B),
    textMuted: Color(0xFF696458),
    textOnDarkMuted: Color(0xFFCFC8B8),
    border: Color(0xFFD9D2C3),
    inputBorder: Color(0xFFA9A08C),
    accent: Color(0xFFF2D04B),
    accentInk: Color(0xFF1C1B17),
    successBg: Color(0xFFE1EBDD),
    successBorder: Color(0xFF2F6B3A),
    successText: Color(0xFF2F6B3A),
    onlineDot: Color(0xFF6DBE7C),
    warningBg: Color(0xFFFBEFC4),
    warningBorder: Color(0xFF74580C),
    warningText: Color(0xFF6B5208),
    dangerCard: Color(0xFFA82D16),
    dangerCardDeep: Color(0xFF8E2512),
    dangerBg: Color(0xFFF7E1DA),
    dangerSurface: Color(0xFFFAEDE8),
    dangerBorderSoft: Color(0xFFE6B1A4),
    dangerBorder: Color(0xFFB8321A),
    dangerText: Color(0xFF9A2A15),
    dangerOnCardMuted: Color(0xFFF6D3CA),
    dangerPillBg: Color(0xFFF7E1DA),
    dangerPillText: Color(0xFFB8321A),
    heroUnpaid: Color(0xFFFFFDF8),
    heroPaid: Color(0xFFFFFDF8),
    heroPending: Color(0xFFFFFDF8),
    heroAmount: Color(0xFF1C1B17),
    heroMuted: Color(0xFF5A554B),
    motif: Color(0xFFF2D04B),
    heroOn: Color(0xFF1C1B17),
    heroBorder: Color(0xFF1C1B17),
    heroCta: Color(0xFF1C1B17),
    heroCtaInk: Color(0xFFF3EFE6),
    amountOnDark: Color(0xFFF2D04B),
    rating: Color(0xFF8A6A12),
    tertiary: Color(0xFF1C1B17),
    tertiarySoft: Color(0xFFFFFDF8),
    iconPlate: Color(0xFFE8E2D2),
    iconPlateInk: Color(0xFF1C1B17),
    textPrimary: Color(0xFF1C1B17),
  );

  static const AppPalette papanPos = AppPalette(
    background: Color(0xFFF4F4F0),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFE8E8E2),
    primary: Color(0xFF121417),
    primaryDeep: Color(0xFF000000),
    primarySoft: Color(0xFFFFF1B8),
    primaryTint: Color(0xFFFFE27A),
    onPrimary: Color(0xFFFFD23F),
    darkInk: Color(0xFF121417),
    darkInkElevated: Color(0xFF1E2226),
    darkSurfaceSecondary: Color(0xFF2A2F35),
    darkBorder: Color(0xFF3A3F45),
    textSecondary: Color(0xFF474B51),
    textMuted: Color(0xFF63666B),
    textOnDarkMuted: Color(0xFFB9BCC0),
    border: Color(0xFF121417),
    inputBorder: Color(0xFF121417),
    accent: Color(0xFFFFD23F),
    accentInk: Color(0xFF121417),
    successBg: Color(0xFFD5EFE0),
    successBorder: Color(0xFF0F7A4A),
    successText: Color(0xFF0B6B40),
    onlineDot: Color(0xFF22C55E),
    warningBg: Color(0xFFFFD23F),
    warningBorder: Color(0xFF121417),
    warningText: Color(0xFF121417),
    dangerCard: Color(0xFFC2281C),
    dangerCardDeep: Color(0xFF97180F),
    dangerBg: Color(0xFFFDE3E0),
    dangerSurface: Color(0xFFFDEDEB),
    dangerBorderSoft: Color(0xFFF0AFA9),
    dangerBorder: Color(0xFFC2281C),
    dangerText: Color(0xFFA11F15),
    dangerOnCardMuted: Color(0xFFFFE6E3),
    dangerPillBg: Color(0xFFC2281C),
    dangerPillText: Color(0xFFFFFFFF),
    heroUnpaid: Color(0xFF121417),
    heroPaid: Color(0xFF0F7A4A),
    heroPending: Color(0xFF121417),
    heroAmount: Color(0xFFFFD23F),
    heroMuted: Color(0xFFB9BCC0),
    motif: Color(0xFFFFD23F),
    heroOn: Color(0xFFFFFFFF),
    heroBorder: Color(0x00000000),
    heroCta: Color(0xFFFFD23F),
    heroCtaInk: Color(0xFF121417),
    amountOnDark: Color(0xFFFFD23F),
    rating: Color(0xFF121417),
    tertiary: Color(0xFFFFD23F),
    tertiarySoft: Color(0xFF121417),
    iconPlate: Color(0xFFFFF1B8),
    iconPlateInk: Color(0xFF121417),
    textPrimary: Color(0xFF121417),
  );
}

/// Shapes, borders, depth and type families per variant.
@immutable
class AppShape {
  const AppShape({
    required this.cardRadius,
    required this.heroRadius,
    required this.buttonRadius,
    required this.inputRadius,
    required this.cardBorderWidth,
    required this.cardShadow,
    required this.heroShadow,
    required this.pillStyle,
    required this.bodyFont,
    required this.displayFont,
    required this.labelFont,
    required this.monoFont,
    required this.displayWeight,
    required this.displayLetterSpacing,
  });

  final double cardRadius;
  final double heroRadius;
  final double buttonRadius;
  final double inputRadius;
  final double cardBorderWidth;
  final List<BoxShadow> cardShadow;
  final List<BoxShadow> heroShadow;
  final PillStyle pillStyle;
  final String bodyFont;
  final String displayFont;
  final String labelFont;

  /// Monospace for phone numbers, plates and codes.
  final String monoFont;
  final FontWeight displayWeight;
  final double displayLetterSpacing;

  static const AppShape kawung = AppShape(
    cardRadius: 18,
    heroRadius: 24,
    buttonRadius: 26,
    inputRadius: 14,
    cardBorderWidth: 1,
    cardShadow: <BoxShadow>[
      BoxShadow(color: Color(0x0A021141), offset: Offset(0, 2), blurRadius: 12),
    ],
    heroShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x47021141),
        offset: Offset(0, 12),
        blurRadius: 28,
        spreadRadius: -6,
      ),
    ],
    pillStyle: PillStyle.soft,
    bodyFont: 'Instrument Sans',
    displayFont: 'Red Hat Display',
    labelFont: 'Instrument Sans',
    monoFont: 'Source Code Pro',
    displayWeight: FontWeight.w700,
    displayLetterSpacing: -0.8,
  );

  static const AppShape bukuKas = AppShape(
    cardRadius: 4,
    heroRadius: 4,
    buttonRadius: 3,
    inputRadius: 3,
    cardBorderWidth: 1,
    cardShadow: <BoxShadow>[],
    heroShadow: <BoxShadow>[],
    pillStyle: PillStyle.stamp,
    bodyFont: 'IBM Plex Sans',
    displayFont: 'Newsreader',
    labelFont: 'IBM Plex Mono',
    monoFont: 'IBM Plex Mono',
    displayWeight: FontWeight.w600,
    displayLetterSpacing: -0.6,
  );

  static const AppShape papanPos = AppShape(
    cardRadius: 8,
    heroRadius: 10,
    buttonRadius: 8,
    inputRadius: 6,
    cardBorderWidth: 2,
    cardShadow: <BoxShadow>[],
    heroShadow: <BoxShadow>[],
    pillStyle: PillStyle.solid,
    bodyFont: 'Barlow',
    displayFont: 'Barlow Condensed',
    labelFont: 'Barlow Condensed',
    monoFont: 'Source Code Pro',
    displayWeight: FontWeight.w800,
    displayLetterSpacing: 0,
  );
}

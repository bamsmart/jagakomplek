import 'package:flutter/material.dart';

/// The visual directions a household can pick in Pengaturan.
///
/// * [kawung]  — C · Kawung: nila & kunyit on a cool page.
/// * [hijau]   — Kawung's layout in calm teal on warm ivory (default).
/// * [bukuKas] — A · Buku Kas RT: paper, ink rules, serif numbers, stamps.
/// * [papanPos] — B · Papan Pos: road-sign black & yellow, condensed type.
/// * [ceria]   — cartoon ink outlines, hard shadows, pastel cards, a drawn house.
enum AppThemeVariant {
  kawung(
    id: 'kawung',
    label: 'Kawung',
    tagline: 'Bersih dan ringkas: nila untuk aksi, kunyit untuk bayar.',
  ),
  hijau(
    id: 'hijau',
    label: 'Hijau',
    tagline: 'Tenang dan ringkas: hijau teduh, latar gading, kartu putih.',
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
  ),
  ceria(
    id: 'ceria',
    label: 'Ceria',
    tagline: 'Cerah dan ramah: warna pastel, garis tegas, gambar rumah.',
  );

  const AppThemeVariant({
    required this.id,
    required this.label,
    required this.tagline,
  });

  final String id;
  final String label;
  final String tagline;

  /// Kawung and its green sibling: quiet surfaces, soft pills and the
  /// kawung motif. They differ in palette only.
  ///
  /// Resident tab pages open with a coloured header band here, and the first
  /// card is white and overlaps it. The other themes keep their dark panels.
  bool get isKawungFamily => this == kawung || this == hijau;

  /// Used until someone picks a theme on the device. The web splash, the
  /// Android splash and the boot screen in `main.dart` repeat its colours.
  static const AppThemeVariant fallback = AppThemeVariant.hijau;

  static AppThemeVariant fromId(String? id) {
    for (final v in AppThemeVariant.values) {
      if (v.id == id) return v;
    }
    return fallback;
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

  /// Pastel tag with an ink outline (Ceria).
  tag,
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
    required this.cardBorder,
    required this.tonal,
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
    this.action,
    this.onAction,
    this.panel,
    this.onPanel,
    this.panelMuted,
    this.panelChip,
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

  /// Outline of cards and controls that sit on the page background.
  /// Transparent where the fill is edge enough; [border] still draws dividers
  /// inside a card.
  final Color cardBorder;

  /// Fill of secondary (outlined) buttons.
  final Color tonal;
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

  /// House-number chip.
  final Color tertiary;
  final Color tertiarySoft;

  /// Neutral square behind menu / quick-action icons.
  final Color iconPlate;
  final Color iconPlateInk;

  /// Body text and headings on light surfaces. Kept separate from
  /// [darkInk], which fills dark hero panels.
  final Color textPrimary;

  /// Fill and label of main buttons and selected chips, when they differ from
  /// [primary] / [onPrimary]. Ceria writes in ink but fills with mint.
  final Color? action;
  final Color? onAction;

  /// Fill, text, quiet text and chip fill of the hero panels, for themes whose
  /// panels are light. Null keeps them on [darkInk] with pale text.
  final Color? panel;
  final Color? onPanel;
  final Color? panelMuted;
  final Color? panelChip;

  /// Kawung: nila and kunyit on a cool, quiet page. Deep nila fills the one
  /// dark panel per screen, brighter nila marks what can be tapped, and
  /// kunyit is kept for paying and for progress.
  static const AppPalette kawung = AppPalette(
    background: Color(0xFFF3F5FB),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFE7EBF6),
    primary: Color(0xFF1D2F93),
    primaryDeep: Color(0xFF0D1542),
    primarySoft: Color(0xFFE3E8FC),
    primaryTint: Color(0xFFCBD4F7),
    onPrimary: Color(0xFFFFFFFF),
    darkInk: Color(0xFF0D1542),
    darkInkElevated: Color(0xFF18225C),
    darkSurfaceSecondary: Color(0xFF212D6E),
    darkBorder: Color(0xFF35428A),
    textSecondary: Color(0xFF474F6E),
    textMuted: Color(0xFF5C6484),
    textOnDarkMuted: Color(0xFFBFC9EE),
    border: Color(0xFFE3E7F1),
    cardBorder: Color(0xFFE3E7F1),
    tonal: Color(0xFFDCE3FB),
    inputBorder: Color(0xFFBFC7DB),
    accent: Color(0xFFFFB931),
    accentInk: Color(0xFF221500),
    successBg: Color(0xFFDCF4E7),
    successBorder: Color(0xFF11784C),
    successText: Color(0xFF0A5636),
    onlineDot: Color(0xFF5FDC9A),
    warningBg: Color(0xFFFFF0CF),
    warningBorder: Color(0xFF8F5C00),
    warningText: Color(0xFF6A4400),
    dangerCard: Color(0xFFBE1B22),
    dangerCardDeep: Color(0xFF930D15),
    dangerBg: Color(0xFFFFE2E0),
    dangerSurface: Color(0xFFFFECEB),
    dangerBorderSoft: Color(0xFFF4B9B6),
    dangerBorder: Color(0xFFBE1B22),
    dangerText: Color(0xFF9C1018),
    dangerOnCardMuted: Color(0xFFFBDAD9),
    dangerPillBg: Color(0xFFFFE2E0),
    dangerPillText: Color(0xFF9C1018),
    heroUnpaid: Color(0xFFFFFFFF),
    heroPaid: Color(0xFFFFFFFF),
    heroPending: Color(0xFFFFFFFF),
    heroAmount: Color(0xFF0E1433),
    heroMuted: Color(0xFF474F6E),
    motif: Color(0xFF9FB2FF),
    heroOn: Color(0xFF0E1433),
    heroBorder: Color(0xFFE3E7F1),
    heroCta: Color(0xFFFFB931),
    heroCtaInk: Color(0xFF221500),
    amountOnDark: Color(0xFFFFFFFF),
    rating: Color(0xFFA36A00),
    tertiary: Color(0xFF1D2F93),
    tertiarySoft: Color(0xFFE3E8FC),
    iconPlate: Color(0xFFE3E8FC),
    iconPlateInk: Color(0xFF1D2F93),
    textPrimary: Color(0xFF0E1433),
  );

  /// Hijau: calm teal on a warm ivory page. White cards with a thin outline,
  /// teal for what can be tapped, and honey yellow only as a small highlight on
  /// the teal panels.
  static const AppPalette hijau = AppPalette(
    background: Color(0xFFF7F5F0),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFEFECE6),
    primary: Color(0xFF0B6B5D),
    primaryDeep: Color(0xFF09554A),
    primarySoft: Color(0xFFE6F2EF),
    primaryTint: Color(0xFFC4E0DA),
    onPrimary: Color(0xFFFFFFFF),
    darkInk: Color(0xFF09554A),
    darkInkElevated: Color(0xFF0A5C50),
    darkSurfaceSecondary: Color(0xFF0D6456),
    darkBorder: Color(0xFF2B7C6F),
    textSecondary: Color(0xFF4F5A56),
    textMuted: Color(0xFF5C6762),
    textOnDarkMuted: Color(0xFFD8ECE7),
    border: Color(0xFFE8E5DE),
    cardBorder: Color(0xFFE8E5DE),
    tonal: Color(0xFFDDEEEA),
    inputBorder: Color(0xFFC9C5BB),
    accent: Color(0xFFFBC85A),
    accentInk: Color(0xFF2A1C00),
    successBg: Color(0xFFE3F3EC),
    successBorder: Color(0xFF12775C),
    successText: Color(0xFF0A5A46),
    onlineDot: Color(0xFF7FE0BD),
    warningBg: Color(0xFFFFF6DC),
    warningBorder: Color(0xFF8F5C00),
    warningText: Color(0xFF6A4400),
    dangerCard: Color(0xFFB3262E),
    dangerCardDeep: Color(0xFF8A151D),
    dangerBg: Color(0xFFFBE6E4),
    dangerSurface: Color(0xFFFDF0EE),
    dangerBorderSoft: Color(0xFFEFC4C0),
    dangerBorder: Color(0xFFB3262E),
    dangerText: Color(0xFF981B24),
    dangerOnCardMuted: Color(0xFFFBDAD9),
    dangerPillBg: Color(0xFFFBE6E4),
    dangerPillText: Color(0xFF981B24),
    heroUnpaid: Color(0xFFFFFFFF),
    heroPaid: Color(0xFFFFFFFF),
    heroPending: Color(0xFFFFFFFF),
    heroAmount: Color(0xFF1B211F),
    heroMuted: Color(0xFF4F5A56),
    motif: Color(0xFFA5DDD0),
    heroOn: Color(0xFF1B211F),
    heroBorder: Color(0xFFE8E5DE),
    heroCta: Color(0xFF0B6B5D),
    heroCtaInk: Color(0xFFFFFFFF),
    amountOnDark: Color(0xFFFFFFFF),
    rating: Color(0xFFA36A00),
    tertiary: Color(0xFF0B6B5D),
    tertiarySoft: Color(0xFFE6F2EF),
    iconPlate: Color(0xFFE6F2EF),
    iconPlateInk: Color(0xFF0B6B5D),
    textPrimary: Color(0xFF1B211F),
  );

  static const AppPalette bukuKas = AppPalette(
    background: Color(0xFFF3EFE6),
    surface: Color(0xFFFFFDF8),
    surfaceSubtle: Color(0xFFEBE5D8),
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
    border: Color(0xFFE6DFD0),
    cardBorder: Color(0x00FFFDF8),
    tonal: Color(0xFFE3DAC6),
    inputBorder: Color(0xFFC9C0AD),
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
    heroBorder: Color(0x00FFFDF8),
    heroCta: Color(0xFF1C1B17),
    heroCtaInk: Color(0xFFF3EFE6),
    amountOnDark: Color(0xFFF2D04B),
    rating: Color(0xFF8A6A12),
    tertiary: Color(0xFF1C1B17),
    tertiarySoft: Color(0xFFE8E2D2),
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
    border: Color(0xFFE3E3DC),
    cardBorder: Color(0x00FFFFFF),
    tonal: Color(0xFFE0E1D9),
    inputBorder: Color(0xFFBFC1BD),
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

  /// Ceria: a picture book page. Everything is written and outlined in ink;
  /// mint marks what can be tapped, sun yellow the bill, lilac the panels.
  static const AppPalette ceria = AppPalette(
    background: Color(0xFFFDF9F0),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFF3EDDF),
    primary: Color(0xFF1D1D1B),
    primaryDeep: Color(0xFF000000),
    primarySoft: Color(0xFFD5F5E1),
    primaryTint: Color(0xFF87E0AE),
    onPrimary: Color(0xFFFFFFFF),
    darkInk: Color(0xFF1D1D1B),
    darkInkElevated: Color(0xFF2C2C29),
    darkSurfaceSecondary: Color(0xFF383834),
    darkBorder: Color(0xFF55554F),
    textSecondary: Color(0xFF4A4A45),
    textMuted: Color(0xFF5F5F59),
    textOnDarkMuted: Color(0xFFCFCDC2),
    border: Color(0xFF1D1D1B),
    cardBorder: Color(0xFF1D1D1B),
    tonal: Color(0xFFFFFFFF),
    inputBorder: Color(0xFF1D1D1B),
    accent: Color(0xFFFADC74),
    accentInk: Color(0xFF1D1D1B),
    successBg: Color(0xFFB9F0C0),
    successBorder: Color(0xFF1B6B3C),
    successText: Color(0xFF14502D),
    onlineDot: Color(0xFF87E0AE),
    warningBg: Color(0xFFFDE9A6),
    warningBorder: Color(0xFF6B4E00),
    warningText: Color(0xFF573F00),
    dangerCard: Color(0xFFB5301F),
    dangerCardDeep: Color(0xFF9C2A1B),
    dangerBg: Color(0xFFFBC9C1),
    dangerSurface: Color(0xFFFDE4E0),
    dangerBorderSoft: Color(0xFF1D1D1B),
    dangerBorder: Color(0xFFB3301F),
    dangerText: Color(0xFF8F2114),
    dangerOnCardMuted: Color(0xFFFFE6E1),
    dangerPillBg: Color(0xFFF29384),
    dangerPillText: Color(0xFF1D1D1B),
    heroUnpaid: Color(0xFFFADC74),
    heroPaid: Color(0xFF87E0AE),
    heroPending: Color(0xFFB3DDFA),
    heroAmount: Color(0xFF1D1D1B),
    heroMuted: Color(0xFF3B3A33),
    motif: Color(0xFFFFFFFF),
    heroOn: Color(0xFF1D1D1B),
    heroBorder: Color(0xFF1D1D1B),
    heroCta: Color(0xFF1D1D1B),
    heroCtaInk: Color(0xFFFFFFFF),
    amountOnDark: Color(0xFFFADC74),
    rating: Color(0xFF8A5A00),
    tertiary: Color(0xFF1D1D1B),
    tertiarySoft: Color(0xFFFADC74),
    iconPlate: Color(0xFFB3DDFA),
    iconPlateInk: Color(0xFF1D1D1B),
    textPrimary: Color(0xFF1D1D1B),
    action: Color(0xFF87E0AE),
    onAction: Color(0xFF1D1D1B),
    panel: Color(0xFFC0B3F7),
    onPanel: Color(0xFF1D1D1B),
    panelMuted: Color(0xFF35324A),
    panelChip: Color(0xFFFFFFFF),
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
    this.inkOutline = false,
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

  /// Every raised surface gets an ink outline and a hard offset shadow.
  final bool inkOutline;

  static const AppShape kawung = AppShape(
    cardRadius: 18,
    heroRadius: 22,
    buttonRadius: 13,
    inputRadius: 13,
    cardBorderWidth: 1,
    cardShadow: <BoxShadow>[
      BoxShadow(color: Color(0x0A0D1542), offset: Offset(0, 1), blurRadius: 3),
    ],
    heroShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x330D1542),
        offset: Offset(0, 8),
        blurRadius: 20,
        spreadRadius: -8,
      ),
    ],
    pillStyle: PillStyle.soft,
    bodyFont: 'Geist',
    displayFont: 'Geist',
    labelFont: 'Geist',
    monoFont: 'Geist Mono',
    displayWeight: FontWeight.w600,
    displayLetterSpacing: -0.9,
  );

  /// Same shapes as [kawung]; only the shadow tint follows the green.
  static const AppShape hijau = AppShape(
    cardRadius: 18,
    heroRadius: 22,
    buttonRadius: 13,
    inputRadius: 13,
    cardBorderWidth: 1,
    cardShadow: <BoxShadow>[
      BoxShadow(color: Color(0x0A09554A), offset: Offset(0, 1), blurRadius: 3),
    ],
    heroShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x2409554A),
        offset: Offset(0, 8),
        blurRadius: 20,
        spreadRadius: -8,
      ),
    ],
    pillStyle: PillStyle.soft,
    bodyFont: 'Geist',
    displayFont: 'Geist',
    labelFont: 'Geist',
    monoFont: 'Geist Mono',
    displayWeight: FontWeight.w600,
    displayLetterSpacing: -0.9,
  );

  static const AppShape bukuKas = AppShape(
    cardRadius: 12,
    heroRadius: 14,
    buttonRadius: 10,
    inputRadius: 10,
    cardBorderWidth: 1,
    cardShadow: <BoxShadow>[
      BoxShadow(color: Color(0x0D1C1B17), offset: Offset(0, 1), blurRadius: 3),
    ],
    heroShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x331C1B17),
        offset: Offset(0, 8),
        blurRadius: 20,
        spreadRadius: -8,
      ),
    ],
    pillStyle: PillStyle.stamp,
    bodyFont: 'IBM Plex Sans',
    displayFont: 'Newsreader',
    labelFont: 'IBM Plex Sans',
    monoFont: 'IBM Plex Mono',
    displayWeight: FontWeight.w600,
    displayLetterSpacing: -0.6,
  );

  static const AppShape papanPos = AppShape(
    cardRadius: 14,
    heroRadius: 16,
    buttonRadius: 12,
    inputRadius: 12,
    cardBorderWidth: 1,
    cardShadow: <BoxShadow>[
      BoxShadow(color: Color(0x0D121417), offset: Offset(0, 1), blurRadius: 3),
    ],
    heroShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x33121417),
        offset: Offset(0, 8),
        blurRadius: 20,
        spreadRadius: -8,
      ),
    ],
    pillStyle: PillStyle.solid,
    bodyFont: 'Barlow',
    displayFont: 'Barlow Condensed',
    labelFont: 'Barlow Condensed',
    monoFont: 'Geist Mono',
    displayWeight: FontWeight.w700,
    displayLetterSpacing: 0,
  );

  static const AppShape ceria = AppShape(
    cardRadius: 14,
    heroRadius: 16,
    buttonRadius: 10,
    inputRadius: 10,
    cardBorderWidth: 1.6,
    cardShadow: <BoxShadow>[
      BoxShadow(color: Color(0xFF1D1D1B), offset: Offset(3, 4)),
    ],
    heroShadow: <BoxShadow>[
      BoxShadow(color: Color(0xFF1D1D1B), offset: Offset(3, 4)),
    ],
    pillStyle: PillStyle.tag,
    bodyFont: 'DM Sans',
    displayFont: 'Space Grotesk',
    labelFont: 'DM Sans',
    monoFont: 'Geist Mono',
    displayWeight: FontWeight.w700,
    displayLetterSpacing: -1,
    inkOutline: true,
  );
}

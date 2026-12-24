// Flutter 3.50+ memindah CupertinoPageTransitionsBuilder ke pustaka cupertino;
// impor keduanya agar kode jalan di 3.38 (CI) dan 3.50+ (P2.5).
// ignore: unnecessary_import
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_palettes.dart';
import 'package:jaga_komplek/core/theme/app_theme_controller.dart';

export 'package:jaga_komplek/core/theme/app_palettes.dart';
export 'package:jaga_komplek/core/theme/app_theme_controller.dart';

/// Semantic color tokens. Every getter reads the palette of the theme the
/// household picked (Kawung, Buku Kas or Papan Pos), so one widget tree
/// renders all three directions without per-screen branching.
final class AppColors {
  const AppColors._();

  static AppPalette get _p => AppThemeController.instance.palette;

  static Color get background => _p.background;
  static Color get surface => _p.surface;
  static Color get surfaceSubtle => _p.surfaceSubtle;

  static Color get primary => _p.primary;
  static Color get primaryDeep => _p.primaryDeep;
  static Color get primarySoft => _p.primarySoft;
  static Color get primaryTint => _p.primaryTint;
  static Color get onPrimary => _p.onPrimary;

  static Color get darkInk => _p.darkInk;
  static Color get darkInkElevated => _p.darkInkElevated;
  static Color get darkSurfaceSecondary => _p.darkSurfaceSecondary;
  static Color get darkBorder => _p.darkBorder;
  static Color get textSecondary => _p.textSecondary;
  static Color get textMuted => _p.textMuted;
  static Color get textOnDarkMuted => _p.textOnDarkMuted;

  static Color get border => _p.border;
  static Color get cardBorder => _p.cardBorder;
  static Color get tonal => _p.tonal;
  static Color get inputBorder => _p.inputBorder;

  static Color get accent => _p.accent;
  static Color get accentInk => _p.accentInk;

  static Color get successBg => _p.successBg;
  static Color get successBorder => _p.successBorder;
  static Color get successText => _p.successText;
  static Color get onlineDot => _p.onlineDot;

  static Color get warningBg => _p.warningBg;
  static Color get warningBorder => _p.warningBorder;
  static Color get warningText => _p.warningText;

  static Color get dangerCard => _p.dangerCard;
  static Color get dangerCardDeep => _p.dangerCardDeep;
  static Color get dangerBg => _p.dangerBg;
  static Color get dangerSurface => _p.dangerSurface;
  static Color get dangerBorderSoft => _p.dangerBorderSoft;
  static Color get dangerBorder => _p.dangerBorder;
  static Color get dangerText => _p.dangerText;
  static Color get dangerOnCardMuted => _p.dangerOnCardMuted;
  static Color get dangerPillBg => _p.dangerPillBg;
  static Color get dangerPillText => _p.dangerPillText;

  static Color get heroUnpaid => _p.heroUnpaid;
  static Color get heroPaid => _p.heroPaid;
  static Color get heroPending => _p.heroPending;
  static Color get heroAmount => _p.heroAmount;
  static Color get heroMuted => _p.heroMuted;
  static Color get motif => _p.motif;

  /// Running balance in the cash chart. Income bars are green, so Hijau
  /// draws the balance in blue instead of its green primary.
  static Color get balanceLine =>
      AppThemeController.instance.variant == AppThemeVariant.hijau
      ? const Color(0xFF1F4FA8)
      : _p.primary;
  static Color get heroOn => _p.heroOn;
  static Color get heroBorder => _p.heroBorder;
  static Color get heroCta => _p.heroCta;
  static Color get heroCtaInk => _p.heroCtaInk;
  static Color get amountOnDark => _p.amountOnDark;
  static Color get rating => _p.rating;
  static Color get tertiary => _p.tertiary;
  static Color get tertiarySoft => _p.tertiarySoft;
  static Color get iconPlate => _p.iconPlate;
  static Color get iconPlateInk => _p.iconPlateInk;
  static Color get textPrimary => _p.textPrimary;

  static const Color whatsAppGreen = Color(0xFF1FA855);
}

final class AppSpacing {
  const AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;

  static AppShape get _s => AppThemeController.instance.shape;

  static double get cardRadius => _s.cardRadius;
  static double get heroRadius => _s.heroRadius;
  static double get buttonRadius => _s.buttonRadius;
  static double get inputRadius => _s.inputRadius;
  static double get cardBorderWidth => _s.cardBorderWidth;

  /// True in Kawung and Hijau: surfaces are told apart by fill, without outlines.
  static bool get soft => AppThemeController.instance.variant.isKawungFamily;

  /// Maps a Kawung-scale corner radius to the active theme: square ink
  /// corners for Buku Kas, tight sign-plate corners for Papan Pos.
  static double r(double kawungRadius) {
    switch (AppThemeController.instance.variant) {
      case AppThemeVariant.kawung:
      case AppThemeVariant.hijau:
        return kawungRadius;
      case AppThemeVariant.bukuKas:
        return kawungRadius < 4 ? kawungRadius : 3;
      case AppThemeVariant.papanPos:
        return (kawungRadius * 0.45).clamp(3, 10);
    }
  }

  /// Capsule radius (fully round in Kawung and Hijau).
  static double get pill => r(999);

  static const double mobileMaxContentWidth = 480;
  static const double adminMaxContentWidth = 1180;

  /// Sign-in, PIN and setup forms: a narrow column on every screen size.
  static const double formMaxWidth = 520;
  static const double wideBreakpoint = 840;

  /// From this width the app uses its tablet/desktop layout: a side
  /// navigation rail instead of the bottom bar, and wider content.
  static const double tabletBreakpoint = 600;
  static const double desktopBreakpoint = 1100;

  /// Content column width for the screen [width]. Phones keep the 480 column
  /// the screens were designed for; tablets and desktop browsers get a wider
  /// column so the app does not look like a phone in the middle of a monitor.
  static double contentMaxWidthFor(double width) {
    if (width >= desktopBreakpoint) return 880;
    if (width >= wideBreakpoint) return 760;
    if (width >= tabletBreakpoint) return 640;
    return mobileMaxContentWidth;
  }
}

/// Depth per theme. Buku Kas and Papan Pos are flat by design (ink rules and
/// thick borders carry the hierarchy); Kawung keeps a 1px "paper edge".
final class AppShadows {
  const AppShadows._();

  static List<BoxShadow> get card =>
      AppThemeController.instance.shape.cardShadow;
  static List<BoxShadow> get hero =>
      AppThemeController.instance.shape.heroShadow;

  // Legacy names kept so feature code reads naturally; all map to the flat
  // hero depth of the active theme.
  static List<BoxShadow> get heroCrimson => hero;
  static List<BoxShadow> get heroPrimary => hero;
  static List<BoxShadow> get heroAmber => hero;
  static List<BoxShadow> get heroDark => hero;
}

final class AppTypography {
  const AppTypography._();

  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static AppShape get _s => AppThemeController.instance.shape;

  static String get displayFont => _s.displayFont;
  static String get labelFont => _s.labelFont;

  /// Large money amounts on hero cards.
  static TextStyle displayAmount({Color? color, double fontSize = 32}) {
    final condensed =
        AppThemeController.instance.variant == AppThemeVariant.papanPos;
    return TextStyle(
      fontFamily: _s.displayFont,
      fontFamilyFallback: AppTheme.fontFamilyFallback,
      fontSize: condensed ? fontSize * 1.3 : fontSize * 1.12,
      fontWeight: _s.displayWeight,
      color: color ?? AppColors.heroAmount,
      letterSpacing: _s.displayLetterSpacing,
      height: 1.0,
      fontFeatures: tabular,
    );
  }

  static TextStyle kpiValue({Color? color, double fontSize = 26}) {
    final condensed =
        AppThemeController.instance.variant == AppThemeVariant.papanPos;
    return TextStyle(
      fontFamily: _s.displayFont,
      fontFamilyFallback: AppTheme.fontFamilyFallback,
      fontSize: condensed ? fontSize * 1.2 : fontSize,
      fontWeight: _s.displayWeight,
      color: color ?? AppColors.textPrimary,
      letterSpacing: _s.displayLetterSpacing * 0.6,
      height: 1.1,
      fontFeatures: tabular,
    );
  }

  /// Every Rupiah amount in the app uses this, so money reads the same on
  /// every screen: display face for big numbers, tabular figures always.
  /// Buku Kas sets small amounts in its ledger mono.
  static TextStyle amount({
    double fontSize = 16,
    Color? color,
    FontWeight? fontWeight,
  }) {
    final variant = AppThemeController.instance.variant;
    final big = fontSize >= 20;
    final family = switch (variant) {
      AppThemeVariant.bukuKas => big ? _s.displayFont : _s.labelFont,
      AppThemeVariant.papanPos => _s.displayFont,
      AppThemeVariant.kawung || AppThemeVariant.hijau => _s.displayFont,
    };
    final size = variant == AppThemeVariant.papanPos
        ? fontSize * 1.18
        : (variant == AppThemeVariant.bukuKas && !big
              ? fontSize * 0.94
              : fontSize);
    return TextStyle(
      fontFamily: family,
      fontFamilyFallback: AppTheme.fontFamilyFallback,
      fontSize: size,
      fontWeight:
          fontWeight ??
          switch (variant) {
            AppThemeVariant.bukuKas => FontWeight.w600,
            AppThemeVariant.kawung || AppThemeVariant.hijau => FontWeight.w600,
            AppThemeVariant.papanPos => FontWeight.w800,
          },
      color: color ?? AppColors.textPrimary,
      letterSpacing: big ? _s.displayLetterSpacing * 0.6 : 0,
      height: 1.1,
      fontFeatures: tabular,
    );
  }

  /// Page and card titles in the theme's display face (same recipe as the
  /// app bar title), e.g. a 17pt complaint title or a 24pt profile name.
  static TextStyle title(double size, {Color? color, FontWeight? weight}) {
    final isSign =
        AppThemeController.instance.variant == AppThemeVariant.papanPos;
    return TextStyle(
      fontFamily: _s.displayFont,
      fontFamilyFallback: AppTheme.fontFamilyFallback,
      fontSize: isSign ? size * 1.1 : size,
      fontWeight: weight ?? _s.displayWeight,
      color: color ?? AppColors.textPrimary,
      letterSpacing: _s.displayLetterSpacing * 0.5,
      height: 1.2,
    );
  }

  /// Phone numbers, number plates and codes: the theme's monospace.
  static TextStyle mono({
    double fontSize = 14,
    Color? color,
    FontWeight fontWeight = FontWeight.w500,
  }) => TextStyle(
    fontFamily: _s.monoFont,
    fontFamilyFallback: AppTheme.fontFamilyFallback,
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color ?? AppColors.textSecondary,
    letterSpacing: 0.2,
    fontFeatures: tabular,
  );

  /// Small caps-like section label (mono in Buku Kas, condensed in Papan Pos).
  static TextStyle get overline => TextStyle(
    fontFamily: _s.labelFont,
    fontFamilyFallback: AppTheme.fontFamilyFallback,
    fontSize: AppThemeController.instance.variant == AppThemeVariant.papanPos
        ? 15
        : 14,
    fontWeight: FontWeight.w700,
    letterSpacing: AppThemeController.instance.variant.isKawungFamily
        ? 0.2
        : 1.0,
    color: AppColors.textSecondary,
  );

  /// Labels are written in caps for Buku Kas and Papan Pos.
  static String label(String text) =>
      AppThemeController.instance.variant.isKawungFamily
      ? text
      : text.toUpperCase();
}

/// Reusable semantic button styles across Jaga Komplek.
final class AppButtonStyles {
  const AppButtonStyles._();

  static TextStyle buttonText({
    double? fontSize,
    FontWeight weight = FontWeight.w700,
  }) => TextStyle(
    fontFamily: AppTheme.fontFamily,
    fontFamilyFallback: AppTheme.fontFamilyFallback,
    fontSize:
        fontSize ??
        (AppThemeController.instance.variant == AppThemeVariant.papanPos
            ? 15
            : 14),
    fontWeight: weight,
  );

  static TextStyle _buttonText(FontWeight weight) => buttonText(weight: weight);

  /// Outlined red-text button for negative / destructive actions
  /// (e.g. "Tolak", "Tetap dipotong", "Batalkan").
  static ButtonStyle destructiveOutlined() {
    return OutlinedButton.styleFrom(
      minimumSize: const Size(0, 48),
      foregroundColor: AppColors.dangerText,
      backgroundColor: AppColors.dangerSurface,
      side: BorderSide(
        color: AppColors.dangerBorder,
        width: AppSpacing.cardBorderWidth > 1 ? 2 : 1.2,
      ),
      overlayColor: AppColors.dangerBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
      ),
      textStyle: _buttonText(FontWeight.w700),
    );
  }

  /// Solid red filled button for confirming destructive actions (e.g. "Ya, keluar").
  static ButtonStyle destructiveFilled() {
    return FilledButton.styleFrom(
      minimumSize: const Size(0, 46),
      backgroundColor: AppColors.dangerBorder,
      foregroundColor: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
      ),
      textStyle: _buttonText(FontWeight.w800),
    );
  }

  /// Compact red text button for inline destructive actions (e.g. "Hapus foto").
  static ButtonStyle destructiveText() {
    return TextButton.styleFrom(
      minimumSize: const Size(0, 44),
      foregroundColor: AppColors.dangerText,
      overlayColor: AppColors.dangerSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
      ),
      textStyle: _buttonText(FontWeight.w700),
    );
  }
}

final class AppTheme {
  const AppTheme._();

  /// Body font of the active theme.
  static String get fontFamily => AppThemeController.instance.shape.bodyFont;

  static const List<String> fontFamilyFallback = <String>['Roboto'];

  static ThemeData buildTheme() {
    final shape = AppThemeController.instance.shape;
    final body = shape.bodyFont;
    final display = shape.displayFont;
    final isSign =
        AppThemeController.instance.variant == AppThemeVariant.papanPos;
    final borderW = shape.cardBorderWidth;
    // Kawung separates by fill, not by outline.
    final soft = AppSpacing.soft;

    TextStyle headline(double size) => TextStyle(
      fontFamily: display,
      fontFamilyFallback: fontFamilyFallback,
      fontSize: isSign ? size * 1.15 : size,
      fontWeight: shape.displayWeight,
      color: AppColors.textPrimary,
      letterSpacing: shape.displayLetterSpacing * 0.5,
      height: 1.15,
    );

    final base = ThemeData(
      useMaterial3: true,
      fontFamily: body,
      fontFamilyFallback: fontFamilyFallback,
      scaffoldBackgroundColor: AppColors.background,
      colorScheme: ColorScheme.light(
        primary: AppColors.primary,
        onPrimary: AppColors.onPrimary,
        primaryContainer: AppColors.primarySoft,
        onPrimaryContainer: AppColors.primary,
        secondary: AppColors.accent,
        onSecondary: AppColors.accentInk,
        secondaryContainer: AppColors.primarySoft,
        onSecondaryContainer: AppColors.primary,
        surface: AppColors.background,
        surfaceContainerLowest: AppColors.surface,
        surfaceContainerLow: AppColors.surfaceSubtle,
        onSurface: AppColors.textPrimary,
        onSurfaceVariant: AppColors.textSecondary,
        outline: AppColors.inputBorder,
        outlineVariant: AppColors.border,
        error: AppColors.dangerBorder,
      ),
    );

    final buttonText = TextStyle(
      fontFamily: body,
      fontFamilyFallback: fontFamilyFallback,
      fontSize: isSign ? 16 : 14,
      fontWeight: soft ? FontWeight.w600 : FontWeight.w700,
    );

    return base.copyWith(
      // Opaque Cupertino horizontal slide transitions on all platforms: zero
      // opacity fade, zero transparent ghosting / double-exposure on push & pop.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
          TargetPlatform.fuchsia: CupertinoPageTransitionsBuilder(),
        },
      ),
      splashFactory: InkRipple.splashFactory,
      highlightColor: Colors.transparent,
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: AppColors.textPrimary,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 44),
          foregroundColor: AppColors.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(shape.buttonRadius),
          ),
          textStyle: buttonText,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: headline(18),
      ),
      textTheme: base.textTheme
          .apply(fontFamily: body, fontFamilyFallback: fontFamilyFallback)
          .copyWith(
            headlineMedium: headline(24),
            titleLarge: headline(20),
            titleMedium: TextStyle(
              fontFamily: body,
              fontFamilyFallback: fontFamilyFallback,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              letterSpacing: -0.1,
            ),
            bodyLarge: TextStyle(
              fontFamily: body,
              fontFamilyFallback: fontFamilyFallback,
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
              letterSpacing: soft ? 0 : null,
              height: 1.45,
            ),
            bodyMedium: TextStyle(
              fontFamily: body,
              fontFamilyFallback: fontFamilyFallback,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
              letterSpacing: soft ? 0 : null,
              height: 1.4,
            ),
            bodySmall: TextStyle(
              fontFamily: body,
              fontFamilyFallback: fontFamilyFallback,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
              letterSpacing: soft ? 0 : null,
              height: 1.35,
            ),
          ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(shape.cardRadius),
          side: BorderSide(color: AppColors.cardBorder, width: borderW),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: isSign ? AppColors.surfaceSubtle : AppColors.border,
        thickness: 1,
        space: 1,
      ),
      // One back button on every page, also where the app bar adds its own.
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (context) =>
            const Icon(Icons.arrow_back_rounded, size: 22),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.darkInk,
        contentTextStyle: TextStyle(
          fontFamily: body,
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(shape.buttonRadius),
        ),
        elevation: 0,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(shape.buttonRadius),
          ),
          textStyle: buttonText,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(shape.buttonRadius),
          ),
          textStyle: buttonText,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.textPrimary,
          selectedBackgroundColor: AppColors.primary,
          selectedForegroundColor: AppColors.onPrimary,
          side: BorderSide(color: AppColors.cardBorder, width: borderW),
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          foregroundColor: soft ? AppColors.primary : AppColors.textPrimary,
          backgroundColor: AppColors.tonal,
          side: soft
              ? BorderSide.none
              : BorderSide(
                  color: isSign ? AppColors.darkInk : AppColors.inputBorder,
                  width: borderW,
                ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(shape.buttonRadius),
          ),
          textStyle: buttonText,
        ),
      ),
      chipTheme: ChipThemeData(
        // Chips sit on the page and inside white cards: the fill shows on both.
        backgroundColor: soft ? AppColors.surfaceSubtle : AppColors.surface,
        // Selected chips are filled with the primary ink, like a pressed tab.
        selectedColor: AppColors.primary,
        checkmarkColor: AppColors.onPrimary,
        surfaceTintColor: Colors.transparent,
        side: BorderSide(color: AppColors.cardBorder, width: borderW),
        shape: shape.cardRadius >= 16
            ? const StadiumBorder()
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(shape.buttonRadius),
              ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        labelStyle: TextStyle(
          fontFamily: body,
          fontFamilyFallback: fontFamilyFallback,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
        // Used for the selected state: light text on the filled chip.
        secondaryLabelStyle: TextStyle(
          fontFamily: body,
          fontFamilyFallback: fontFamilyFallback,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: AppColors.onPrimary,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(shape.heroRadius),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: soft ? 66 : 80,
        elevation: 0,
        backgroundColor: isSign ? AppColors.darkInk : AppColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: soft
            ? Colors.transparent
            : isSign
            ? AppColors.accent
            : AppColors.primarySoft,
        indicatorShape: shape.cardRadius >= 16
            ? const StadiumBorder()
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(shape.buttonRadius),
              ),
        iconTheme: WidgetStateProperty<IconThemeData?>.fromMap(<
          WidgetStatesConstraint,
          IconThemeData?
        >{
          WidgetState.selected: IconThemeData(
            size: 26,
            color: isSign ? AppColors.accentInk : AppColors.primary,
          ),
          WidgetState.any: IconThemeData(
            size: 24,
            color: isSign ? AppColors.textOnDarkMuted : AppColors.textSecondary,
          ),
        }),
        labelTextStyle: WidgetStateProperty<TextStyle?>.fromMap(<
          WidgetStatesConstraint,
          TextStyle?
        >{
          WidgetState.selected: TextStyle(
            fontFamily: shape.labelFont,
            fontFamilyFallback: fontFamilyFallback,
            fontSize: 14,
            fontWeight: soft ? FontWeight.w600 : FontWeight.w800,
            color: isSign ? AppColors.accent : AppColors.primary,
          ),
          WidgetState.any: TextStyle(
            fontFamily: shape.labelFont,
            fontFamilyFallback: fontFamilyFallback,
            fontSize: 14,
            fontWeight: soft ? FontWeight.w500 : FontWeight.w600,
            color: isSign ? AppColors.textOnDarkMuted : AppColors.textSecondary,
          ),
        }),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(shape.heroRadius),
          side: borderW > 1
              ? BorderSide(color: AppColors.darkInk, width: borderW)
              : BorderSide.none,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        // Multi-line fields keep label & hint at the top-left, not centred.
        alignLabelWithHint: true,
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(shape.inputRadius),
          borderSide: BorderSide(color: AppColors.inputBorder, width: borderW),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(shape.inputRadius),
          borderSide: BorderSide(color: AppColors.inputBorder, width: borderW),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(shape.inputRadius),
          borderSide: BorderSide(color: AppColors.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(shape.inputRadius),
          borderSide: BorderSide(color: AppColors.dangerBorder, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(shape.inputRadius),
          borderSide: BorderSide(color: AppColors.dangerBorder, width: 2),
        ),
        errorStyle: TextStyle(
          fontFamily: body,
          fontFamilyFallback: fontFamilyFallback,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AppColors.dangerText,
        ),
      ),
    );
  }
}

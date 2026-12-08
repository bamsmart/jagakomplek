import 'package:flutter/material.dart';

/// Design tokens extracted from `docs/desain/screens/*.dc.html` and elevated
/// with multi-layer depth, tabular numerals, and expressive M3 surfaces.
final class AppColors {
  const AppColors._();

  static const Color background = Color(0xFFF5F6F2);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFEEF1EF);

  static const Color brandGreen = Color(0xFF1B5E47);
  static const Color brandGreenDeep = Color(0xFF144836);
  static const Color brandGreenSoft = Color(0xFFE3EFEA);
  static const Color brandGreenTint = Color(0xFFCFE5DC);

  static const Color darkInk = Color(0xFF14201B);
  static const Color darkInkElevated = Color(0xFF1E2D27);
  static const Color darkSurfaceSecondary = Color(0xFF26322D);
  static const Color darkBorder = Color(0xFF33403B);
  static const Color textSecondary = Color(0xFF4F5C56);
  static const Color textMuted = Color(0xFF9AA6A0);
  static const Color textOnDarkMuted = Color(0xFFB8C4BF);

  static const Color border = Color(0xFFE3E7E3);
  static const Color inputBorder = Color(0xFFC4CDC8);

  static const Color accentGold = Color(0xFFF2B544);
  static const Color accentGoldInk = Color(0xFF2A1D05);

  static const Color successBg = Color(0xFFDDF0E6);
  static const Color successBorder = Color(0xFF2E7D5B);
  static const Color successText = Color(0xFF1E6B4C);
  static const Color onlineDot = Color(0xFF4ADE80);

  static const Color warningBg = Color(0xFFFFF1D6);
  static const Color warningBorder = Color(0xFFB7791F);
  static const Color warningText = Color(0xFF7A4A0A);

  static const Color dangerCard = Color(0xFF8F1F17);
  static const Color dangerCardDeep = Color(0xFF6F1610);
  static const Color dangerBg = Color(0xFFFDE5DF);
  static const Color dangerSurface = Color(0xFFFDECEA);
  static const Color dangerBorderSoft = Color(0xFFF0B4AE);
  static const Color dangerBorder = Color(0xFFB42318);
  static const Color dangerText = Color(0xFF912018);
  static const Color dangerOnCardMuted = Color(0xFFFBD9D3);
  static const Color dangerPillBg = Color(0xFFFFE7DC);
  static const Color dangerPillText = Color(0xFF9A2F0B);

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

  static const double cardRadius = 20;
  static const double heroRadius = 24;
  static const double buttonRadius = 16;

  static const double mobileMaxContentWidth = 480;
  static const double adminMaxContentWidth = 1180;
  static const double wideBreakpoint = 840;
}

/// Brand-tinted multi-layer shadows matching `.dc.html` elevation specs.
final class AppShadows {
  const AppShadows._();

  static const List<BoxShadow> card = <BoxShadow>[
    BoxShadow(color: Color(0x0D143C2D), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(
      color: Color(0x1E143C2D),
      blurRadius: 24,
      spreadRadius: -14,
      offset: Offset(0, 10),
    ),
  ];

  static const List<BoxShadow> heroCrimson = <BoxShadow>[
    BoxShadow(
      color: Color(0x528F1F17),
      blurRadius: 26,
      spreadRadius: -10,
      offset: Offset(0, 14),
    ),
  ];

  static const List<BoxShadow> heroGreen = <BoxShadow>[
    BoxShadow(
      color: Color(0x521B5E47),
      blurRadius: 24,
      spreadRadius: -10,
      offset: Offset(0, 12),
    ),
  ];

  static const List<BoxShadow> heroAmber = <BoxShadow>[
    BoxShadow(
      color: Color(0x47B7791F),
      blurRadius: 24,
      spreadRadius: -10,
      offset: Offset(0, 12),
    ),
  ];

  static const List<BoxShadow> heroDark = <BoxShadow>[
    BoxShadow(
      color: Color(0x3D14201B),
      blurRadius: 26,
      spreadRadius: -10,
      offset: Offset(0, 12),
    ),
  ];
}

final class AppTypography {
  const AppTypography._();

  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static TextStyle displayAmount({
    Color color = Colors.white,
    double fontSize = 32,
  }) {
    return TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      color: color,
      letterSpacing: -0.6,
      height: 1.1,
      fontFeatures: tabular,
    );
  }

  static TextStyle kpiValue({
    Color color = AppColors.darkInk,
    double fontSize = 26,
  }) {
    return TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      color: color,
      letterSpacing: -0.4,
      height: 1.15,
      fontFeatures: tabular,
    );
  }

  static const TextStyle overline = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.6,
    color: AppColors.textSecondary,
  );
}

/// Reusable semantic button styles across Jaga Komplek.
final class AppButtonStyles {
  const AppButtonStyles._();

  /// Soft pink-red tinted outlined button with red text for negative /
  /// destructive actions (e.g. "Tolak", "Tetap dipotong", "Batalkan").
  static ButtonStyle destructiveOutlined() {
    return OutlinedButton.styleFrom(
      minimumSize: const Size(0, 48),
      foregroundColor: AppColors.dangerText,
      backgroundColor: AppColors.dangerSurface,
      side: const BorderSide(color: AppColors.dangerBorder, width: 1.4),
      overlayColor: AppColors.dangerBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
      ),
      textStyle: const TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontFamilyFallback: AppTheme.fontFamilyFallback,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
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
      textStyle: const TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontFamilyFallback: AppTheme.fontFamilyFallback,
        fontSize: 14,
        fontWeight: FontWeight.w800,
      ),
    );
  }

  /// Compact red text button for inline destructive actions (e.g. "Hapus foto").
  static ButtonStyle destructiveText() {
    return TextButton.styleFrom(
      minimumSize: const Size(0, 44),
      foregroundColor: AppColors.dangerText,
      overlayColor: AppColors.dangerSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontFamilyFallback: AppTheme.fontFamilyFallback,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

final class AppTheme {
  const AppTheme._();

  static const String fontFamily = 'Plus Jakarta Sans';
  static const List<String> fontFamilyFallback = _fontFallback;

  static const List<String> _fontFallback = <String>[
    'Plus Jakarta Sans',
    'SF Pro Text',
    'Inter',
    'Roboto',
  ];

  static ThemeData buildTheme() {
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: 'Plus Jakarta Sans',
      fontFamilyFallback: _fontFallback,
      scaffoldBackgroundColor: AppColors.background,
      colorScheme: const ColorScheme.light(
        primary: AppColors.brandGreen,
        primaryContainer: AppColors.brandGreenSoft,
        onPrimaryContainer: AppColors.brandGreen,
        secondary: AppColors.accentGold,
        onSecondary: AppColors.accentGoldInk,
        secondaryContainer: AppColors.brandGreenSoft,
        onSecondaryContainer: AppColors.brandGreen,
        surfaceContainerLowest: AppColors.surface,
        surfaceContainerLow: AppColors.surfaceSubtle,
        onSurface: AppColors.darkInk,
        onSurfaceVariant: AppColors.textSecondary,
        outline: AppColors.inputBorder,
        outlineVariant: AppColors.border,
        error: AppColors.dangerBorder,
      ),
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
          foregroundColor: AppColors.darkInk,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 44),
          foregroundColor: AppColors.brandGreen,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontFamilyFallback: AppTheme.fontFamilyFallback,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.darkInk,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Plus Jakarta Sans',
          fontFamilyFallback: _fontFallback,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: AppColors.darkInk,
          letterSpacing: -0.3,
        ),
      ),
      textTheme: base.textTheme
          .copyWith(
            headlineMedium: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: AppColors.darkInk,
              letterSpacing: -0.4,
            ),
            titleLarge: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.darkInk,
              letterSpacing: -0.3,
            ),
            titleMedium: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.darkInk,
              letterSpacing: -0.1,
            ),
            bodyLarge: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: AppColors.darkInk,
              height: 1.45,
            ),
            bodyMedium: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: AppColors.darkInk,
              height: 1.4,
            ),
            bodySmall: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          )
          .apply(
            fontFamily: 'Plus Jakarta Sans',
            fontFamilyFallback: _fontFallback,
          ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
          side: const BorderSide(color: AppColors.border),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.surfaceSubtle,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.darkInk,
        contentTextStyle: const TextStyle(
          fontFamily: AppTheme.fontFamily,
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 4,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
          ),
          textStyle: const TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontFamilyFallback: AppTheme.fontFamilyFallback,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          foregroundColor: AppColors.darkInk,
          backgroundColor: AppColors.surface,
          side: const BorderSide(color: AppColors.inputBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
          ),
          textStyle: const TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontFamilyFallback: AppTheme.fontFamilyFallback,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      chipTheme: const ChipThemeData(
        backgroundColor: AppColors.surface,
        selectedColor: AppColors.brandGreenSoft,
        checkmarkColor: AppColors.brandGreen,
        surfaceTintColor: Colors.transparent,
        side: BorderSide(color: AppColors.border),
        shape: StadiumBorder(),
        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        labelStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AppColors.darkInk,
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: AppColors.brandGreen,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        height: 72,
        elevation: 0,
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppColors.brandGreenSoft,
        indicatorShape: StadiumBorder(),
        iconTheme: WidgetStateProperty<IconThemeData?>.fromMap(
          <WidgetStatesConstraint, IconThemeData?>{
            WidgetState.selected: IconThemeData(
              size: 26,
              color: AppColors.brandGreen,
            ),
            WidgetState.any: IconThemeData(
              size: 24,
              color: AppColors.textSecondary,
            ),
          },
        ),
        labelTextStyle: WidgetStateProperty<TextStyle?>.fromMap(
          <WidgetStatesConstraint, TextStyle?>{
            WidgetState.selected: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.brandGreen,
            ),
            WidgetState.any: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          },
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.inputBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.inputBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.brandGreen, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(
            color: AppColors.dangerBorder,
            width: 1.5,
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.dangerBorder, width: 2),
        ),
        errorStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.dangerText,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

enum SemanticTone { success, warning, danger, neutral }

/// Accessible status pill always pairing Color + Icon + Label (never color alone).
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
    this.showIcon = true,
    this.strong = false,
  });

  /// Bright red for the one thing on a page that must not be missed. White on
  /// it reads at 4.5:1.
  static const Color alarm = Color(0xFFD9202A);

  final String label;
  final SemanticTone tone;
  final IconData? icon;

  /// Plain text chip ("Utama", "80%") without the leading status glyph.
  final bool showIcon;

  /// A danger pill in white on [alarm] instead of the theme's soft red.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final loud = strong && tone == SemanticTone.danger;
    final (Color bg, Color fg, IconData defaultIcon) = switch (tone) {
      SemanticTone.danger when loud => (alarm, Colors.white, Icons.cancel),
      SemanticTone.success => (
        AppColors.successBg,
        AppColors.successText,
        Icons.check_circle_outline,
      ),
      SemanticTone.warning => (
        AppColors.warningBg,
        AppColors.warningText,
        Icons.schedule,
      ),
      SemanticTone.danger => (
        AppColors.dangerPillBg,
        AppColors.dangerPillText,
        Icons.error_outline,
      ),
      SemanticTone.neutral => (
        AppColors.surfaceSubtle,
        AppColors.textSecondary,
        Icons.info_outline,
      ),
    };

    final style = AppThemeController.instance.shape.pillStyle;
    final caps = style == PillStyle.stamp || style == PillStyle.solid;
    final text = Text(
      AppTypography.label(label),
      style: TextStyle(
        fontFamily: caps ? AppTypography.labelFont : null,
        // P2.3: minimal 14 px agar status Lunas/Belum terbaca lansia.
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: fg,
        letterSpacing: caps ? 0.4 : -0.1,
        height: 1.1,
      ),
    );

    switch (style) {
      case PillStyle.stamp:
        // Rubber stamp: outlined, slightly rotated, no icon fill.
        final stampColor = switch (tone) {
          SemanticTone.success => AppColors.successBorder,
          SemanticTone.warning => AppColors.warningBorder,
          SemanticTone.danger => AppColors.dangerBorder,
          SemanticTone.neutral => AppColors.textSecondary,
        };
        final ink = loud ? Colors.white : stampColor;
        return Transform.rotate(
          angle: tone == SemanticTone.success ? -0.05 : 0.05,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            // Paper fill keeps the stamp legible on dark cards too.
            decoration: BoxDecoration(
              color: loud ? alarm : AppColors.surface,
              border: Border.all(color: loud ? alarm : stampColor, width: 1.4),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (showIcon) ...<Widget>[
                  Icon(icon ?? defaultIcon, size: 12, color: ink),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: ink),
                    child: Text(
                      AppTypography.label(label),
                      style: TextStyle(
                        fontFamily: AppThemeController.instance.shape.monoFont,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        letterSpacing: 0.2,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      case PillStyle.solid:
        // Sign plates: strong fill, high-contrast caps.
        final (Color plate, Color ink) = switch (tone) {
          SemanticTone.success => (AppColors.successBorder, Colors.white),
          SemanticTone.warning => (AppColors.accent, AppColors.accentInk),
          SemanticTone.danger => (
            loud ? alarm : AppColors.dangerBorder,
            Colors.white,
          ),
          SemanticTone.neutral => (
            AppColors.surfaceSubtle,
            AppColors.textPrimary,
          ),
        };
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: plate,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (showIcon) ...<Widget>[
                Icon(icon ?? defaultIcon, size: 14, color: ink),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: ink),
                  child: Text(
                    AppTypography.label(label),
                    style: text.style!.copyWith(color: ink),
                  ),
                ),
              ),
            ],
          ),
        );
      case PillStyle.tag:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppColors.cardBorder, width: 1.3),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (showIcon) ...<Widget>[
                Icon(icon ?? defaultIcon, size: 14, color: fg),
                const SizedBox(width: 5),
              ],
              Flexible(child: text),
            ],
          ),
        );
      case PillStyle.soft:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppSpacing.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (showIcon) ...<Widget>[
                Icon(icon ?? defaultIcon, size: 13, color: fg),
                const SizedBox(width: 5),
              ],
              Flexible(child: text),
            ],
          ),
        );
    }
  }
}

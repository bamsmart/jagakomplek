import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_signature.dart';

/// Dark summary card at the top of a page (Tagihan, Kas, Status rumah), with
/// the theme's brand motif behind the content.
class AppDarkHero extends StatelessWidget {
  const AppDarkHero({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 20),
    this.dots = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Use the soft dot field instead of the kawung rings (Kas komplek).
  final bool dots;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.darkInk,
        borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
        boxShadow: AppShadows.hero,
      ),
      child: Stack(
        children: <Widget>[
          if (dots) const HeroMotif() else const BrandRingsMotif(),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// Small accent label set above the big line of a dark hero.
class HeroOverline extends StatelessWidget {
  const HeroOverline(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: AppTypography.labelFont,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.accent,
      ),
    );
  }
}

/// Thin rounded progress bar (gold on the dark hero by default).
class AppProgressBar extends StatelessWidget {
  const AppProgressBar({
    super.key,
    required this.value,
    this.color,
    this.trackColor,
    this.height = 8,
  });

  final double value;
  final Color? color;
  final Color? trackColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(color: trackColor ?? AppColors.darkSurfaceSecondary),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value.clamp(0.0, 1.0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color ?? AppColors.accent,
                  borderRadius: BorderRadius.circular(height),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Outlined pill used in page headers ("Riwayat") and for quiet actions.
class AppPillButton extends StatelessWidget {
  const AppPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.filled = false,
    this.trailingIcon,
  });

  final String label;
  final IconData? icon;
  final IconData? trailingIcon;
  final VoidCallback? onPressed;

  /// Filled with the primary colour ("Lapor baru") instead of outlined.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? AppColors.onPrimary : AppColors.textPrimary;
    final radius = BorderRadius.circular(AppSpacing.buttonRadius);
    return Material(
      color: filled ? AppColors.primary : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: filled
            ? BorderSide.none
            : BorderSide(color: AppColors.border, width: 1.2),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onPressed == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onPressed!();
              },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  Icon(icon, size: 18, color: fg),
                  const SizedBox(width: 8),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: AppTypography.labelFont,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                if (trailingIcon != null) ...<Widget>[
                  const SizedBox(width: 6),
                  Icon(trailingIcon, size: 16, color: fg),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Grey chip with a monospace label: house numbers and number plates.
class MonoTag extends StatelessWidget {
  const MonoTag(this.text, {super.key, this.fontSize = 12.5});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppSpacing.r(8)),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: AppTypography.mono(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }
}

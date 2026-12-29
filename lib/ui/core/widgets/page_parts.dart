import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_signature.dart';

/// Dark summary card at the top of a page (Tagihan, Kas, Status rumah), with
/// the theme's brand motif behind the content.
class AppDarkHero extends StatelessWidget {
  const AppDarkHero({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 18),
    this.dots = false,
    this.motif = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Use the soft dot field instead of the kawung rings (Kas komplek).
  final bool dots;

  /// Off when the content would cover the theme's motif.
  final bool motif;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
        border: AppSpacing.inkOutline,
        boxShadow: AppShadows.hero,
      ),
      child: Stack(
        children: <Widget>[
          if (motif)
            if (dots)
              const HeroMotif(onDark: true)
            else
              const BrandRingsMotif(),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// First card of a resident tab page. White, on top of the header band, in the
/// Kawung family; the theme's dark panel elsewhere. Write on it with the
/// `AppColors.summary…` inks.
class AppSummaryCard extends StatelessWidget {
  const AppSummaryCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 18),
    this.motif = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// See [AppDarkHero.motif].
  final bool motif;

  @override
  Widget build(BuildContext context) {
    if (!AppThemeController.instance.variant.isKawungFamily) {
      return AppDarkHero(padding: padding, motif: motif, child: child);
    }
    return AppSurfaceCard(
      padding: padding,
      borderRadius: AppSpacing.heroRadius,
      shadows: AppShadows.hero,
      child: child,
    );
  }
}

/// The coloured band behind the header of the resident tab pages. The page
/// title (or greeting) sits on it and the first card overlaps its lower edge.
abstract final class HeaderBand {
  static const double radius = 28;

  /// How far the band reaches behind the first card.
  static const double tail = 48;

  /// Phones only: beside the side navigation of a tablet a narrow band in the
  /// middle of the page would look like a stray box.
  static bool isActive(BuildContext context) =>
      AppThemeController.instance.variant.isKawungFamily &&
      MediaQuery.sizeOf(context).width < AppSpacing.tabletBreakpoint;

  /// Height of the app bar of a resident tab page, below the status bar.
  static double toolbarHeight(BuildContext context) => adaptiveToolbarHeight(
    MediaQuery.textScalerOf(context),
    base: 60,
    fontSize: 20,
  );

  static const BorderRadius bottomRadius = BorderRadius.vertical(
    bottom: Radius.circular(radius),
  );
}

/// Puts [child], the first card of a page with 16 px side padding, over the
/// lower edge of the [HeaderBand]. Pages without an app bar pass their own
/// [header], which then sits on the band too. With [standsOnCard] the header
/// belongs below an app bar and its lower edge touches the card.
class HeaderBandOverlap extends StatelessWidget {
  const HeaderBandOverlap({
    super.key,
    required this.child,
    this.header,
    this.standsOnCard = false,
  });

  final Widget child;
  final Widget? header;
  final bool standsOnCard;

  @override
  Widget build(BuildContext context) {
    final onBand = HeaderBand.isActive(context);
    final top = header == null
        ? SizedBox(height: onBand ? 4 : 0)
        : Padding(
            padding: standsOnCard
                ? EdgeInsets.only(top: onBand ? 4 : 0)
                : EdgeInsets.only(top: onBand ? 8 : 12, bottom: 16),
            child: header,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (onBand)
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              // Fills the gap when the page is pulled down past its top.
              Positioned(
                top: -400,
                left: -16,
                right: -16,
                height: 401,
                child: ColoredBox(color: AppColors.panel),
              ),
              // Reaches below the header; the card is painted over it.
              Positioned(
                top: 0,
                left: -16,
                right: -16,
                bottom: -HeaderBand.tail,
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: AppColors.panel,
                    borderRadius: HeaderBand.bottomRadius,
                  ),
                  child: Stack(
                    children: <Widget>[
                      BrandRingsMotif.headerBand(
                        bandTop: header == null || standsOnCard
                            ? -HeaderBand.toolbarHeight(context)
                            : 0,
                      ),
                    ],
                  ),
                ),
              ),
              top,
            ],
          )
        else
          top,
        child,
      ],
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
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: AppColors.panelAccent,
      ),
    );
  }
}

/// Progress counted in things, not percent: one lit cell per paid house or
/// month. Falls back to one solid bar when the cells would get too thin to
/// tell apart (a complex with hundreds of houses, or a very narrow card).
class AppCellMeter extends StatelessWidget {
  const AppCellMeter({
    super.key,
    required this.count,
    required this.total,
    this.color,
    this.trackColor,
    this.height = 10,
  });

  final int count;
  final int total;
  final Color? color;
  final Color? trackColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final target = total <= 0 ? 0.0 : (count / total).clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      duration: AppMotion.reduced(context)
          ? Duration.zero
          : const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      tween: Tween<double>(begin: 0, end: target),
      builder: (context, value, _) => CustomPaint(
        size: Size(double.infinity, height),
        painter: _CellMeterPainter(
          value: value,
          total: total,
          color: color ?? AppColors.panelAccent,
          track: trackColor ?? AppColors.panelTrack,
        ),
      ),
    );
  }
}

class _CellMeterPainter extends CustomPainter {
  const _CellMeterPainter({
    required this.value,
    required this.total,
    required this.color,
    required this.track,
  });

  final double value;
  final int total;
  final Color color;
  final Color track;

  static const double _gap = 3;
  static const double _minCell = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final on = Paint()..color = color;
    final off = Paint()..color = track;
    final cell = total <= 0 ? 0.0 : (size.width + _gap) / total - _gap;
    if (cell < _minCell) {
      final r = Radius.circular(size.height / 2);
      canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), off);
      if (value > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Offset.zero & Size(size.width * value, size.height),
            r,
          ),
          on,
        );
      }
      return;
    }
    final r = Radius.circular(math.min(cell / 2, 2.5));
    final lit = (value * total).round();
    for (var i = 0; i < total; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * (cell + _gap), 0, cell, size.height),
          r,
        ),
        i < lit ? on : off,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CellMeterPainter old) =>
      old.value != value ||
      old.total != total ||
      old.color != color ||
      old.track != track;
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
            ColoredBox(color: trackColor ?? AppColors.panelTrack),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value.clamp(0.0, 1.0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color ?? AppColors.panelAccent,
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
    this.iconOnly = false,
  }) : assert(!iconOnly || icon != null, 'iconOnly butuh icon');

  final String label;
  final IconData? icon;
  final IconData? trailingIcon;
  final VoidCallback? onPressed;

  /// A square with just [icon]. [label] stays as the tooltip and for screen
  /// readers.
  final bool iconOnly;

  /// Filled with the primary colour ("Lapor baru") instead of outlined.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? AppColors.onAction : AppColors.textPrimary;
    final radius = BorderRadius.circular(AppSpacing.buttonRadius);
    final button = Material(
      color: filled ? AppColors.action : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: filled && AppSpacing.inkOutline == null
            ? BorderSide.none
            : BorderSide(color: AppColors.controlBorder, width: 1.2),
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
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: iconOnly
              ? Icon(icon, size: 22, color: fg)
              : Padding(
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
    if (!iconOnly) return button;
    return Center(
      child: Tooltip(
        message: label,
        child: Semantics(button: true, child: button),
      ),
    );
  }
}

/// Grey chip with a monospace label: house numbers and number plates.
class MonoTag extends StatelessWidget {
  const MonoTag(this.text, {super.key, this.fontSize = 14});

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

/// One option in an [AppFilterChips] row.
class AppFilterOption<T> {
  const AppFilterOption(this.value, this.label);

  final T value;
  final String label;
}

/// Row of pill filters ("Semua (2)", "Diproses (1)"). The selected pill is
/// filled with the primary colour and carries a check mark.
class AppFilterChips<T> extends StatelessWidget {
  const AppFilterChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<AppFilterOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final o in options)
          _FilterPill(
            label: o.label,
            selected: o.value == selected,
            onTap: () => onSelected(o.value),
          ),
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.onAction : AppColors.textSecondary;
    final radius = BorderRadius.circular(AppSpacing.buttonRadius);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.action : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: selected && AppSpacing.inkOutline == null
              ? BorderSide.none
              : BorderSide(color: AppColors.controlBorder),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (selected) ...<Widget>[
                    Icon(Icons.check_rounded, size: 16, color: fg),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: AppTypography.labelFont,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: fg,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Navy pill floating action button ("Lapor baru").
class AppPillFab extends StatelessWidget {
  const AppPillFab({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppSpacing.buttonRadius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: AppShadows.hero,
      ),
      child: Material(
        color: AppColors.action,
        shape: AppSpacing.buttonShape,
        child: InkWell(
          borderRadius: radius,
          onTap: () {
            HapticFeedback.selectionClick();
            onPressed();
          },
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(icon, size: 20, color: AppColors.onAction),
                  const SizedBox(width: 10),
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: AppTypography.labelFont,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.onAction,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

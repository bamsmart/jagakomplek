import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

/// House number chip set beside the family name, in the language of the
/// active theme: a nila tag (Kawung), an ink-ruled box (Buku Kas) or a
/// road-sign plate (Papan Pos).
class HouseBadge extends StatelessWidget {
  const HouseBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final variant = AppThemeController.instance.variant;
    final (Color bg, Color ink, Color? line, double radius) = switch (variant) {
      AppThemeVariant.kawung || AppThemeVariant.hijau => (
        AppColors.tertiarySoft,
        AppColors.tertiary,
        null,
        8.0,
      ),
      AppThemeVariant.bukuKas => (
        AppColors.surface,
        AppColors.darkInk,
        AppColors.darkInk,
        AppSpacing.buttonRadius,
      ),
      AppThemeVariant.papanPos => (
        AppColors.darkInk,
        AppColors.accent,
        null,
        4.0,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: line == null ? null : Border.all(color: line),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontFamily: AppThemeController.instance.shape.monoFont,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: ink,
          height: 1.1,
        ),
      ),
    );
  }
}

/// Decorative layer for hero cards. Place it first in a [Stack] that fills
/// the card; it never takes taps.
class HeroMotif extends StatelessWidget {
  const HeroMotif({super.key});

  @override
  Widget build(BuildContext context) {
    final variant = AppThemeController.instance.variant;
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(
          painter: switch (variant) {
            AppThemeVariant.kawung ||
            AppThemeVariant.hijau => _KawungFieldPainter(AppColors.motif),
            AppThemeVariant.bukuKas => _LedgerPainter(
              AppColors.darkInk.withAlpha(20),
            ),
            AppThemeVariant.papanPos => _HazardPainter(AppColors.motif),
          },
        ),
      ),
    );
  }
}

/// Soft light from the top-right corner, so a kawung panel has depth instead
/// of one flat fill. A pale tint at low alpha works on the nila, paid and pending
/// panels alike.
void _paintCornerGlow(Canvas canvas, Size size, Color color) {
  final rect = Offset.zero & size;
  canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(
        center: Alignment.topRight,
        radius: 1.1,
        colors: <Color>[color.withAlpha(56), color.withAlpha(0)],
      ).createShader(rect),
  );
}

/// Kawung reduced to its essence: a loose grid of soft round "seeds" in the
/// top-right corner of the hero, fading out towards the text.
class _KawungFieldPainter extends CustomPainter {
  _KawungFieldPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    _paintCornerGlow(canvas, size, color);
    const cell = 44.0;
    const radius = 17.0;
    // Alpha by diagonal distance from the corner.
    const fade = <int>[44, 35, 25, 14];
    for (var row = 0; row < fade.length; row++) {
      for (var col = 0; col < fade.length - row; col++) {
        canvas.drawCircle(
          Offset(size.width - 22 - col * cell, 18 + row * cell),
          radius,
          Paint()..color = color.withAlpha(fade[row + col]),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _KawungFieldPainter old) => old.color != color;
}

class _HazardPainter extends CustomPainter {
  _HazardPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const band = 8.0;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, band));
    final paint = Paint()..color = color;
    const stripe = 10.0;
    for (var x = -band; x < size.width + band; x += stripe * 2) {
      final path = Path()
        ..moveTo(x, band)
        ..lineTo(x + band, 0)
        ..lineTo(x + band + stripe, 0)
        ..lineTo(x + stripe, band)
        ..close();
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HazardPainter old) => old.color != color;
}

class _LedgerPainter extends CustomPainter {
  _LedgerPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    // Faint horizontal ledger rules every 28px, like a cash book page.
    for (var y = 28.0; y < size.height; y += 28) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    // Double red-ish margin rule on the left.
    final margin = Paint()
      ..color = color.withValues(alpha: math.min(1, color.a * 2))
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(7, 0), Offset(7, size.height), margin);
    canvas.drawLine(const Offset(10, 0), Offset(10, size.height), margin);
  }

  @override
  bool shouldRepaint(covariant _LedgerPainter old) => old.color != color;
}

/// Brand layer for the dark welcome / check-in cards: a kawung flower drawn
/// as four overlapping rings in the top-right corner (Kawung). The other
/// themes keep their own hero motif.
class BrandRingsMotif extends StatelessWidget {
  const BrandRingsMotif({super.key});

  @override
  Widget build(BuildContext context) {
    if (!AppThemeController.instance.variant.isKawungFamily) {
      return const HeroMotif();
    }
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(painter: _RingsPainter(AppColors.motif)),
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    _paintCornerGlow(canvas, size, color);
    final paint = Paint()
      ..color = color.withAlpha(70)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    // Slim panels crop the flower instead of shrinking it to a dot.
    final r = (size.height * 0.42).clamp(44.0, 64.0);
    final c = Offset(size.width - r * 0.9, r * 0.95);
    // Four petals of the kawung flower, plus the outer ring that holds them.
    for (final d in <Offset>[
      Offset(0, -r * 0.5),
      Offset(r * 0.5, 0),
      Offset(0, r * 0.5),
      Offset(-r * 0.5, 0),
    ]) {
      canvas.drawCircle(c + d, r * 0.5, paint);
    }
    canvas.drawCircle(c, r, paint);
    canvas.drawCircle(c, r * 1.45, paint);
  }

  @override
  bool shouldRepaint(covariant _RingsPainter old) => old.color != color;
}

/// A rounded box with a dashed outline, used as a "drop / capture here" area.
class DashedOutlineBox extends StatelessWidget {
  const DashedOutlineBox({
    super.key,
    required this.child,
    this.color,
    this.background,
    this.radius = 18,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final Color? color;
  final Color? background;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _DashedRRectPainter(
        color: color ?? AppColors.inputBorder,
        radius: AppSpacing.r(radius),
      ),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: background ?? AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppSpacing.r(radius)),
        ),
        child: child,
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  _DashedRRectPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.7),
          Radius.circular(radius),
        ),
      );
    const dash = 6.0;
    const gap = 5.0;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + dash), paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter old) =>
      old.color != color || old.radius != radius;
}

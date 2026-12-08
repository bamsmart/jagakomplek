import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

/// House number drawn in the language of the active theme:
/// a little house (Kawung), an ink-ruled ledger box (Buku Kas) or a road-sign
/// plate (Papan Pos).
class HouseBadge extends StatelessWidget {
  const HouseBadge({super.key, required this.label, this.size = 44});

  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final variant = AppThemeController.instance.variant;
    switch (variant) {
      case AppThemeVariant.kawung:
        return SizedBox(
          width: size,
          height: size * 1.08,
          child: ClipPath(
            clipper: _HouseClipper(),
            child: ColoredBox(
              color: AppColors.warningBorder,
              child: Align(
                alignment: const Alignment(0, 0.62),
                child: _label(Colors.white, size * 0.27),
              ),
            ),
          ),
        );
      case AppThemeVariant.bukuKas:
        return Container(
          constraints: BoxConstraints(minWidth: size, minHeight: size),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.darkInk),
            borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
          ),
          child: _label(AppColors.darkInk, size * 0.27),
        );
      case AppThemeVariant.papanPos:
        return Container(
          constraints: BoxConstraints(minWidth: size, minHeight: size),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.darkInk,
            borderRadius: BorderRadius.circular(4),
          ),
          child: _label(AppColors.accent, size * 0.36),
        );
    }
  }

  Widget _label(Color color, double fontSize) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontFamily: AppTypography.labelFont,
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          color: color,
          letterSpacing: 0,
          height: 1,
        ),
      ),
    );
  }
}

class _HouseClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final roof = size.height * 0.34;
    return Path()
      ..moveTo(size.width / 2, 0)
      ..lineTo(size.width, roof)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..lineTo(0, roof)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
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
            AppThemeVariant.kawung => _KawungFieldPainter(AppColors.motif),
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

/// One kawung flower: four petals around a center, filled clockwise from top
/// as [filled] goes 0..4. Used as a "progress" glyph in the Kawung theme.
class KawungGlyph extends StatelessWidget {
  const KawungGlyph({
    super.key,
    this.size = 32,
    this.filled = 4,
    this.color,
    this.emptyColor,
  });

  final double size;
  final int filled;
  final Color? color;
  final Color? emptyColor;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _KawungGlyphPainter(
        filled: filled,
        color: color ?? AppColors.successBorder,
        emptyColor: emptyColor ?? AppColors.surfaceSubtle,
      ),
    );
  }
}

void _paintKawung(Canvas canvas, Offset c, double r, List<Paint> petals) {
  // Petal order: top, right, bottom, left.
  final long = r * 0.48;
  final short = r * 0.38;
  final rects = <Rect>[
    Rect.fromCenter(
      center: c.translate(0, -r * 0.5),
      width: short * 2,
      height: long * 2,
    ),
    Rect.fromCenter(
      center: c.translate(r * 0.5, 0),
      width: long * 2,
      height: short * 2,
    ),
    Rect.fromCenter(
      center: c.translate(0, r * 0.5),
      width: short * 2,
      height: long * 2,
    ),
    Rect.fromCenter(
      center: c.translate(-r * 0.5, 0),
      width: long * 2,
      height: short * 2,
    ),
  ];
  for (var i = 0; i < 4; i++) {
    canvas.drawOval(rects[i], petals[i]);
  }
}

class _KawungGlyphPainter extends CustomPainter {
  _KawungGlyphPainter({
    required this.filled,
    required this.color,
    required this.emptyColor,
  });

  final int filled;
  final Color color;
  final Color emptyColor;

  @override
  void paint(Canvas canvas, Size size) {
    final on = Paint()..color = color;
    final off = Paint()..color = emptyColor;
    _paintKawung(
      canvas,
      size.center(Offset.zero),
      size.shortestSide / 2,
      List<Paint>.generate(4, (i) => i < filled ? on : off),
    );
  }

  @override
  bool shouldRepaint(covariant _KawungGlyphPainter old) =>
      old.filled != filled ||
      old.color != color ||
      old.emptyColor != emptyColor;
}

class _KawungFieldPainter extends CustomPainter {
  _KawungFieldPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color.withAlpha(40);
    const cell = 30.0;
    final petals = List<Paint>.filled(4, paint);
    // A small field of kawung in the top-right corner only, fading out.
    final cols = (size.width * 0.45 / cell).ceil();
    final rows = (size.height * 0.55 / cell).ceil();
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        if (col + row > cols - 1) continue;
        final cx = size.width - cell / 2 - col * cell + cell * 0.25;
        final cy = cell / 2 + row * cell - cell * 0.25;
        _paintKawung(canvas, Offset(cx, cy), cell * 0.36, petals);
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
    canvas.drawLine(const Offset(14, 0), Offset(14, size.height), margin);
    canvas.drawLine(const Offset(17, 0), Offset(17, size.height), margin);
  }

  @override
  bool shouldRepaint(covariant _LedgerPainter old) => old.color != color;
}

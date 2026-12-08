import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

/// House number chip set beside the family name, in the language of the
/// active theme: a soga pill (Kawung), an ink-ruled box (Buku Kas) or a
/// road-sign plate (Papan Pos).
class HouseBadge extends StatelessWidget {
  const HouseBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final variant = AppThemeController.instance.variant;
    final (Color bg, Color ink, Color? line, double radius) = switch (variant) {
      AppThemeVariant.kawung => (
        AppColors.tertiarySoft,
        AppColors.tertiary,
        null,
        999.0,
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
          fontSize: 12,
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

/// Kawung reduced to its essence: a loose grid of soft round "seeds" in the
/// top-right corner of the hero, thinning out towards the text.
class _KawungFieldPainter extends CustomPainter {
  _KawungFieldPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color.withAlpha(22);
    const cell = 44.0;
    const radius = 17.0;
    const cols = 3;
    const rows = 3;
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        // Drop the seeds nearest the copy so the field fades diagonally.
        if (col == cols - 1 && row == rows - 1) continue;
        final cx = size.width - 22 - col * cell;
        final cy = 18 + row * cell;
        canvas.drawCircle(Offset(cx, cy), radius, paint);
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

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

/// House number chip set beside the family name, in the language of the
/// active theme: a nila tag (Kawung), a paper tag (Buku Kas) or a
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
        AppColors.tertiarySoft,
        AppColors.darkInk,
        null,
        AppSpacing.buttonRadius,
      ),
      AppThemeVariant.papanPos => (
        AppColors.darkInk,
        AppColors.accent,
        null,
        8.0,
      ),
      AppThemeVariant.ceria => (
        AppColors.tertiarySoft,
        AppColors.tertiary,
        AppColors.cardBorder,
        7.0,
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
  const HeroMotif({super.key, this.onDark = false});

  /// Set on dark panels: Buku Kas then rules them in pale ink, because its
  /// home hero is a paper sheet and the default ink would vanish.
  final bool onDark;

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
              rule: onDark
                  ? AppColors.textOnDarkMuted.withAlpha(30)
                  : AppColors.darkInk.withAlpha(18),
              margin: onDark
                  ? AppColors.accent.withAlpha(110)
                  : AppColors.dangerBorder.withAlpha(90),
              glow: AppColors.motif.withAlpha(onDark ? 40 : 46),
            ),
            AppThemeVariant.papanPos => _HazardPainter(AppColors.motif),
            AppThemeVariant.ceria => _CloudPainter(
              fill: AppColors.motif,
              ink: AppColors.cardBorder,
            ),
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
        colors: <Color>[color, color.withAlpha(0)],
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
    _paintCornerGlow(canvas, size, color.withAlpha(56));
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

/// Barrier tape along the top edge, plus wide road-marking bars that fade out
/// from the top-right corner towards the text.
class _HazardPainter extends CustomPainter {
  _HazardPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    _paintCornerGlow(canvas, size, color.withAlpha(34));

    const bars = <int>[34, 25, 17, 9];
    const barWidth = 22.0;
    for (var i = 0; i < bars.length; i++) {
      final right = size.width + 40 - i * barWidth * 2;
      _bar(canvas, right, size.height, barWidth, color.withAlpha(bars[i]));
    }

    const band = 6.0;
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, band));
    canvas.drawColor(AppColors.darkInk, BlendMode.srcOver);
    for (var x = 0.0; x < size.width + band; x += 20) {
      _bar(canvas, x + 10, band, 10, color);
    }
    canvas.restore();
  }

  /// A 45 degree bar whose top edge ends at [right].
  void _bar(Canvas canvas, double right, double h, double w, Color color) {
    canvas.drawPath(
      Path()
        ..moveTo(right, 0)
        ..lineTo(right - w, 0)
        ..lineTo(right - w - h, h)
        ..lineTo(right - h, h)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _HazardPainter old) => old.color != color;
}

/// A cash book page: faint rules, the double margin line on the left and warm
/// light from the corner.
class _LedgerPainter extends CustomPainter {
  _LedgerPainter({
    required this.rule,
    required this.margin,
    required this.glow,
  });

  final Color rule;
  final Color margin;
  final Color glow;

  @override
  void paint(Canvas canvas, Size size) {
    _paintCornerGlow(canvas, size, glow);
    final rulePaint = Paint()
      ..color = rule
      ..strokeWidth = 1;
    for (var y = 24.0; y < size.height; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), rulePaint);
    }
    final marginPaint = Paint()
      ..color = margin
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(7, 0), Offset(7, size.height), marginPaint);
    canvas.drawLine(const Offset(10, 0), Offset(10, size.height), marginPaint);
  }

  @override
  bool shouldRepaint(covariant _LedgerPainter old) =>
      old.rule != rule || old.margin != margin || old.glow != glow;
}

/// An outlined cloud in the top-right corner.
class _CloudPainter extends CustomPainter {
  _CloudPainter({required this.fill, required this.ink});

  final Color fill;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    _cloud(canvas, Offset(size.width - 34, 26), 0.8, 90);
  }

  void _cloud(Canvas canvas, Offset base, double s, int alpha) {
    Offset at(double x, double y) => base + Offset(x, y) * s;
    final path = Path()..moveTo(at(-26, 0).dx, at(-26, 0).dy);
    path
      ..arcToPoint(at(-15, -13), radius: Radius.circular(13 * s))
      ..arcToPoint(at(13, -13), radius: Radius.circular(15 * s))
      ..arcToPoint(at(26, 0), radius: Radius.circular(13 * s))
      ..close();
    canvas
      ..drawPath(path, Paint()..color = fill.withAlpha(alpha))
      ..drawPath(
        path,
        Paint()
          ..color = ink.withAlpha(alpha ~/ 2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
  }

  @override
  bool shouldRepaint(covariant _CloudPainter old) =>
      old.fill != fill || old.ink != ink;
}

/// Brand layer for the dark welcome / check-in cards: a kawung flower drawn
/// as four overlapping rings in the top-right corner (Kawung). The other
/// themes keep their own hero motif.
class BrandRingsMotif extends StatelessWidget {
  const BrandRingsMotif({super.key}) : headerBand = false, bandTop = 0;

  /// The same flower on the header band of the resident tab pages. [bandTop]
  /// is where the band starts below the status bar, seen from this layer, so an
  /// app bar and the band's tail below it draw one unbroken flower.
  const BrandRingsMotif.headerBand({super.key, this.bandTop = 0})
    : headerBand = true;

  /// On the header band the panel goes on under the status bar, so nothing may
  /// be cut off at the top: whole rings and no corner glow.
  final bool headerBand;
  final double bandTop;

  @override
  Widget build(BuildContext context) {
    if (!AppThemeController.instance.variant.isKawungFamily) {
      return const HeroMotif(onDark: true);
    }
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(
          painter: _RingsPainter(
            AppColors.motif,
            whole: headerBand,
            top: bandTop,
          ),
        ),
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.color, {required this.whole, required this.top});

  final Color color;
  final bool whole;
  final double top;

  @override
  void paint(Canvas canvas, Size size) {
    if (!whole) _paintCornerGlow(canvas, size, color.withAlpha(56));
    final paint = Paint()
      ..color = color.withAlpha(whole ? 52 : 70)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    // Slim panels crop the flower instead of shrinking it to a dot.
    final r = whole ? 64.0 : (size.height * 0.42).clamp(44.0, 64.0);
    final c = Offset(size.width - r * 0.9, whole ? top + r + 2 : r * 0.95);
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
    if (!whole) canvas.drawCircle(c, r * 1.45, paint);
  }

  @override
  bool shouldRepaint(covariant _RingsPainter old) =>
      old.color != color || old.whole != whole || old.top != top;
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

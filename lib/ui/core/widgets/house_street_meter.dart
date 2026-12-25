import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';

/// "33 of 40 houses paid" drawn as a street: one house per active house, lit
/// up once it has paid. Which house is lit says nothing about who paid.
///
/// Bigger complexes wrap to more streets, and fall back to [AppCellMeter] when
/// the houses would get too small to recognise. Decorative, so the count must
/// also be written beside it.
class HouseStreetMeter extends StatelessWidget {
  const HouseStreetMeter({
    super.key,
    required this.count,
    required this.total,
    required this.color,
    required this.trackColor,
    required this.windowColor,
  });

  final int count;
  final int total;

  /// A paid house.
  final Color color;

  /// A house that has not paid yet.
  final Color trackColor;

  /// Doors and windows of a paid house: the colour behind the street.
  final Color windowColor;

  static const int _maxStreets = 3;
  static const double _minPlot = 15;
  static const double _maxHouse = 48;
  static const double _streetGap = 7;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        var perStreet = total;
        for (var n = 1; n <= _maxStreets; n++) {
          perStreet = (total / n).ceil();
          if (total > 0 && width / perStreet >= _minPlot) break;
        }
        if (total <= 0 || width / perStreet < _minPlot) {
          return AppCellMeter(
            count: count,
            total: total,
            color: color,
            trackColor: trackColor,
          );
        }
        final plot = width / perStreet;
        final house = math.min(plot * 0.84, _maxHouse);
        final streets = (total / perStreet).ceil();
        final lit = count.clamp(0, total).toDouble();
        final reduced = AppMotion.reduced(context);
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: reduced ? lit : 0, end: lit),
          duration: reduced ? Duration.zero : const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) => CustomPaint(
            size: Size(width, streets * house + (streets - 1) * _streetGap),
            painter: _StreetPainter(
              lit: value,
              total: total,
              perStreet: perStreet,
              house: house,
              color: color,
              track: trackColor,
              window: windowColor,
            ),
          ),
        );
      },
    );
  }
}

class _StreetPainter extends CustomPainter {
  const _StreetPainter({
    required this.lit,
    required this.total,
    required this.perStreet,
    required this.house,
    required this.color,
    required this.track,
    required this.window,
  });

  /// Number of lit houses; the fraction is the house now lighting up.
  final double lit;
  final int total;
  final int perStreet;
  final double house;
  final Color color;
  final Color track;
  final Color window;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = size.width / perStreet;
    for (var i = 0; i < total; i++) {
      final street = i ~/ perStreet;
      canvas
        ..save()
        ..translate(
          (i % perStreet) * plot + (plot - house) / 2,
          street * (house + HouseStreetMeter._streetGap),
        )
        ..scale(house / 40);
      _house(canvas, i % 3, (lit - i).clamp(0.0, 1.0));
      canvas.restore();
    }
  }

  /// One house on a 40 x 40 plot, standing on the bottom edge.
  void _house(Canvas canvas, int shape, double glow) {
    final (Path body, List<Rect> openings) = switch (shape) {
      // Gable roof with a chimney.
      0 => (
        _polygon(const <double>[
          3, 40, 3, 21, 0, 21, 20, 5, 27, 10.6, 27, 6, 32, 6, 32, 14.6, //
          40, 21, 37, 21, 37, 40,
        ]),
        const <Rect>[Rect.fromLTWH(9, 24, 8, 8), Rect.fromLTWH(23, 25, 8, 15)],
      ),
      // Two storeys under a slanted roof.
      1 => (
        _polygon(const <double>[5, 40, 5, 8, 35, 0, 35, 40]),
        const <Rect>[
          Rect.fromLTWH(10, 13, 8, 7),
          Rect.fromLTWH(22, 13, 8, 7),
          Rect.fromLTWH(10, 25, 8, 15),
          Rect.fromLTWH(22, 26, 8, 7),
        ],
      ),
      // Low house with a wide hipped roof.
      _ => (
        _polygon(const <double>[
          3, 40, 3, 25, 0, 25, 8, 13, 32, 13, 40, 25, 37, 25, 37, 40, //
        ]),
        const <Rect>[
          Rect.fromLTWH(8, 28, 7, 7),
          Rect.fromLTWH(25, 28, 7, 7),
          Rect.fromLTWH(17, 28, 6, 12),
        ],
      ),
    };
    canvas.drawPath(body, Paint()..color = Color.lerp(track, color, glow)!);
    if (glow == 0) return;
    final hole = Paint()..color = window.withValues(alpha: window.a * glow);
    for (final r in openings) {
      canvas.drawRect(r, hole);
    }
  }

  Path _polygon(List<double> p) => Path()
    ..addPolygon(<Offset>[
      for (var i = 0; i < p.length; i += 2) Offset(p[i], p[i + 1]),
    ], true);

  @override
  bool shouldRepaint(covariant _StreetPainter old) =>
      old.lit != lit ||
      old.total != total ||
      old.perStreet != perStreet ||
      old.house != house ||
      old.color != color ||
      old.track != track ||
      old.window != window;
}

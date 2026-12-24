import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

/// Drawn street of the Ceria theme: two houses, trees, sun and clouds in flat
/// colour with an ink outline. Decorative, so it is hidden from screen readers.
///
/// The drawing is [_design] units and scales to the width it gets, standing on
/// the bottom edge.
class HouseScene extends StatelessWidget {
  const HouseScene({super.key, this.height = 104});

  /// The other themes have their own hero motif instead of a drawing.
  static bool get isEnabled =>
      AppThemeController.instance.variant == AppThemeVariant.ceria;

  /// Height of the drawing for a width of 1.
  static const double aspect = 112 / 180;

  final double height;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: IgnorePointer(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: const CustomPaint(painter: _HouseScenePainter()),
        ),
      ),
    );
  }
}

class _HouseScenePainter extends CustomPainter {
  const _HouseScenePainter();

  static const Size _design = Size(180, 112);

  static const Color _ink = Color(0xFF1D1D1B);
  static const Color _sun = Color(0xFFFFD75E);
  static const Color _cloud = Color(0xFFFFFFFF);
  static const Color _wall = Color(0xFFFFF8E7);
  static const Color _wallSide = Color(0xFFFBE3A4);
  static const Color _roof = Color(0xFFF07B55);
  static const Color _door = Color(0xFFB39DF3);
  static const Color _glass = Color(0xFFAEE3FB);
  static const Color _leaf = Color(0xFF4FAE77);
  static const Color _leafLight = Color(0xFFBDEB73);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(
      size.width / _design.width,
      size.height / _design.height,
    );
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(
        size.width - _design.width * scale,
        size.height - _design.height * scale,
      )
      ..scale(scale);

    _shape(canvas, _circle(128, 34, 21), _sun);
    _shape(canvas, _cloudPath(58, 26, 1), _cloud);
    _shape(canvas, _cloudPath(152, 36, 0.8), _cloud);
    _bird(canvas, 92, 16);
    _sparkle(canvas, 26, 22, 6);
    _sparkle(canvas, 16, 50, 4);

    _tree(canvas, 38, 100, 13, 46);
    _tree(canvas, 166, 100, 13, 52);

    // The neighbour, half hidden behind the main house.
    _shape(canvas, _rect(118, 74, 42, 40), _wallSide);
    _shape(canvas, _poly(const [112, 76, 124, 56, 156, 56, 168, 76]), _roof);
    _window(canvas, 138, 84, 13, 14);

    // Main house: side wall and roof slope, then the gable in front.
    _shape(canvas, _rect(82, 70, 44, 44), _wallSide);
    _shape(canvas, _poly(const [74, 42, 114, 42, 131, 72, 92, 72]), _roof);
    for (var i = 1; i < 4; i++) {
      final y = 42.0 + i * 7.5;
      canvas.drawLine(
        Offset(74 + i * 4.5, y),
        Offset(114 + i * 4.25, y),
        _stroke(1),
      );
    }
    _window(canvas, 100, 82, 15, 16);
    _shape(
      canvas,
      _poly(const [52, 114, 52, 68, 72, 44, 92, 68, 92, 114]),
      _wall,
    );
    canvas
      ..drawPath(
        _poly(const [48, 71, 72, 42, 96, 71], close: false),
        _stroke(8.5),
      )
      ..drawPath(
        _poly(const [48, 71, 72, 42, 96, 71], close: false),
        _stroke(5, _roof),
      );
    _shape(canvas, _circle(72, 65, 4), _glass);
    _window(canvas, 57, 79, 13, 15);
    _shape(canvas, _rect(75, 80, 12, 34), _door);
    canvas.drawCircle(const Offset(78, 98), 1.2, Paint()..color = _ink);

    _bush(canvas, 32, 114, 1.15, _leaf);
    _bush(canvas, 48, 116, 0.65, _leafLight);
    _bush(canvas, 152, 114, 1.2, _leaf);
    _bush(canvas, 166, 117, 0.75, _leafLight);
    canvas.restore();
  }

  Paint _stroke(double width, [Color color = _ink]) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void _shape(Canvas canvas, Path path, Color fill) => canvas
    ..drawPath(path, Paint()..color = fill)
    ..drawPath(path, _stroke(1.8));

  Path _rect(double x, double y, double w, double h) =>
      Path()..addRect(Rect.fromLTWH(x, y, w, h));

  Path _circle(double x, double y, double r) =>
      Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));

  Path _poly(List<double> p, {bool close = true}) => Path()
    ..addPolygon(<Offset>[
      for (var i = 0; i < p.length; i += 2) Offset(p[i], p[i + 1]),
    ], close);

  /// Flat-bottomed cloud centred on [x], standing on [y].
  Path _cloudPath(double x, double y, double s) => Path()
    ..moveTo(x - 16 * s, y)
    ..arcToPoint(Offset(x - 9 * s, y - 8 * s), radius: Radius.circular(8 * s))
    ..arcToPoint(Offset(x + 8 * s, y - 8 * s), radius: Radius.circular(9 * s))
    ..arcToPoint(Offset(x + 16 * s, y), radius: Radius.circular(8 * s))
    ..close();

  void _bush(Canvas canvas, double x, double y, double s, Color fill) {
    final path = Path()
      ..moveTo(x - 26 * s, y)
      ..arcToPoint(
        Offset(x - 14 * s, y - 13 * s),
        radius: Radius.circular(11 * s),
      )
      ..arcToPoint(
        Offset(x + 9 * s, y - 15 * s),
        radius: Radius.circular(13 * s),
      )
      ..arcToPoint(Offset(x + 25 * s, y), radius: Radius.circular(13 * s))
      ..close();
    _shape(canvas, path, fill);
  }

  /// Leaf-shaped tree crown on [base] with a trunk line through it.
  void _tree(Canvas canvas, double x, double base, double r, double h) {
    final top = base - h;
    final path = Path()
      ..moveTo(x, top)
      ..cubicTo(x + r * 1.3, top + h * 0.3, x + r * 1.3, base - 8, x, base - 6)
      ..cubicTo(x - r * 1.3, base - 8, x - r * 1.3, top + h * 0.3, x, top);
    _shape(canvas, path, _leaf);
    canvas
      ..drawLine(Offset(x, top + h * 0.4), Offset(x, base), _stroke(1.8))
      ..drawLine(
        Offset(x, base - h * 0.3),
        Offset(x + r * 0.45, base - h * 0.45),
        _stroke(1.6),
      );
  }

  void _window(Canvas canvas, double x, double y, double w, double h) {
    _shape(canvas, _rect(x, y, w, h), _glass);
    canvas
      ..drawLine(Offset(x + w / 2, y), Offset(x + w / 2, y + h), _stroke(1.4))
      ..drawLine(Offset(x, y + h / 2), Offset(x + w, y + h / 2), _stroke(1.4));
  }

  void _bird(Canvas canvas, double x, double y) => canvas.drawPath(
    Path()
      ..moveTo(x - 6, y - 2)
      ..quadraticBezierTo(x - 2, y - 4, x, y + 1)
      ..quadraticBezierTo(x + 2, y - 4, x + 7, y - 3),
    _stroke(1.6),
  );

  void _sparkle(Canvas canvas, double x, double y, double r) {
    final path = Path()
      ..moveTo(x, y - r)
      ..quadraticBezierTo(x, y, x + r * 0.8, y)
      ..quadraticBezierTo(x, y, x, y + r)
      ..quadraticBezierTo(x, y, x - r * 0.8, y)
      ..quadraticBezierTo(x, y, x, y - r);
    canvas
      ..drawPath(path, _stroke(3.4))
      ..drawPath(path, _stroke(1, _cloud))
      ..drawPath(path, Paint()..color = _cloud);
  }

  @override
  bool shouldRepaint(covariant _HouseScenePainter oldDelegate) => false;
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/house_scene.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';

/// The resident's street at night: the neighbours are dark shapes and the own
/// house in the middle switches its lights on. Stands on its bottom edge, on
/// [AppColors.panel]. Ceria keeps its own drawn house, by day.
///
/// Decorative, and says nothing about the neighbours.
class HomeStreetScene extends StatelessWidget {
  const HomeStreetScene({super.key, this.bleed = 0});

  static const double _height = 112;

  /// Page padding to paint across, so the street runs to the screen edges and
  /// its ground fills the header band behind the first card.
  final double bleed;

  @override
  Widget build(BuildContext context) {
    final reduced = AppMotion.reduced(context);
    final byDay = HouseScene.isEnabled;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: SizedBox(
          height: _height,
          width: double.infinity,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: reduced ? 1 : 0, end: 1),
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 1100),
                  builder: (context, value, _) => CustomPaint(
                    painter: _StreetPainter(
                      progress: value,
                      bleed: bleed,
                      byDay: byDay,
                      ink: AppColors.onPanel,
                      sky: AppColors.panel,
                      light: AppColors.accent,
                    ),
                  ),
                ),
              ),
              if (byDay)
                const Center(
                  child: SizedBox(
                    width: _height / HouseScene.aspect,
                    child: HouseScene(height: _height),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How far the dues of the own house are: the lights of [DuesHouseScene].
enum HouseLights {
  /// Nothing paid yet: only the street lamp burns.
  lampOnly,

  /// Paid, not confirmed yet: somebody is at the door.
  door,

  /// Paid: every window is lit, with smoke from the chimney.
  all,
}

/// The own house in the dues card of Beranda. Paying switches its lights on.
///
/// Decorative: the status pill beside it says the same in words.
class DuesHouseScene extends StatelessWidget {
  const DuesHouseScene({
    super.key,
    required this.lights,
    required this.sky,
    required this.height,
  });

  /// Height of the scene for a width of 1, when it only holds the own house.
  static const double aspect = 0.68;

  final HouseLights lights;

  /// The card behind the drawing.
  final Color sky;
  final double height;

  @override
  Widget build(BuildContext context) {
    final reduced = AppMotion.reduced(context);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: SizedBox(
          height: height,
          width: double.infinity,
          // Plays again when the payment changes the lights.
          child: TweenAnimationBuilder<double>(
            key: ValueKey<HouseLights>(lights),
            tween: Tween<double>(begin: reduced ? 1 : 0, end: 1),
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 2400),
            builder: (context, value, _) => CustomPaint(
              painter: _StreetPainter(
                // The lights take the first half, the smoke all of it.
                progress: math.min(1, value * 2),
                smoke: lights == HouseLights.all ? value : 0,
                lights: lights,
                wholeHouses: true,
                bleed: 0,
                byDay: false,
                ink: sky.computeLuminance() > 0.5
                    ? AppColors.darkInk
                    : AppColors.heroOn,
                sky: sky,
                light: AppColors.accent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StreetPainter extends CustomPainter {
  const _StreetPainter({
    required this.progress,
    required this.bleed,
    required this.byDay,
    required this.ink,
    required this.sky,
    required this.light,
    this.lights = HouseLights.all,
    this.smoke = 0,
    this.wholeHouses = false,
  });

  /// 0 when the page opens, 1 once every light is on.
  final double progress;
  final double bleed;
  final bool byDay;
  final Color ink;
  final Color sky;
  final Color light;
  final HouseLights lights;

  /// 0 to 1 while the chimney smokes; 0 and 1 show none.
  final double smoke;

  /// Leaves out neighbours that would be cut off at the side.
  final bool wholeHouses;

  /// On a pale card the house is dark, so that its windows can glow.
  bool get _pale => sky.computeLuminance() > 0.5;

  /// The ground line; the width shows more or less of the street.
  static const double _design = HomeStreetScene._height;

  Color _tone(double amount) => Color.lerp(sky, ink, amount)!;

  /// The part of [progress] between [from] and [to], eased.
  double _phase(double from, double to) => Curves.easeOut.transform(
    ((progress - from) / (to - from)).clamp(0.0, 1.0),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / _design;
    final half = size.width / scale / 2 + bleed;
    canvas
      ..save()
      ..translate(size.width / 2, 0)
      ..scale(scale)
      ..clipRect(
        Rect.fromLTRB(
          -half,
          0,
          half,
          _design + (bleed > 0 ? HeaderBand.tail : 0),
        ),
      );
    if (bleed > 0) {
      canvas.drawRRect(
        HeaderBand.bottomRadius.toRRect(
          Rect.fromLTRB(-half, _design - 1, half, _design + HeaderBand.tail),
        ),
        Paint()..color = _tone(0.11),
      );
    }

    final glow = _phase(0.15, 1);
    if (!byDay) {
      if (!_pale) _stars(canvas, half);
      // Wider than high, so it fades out before the text above.
      canvas
        ..save()
        ..translate(0, 76)
        ..scale(1.8, 1);
      if (lights == HouseLights.all) {
        _halo(canvas, Offset.zero, 76, 0.42 * glow);
      }
      canvas.restore();
    }

    // Two rows of neighbours; the far row is fainter and fills the gaps.
    final far = Paint()..color = _tone(byDay ? 0.07 : 0.05);
    final near = Paint()..color = _tone(byDay ? 0.14 : 0.11);
    // The dues card has no edge to hide half a house behind.
    final reach = wholeHouses ? half - 28 : half + 30;
    for (final side in <double>[-1, 1]) {
      for (var i = 0; (wholeHouses ? 92 : 58) + i * 50.0 < reach; i++) {
        _neighbour(canvas, side * (92 + i * 50.0), 62, i + 1, far);
      }
      for (var i = 0; (wholeHouses ? 100 : 72) + i * 58.0 < reach; i++) {
        _neighbour(
          canvas,
          side * (100 + i * 58.0),
          48,
          i + (side < 0 ? 0 : 2),
          near,
        );
      }
    }
    if (!byDay) {
      _lamp(canvas, -66, _phase(0, 0.35));
      final lit = lights == HouseLights.all;
      _ownHouse(
        canvas,
        lights == HouseLights.lampOnly ? 0 : _phase(0.3, 0.6),
        lit ? _phase(0.5, 0.8) : 0,
        lit ? glow : 0,
      );
      _smoke(canvas);
    }
    canvas.restore();
  }

  void _stars(Canvas canvas, double half) {
    final random = math.Random(12);
    for (var i = 0; i < 26; i++) {
      final at = Offset(
        (random.nextDouble() * 2 - 1) * half,
        random.nextDouble() * 46,
      );
      final bright = 0.25 + random.nextDouble() * 0.45;
      canvas.drawCircle(
        at,
        0.6 + random.nextDouble() * 0.7,
        Paint()..color = ink.withValues(alpha: bright),
      );
    }
  }

  void _halo(Canvas canvas, Offset at, double radius, double alpha) {
    final rect = Rect.fromCircle(center: at, radius: radius);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            light.withValues(alpha: alpha),
            light.withValues(alpha: alpha * 0.35),
            light.withValues(alpha: 0),
          ],
          stops: const <double>[0, 0.45, 1],
        ).createShader(rect),
    );
  }

  /// A dark house of [h] units high, centred on [x].
  void _neighbour(Canvas canvas, double x, double h, int shape, Paint paint) {
    const g = _design;
    final top = g - h;
    final path = switch (shape % 3) {
      0 => _poly(<double>[
        x - 22, g, x - 22, top + 20, x - 27, top + 20, x, top, //
        x + 27, top + 20, x + 22, top + 20, x + 22, g,
      ]),
      1 => _poly(<double>[
        x - 20, g, x - 20, top + 8, x + 20, top - 3, x + 20, g, //
      ]),
      _ => _poly(<double>[
        x - 23, g, x - 23, top + 22, x - 28, top + 22, x - 16, top + 7, //
        x + 16, top + 7, x + 28, top + 22, x + 23, top + 22, x + 23, g,
      ]),
    };
    canvas.drawPath(path, paint);
  }

  void _lamp(Canvas canvas, double x, double on) {
    final pole = Paint()
      ..color = _tone(0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(x, _design)
        ..lineTo(x, 60)
        ..quadraticBezierTo(x, 53, x + 8, 53),
      pole,
    );
    final bulb = Offset(x + 10, 55);
    _halo(canvas, bulb, 22, 0.5 * on);
    canvas.drawCircle(
      bulb,
      2.8,
      Paint()..color = Color.lerp(_tone(0.42), light, on)!,
    );
  }

  void _smoke(Canvas canvas) {
    for (var i = 0; i < 4; i++) {
      final t = (smoke * 1.6 - i * 0.2).clamp(0.0, 1.0);
      if (t == 0 || t == 1) continue;
      canvas.drawCircle(
        Offset(-29 - 9 * t + 3 * math.sin(t * 7), 31 - 27 * t),
        2.5 + 4 * t,
        Paint()..color = ink.withValues(alpha: 0.28 * (1 - t)),
      );
    }
  }

  /// Gabled house with a lower wing, walls catching the light of its windows.
  void _ownHouse(Canvas canvas, double door, double upstairs, double glow) {
    const g = _design;
    final wall = Paint()..color = _tone(_pale ? 0.72 : 0.2 + 0.06 * glow);
    final wing = Paint()..color = _tone(_pale ? 0.6 : 0.15 + 0.05 * glow);
    final roof = Paint()..color = _tone(_pale ? 1 : 0.86);
    final off = _tone(_pale ? 0.42 : 0.08);
    final frame = _tone(_pale ? 0.72 : 0.2);
    void pane(double x, double y, double w, double h, double on) {
      final rect = Rect.fromLTWH(x, y, w, h);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(1.5)),
        Paint()..color = Color.lerp(off, light, on)!,
      );
      final bar = Paint()
        ..color = frame
        ..strokeWidth = 1.4;
      canvas
        ..drawLine(rect.topCenter, rect.bottomCenter, bar)
        ..drawLine(rect.centerLeft, rect.centerRight, bar);
    }

    canvas
      // Right wing with its lean-to roof.
      ..drawRect(const Rect.fromLTRB(10, 72, 52, g), wing)
      ..drawPath(_poly(const <double>[8, 58, 48, 58, 58, 74, 8, 74]), roof)
      // Chimney behind the gable.
      ..drawRect(const Rect.fromLTRB(-33, 34, -25, 56), roof)
      ..drawPath(
        _poly(const <double>[-40, g, -40, 60, -12, 32, 16, 60, 16, g]),
        wall,
      )
      ..drawPath(
        _poly(const <double>[
          -48, 62, -12, 25, 24, 62, 17, 66, -12, 36.5, -41, 66, //
        ]),
        roof,
      );
    pane(-19, 52, 14, 14, upstairs);
    pane(-34, 80, 16, 16, door);
    pane(25, 82, 18, 14, upstairs);

    // Open door.
    canvas
      ..drawRRect(
        RRect.fromRectAndCorners(
          const Rect.fromLTRB(-9, 79, 7, g),
          topLeft: const Radius.circular(8),
          topRight: const Radius.circular(8),
        ),
        Paint()..color = Color.lerp(off, light, door)!,
      )
      ..drawCircle(const Offset(3.5, 97), 1.2, Paint()..color = frame);

    final leaf = Paint()..color = _tone(0.34);
    canvas
      ..drawCircle(const Offset(-47, 105), 9, leaf)
      ..drawCircle(const Offset(-38, 109), 6.5, leaf)
      ..drawCircle(const Offset(57, 106), 8, leaf)
      ..drawCircle(const Offset(49, 110), 5.5, leaf);
  }

  Path _poly(List<double> p) => Path()
    ..addPolygon(<Offset>[
      for (var i = 0; i < p.length; i += 2) Offset(p[i], p[i + 1]),
    ], true);

  @override
  bool shouldRepaint(covariant _StreetPainter old) =>
      old.progress != progress ||
      old.bleed != bleed ||
      old.byDay != byDay ||
      old.ink != ink ||
      old.sky != sky ||
      old.light != light ||
      old.lights != lights ||
      old.smoke != smoke;
}

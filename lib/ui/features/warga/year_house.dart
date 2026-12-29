import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';

/// How a month looks on the [YearHouse].
enum MonthWindow {
  /// Paid: the light is on.
  paid,

  /// Sent, waiting for the committee: the light is dimmed.
  pending,

  /// Due and not paid: dark, with a red cross.
  due,

  /// Not due yet, may be paid in advance: dark.
  advance,

  /// Nothing to pay: the shutters are closed.
  closed;

  IconData? get icon => switch (this) {
    MonthWindow.paid => Icons.check_circle,
    MonthWindow.pending => Icons.schedule,
    MonthWindow.due => Icons.close_rounded,
    MonthWindow.advance => Icons.add_circle_outline,
    MonthWindow.closed => null,
  };
}

/// Colours of the house, mixed from the panel it stands on, so every theme
/// gets its own night (or, on a pale panel, day).
abstract final class _HouseInk {
  /// The danger inks of the themes are made for light cards and sink into the
  /// dark window.
  static const Color alarm = StatusPill.alarm;

  static bool get pale => AppColors.panel.computeLuminance() > 0.4;

  static Color tone(double amount) =>
      Color.lerp(AppColors.panel, AppColors.onPanel, amount)!;

  static Color get wall => pale ? AppColors.surface : tone(0.15);
  static Color get roof => pale ? AppColors.dangerPillBg : tone(0.86);
  static Color get trim => pale ? AppColors.onPanel : tone(0.42);
  static Color get dark => pale
      ? Color.lerp(AppColors.onPanel, AppColors.panel, 0.18)!
      : Color.lerp(AppColors.panel, Colors.black, 0.38)!;
  static Color get shutter =>
      pale ? Color.lerp(wall, AppColors.panel, 0.4)! : tone(0.24);

  static Color fill(MonthWindow look) => switch (look) {
    MonthWindow.paid => AppColors.accent,
    MonthWindow.pending => Color.lerp(dark, AppColors.accent, 0.34)!,
    MonthWindow.due || MonthWindow.advance => dark,
    MonthWindow.closed => shutter,
  };

  static Color ink(MonthWindow look) => switch (look) {
    MonthWindow.paid => AppColors.accentInk,
    MonthWindow.closed => pale ? AppColors.onPanel : tone(0.84),
    _ => Colors.white,
  };

  static Color get onWall => pale ? AppColors.onPanel : tone(0.92);
}

/// The resident's year as a house with twelve windows, one a month: a paid
/// month switches its light on. The drawing is decorative; every window says
/// its month and status in words.
class YearHouse extends StatelessWidget {
  const YearHouse({
    super.key,
    required this.windows,
    required this.columns,
    required this.litShare,
    required this.sign,
    this.legend,
  });

  /// Twelve [YearHouseWindow]s, January first.
  final List<Widget> windows;
  final int columns;

  /// Paid part of the months that have a bill, 0 to 1: the glow around the
  /// house, and at 1 the smoke from its chimney.
  final double litShare;
  final Widget? legend;

  /// Written under the eaves, like a name plate.
  final String sign;

  static const double _roof = 58;
  static const double _eave = 8;
  static const double _gap = 5;

  @override
  Widget build(BuildContext context) {
    final reduced = AppMotion.reduced(context);
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned.fill(
          child: ExcludeSemantics(
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: litShare),
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 1100),
                curve: Curves.easeOut,
                builder: (context, share, _) => CustomPaint(
                  painter: _RoofPainter(
                    share: share,
                    pale: _HouseInk.pale,
                    ink: AppColors.onPanel,
                    roof: _HouseInk.roof,
                    trim: _HouseInk.trim,
                    dark: _HouseInk.dark,
                    light: AppColors.accent,
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(_eave, _roof, _eave, 0),
          child: DecoratedBox(
            decoration: BoxDecoration(color: _HouseInk.wall),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Semantics(
                    header: true,
                    child: Text(
                      sign,
                      textAlign: TextAlign.center,
                      style: AppTypography.title(16, color: _HouseInk.onWall),
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < windows.length; i += columns) ...<Widget>[
                    if (i > 0) const SizedBox(height: 8),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          for (var j = i; j < i + columns; j++) ...<Widget>[
                            if (j > i) const SizedBox(width: _gap),
                            Expanded(child: windows[j]),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (legend != null) ...<Widget>[
                    const SizedBox(height: 10),
                    legend!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// One month of the [YearHouse].
class YearHouseWindow extends StatelessWidget {
  const YearHouseWindow({
    super.key,
    required this.month,
    required this.look,
    required this.selected,
    required this.semanticLabel,
    required this.onTap,
  });

  /// Short month name.
  final String month;
  final MonthWindow look;
  final bool selected;
  final String semanticLabel;
  final VoidCallback onTap;

  static const BorderRadius _shape = BorderRadius.vertical(
    top: Radius.circular(14),
    bottom: Radius.circular(5),
  );

  @override
  Widget build(BuildContext context) {
    final ink = _HouseInk.ink(look);
    return Semantics(
      label: semanticLabel,
      button: true,
      selected: selected,
      excludeSemantics: true,
      onTap: onTap,
      child: AppPressable(
        onTap: onTap,
        borderRadius: _shape,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: AnimatedContainer(
                duration: AppMotion.reduced(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                constraints: const BoxConstraints(minHeight: 58),
                decoration: BoxDecoration(
                  color: _HouseInk.fill(look),
                  borderRadius: _shape,
                  border: Border.all(
                    color: selected
                        ? (_HouseInk.pale ? AppColors.onPanel : Colors.white)
                        : look == MonthWindow.due
                        ? _HouseInk.alarm
                        : look == MonthWindow.pending
                        ? AppColors.accent
                        : _HouseInk.pale
                        ? AppColors.onPanel
                        : Colors.transparent,
                    width: selected
                        ? 3
                        : look == MonthWindow.due
                        ? 2.5
                        : 1.5,
                  ),
                  boxShadow: <BoxShadow>[
                    // Dark outlines are everywhere on a pale house: the
                    // selected window gets a coloured ring as well.
                    if (selected && _HouseInk.pale)
                      BoxShadow(color: AppColors.panel, spreadRadius: 4),
                    if (look == MonthWindow.paid && !_HouseInk.pale)
                      BoxShadow(
                        color: AppColors.accent.withValues(alpha: 0.42),
                        blurRadius: 12,
                      ),
                  ],
                ),
                child: CustomPaint(
                  painter: look == MonthWindow.closed
                      ? _ShutterPainter(ink.withValues(alpha: 0.16))
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          month,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.2,
                            fontWeight: FontWeight.w800,
                            color: ink,
                          ),
                        ),
                        if (look.icon != null) ...<Widget>[
                          const SizedBox(height: 3),
                          MonthWindowIcon(look: look),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Window sill.
            Container(
              height: 3,
              margin: const EdgeInsets.only(top: 2),
              decoration: BoxDecoration(
                color: _HouseInk.trim,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Status glyph of a window: an unpaid month gets a white cross on a
/// bright red disc, the first thing seen on the dark house.
class MonthWindowIcon extends StatelessWidget {
  const MonthWindowIcon({super.key, required this.look});

  final MonthWindow look;

  @override
  Widget build(BuildContext context) {
    if (look == MonthWindow.due) {
      return Container(
        width: 22,
        height: 22,
        decoration: const BoxDecoration(
          color: _HouseInk.alarm,
          shape: BoxShape.circle,
        ),
        child: Icon(
          look.icon,
          size: 18,
          color: Colors.white,
          // The rounded cross is thin on its own.
          shadows: const <Shadow>[
            Shadow(color: Colors.white, offset: Offset(0.5, 0)),
            Shadow(color: Colors.white, offset: Offset(-0.5, 0)),
          ],
        ),
      );
    }
    return Icon(look.icon, size: 18, color: _HouseInk.ink(look));
  }
}

/// Which window means what, for the looks in use this year.
class YearHouseLegend extends StatelessWidget {
  const YearHouseLegend({super.key, required this.entries});

  final Map<MonthWindow, String> entries;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: <Widget>[
        for (final e in entries.entries)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 14,
                height: 16,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: _HouseInk.fill(e.key),
                  border: Border.all(
                    color: switch (e.key) {
                      MonthWindow.due => _HouseInk.alarm,
                      MonthWindow.pending => AppColors.accent,
                      _ => _HouseInk.trim,
                    },
                    width: 1.5,
                  ),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(5),
                    bottom: Radius.circular(2),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  e.value,
                  style: TextStyle(fontSize: 14, color: _HouseInk.onWall),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _ShutterPainter extends CustomPainter {
  const _ShutterPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final slat = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    for (var y = 8.0; y < size.height - 4; y += 6) {
      // Leave the month name free.
      if ((y - size.height / 2).abs() < size.height * 0.24) continue;
      canvas.drawLine(Offset(4, y), Offset(size.width - 4, y), slat);
    }
  }

  @override
  bool shouldRepaint(covariant _ShutterPainter old) => old.color != color;
}

/// Sky, chimney and roof above the wall of the [YearHouse].
class _RoofPainter extends CustomPainter {
  const _RoofPainter({
    required this.share,
    required this.pale,
    required this.ink,
    required this.roof,
    required this.trim,
    required this.dark,
    required this.light,
  });

  final double share;
  final bool pale;
  final Color ink;
  final Color roof;
  final Color trim;
  final Color dark;
  final Color light;

  static const double _ridge = 12;
  static const double _base = YearHouse._roof;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final slope = math.min(58.0, w * 0.17);

    if (!pale) {
      final random = math.Random(7);
      for (var i = 0; i < 16; i++) {
        final left = i.isEven;
        final x = random.nextDouble() * slope;
        canvas.drawCircle(
          Offset(left ? x : w - x, random.nextDouble() * 34),
          0.7 + random.nextDouble() * 0.7,
          Paint()
            ..color = ink.withValues(alpha: 0.3 + random.nextDouble() * 0.45),
        );
      }
    }
    if (share > 0 && !pale) {
      final glow = Rect.fromCenter(
        center: Offset(w / 2, _base),
        width: w * 1.1,
        height: 150,
      );
      canvas.drawOval(
        glow,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              light.withValues(alpha: 0.4 * share),
              light.withValues(alpha: 0),
            ],
          ).createShader(glow),
      );
    }
    // Moon, or the sun on a pale panel.
    canvas.drawCircle(
      Offset(w - 15, 14),
      9,
      Paint()..color = pale ? light : ink.withValues(alpha: 0.9),
    );
    if (!pale) {
      canvas.drawCircle(Offset(w - 19, 11), 8, Paint()..color = _sky);
    }

    // Chimney, smoking once every bill of the year is paid.
    final chimney = slope + 26;
    canvas.drawRect(
      Rect.fromLTRB(chimney, 2, chimney + 14, _ridge + 6),
      Paint()..color = trim,
    );
    if (share >= 1) {
      for (var i = 0; i < 3; i++) {
        canvas.drawCircle(
          Offset(chimney + 4 - i * 8, -4 - i * 5),
          3.5 + i * 1.6,
          Paint()..color = ink.withValues(alpha: 0.3 - i * 0.08),
        );
      }
    }

    final body = Path()
      ..moveTo(slope, _ridge)
      ..lineTo(w - slope, _ridge)
      ..lineTo(w, _base - 5)
      ..lineTo(w, _base)
      ..lineTo(0, _base)
      ..lineTo(0, _base - 5)
      ..close();
    canvas.drawPath(body, Paint()..color = roof);
    canvas
      ..save()
      ..clipPath(body);
    final tiles = Paint()
      ..color = dark.withValues(alpha: pale ? 0.45 : 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    var shift = 0.0;
    for (var y = _ridge; y < _base - 5; y += 9) {
      final row = Path()..moveTo(-shift, y);
      for (var x = -shift; x < w; x += 16) {
        row.quadraticBezierTo(x + 8, y + 11, x + 16, y);
      }
      canvas.drawPath(row, tiles);
      shift = shift == 0 ? 8 : 0;
    }
    canvas.restore();

    // Dormer with the attic light.
    final c = w / 2;
    canvas
      ..drawPath(
        Path()
          ..moveTo(c - 30, _base - 5)
          ..lineTo(c - 30, 29)
          ..lineTo(c, 6)
          ..lineTo(c + 30, 29)
          ..lineTo(c + 30, _base - 5)
          ..close(),
        Paint()..color = trim,
      )
      ..drawPath(
        Path()
          ..moveTo(c - 38, 33)
          ..lineTo(c, 3)
          ..lineTo(c + 38, 33),
        Paint()
          ..color = roof
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      )
      ..drawCircle(
        Offset(c, 34),
        10,
        Paint()..color = Color.lerp(dark, light, share)!,
      );
    final bar = Paint()
      ..color = trim
      ..strokeWidth = 1.8;
    canvas
      ..drawLine(Offset(c, 24), Offset(c, 44), bar)
      ..drawLine(Offset(c - 10, 34), Offset(c + 10, 34), bar);
  }

  Color get _sky => AppColors.panel;

  @override
  bool shouldRepaint(covariant _RoofPainter old) =>
      old.share != share ||
      old.pale != pale ||
      old.ink != ink ||
      old.roof != roof ||
      old.trim != trim ||
      old.dark != dark ||
      old.light != light;
}

/// The coloured top of Tagihan: on phones in the Kawung family it continues
/// the [HeaderBand] and the house stands on [receipt]; elsewhere it is the
/// theme's panel with [receipt] below it.
class YearHouseHero extends StatelessWidget {
  const YearHouseHero({super.key, required this.child, required this.receipt});

  final Widget child;
  final Widget receipt;

  @override
  Widget build(BuildContext context) {
    if (HeaderBand.isActive(context)) {
      return HeaderBandOverlap(
        header: child,
        standsOnCard: true,
        child: receipt,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppDarkHero(
          motif: false,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: child,
        ),
        const SizedBox(height: 12),
        receipt,
      ],
    );
  }
}

/// White paper torn off at the bottom, like a till receipt.
class ReceiptPaper extends StatelessWidget {
  const ReceiptPaper({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shape = _TornPaperBorder(
      radius: AppSpacing.cardRadius,
      side: BorderSide(
        color: AppColors.cardBorder,
        width: AppSpacing.cardBorderWidth,
      ),
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: AppSpacing.inkOutline == null ? AppShadows.hero : null,
      ),
      child: Material(
        color: AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: shape,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
          child: child,
        ),
      ),
    );
  }
}

class _TornPaperBorder extends OutlinedBorder {
  const _TornPaperBorder({required this.radius, super.side});

  final double radius;

  static const double _tooth = 7;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final count = math.max(1, (rect.width / 14).round());
    final step = rect.width / count;
    final low = rect.bottom;
    final path = Path()
      ..moveTo(rect.left, rect.top + radius)
      ..arcToPoint(
        Offset(rect.left + radius, rect.top),
        radius: Radius.circular(radius),
      )
      ..lineTo(rect.right - radius, rect.top)
      ..arcToPoint(
        Offset(rect.right, rect.top + radius),
        radius: Radius.circular(radius),
      )
      ..lineTo(rect.right, low - _tooth);
    for (var i = 0; i < count; i++) {
      final x = rect.right - i * step;
      path
        ..lineTo(x - step / 2, low)
        ..lineTo(x - step, low - _tooth);
    }
    return path..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect.deflate(side.width), textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    canvas.drawPath(
      getOuterPath(rect.deflate(side.width / 2)),
      side.toPaint()..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  _TornPaperBorder copyWith({BorderSide? side}) =>
      _TornPaperBorder(radius: radius, side: side ?? this.side);

  @override
  ShapeBorder scale(double t) =>
      _TornPaperBorder(radius: radius * t, side: side.scale(t));

  @override
  bool operator ==(Object other) =>
      other is _TornPaperBorder && other.radius == radius && other.side == side;

  @override
  int get hashCode => Object.hash(radius, side);
}

/// Dashed fold line between the fee lines and the total.
class ReceiptFold extends StatelessWidget {
  const ReceiptFold({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 21,
    width: double.infinity,
    child: CustomPaint(painter: _FoldPainter(AppColors.inputBorder)),
  );
}

class _FoldPainter extends CustomPainter {
  const _FoldPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.4;
    final y = size.height / 2;
    for (var x = 0.0; x < size.width; x += 9) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + 5, size.width), y),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FoldPainter old) => old.color != color;
}

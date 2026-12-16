import 'dart:math' as math;

import 'package:flutter/material.dart';

/// App bar title that wraps onto a second line instead of being cut off.
///
/// Material's [AppBar] puts its title in a single-line, ellipsised
/// [DefaultTextStyle], so "Riwayat patroli & sanggahan" became
/// "Riwayat patroli & sangg…" on a narrow phone with large text. This
/// title opts back into wrapping; [adaptiveToolbarHeight] gives the bar
/// room for the second line when the text is scaled up.
class AppBarTitle extends StatelessWidget {
  const AppBarTitle(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: style,
      softWrap: true,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Toolbar height that fits two lines of a [fontSize] title at the current
/// text scale, and never less than [base].
double adaptiveToolbarHeight(
  TextScaler scaler, {
  double base = kToolbarHeight,
  double fontSize = 18,
}) {
  return math.max(base, scaler.scale(fontSize) * 1.3 * 2 + 8);
}

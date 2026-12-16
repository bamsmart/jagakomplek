import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

/// Motion tokens: short, soft, and consistent so the app feels alive without
/// slowing down lansia warga or satpam on low-end phones.
final class AppMotion {
  const AppMotion._();

  static const Duration press = Duration(milliseconds: 110);
  static const Duration release = Duration(milliseconds: 220);
  static const Duration entrance = Duration(milliseconds: 420);
  static const Duration stagger = Duration(milliseconds: 45);

  /// Gentle deceleration with no overshoot (pairs well with fades).
  static const Curve emphasized = Cubic(0.2, 0.0, 0, 1.0);

  /// True when the OS asks to reduce animations (accessibility setting).
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// Tap target that visibly "gives" under the finger: scales down slightly and
/// darkens a touch, then springs back. Use it for cards, tiles and custom
/// round buttons whose own background would otherwise hide an InkWell ripple.
class AppPressable extends StatefulWidget {
  const AppPressable({
    super.key,
    required this.child,
    required this.onTap,
    this.borderRadius,
    this.pressedScale = 0.97,
    this.haptic = true,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;
  final double pressedScale;
  final bool haptic;
  final String? semanticLabel;

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final reduced = AppMotion.reduced(context);
    final pressed = _pressed && enabled;

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => _setPressed(true) : null,
          onTapUp: enabled ? (_) => _setPressed(false) : null,
          onTapCancel: enabled ? () => _setPressed(false) : null,
          onTap: enabled
              ? () {
                  if (widget.haptic) HapticFeedback.selectionClick();
                  widget.onTap!();
                }
              : null,
          child: AnimatedScale(
            scale: pressed && !reduced ? widget.pressedScale : 1,
            duration: pressed ? AppMotion.press : AppMotion.release,
            curve: pressed ? Curves.easeOut : Curves.easeOutBack,
            child: Stack(
              fit: StackFit.passthrough,
              children: <Widget>[
                widget.child,
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: pressed ? 1 : 0,
                      duration: pressed ? AppMotion.press : AppMotion.release,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0x0F14201B),
                          borderRadius:
                              widget.borderRadius ??
                              BorderRadius.circular(AppSpacing.r(16)),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades a section in while sliding it up a few pixels the first time it
/// appears. [index] staggers siblings so a screen "settles" top to bottom
/// instead of popping in all at once. One controller per item, finite, so
/// `pumpAndSettle` in widget tests still completes.
class AppFadeSlideIn extends StatefulWidget {
  const AppFadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.offsetY = 14,
  });

  final Widget child;
  final int index;
  final double offsetY;

  @override
  State<AppFadeSlideIn> createState() => _AppFadeSlideInState();
}

class _AppFadeSlideInState extends State<AppFadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;
  bool _settled = false;

  @override
  void initState() {
    super.initState();
    final delayMs = AppMotion.stagger.inMilliseconds * widget.index.clamp(0, 8);
    final totalMs = AppMotion.entrance.inMilliseconds + delayMs;
    _controller =
        AnimationController(
          vsync: this,
          duration: Duration(milliseconds: totalMs),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && !_settled && mounted) {
            setState(() => _settled = true);
          }
        });
    _curve = CurvedAnimation(
      parent: _controller,
      curve: Interval(delayMs / totalMs, 1, curve: AppMotion.emphasized),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isDismissed) {
      if (AppMotion.reduced(context)) {
        _controller.value = 1;
        _settled = true;
      } else {
        unawaited(_controller.forward());
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Once the entrance finishes, drop FadeTransition and RepaintBoundary so
    // settled dashboards do not hold extra raster cache layers on 2 GB phones.
    if (_settled) return widget.child;
    return FadeTransition(
      opacity: _curve,
      child: AnimatedBuilder(
        animation: _curve,
        child: widget.child,
        builder: (context, child) {
          final dy = (1 - _curve.value) * widget.offsetY;
          if (dy == 0) return child!;
          return Transform.translate(offset: Offset(0, dy), child: child);
        },
      ),
    );
  }
}

/// Column whose children enter with a soft top-to-bottom stagger.
/// Drop-in for `Column` on the main dashboard screens.
class AppStaggeredColumn extends StatelessWidget {
  const AppStaggeredColumn({
    super.key,
    required this.children,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  });

  final List<Widget> children;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    var index = 0;
    return Column(
      crossAxisAlignment: crossAxisAlignment,
      children: <Widget>[
        for (final child in children)
          if (child is SizedBox && child.child == null)
            child
          else
            AppFadeSlideIn(index: index++, child: child),
      ],
    );
  }
}

/// Friendly empty / idle state: soft tinted halo icon, short title, one line
/// of guidance and an optional action. Replaces bare icon + text blocks.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return AppFadeSlideIn(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // Flat icon plate in the active theme's shape: no glow or gradient.
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(AppSpacing.r(22)),
              border: Border.all(
                color: AppColors.primaryTint,
                width: AppSpacing.cardBorderWidth,
              ),
            ),
            child: Icon(icon, size: 32, color: AppColors.primary),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
              letterSpacing: -0.2,
            ),
          ),
          if (message != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (action != null) ...<Widget>[const SizedBox(height: 22), action!],
        ],
      ),
    );
  }
}

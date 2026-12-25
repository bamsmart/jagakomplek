import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

/// Emergency red button requiring a continuous 2-second hold (`DARURAT · tahan 2 detik`)
/// to prevent accidental triggers (Task 6.4).
class HoldEmergencyButton extends StatefulWidget {
  const HoldEmergencyButton({
    super.key,
    required this.onTriggered,
    this.holdDuration = const Duration(seconds: 2),
  });

  static const double diameter = 64;

  final VoidCallback onTriggered;
  final Duration holdDuration;

  @override
  State<HoldEmergencyButton> createState() => _HoldEmergencyButtonState();
}

class _HoldEmergencyButtonState extends State<HoldEmergencyButton>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  Timer? _holdTimer;
  Timer? _hintTimer;
  int? _activePointerId;
  final Set<int> _pressedPointers = <int>{};
  Offset? _downPosition;
  bool _showTapHint = false;
  bool _triggeredInHold = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller =
        AnimationController(vsync: this, duration: widget.holdDuration)
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) {
              _fireTrigger();
            }
          });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      final active = _activePointerId;
      if (active != null) {
        _cancelHold(active);
      }
      _pressedPointers.clear();
    }
  }

  @override
  void didUpdateWidget(covariant HoldEmergencyButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.holdDuration != widget.holdDuration) {
      _controller.duration = widget.holdDuration;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _holdTimer?.cancel();
    _hintTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _fireTrigger() {
    if (_triggeredInHold || !mounted) return;
    _triggeredInHold = true;
    _holdTimer?.cancel();
    _activePointerId = null;
    _downPosition = null;
    HapticFeedback.heavyImpact();
    widget.onTriggered();
    _controller.reset();
  }

  void _startHold(int pointerId, Offset position) {
    if (_activePointerId != null) return;
    _holdTimer?.cancel();
    _activePointerId = pointerId;
    _downPosition = position;
    _triggeredInHold = false;
    HapticFeedback.selectionClick();
    setState(() => _showTapHint = false);
    unawaited(_controller.forward(from: 0));
    _holdTimer = Timer(widget.holdDuration, _fireTrigger);
  }

  void _handleMove(int pointerId, Offset position) {
    if (_activePointerId != pointerId) return;
    final start = _downPosition;
    if (start != null && (position - start).distance > 18) {
      _cancelHold(pointerId);
    }
  }

  void _cancelHold(int pointerId) {
    if (_activePointerId != pointerId) return;
    _holdTimer?.cancel();
    _activePointerId = null;
    _downPosition = null;
    if (_controller.isAnimating && !_triggeredInHold) {
      _controller.reset();
      _hintTimer?.cancel();
      setState(() => _showTapHint = true);
      _hintTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _showTapHint = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalSeconds = (widget.holdDuration.inMilliseconds / 1000)
        .ceil()
        .clamp(1, 60);
    return Semantics(
      button: true,
      label: AppStrings.current.emergencyIdleLabel(totalSeconds),
      excludeSemantics: true,
      onLongPress: _fireTrigger,
      child: Listener(
        onPointerDown: (e) {
          _pressedPointers.add(e.pointer);
          if (_pressedPointers.length == 1 && !_triggeredInHold) {
            _startHold(e.pointer, e.position);
          }
        },
        onPointerMove: (e) => _handleMove(e.pointer, e.position),
        onPointerUp: (e) {
          _pressedPointers.remove(e.pointer);
          _cancelHold(e.pointer);
          if (_pressedPointers.isEmpty) {
            _triggeredInHold = false;
          }
        },
        onPointerCancel: (e) {
          _pressedPointers.remove(e.pointer);
          _cancelHold(e.pointer);
          if (_pressedPointers.isEmpty) {
            _triggeredInHold = false;
          }
        },
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final progress = _controller.value;
            final remainingSeconds =
                ((1 - progress) * (widget.holdDuration.inMilliseconds / 1000))
                    .ceil()
                    .clamp(1, totalSeconds);
            final message = progress > 0
                ? AppStrings.current.emergencyHoldingLabel(remainingSeconds)
                : _showTapHint
                ? AppStrings.current.emergencyTapHint(totalSeconds)
                : null;
            return SizedBox.square(
              dimension: HoldEmergencyButton.diameter,
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  if (message != null)
                    Positioned(
                      right: HoldEmergencyButton.diameter + 14,
                      bottom: 10,
                      child: _HintBubble(message),
                    ),
                  // Grows past the finger that covers it.
                  Positioned.fill(
                    child: Transform.scale(
                      scale: 1 + 0.18 * math.min(1, progress * 8),
                      child: _SosDisc(progress: progress),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SosDisc extends StatelessWidget {
  const _SosDisc({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.dangerCard,
        shape: BoxShape.circle,
        border:
            AppSpacing.inkOutline ?? Border.all(color: Colors.white, width: 3),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.dangerCard.withAlpha(90),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          if (progress > 0)
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 4,
                  color: Colors.white,
                  backgroundColor: Colors.white.withAlpha(70),
                ),
              ),
            ),
          // The label must stay inside the disc at any text size.
          const Padding(
            padding: EdgeInsets.all(11),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'SOS',
                style: TextStyle(
                  fontSize: 19,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// How to use the button, shown beside it only while it is touched.
class _HintBubble extends StatelessWidget {
  const _HintBubble(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: math.min(280, MediaQuery.sizeOf(context).width - 120),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.dangerCard,
          borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
          border: AppSpacing.inkOutline,
          boxShadow: AppShadows.hero,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Text(
            message,
            style: const TextStyle(
              fontSize: 15,
              height: 1.3,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

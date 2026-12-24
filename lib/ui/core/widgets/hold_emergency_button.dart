import 'dart:async';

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
            return Container(
              height: 52,
              width: double.infinity,
              decoration: BoxDecoration(
                color: AppColors.dangerSurface,
                borderRadius: BorderRadius.circular(
                  AppSpacing.soft ? AppSpacing.cardRadius : AppSpacing.r(16),
                ),
                border: AppSpacing.soft
                    ? null
                    : Border.all(color: AppColors.dangerBorder, width: 2),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  if (progress > 0)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: progress,
                        heightFactor: 1,
                        child: Container(
                          color: AppColors.dangerBorder.withAlpha(48),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(
                          Icons.warning_amber_rounded,
                          color: AppColors.dangerText,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            progress > 0
                                ? AppStrings.current.emergencyHoldingLabel(
                                    remainingSeconds,
                                  )
                                : _showTapHint
                                ? AppStrings.current.emergencyTapHint(
                                    totalSeconds,
                                  )
                                : AppStrings.current.emergencyIdleLabel(
                                    totalSeconds,
                                  ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.dangerText,
                            ),
                          ),
                        ),
                      ],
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

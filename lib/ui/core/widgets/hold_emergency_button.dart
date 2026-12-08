import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _holdTimer;
  Timer? _hintTimer;
  Offset? _downPosition;
  bool _showTapHint = false;
  bool _triggeredInHold = false;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(vsync: this, duration: widget.holdDuration)
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) {
              _fireTrigger();
            }
          });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _hintTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _fireTrigger() {
    if (_triggeredInHold || !mounted) return;
    _triggeredInHold = true;
    _holdTimer?.cancel();
    _downPosition = null;
    HapticFeedback.heavyImpact();
    widget.onTriggered();
    _controller.reset();
  }

  void _startHold(Offset position) {
    _holdTimer?.cancel();
    _downPosition = position;
    _triggeredInHold = false;
    HapticFeedback.selectionClick();
    setState(() => _showTapHint = false);
    unawaited(_controller.forward(from: 0));
    _holdTimer = Timer(widget.holdDuration, _fireTrigger);
  }

  void _handleMove(Offset position) {
    final start = _downPosition;
    if (start != null && (position - start).distance > 18) {
      _cancelHold();
    }
  }

  void _cancelHold() {
    _holdTimer?.cancel();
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
    return Listener(
      onPointerDown: (e) => _startHold(e.position),
      onPointerMove: (e) => _handleMove(e.position),
      onPointerUp: (_) => _cancelHold(),
      onPointerCancel: (_) => _cancelHold(),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final progress = _controller.value;
          return Container(
            height: 52,
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.dangerSurface,
              borderRadius: BorderRadius.circular(AppSpacing.r(16)),
              border: Border.all(color: AppColors.dangerBorder, width: 2),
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
                              ? 'Menahan darurat... (${((1 - progress) * 2).ceil()} dtk)'
                              : _showTapHint
                              ? 'Tahan 2 detik tanpa dilepas'
                              : 'DARURAT · tahan 2 detik',
                          maxLines: 1,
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
    );
  }
}

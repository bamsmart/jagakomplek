import 'package:flutter/foundation.dart';

/// Monotonic uptime + wall-clock snapshot attached to guard patrol photos so
/// the server and committee can detect manual phone clock tampering (F3.5).
@immutable
class ClockIntegritySnapshot {
  const ClockIntegritySnapshot({
    required this.deviceWallTimeUtc,
    required this.monotonicUptimeMs,
    required this.clockDriftSuspected,
  });

  final DateTime deviceWallTimeUtc;
  final int monotonicUptimeMs;
  final bool clockDriftSuspected;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'device_wall_time_utc': deviceWallTimeUtc.toIso8601String(),
        'monotonic_uptime_ms': monotonicUptimeMs,
        'clock_drift_suspected': clockDriftSuspected,
      };
}

/// Tracks elapsed monotonic time since app startup against wall-clock deltas.
/// If a guard changes the phone clock manually by > 5 minutes between captures,
/// [isClockDriftSuspected] flags it without blocking legitimate patrol uploads.
class ClockIntegrityMonitor {
  ClockIntegrityMonitor({DateTime Function()? wallClock})
      : _wallClock = wallClock ?? (() => DateTime.now().toUtc()),
        _bootWallUtc = (wallClock ?? (() => DateTime.now().toUtc()))(),
        _stopwatch = Stopwatch()..start();

  static final ClockIntegrityMonitor instance = ClockIntegrityMonitor();

  final DateTime Function() _wallClock;
  final DateTime _bootWallUtc;
  final Stopwatch _stopwatch;

  /// Maximum tolerated discrepancy between wall-clock delta and monotonic uptime.
  static const Duration maxAllowedDrift = Duration(minutes: 5);

  ClockIntegritySnapshot capture({Duration? overrideMonotonicElapsed}) {
    final nowUtc = _wallClock();
    final monotonic = overrideMonotonicElapsed ?? _stopwatch.elapsed;
    final wallDelta = nowUtc.difference(_bootWallUtc);
    final drift = (wallDelta - monotonic).abs();
    return ClockIntegritySnapshot(
      deviceWallTimeUtc: nowUtc,
      monotonicUptimeMs: monotonic.inMilliseconds,
      clockDriftSuspected: drift > maxAllowedDrift,
    );
  }
}

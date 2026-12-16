import 'dart:async';

import 'package:jaga_komplek/data/services/connectivity_probe_stub.dart'
    if (dart.library.io) 'package:jaga_komplek/data/services/connectivity_probe_io.dart'
    if (dart.library.js_interop) 'package:jaga_komplek/data/services/connectivity_probe_web.dart';

/// Cross-platform connectivity monitor (Android/Desktop DNS probe + Web
/// `window` online/offline events + RPC failure/success signals) used to keep
/// `OfflineSyncQueue.isOnline` accurate and auto-flush queued patrol/payment
/// photos the moment signal returns.
class ConnectivityMonitor {
  ConnectivityMonitor({
    this.probeHost = 'dns.google',
    this.offlinePollInterval = const Duration(seconds: 12),
    Future<bool> Function(String host)? probeOverride,
  }) : _probe = probeOverride ?? probeNetworkReachability;

  final String probeHost;
  final Duration offlinePollInterval;
  final Future<bool> Function(String host) _probe;

  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  Timer? _pollTimer;
  void Function()? _cancelBrowserListener;
  bool _isOnline = true;
  bool _started = false;
  bool _disposed = false;

  bool get isOnline => _isOnline;
  Stream<bool> get onStatusChanged => _controller.stream;

  void start() {
    if (_started || _disposed) return;
    _started = true;
    _cancelBrowserListener = listenBrowserConnectivity(_setOnline);
    unawaited(checkNow());
  }

  Future<bool> checkNow() async {
    if (_disposed) return _isOnline;
    final reachable = await _probe(probeHost);
    _setOnline(reachable);
    await Future<void>.microtask(() {});
    return reachable;
  }

  /// Called when any Supabase/Storage/Firebase request fails with a network
  /// timeout or socket error so offline mode activates immediately without
  /// waiting for the next poll cycle.
  void reportNetworkFailure() {
    _setOnline(false);
  }

  /// Called when any cloud request succeeds so offline mode clears immediately.
  void reportNetworkSuccess() {
    _setOnline(true);
  }

  void _setOnline(bool online) {
    if (_disposed) return;
    final changed = _isOnline != online;
    _isOnline = online;
    if (!online) {
      _ensureOfflinePollTimer();
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
    if (changed && !_controller.isClosed) {
      _controller.add(online);
    }
  }

  void _ensureOfflinePollTimer() {
    if (_pollTimer != null || _disposed || !_started) return;
    _pollTimer = Timer.periodic(offlinePollInterval, (_) {
      unawaited(checkNow());
    });
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    _cancelBrowserListener?.call();
    _cancelBrowserListener = null;
    unawaited(_controller.close());
  }
}

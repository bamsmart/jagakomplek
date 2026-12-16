import 'dart:js_interop';

@JS('navigator.onLine')
external bool get _navigatorOnLine;

@JS('window.addEventListener')
external void _addWindowListener(String event, JSFunction handler);

@JS('window.removeEventListener')
external void _removeWindowListener(String event, JSFunction handler);

Future<bool> probeNetworkReachability(String host) async {
  try {
    return _navigatorOnLine;
  } catch (_) {
    return true;
  }
}

void Function()? listenBrowserConnectivity(
  void Function(bool isOnline) onChanged,
) {
  try {
    final onOnline = (() => onChanged(true)).toJS;
    final onOffline = (() => onChanged(false)).toJS;
    _addWindowListener('online', onOnline);
    _addWindowListener('offline', onOffline);
    return () {
      try {
        _removeWindowListener('online', onOnline);
        _removeWindowListener('offline', onOffline);
      } catch (_) {
        // Ignore teardown errors.
      }
    };
  } catch (_) {
    return null;
  }
}

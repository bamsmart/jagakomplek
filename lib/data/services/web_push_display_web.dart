import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';

/// Defined in `web/push_foreground.js`.
@JS('jkShowForegroundNotification')
external JSPromise<JSBoolean> _jkShowForegroundNotification(
  JSString title,
  JSString body,
  JSString dataJson,
);

/// Shows an FCM message that arrived while the PWA tab is open and focused.
/// FCM does not display those on its own, so without this the resident sees
/// nothing until the app is in the background.
void showWebForegroundNotification({
  required String title,
  required String body,
  required Map<String, dynamic> data,
}) {
  try {
    final stringData = <String, String>{
      for (final e in data.entries) e.key: '${e.value}',
    };
    unawaited(
      _jkShowForegroundNotification(
        title.toJS,
        body.toJS,
        jsonEncode(stringData).toJS,
      ).toDart.catchError((Object err) {
        debugPrint('Skip foreground web notification: $err');
        return false.toJS;
      }),
    );
  } catch (err) {
    // Script not loaded (old cached index.html) or Notification API missing.
    debugPrint('Skip foreground web notification: $err');
  }
}

/// Defined in `web/push_foreground.js`.
@JS('jkEnsureMessagingServiceWorker')
external JSPromise<JSBoolean> _jkEnsureMessagingServiceWorker();

/// Registers `firebase-messaging-sw.js` and waits until it is active, so the
/// first `getToken()` does not fail with "no active Service Worker".
/// Returns false when the worker could not be made ready; `getToken()` still
/// runs then and reports its own error.
Future<bool> ensureWebMessagingServiceWorker() async {
  try {
    final ok = await _jkEnsureMessagingServiceWorker().toDart.timeout(
      const Duration(seconds: 12),
    );
    return ok.toDart;
  } catch (err) {
    // Script not loaded (old cached index.html) or no service worker support.
    debugPrint('Skip messaging service worker warm-up: $err');
    return false;
  }
}

@JS('jkOnNotificationTap')
external set _jkOnNotificationTap(JSFunction? handler);

/// Calls [onTap] with the push `data` when a notification is tapped while the
/// PWA is already open. Pass null to stop listening.
void listenWebNotificationTaps(
  void Function(Map<String, dynamic> data)? onTap,
) {
  _jkOnNotificationTap = onTap == null
      ? null
      : ((JSString dataJson) {
          try {
            final decoded = jsonDecode(dataJson.toDart);
            if (decoded is Map) onTap(Map<String, dynamic>.from(decoded));
          } on FormatException catch (err) {
            debugPrint('Skip notification tap: $err');
          }
        }).toJS;
}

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

import 'dart:js_interop';
import 'dart:typed_data';

@JS('jagaKomplekDownloadBytes')
external JSBoolean _jsDownloadBytes(
  JSUint8Array bytes,
  JSString fileName,
  JSString mimeType,
);

@JS('jagaKomplekPickFileBytes')
external JSPromise<JSUint8Array?> _jsPickFileBytes(JSString accept);

@JS('window.open')
external JSObject? _jsWindowOpen(JSString url, JSString target);

/// Opens [url] in a new tab. Returns false when the browser blocked it.
bool openUrlOnWeb(String url) {
  try {
    return _jsWindowOpen(url.toJS, '_blank'.toJS) != null;
  } on Object {
    return false;
  }
}

@JS('navigator.maxTouchPoints')
external JSNumber? get _jsMaxTouchPoints;

/// Opens the phone app with [phone] filled in. Returns false on devices
/// without a touch screen (a laptop has no dialer to open).
bool openDialerOnWeb(String phone) {
  try {
    if ((_jsMaxTouchPoints?.toDartInt ?? 0) < 1) return false;
    final digits = phone.replaceAll(RegExp('[^0-9+]'), '');
    if (digits.isEmpty) return false;
    _jsWindowOpen('tel:$digits'.toJS, '_self'.toJS);
    return true;
  } on Object {
    return false;
  }
}

/// Triggers a browser file download via `Blob` + `<a download>` in
/// `web/media_capture.js`.
bool downloadBytesOnWeb({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) {
  try {
    return _jsDownloadBytes(bytes.toJS, fileName.toJS, mimeType.toJS).toDart;
  } on Object {
    return false;
  }
}

/// Opens a browser file picker and returns the selected file bytes.
Future<Uint8List?> pickFileBytesOnWeb({required String accept}) async {
  try {
    final result = await _jsPickFileBytes(accept.toJS).toDart;
    return result?.toDart;
  } on Object {
    return null;
  }
}

import 'dart:js_interop';
import 'dart:typed_data';

@JS('jagaKomplekCapturePhoto')
external JSPromise<JSUint8Array?> _jsCapturePhoto(
  JSBoolean preferFront,
  JSNumber maxDimension,
  JSNumber jpegQuality,
);

@JS('jagaKomplekPickImage')
external JSPromise<JSUint8Array?> _jsPickImage(
  JSNumber maxDimension,
  JSNumber jpegQuality,
);

/// Web/PWA camera capture backed by `navigator.mediaDevices.getUserMedia` +
/// `<canvas>` JPEG compression in `web/media_capture.js` (F3.4 / P1.2 / F5.3).
Future<Uint8List?> captureWebPhoto({
  required bool preferFrontCamera,
  required int maxDimension,
  required int jpegQuality,
}) async {
  final result = await _jsCapturePhoto(
    preferFrontCamera.toJS,
    maxDimension.toJS,
    jpegQuality.toJS,
  ).toDart;
  return result?.toDart;
}

Future<Uint8List?> pickWebImage({
  required int maxDimension,
  required int jpegQuality,
}) async {
  final result = await _jsPickImage(
    maxDimension.toJS,
    jpegQuality.toJS,
  ).toDart;
  return result?.toDart;
}

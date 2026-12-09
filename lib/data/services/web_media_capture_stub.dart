import 'dart:typed_data';

/// Non-web stub for PWA camera capture bridge (F3.4 / P1.2).
Future<Uint8List?> captureWebPhoto({
  required bool preferFrontCamera,
  required int maxDimension,
  required int jpegQuality,
}) async =>
    null;

Future<Uint8List?> pickWebImage({
  required int maxDimension,
  required int jpegQuality,
}) async =>
    null;

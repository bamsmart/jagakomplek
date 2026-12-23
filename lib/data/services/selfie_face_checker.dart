import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';

/// Memeriksa apakah foto selfie berisi wajah, langsung di HP.
class SelfieFaceChecker {
  const SelfieFaceChecker({
    MethodChannel channel = const MethodChannel(
      PlatformMediaOcrService.channelName,
    ),
  }) : _channel = channel;

  static SelfieFaceChecker instance = const SelfieFaceChecker();

  final MethodChannel _channel;

  /// `null` bila HP atau browser ini tidak bisa memeriksa wajah. Itu tidak
  /// boleh menghalangi absen.
  Future<bool?> hasFace(Uint8List bytes) async {
    if (kIsWeb) return null;
    try {
      return await _channel
          .invokeMethod<bool>('detectFace', <String, dynamic>{'bytes': bytes})
          .timeout(const Duration(seconds: 8), onTimeout: () => null);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

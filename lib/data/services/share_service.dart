import 'package:flutter/services.dart';

/// Shares invite links and PINs through the Android share sheet (WhatsApp is
/// the usual pick). Where sharing is unavailable (web, tests) the text is
/// copied to the clipboard instead.
abstract final class ShareService {
  static const MethodChannel _channel = MethodChannel(
    'com.yubana.jagakomplek/media_ocr',
  );

  /// Returns true when the share sheet opened, false when the text was copied.
  static Future<bool> shareText(String text) async {
    try {
      final opened = await _channel.invokeMethod<bool>(
        'shareText',
        <String, Object?>{'text': text},
      );
      if (opened ?? false) return true;
    } on MissingPluginException {
      // Web or tests: fall through to the clipboard.
    } on PlatformException {
      // No share target: fall through to the clipboard.
    }
    await Clipboard.setData(ClipboardData(text: text));
    return false;
  }
}

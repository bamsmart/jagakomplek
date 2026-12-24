import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/data/services/share_service_stub.dart'
    if (dart.library.js_interop) 'package:jaga_komplek/data/services/share_service_web.dart'
    as web_share;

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

  /// Opens a WhatsApp chat with [phone] (`62...`) and [text] filled in.
  /// Falls back to the share sheet, then the clipboard. Returns false only
  /// when the text was copied.
  static Future<bool> openWhatsApp({
    required String phone,
    required String text,
  }) async {
    try {
      final opened = await _channel.invokeMethod<bool>(
        'openWhatsApp',
        <String, Object?>{'phone': phone, 'text': text},
      );
      if (opened ?? false) return true;
    } on MissingPluginException {
      // Web or tests: fall through to the share sheet.
    } on PlatformException {
      // WhatsApp missing: fall through to the share sheet.
    }
    return shareText(text);
  }

  /// Opens the phone app with [phone] filled in, ready to call. Where no
  /// dialer is available (laptop browser, tests) the number is copied instead. Returns
  /// false only when the number was copied or is empty.
  static Future<bool> openDialer(String phone) async {
    final number = phone.trim();
    if (number.isEmpty) return false;
    if (kIsWeb && web_share.openDialerOnWeb(number)) return true;
    try {
      final opened = await _channel.invokeMethod<bool>(
        'openDialer',
        <String, Object?>{'phone': number},
      );
      if (opened ?? false) return true;
    } on MissingPluginException {
      // Web or tests: fall through to the clipboard.
    } on PlatformException {
      // No phone app: fall through to the clipboard.
    }
    await Clipboard.setData(ClipboardData(text: number));
    return false;
  }

  /// Opens an https [url] in the browser. Where that is not possible the
  /// address is copied instead and false is returned.
  static Future<bool> openUrl(String url) async {
    if (kIsWeb) {
      if (web_share.openUrlOnWeb(url)) return true;
    } else {
      try {
        final opened = await _channel.invokeMethod<bool>(
          'openUrl',
          <String, Object?>{'url': url},
        );
        if (opened ?? false) return true;
      } on MissingPluginException {
        // Tests: fall through to the clipboard.
      } on PlatformException {
        // No browser: fall through to the clipboard.
      }
    }
    await Clipboard.setData(ClipboardData(text: url));
    return false;
  }

  static Future<bool> shareBytes({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required String subject,
  }) async {
    if (kIsWeb) {
      return web_share.downloadBytesOnWeb(
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
      );
    }
    try {
      final opened = await _channel.invokeMethod<bool>(
        'shareBytes',
        <String, Object?>{
          'bytes': bytes,
          'fileName': fileName,
          'mimeType': mimeType,
          'subject': subject,
        },
      );
      if (opened ?? false) return true;
    } on Exception {
      // Fallback
    }
    return false;
  }

  /// Picks a local file (e.g. `.xlsx`) as raw bytes on Web/PWA.
  static Future<Uint8List?> pickFileBytes({required String accept}) async {
    if (kIsWeb) {
      return web_share.pickFileBytesOnWeb(accept: accept);
    }
    return null;
  }
}

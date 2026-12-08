import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/data/services/web_media_capture_stub.dart'
    if (dart.library.js_interop) 'package:jaga_komplek/data/services/web_media_capture_web.dart';

/// Result returned from a native camera capture or gallery selection.
@immutable
class CapturedMediaResult {
  const CapturedMediaResult({
    required this.bytes,
    this.filePath,
    this.ocrRawText,
    this.isSimulated = false,
  });

  final Uint8List bytes;
  final String? filePath;
  final String? ocrRawText;
  final bool isSimulated;
}

/// Contact selected from the phone's native address book (zero `READ_CONTACTS`
/// runtime permission needed on Android via `Intent.ACTION_PICK`).
@immutable
class PickedContact {
  const PickedContact({required this.name, required this.phone});

  final String name;
  final String phone;
}

/// Typed exception for camera, gallery, or on-device ML Kit OCR failures.
class MediaOcrException implements Exception {
  const MediaOcrException({
    required this.code,
    required this.message,
    this.isPluginUnavailable = false,
  });

  final String code;
  final String message;

  /// True when running on a platform/test environment without the native Android channel.
  final bool isPluginUnavailable;

  @override
  String toString() => 'MediaOcrException($code): $message';
}

/// Abstraction over device camera capture, gallery picker, and on-device OCR
/// so UI flows work with real Android hardware and stay 100% testable in widget tests.
abstract interface class DeviceMediaOcrService {
  /// Default compression: sharp enough for OCR of transfer receipts (~200 KB).
  static const int defaultMaxDimension = 1600;
  static const int defaultJpegQuality = 82;

  /// Patrol & selfie photos only prove presence: ~70–120 KB per photo keeps
  /// storage, upload quota and RAM low on cheap guard phones.
  static const int patrolMaxDimension = 1024;
  static const int patrolJpegQuality = 70;

  Future<CapturedMediaResult?> capturePhoto({
    bool preferFrontCamera = false,
    bool runOcr = false,
    int maxDimension = defaultMaxDimension,
    int jpegQuality = defaultJpegQuality,
  });

  Future<CapturedMediaResult?> pickImageFromGallery({bool runOcr = false});

  /// Selects multiple receipt/proof images at once (up to [maxCount]) and
  /// optionally runs on-device ML Kit OCR on each image (`#13`).
  Future<List<CapturedMediaResult>> pickMultipleImagesFromGallery({
    bool runOcr = true,
    int maxCount = 10,
  }) async {
    final single = await pickImageFromGallery(runOcr: runOcr);
    return single == null
        ? const <CapturedMediaResult>[]
        : <CapturedMediaResult>[single];
  }

  /// Opens the phone's native contact picker (`#5`) and returns name + phone.
  Future<PickedContact?> pickContact() async => null;

  Future<String> recognizeText({
    required Uint8List imageBytes,
    String? filePath,
  });

  /// Recovers a native camera capture if Android killed the Flutter process
  /// while the camera activity was open (common on 2–3 GB RAM phones).
  Future<CapturedMediaResult?> recoverLostPhoto() async => null;
}

/// Default production implementation backed by Android's `MainActivity` MethodChannel
/// (`MediaStore.ACTION_IMAGE_CAPTURE`, Android Photo Picker, and Google ML Kit OCR).
class PlatformMediaOcrService implements DeviceMediaOcrService {
  const PlatformMediaOcrService({
    MethodChannel channel = const MethodChannel(channelName),
  }) : _channel = channel;

  static const String channelName = 'com.yubana.jagakomplek/media_ocr';

  final MethodChannel _channel;

  @override
  Future<CapturedMediaResult?> capturePhoto({
    bool preferFrontCamera = false,
    bool runOcr = false,
    int maxDimension = DeviceMediaOcrService.defaultMaxDimension,
    int jpegQuality = DeviceMediaOcrService.defaultJpegQuality,
  }) async {
    if (kIsWeb) {
      try {
        final bytes = await captureWebPhoto(
          preferFrontCamera: preferFrontCamera,
          maxDimension: maxDimension,
          jpegQuality: jpegQuality,
        );
        if (bytes == null) return null;
        if (bytes.isEmpty) {
          throw const MediaOcrException(
            code: 'EMPTY_IMAGE',
            message: 'Data foto kosong. Silakan ambil ulang.',
          );
        }
        return CapturedMediaResult(bytes: bytes);
      } on MediaOcrException {
        rethrow;
      } catch (e) {
        throw MediaOcrException(
          code: 'WEB_CAMERA_ERROR',
          message: e.toString().replaceFirst('Exception: ', ''),
        );
      }
    }
    try {
      final raw = await _channel
          .invokeMapMethod<String, dynamic>('capturePhoto', <String, dynamic>{
            'preferFrontCamera': preferFrontCamera,
            'runOcr': runOcr,
            'maxDimension': maxDimension,
            'jpegQuality': jpegQuality,
          });
      return _decodeMediaMap(raw);
    } on MissingPluginException {
      throw const MediaOcrException(
        code: 'UNSUPPORTED_PLATFORM',
        message: 'Kamera native tidak tersedia di perangkat/lingkungan ini.',
        isPluginUnavailable: true,
      );
    } on PlatformException catch (e) {
      throw MediaOcrException(
        code: e.code,
        message: e.message ?? 'Gagal membuka kamera.',
      );
    }
  }

  @override
  Future<CapturedMediaResult?> pickImageFromGallery({
    bool runOcr = false,
  }) async {
    if (kIsWeb) {
      try {
        final bytes = await pickWebImage(
          maxDimension: DeviceMediaOcrService.defaultMaxDimension,
          jpegQuality: DeviceMediaOcrService.defaultJpegQuality,
        );
        if (bytes == null) return null;
        if (bytes.isEmpty) {
          throw const MediaOcrException(
            code: 'EMPTY_IMAGE',
            message: 'Data foto kosong. Silakan pilih ulang.',
          );
        }
        return CapturedMediaResult(bytes: bytes);
      } on MediaOcrException {
        rethrow;
      } catch (e) {
        throw MediaOcrException(
          code: 'WEB_PICKER_ERROR',
          message: e.toString().replaceFirst('Exception: ', ''),
        );
      }
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'pickImage',
        <String, dynamic>{'runOcr': runOcr},
      );
      return _decodeMediaMap(raw);
    } on MissingPluginException {
      throw const MediaOcrException(
        code: 'UNSUPPORTED_PLATFORM',
        message: 'Galeri native tidak tersedia di perangkat/lingkungan ini.',
        isPluginUnavailable: true,
      );
    } on PlatformException catch (e) {
      throw MediaOcrException(
        code: e.code,
        message: e.message ?? 'Gagal memilih foto dari galeri.',
      );
    }
  }

  @override
  Future<List<CapturedMediaResult>> pickMultipleImagesFromGallery({
    bool runOcr = true,
    int maxCount = 10,
  }) async {
    if (kIsWeb) {
      final single = await pickImageFromGallery(runOcr: runOcr);
      return single == null
          ? const <CapturedMediaResult>[]
          : <CapturedMediaResult>[single];
    }
    try {
      final rawList = await _channel.invokeListMethod<dynamic>(
        'pickMultipleImages',
        <String, dynamic>{'runOcr': runOcr, 'maxCount': maxCount},
      );
      if (rawList == null || rawList.isEmpty) {
        return const <CapturedMediaResult>[];
      }
      final results = <CapturedMediaResult>[];
      for (final item in rawList) {
        if (item is Map) {
          final decoded = _decodeMediaMap(Map<String, dynamic>.from(item));
          if (decoded != null) results.add(decoded);
        }
      }
      return results;
    } on MissingPluginException {
      throw const MediaOcrException(
        code: 'UNSUPPORTED_PLATFORM',
        message: 'Pemilih banyak foto tidak tersedia di perangkat ini.',
        isPluginUnavailable: true,
      );
    } on PlatformException catch (e) {
      throw MediaOcrException(
        code: e.code,
        message: e.message ?? 'Gagal memilih banyak foto dari galeri.',
      );
    }
  }

  @override
  Future<PickedContact?> pickContact() async {
    if (kIsWeb) {
      throw const MediaOcrException(
        code: 'UNSUPPORTED_PLATFORM',
        message: 'Pilih kontak langsung tersedia di aplikasi Android.',
        isPluginUnavailable: true,
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'pickContact',
      );
      if (raw == null) return null;
      final phone = (raw['phone'] as String?)?.trim() ?? '';
      final name = (raw['name'] as String?)?.trim() ?? '';
      if (phone.isEmpty) return null;
      return PickedContact(name: name, phone: phone);
    } on MissingPluginException {
      throw const MediaOcrException(
        code: 'UNSUPPORTED_PLATFORM',
        message: 'Pemilih kontak HP tidak tersedia di lingkungan ini.',
        isPluginUnavailable: true,
      );
    } on PlatformException catch (e) {
      throw MediaOcrException(
        code: e.code,
        message: e.message ?? 'Gagal memilih kontak dari HP.',
      );
    }
  }

  @override
  Future<String> recognizeText({
    required Uint8List imageBytes,
    String? filePath,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'recognizeText',
        <String, dynamic>{'bytes': imageBytes, 'filePath': filePath},
      );
      return (raw?['rawText'] as String?) ?? '';
    } on MissingPluginException {
      throw const MediaOcrException(
        code: 'UNSUPPORTED_PLATFORM',
        message: 'OCR on-device tidak tersedia di perangkat/lingkungan ini.',
        isPluginUnavailable: true,
      );
    } on PlatformException catch (e) {
      throw MediaOcrException(
        code: e.code,
        message: e.message ?? 'Gagal memindai teks OCR.',
      );
    }
  }

  @override
  Future<CapturedMediaResult?> recoverLostPhoto() async {
    if (kIsWeb) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'recoverLostPhoto',
      );
      return _decodeMediaMap(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  CapturedMediaResult? _decodeMediaMap(Map<String, dynamic>? raw) {
    if (raw == null) return null;
    final bytes = raw['bytes'];
    if (bytes is! Uint8List || bytes.isEmpty) {
      throw const MediaOcrException(
        code: 'EMPTY_IMAGE',
        message: 'Data foto kosong. Silakan ambil ulang.',
      );
    }
    return CapturedMediaResult(
      bytes: bytes,
      filePath: raw['filePath'] as String?,
      ocrRawText: raw['ocrText'] as String?,
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';

/// One GPS reading used to stamp a patrol photo.
@immutable
class LocationFix {
  const LocationFix({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    this.isMocked = false,
    this.isApproximate = false,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;

  /// True when Android reports the fix came from a mock-location app.
  final bool isMocked;

  /// True when the person only allowed "Perkiraan" (approximate) location on
  /// Android 12+, so the fix can be off by a kilometre or more.
  final bool isApproximate;
}

/// Typed failure for GPS problems, with a resident/guard-friendly message.
class LocationException implements Exception {
  const LocationException({
    required this.code,
    required this.message,
    this.isPluginUnavailable = false,
  });

  final String code;
  final String message;

  /// True on platforms/tests where the native location plugin is missing.
  final bool isPluginUnavailable;

  @override
  String toString() => 'LocationException($code): $message';
}

/// Opens the phone setting that fixes a [LocationException]: the GPS switch,
/// or this app's permissions. Returns false where the platform has none.
Future<bool> openLocationSettingsFor(String code) async {
  try {
    return code == 'GPS_OFF'
        ? await Geolocator.openLocationSettings()
        : await Geolocator.openAppSettings();
  } catch (_) {
    return false;
  }
}

/// Abstraction over the device GPS so patrol screens stay testable.
abstract interface class DeviceLocationService {
  /// Returns a fresh fix or throws [LocationException].
  Future<LocationFix> currentFix();
}

/// Production implementation backed by `geolocator` (Android + Web/PWA).
class GeolocatorLocationService implements DeviceLocationService {
  const GeolocatorLocationService({this.timeout = const Duration(seconds: 15)});

  final Duration timeout;

  @override
  Future<LocationFix> currentFix() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const LocationException(
          code: 'GPS_OFF',
          message: 'GPS HP mati. Nyalakan Lokasi lalu coba lagi.',
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw const LocationException(
          code: 'GPS_DENIED',
          message:
              'Izin lokasi ditolak. Buka Pengaturan > Aplikasi > Jaga Komplek > Izin, lalu izinkan Lokasi.',
        );
      }
      final isApproximate = await _isApproximateOnly();
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeout,
        ),
      );
      return LocationFix(
        latitude: pos.latitude,
        longitude: pos.longitude,
        accuracyMeters: pos.accuracy,
        isMocked: pos.isMocked,
        isApproximate: isApproximate,
      );
    } on LocationException {
      rethrow;
    } on MissingPluginException {
      throw const LocationException(
        code: 'UNSUPPORTED_PLATFORM',
        message: 'GPS tidak tersedia di perangkat ini.',
        isPluginUnavailable: true,
      );
    } catch (e) {
      final safe = SensitiveRedactor.redact('$e', singleLine: true);
      debugPrint('GPS error: $safe');
      throw const LocationException(
        code: 'GPS_ERROR',
        message:
            'Lokasi belum didapat. Pastikan di tempat terbuka lalu coba lagi.',
      );
    }
  }

  /// Android 12+ lets the person grant only approximate location. Platforms
  /// without the check (web) count as precise.
  static Future<bool> _isApproximateOnly() async {
    try {
      return await Geolocator.getLocationAccuracy() ==
          LocationAccuracyStatus.reduced;
    } catch (_) {
      return false;
    }
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Reads and caches the running application version (`versionName+versionCode`).
///
/// On Android this queries `PackageManager` via the existing native channel so
/// CI `--build-name` / `--build-number` overrides are reflected automatically.
/// On Web or widget tests without the Android channel, it falls back to
/// `--dart-define=APP_VERSION=...` or [fallbackVersion] (matching `pubspec.yaml`).
abstract final class AppVersionInfo {
  static const String fallbackVersion = '1.0.0+1';
  static const String _envVersion = String.fromEnvironment('APP_VERSION');
  static const MethodChannel _channel = MethodChannel(
    'com.yubana.jagakomplek/media_ocr',
  );

  static String? _resolved;
  static Future<String>? _inFlight;

  /// Best-known version string available synchronously for first-frame render.
  static String get current =>
      _resolved ?? (_envVersion.isNotEmpty ? _envVersion : fallbackVersion);

  /// Resolves and caches the runtime version string once per process.
  static Future<String> resolve() {
    if (_resolved != null) return Future<String>.value(_resolved!);
    return _inFlight ??= _load();
  }

  /// `versionCode` from `versionName+versionCode`, or null when absent.
  static int? buildNumberOf(String version) {
    final plus = version.lastIndexOf('+');
    return int.tryParse(plus < 0 ? version : version.substring(plus + 1));
  }

  @visibleForTesting
  static void debugReset({String? override}) {
    _resolved = override;
    _inFlight = null;
  }

  static Future<String> _load() async {
    if (_envVersion.isNotEmpty) {
      _resolved = _envVersion;
      return _resolved!;
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final raw = await _channel.invokeMethod<String>('appVersion');
        final cleaned = raw?.trim();
        if (cleaned != null && cleaned.isNotEmpty) {
          _resolved = cleaned;
          return _resolved!;
        }
      } on Object {
        // Channel unavailable (e.g. unit/widget tests); fall back cleanly.
      }
    }
    _resolved = fallbackVersion;
    return _resolved!;
  }
}

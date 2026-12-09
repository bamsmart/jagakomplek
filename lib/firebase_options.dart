// Zero-secret Firebase configuration injected at build time via `--dart-define`
// or `--dart-define-from-file=.env` (never commit live API keys to Git).
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Build-time [FirebaseOptions] for Jaga Komplek.
///
/// Provide values via `--dart-define-from-file=.env` (local) or GitHub Secrets
/// (CI/CD). When keys are omitted (e.g. Demo Mode or CI test builds),
/// [isCurrentPlatformConfigured] returns `false` and Firebase init is skipped.
class DefaultFirebaseOptions {
  static const String _projectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
  );
  static const String _messagingSenderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  );
  static const String _storageBucket = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
  );
  static const String _authDomain = String.fromEnvironment(
    'FIREBASE_AUTH_DOMAIN',
  );
  static const String _measurementId = String.fromEnvironment(
    'FIREBASE_MEASUREMENT_ID',
  );
  static const String _webApiKey = String.fromEnvironment(
    'FIREBASE_WEB_API_KEY',
  );
  static const String _webAppId = String.fromEnvironment('FIREBASE_WEB_APP_ID');
  static const String _androidApiKey = String.fromEnvironment(
    'FIREBASE_ANDROID_API_KEY',
  );
  static const String _androidAppId = String.fromEnvironment(
    'FIREBASE_ANDROID_APP_ID',
  );

  static bool get isCurrentPlatformConfigured {
    if (kIsWeb) {
      return _webApiKey.isNotEmpty &&
          _webAppId.isNotEmpty &&
          _messagingSenderId.isNotEmpty &&
          _projectId.isNotEmpty;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return _androidApiKey.isNotEmpty &&
          _androidAppId.isNotEmpty &&
          _messagingSenderId.isNotEmpty &&
          _projectId.isNotEmpty;
    }
    return false;
  }

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions belum dikonfigurasi untuk platform ini ($defaultTargetPlatform).',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: _webApiKey,
    appId: _webAppId,
    messagingSenderId: _messagingSenderId,
    projectId: _projectId,
    authDomain: _authDomain,
    storageBucket: _storageBucket,
    measurementId: _measurementId,
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: _androidApiKey,
    appId: _androidAppId,
    messagingSenderId: _messagingSenderId,
    projectId: _projectId,
    storageBucket: _storageBucket,
  );
}

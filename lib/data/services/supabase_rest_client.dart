import 'package:flutter/foundation.dart';

/// Environment configuration injected via `--dart-define` or `--dart-define-from-file=.env`.
/// Keeps zero hardcoded credentials in source code.
@immutable
class BackendEnvironment {
  const BackendEnvironment({
    required this.supabaseUrl,
    required this.supabasePublishableKey,
    required this.demoModeFlag,
    this.firebaseWebVapidKey = '',
  });

  /// Reads compile-time environment values without embedding secrets in code.
  ///
  /// Supports both canonical keys (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`)
  /// and `.env` / legacy aliases (`PROJECT_URL`, `SUPABASE_KEY`, `SUPABASE_ANON_KEY`).
  factory BackendEnvironment.fromDartDefines() {
    const rawUrl = String.fromEnvironment('SUPABASE_URL');
    const altUrl = String.fromEnvironment('PROJECT_URL');
    const rawPubKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
    const altKey = String.fromEnvironment('SUPABASE_KEY');
    const legacyAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
    const vapidKey = String.fromEnvironment('FIREBASE_WEB_VAPID_KEY');
    const explicitDemo = bool.fromEnvironment('DEMO_MODE', defaultValue: true);

    final resolvedUrl = rawUrl.trim().isNotEmpty ? rawUrl : altUrl;
    final resolvedKey = rawPubKey.trim().isNotEmpty
        ? rawPubKey
        : (altKey.trim().isNotEmpty ? altKey : legacyAnonKey);

    final env = BackendEnvironment(
      supabaseUrl: resolvedUrl.trim(),
      supabasePublishableKey: resolvedKey.trim(),
      firebaseWebVapidKey: vapidKey.trim(),
      demoModeFlag: explicitDemo,
    );
    assertSafeReleaseConfig(env);
    return env;
  }

  /// Guards against shipping a release build with real Supabase credentials
  /// while `DEMO_MODE` was accidentally left `true` (T-14).
  static void assertSafeReleaseConfig(
    BackendEnvironment env, {
    bool isRelease = kReleaseMode,
  }) {
    if (isRelease && env.demoModeFlag && env.isConfigured) {
      throw StateError(
        'Release build with Supabase config must pass --dart-define=DEMO_MODE=false',
      );
    }
  }

  /// False in release builds (`--dart-define=DEMO_MODE=false`). Pilot demo
  /// data, demo accounts and local-only complexes are only allowed when
  /// this is true, so nothing from the trial mode leaks into production,
  /// even when the server settings are missing from the build.
  static const bool isDemoBuild = bool.fromEnvironment(
    'DEMO_MODE',
    defaultValue: true,
  );

  /// Shown when a release build cannot reach its server.
  static const String serverNotReadyMessage =
      'Server belum tersambung. Aplikasi ini belum bisa dipakai; hubungi '
      'pengelola aplikasi. Data uji coba tidak tersedia di versi rilis.';

  final String supabaseUrl;
  final String supabasePublishableKey;
  final String firebaseWebVapidKey;

  /// Explicit `DEMO_MODE` compile-time flag (`--dart-define=DEMO_MODE=false` for prod).
  final bool demoModeFlag;

  /// Legacy alias kept for compatibility with existing callers/tests.
  String get supabaseAnonKey => supabasePublishableKey;

  bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

  /// True when running in pilot demo mode (either explicitly enabled or no
  /// remote Supabase environment has been configured yet).
  bool get isDemoMode => demoModeFlag || !isConfigured;

  /// True when production mode (`DEMO_MODE=false`) is requested AND Supabase
  /// URL + publishable key are both present.
  bool get isProductionBackendReady => !demoModeFlag && isConfigured;
}

/// Callback returning the latest Firebase Auth ID token (`role=authenticated`)
/// passed to Supabase Third-Party Auth on every request.
typedef FirebaseIdTokenProvider = Future<String?> Function();

/// Pluggable REST/RPC contract for Supabase Postgres endpoints (`0003`–`0008`).
abstract interface class SupabaseRpcTransport {
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  );

  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  );
}

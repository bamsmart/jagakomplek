import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/app_version.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';

/// Rate-limited uncaught error reporter writing lightweight crash/exception
/// logs to Supabase `client_errors` on Web/PWA and Android (`F10.10`).
class ClientErrorReporter {
  ClientErrorReporter({
    required this.rpcGateway,
    this.appVersion,
    this.minInterval = const Duration(seconds: 10),
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  final SupabaseRpcGateway rpcGateway;

  /// Fixed version for tests; otherwise the running app's real version.
  final String? appVersion;
  final Duration minInterval;
  final DateTime Function() _clock;

  DateTime? _lastReportedAt;
  String? _lastSignature;

  /// Returns `true` if this error should be sent (dedupes rapid identical errors
  /// so a build/render loop never spams Supabase).
  bool shouldReport(String signature) {
    final now = _clock();
    final last = _lastReportedAt;
    if (last != null &&
        _lastSignature == signature &&
        now.difference(last) < minInterval) {
      return false;
    }
    _lastReportedAt = now;
    _lastSignature = signature;
    return true;
  }

  /// Strips bearer tokens, JWTs, API keys, emails, and long phone/account
  /// numbers before sending diagnostics to Supabase `client_errors`.
  static String redactSensitive(String input) =>
      SensitiveRedactor.redact(input);

  Future<void> report({
    required Object error,
    StackTrace? stackTrace,
    String route = '/',
  }) async {
    final message = _truncate(redactSensitive(error.toString()), 400);
    final stack = stackTrace == null
        ? null
        : _truncate(redactSensitive(stackTrace.toString()), 1800);
    if (!shouldReport('$route::$message')) return;
    await rpcGateway.logClientError(
      platform: kIsWeb ? 'web' : defaultTargetPlatform.name,
      appVersion: appVersion ?? await AppVersionInfo.resolve(),
      route: _truncate(route, 120),
      errorMessage: message,
      stackTrace: stack,
    );
  }

  /// Installs global Flutter & PlatformDispatcher handlers once in live mode.
  void installGlobalHandlers({String Function()? currentRoute}) {
    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (details) {
      previousFlutterError?.call(details);
      unawaited(
        report(
          error: details.exception,
          stackTrace: details.stack,
          route: currentRoute?.call() ?? '/',
        ),
      );
    };

    final previousPlatformError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(
        report(
          error: error,
          stackTrace: stack,
          route: currentRoute?.call() ?? '/',
        ),
      );
      return previousPlatformError?.call(error, stack) ?? false;
    };
  }

  static String _truncate(String value, int maxLength) =>
      value.length <= maxLength ? value : value.substring(0, maxLength);
}

import 'package:flutter/foundation.dart';

/// Environment configuration injected via `--dart-define` at build time.
/// Keeps zero hardcoded credentials in source code.
@immutable
class BackendEnvironment {
  const BackendEnvironment({
    required this.supabaseUrl,
    required this.supabaseAnonKey,
  });

  factory BackendEnvironment.fromDartDefines() {
    return const BackendEnvironment(
      supabaseUrl: String.fromEnvironment('SUPABASE_URL'),
      supabaseAnonKey: String.fromEnvironment('SUPABASE_ANON_KEY'),
    );
  }

  final String supabaseUrl;
  final String supabaseAnonKey;

  bool get isConfigured =>
      supabaseUrl.trim().isNotEmpty && supabaseAnonKey.trim().isNotEmpty;
}

/// Pluggable REST/RPC contract for Supabase Postgres endpoints (`0003_rpcs.sql`).
abstract interface class SupabaseRpcTransport {
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  );
}

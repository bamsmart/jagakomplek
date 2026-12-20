import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Private Supabase Storage bucket names matching migration `0008` (F5.1–F5.4).
final class StorageBuckets {
  const StorageBuckets._();

  static const String patrolPhotos = 'patrol-photos';
  static const String selfies = 'selfies';
  static const String paymentProofs = 'payment-proofs';
  static const String expenseReceipts = 'expense-receipts';
  static const String complaints = 'complaints';
  static const String avatars = 'avatars';
}

@immutable
class _CachedSignedUrl {
  const _CachedSignedUrl({required this.url, required this.expiresAtUtc});

  final String url;
  final DateTime expiresAtUtc;

  bool isValidAt(DateTime nowUtc) =>
      nowUtc.isBefore(expiresAtUtc.subtract(const Duration(seconds: 60)));
}

/// Uploads compressed JPEG evidence into complex-scoped private Storage buckets
/// (`{complex_id}/{yyyy}/{mm}/{id}.jpg`) and caches short-lived signed URLs
/// (F5.1–F5.4).
class SupabaseStorageService {
  SupabaseStorageService(this._client);

  final SupabaseClient _client;
  final Map<String, _CachedSignedUrl> _signedUrlCache =
      <String, _CachedSignedUrl>{};

  static String buildScopedPath({
    required String complexId,
    required DateTime timestampUtc,
    required String objectName,
    String? ownerUserId,
  }) {
    final safeComplexId = complexId
        .trim()
        .replaceAll(RegExp(r'\.\.+'), '_')
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final year = timestampUtc.year.toString().padLeft(4, '0');
    final month = timestampUtc.month.toString().padLeft(2, '0');
    final safeName = objectName
        .replaceAll(RegExp(r'\.\.+'), '_')
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final trimmedOwner = ownerUserId?.trim() ?? '';
    if (trimmedOwner.isNotEmpty) {
      final safeOwner = trimmedOwner
          .replaceAll(RegExp(r'\.\.+'), '_')
          .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      return '$safeComplexId/$safeOwner/$year/$month/$safeName';
    }
    return '$safeComplexId/$year/$month/$safeName';
  }

  Future<AppResult<String>> uploadJpeg({
    required String bucket,
    required String complexId,
    required String objectName,
    required Uint8List bytes,
    DateTime? timestampUtc,
    String? ownerUserId,
  }) async {
    if (bytes.isEmpty) {
      return const AppFailure<String>(
        AppException(
          code: 'EMPTY_IMAGE',
          message: 'Foto kosong. Silakan ambil foto ulang.',
        ),
      );
    }
    final path = buildScopedPath(
      complexId: complexId,
      timestampUtc: (timestampUtc ?? DateTime.now()).toUtc(),
      objectName: objectName.endsWith('.jpg') ? objectName : '$objectName.jpg',
      ownerUserId: ownerUserId,
    );
    try {
      await _client.storage
          .from(bucket)
          .uploadBinary(
            path,
            bytes,
            // Avoid `upsert: true` (default is `false`) because PostgreSQL
            // requires an UPDATE RLS policy on `storage.objects` for
            // `ON CONFLICT DO UPDATE`. Since object names are unique operation
            // IDs / timestamps, treat an existing object (409 / Duplicate) as
            // already uploaded.
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          );
      return AppSuccess<String>(path);
    } catch (err) {
      if (err is StorageException) {
        final msg = err.message.toLowerCase();
        if (err.statusCode == '409' ||
            msg.contains('already exists') ||
            msg.contains('duplicate')) {
          return AppSuccess<String>(path);
        }
      }
      return AppFailure<String>(SupabaseErrorMapper.map(err));
    }
  }

  @visibleForTesting
  static bool isInvalidStoragePath(String path) {
    if (path.isEmpty) return true;
    final lower = path.toLowerCase();
    return path.contains('..') ||
        path.contains('\\') ||
        path.contains('\u0000') ||
        path.contains('?') ||
        path.contains('#') ||
        lower.contains('%2e%2e') ||
        path.startsWith('/') ||
        lower.startsWith('http');
  }

  /// Creates or returns a cached signed URL valid for [expiresInSeconds].
  Future<AppResult<String>> getSignedUrl({
    required String bucket,
    required String path,
    int expiresInSeconds = 1800,
  }) async {
    final cleanPath = path.trim();
    if (isInvalidStoragePath(cleanPath)) {
      return const AppFailure<String>(
        AppException(
          code: 'INVALID_STORAGE_PATH',
          message: 'Lokasi foto tidak valid.',
        ),
      );
    }
    final cacheKey = '$bucket::$cleanPath';
    final nowUtc = DateTime.now().toUtc();
    final cached = _signedUrlCache[cacheKey];
    if (cached != null && cached.isValidAt(nowUtc)) {
      return AppSuccess<String>(cached.url);
    }
    try {
      final url = await _client.storage
          .from(bucket)
          .createSignedUrl(cleanPath, expiresInSeconds);
      _signedUrlCache[cacheKey] = _CachedSignedUrl(
        url: url,
        expiresAtUtc: nowUtc.add(Duration(seconds: expiresInSeconds)),
      );
      return AppSuccess<String>(url);
    } catch (err) {
      return AppFailure<String>(SupabaseErrorMapper.map(err));
    }
  }

  /// Small in-memory cache so reopening the same proof does not download it
  /// again; capped to keep low-RAM phones safe.
  static const int _maxCachedDownloads = 12;
  final Map<String, Uint8List> _downloadCache = <String, Uint8List>{};

  /// Downloads a private object with the signed-in session, so Storage RLS
  /// decides who may see it (e.g. payment proofs: bendahara/ketua/pemeriksa
  /// kas, or the resident who sent it).
  Future<AppResult<Uint8List>> downloadBytes({
    required String bucket,
    required String path,
  }) async {
    final cleanPath = path.trim();
    if (isInvalidStoragePath(cleanPath)) {
      return const AppFailure<Uint8List>(
        AppException(
          code: 'INVALID_STORAGE_PATH',
          message: 'Lokasi foto tidak valid.',
        ),
      );
    }
    final cacheKey = '$bucket::$cleanPath';
    final cached = _downloadCache.remove(cacheKey);
    if (cached != null) {
      _downloadCache[cacheKey] = cached;
      return AppSuccess<Uint8List>(cached);
    }
    try {
      final bytes = await _client.storage.from(bucket).download(cleanPath);
      if (bytes.isEmpty) {
        return const AppFailure<Uint8List>(
          AppException(code: 'EMPTY_IMAGE', message: 'Foto kosong di server.'),
        );
      }
      _downloadCache[cacheKey] = bytes;
      while (_downloadCache.length > _maxCachedDownloads) {
        _downloadCache.remove(_downloadCache.keys.first);
      }
      return AppSuccess<Uint8List>(bytes);
    } catch (err) {
      return AppFailure<Uint8List>(SupabaseErrorMapper.map(err));
    }
  }

  void clearCache() {
    _signedUrlCache.clear();
    _downloadCache.clear();
  }
}

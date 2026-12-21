import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';

/// File-backed photo blob store on Android/Desktop using the app's persistent
/// internal storage (`filesDir` via native channel on Android, avoiding
/// OS-evictable `systemTemp`/`cacheDir`) with automatic oldest-file pruning (`#4`)
/// so low-storage phones never crash when queueing offline patrol/payment photos.
OfflinePhotoBlobStore createDefaultOfflinePhotoBlobStore() =>
    FileOfflinePhotoBlobStore();

final class FileOfflinePhotoBlobStore implements OfflinePhotoBlobStore {
  FileOfflinePhotoBlobStore({
    Directory? baseDirectory,
    MethodChannel channel = const MethodChannel(
      'com.yubana.jagakomplek/media_ocr',
    ),
    this.maxStoredFiles = 150,
    this.protectedOperationIds,
  }) : _baseDirectory = baseDirectory,
       _channel = channel;

  @override
  void protectReferences(Set<String> Function() keepReferences) {
    protectedOperationIds = () => <String>{
      for (final ref in keepReferences())
        OfflinePhotoBlobStore.operationIdOf(ref),
    };
  }

  final Directory? _baseDirectory;
  final MethodChannel _channel;
  final int maxStoredFiles;

  /// Operation ids whose photos pruning must keep (queued offline items).
  Set<String> Function()? protectedOperationIds;
  Directory? _cachedDir;

  String _sanitizeOpId(String opId) =>
      opId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  Set<String> _protectedSafeNames() {
    final raw = protectedOperationIds?.call();
    if (raw == null || raw.isEmpty) return const <String>{};
    return raw.map(_sanitizeOpId).toSet();
  }

  bool _isProtectedFile(File file, Set<String> protectedSafeNames) {
    if (protectedSafeNames.isEmpty) return false;
    final name = file.uri.pathSegments.isEmpty
        ? ''
        : file.uri.pathSegments.last;
    final stem = name.endsWith('.jpg')
        ? name.substring(0, name.length - 4)
        : name;
    return protectedSafeNames.contains(stem);
  }

  Future<Directory> _resolveDir() async {
    final existing = _cachedDir;
    if (existing != null) return existing;

    Directory root;
    if (_baseDirectory != null) {
      root = _baseDirectory;
    } else {
      String? persistentPath;
      try {
        persistentPath = await _channel.invokeMethod<String>(
          'getPersistentFilesDir',
        );
      } catch (_) {
        persistentPath = null;
      }
      if (persistentPath != null && persistentPath.trim().isNotEmpty) {
        root = Directory(persistentPath.trim());
      } else {
        root = Directory.systemTemp;
      }
    }

    final dir = Directory('${root.path}/jaga_komplek_offline_photos');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cachedDir = dir;
    return dir;
  }

  Future<void> _pruneIfOverCap(Directory dir) async {
    try {
      final files =
          dir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.jpg'))
              .toList()
            ..sort(
              (a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()),
            );
      final excess = files.length - (maxStoredFiles - 1);
      if (excess <= 0) return;
      final protectedNames = _protectedSafeNames();
      var removed = 0;
      for (final file in files) {
        if (removed >= excess) break;
        if (_isProtectedFile(file, protectedNames)) continue;
        try {
          await file.delete();
          removed++;
        } catch (_) {
          // Best-effort cleanup.
        }
      }
    } catch (_) {
      // Ignore listing errors.
    }
  }

  Future<int> _evictOldestFiles(Directory dir, int count) async {
    var removed = 0;
    try {
      final files =
          dir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.jpg'))
              .toList()
            ..sort(
              (a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()),
            );
      final protectedNames = _protectedSafeNames();
      for (final file in files) {
        if (removed >= count) break;
        if (_isProtectedFile(file, protectedNames)) continue;
        try {
          await file.delete();
          removed++;
        } catch (_) {
          // Best-effort cleanup.
        }
      }
    } catch (_) {
      // Ignore listing errors.
    }
    return removed;
  }

  @override
  Future<String> writeBytes(String operationId, Uint8List bytes) async {
    final dir = await _resolveDir();
    await _pruneIfOverCap(dir);
    final safeId = operationId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File('${dir.path}/$safeId.jpg');
    try {
      await file.writeAsBytes(bytes, flush: true);
    } on FileSystemException catch (err) {
      // Storage full (ENOSPC): emergency-evict oldest cached photos and retry once.
      final freed = await _evictOldestFiles(dir, 10);
      if (freed > 0) {
        try {
          await file.writeAsBytes(bytes, flush: true);
          return file.path;
        } on FileSystemException catch (retryErr) {
          final safe = SensitiveRedactor.redact('$retryErr', singleLine: true);
          debugPrint('Offline photo write retry failed: $safe');
        }
      }
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Offline photo write failed (storage full?): $safe');
      rethrow;
    }
    return file.path;
  }

  Future<File?> _resolveFile(String reference) async {
    final dir = await _resolveDir();
    if (reference.startsWith(OfflinePhotoBlobStore.opBlobScheme)) {
      final opId = reference.substring(
        OfflinePhotoBlobStore.opBlobScheme.length,
      );
      final safeId = opId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      return File('${dir.path}/$safeId.jpg');
    }
    if (reference.isEmpty || reference.contains('..')) return null;
    final dirCanonical = dir.absolute.path.endsWith(Platform.pathSeparator)
        ? dir.absolute.path
        : '${dir.absolute.path}${Platform.pathSeparator}';
    final candidate = File(reference).absolute;
    if (!candidate.path.startsWith(dirCanonical)) return null;
    return candidate;
  }

  @override
  Future<Uint8List?> readBytes(String reference) async {
    final file = await _resolveFile(reference);
    if (file == null || !await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> delete(String reference) async {
    final file = await _resolveFile(reference);
    if (file != null && await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<void> clearExcept(Set<String> keepReferences) async {
    if (keepReferences.isEmpty) return clear();
    final keep = <String>{};
    for (final ref in keepReferences) {
      final file = await _resolveFile(ref);
      if (file != null) keep.add(file.absolute.path);
    }
    try {
      final dir = await _resolveDir();
      if (!await dir.exists()) return;
      for (final entity in dir.listSync()) {
        if (entity is! File || !entity.path.endsWith('.jpg')) continue;
        if (keep.contains(entity.absolute.path)) continue;
        try {
          await entity.delete();
        } catch (_) {
          // Best-effort cleanup.
        }
      }
    } catch (_) {
      // Ignore listing errors.
    }
  }

  @override
  Future<void> clear() async {
    try {
      final dir = await _resolveDir();
      if (!await dir.exists()) return;
      for (final entity in dir.listSync()) {
        if (entity is File && entity.path.endsWith('.jpg')) {
          try {
            await entity.delete();
          } catch (_) {
            // Best-effort cleanup.
          }
        }
      }
    } catch (_) {
      // Ignore listing errors.
    }
  }
}

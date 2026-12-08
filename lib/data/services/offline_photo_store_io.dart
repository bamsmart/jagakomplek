import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
  }) : _baseDirectory = baseDirectory,
       _channel = channel;

  final Directory? _baseDirectory;
  final MethodChannel _channel;
  final int maxStoredFiles;
  Directory? _cachedDir;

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
      for (var i = 0; i < excess; i++) {
        try {
          await files[i].delete();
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
      final toDelete = count.clamp(0, files.length);
      for (var i = 0; i < toDelete; i++) {
        try {
          await files[i].delete();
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
          debugPrint('Offline photo write retry failed: $retryErr');
        }
      }
      debugPrint('Offline photo write failed (storage full?): $err');
      rethrow;
    }
    return file.path;
  }

  Future<File> _resolveFile(String reference) async {
    if (reference.startsWith(OfflinePhotoBlobStore.opBlobScheme)) {
      final opId = reference.substring(
        OfflinePhotoBlobStore.opBlobScheme.length,
      );
      final dir = await _resolveDir();
      final safeId = opId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      return File('${dir.path}/$safeId.jpg');
    }
    return File(reference);
  }

  @override
  Future<Uint8List?> readBytes(String reference) async {
    final file = await _resolveFile(reference);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> delete(String reference) async {
    final file = await _resolveFile(reference);
    if (await file.exists()) {
      await file.delete();
    }
  }
}

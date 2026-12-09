import 'dart:io';
import 'dart:typed_data';

import 'package:jaga_komplek/data/services/offline_photo_store.dart';

/// File-backed photo blob store on Android/Desktop so queued patrol/payment
/// photos survive app restarts without bloating `shared_preferences` (F4.9).
OfflinePhotoBlobStore createDefaultOfflinePhotoBlobStore() =>
    FileOfflinePhotoBlobStore();

final class FileOfflinePhotoBlobStore implements OfflinePhotoBlobStore {
  FileOfflinePhotoBlobStore({Directory? baseDirectory})
      : _baseDirectory = baseDirectory;

  final Directory? _baseDirectory;

  Future<Directory> _resolveDir() async {
    final root = _baseDirectory ?? Directory.systemTemp;
    final dir = Directory('${root.path}/jaga_komplek_offline_photos');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  @override
  Future<String> writeBytes(String operationId, Uint8List bytes) async {
    final dir = await _resolveDir();
    final safeId = operationId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File('${dir.path}/$safeId.jpg');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  @override
  Future<Uint8List?> readBytes(String reference) async {
    final file = File(reference);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> delete(String reference) async {
    final file = File(reference);
    if (await file.exists()) {
      await file.delete();
    }
  }
}

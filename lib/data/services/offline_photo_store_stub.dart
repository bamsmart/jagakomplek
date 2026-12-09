import 'dart:typed_data';

import 'package:jaga_komplek/data/services/offline_photo_store.dart';

/// Web/fallback photo blob store keeping offline bytes in memory until flushed.
OfflinePhotoBlobStore createDefaultOfflinePhotoBlobStore() =>
    InMemoryOfflinePhotoBlobStore();

final class InMemoryOfflinePhotoBlobStore implements OfflinePhotoBlobStore {
  final Map<String, Uint8List> _blobs = <String, Uint8List>{};

  @override
  Future<String> writeBytes(String operationId, Uint8List bytes) async {
    final key = 'mem://$operationId.jpg';
    _blobs[key] = Uint8List.fromList(bytes);
    return key;
  }

  @override
  Future<Uint8List?> readBytes(String reference) async => _blobs[reference];

  @override
  Future<void> delete(String reference) async {
    _blobs.remove(reference);
  }
}

import 'dart:typed_data';

import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart'
    if (dart.library.io) 'package:jaga_komplek/data/services/offline_photo_store_io.dart'
    as impl;

/// Stores binary photo payloads outside `shared_preferences` while queued
/// offline (F4.9).
abstract interface class OfflinePhotoBlobStore {
  static const String opBlobScheme = 'opblob://';

  static String referenceForOperation(String operationId) =>
      '$opBlobScheme$operationId';

  Future<String> writeBytes(String operationId, Uint8List bytes);
  Future<Uint8List?> readBytes(String reference);
  Future<void> delete(String reference);
  Future<void> clear();

  /// Deletes every stored photo except the ones [keepReferences] point at
  /// (photos of offline items kept for a signed-out account).
  Future<void> clearExcept(Set<String> keepReferences);

  static OfflinePhotoBlobStore createDefault() =>
      impl.createDefaultOfflinePhotoBlobStore();
}

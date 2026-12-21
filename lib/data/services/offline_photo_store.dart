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

  /// Photos [keepReferences] points at are never removed to make room (a
  /// full store or a store over its cap): they belong to offline items that
  /// still wait to be sent, and losing one fails that item for good.
  void protectReferences(Set<String> Function() keepReferences);

  /// The operation id inside a photo reference: `opblob://<id>` or a file
  /// path ending in `<id>.jpg`.
  static String operationIdOf(String reference) {
    var raw = reference.startsWith(opBlobScheme)
        ? reference.substring(opBlobScheme.length)
        : reference.split(RegExp(r'[\\/]')).last;
    if (raw.endsWith('.jpg')) raw = raw.substring(0, raw.length - 4);
    return raw.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  }

  static OfflinePhotoBlobStore createDefault() =>
      impl.createDefaultOfflinePhotoBlobStore();
}

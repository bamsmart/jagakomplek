import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Web/PWA photo blob store persisting compressed JPEG bytes in browser
/// storage (`SharedPreferences` / `localStorage`) with strict quota caps (`#4`)
/// so queued offline patrol/payment photos survive reloads without triggering
/// `QuotaExceededError`.
OfflinePhotoBlobStore createDefaultOfflinePhotoBlobStore() =>
    PersistentWebOfflinePhotoBlobStore();

final class PersistentWebOfflinePhotoBlobStore
    implements OfflinePhotoBlobStore {
  PersistentWebOfflinePhotoBlobStore({
    this.keyPrefix = 'jk_opblob_v1_',
    this.maxStoredBlobs = 25,
    this.maxTotalBytes = 2500 * 1024,
  });

  final String keyPrefix;
  final int maxStoredBlobs;
  final int maxTotalBytes;
  final Map<String, Uint8List> _memoryCache = <String, Uint8List>{};
  final List<String> _fifoKeys = <String>[];
  bool _hydratedPersistedKeys = false;
  Set<String> Function()? _protectedReferences;

  @override
  void protectReferences(Set<String> Function() keepReferences) {
    _protectedReferences = keepReferences;
  }

  Set<String> _protectedIds() => <String>{
    for (final ref in _protectedReferences?.call() ?? const <String>{})
      _opIdFrom(ref),
  };

  /// The oldest stored photo that no queued item needs, or null when every
  /// stored photo still waits to be sent.
  String? _oldestEvictable(String keep) {
    final protectedIds = _protectedIds();
    for (final id in _fifoKeys) {
      if (id != keep && !protectedIds.contains(id)) return id;
    }
    return null;
  }

  String _opIdFrom(String reference) {
    final raw = reference.startsWith(OfflinePhotoBlobStore.opBlobScheme)
        ? reference.substring(OfflinePhotoBlobStore.opBlobScheme.length)
        : reference;
    return raw.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  }

  String _prefKey(String opId) => '$keyPrefix$opId';

  int get storedBlobCount => _memoryCache.length;

  void _hydratePersistedKeyList(SharedPreferences? prefs) {
    if (_hydratedPersistedKeys || prefs == null) return;
    _hydratedPersistedKeys = true;
    try {
      final persisted =
          prefs
              .getKeys()
              .where((k) => k.startsWith(keyPrefix))
              .map((k) => k.substring(keyPrefix.length))
              .where((id) => !_fifoKeys.contains(id))
              .toList()
            ..sort();
      if (persisted.isNotEmpty) {
        // Put prior-session blobs ahead of current-session writes so they evict first.
        _fifoKeys.insertAll(0, persisted);
      }
    } catch (_) {
      // Ignore storage inspection failure.
    }
  }

  Future<void> _enforceQuota(SharedPreferences? prefs, String newest) async {
    _hydratePersistedKeyList(prefs);
    int totalBytes() => _memoryCache.values.fold<int>(
      0,
      (sum, data) => sum + data.lengthInBytes,
    );

    while (_fifoKeys.length > maxStoredBlobs ||
        (totalBytes() > maxTotalBytes && _fifoKeys.length > 1)) {
      // Photos of queued items are never dropped to make room: going over
      // the cap is better than losing a patrol photo or a payment proof.
      final oldest = _oldestEvictable(newest);
      if (oldest == null) break;
      _fifoKeys.remove(oldest);
      _memoryCache.remove(oldest);
      try {
        await prefs?.remove(_prefKey(oldest));
      } catch (_) {
        // Ignore cleanup failure.
      }
    }
  }

  @override
  Future<String> writeBytes(String operationId, Uint8List bytes) async {
    final opId = _opIdFrom(operationId);
    final copy = Uint8List.fromList(bytes);
    _fifoKeys.remove(opId);
    _fifoKeys.add(opId);
    _memoryCache[opId] = copy;

    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {
      prefs = null;
    }

    await _enforceQuota(prefs, opId);

    if (prefs != null) {
      try {
        await prefs.setString(_prefKey(opId), base64Encode(copy));
      } catch (err) {
        // Browser storage full: evict the oldest photo no queued item needs
        // and retry once.
        final oldest = _oldestEvictable(opId);
        if (oldest != null) {
          _fifoKeys.remove(oldest);
          _memoryCache.remove(oldest);
          await prefs.remove(_prefKey(oldest));
          try {
            await prefs.setString(_prefKey(opId), base64Encode(copy));
          } catch (_) {
            final safe = SensitiveRedactor.redact('$err', singleLine: true);
            debugPrint('Web offline photo persist fallback to memory: $safe');
          }
        } else {
          final safe = SensitiveRedactor.redact('$err', singleLine: true);
          debugPrint('Web offline photo persist fallback to memory: $safe');
        }
      }
    }
    return OfflinePhotoBlobStore.referenceForOperation(operationId);
  }

  @override
  Future<Uint8List?> readBytes(String reference) async {
    final opId = _opIdFrom(reference);
    final cached = _memoryCache[opId];
    if (cached != null) return cached;
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = prefs.getString(_prefKey(opId));
      if (encoded == null || encoded.isEmpty) return null;
      final decoded = base64Decode(encoded);
      _memoryCache[opId] = decoded;
      if (!_fifoKeys.contains(opId)) _fifoKeys.add(opId);
      return decoded;
    } catch (err) {
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Web offline photo read failed: $safe');
      return null;
    }
  }

  @override
  Future<void> delete(String reference) async {
    final opId = _opIdFrom(reference);
    _memoryCache.remove(opId);
    _fifoKeys.remove(opId);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefKey(opId));
    } catch (_) {
      // Ignore storage cleanup errors.
    }
  }

  @override
  Future<void> clearExcept(Set<String> keepReferences) async {
    if (keepReferences.isEmpty) return clear();
    final keep = keepReferences.map(_opIdFrom).toSet();
    _memoryCache.removeWhere((id, _) => !keep.contains(id));
    _fifoKeys.removeWhere((id) => !keep.contains(id));
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs
          .getKeys()
          .where(
            (k) =>
                k.startsWith(keyPrefix) &&
                !keep.contains(k.substring(keyPrefix.length)),
          )
          .toList();
      for (final key in keys) {
        await prefs.remove(key);
      }
    } catch (_) {
      // Ignore storage cleanup errors.
    }
  }

  @override
  Future<void> clear() async {
    _memoryCache.clear();
    _fifoKeys.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs
          .getKeys()
          .where((k) => k.startsWith(keyPrefix))
          .toList();
      for (final key in keys) {
        await prefs.remove(key);
      }
    } catch (_) {
      // Ignore storage cleanup errors.
    }
  }
}

/// Pure in-memory photo blob store intended for fast deterministic unit tests.
final class InMemoryOfflinePhotoBlobStore implements OfflinePhotoBlobStore {
  final Map<String, Uint8List> _blobs = <String, Uint8List>{};

  @override
  Future<String> writeBytes(String operationId, Uint8List bytes) async {
    final key = 'mem://$operationId.jpg';
    _blobs[key] = Uint8List.fromList(bytes);
    return key;
  }

  String _normalizeKey(String reference) {
    if (reference.startsWith(OfflinePhotoBlobStore.opBlobScheme)) {
      final opId = reference.substring(
        OfflinePhotoBlobStore.opBlobScheme.length,
      );
      return 'mem://$opId.jpg';
    }
    return reference;
  }

  @override
  Future<Uint8List?> readBytes(String reference) async =>
      _blobs[_normalizeKey(reference)];

  @override
  Future<void> delete(String reference) async {
    _blobs.remove(_normalizeKey(reference));
  }

  @override
  Future<void> clear() async {
    _blobs.clear();
  }

  @override
  void protectReferences(Set<String> Function() keepReferences) {
    // Nothing is ever evicted from the in-memory test store.
  }

  @override
  Future<void> clearExcept(Set<String> keepReferences) async {
    final keep = keepReferences.map(_normalizeKey).toSet();
    _blobs.removeWhere((key, _) => !keep.contains(key));
  }
}

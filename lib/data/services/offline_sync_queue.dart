import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SyncOperationType {
  patrolPhoto,
  extraActivity,
  guestVisit,
  logbook,
  paymentProof,
}

@immutable
class OfflineSyncItem {
  const OfflineSyncItem({
    required this.clientOperationId,
    required this.type,
    required this.payload,
    required this.clientCapturedAtWib,
    required this.deviceUptimeMs,
    this.retryCount = 0,
    this.isOfflineQueued = false,
  });

  final String clientOperationId;
  final SyncOperationType type;
  final Map<String, dynamic> payload;
  final DateTime clientCapturedAtWib;
  final int deviceUptimeMs;
  final int retryCount;

  /// True when captured while offline so the UI and server mark it "dikirim offline" (F4.9).
  final bool isOfflineQueued;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': clientOperationId,
        'type': type.name,
        'payload': payload,
        'capturedAt': clientCapturedAtWib.toIso8601String(),
        'uptimeMs': deviceUptimeMs,
        'retry': retryCount,
        'offline': isOfflineQueued,
      };

  static OfflineSyncItem? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final type = SyncOperationType.values
        .where((t) => t.name == json['type'])
        .firstOrNull;
    final capturedAtRaw = json['capturedAt'];
    final capturedAt =
        capturedAtRaw is String ? DateTime.tryParse(capturedAtRaw) : null;
    final id = json['id'];
    if (type == null || capturedAt == null || id is! String || id.isEmpty) {
      return null;
    }
    final rawPayload = json['payload'];
    final payload = rawPayload is Map
        ? rawPayload.map(
            (key, value) => MapEntry<String, dynamic>(key.toString(), value),
          )
        : const <String, dynamic>{};
    return OfflineSyncItem(
      clientOperationId: id,
      type: type,
      payload: payload,
      clientCapturedAtWib: capturedAt,
      deviceUptimeMs: (json['uptimeMs'] as num?)?.toInt() ?? 0,
      retryCount: (json['retry'] as num?)?.toInt() ?? 0,
      isOfflineQueued: json['offline'] == true,
    );
  }

  OfflineSyncItem incrementRetry() => OfflineSyncItem(
        clientOperationId: clientOperationId,
        type: type,
        payload: payload,
        clientCapturedAtWib: clientCapturedAtWib,
        deviceUptimeMs: deviceUptimeMs,
        retryCount: retryCount + 1,
        isOfflineQueued: isOfflineQueued,
      );
}

/// Idempotent offline-first queue for guard patrol photos & gate logs (Task 1.11 & 4.18).
///
/// Tracks `clientOperationId` receipts so flaky signal retries never create
/// duplicate patrol records or duplicate guard points.
class OfflineSyncQueue extends ChangeNotifier {
  OfflineSyncQueue({this.storage});

  /// Optional device storage so queued items survive an app restart while
  /// offline (Task 1.11 / P1.3). `null` keeps the queue in memory only.
  final OfflineQueueStorage? storage;

  final List<OfflineSyncItem> _pending = <OfflineSyncItem>[];
  final Set<String> _acknowledgedReceipts = <String>{};
  bool _isOnline = true;
  bool _isSyncing = false;
  DateTime? _lastSyncedAtWib;

  List<OfflineSyncItem> get pendingItems =>
      List<OfflineSyncItem>.unmodifiable(_pending);
  int get pendingCount => _pending.length;
  bool get isOnline => _isOnline;
  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncedAtWib => _lastSyncedAtWib;

  /// Exponential backoff delay for retrying failed offline uploads (2s → 4s →
  /// 8s → ... capped at 5 minutes, F4.9).
  static Duration backoffDelayForRetry(int retryCount) {
    if (retryCount <= 0) return const Duration(seconds: 2);
    final clampedShift = retryCount > 8 ? 8 : retryCount;
    final seconds = 2 * (1 << clampedShift);
    final capped = seconds > 300 ? 300 : seconds;
    return Duration(seconds: capped);
  }

  /// Loads items saved before the app was closed. Safe to call once at start.
  Future<int> restore() async {
    final store = storage;
    if (store == null) return 0;
    final snapshot = await store.load();
    _acknowledgedReceipts.addAll(snapshot.receipts);
    var added = 0;
    for (final item in snapshot.items) {
      if (_acknowledgedReceipts.contains(item.clientOperationId)) continue;
      if (_pending.any((e) => e.clientOperationId == item.clientOperationId)) {
        continue;
      }
      _pending.add(item);
      added++;
    }
    if (added > 0) notifyListeners();
    return added;
  }

  void _persist() {
    final store = storage;
    if (store == null) return;
    // Keep the most recent receipts only; enough to block late duplicates.
    final receipts = _acknowledgedReceipts.toList();
    final recent = receipts.length > 500
        ? receipts.sublist(receipts.length - 500)
        : receipts;
    final snapshot = OfflineQueueSnapshot(
      items: List<OfflineSyncItem>.of(_pending),
      receipts: recent,
    );
    // Serialize writes so an older snapshot never overwrites a newer one, and
    // swallow errors so one failed write never permanently stalls the chain.
    _saveChain = _saveChain.then((_) async {
      try {
        await store.save(snapshot);
      } catch (e) {
        debugPrint('Offline queue persist error: $e');
      }
    });
    unawaited(_saveChain);
  }

  Future<void> _saveChain = Future<void>.value();

  /// Completes when every queued write to [storage] has finished.
  Future<void> get pendingWrites => _saveChain;

  void setOnline(bool online) {
    if (_isOnline == online) return;
    _isOnline = online;
    notifyListeners();
  }

  /// Enqueues an operation locally. Duplicate `clientOperationId` items are
  /// ignored cleanly.
  bool enqueue(OfflineSyncItem item) {
    if (_acknowledgedReceipts.contains(item.clientOperationId)) return false;
    if (_pending.any((e) => e.clientOperationId == item.clientOperationId)) {
      return false;
    }
    _pending.add(item);
    _persist();
    notifyListeners();
    return true;
  }

  /// Flushes queued operations in FIFO order using [sendFn].
  Future<AppResult<int>> flush({
    required Future<AppResult<void>> Function(OfflineSyncItem item) sendFn,
    required DateTime nowWib,
  }) async {
    if (!_isOnline) {
      return const AppFailure(
        AppException(
          code: 'OFFLINE',
          message:
              'Tidak ada sinyal. Data tersimpan dan akan terkirim otomatis.',
        ),
      );
    }
    if (_isSyncing) return const AppSuccess<int>(0);

    _isSyncing = true;
    notifyListeners();
    var sentCount = 0;

    try {
      while (_pending.isNotEmpty) {
        final item = _pending.first;
        if (_acknowledgedReceipts.contains(item.clientOperationId)) {
          _pending.removeAt(0);
          continue;
        }

        final res = await sendFn(item);
        if (res.isFailure) {
          _pending[0] = item.incrementRetry();
          return AppFailure(res.errorOrNull!);
        }

        _acknowledgedReceipts.add(item.clientOperationId);
        _pending.removeAt(0);
        sentCount++;
      }

      _lastSyncedAtWib = nowWib;
      return AppSuccess<int>(sentCount);
    } finally {
      _isSyncing = false;
      _persist();
      notifyListeners();
    }
  }
}

/// What is written to device storage for the offline queue.
@immutable
class OfflineQueueSnapshot {
  const OfflineQueueSnapshot({required this.items, required this.receipts});

  final List<OfflineSyncItem> items;
  final List<String> receipts;
}

/// Device storage contract for [OfflineSyncQueue].
abstract interface class OfflineQueueStorage {
  Future<OfflineQueueSnapshot> load();
  Future<void> save(OfflineQueueSnapshot snapshot);
}

/// `shared_preferences` storage (Android SharedPreferences, Web localStorage).
class SharedPrefsOfflineQueueStorage implements OfflineQueueStorage {
  const SharedPrefsOfflineQueueStorage({this.key = 'jk_offline_queue_v1'});

  final String key;

  @override
  Future<OfflineQueueSnapshot> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) {
        return const OfflineQueueSnapshot(
          items: <OfflineSyncItem>[],
          receipts: <String>[],
        );
      }
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final items = (decoded['items'] as List<dynamic>? ?? const <dynamic>[])
          .map(OfflineSyncItem.fromJson)
          .whereType<OfflineSyncItem>()
          .toList();
      final receipts =
          (decoded['receipts'] as List<dynamic>? ?? const <dynamic>[])
              .whereType<String>()
              .toList();
      return OfflineQueueSnapshot(items: items, receipts: receipts);
    } catch (e) {
      // Corrupt or unavailable storage must never block the app.
      debugPrint('Offline queue restore failed: $e');
      return const OfflineQueueSnapshot(
        items: <OfflineSyncItem>[],
        receipts: <String>[],
      );
    }
  }

  @override
  Future<void> save(OfflineQueueSnapshot snapshot) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        key,
        jsonEncode(<String, dynamic>{
          'items': snapshot.items.map((e) => e.toJson()).toList(),
          'receipts': snapshot.receipts,
        }),
      );
    } catch (e) {
      debugPrint('Offline queue save failed: $e');
    }
  }
}

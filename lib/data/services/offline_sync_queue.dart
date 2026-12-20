import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SyncOperationType {
  patrolPhoto,
  extraActivity,
  complaintResolve,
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
    this.lastErrorCode,
    this.lastErrorMessage,
    this.complexId,
    this.authUid,
  });

  final String clientOperationId;
  final SyncOperationType type;
  final Map<String, dynamic> payload;
  final DateTime clientCapturedAtWib;
  final int deviceUptimeMs;
  final int retryCount;

  /// True when captured while offline so the UI and server mark it "dikirim offline" (F4.9).
  final bool isOfflineQueued;
  final String? lastErrorCode;
  final String? lastErrorMessage;
  final String? complexId;
  final String? authUid;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': clientOperationId,
    'type': type.name,
    'payload': payload,
    'capturedAt': clientCapturedAtWib.toIso8601String(),
    'uptimeMs': deviceUptimeMs,
    'retry': retryCount,
    'offline': isOfflineQueued,
    if (lastErrorCode != null) 'errCode': lastErrorCode,
    if (lastErrorMessage != null) 'errMsg': lastErrorMessage,
    if (complexId != null) 'complexId': complexId,
    if (authUid != null) 'authUid': authUid,
  };

  static OfflineSyncItem? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final type = SyncOperationType.values
        .where((t) => t.name == json['type'])
        .firstOrNull;
    final capturedAtRaw = json['capturedAt'];
    final capturedAt = capturedAtRaw is String
        ? DateTime.tryParse(capturedAtRaw)
        : null;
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
      lastErrorCode: json['errCode'] as String?,
      lastErrorMessage: json['errMsg'] as String?,
      complexId: json['complexId'] as String?,
      authUid: json['authUid'] as String?,
    );
  }

  OfflineSyncItem withScope({String? complexId, String? authUid}) =>
      OfflineSyncItem(
        clientOperationId: clientOperationId,
        type: type,
        payload: payload,
        clientCapturedAtWib: clientCapturedAtWib,
        deviceUptimeMs: deviceUptimeMs,
        retryCount: retryCount,
        isOfflineQueued: isOfflineQueued,
        lastErrorCode: lastErrorCode,
        lastErrorMessage: lastErrorMessage,
        complexId: this.complexId ?? complexId,
        authUid: this.authUid ?? authUid,
      );

  OfflineSyncItem incrementRetry({String? errorCode, String? errorMessage}) =>
      OfflineSyncItem(
        clientOperationId: clientOperationId,
        type: type,
        payload: payload,
        clientCapturedAtWib: clientCapturedAtWib,
        deviceUptimeMs: deviceUptimeMs,
        retryCount: retryCount + 1,
        isOfflineQueued: isOfflineQueued,
        lastErrorCode: errorCode ?? lastErrorCode,
        lastErrorMessage: errorMessage ?? lastErrorMessage,
        complexId: complexId,
        authUid: authUid,
      );

  OfflineSyncItem resetRetry() => OfflineSyncItem(
    clientOperationId: clientOperationId,
    type: type,
    payload: payload,
    clientCapturedAtWib: clientCapturedAtWib,
    deviceUptimeMs: deviceUptimeMs,
    isOfflineQueued: isOfflineQueued,
    complexId: complexId,
    authUid: authUid,
  );
}

/// Idempotent offline-first queue for guard patrol photos, payment proofs, and
/// gate logs (Task 1.11, 4.18, F4.9).
///
/// Tracks `clientOperationId` receipts so flaky signal retries never create
/// duplicate records, and quarantines permanently invalid items into
/// [failedItems] so head-of-line errors never stall newer photos behind them.
class OfflineSyncQueue extends ChangeNotifier {
  OfflineSyncQueue({this.storage, this.maxRetries = 8});

  /// Optional device storage so queued items survive an app restart while
  /// offline (Task 1.11 / P1.3). `null` keeps the queue in memory only.
  final OfflineQueueStorage? storage;

  /// Transient retries allowed before moving an item into [failedItems].
  final int maxRetries;

  final List<OfflineSyncItem> _pending = <OfflineSyncItem>[];
  final List<OfflineSyncItem> _failed = <OfflineSyncItem>[];
  final Set<String> _acknowledgedReceipts = <String>{};
  bool _isOnline = true;
  bool _isSyncing = false;
  int _generation = 0;
  DateTime? _lastSyncedAtWib;

  List<OfflineSyncItem> get pendingItems =>
      List<OfflineSyncItem>.unmodifiable(_pending);
  List<OfflineSyncItem> get failedItems =>
      List<OfflineSyncItem>.unmodifiable(_failed);
  int get pendingCount => _pending.length;
  int get deadLetterCount => _failed.length;
  bool get isOnline => _isOnline;
  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncedAtWib => _lastSyncedAtWib;

  /// Clears all pending, failed, and acknowledged items in memory and on disk
  /// (called on sign-out so a subsequent account never inherits prior data).
  Future<void> clear() async {
    _generation++;
    _pending.clear();
    _failed.clear();
    _acknowledgedReceipts.clear();
    _lastSyncedAtWib = null;
    _persist();
    await _saveChain;
    notifyListeners();
  }

  /// Error codes that will never succeed on automatic retry and should be
  /// quarantined immediately so later queued photos keep syncing.
  static const Set<String> permanentErrorCodes = <String>{
    'DUPLICATE_PATROL_PHOTO',
    'DUPLICATE_PAYMENT_PROOF',
    'ROUND_NOT_FOUND',
    'FORBIDDEN',
    'INVALID_INPUT',
    'HOUSE_NOT_FOUND',
    'PAYMENT_NOT_FOUND',
    'ALREADY_CHECKED_IN',
    // Another house member already sent proof for the same month (0026).
    'ALREADY_SUBMITTED',
    'INVALID_CAPTURE_TIME',
    'PHOTO_MISSING',
    // AB-28: patrol photo from outside a shift, without a patrol point or
    // without the point's QR will never be accepted on retry.
    'NO_ACTIVE_SHIFT',
    'CHECKPOINT_REQUIRED',
    'QR_REQUIRED',
    'QR_INVALID',
  };

  /// Error codes representing network unavailability or temporary server pause.
  static bool isNetworkErrorCode(String code) {
    final upper = code.toUpperCase();
    return upper == 'NETWORK_OFFLINE' ||
        upper == 'OFFLINE' ||
        upper == 'SUPABASE_PAUSED' ||
        upper == 'TIMEOUT';
  }

  static bool isPermanentError(AppException error) =>
      permanentErrorCodes.contains(error.code.toUpperCase());

  /// Exponential backoff delay for retrying failed offline uploads (2s → 4s →
  /// 8s → ... capped at 5 minutes, F4.9).
  static Duration backoffDelayForRetry(int retryCount) {
    if (retryCount <= 0) return const Duration(seconds: 2);
    final clampedShift = retryCount > 8 ? 8 : retryCount;
    final seconds = 2 * (1 << clampedShift);
    final capped = seconds > 300 ? 300 : seconds;
    return Duration(seconds: capped);
  }

  /// Next suggested backoff delay based on the head pending item's retry count.
  Duration get nextBackoffDelay {
    if (_pending.isEmpty) return const Duration(seconds: 2);
    return backoffDelayForRetry(_pending.first.retryCount);
  }

  /// Loads items saved before the app was closed. Safe to call once at start.
  Future<int> restore() async {
    final store = storage;
    if (store == null) return 0;
    final restoreGeneration = _generation;
    final snapshot = await store.load();
    if (_generation != restoreGeneration) return 0;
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
    for (final failed in snapshot.failedItems) {
      if (_acknowledgedReceipts.contains(failed.clientOperationId)) continue;
      if (_failed.any((e) => e.clientOperationId == failed.clientOperationId)) {
        continue;
      }
      _failed.add(failed);
    }
    _pending.sort(
      (a, b) => a.clientCapturedAtWib.compareTo(b.clientCapturedAtWib),
    );
    _failed.sort(
      (a, b) => a.clientCapturedAtWib.compareTo(b.clientCapturedAtWib),
    );
    if (added > 0 || snapshot.failedItems.isNotEmpty) notifyListeners();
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
      failedItems: List<OfflineSyncItem>.of(_failed),
    );
    // Serialize writes so an older snapshot never overwrites a newer one, and
    // swallow errors so one failed write never permanently stalls the chain.
    _saveChain = _saveChain.then((_) async {
      try {
        await store.save(snapshot);
      } catch (e) {
        final safe = SensitiveRedactor.redact('$e', singleLine: true);
        debugPrint('Offline queue persist error: $safe');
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
    final stamped = item.withScope(
      complexId: _activeComplexId,
      authUid: _activeAuthUid,
    );
    _pending.add(stamped);
    _persist();
    notifyListeners();
    return true;
  }

  String? _activeComplexId;
  String? _activeAuthUid;

  void setActiveScope({String? complexId, String? authUid}) {
    _activeComplexId = complexId;
    _activeAuthUid = authUid;
  }

  /// Moves quarantined dead-letter items back to the pending queue so the user
  /// can manually retry after fixing a permission/setup issue.
  int retryFailedItems() {
    if (_failed.isEmpty) return 0;
    final moved = _failed.length;
    for (final item in _failed) {
      if (!_pending.any((e) => e.clientOperationId == item.clientOperationId)) {
        _pending.add(item.resetRetry());
      }
    }
    _failed.clear();
    _persist();
    notifyListeners();
    return moved;
  }

  /// Removes a single dead-letter item from [failedItems] so the user can
  /// clear permanently invalid uploads (e.g. duplicates).
  OfflineSyncItem? discardFailedItem(String clientOperationId) {
    final idx = _failed.indexWhere(
      (item) => item.clientOperationId == clientOperationId,
    );
    if (idx == -1) return null;
    final removed = _failed.removeAt(idx);
    _persist();
    notifyListeners();
    return removed;
  }

  /// Clears all quarantined [failedItems].
  List<OfflineSyncItem> discardAllFailedItems() {
    if (_failed.isEmpty) return const <OfflineSyncItem>[];
    final removed = List<OfflineSyncItem>.of(_failed);
    _failed.clear();
    _persist();
    notifyListeners();
    return removed;
  }

  /// Flushes queued operations in FIFO order using [sendFn].
  ///
  /// - Permanent errors (or items exceeding [maxRetries]) are quarantined into
  ///   [failedItems] so subsequent valid photos continue syncing without
  ///   head-of-line blocking.
  /// - Transient/network errors increment retry count and pause the batch so
  ///   the backoff scheduler retries once connectivity stabilizes.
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
    final flushGen = _generation;
    notifyListeners();
    var sentCount = 0;

    try {
      var cursor = 0;
      while (cursor < _pending.length && _generation == flushGen) {
        final item = _pending[cursor];
        if (_acknowledgedReceipts.contains(item.clientOperationId)) {
          _pending.removeAt(cursor);
          continue;
        }
        if ((_activeComplexId != null &&
                item.complexId != null &&
                item.complexId != _activeComplexId) ||
            (_activeAuthUid != null &&
                item.authUid != null &&
                item.authUid != _activeAuthUid)) {
          cursor++;
          continue;
        }

        final res = await sendFn(item)
            .then<AppResult<void>>((r) => r)
            .timeout(
              const Duration(seconds: 60),
              onTimeout: () => const AppFailure<void>(
                AppException(
                  code: 'TIMEOUT',
                  message: 'Koneksi habis waktu saat mengirim antrean.',
                ),
              ),
            );
        if (_generation != flushGen) {
          return AppSuccess<int>(sentCount);
        }
        final currentIdx = _pending.indexWhere(
          (e) => e.clientOperationId == item.clientOperationId,
        );
        if (currentIdx == -1) {
          continue;
        }
        if (res.isFailure) {
          final err = res.errorOrNull!;
          if (isNetworkErrorCode(err.code)) {
            _pending[currentIdx] = OfflineSyncItem(
              clientOperationId: item.clientOperationId,
              type: item.type,
              payload: item.payload,
              clientCapturedAtWib: item.clientCapturedAtWib,
              deviceUptimeMs: item.deviceUptimeMs,
              retryCount: item.retryCount,
              isOfflineQueued: item.isOfflineQueued,
              lastErrorCode: err.code,
              lastErrorMessage: err.message,
              complexId: item.complexId,
              authUid: item.authUid,
            );
            _isOnline = false;
            return AppFailure(err);
          }
          final updated = item.incrementRetry(
            errorCode: err.code,
            errorMessage: err.message,
          );
          if (isPermanentError(err) || updated.retryCount >= maxRetries) {
            _pending.removeAt(currentIdx);
            _failed.add(updated);
            cursor = currentIdx;
            continue;
          }
          _pending[currentIdx] = updated;
          return AppFailure(err);
        }

        _acknowledgedReceipts.add(item.clientOperationId);
        _pending.removeAt(currentIdx);
        cursor = currentIdx;
        sentCount++;
      }

      _lastSyncedAtWib = nowWib;
      return AppSuccess<int>(sentCount);
    } finally {
      _isSyncing = false;
      if (_generation == flushGen) {
        _persist();
      }
      notifyListeners();
    }
  }
}

/// What is written to device storage for the offline queue.
@immutable
class OfflineQueueSnapshot {
  const OfflineQueueSnapshot({
    required this.items,
    required this.receipts,
    this.failedItems = const <OfflineSyncItem>[],
  });

  final List<OfflineSyncItem> items;
  final List<String> receipts;
  final List<OfflineSyncItem> failedItems;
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
      final failed =
          (decoded['failedItems'] as List<dynamic>? ?? const <dynamic>[])
              .map(OfflineSyncItem.fromJson)
              .whereType<OfflineSyncItem>()
              .toList();
      return OfflineQueueSnapshot(
        items: items,
        receipts: receipts,
        failedItems: failed,
      );
    } catch (e) {
      // Corrupt or unavailable storage must never block the app.
      final safe = SensitiveRedactor.redact('$e', singleLine: true);
      debugPrint('Offline queue restore failed: $safe');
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
          'failedItems': snapshot.failedItems.map((e) => e.toJson()).toList(),
        }),
      );
    } catch (e) {
      final safe = SensitiveRedactor.redact('$e', singleLine: true);
      debugPrint('Offline queue save failed: $safe');
    }
  }
}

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

  /// Items waiting to be sent by the account and complex that is active now.
  ///
  /// Items kept for another account (after a sign-out) or another complex
  /// stay on the phone but are left out here, so they never show up as
  /// "menunggu kirim" for the wrong person.
  List<OfflineSyncItem> get pendingItems =>
      List<OfflineSyncItem>.unmodifiable(_pending.where(_isInActiveScope));
  List<OfflineSyncItem> get failedItems =>
      List<OfflineSyncItem>.unmodifiable(_failed.where(_isInActiveScope));
  int get pendingCount => _pending.where(_isInActiveScope).length;
  int get deadLetterCount => _failed.where(_isInActiveScope).length;

  /// Items kept on the phone for another account or complex. They are sent
  /// only once that same account signs in to that same complex again.
  int get heldForOtherScopeCount =>
      _pending.where((e) => !_isInActiveScope(e)).length +
      _failed.where((e) => !_isInActiveScope(e)).length;
  bool get isOnline => _isOnline;
  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncedAtWib => _lastSyncedAtWib;

  /// Clears all pending, failed, and acknowledged items in memory and on disk
  /// (account deletion, POS revoked, demo mode): nothing is kept for later.
  Future<void> clear() async {
    _generation++;
    // An explicit wipe also empties storage: nothing there needs keeping.
    _loadedFromStorage = true;
    _pending.clear();
    _failed.clear();
    _acknowledgedReceipts.clear();
    _unscopedIds.clear();
    _activeComplexId = null;
    _activeAuthUid = null;
    _lastSyncedAtWib = null;
    _persist();
    await _saveChain;
    notifyListeners();
  }

  /// How long items kept for a signed-out account stay on the phone.
  static const Duration signedOutRetention = Duration(days: 30);

  /// Sign-out that keeps unsent data: items stamped with their complex and
  /// account stay on the phone (hidden from every other account) and are
  /// sent when that same account signs in to that complex again.
  ///
  /// Items without an owner are dropped, because nobody can prove whose they
  /// are, and so are kept items older than [signedOutRetention]. Returns the
  /// dropped items so the caller can delete their photo files.
  Future<List<OfflineSyncItem>> releaseForSignOut({DateTime? now}) async {
    if (storage != null && !_loadedFromStorage) await restore();
    _generation++;
    final cutoff = (now ?? DateTime.now()).subtract(signedOutRetention);
    bool keep(OfflineSyncItem item) =>
        !_unscopedIds.contains(item.clientOperationId) &&
        item.complexId != null &&
        item.authUid != null &&
        item.clientCapturedAtWib.isAfter(cutoff);
    final dropped = <OfflineSyncItem>[
      ..._pending.where((e) => !keep(e)),
      ..._failed.where((e) => !keep(e)),
    ];
    _pending.retainWhere(keep);
    _failed.retainWhere(keep);
    _unscopedIds.clear();
    _activeComplexId = null;
    _activeAuthUid = null;
    _lastSyncedAtWib = null;
    _persist();
    await _saveChain;
    notifyListeners();
    return dropped;
  }

  /// Local photo references used by any item still on the phone, including
  /// items kept for another account.
  Set<String> get retainedBlobRefs => <String>{
    for (final item in <OfflineSyncItem>[..._pending, ..._failed])
      ...blobRefsOf(item),
  };

  /// Payload keys that point at photos saved in the offline photo store.
  static const List<String> blobRefKeys = <String>[
    'photoBlobRef',
    'beforePhotoBlobRef',
    'afterPhotoBlobRef',
  ];

  static List<String> blobRefsOf(OfflineSyncItem item) => <String>[
    for (final key in blobRefKeys)
      if (item.payload[key] case final String ref when ref.isNotEmpty) ref,
    ...extraBlobRefsOf(item),
  ];

  /// Payload key holding the receipts after the first one (several receipts
  /// in one payment).
  static const String extraBlobRefsKey = 'extraPhotoBlobRefs';

  static List<String> extraBlobRefsOf(OfflineSyncItem item) => <String>[
    if (item.payload[extraBlobRefsKey] case final List<dynamic> refs)
      for (final ref in refs)
        if (ref is String && ref.isNotEmpty) ref,
  ];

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
    // Laporan kegiatan atau keluhan yang sudah lewat waktu/ditutup.
    'INVALID_DATE',
    'DAILY_LIMIT_REACHED',
    'ALREADY_CLOSED',
    'NOT_FOUND',
    // Isi kiriman yang pasti ditolak lagi: dulu dicoba 8 kali dan menahan
    // semua foto di belakangnya.
    'CHECKPOINT_NOT_FOUND',
    'GUARD_NOT_FOUND',
    'INVALID_PHOTO_PATH',
    'PHOTO_TOO_OLD',
    'FILE_TOO_LARGE',
    'INVALID_EVENT_TYPE',
    'ACCOUNT_NOT_FOUND',
    'HOUSE_ACCESS_DENIED',
    'INVALID_AMOUNT',
    'AMOUNT_OUT_OF_RANGE',
    'NO_MONTH_SELECTED',
    'MONTH_NOT_BILLED',
    'TOO_MANY_MONTHS',
    'TOO_MANY_PENDING',
    'REVISION_LIMIT_REACHED',
    'DUPLICATE_PROOF',
    'DUPLICATE_BANK_REFERENCE',
    'PROOF_REQUIRED',
    'PROOF_NOT_RECEIPT',
    'PROOF_OWNER_MISMATCH',
    'INVALID_PROOF_PATH',
    'INVALID_PROOF_URL',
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

  /// Next suggested backoff delay based on the retry count of the first item
  /// the active account can send (items held for others never set the pace).
  Duration get nextBackoffDelay {
    final head = _pending.where(_isInActiveScope).firstOrNull;
    if (head == null) return const Duration(seconds: 2);
    return backoffDelayForRetry(head.retryCount);
  }

  /// Loads items saved before the app was closed. Safe to call once at start.
  Future<int> restore() async {
    final store = storage;
    if (store == null) return 0;
    final restoreGeneration = _generation;
    final snapshot = await store.load();
    if (_generation != restoreGeneration) return 0;
    _loadedFromStorage = true;
    _acknowledgedReceipts.addAll(snapshot.receipts);
    var added = 0;
    for (final item in snapshot.items) {
      if (_acknowledgedReceipts.contains(item.clientOperationId)) continue;
      if (_pending.any((e) => e.clientOperationId == item.clientOperationId)) {
        continue;
      }
      _pending.add(_adoptRestored(item));
      added++;
    }
    for (final failed in snapshot.failedItems) {
      if (_acknowledgedReceipts.contains(failed.clientOperationId)) continue;
      if (_failed.any((e) => e.clientOperationId == failed.clientOperationId)) {
        continue;
      }
      _failed.add(_adoptRestored(failed));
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

  /// A restored item saved without an owner (before items were stamped, or
  /// queued before sign-in finished) is treated like one queued in this run:
  /// the first account to become active claims it, unless a sign-out comes
  /// first, which drops it. Until then it is never sent.
  OfflineSyncItem _adoptRestored(OfflineSyncItem item) {
    if (item.complexId != null && item.authUid != null) return item;
    if (_activeComplexId != null || _activeAuthUid != null) {
      final stamped = item.withScope(
        complexId: _activeComplexId,
        authUid: _activeAuthUid,
      );
      if (_hasFullActiveScope) return stamped;
      _unscopedIds.add(stamped.clientOperationId);
      return stamped;
    }
    _unscopedIds.add(item.clientOperationId);
    return item;
  }

  /// Whether [storage] has been read into memory. A queue made fresh after a
  /// sign-out or for a new complex reads it before its first write, so items
  /// kept on the phone for another account are never overwritten.
  bool _loadedFromStorage = false;

  OfflineQueueSnapshot _snapshotNow() {
    // Keep the most recent receipts only; enough to block late duplicates.
    final receipts = _acknowledgedReceipts.toList();
    final recent = receipts.length > 500
        ? receipts.sublist(receipts.length - 500)
        : receipts;
    return OfflineQueueSnapshot(
      items: List<OfflineSyncItem>.of(_pending),
      receipts: recent,
      failedItems: List<OfflineSyncItem>.of(_failed),
    );
  }

  void _persist() {
    final store = storage;
    if (store == null) return;
    final mustLoadFirst = !_loadedFromStorage;
    final snapshot = mustLoadFirst ? null : _snapshotNow();
    // Serialize writes so an older snapshot never overwrites a newer one, and
    // swallow errors so one failed write never permanently stalls the chain.
    _saveChain = _saveChain.then((_) async {
      try {
        if (mustLoadFirst && !_loadedFromStorage) await restore();
        await store.save(snapshot ?? _snapshotNow());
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
    if (stamped.complexId == null || stamped.authUid == null) {
      _unscopedIds.add(stamped.clientOperationId);
    }
    _pending.add(stamped);
    _persist();
    notifyListeners();
    return true;
  }

  String? _activeComplexId;
  String? _activeAuthUid;

  /// Ids of items queued (or restored) without a full owner stamp since the
  /// last sign-out. Only these may be claimed by [setActiveScope].
  final Set<String> _unscopedIds = <String>{};

  bool get _hasFullActiveScope =>
      _activeComplexId != null && _activeAuthUid != null;

  /// Whether the active account may see and send [item]. With no active
  /// scope (demo or local mode, or nobody signed in) only items that carry no
  /// owner stamp count: items kept for a signed-out account stay hidden.
  bool _isInActiveScope(OfflineSyncItem item) {
    if (_activeComplexId == null && _activeAuthUid == null) {
      return item.complexId == null && item.authUid == null;
    }
    if (_activeComplexId != null && item.complexId != _activeComplexId) {
      return false;
    }
    if (_activeAuthUid != null && item.authUid != _activeAuthUid) {
      return false;
    }
    return true;
  }

  /// Sets the complex and account that own new items and may send queued
  /// ones. Items queued without an owner since the last sign-out are stamped
  /// with this scope now, so they can never be sent later by another account.
  void setActiveScope({String? complexId, String? authUid}) {
    _activeComplexId = complexId;
    _activeAuthUid = authUid;
    if (_unscopedIds.isEmpty || (complexId == null && authUid == null)) return;
    var changed = false;
    OfflineSyncItem claim(OfflineSyncItem item) {
      if (!_unscopedIds.contains(item.clientOperationId)) return item;
      changed = true;
      final stamped = item.withScope(complexId: complexId, authUid: authUid);
      if (stamped.complexId != null && stamped.authUid != null) {
        _unscopedIds.remove(item.clientOperationId);
      }
      return stamped;
    }

    for (var i = 0; i < _pending.length; i++) {
      _pending[i] = claim(_pending[i]);
    }
    for (var i = 0; i < _failed.length; i++) {
      _failed[i] = claim(_failed[i]);
    }
    if (changed) {
      _persist();
      notifyListeners();
    }
  }

  /// Moves quarantined dead-letter items back to the pending queue so the user
  /// can manually retry after fixing a permission/setup issue.
  int retryFailedItems() {
    final mine = _failed.where(_isInActiveScope).toList();
    if (mine.isEmpty) return 0;
    final moved = mine.length;
    for (final item in mine) {
      if (!_pending.any((e) => e.clientOperationId == item.clientOperationId)) {
        _pending.add(item.resetRetry());
      }
    }
    _failed.removeWhere(_isInActiveScope);
    _persist();
    notifyListeners();
    return moved;
  }

  /// Removes a single dead-letter item from [failedItems] so the user can
  /// clear permanently invalid uploads (e.g. duplicates).
  OfflineSyncItem? discardFailedItem(String clientOperationId) {
    final idx = _failed.indexWhere(
      (item) =>
          item.clientOperationId == clientOperationId && _isInActiveScope(item),
    );
    if (idx == -1) return null;
    final removed = _failed.removeAt(idx);
    _persist();
    notifyListeners();
    return removed;
  }

  /// Clears all quarantined [failedItems].
  List<OfflineSyncItem> discardAllFailedItems() {
    final removed = _failed.where(_isInActiveScope).toList();
    if (removed.isEmpty) return const <OfflineSyncItem>[];
    _failed.removeWhere(_isInActiveScope);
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
        // Items of another account or complex (and, in cloud mode, items
        // nobody has claimed yet) wait for their owner: never send them as
        // the account that happens to be active.
        if (!_isInActiveScope(item)) {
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

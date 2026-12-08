import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/result/app_result.dart';

enum SyncOperationType { patrolPhoto, extraActivity, guestVisit, logbook }

@immutable
class OfflineSyncItem {
  const OfflineSyncItem({
    required this.clientOperationId,
    required this.type,
    required this.payload,
    required this.clientCapturedAtWib,
    required this.deviceUptimeMs,
    this.retryCount = 0,
  });

  final String clientOperationId;
  final SyncOperationType type;
  final Map<String, dynamic> payload;
  final DateTime clientCapturedAtWib;
  final int deviceUptimeMs;
  final int retryCount;

  OfflineSyncItem incrementRetry() => OfflineSyncItem(
        clientOperationId: clientOperationId,
        type: type,
        payload: payload,
        clientCapturedAtWib: clientCapturedAtWib,
        deviceUptimeMs: deviceUptimeMs,
        retryCount: retryCount + 1,
      );
}

/// Idempotent offline-first queue for guard patrol photos & gate logs (Task 1.11 & 4.18).
///
/// Tracks `clientOperationId` receipts so flaky signal retries never create
/// duplicate patrol records or duplicate guard points.
class OfflineSyncQueue extends ChangeNotifier {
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
          message: 'Tidak ada sinyal. Data tersimpan dan akan terkirim otomatis.',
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
      notifyListeners();
    }
  }
}

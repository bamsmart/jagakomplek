import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Page envelope for long Supabase lists (transactions, payments, patrol rounds — F4.10).
@immutable
class PagedResult<T> {
  const PagedResult({
    required this.items,
    required this.page,
    required this.pageSize,
    required this.hasMore,
  });

  final List<T> items;
  final int page;
  final int pageSize;
  final bool hasMore;
}

/// Raw complex snapshot loaded from Supabase PostgREST tables for initial sync
/// (F4.3–F4.7).
@immutable
class RemoteComplexSnapshot {
  const RemoteComplexSnapshot({
    required this.complexId,
    required this.houses,
    required this.registrationRequests,
    required this.bankAccounts,
    required this.feeComponents,
    required this.guards,
    required this.checkpoints,
    required this.announcements,
    required this.complaints,
    required this.configurations,
  });

  final String complexId;
  final List<Map<String, dynamic>> houses;
  final List<Map<String, dynamic>> registrationRequests;
  final List<Map<String, dynamic>> bankAccounts;
  final List<Map<String, dynamic>> feeComponents;
  final List<Map<String, dynamic>> guards;
  final List<Map<String, dynamic>> checkpoints;
  final List<Map<String, dynamic>> announcements;
  final List<Map<String, dynamic>> complaints;
  final Map<String, dynamic> configurations;
}

/// Scoped Realtime event types strictly limited to the 3 free-tier-safe tables
/// (`attendance`, `emergency_alerts`, `payments` — F4.8).
enum ComplexLiveEventKind {
  activeGuardChanged,
  emergencyChanged,
  paymentChanged
}

@immutable
class ComplexLiveEvent {
  const ComplexLiveEvent({
    required this.kind,
    required this.complexId,
    required this.record,
  });

  final ComplexLiveEventKind kind;
  final String complexId;
  final Map<String, dynamic> record;
}

/// Concrete Supabase PostgREST, Paging, Scoped Realtime, and Offline Flush
/// gateway (F4.3–F4.10).
class SupabaseDataGateway {
  SupabaseDataGateway(
    this._client, {
    required this.rpcGateway,
    required this.storageService,
    OfflinePhotoBlobStore? photoBlobStore,
  }) : photoBlobStore = photoBlobStore ?? OfflinePhotoBlobStore.createDefault();

  final SupabaseClient _client;
  final SupabaseRpcGateway rpcGateway;
  final SupabaseStorageService storageService;
  final OfflinePhotoBlobStore photoBlobStore;

  RealtimeChannel? _activeChannel;

  /// Loads core complex tables in parallel for the active `complex_id` (F4.3–F4.7).
  Future<AppResult<RemoteComplexSnapshot>> fetchComplexSnapshot(
    String complexId,
  ) {
    return _guard(() async {
      final results = await Future.wait<
          List<Map<String, dynamic>>>(<Future<List<Map<String, dynamic>>>>[
        _selectList('houses', complexId: complexId, orderBy: 'block'),
        _selectList(
          'registration_requests',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
        ),
        _selectList('bank_accounts',
            complexId: complexId, orderBy: 'bank_name'),
        _selectList('fee_components', complexId: complexId, orderBy: 'name'),
        _selectList('guards', complexId: complexId, orderBy: 'created_at'),
        _selectList('checkpoints', complexId: complexId, orderBy: 'sort_order'),
        _selectList(
          'announcements',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 30,
        ),
        _selectList(
          'complaints',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 30,
        ),
        _selectList('configurations', complexId: complexId),
      ]);

      final configMap = <String, dynamic>{};
      for (final row in results[8]) {
        final key = row['config_key'];
        if (key is String && key.isNotEmpty) {
          configMap[key] = row['config_value'];
        }
      }

      return RemoteComplexSnapshot(
        complexId: complexId,
        houses: results[0],
        registrationRequests: results[1],
        bankAccounts: results[2],
        feeComponents: results[3],
        guards: results[4],
        checkpoints: results[5],
        announcements: results[6],
        complaints: results[7],
        configurations: configMap,
      );
    });
  }

  /// Paged transactions query (`F4.10`).
  Future<AppResult<PagedResult<Map<String, dynamic>>>> fetchTransactionsPage({
    required String complexId,
    int page = 0,
    int pageSize = 25,
  }) =>
      _fetchPagedTable(
        table: 'transactions',
        complexId: complexId,
        orderBy: 'occurred_at',
        page: page,
        pageSize: pageSize,
      );

  /// Paged payments history query (`F4.10`).
  Future<AppResult<PagedResult<Map<String, dynamic>>>> fetchPaymentsPage({
    required String complexId,
    int page = 0,
    int pageSize = 25,
  }) =>
      _fetchPagedTable(
        table: 'payments',
        complexId: complexId,
        orderBy: 'submitted_at',
        page: page,
        pageSize: pageSize,
      );

  /// Paged patrol rounds query (`F4.10`).
  Future<AppResult<PagedResult<Map<String, dynamic>>>> fetchPatrolRoundsPage({
    required String complexId,
    int page = 0,
    int pageSize = 20,
  }) =>
      _fetchPagedTable(
        table: 'patrol_rounds',
        complexId: complexId,
        orderBy: 'window_start',
        page: page,
        pageSize: pageSize,
      );

  /// Subscribes one multiplexed Realtime channel scoped to `complex_id` for
  /// ONLY the 3 time-critical surfaces: active guard, emergency alerts, and
  /// payment verification status (`F4.8`).
  Stream<ComplexLiveEvent> subscribeComplexLiveEvents(String complexId) {
    final controller = StreamController<ComplexLiveEvent>.broadcast();
    unawaited(unsubscribeLiveEvents());

    final channel = _client.channel('complex_live_$complexId')
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'attendance',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'complex_id',
          value: complexId,
        ),
        callback: (payload) {
          if (!controller.isClosed) {
            controller.add(
              ComplexLiveEvent(
                kind: ComplexLiveEventKind.activeGuardChanged,
                complexId: complexId,
                record: payload.newRecord,
              ),
            );
          }
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'emergency_alerts',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'complex_id',
          value: complexId,
        ),
        callback: (payload) {
          if (!controller.isClosed) {
            controller.add(
              ComplexLiveEvent(
                kind: ComplexLiveEventKind.emergencyChanged,
                complexId: complexId,
                record: payload.newRecord,
              ),
            );
          }
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: 'payments',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'complex_id',
          value: complexId,
        ),
        callback: (payload) {
          if (!controller.isClosed) {
            controller.add(
              ComplexLiveEvent(
                kind: ComplexLiveEventKind.paymentChanged,
                complexId: complexId,
                record: payload.newRecord,
              ),
            );
          }
        },
      )
      ..subscribe();

    _activeChannel = channel;
    controller.onCancel = () {
      unawaited(unsubscribeLiveEvents());
    };
    return controller.stream;
  }

  Future<void> unsubscribeLiveEvents() async {
    final existing = _activeChannel;
    _activeChannel = null;
    if (existing != null) {
      await _client.removeChannel(existing);
    }
  }

  /// Sends one queued offline operation idempotently to Supabase Storage + RPC
  /// (`F4.9`). Deletes the local photo blob once confirmed.
  Future<AppResult<void>> flushOfflineItem({
    required String complexId,
    required OfflineSyncItem item,
  }) async {
    if (item.type == SyncOperationType.patrolPhoto) {
      final p = item.payload;
      final localBlobRef = p['photoBlobRef'] as String?;
      var uploadedPath = (p['photoUrl'] as String?) ?? '';

      if (localBlobRef != null && localBlobRef.isNotEmpty) {
        final bytes = await photoBlobStore.readBytes(localBlobRef);
        if (bytes != null && bytes.isNotEmpty) {
          final upRes = await storageService.uploadJpeg(
            bucket: StorageBuckets.patrolPhotos,
            complexId: complexId,
            objectName: '${item.clientOperationId}.jpg',
            bytes: bytes,
            timestampUtc: item.clientCapturedAtWib.toUtc(),
          );
          if (upRes.isFailure) {
            return AppFailure<void>(upRes.errorOrNull!);
          }
          uploadedPath = upRes.valueOrNull!;
        }
      }

      final rpcRes = await rpcGateway.submitPatrolPhotoIdempotent(
        clientOperationId: item.clientOperationId,
        roundId: (p['roundId'] as String?) ?? '',
        checkpointId: (p['checkpointId'] as String?) ?? '',
        guardId: (p['guardId'] as String?) ?? '',
        photoUrl: uploadedPath,
        photoSha256: (p['photoSha256'] as String?) ?? '',
        photoDhash: (p['photoDhash'] as String?) ?? '',
        latitude: (p['latitude'] as num?)?.toDouble() ?? 0,
        longitude: (p['longitude'] as num?)?.toDouble() ?? 0,
        gpsAccuracyMeters: (p['gpsAccuracyMeters'] as num?)?.toDouble() ?? 0,
        isMockLocation: p['isMockLocation'] == true,
        deviceUptimeMs: item.deviceUptimeMs,
        clientCapturedAtUtc: item.clientCapturedAtWib.toUtc(),
        isOfflineQueued: item.isOfflineQueued,
      );
      if (rpcRes.isFailure) {
        return AppFailure<void>(rpcRes.errorOrNull!);
      }
      if (localBlobRef != null && localBlobRef.isNotEmpty) {
        await photoBlobStore.delete(localBlobRef);
      }
      return const AppSuccess<void>(null);
    }

    return const AppSuccess<void>(null);
  }

  Future<List<Map<String, dynamic>>> _selectList(
    String table, {
    required String complexId,
    String? orderBy,
    bool ascending = true,
    int? limit,
  }) async {
    PostgrestTransformBuilder<PostgrestList> query =
        _client.from(table).select().eq('complex_id', complexId);
    if (orderBy != null) {
      query = query.order(orderBy, ascending: ascending);
    }
    if (limit != null) {
      query = query.limit(limit);
    }
    final rows = await query;
    return rows.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<AppResult<PagedResult<Map<String, dynamic>>>> _fetchPagedTable({
    required String table,
    required String complexId,
    required String orderBy,
    required int page,
    required int pageSize,
  }) {
    return _guard(() async {
      final safePage = page < 0 ? 0 : page;
      final safeSize = pageSize.clamp(5, 100);
      final from = safePage * safeSize;
      // Request one extra row to determine `hasMore` without a COUNT(*) scan.
      final to = from + safeSize;
      final dynamic raw = await _client
          .from(table)
          .select()
          .eq('complex_id', complexId)
          .order(orderBy, ascending: false)
          .range(from, to);
      final list = raw is List
          ? raw
              .whereType<Map<dynamic, dynamic>>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];
      final hasMore = list.length > safeSize;
      final trimmed = hasMore ? list.sublist(0, safeSize) : list;
      return PagedResult<Map<String, dynamic>>(
        items: trimmed,
        page: safePage,
        pageSize: safeSize,
        hasMore: hasMore,
      );
    });
  }

  Future<AppResult<T>> _guard<T>(Future<T> Function() action) async {
    try {
      return AppSuccess<T>(await action());
    } catch (err) {
      return AppFailure<T>(SupabaseErrorMapper.map(err));
    }
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/server_clock.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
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

/// Uploaded transfer proof metadata produced by committee recording (`CI-08`).
@immutable
class UploadedCommitteeProof {
  const UploadedCommitteeProof({
    required this.storagePath,
    required this.sha256,
    required this.dhash,
    required this.sizeBytes,
  });

  final String storagePath;
  final String sha256;
  final String dhash;
  final int sizeBytes;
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
    this.users = const <Map<String, dynamic>>[],
    this.houseMembers = const <Map<String, dynamic>>[],
    this.feeRates = const <Map<String, dynamic>>[],
    this.bills = const <Map<String, dynamic>>[],
    this.payments = const <Map<String, dynamic>>[],
    this.guardRates = const <Map<String, dynamic>>[],
    this.shifts = const <Map<String, dynamic>>[],
    this.shiftAssignments = const <Map<String, dynamic>>[],
    this.shiftOffers = const <Map<String, dynamic>>[],
    this.attendances = const <Map<String, dynamic>>[],
    this.patrolRounds = const <Map<String, dynamic>>[],
    this.patrolPhotos = const <Map<String, dynamic>>[],
    this.transactions = const <Map<String, dynamic>>[],
    this.openingBalances = const <Map<String, dynamic>>[],
    this.links = const <Map<String, dynamic>>[],
    this.emergencyAlerts = const <Map<String, dynamic>>[],
    this.auditLogs = const <Map<String, dynamic>>[],
    this.extraActivities = const <Map<String, dynamic>>[],
    this.pointLedger = const <Map<String, dynamic>>[],
    this.complaintHistory = const <Map<String, dynamic>>[],
    this.vehicles = const <Map<String, dynamic>>[],
    this.cashAdvances = const <Map<String, dynamic>>[],
    this.payslips = const <Map<String, dynamic>>[],
    this.ratings = const <Map<String, dynamic>>[],
    this.houseWatches = const <Map<String, dynamic>>[],
    this.houseWatchChecks = const <Map<String, dynamic>>[],
    this.committeeMembers = const <Map<String, dynamic>>[],
    this.invites = const <Map<String, dynamic>>[],
    this.readiness = const <String, dynamic>{},
    this.myOnboarding = const <String, dynamic>{},
    this.accountBalances = const <Map<String, dynamic>>[],
    this.legacyDisputes = const <Map<String, dynamic>>[],
    this.patrolDisputes = const <Map<String, dynamic>>[],
    this.paymentDisputes = const <Map<String, dynamic>>[],
    this.publishedReports = const <Map<String, dynamic>>[],
    this.reconciliations = const <Map<String, dynamic>>[],
    this.houseCredits = const <Map<String, dynamic>>[],
  });

  /// Sanggahan data awal tunggakan lama (ML-11, 0127).
  final List<Map<String, dynamic>> legacyDisputes;

  /// Sanggahan ronde satpam (terbaca oleh satpam dan pengurus).
  final List<Map<String, dynamic>> patrolDisputes;

  /// Sanggahan warga atas bukti bayar yang ditolak.
  final List<Map<String, dynamic>> paymentDisputes;

  /// Laporan bulanan yang sudah diterbitkan lewat tutup buku.
  final List<Map<String, dynamic>> publishedReports;

  /// Pencocokan saldo aplikasi dengan rekening atau kas fisik.
  final List<Map<String, dynamic>> reconciliations;

  /// Titipan (kelebihan bayar) per rumah yang belum terpakai.
  final List<Map<String, dynamic>> houseCredits;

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
  final List<Map<String, dynamic>> users;
  final List<Map<String, dynamic>> houseMembers;
  final List<Map<String, dynamic>> feeRates;
  final List<Map<String, dynamic>> bills;
  final List<Map<String, dynamic>> payments;
  final List<Map<String, dynamic>> guardRates;
  final List<Map<String, dynamic>> shifts;
  final List<Map<String, dynamic>> shiftAssignments;
  final List<Map<String, dynamic>> shiftOffers;
  final List<Map<String, dynamic>> attendances;
  final List<Map<String, dynamic>> patrolRounds;
  final List<Map<String, dynamic>> patrolPhotos;
  final List<Map<String, dynamic>> transactions;
  final List<Map<String, dynamic>> openingBalances;
  final List<Map<String, dynamic>> links;
  final List<Map<String, dynamic>> emergencyAlerts;
  final List<Map<String, dynamic>> auditLogs;
  final List<Map<String, dynamic>> extraActivities;
  final List<Map<String, dynamic>> pointLedger;
  final List<Map<String, dynamic>> complaintHistory;
  final List<Map<String, dynamic>> vehicles;
  final List<Map<String, dynamic>> cashAdvances;
  final List<Map<String, dynamic>> payslips;
  final List<Map<String, dynamic>> ratings;
  final List<Map<String, dynamic>> houseWatches;
  final List<Map<String, dynamic>> houseWatchChecks;

  /// Rows of `list_committee_members` (0018): who holds which position.
  final List<Map<String, dynamic>> committeeMembers;

  /// Rows of `list_invites` (0018); empty for non-ketua / non-koordinator.
  final List<Map<String, dynamic>> invites;

  /// `get_complex_readiness()` (0020); empty for non-committee users.
  final Map<String, dynamic> readiness;

  /// `get_my_onboarding_state()` (0021): the signed-in user's registration
  /// and whether "Lengkapi data diri" is still due. Empty on older servers.
  final Map<String, dynamic> myOnboarding;

  /// `get_account_balances()` (0050): authoritative per-account balances from
  /// `opening_balances + SUM(transactions)` without 500-row truncation.
  final List<Map<String, dynamic>> accountBalances;
}

/// Logical snapshot slices for incremental Realtime & delta sync (`TA-02`).
enum SnapshotSlice {
  attendance,
  emergency,
  paymentsAndBills,
  finance,
  patrol,
  residents,
  schedule,
  governance,
  houseWatch,
  community,
}

/// Partial table bundle fetched when only one [SnapshotSlice] changes.
@immutable
class RemoteComplexSlice {
  const RemoteComplexSlice({
    required this.slice,
    required this.complexId,
    this.attendances,
    this.emergencyAlerts,
    this.payments,
    this.bills,
    this.bankAccounts,
    this.accountBalances,
    this.transactions,
    this.openingBalances,
    this.feeComponents,
    this.feeRates,
    this.patrolRounds,
    this.patrolPhotos,
    this.extraActivities,
    this.pointLedger,
    this.houses,
    this.houseMembers,
    this.users,
    this.registrationRequests,
    this.shifts,
    this.shiftAssignments,
    this.shiftOffers,
    this.guards,
    this.guardRates,
    this.checkpoints,
    this.configurations,
    this.committeeMembers,
    this.invites,
    this.readiness,
    this.houseWatches,
    this.houseWatchChecks,
    this.announcements,
    this.complaints,
    this.complaintHistory,
    this.links,
    this.legacyDisputes,
    this.patrolDisputes,
    this.paymentDisputes,
    this.publishedReports,
    this.reconciliations,
    this.houseCredits,
    this.cashAdvances,
    this.payslips,
    this.ratings,
  });

  final SnapshotSlice slice;
  final List<Map<String, dynamic>>? legacyDisputes;
  final List<Map<String, dynamic>>? patrolDisputes;
  final List<Map<String, dynamic>>? paymentDisputes;
  final List<Map<String, dynamic>>? publishedReports;
  final List<Map<String, dynamic>>? reconciliations;
  final List<Map<String, dynamic>>? houseCredits;
  final List<Map<String, dynamic>>? cashAdvances;
  final List<Map<String, dynamic>>? payslips;
  final List<Map<String, dynamic>>? ratings;
  final String complexId;
  final List<Map<String, dynamic>>? attendances;
  final List<Map<String, dynamic>>? emergencyAlerts;
  final List<Map<String, dynamic>>? payments;
  final List<Map<String, dynamic>>? bills;
  final List<Map<String, dynamic>>? bankAccounts;
  final List<Map<String, dynamic>>? accountBalances;
  final List<Map<String, dynamic>>? transactions;
  final List<Map<String, dynamic>>? openingBalances;
  final List<Map<String, dynamic>>? feeComponents;
  final List<Map<String, dynamic>>? feeRates;
  final List<Map<String, dynamic>>? patrolRounds;
  final List<Map<String, dynamic>>? patrolPhotos;
  final List<Map<String, dynamic>>? extraActivities;
  final List<Map<String, dynamic>>? pointLedger;
  final List<Map<String, dynamic>>? houses;
  final List<Map<String, dynamic>>? houseMembers;
  final List<Map<String, dynamic>>? users;
  final List<Map<String, dynamic>>? registrationRequests;
  final List<Map<String, dynamic>>? shifts;
  final List<Map<String, dynamic>>? shiftAssignments;
  final List<Map<String, dynamic>>? shiftOffers;
  final List<Map<String, dynamic>>? guards;
  final List<Map<String, dynamic>>? guardRates;
  final List<Map<String, dynamic>>? checkpoints;
  final Map<String, dynamic>? configurations;
  final List<Map<String, dynamic>>? committeeMembers;
  final List<Map<String, dynamic>>? invites;
  final Map<String, dynamic>? readiness;
  final List<Map<String, dynamic>>? houseWatches;
  final List<Map<String, dynamic>>? houseWatchChecks;
  final List<Map<String, dynamic>>? announcements;
  final List<Map<String, dynamic>>? complaints;
  final List<Map<String, dynamic>>? complaintHistory;
  final List<Map<String, dynamic>>? links;
}

/// Scoped Realtime event types strictly limited to the 3 free-tier-safe tables
/// (`attendance`, `emergency_alerts`, `payments` — F4.8) plus [liveDataTables].
enum ComplexLiveEventKind {
  activeGuardChanged,
  emergencyChanged,
  paymentChanged,

  /// Any other complex table changed (bills, houses, accounts, ...): the
  /// app refreshes the mapped [SnapshotSlice] (or full snapshot when unknown).
  dataChanged,
}

@immutable
class ComplexLiveEvent {
  const ComplexLiveEvent({
    required this.kind,
    required this.complexId,
    required this.record,
    this.table,
  });

  final ComplexLiveEventKind kind;
  final String complexId;
  final Map<String, dynamic> record;
  final String? table;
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

  /// Tables whose secret columns are not readable by `authenticated`
  /// (migration 0015). `select=*` on them fails with 42501, so the client must
  /// request only the granted columns. Keep in sync with 0015 section 4.
  @visibleForTesting
  static const Map<String, String> restrictedSelectColumns = <String, String>{
    // Hidden: pin_hash.
    'guards':
        'id,complex_id,user_id,guard_type,phone_mode,failed_pin_attempts,'
        'pin_locked_until,join_date,end_date,is_active,pin_locked_at,'
        'pin_updated_at,photo_url',
    // Hidden: qr_secret.
    'checkpoints':
        'id,complex_id,name,latitude,longitude,radius_meters,sort_order,'
        'is_active',
    // Hidden: auth_uid. Phone and email come from list_contacts (AB-12).
    'users':
        'id,complex_id,full_name,primary_role,is_approved,'
        'is_active,whatsapp_reminder_enabled,last_active_at,created_at',
  };

  final SupabaseClient _client;
  final SupabaseRpcGateway rpcGateway;
  final SupabaseStorageService storageService;
  final OfflinePhotoBlobStore photoBlobStore;

  RealtimeChannel? _activeChannel;
  StreamController<ComplexLiveEvent>? _activeLiveController;

  /// Returns `true` only for schema/permission-optional PostgREST errors
  /// (missing table/column/function or RLS-restricted table) so transient
  /// network/timeout/401/5xx errors are never silently swallowed as empty lists.
  static bool _isSchemaOrPermissionOptionalError(Object err) {
    if (err is PostgrestException) {
      const optionalCodes = <String>{
        '42P01', // undefined_table
        '42703', // undefined_column
        '42501', // insufficient_privilege
        'PGRST202', // function not found
        'PGRST204', // column not found in schema cache
        'PGRST205', // table not found in schema cache
      };
      if (optionalCodes.contains(err.code)) return true;
    }
    return false;
  }

  /// Loads core complex tables in parallel for the active `complex_id` (F4.3–F4.7).
  Future<AppResult<RemoteComplexSnapshot>> fetchComplexSnapshot(
    String complexId,
  ) {
    return _guard(() async {
      final results = await Future.wait<List<Map<String, dynamic>>>(<
        Future<List<Map<String, dynamic>>>
      >[
        _selectList('houses', complexId: complexId, orderBy: 'block'),
        _selectListOptional(
          'registration_requests',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
        ),
        _selectList(
          'bank_accounts',
          complexId: complexId,
          orderBy: 'bank_name',
        ),
        _selectList('fee_components', complexId: complexId, orderBy: 'name'),
        _selectList('guards', complexId: complexId),
        _selectList('checkpoints', complexId: complexId, orderBy: 'sort_order'),
        _announcementsWithReads(complexId: complexId),
        _selectListOptional(
          'complaints',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 200,
        ),
        _selectListOptional('configurations', complexId: complexId),
        _selectListOptional('users', complexId: complexId),
        _selectListOptional('house_members', complexId: complexId),
        _selectListOptional('fee_rates', complexId: complexId),
        // IPL terbit 12 bulan sekaligus (0031): ambil semua tagihan per
        // halaman, karena server membatasi 1000 baris per permintaan.
        _selectAllBillsOptional(complexId: complexId),
        _selectListOptional(
          'payments',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 500,
        ),
        _selectListOptional(
          'guard_rates',
          complexId: complexId,
          // Oldest first, so the newest rate wins in the hydrator.
          orderBy: 'effective_month',
        ),
        _selectListOptional('shifts', complexId: complexId),
        _selectListOptional(
          'shift_assignments',
          complexId: complexId,
          orderBy: 'shift_date',
          ascending: false,
          limit: 1000,
        ),
        _selectListOptional(
          'shift_offers',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 100,
        ),
        _selectListOptional(
          'attendance',
          complexId: complexId,
          orderBy: 'login_at',
          ascending: false,
          limit: 1000,
        ),
        _selectListOptional(
          'patrol_rounds',
          complexId: complexId,
          orderBy: 'window_start',
          ascending: false,
          limit: 1000,
        ),
        _selectListOptional(
          'patrol_photos',
          complexId: complexId,
          orderBy: 'client_captured_at',
          ascending: false,
          limit: 1000,
        ),
        _selectTransactionsOptional(complexId: complexId),
        _selectListOptional('opening_balances', complexId: complexId),
        _selectListOptional(
          'links',
          complexId: complexId,
          orderBy: 'sort_order',
        ),
        _selectListOptional(
          'emergency_alerts',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 50,
        ),
        _selectListOptional(
          'audit_logs',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 300,
        ),
        _rpcListBestEffort('list_committee_members'),
        _rpcListBestEffort('list_invites'),
        _selectListOptional(
          'extra_activities',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 200,
        ),
        _selectListOptional(
          'point_ledger',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 500,
        ),
        _selectListOptional(
          'complaint_history',
          complexId: complexId,
          orderBy: 'changed_at',
          // Terbaru dulu: batas 500 baris tidak boleh membuang riwayat baru.
          ascending: false,
          limit: 500,
        ),
        _selectListOptional(
          'vehicles',
          complexId: complexId,
          orderBy: 'plate_normalized',
          limit: 500,
        ),
        _selectListOptional(
          'cash_advances',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 200,
        ),
        _selectListOptional(
          'payslips',
          complexId: complexId,
          orderBy: 'period_month',
          ascending: false,
          limit: 200,
        ),
        _selectListOptional(
          'ratings',
          complexId: complexId,
          orderBy: 'period_month',
          ascending: false,
          limit: 500,
        ),
        _selectListOptional(
          'house_watches',
          complexId: complexId,
          orderBy: 'start_date',
          ascending: false,
          limit: 200,
        ),
        _selectListOptional(
          'house_watch_checks',
          complexId: complexId,
          orderBy: 'checked_at',
          ascending: false,
          limit: 300,
        ),
        _selectListOptional(
          'legacy_bill_disputes',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 500,
        ),
        _selectListOptional(
          'patrol_disputes',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 300,
        ),
        _selectListOptional(
          'payment_disputes',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 300,
        ),
        _selectListOptional(
          'published_reports',
          complexId: complexId,
          orderBy: 'period_month',
          ascending: false,
          limit: 60,
        ),
        _selectListOptional(
          'reconciliations',
          complexId: complexId,
          orderBy: 'created_at',
          ascending: false,
          limit: 100,
        ),
        _houseCreditsOptional(complexId: complexId),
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
        users: results[9],
        houseMembers: results[10],
        feeRates: results[11],
        bills: results[12],
        payments: results[13],
        guardRates: results[14],
        shifts: results[15],
        shiftAssignments: results[16],
        shiftOffers: results[17],
        attendances: results[18],
        patrolRounds: results[19],
        patrolPhotos: results[20],
        transactions: results[21],
        openingBalances: results[22],
        links: results[23],
        emergencyAlerts: results[24],
        auditLogs: results[25],
        committeeMembers: results[26],
        invites: results[27],
        extraActivities: results[28],
        pointLedger: results[29],
        complaintHistory: results[30],
        vehicles: results[31],
        cashAdvances: results[32],
        payslips: results[33],
        ratings: await _ratingsOrOwn(results[34]),
        houseWatches: mergeHouseWatchRows(
          results[35],
          await _rpcListBestEffort('list_active_house_watches'),
        ),
        houseWatchChecks: results[36],
        legacyDisputes: results[37],
        patrolDisputes: results[38],
        paymentDisputes: results[39],
        publishedReports: results[40],
        reconciliations: results[41],
        houseCredits: results[42],
        readiness: await _rpcMapBestEffort('get_complex_readiness'),
        myOnboarding: await _rpcMapBestEffort('get_my_onboarding_state'),
        accountBalances: await _rpcListOptional('get_account_balances'),
      );
    });
  }

  /// Paged transactions query (`F4.10`).
  Future<AppResult<PagedResult<Map<String, dynamic>>>> fetchTransactionsPage({
    required String complexId,
    int page = 0,
    int pageSize = 25,
  }) => _fetchPagedTable(
    table: 'transactions',
    complexId: complexId,
    orderBy: 'tx_date',
    page: page,
    pageSize: pageSize,
  );

  /// Paged payments history query (`F4.10`).
  Future<AppResult<PagedResult<Map<String, dynamic>>>> fetchPaymentsPage({
    required String complexId,
    int page = 0,
    int pageSize = 25,
  }) => _fetchPagedTable(
    table: 'payments',
    complexId: complexId,
    orderBy: 'created_at',
    page: page,
    pageSize: pageSize,
  );

  /// Fetches payment history scoped to a single [houseId] so house details
  /// (`P04`) and the 24-hour committee reversal list are never truncated by
  /// the complex-wide 500-row snapshot cap (`CI-08`).
  Future<AppResult<List<Map<String, dynamic>>>> fetchPaymentsForHouse({
    required String complexId,
    required String houseId,
    int limit = 200,
  }) {
    return _guard(() async {
      final safeLimit = limit.clamp(1, 500);
      final dynamic raw = await _client
          .from('payments')
          .select(restrictedSelectColumns['payments'] ?? '*')
          .eq('complex_id', complexId)
          .eq('house_id', houseId)
          .order('created_at', ascending: false)
          .limit(safeLimit);
      return raw is List
          ? raw
                .whereType<Map<dynamic, dynamic>>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : <Map<String, dynamic>>[];
    });
  }

  /// Maximum size enforced by `storage.buckets` (`0082`) for `payment-proofs`.
  static const int maxPaymentProofBytes = 1048576;

  /// Computes `sha256` & `dhash` (`AB-07`) and uploads a committee-recorded
  /// transfer proof into the target house folder
  /// `payment-proofs/{complexId}/{houseId}/...` so both committee and the
  /// target house's residents can read it via Storage RLS (`CI-02` / `CI-08`).
  Future<AppResult<UploadedCommitteeProof>> uploadCommitteePaymentProof({
    required String complexId,
    required String houseId,
    required Uint8List bytes,
    String? operationId,
    DateTime? timestampUtc,
  }) async {
    if (bytes.isEmpty) {
      return const AppFailure<UploadedCommitteeProof>(
        AppException(
          code: 'EMPTY_IMAGE',
          message: 'Foto bukti transfer kosong. Silakan pilih foto ulang.',
        ),
      );
    }
    if (bytes.length > maxPaymentProofBytes) {
      return const AppFailure<UploadedCommitteeProof>(
        AppException(
          code: 'FILE_TOO_LARGE',
          message:
              'Ukuran foto bukti terlalu besar (maksimal 1 MB). Pilih ulang atau kompres foto dulu.',
        ),
      );
    }
    final cleanHouseId = houseId.trim();
    if (cleanHouseId.isEmpty) {
      return const AppFailure<UploadedCommitteeProof>(
        AppException(
          code: 'HOUSE_NOT_FOUND',
          message:
              'Pilih rumah tujuan terlebih dahulu sebelum mengunggah bukti.',
        ),
      );
    }
    final sigs = await ImageHasher.computeSignatures(bytes);
    final rawOp = (operationId ?? '').trim();
    final objectName = rawOp.isNotEmpty
        ? 'cm_$rawOp.jpg'
        : 'cm_${DateTime.now().toUtc().microsecondsSinceEpoch}.jpg';
    final uploadRes = await storageService.uploadJpeg(
      bucket: StorageBuckets.paymentProofs,
      complexId: complexId,
      ownerUserId: cleanHouseId,
      objectName: objectName,
      bytes: bytes,
      timestampUtc: timestampUtc,
    );
    if (uploadRes.isFailure) {
      return AppFailure<UploadedCommitteeProof>(uploadRes.errorOrNull!);
    }
    return AppSuccess<UploadedCommitteeProof>(
      UploadedCommitteeProof(
        storagePath: uploadRes.valueOrNull!,
        sha256: sigs.sha256,
        dhash: sigs.perceptualSig,
        sizeBytes: bytes.length,
      ),
    );
  }

  /// Paged patrol rounds query (`F4.10`).
  Future<AppResult<PagedResult<Map<String, dynamic>>>> fetchPatrolRoundsPage({
    required String complexId,
    int page = 0,
    int pageSize = 20,
  }) => _fetchPagedTable(
    table: 'patrol_rounds',
    complexId: complexId,
    orderBy: 'window_start',
    page: page,
    pageSize: pageSize,
  );

  /// Tables (besides attendance, emergency alerts and payments) whose
  /// changes reload the app. Must match the `supabase_realtime` publication
  /// in migration 0030.
  static const List<String> liveDataTables = <String>[
    'houses',
    'house_members',
    'users',
    'registration_requests',
    'bank_accounts',
    'opening_balances',
    'fee_components',
    'fee_rates',
    'bills',
    'transactions',
    'announcements',
    'complaints',
    'guards',
    'shifts',
    'shift_assignments',
    'shift_offers',
    'patrol_rounds',
    'checkpoints',
    'links',
    'configurations',
    'committee_terms',
    'complex_invites',
    'house_watches',
    'house_watch_checks',
    'legacy_bill_disputes',
  ];

  /// Maps a Realtime table name (or [ComplexLiveEventKind]) to its
  /// [SnapshotSlice] so a single row change only re-fetches its own slice
  /// (`TA-02`).
  static SnapshotSlice? sliceForTable(
    String? table, {
    ComplexLiveEventKind? fallbackKind,
  }) {
    switch (table) {
      case 'attendance':
        return SnapshotSlice.attendance;
      case 'emergency_alerts':
        return SnapshotSlice.emergency;
      case 'payments':
      case 'bills':
      case 'legacy_bill_disputes':
      case 'payment_disputes':
      case 'house_credits':
        return SnapshotSlice.paymentsAndBills;
      case 'transactions':
      case 'bank_accounts':
      case 'opening_balances':
      case 'fee_components':
      case 'fee_rates':
      case 'published_reports':
      case 'reconciliations':
        return SnapshotSlice.finance;
      case 'patrol_rounds':
      case 'patrol_photos':
      case 'extra_activities':
      case 'point_ledger':
      case 'patrol_disputes':
      case 'cash_advances':
      case 'payslips':
      case 'ratings':
        return SnapshotSlice.patrol;
      case 'houses':
      case 'house_members':
      case 'users':
      case 'registration_requests':
        return SnapshotSlice.residents;
      case 'shifts':
      case 'shift_assignments':
      case 'shift_offers':
        return SnapshotSlice.schedule;
      case 'guards':
      case 'guard_rates':
      case 'checkpoints':
      case 'configurations':
      case 'committee_terms':
      case 'complex_invites':
        return SnapshotSlice.governance;
      case 'house_watches':
      case 'house_watch_checks':
        return SnapshotSlice.houseWatch;
      case 'announcements':
      case 'complaints':
      case 'complaint_history':
      case 'links':
        return SnapshotSlice.community;
    }
    return switch (fallbackKind) {
      ComplexLiveEventKind.activeGuardChanged => SnapshotSlice.attendance,
      ComplexLiveEventKind.emergencyChanged => SnapshotSlice.emergency,
      ComplexLiveEventKind.paymentChanged => SnapshotSlice.paymentsAndBills,
      ComplexLiveEventKind.dataChanged || null => null,
    };
  }

  /// Parses a slice identifier returned by `get_changes_since` (`0066`).
  static SnapshotSlice? sliceFromServerName(String name) {
    for (final s in SnapshotSlice.values) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// Returns the subset of [liveDataTables] relevant to the user's role so
  /// residents never waste Realtime quota on guard/committee-only tables
  /// (`TA-02`).
  static List<String> liveTablesForRole({
    required String primaryRole,
    required bool isCommittee,
    required bool isPosDevice,
  }) {
    if (isCommittee) return liveDataTables;
    if (isPosDevice || primaryRole == 'satpam') {
      return const <String>[
        'houses',
        'users',
        'announcements',
        'complaints',
        'guards',
        'shifts',
        'shift_assignments',
        'shift_offers',
        'patrol_rounds',
        'checkpoints',
        'links',
        'configurations',
        'house_watches',
        'house_watch_checks',
      ];
    }
    return const <String>[
      'houses',
      'house_members',
      'users',
      'bank_accounts',
      'fee_components',
      'fee_rates',
      'bills',
      'legacy_bill_disputes',
      'announcements',
      'complaints',
      'guards',
      'shifts',
      'shift_assignments',
      'links',
      'configurations',
      'house_watches',
      'house_watch_checks',
    ];
  }

  /// Fetches ONLY the tables belonging to [slice] (`TA-02`), e.g. 1 query for
  /// `SnapshotSlice.attendance` or `SnapshotSlice.emergency`.
  Future<AppResult<RemoteComplexSlice>> fetchComplexSlice({
    required String complexId,
    required SnapshotSlice slice,
  }) {
    return _guard(() async {
      switch (slice) {
        case SnapshotSlice.attendance:
          final rows = await _selectListOptional(
            'attendance',
            complexId: complexId,
            orderBy: 'login_at',
            ascending: false,
            limit: 1000,
          );
          return RemoteComplexSlice(
            slice: slice,
            complexId: complexId,
            attendances: rows,
          );
        case SnapshotSlice.emergency:
          final rows = await _selectListOptional(
            'emergency_alerts',
            complexId: complexId,
            orderBy: 'created_at',
            ascending: false,
            limit: 50,
          );
          return RemoteComplexSlice(
            slice: slice,
            complexId: complexId,
            emergencyAlerts: rows,
          );
        case SnapshotSlice.paymentsAndBills:
          final results = await Future.wait<List<Map<String, dynamic>>>(
            <Future<List<Map<String, dynamic>>>>[
              _selectListOptional(
                'payments',
                complexId: complexId,
                orderBy: 'created_at',
                ascending: false,
                limit: 500,
              ),
              _selectAllBillsOptional(complexId: complexId),
              _selectList(
                'bank_accounts',
                complexId: complexId,
                orderBy: 'bank_name',
              ),
              _rpcListOptional('get_account_balances'),
              _selectListOptional(
                'legacy_bill_disputes',
                complexId: complexId,
                orderBy: 'created_at',
                ascending: false,
                limit: 500,
              ),
              _selectListOptional(
                'payment_disputes',
                complexId: complexId,
                orderBy: 'created_at',
                ascending: false,
                limit: 300,
              ),
              _houseCreditsOptional(complexId: complexId),
            ],
          );
          return RemoteComplexSlice(
            slice: slice,
            complexId: complexId,
            payments: results[0],
            bills: results[1],
            bankAccounts: results[2],
            accountBalances: results[3],
            legacyDisputes: results[4],
            paymentDisputes: results[5],
            houseCredits: results[6],
          );
        case SnapshotSlice.finance:
          final results = await Future.wait<List<Map<String, dynamic>>>(
            <Future<List<Map<String, dynamic>>>>[
              _selectTransactionsOptional(complexId: complexId),
              _selectList(
                'bank_accounts',
                complexId: complexId,
                orderBy: 'bank_name',
              ),
              _selectListOptional('opening_balances', complexId: complexId),
              _selectList(
                'fee_components',
                complexId: complexId,
                orderBy: 'name',
              ),
              _selectListOptional('fee_rates', complexId: complexId),
              _rpcListOptional('get_account_balances'),
              _selectListOptional(
                'published_reports',
                complexId: complexId,
                orderBy: 'period_month',
                ascending: false,
                limit: 60,
              ),
              _selectListOptional(
                'reconciliations',
                complexId: complexId,
                orderBy: 'created_at',
                ascending: false,
                limit: 100,
              ),
            ],
          );
          return RemoteComplexSlice(
            slice: slice,
            complexId: complexId,
            transactions: results[0],
            bankAccounts: results[1],
            openingBalances: results[2],
            feeComponents: results[3],
            feeRates: results[4],
            accountBalances: results[5],
            publishedReports: results[6],
            reconciliations: results[7],
          );
        case SnapshotSlice.patrol:
          final results = await Future.wait<List<Map<String, dynamic>>>(
            <Future<List<Map<String, dynamic>>>>[
              _selectListOptional(
                'patrol_rounds',
                complexId: complexId,
                orderBy: 'window_start',
                ascending: false,
                limit: 1000,
              ),
              _selectListOptional(
                'patrol_photos',
                complexId: complexId,
                orderBy: 'client_captured_at',
                ascending: false,
                limit: 1000,
              ),
              _selectListOptional(
                'extra_activities',
                complexId: complexId,
                orderBy: 'created_at',
                ascending: false,
                limit: 200,
              ),
              _selectListOptional(
                'point_ledger',
                complexId: complexId,
                orderBy: 'created_at',
                ascending: false,
                limit: 500,
              ),
              _selectListOptional(
                'patrol_disputes',
                complexId: complexId,
                orderBy: 'created_at',
                ascending: false,
                limit: 300,
              ),
              _selectListOptional(
                'cash_advances',
                complexId: complexId,
                orderBy: 'created_at',
                ascending: false,
                limit: 200,
              ),
              _selectListOptional(
                'payslips',
                complexId: complexId,
                orderBy: 'period_month',
                ascending: false,
                limit: 200,
              ),
              _selectListOptional(
                'ratings',
                complexId: complexId,
                orderBy: 'period_month',
                ascending: false,
                limit: 500,
              ),
            ],
          );
          return RemoteComplexSlice(
            slice: slice,
            complexId: complexId,
            patrolRounds: results[0],
            patrolPhotos: results[1],
            extraActivities: results[2],
            pointLedger: results[3],
            patrolDisputes: results[4],
            cashAdvances: results[5],
            payslips: results[6],
            ratings: await _ratingsOrOwn(results[7]),
          );
        case SnapshotSlice.residents:
          final results = await Future.wait<List<Map<String, dynamic>>>(
            <Future<List<Map<String, dynamic>>>>[
              _selectList('houses', complexId: complexId, orderBy: 'block'),
              _selectListOptional('house_members', complexId: complexId),
              _selectListOptional('users', complexId: complexId),
              _selectListOptional(
                'registration_requests',
                complexId: complexId,
                orderBy: 'created_at',
                ascending: false,
              ),
              _houseCreditsOptional(complexId: complexId),
            ],
          );
          return RemoteComplexSlice(
            slice: slice,
            complexId: complexId,
            houses: results[0],
            houseMembers: results[1],
            users: results[2],
            registrationRequests: results[3],
            houseCredits: results[4],
          );
        case SnapshotSlice.schedule:
          final results = await Future.wait<List<Map<String, dynamic>>>(
            <Future<List<Map<String, dynamic>>>>[
              _selectListOptional('shifts', complexId: complexId),
              _selectListOptional(
                'shift_assignments',
                complexId: complexId,
                orderBy: 'shift_date',
                ascending: false,
                limit: 1000,
              ),
              _selectListOptional(
                'shift_offers',
                complexId: complexId,
                orderBy: 'created_at',
                ascending: false,
                limit: 100,
              ),
            ],
          );
          return RemoteComplexSlice(
            slice: slice,
            complexId: complexId,
            shifts: results[0],
            shiftAssignments: results[1],
            shiftOffers: results[2],
          );
        case SnapshotSlice.governance:
          final results = await Future.wait<List<Map<String, dynamic>>>(
            <Future<List<Map<String, dynamic>>>>[
              _selectList('guards', complexId: complexId),
              _selectListOptional(
                'guard_rates',
                complexId: complexId,
                orderBy: 'effective_month',
              ),
              _selectList(
                'checkpoints',
                complexId: complexId,
                orderBy: 'sort_order',
              ),
              _selectListOptional('configurations', complexId: complexId),
              _selectListOptional('users', complexId: complexId),
              _rpcListBestEffort('list_committee_members'),
              _rpcListBestEffort('list_invites'),
            ],
          );
          final cfgMap = <String, dynamic>{};
          for (final row in results[3]) {
            final k = row['config_key'];
            if (k is String && k.isNotEmpty) cfgMap[k] = row['config_value'];
          }
          return RemoteComplexSlice(
            slice: slice,
            complexId: complexId,
            guards: results[0],
            guardRates: results[1],
            checkpoints: results[2],
            configurations: cfgMap,
            users: results[4],
            committeeMembers: results[5],
            invites: results[6],
            readiness: await _rpcMapBestEffort('get_complex_readiness'),
          );
        case SnapshotSlice.houseWatch:
          final results = await Future.wait<List<Map<String, dynamic>>>(
            <Future<List<Map<String, dynamic>>>>[
              _selectListOptional(
                'house_watches',
                complexId: complexId,
                orderBy: 'start_date',
                ascending: false,
                limit: 200,
              ),
              _selectListOptional(
                'house_watch_checks',
                complexId: complexId,
                orderBy: 'checked_at',
                ascending: false,
                limit: 300,
              ),
            ],
          );
          return RemoteComplexSlice(
            slice: slice,
            complexId: complexId,
            houseWatches: mergeHouseWatchRows(
              results[0],
              await _rpcListBestEffort('list_active_house_watches'),
            ),
            houseWatchChecks: results[1],
          );
        case SnapshotSlice.community:
          final results = await Future.wait<List<Map<String, dynamic>>>(<
            Future<List<Map<String, dynamic>>>
          >[
            _announcementsWithReads(complexId: complexId),
            _selectListOptional(
              'complaints',
              complexId: complexId,
              orderBy: 'created_at',
              ascending: false,
              limit: 200,
            ),
            _selectListOptional(
              'complaint_history',
              complexId: complexId,
              orderBy: 'changed_at',
              // Terbaru dulu: batas 500 baris tidak boleh membuang riwayat baru.
              ascending: false,
              limit: 500,
            ),
            _selectListOptional(
              'links',
              complexId: complexId,
              orderBy: 'sort_order',
            ),
          ]);
          return RemoteComplexSlice(
            slice: slice,
            complexId: complexId,
            announcements: results[0],
            complaints: results[1],
            complaintHistory: results[2],
            links: results[3],
          );
      }
    });
  }

  /// Subscribes one multiplexed Realtime channel scoped to `complex_id` and
  /// filtered by user role (`TA-02`).
  Stream<ComplexLiveEvent> subscribeComplexLiveEvents(
    String complexId, {
    String primaryRole = 'warga',
    bool isCommittee = true,
    bool isPosDevice = false,
  }) {
    final previousChannel = _activeChannel;
    final previousController = _activeLiveController;
    _activeChannel = null;
    _activeLiveController = null;
    if (previousChannel != null) {
      unawaited(_client.removeChannel(previousChannel));
    }
    if (previousController != null && !previousController.isClosed) {
      unawaited(previousController.close());
    }

    final controller = StreamController<ComplexLiveEvent>.broadcast();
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
                table: 'attendance',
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
                table: 'emergency_alerts',
              ),
            );
          }
        },
      );
    if (isCommittee || (!isPosDevice && primaryRole != 'satpam')) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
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
                table: 'payments',
              ),
            );
          }
        },
      );
    }
    final roleTables = liveTablesForRole(
      primaryRole: primaryRole,
      isCommittee: isCommittee,
      isPosDevice: isPosDevice,
    );
    for (final table in roleTables) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'complex_id',
          value: complexId,
        ),
        callback: (payload) {
          if (!controller.isClosed) {
            controller.add(
              ComplexLiveEvent(
                kind: ComplexLiveEventKind.dataChanged,
                complexId: complexId,
                record: payload.newRecord,
                table: table,
              ),
            );
          }
        },
      );
    }
    channel.subscribe();

    _activeChannel = channel;
    _activeLiveController = controller;
    controller.onCancel = () {
      if (identical(_activeChannel, channel)) {
        unawaited(unsubscribeLiveEvents());
      }
    };
    return controller.stream;
  }

  Future<void> unsubscribeLiveEvents() async {
    final existing = _activeChannel;
    final existingController = _activeLiveController;
    _activeChannel = null;
    _activeLiveController = null;
    if (existing != null) {
      await _client.removeChannel(existing);
    }
    if (existingController != null && !existingController.isClosed) {
      await existingController.close();
    }
  }

  /// Patrol point id sent to `submit_patrol_photo_idempotent`: the virtual
  /// "Keliling komplek" point is not a server row, so it goes as NULL.
  static String? serverCheckpointId(String? localId) {
    final id = localId?.trim() ?? '';
    if (id.isEmpty || Checkpoint.isWholeComplexId(id)) return null;
    return id;
  }

  /// Converts arbitrary operation IDs (e.g. `op-pay-1`) into deterministic
  /// RFC-4122 UUIDs so Postgres `UUID` RPC arguments never reject legacy IDs.
  static String normalizeOperationUuid(String raw) {
    final trimmed = raw.trim().toLowerCase();
    final uuidPattern = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    );
    if (uuidPattern.hasMatch(trimmed)) return trimmed;
    final hex = ImageHasher.sha256Hex(
      Uint8List.fromList(utf8.encode('op:$trimmed')),
    );
    return '${hex.substring(0, 8)}-'
        '${hex.substring(8, 12)}-'
        '5${hex.substring(13, 16)}-'
        'a${hex.substring(17, 20)}-'
        '${hex.substring(20, 32)}';
  }

  /// Sends one queued offline operation idempotently to Supabase Storage + RPC
  /// (`F4.9`). Deletes the local photo blob once confirmed.
  Future<AppResult<void>> flushOfflineItem({
    required String complexId,
    required OfflineSyncItem item,
  }) async {
    final normalizedOpId = normalizeOperationUuid(item.clientOperationId);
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
            objectName: '$normalizedOpId.jpg',
            bytes: bytes,
            timestampUtc: WibDateTime.wibToUtc(item.clientCapturedAtWib),
          );
          if (upRes.isFailure) {
            return AppFailure<void>(upRes.errorOrNull!);
          }
          uploadedPath = upRes.valueOrNull!;
        } else if (uploadedPath.isEmpty) {
          return const AppFailure<void>(
            AppException(
              code: 'PHOTO_MISSING',
              message: 'Foto patroli offline tidak ditemukan di perangkat.',
            ),
          );
        }
      }

      final rawRoundId = (p['roundId'] as String?) ?? '';
      final normalizedRoundId = rawRoundId.trim().isEmpty
          ? normalizeOperationUuid(
              'round:${p['assignmentId'] ?? ''}:${p['roundNumber'] ?? 1}',
            )
          : normalizeOperationUuid(rawRoundId);
      final rawAssignmentId = (p['assignmentId'] as String?)?.trim();
      final rpcRes = await rpcGateway.submitPatrolPhotoIdempotent(
        clientOperationId: normalizedOpId,
        roundId: normalizedRoundId,
        checkpointId: serverCheckpointId(p['checkpointId'] as String?),
        guardId: (p['guardId'] as String?) ?? '',
        photoUrl: uploadedPath,
        photoSha256: (p['photoSha256'] as String?) ?? '',
        photoDhash:
            (p['photoDhash'] as String?) ??
            (p['photoPerceptualSig'] as String?) ??
            '',
        latitude: (p['latitude'] as num?)?.toDouble() ?? 0,
        longitude: (p['longitude'] as num?)?.toDouble() ?? 0,
        gpsAccuracyMeters: (p['gpsAccuracyMeters'] as num?)?.toDouble() ?? 0,
        isMockLocation: p['isMockLocation'] == true,
        deviceUptimeMs: item.deviceUptimeMs,
        clientCapturedAtUtc: WibDateTime.wibToUtc(item.clientCapturedAtWib),
        isOfflineQueued: item.isOfflineQueued,
        assignmentId: rawAssignmentId != null && rawAssignmentId.isNotEmpty
            ? rawAssignmentId
            : null,
        roundNumber: (p['roundNumber'] as num?)?.toInt(),
        qrToken: p['qrToken'] as String?,
      );
      if (rpcRes.isFailure) {
        return AppFailure<void>(rpcRes.errorOrNull!);
      }
      if (localBlobRef != null && localBlobRef.isNotEmpty) {
        await photoBlobStore.delete(localBlobRef);
      }
      return const AppSuccess<void>(null);
    }

    if (item.type == SyncOperationType.paymentProof) {
      final p = item.payload;
      final localBlobRef = p['photoBlobRef'] as String?;
      var uploadedPath = (p['proofUrl'] as String?) ?? '';
      final submittedByUserId = (p['submittedByUserId'] as String?)?.trim();

      if (localBlobRef != null && localBlobRef.isNotEmpty) {
        final bytes = await photoBlobStore.readBytes(localBlobRef);
        if (bytes != null && bytes.isNotEmpty) {
          final upRes = await storageService.uploadJpeg(
            bucket: StorageBuckets.paymentProofs,
            complexId: complexId,
            ownerUserId: submittedByUserId,
            objectName: '$normalizedOpId.jpg',
            bytes: bytes,
            timestampUtc: WibDateTime.wibToUtc(item.clientCapturedAtWib),
          );
          if (upRes.isFailure) {
            return AppFailure<void>(upRes.errorOrNull!);
          }
          uploadedPath = upRes.valueOrNull!;
        } else if (uploadedPath.isEmpty) {
          return const AppFailure<void>(
            AppException(
              code: 'PHOTO_MISSING',
              message:
                  'Foto bukti transfer offline tidak ditemukan di perangkat.',
            ),
          );
        }
      }

      final rawMonths = p['billingMonthsIso'];
      final monthsIso = rawMonths is List
          ? rawMonths.whereType<String>().toList()
          : const <String>[];

      final rawReasons = p['proofCheckReasons'];
      final proofCheckReasons = rawReasons is List
          ? rawReasons.whereType<String>().toList()
          : null;

      final rpcRes = await rpcGateway.submitPaymentIdempotent(
        clientOperationId: normalizedOpId,
        houseId: (p['houseId'] as String?) ?? '',
        bankAccountId: (p['bankAccountId'] as String?) ?? '',
        billingMonthsIso: monthsIso,
        baseAmountIdr: (p['baseAmountIdr'] as num?)?.toInt() ?? 0,
        uniqueCodeIdr: (p['uniqueCodeIdr'] as num?)?.toInt() ?? 0,
        totalTransferIdr: (p['totalTransferIdr'] as num?)?.toInt() ?? 0,
        proofUrl: uploadedPath.isEmpty ? null : uploadedPath,
        proofSha256: p['proofSha256'] as String?,
        proofDhash: p['proofDhash'] as String?,
        bankReference: p['bankReference'] as String?,
        ocrAmountIdr: (p['ocrAmountIdr'] as num?)?.toInt(),
        ocrDateIso: p['ocrDateIso'] as String?,
        ocrStatusKeyword: p['ocrStatusKeyword'] as String?,
        proofCheckScore: (p['proofCheckScore'] as num?)?.toInt(),
        proofCheckVerdict: p['proofCheckVerdict'] as String?,
        proofCheckReasons: proofCheckReasons,
        clientRecordedAtUtc: WibDateTime.wibToUtc(item.clientCapturedAtWib),
      );
      if (rpcRes.isFailure) {
        return AppFailure<void>(rpcRes.errorOrNull!);
      }
      final extra = await _sendExtraReceipts(
        item: item,
        operationId: normalizedOpId,
        complexId: complexId,
        paymentId: rpcRes.valueOrNull!.paymentId,
        ownerUserId: submittedByUserId,
      );
      if (extra.isFailure) return extra;
      if (localBlobRef != null && localBlobRef.isNotEmpty) {
        await photoBlobStore.delete(localBlobRef);
      }
      return const AppSuccess<void>(null);
    }

    if (item.type == SyncOperationType.extraActivity) {
      final p = item.payload;
      var beforeUrl = (p['beforePhotoUrl'] as String?) ?? '';
      var afterUrl = (p['afterPhotoUrl'] as String?) ?? '';

      final beforeRef = p['beforePhotoBlobRef'] as String?;
      if (beforeRef != null && beforeRef.isNotEmpty) {
        final bytes = await photoBlobStore.readBytes(beforeRef);
        if (bytes != null && bytes.isNotEmpty) {
          final up = await storageService.uploadJpeg(
            bucket: StorageBuckets.patrolPhotos,
            complexId: complexId,
            objectName: 'activity/${normalizedOpId}_before.jpg',
            bytes: bytes,
            timestampUtc: WibDateTime.wibToUtc(item.clientCapturedAtWib),
          );
          if (up.isFailure) {
            return AppFailure<void>(up.errorOrNull!);
          }
          beforeUrl = up.valueOrNull!;
        } else if (beforeUrl.isEmpty) {
          return const AppFailure<void>(
            AppException(
              code: 'PHOTO_MISSING',
              message:
                  'Foto sebelum kegiatan offline tidak ditemukan di perangkat.',
            ),
          );
        }
      }

      final afterRef = p['afterPhotoBlobRef'] as String?;
      if (afterRef != null && afterRef.isNotEmpty) {
        final bytes = await photoBlobStore.readBytes(afterRef);
        if (bytes != null && bytes.isNotEmpty) {
          final up = await storageService.uploadJpeg(
            bucket: StorageBuckets.patrolPhotos,
            complexId: complexId,
            objectName: 'activity/${normalizedOpId}_after.jpg',
            bytes: bytes,
            timestampUtc: WibDateTime.wibToUtc(item.clientCapturedAtWib),
          );
          if (up.isFailure) {
            return AppFailure<void>(up.errorOrNull!);
          }
          afterUrl = up.valueOrNull!;
        } else if (afterUrl.isEmpty) {
          return const AppFailure<void>(
            AppException(
              code: 'PHOTO_MISSING',
              message:
                  'Foto sesudah kegiatan offline tidak ditemukan di perangkat.',
            ),
          );
        }
      }

      final rpcRes = await rpcGateway.submitExtraActivityIdempotent(
        clientOperationId: normalizedOpId,
        guardId: (p['guardId'] as String?) ?? '',
        activityType: (p['activityType'] as String?) ?? 'lainnya',
        notes: (p['notes'] as String?) ?? '',
        beforePhotoUrl: beforeUrl,
        afterPhotoUrl: afterUrl,
        clientCapturedAt: WibDateTime.wibToUtc(item.clientCapturedAtWib),
      );
      if (rpcRes.isFailure) {
        return AppFailure<void>(rpcRes.errorOrNull!);
      }
      if (beforeRef != null && beforeRef.isNotEmpty) {
        await photoBlobStore.delete(beforeRef);
      }
      if (afterRef != null && afterRef.isNotEmpty) {
        await photoBlobStore.delete(afterRef);
      }
      return const AppSuccess<void>(null);
    }

    if (item.type == SyncOperationType.complaintResolve) {
      final p = item.payload;
      var afterUrl = (p['afterPhotoUrl'] as String?) ?? '';
      final afterRef = p['afterPhotoBlobRef'] as String?;
      if (afterRef != null && afterRef.isNotEmpty) {
        final bytes = await photoBlobStore.readBytes(afterRef);
        if (bytes != null && bytes.isNotEmpty) {
          final up = await storageService.uploadJpeg(
            bucket: StorageBuckets.complaints,
            complexId: complexId,
            objectName: 'resolve/${normalizedOpId}_after.jpg',
            bytes: bytes,
            timestampUtc: WibDateTime.wibToUtc(item.clientCapturedAtWib),
          );
          if (up.isFailure) {
            return AppFailure<void>(up.errorOrNull!);
          }
          afterUrl = up.valueOrNull!;
        } else if (afterUrl.isEmpty) {
          return const AppFailure<void>(
            AppException(
              code: 'PHOTO_MISSING',
              message:
                  'Foto penyelesaian keluhan offline tidak ditemukan di perangkat.',
            ),
          );
        }
      }

      if (afterUrl.isEmpty) {
        return const AppFailure<void>(
          AppException(
            code: 'PHOTO_REQUIRED',
            message: 'Foto after wajib diunggah.',
          ),
        );
      }

      final rpcRes = await rpcGateway.resolveComplaint(
        complaintId: (p['complaintId'] as String?) ?? '',
        afterPhotoUrl: afterUrl,
        note: p['note'] as String?,
      );
      if (rpcRes.isFailure) {
        return AppFailure<void>(rpcRes.errorOrNull!);
      }
      if (afterRef != null && afterRef.isNotEmpty) {
        await photoBlobStore.delete(afterRef);
      }
      return const AppSuccess<void>(null);
    }

    if (item.type == SyncOperationType.guestVisit ||
        item.type == SyncOperationType.logbook) {
      final eventType = switch (item.type) {
        SyncOperationType.guestVisit => 'guest_visit',
        SyncOperationType.logbook => 'logbook',
        _ => 'event',
      };
      final res = await rpcGateway.submitOfflineGateEventIdempotent(
        clientOperationId: normalizedOpId,
        eventType: eventType,
        payload: item.payload,
        clientRecordedAtUtc: WibDateTime.wibToUtc(item.clientCapturedAtWib),
      );
      if (res.isFailure) {
        return AppFailure<void>(res.errorOrNull!);
      }
      return const AppSuccess<void>(null);
    }

    return const AppSuccess<void>(null);
  }

  /// Satpam tidak membaca tabel `house_watches` langsung (`0070`, F-10); daftar
  /// titipan hari ini datang dari `list_active_house_watches` tanpa kontak
  /// darurat. Baris tabel (penghuni/pengurus) menang kalau id-nya sama.
  @visibleForTesting
  static List<Map<String, dynamic>> mergeHouseWatchRows(
    List<Map<String, dynamic>> tableRows,
    List<Map<String, dynamic>> activeRows,
  ) {
    if (activeRows.isEmpty) return tableRows;
    final seen = <String>{
      for (final r in tableRows)
        if (r['id'] is String) r['id'] as String,
    };
    return <Map<String, dynamic>>[
      ...tableRows,
      for (final r in activeRows)
        if (r['id'] is String && !seen.contains(r['id'])) r,
    ];
  }

  /// Errors an optional snapshot RPC may answer with without failing the
  /// whole snapshot: a missing function on an older server, or a refusal for
  /// this account (FORBIDDEN/UNAUTHORIZED). Network, timeout and server errors
  /// are not optional: treating them as "empty" would wipe the cached list.
  @visibleForTesting
  static bool isOptionalRpcError(Object err) {
    if (_isSchemaOrPermissionOptionalError(err)) return true;
    if (err is PostgrestException) {
      final text = '${err.message} ${err.hint ?? ''}'.toUpperCase();
      return RegExp(
        r'(?<![A-Z_])(FORBIDDEN|UNAUTHORIZED)(?![A-Z_])',
      ).hasMatch(text);
    }
    return false;
  }

  /// SQLSTATE classes that mean the server is busy or the connection broke
  /// (08 connection, 40 rollback/deadlock, 53 resources, 57 cancel/timeout).
  /// These are worth a retry, so they are never treated as "empty".
  static const Set<String> _transientSqlStateClasses = <String>{
    '08',
    '40',
    '53',
    '57',
  };

  /// Errors a best-effort snapshot RPC may answer with without failing the
  /// whole load: everything [isOptionalRpcError] allows, plus any other
  /// error the database itself raised (a 5-character SQLSTATE such as P0001
  /// or 55000). A bug in one of these helper functions must not keep the
  /// whole app on "Data belum bisa dimuat". Network errors, HTTP status
  /// errors and the transient SQLSTATE classes still fail the load, so the
  /// offline cache is kept instead of being replaced with empty lists.
  @visibleForTesting
  static bool isBestEffortRpcError(Object err) {
    if (isOptionalRpcError(err)) return true;
    if (err is! PostgrestException) return false;
    final code = err.code ?? '';
    if (!RegExp(r'^[0-9A-Z]{5}$').hasMatch(code)) return false;
    return !_transientSqlStateClasses.contains(code.substring(0, 2));
  }

  /// Like [_rpcListOptional], for RPCs whose data is only a helper for the
  /// screens (committee list, invites, house watch list): a server error
  /// yields an empty list instead of blocking the whole app.
  Future<List<Map<String, dynamic>>> _rpcListBestEffort(String fn) async {
    try {
      return await _rpcListOptional(fn);
    } catch (err) {
      if (!isBestEffortRpcError(err)) rethrow;
      _logBestEffortFailure(fn, err);
      return const <Map<String, dynamic>>[];
    }
  }

  /// Uploads the receipts after the first one and links them to the payment.
  /// Safe to repeat: file names are fixed per operation and the server keeps
  /// the first list it received.
  Future<AppResult<void>> _sendExtraReceipts({
    required OfflineSyncItem item,
    required String operationId,
    required String complexId,
    required String paymentId,
    required String? ownerUserId,
  }) async {
    final refs = OfflineSyncQueue.extraBlobRefsOf(item);
    if (refs.isEmpty) return const AppSuccess<void>(null);
    final rawHashes = item.payload['extraProofSha256'];
    final hashes = rawHashes is List ? rawHashes : const <dynamic>[];
    final proofs = <({String path, String? sha256})>[];
    for (var i = 0; i < refs.length; i++) {
      final bytes = await photoBlobStore.readBytes(refs[i]);
      if (bytes == null || bytes.isEmpty) continue;
      final up = await storageService.uploadJpeg(
        bucket: StorageBuckets.paymentProofs,
        complexId: complexId,
        ownerUserId: ownerUserId,
        objectName: '${operationId}_${i + 2}.jpg',
        bytes: bytes,
        timestampUtc: WibDateTime.wibToUtc(item.clientCapturedAtWib),
      );
      if (up.isFailure) return AppFailure<void>(up.errorOrNull!);
      proofs.add((
        path: up.valueOrNull!,
        sha256: i < hashes.length ? hashes[i] as String? : null,
      ));
    }
    if (proofs.isNotEmpty) {
      final res = await rpcGateway.attachPaymentProofs(
        paymentId: paymentId,
        proofs: proofs,
      );
      // Server lama belum mengenal struk tambahan: kiriman utamanya sudah
      // masuk, jadi jangan ditahan di antrean.
      if (res.isFailure && res.errorOrNull!.code != 'SERVER_NOT_UPDATED') {
        return res;
      }
    }
    for (final ref in refs) {
      await photoBlobStore.delete(ref);
    }
    return const AppSuccess<void>(null);
  }

  /// Guards cannot read `ratings` directly; the server gives them their own
  /// ratings without the names of the residents.
  Future<List<Map<String, dynamic>>> _ratingsOrOwn(
    List<Map<String, dynamic>> rows,
  ) async => rows.isNotEmpty
      ? rows
      : await _rpcListBestEffort('list_my_guard_ratings');

  /// Like [_rpcMapOptional], for readiness and onboarding state.
  Future<Map<String, dynamic>> _rpcMapBestEffort(String fn) async {
    try {
      return await _rpcMapOptional(fn);
    } catch (err) {
      if (!isBestEffortRpcError(err)) rethrow;
      _logBestEffortFailure(fn, err);
      return const <String, dynamic>{};
    }
  }

  void _logBestEffortFailure(String fn, Object err) {
    if (kDebugMode) {
      debugPrint('SupabaseDataGateway: $fn gagal, dianggap kosong: $err');
    }
  }

  /// Calls a list-returning RPC; a missing function (older server) or a
  /// FORBIDDEN answer yields an empty list instead of failing the snapshot.
  Future<List<Map<String, dynamic>>> _rpcListOptional(String fn) async {
    try {
      final raw = await _client.rpc<dynamic>(fn);
      if (raw is! List) return const <Map<String, dynamic>>[];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (err) {
      if (isOptionalRpcError(err)) return const <Map<String, dynamic>>[];
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _rpcMapOptional(String fn) async {
    try {
      final raw = await _client.rpc<dynamic>(fn);
      if (raw is Map) return Map<String, dynamic>.from(raw);
    } catch (err) {
      // Older server or not allowed for this user: treated as empty.
      if (!isOptionalRpcError(err)) rethrow;
    }
    return const <String, dynamic>{};
  }

  /// AB-12: phone and email are no longer readable from the `users` table.
  /// The server returns only the contacts this account may see; everyone
  /// else keeps an empty phone, so no call button is shown for them.
  Future<List<Map<String, dynamic>>> _withContacts(
    List<Map<String, dynamic>> rows,
    String complexId,
  ) async {
    List<Map<String, dynamic>> contacts;
    try {
      final raw = await _client.rpc<dynamic>('list_contacts');
      contacts = raw is List
          ? raw
                .whereType<Map<dynamic, dynamic>>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : const <Map<String, dynamic>>[];
    } catch (err) {
      if (isOptionalRpcError(err)) {
        // Server without list_contacts yet: read the columns directly.
        try {
          final raw = await _client
              .from('users')
              .select('id,phone,email')
              .eq('complex_id', complexId);
          contacts = raw
              .map(
                (e) => <String, dynamic>{
                  'user_id': e['id'],
                  'phone': e['phone'],
                  'email': e['email'],
                },
              )
              .toList();
        } catch (fallbackErr) {
          if (!isBestEffortRpcError(fallbackErr)) rethrow;
          _logBestEffortFailure('users_contacts_fallback', fallbackErr);
          contacts = const <Map<String, dynamic>>[];
        }
      } else if (isBestEffortRpcError(err)) {
        _logBestEffortFailure('list_contacts', err);
        contacts = const <Map<String, dynamic>>[];
      } else {
        rethrow;
      }
    }
    return mergeUserContacts(rows, contacts);
  }

  /// Puts `phone` and `email` from [contacts] (rows of `list_contacts`) onto
  /// the matching [users] rows; users without a contact get empty values.
  @visibleForTesting
  static List<Map<String, dynamic>> mergeUserContacts(
    List<Map<String, dynamic>> users,
    List<Map<String, dynamic>> contacts,
  ) {
    final byId = <String, Map<String, dynamic>>{
      for (final c in contacts)
        if (c['user_id'] is String) c['user_id'] as String: c,
    };
    return <Map<String, dynamic>>[
      for (final u in users)
        <String, dynamic>{
          ...u,
          'phone': byId[u['id']]?['phone'] ?? '',
          'email': byId[u['id']]?['email'],
        },
    ];
  }

  /// The 30 newest announcements, each with the houses that have read it.
  Future<List<Map<String, dynamic>>> _announcementsWithReads({
    required String complexId,
  }) async {
    final results = await Future.wait(<Future<List<Map<String, dynamic>>>>[
      _selectListOptional(
        'announcements',
        complexId: complexId,
        orderBy: 'published_at',
        ascending: false,
        limit: 30,
      ),
      _rpcListBestEffort('list_announcement_reads'),
    ]);
    return mergeAnnouncementReads(results[0], results[1]);
  }

  /// Puts `read_house_ids` from [reads] (rows of `list_announcement_reads`)
  /// onto the matching [announcements] rows.
  @visibleForTesting
  static List<Map<String, dynamic>> mergeAnnouncementReads(
    List<Map<String, dynamic>> announcements,
    List<Map<String, dynamic>> reads,
  ) {
    final byId = <Object?, Object?>{
      for (final r in reads) r['announcement_id']: r['house_ids'],
    };
    return <Map<String, dynamic>>[
      for (final a in announcements)
        <String, dynamic>{...a, 'read_house_ids': byId[a['id']]},
    ];
  }

  Future<List<Map<String, dynamic>>> _selectListOptional(
    String table, {
    required String complexId,
    String? orderBy,
    bool ascending = true,
    int? limit,
  }) async {
    try {
      final rows = await _selectList(
        table,
        complexId: complexId,
        orderBy: orderBy,
        ascending: ascending,
        limit: limit,
      );
      if (table == 'users') return await _withContacts(rows, complexId);
      return rows;
    } catch (err) {
      if (_isSchemaOrPermissionOptionalError(err)) {
        return const <Map<String, dynamic>>[];
      }
      rethrow;
    }
  }

  /// Rows per request when paging a whole table; matches Supabase's default
  /// `max_rows` so every page is full until the last one.
  @visibleForTesting
  static const int fullTablePageSize = 1000;

  /// Upper bound for a paged table read, so a huge complex cannot stall the
  /// app (about 100 houses x 2 komponen x 24 bulan fits).
  @visibleForTesting
  static const int fullTableMaxRows = 8000;

  /// Statuses of bills a resident still owes or that wait for checking.
  /// These are always loaded in full, so old arrears never drop out of the
  /// app when a complex has many paid bills.
  @visibleForTesting
  static const List<String> openBillStatuses = <String>[
    'unpaid',
    'pending_verification',
  ];

  Future<List<Map<String, dynamic>>> _selectAllBillsOptional({
    required String complexId,
  }) async {
    try {
      final open = await _pageBills(
        complexId: complexId,
        openOnly: true,
        maxRows: fullTableMaxRows * 4,
      );
      final closed = await _pageBills(
        complexId: complexId,
        openOnly: false,
        maxRows: fullTableMaxRows,
      );
      return mergeBillPages(open, closed);
    } catch (err) {
      if (_isSchemaOrPermissionOptionalError(err)) {
        return const <Map<String, dynamic>>[];
      }
      rethrow;
    }
  }

  /// Transaksi kas: minimal 13 bulan terakhir selalu utuh, supaya angka
  /// laporan bulanan dan tahunan tidak terpotong pada komplek yang ramai.
  Future<List<Map<String, dynamic>>> _selectTransactionsOptional({
    required String complexId,
  }) async {
    try {
      final all = <Map<String, dynamic>>[];
      final cutoff = transactionHistoryCutoff(ServerClock.nowUtc());
      var from = 0;
      while (all.length < fullTableMaxRows) {
        final rows = await _client
            .from('transactions')
            .select(restrictedSelectColumns['transactions'] ?? '*')
            .eq('complex_id', complexId)
            .order('tx_date', ascending: false)
            .order('id')
            .range(from, from + fullTablePageSize - 1);
        all.addAll(rows.map((e) => Map<String, dynamic>.from(e)));
        if (rows.length < fullTablePageSize) break;
        if ('${rows.last['tx_date'] ?? ''}'.compareTo(cutoff) < 0) break;
        from += fullTablePageSize;
      }
      return all;
    } catch (err) {
      if (_isSchemaOrPermissionOptionalError(err)) {
        return const <Map<String, dynamic>>[];
      }
      rethrow;
    }
  }

  /// Tanggal awal (ISO) riwayat transaksi yang wajib dimuat: awal bulan yang
  /// sama tahun lalu.
  @visibleForTesting
  static String transactionHistoryCutoff(DateTime now) {
    final wib = now.toUtc().add(const Duration(hours: 7));
    return '${(wib.year - 1).toString().padLeft(4, '0')}-'
        '${wib.month.toString().padLeft(2, '0')}-01';
  }

  /// Titipan rumah yang masih bersisa. RLS membatasi warga ke rumahnya.
  Future<List<Map<String, dynamic>>> _houseCreditsOptional({
    required String complexId,
  }) async {
    try {
      final rows = await _client
          .from('house_credits')
          .select('house_id,remaining_idr')
          .eq('complex_id', complexId)
          .gt('remaining_idr', 0)
          .limit(fullTablePageSize);
      return rows.map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (err) {
      if (_isSchemaOrPermissionOptionalError(err)) {
        return const <Map<String, dynamic>>[];
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> _pageBills({
    required String complexId,
    required bool openOnly,
    required int maxRows,
  }) async {
    final all = <Map<String, dynamic>>[];
    var from = 0;
    while (all.length < maxRows) {
      final base = _client.from('bills').select().eq('complex_id', complexId);
      final filtered = openOnly
          ? base.inFilter('status', openBillStatuses)
          : base.not('status', 'in', '(${openBillStatuses.join(',')})');
      final rows = await filtered
          .order('billing_month', ascending: false)
          .order('id')
          .range(from, from + fullTablePageSize - 1);
      all.addAll(rows.map((e) => Map<String, dynamic>.from(e)));
      if (rows.length < fullTablePageSize) break;
      from += fullTablePageSize;
    }
    return all;
  }

  /// Open bills first, then paid ones, without duplicates (a bill can move
  /// between the two reads), newest month first like before.
  @visibleForTesting
  static List<Map<String, dynamic>> mergeBillPages(
    List<Map<String, dynamic>> open,
    List<Map<String, dynamic>> closed,
  ) {
    final seen = <Object?>{};
    final merged = <Map<String, dynamic>>[];
    for (final row in <Map<String, dynamic>>[...open, ...closed]) {
      if (seen.add(row['id'])) merged.add(row);
    }
    merged.sort((a, b) {
      final byMonth = '${b['billing_month'] ?? ''}'.compareTo(
        '${a['billing_month'] ?? ''}',
      );
      if (byMonth != 0) return byMonth;
      return '${a['id'] ?? ''}'.compareTo('${b['id'] ?? ''}');
    });
    return merged;
  }

  Future<List<Map<String, dynamic>>> _selectList(
    String table, {
    required String complexId,
    String? orderBy,
    bool ascending = true,
    int? limit,
  }) async {
    PostgrestTransformBuilder<PostgrestList> query = _client
        .from(table)
        .select(restrictedSelectColumns[table] ?? '*')
        .eq('complex_id', complexId);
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
          .select(restrictedSelectColumns[table] ?? '*')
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

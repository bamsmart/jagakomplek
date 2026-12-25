import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/widgets.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/server_clock.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/biometric_unlock_service.dart';
import 'package:jaga_komplek/data/services/connectivity_monitor.dart';
import 'package:jaga_komplek/data/services/firebase_supabase_bootstrap.dart';
import 'package:jaga_komplek/data/services/local_snapshot_cache.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The complex and cloud auth session this phone is working with. Creating or
/// switching a complex swaps the repository and rebuilds the router cleanly,
/// while Realtime updates apply in-place so active navigation & open forms
/// are never reset (`F2.4`, `F4.3`–`F4.9`, `P0.10`).
class AppSession extends ChangeNotifier {
  AppSession(
    this._repository, {
    BackendEnvironment? environment,
    this.cloudAuth,
    SupabaseRpcGateway? rpcGatewayOverride,
    Future<AppResult<RemoteComplexSnapshot>> Function(String complexId)?
    fetchSnapshotOverride,
    Future<AppResult<RemoteComplexSlice>> Function(
      String complexId,
      SnapshotSlice slice,
    )?
    fetchSliceOverride,
    Stream<ComplexLiveEvent> Function(String complexId)?
    subscribeLiveEventsOverride,
    Future<AppResult<void>> Function(String complexId, OfflineSyncItem item)?
    flushOfflineItemOverride,
    OfflinePhotoBlobStore? photoBlobStoreOverride,
    ConnectivityMonitor? connectivityMonitor,
    LocalSnapshotCache? snapshotCache,
    this.realtimeDebounceDuration = const Duration(milliseconds: 600),
    this.realtimeJitterMax = const Duration(seconds: 2),
    Random? jitterRandom,
  }) : environment = environment ?? BackendEnvironment.fromDartDefines(),
       _rpcGatewayOverride = rpcGatewayOverride,
       _fetchSnapshotOverride = fetchSnapshotOverride,
       _fetchSliceOverride = fetchSliceOverride,
       _subscribeLiveEventsOverride = subscribeLiveEventsOverride,
       _flushOfflineItemOverride = flushOfflineItemOverride,
       _photoBlobStoreOverride = photoBlobStoreOverride,
       _connectivityMonitor = connectivityMonitor,
       _snapshotCache = snapshotCache ?? const LocalSnapshotCache(),
       _jitterRandom = jitterRandom ?? Random() {
    if (cloudAuth != null && !_repository.isDemoMode) {
      _authSubscription = cloudAuth!.authStateChanges.listen(
        _onFirebaseAuthChanged,
      );
      if (cloudAuth!.currentFirebaseUser == null) {
        unawaited(_noticeIfSessionEndedWhileAway());
      }
    }
    if (!_repository.isDemoMode && isCloudBackendWired) {
      _wireCloudHooksForRepository(_repository);
      if (cloudAuth != null || _connectivityMonitor != null) {
        _startConnectivityTracking();
      }
    }
  }

  static const String _pendingInvitePrefKey = 'jk_pending_invite_code_v1';

  /// Set while someone is signed in on this phone and removed only when they
  /// press "Keluar". Finding it with no signed-in user means the session ended
  /// by itself (expired or revoked), which the person should be told about.
  static const String _signedInPrefKey = 'jk_signed_in_v1';

  static const String sessionExpiredMessage =
      'Sesi masuk Anda sudah berakhir. Silakan masuk lagi dengan akun yang sama.';

  bool _hadFirebaseUser = false;
  bool _signingOutOnPurpose = false;
  int _sessionEpoch = 0;

  Future<void> _rememberSignedIn(bool signedIn) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (signedIn) {
        await prefs.setBool(_signedInPrefKey, true);
      } else {
        await prefs.remove(_signedInPrefKey);
      }
    } catch (_) {
      // Ignore storage failures: the notice is a courtesy.
    }
  }

  Future<void> _noticeIfSessionEndedWhileAway() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_signedInPrefKey) != true) return;
      await prefs.remove(_signedInPrefKey);
    } catch (_) {
      return;
    }
    if (_disposed || cloudAuth?.currentFirebaseUser != null) return;
    _showSessionExpired();
  }

  void _showSessionExpired() {
    _pendingCloudError = const AppException(
      code: 'SESSION_EXPIRED',
      message: sessionExpiredMessage,
    );
    notifyListeners();
  }

  KomplekRepository _repository;
  AppRoute _initialRoute = AppRoute.wargaHome;
  final BackendEnvironment environment;
  final FirebaseSupabaseSessionService? cloudAuth;
  final SupabaseRpcGateway? _rpcGatewayOverride;
  final Future<AppResult<RemoteComplexSnapshot>> Function(String complexId)?
  _fetchSnapshotOverride;
  final Future<AppResult<RemoteComplexSlice>> Function(
    String complexId,
    SnapshotSlice slice,
  )?
  _fetchSliceOverride;
  final Stream<ComplexLiveEvent> Function(String complexId)?
  _subscribeLiveEventsOverride;
  final Future<AppResult<void>> Function(
    String complexId,
    OfflineSyncItem item,
  )?
  _flushOfflineItemOverride;
  final OfflinePhotoBlobStore? _photoBlobStoreOverride;
  final LocalSnapshotCache _snapshotCache;
  final Duration realtimeDebounceDuration;
  final Duration realtimeJitterMax;
  final Random _jitterRandom;

  ConnectivityMonitor? _connectivityMonitor;
  bool _ownsConnectivityMonitor = false;
  StreamSubscription<bool>? _connectivitySubscription;
  StreamSubscription<fb_auth.User?>? _authSubscription;
  StreamSubscription<ComplexLiveEvent>? _liveEventsSubscription;
  Timer? _realtimeDebounceTimer;
  Timer? _offlineRetryTimer;
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  List<RemoteComplexMembership> _cloudMemberships =
      const <RemoteComplexMembership>[];
  String? _activeCloudComplexId;
  bool _restoringCloudSession = false;
  bool _hydratingSnapshot = false;
  Future<AppResult<KomplekRepository>>? _hydrateInFlight;

  /// A change arrived (or a screen was opened) while a load was running:
  /// load once more when it finishes, so the newest data is never skipped.
  bool _refreshQueued = false;
  final Set<SnapshotSlice> _pendingRealtimeSlices = <SnapshotSlice>{};
  bool _needsFullRefresh = false;

  /// When the last full load from the server finished.
  DateTime? _lastHydratedAtUtc;
  DateTime? _lastServerSyncUtc;
  bool _isUsingCachedOfflineSnapshot = false;
  DateTime? _cachedSnapshotSavedAtUtc;
  String? _posRevokedReason;
  AppException? _pendingCloudError;

  String? _pendingInviteCode;

  /// Increments whenever a new non-empty `/gabung/KODE` link arrives while an
  /// invite screen may already be mounted.
  final ValueNotifier<int> pendingInviteSignal = ValueNotifier<int>(0);

  /// Code from a `/gabung/KODE` link opened before the join screen showed.
  /// Persisted to device storage so Safari iOS `signInWithRedirect` reloads
  /// never drop an active invite code.
  String? get pendingInviteCode => _pendingInviteCode;
  set pendingInviteCode(String? value) {
    final cleaned = value?.trim();
    final next = (cleaned == null || cleaned.isEmpty) ? null : cleaned;
    final isNewCode = next != null && next != _pendingInviteCode;
    _pendingInviteCode = next;
    unawaited(_persistPendingInviteCode(_pendingInviteCode));
    if (isNewCode && !_disposed) {
      pendingInviteSignal.value++;
    }
  }

  /// Resident complex code passed from `JoinWithCodeView` to `RegisterHouseView`.
  String? activeJoinCode;

  /// Name of the complex behind [activeJoinCode], shown on the house form.
  String? activeJoinComplexName;

  /// Friendly message for the next screen. Opening a complex rebuilds the whole
  /// app, so a snack bar shown just before it would never be seen.
  String? _pendingNotice;

  String? consumePendingNotice() {
    final notice = _pendingNotice;
    _pendingNotice = null;
    return notice;
  }

  static const String registrationApprovedNotice =
      'Pendaftaran rumah Anda sudah diterima pengurus. Selamat datang!';

  static String alreadyMemberNotice(String complexName) =>
      'Anda sudah terdaftar di ${complexName.trim().isEmpty ? 'komplek ini' : complexName.trim()}.';

  /// The signed-in person is an accepted member of the complex on screen.
  bool get isAcceptedMember {
    if (!isSignedIn || !hasActiveCloudComplex) return false;
    final user = _repository.currentUser;
    return user.hasCommitteeRole ||
        (user.isApproved && user.houseIds.isNotEmpty);
  }

  static String otherRegistrationWaitingNotice(String complexName) =>
      'Pendaftaran Anda di ${complexName.trim().isEmpty ? 'komplek itu' : complexName.trim()} '
      'menunggu persetujuan pengurus. Kami kabari begitu diputuskan.';

  /// [code] is the resident link of the complex this person already lives in.
  bool isOwnComplexCode(String code) =>
      isAcceptedMember &&
      _repository.joinCode.trim().isNotEmpty &&
      _repository.joinCode.trim().toUpperCase() == code.trim().toUpperCase();

  Future<AppResult<KomplekRepository>>? _enterInFlight;

  /// Loads the complex of a registration that was just accepted and opens its
  /// home. The waiting screen, a push and an app resume can all notice the
  /// acceptance at once; they share one run.
  Future<AppResult<KomplekRepository>> enterApprovedComplex({
    String notice = registrationApprovedNotice,
  }) {
    final running = _enterInFlight;
    if (running != null) return running;
    final run = _enterApprovedComplexOnce(
      notice,
    ).whenComplete(() => _enterInFlight = null);
    _enterInFlight = run;
    return run;
  }

  Future<AppResult<KomplekRepository>> _enterApprovedComplexOnce(
    String notice,
  ) async {
    // A saved invite link would otherwise reopen the invite screen.
    final savedCode = _pendingInviteCode;
    pendingInviteCode = null;
    inviteAcceptedBeforeSignIn = false;
    _pendingNotice = notice;
    final res = await hydrateActiveCloudComplex();
    if (res.isFailure || !hasActiveCloudComplex) {
      _pendingNotice = null;
      pendingInviteCode ??= savedCode;
    }
    return res;
  }

  /// Asks the server whether this account has been accepted (in [complexId],
  /// when given) and opens the complex if so. Returns false, without touching
  /// the screen, when it has not.
  Future<bool> openIfAccepted({
    String? complexId,
    String notice = registrationApprovedNotice,
  }) async {
    if (_repository.isDemoMode || !isSignedIn) return false;
    final members = await refreshCloudMemberships();
    if (_disposed || members.isFailure) return false;
    final target = (members.valueOrNull ?? const <RemoteComplexMembership>[])
        .where((m) => complexId == null || m.complexId == complexId)
        .firstOrNull;
    if (target == null) return false;
    // Another caller may have opened it while this one was asking.
    if (hasActiveCloudComplex &&
        (complexId == null || _repository.config.complexId == complexId)) {
      return true;
    }
    if (complexId != null && _activeCloudComplexId != complexId) {
      final rpc = effectiveRpcGateway;
      if (rpc == null) return false;
      final switched = await rpc.switchActiveComplex(complexId);
      if (_disposed || switched.isFailure) return false;
      await refreshCloudMemberships();
    }
    final res = await enterApprovedComplex(notice: notice);
    return res.isSuccess && hasActiveCloudComplex;
  }

  /// A push arrived while the app is open: an accepted resident goes to the
  /// home screen from wherever they are (form, start page, old invite link).
  Future<void> onPushMessage(Map<String, dynamic> data) async {
    final type = (data['type'] as String? ?? '').trim().toLowerCase();
    if (type == 'house_member_removed' && hasActiveCloudComplex) {
      // Another house, another complex, or the reason: the server knows which.
      await hydrateActiveCloudComplex();
      return;
    }
    if (type != 'registration_approved' || hasActiveCloudComplex) return;
    await openIfAccepted();
  }

  /// The app came back to the front: catches an acceptance whose push was
  /// missed or swiped away.
  Future<void> checkAcceptanceOnResume() async {
    if (hasActiveCloudComplex ||
        _restoringCloudSession ||
        pendingOrRejectedRegistration?.status !=
            RemoteRegistrationStatus.pending) {
      return;
    }
    await openIfAccepted();
  }

  /// A notification was tapped while no complex is open yet. Opens the complex
  /// when the account has been accepted; otherwise returns where to go.
  Future<AppRoute?> resolvePushWithoutComplex(AppRoute route) async {
    final wantsHome =
        route == AppRoute.wargaHome || route == AppRoute.wargaMenunggu;
    if (!wantsHome) postLoginIntent = route;
    if (await openIfAccepted()) return null;
    if (!wantsHome) postLoginIntent = null;
    return currentHomeRoute;
  }

  /// Tahap 5.4: the rejected registration being corrected ("Ajukan ulang"),
  /// so the house form opens prefilled and resubmits in the same complex.
  RemoteMyRegistration? rejectedRegistration;

  /// KA-01: latest pending or rejected registration hydrated from
  /// `get_my_session_profile` when the user has no approved complex yet.
  RemoteMyRegistration? pendingOrRejectedRegistration;

  /// Code from an opened `/pos/KODE` link (QR on the committee phone, scanned
  /// with the post phone's camera). Prefills the pairing card (Tahap 3.1).
  String? pendingPosPairCode;

  bool _posPairingInProgress = false;

  /// True while the post phone signs in anonymously and pairs. The anonymous
  /// sign-in fires an auth change; restoring then would find no complex yet
  /// and send the phone to the login screen mid-pairing.
  bool get isPosPairingInProgress => _posPairingInProgress;

  void beginPosPairing() {
    _posPairingInProgress = true;
  }

  /// Ends pairing. On success the complex (guards, schedule, checkpoints) is
  /// loaded right away, so the post phone lists its guards in one go.
  Future<void> endPosPairing({required bool paired}) async {
    _posPairingInProgress = false;
    if (!paired) return;
    pendingPosPairCode = null;
    await restoreCloudSession();
  }

  /// Screen the person asked for before signing in with Google (Buat komplek,
  /// Gabung, Daftar rumah). Consumed once, after the session is restored.
  AppRoute? postLoginIntent;

  /// The person tapped "Terima undangan" on the sign-in screen, so the invite
  /// screen skips asking again for a resident invite.
  bool inviteAcceptedBeforeSignIn = false;

  AppRoute? _consumePostLoginIntent() {
    final intent = postLoginIntent;
    postLoginIntent = null;
    return intent;
  }

  /// True when a real Google account (not the anonymous post-phone identity)
  /// is signed in. Demo builds without cloud auth count as signed in.
  bool get isSignedIn {
    final auth = cloudAuth;
    if (auth == null) return true;
    final user = auth.currentFirebaseUser;
    return user != null && !user.isAnonymous;
  }

  Future<AppResult<List<RemoteComplexMembership>>>? _restoreInFlight;
  AppException? _restoreError;

  /// Last failure of [restoreCloudSession], shown with a retry on the loading
  /// screen. Cleared when a new restore starts.
  AppException? get restoreError => _restoreError;

  KomplekRepository get repository => _repository;
  AppRoute get initialRoute => _initialRoute;
  bool get isCloudAuthAvailable => cloudAuth != null;
  bool get isCloudBackendWired =>
      cloudAuth != null || _rpcGatewayOverride != null;
  bool get isRestoringCloudSession => _restoringCloudSession;
  bool get isHydratingSnapshot => _hydratingSnapshot;
  bool get isUsingCachedOfflineSnapshot => _isUsingCachedOfflineSnapshot;

  /// True when this session has an active, real cloud complex hydrated
  /// (not demo mode and not the awaiting-auth placeholder complex).
  bool get hasActiveCloudComplex {
    if (_repository.isDemoMode) return false;
    final id = _repository.config.complexId.trim();
    return id.isNotEmpty && id != '00000000-0000-0000-0000-000000000000';
  }

  /// Default Home screen for the current session state (matching
  /// [_homeRouteForProfile] for already-hydrated sessions).
  AppRoute get currentHomeRoute {
    if (_repository.isGuardPostDevice) {
      return _repository.currentGuard != null
          ? AppRoute.satpamHome
          : AppRoute.satpamMasukShift;
    }
    if (!isSignedIn) return AppRoute.login;
    if (!hasActiveCloudComplex) {
      return pendingOrRejectedRegistration != null
          ? AppRoute.wargaMenunggu
          : AppRoute.startChoice;
    }
    final user = _repository.currentUser;
    if (user.primaryRole == AppRole.satpam) {
      return AppRoute.satpamHome;
    }
    if (!user.isApproved && !user.hasCommitteeRole) {
      return AppRoute.wargaMenunggu;
    }
    if (user.hasCommitteeRole && user.houseIds.isEmpty) {
      return AppRoute.pengurusDashboard;
    }
    return AppRoute.wargaHome;
  }

  DateTime? get cachedSnapshotSavedAtUtc => _cachedSnapshotSavedAtUtc;
  String? get posRevokedReason => _posRevokedReason;
  AppException? get pendingCloudError => _pendingCloudError;

  AppException? consumePendingCloudError() {
    final err = _pendingCloudError;
    _pendingCloudError = null;
    return err;
  }

  void clearPosRevokedNotice() {
    if (_posRevokedReason == null) return;
    _posRevokedReason = null;
    notifyListeners();
  }

  /// Handles `POS_REVOKED` returned by any Supabase RPC when a committee member
  /// revokes a paired guard post phone. Clears local shift/cached state and
  /// returns cleanly to the Login / Pairing screen with a clear notice.
  Future<void> handlePosDeviceRevoked([String? reason]) async {
    final message = (reason != null && reason.trim().isNotEmpty)
        ? reason.trim()
        : 'Akses HP Pos ini sudah berakhir (dicabut pengurus atau 3 hari tidak dipakai). Minta QR baru dari pengurus.';
    _posRevokedReason = message;
    _pendingCloudError = AppException(code: 'POS_REVOKED', message: message);
    // Items from a revoked POS phone can never be accepted again.
    await signOutCloud(preserveNotices: true, keepUnsentOfflineData: false);
  }

  void _handleCloudWriteFailure(AppException error) {
    if (error.code == 'POS_REVOKED') {
      unawaited(handlePosDeviceRevoked(error.message));
      return;
    }
    if (OfflineSyncQueue.isNetworkErrorCode(error.code)) {
      _connectivityMonitor?.reportNetworkFailure();
    } else if (!_repository.isDemoMode) {
      // The optimistic change on this phone may not have been rolled back
      // (server data arrived in between): reload what the server really has.
      _needsFullRefresh = true;
      _scheduleRealtimeRefresh();
    }
    _pendingCloudError = error;
    notifyListeners();
  }

  List<RemoteComplexMembership> get cloudMemberships =>
      List<RemoteComplexMembership>.unmodifiable(_cloudMemberships);
  String? get activeCloudComplexId => _activeCloudComplexId;

  SupabaseRpcGateway? get effectiveRpcGateway =>
      _rpcGatewayOverride ?? cloudAuth?.rpcGateway;

  RemoteComplexMembership? get activeCloudMembership {
    if (_cloudMemberships.isEmpty) return null;
    for (final membership in _cloudMemberships) {
      if (membership.complexId == _activeCloudComplexId ||
          membership.isActiveChoice) {
        return membership;
      }
    }
    return _cloudMemberships.first;
  }

  /// Restores any `/gabung/KODE` invite persisted before a Web/PWA OAuth redirect.
  Future<void> restorePersistedInviteCode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_pendingInvitePrefKey)?.trim();
      if (saved != null && saved.isNotEmpty && _pendingInviteCode == null) {
        _pendingInviteCode = saved;
      }
    } catch (_) {
      // Ignore storage read failures.
    }
  }

  Future<void> _persistPendingInviteCode(String? code) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (code == null || code.isEmpty) {
        await prefs.remove(_pendingInvitePrefKey);
      } else {
        await prefs.setString(_pendingInvitePrefKey, code);
      }
    } catch (_) {
      // Ignore storage write failures.
    }
  }

  void _startConnectivityTracking() {
    if (_connectivitySubscription != null) return;
    if (_connectivityMonitor == null) {
      final host = Uri.tryParse(environment.supabaseUrl)?.host ?? 'dns.google';
      _connectivityMonitor = ConnectivityMonitor(
        probeHost: host.isEmpty ? 'dns.google' : host,
      );
      _ownsConnectivityMonitor = true;
    }
    _connectivitySubscription = _connectivityMonitor!.onStatusChanged.listen(
      _onConnectivityChanged,
    );
    _connectivityMonitor!.start();
  }

  void _onConnectivityChanged(bool isOnline) {
    _repository.syncQueue.setOnline(isOnline);
    if (!isOnline) {
      _offlineRetryTimer?.cancel();
      _offlineRetryTimer = null;
      return;
    }
    // Connectivity just returned: flush offline queue with backoff support,
    // and refresh cached snapshot if we booted while offline.
    if (_repository.syncQueue.pendingCount > 0) {
      unawaited(flushOfflineQueueWithBackoff());
    }
    if (_isUsingCachedOfflineSnapshot ||
        _repository.config.complexId ==
            '00000000-0000-0000-0000-000000000000') {
      unawaited(hydrateActiveCloudComplex(inPlaceIfSameComplex: true));
    } else if (_lastServerSyncUtc != null &&
        (_fetchSliceOverride != null || cloudAuth != null)) {
      unawaited(syncDeltaSinceLastSync());
    }
  }

  /// Flushes queued offline photos/payments and schedules exponential backoff
  /// retries (`OfflineSyncQueue.nextBackoffDelay`) if transient errors remain.
  Future<AppResult<int>> flushOfflineQueueWithBackoff({
    bool forceOnline = false,
  }) async {
    _offlineRetryTimer?.cancel();
    _offlineRetryTimer = null;
    if (!forceOnline && !_repository.syncQueue.isOnline) {
      return const AppFailure<int>(
        AppException(
          code: 'OFFLINE',
          message:
              'Tidak ada sinyal. Data tersimpan dan akan terkirim otomatis.',
        ),
      );
    }
    final res = await _repository.flushOfflineSync(forceOnline: forceOnline);
    if (res.isFailure) {
      final err = res.errorOrNull!;
      if (err.code == 'POS_REVOKED') {
        unawaited(handlePosDeviceRevoked(err.message));
      } else if (OfflineSyncQueue.isNetworkErrorCode(err.code)) {
        _connectivityMonitor?.reportNetworkFailure();
      } else if (_repository.syncQueue.pendingCount > 0 && !_disposed) {
        final delay = _repository.syncQueue.nextBackoffDelay;
        _offlineRetryTimer = Timer(delay, () {
          if (_disposed) return;
          unawaited(flushOfflineQueueWithBackoff());
        });
      }
    } else {
      _connectivityMonitor?.reportNetworkSuccess();
    }
    return res;
  }

  void _onFirebaseAuthChanged(fb_auth.User? user) {
    if (user != null) {
      _hadFirebaseUser = true;
      unawaited(_rememberSignedIn(true));
    }
    if (user == null) {
      final endedByItself = _hadFirebaseUser && !_signingOutOnPurpose;
      _hadFirebaseUser = false;
      if (_signingOutOnPurpose) {
        return;
      }
      if (endedByItself) {
        unawaited(_rememberSignedIn(false));
        _pendingCloudError = const AppException(
          code: 'SESSION_EXPIRED',
          message: sessionExpiredMessage,
        );
      }
      _sessionEpoch++;
      unawaited(_liveEventsSubscription?.cancel());
      _liveEventsSubscription = null;
      _realtimeDebounceTimer?.cancel();
      _offlineRetryTimer?.cancel();
      cloudAuth?.storageService.clearCache();
      final push = cloudAuth?.pushService;
      if (push != null) {
        unawaited(push.unregisterCurrentToken());
      }
      unawaited(_snapshotCache.clear());
      // An expired session must not cost the guard their unsent patrol
      // photos: they wait on the phone for the same account to sign in.
      unawaited(_releaseOfflineQueue(keepUnsentData: true));
      unawaited(BiometricUnlockService.instance.clearAll());
      final hadMemberships =
          _cloudMemberships.isNotEmpty || _activeCloudComplexId != null;
      _cloudMemberships = const <RemoteComplexMembership>[];
      _activeCloudComplexId = null;
      _pendingRealtimeSlices.clear();
      _needsFullRefresh = false;
      _lastServerSyncUtc = null;
      _lastHydratedAtUtc = null;
      _lastPosTouchUtc = null;
      pendingOrRejectedRegistration = null;
      activeJoinCode = null;
      activeJoinComplexName = null;
      _pendingNotice = null;
      rejectedRegistration = null;
      postLoginIntent = null;
      inviteAcceptedBeforeSignIn = false;
      _isUsingCachedOfflineSnapshot = false;
      _cachedSnapshotSavedAtUtc = null;
      if (!_repository.isDemoMode) {
        _repository = SupabaseSnapshotHydrator.createAwaitingAuthRepository(
          offlineQueueStorage: const SharedPrefsOfflineQueueStorage(),
          existingSyncQueue: _repository.syncQueue,
        );
        _initialRoute = AppRoute.login;
        notifyListeners();
        return;
      }
      if (hadMemberships) {
        notifyListeners();
      }
      return;
    }
    if (_posPairingInProgress) return;
    unawaited(restoreCloudSession());
  }

  /// Syncs custom claims (`role=authenticated`), loads `my_complexes`, and
  /// hydrates real Supabase data into [repository] (or falls back to the last
  /// local cached snapshot when cold-starting without internet — `F2.4`,
  /// `F4.3`–`F4.9`, `P0.10`).
  ///
  /// Single-flight: the Firebase auth listener and app start-up both ask for a
  /// restore; concurrent callers share one run so routes are decided once.
  Future<AppResult<List<RemoteComplexMembership>>> restoreCloudSession() {
    final inFlight = _restoreInFlight;
    if (inFlight != null) return inFlight;
    if (_posPairingInProgress) {
      return Future<AppResult<List<RemoteComplexMembership>>>.value(
        const AppSuccess<List<RemoteComplexMembership>>(
          <RemoteComplexMembership>[],
        ),
      );
    }
    _restoreError = null;
    _restoringCloudSession = true;
    notifyListeners();
    final run = _restoreCloudSessionOnce()
        .then((res) {
          _restoreError = res.errorOrNull;
          return res;
        })
        .whenComplete(() {
          _restoreInFlight = null;
          _restoringCloudSession = false;
          notifyListeners();
        });
    _restoreInFlight = run;
    return run;
  }

  Future<AppResult<List<RemoteComplexMembership>>>
  _restoreCloudSessionOnce() async {
    await restorePersistedInviteCode();
    final auth = cloudAuth;
    if (auth == null && _rpcGatewayOverride == null) {
      return const AppSuccess<List<RemoteComplexMembership>>(
        <RemoteComplexMembership>[],
      );
    }
    if (auth != null) {
      await auth.consumePendingWebRedirect();
      if (auth.currentFirebaseUser == null) {
        return const AppSuccess<List<RemoteComplexMembership>>(
          <RemoteComplexMembership>[],
        );
      }
    }
    {
      if (auth != null) {
        final claimRes = await auth.ensureSupabaseClaims();
        if (claimRes.isFailure) {
          final err = claimRes.errorOrNull!;
          if (OfflineSyncQueue.isNetworkErrorCode(err.code)) {
            _connectivityMonitor?.reportNetworkFailure();
            await _restoreCachedSnapshotIfAvailable();
          }
          return AppFailure<List<RemoteComplexMembership>>(err);
        }
      }
      final membershipsRes = await refreshCloudMemberships();
      if (membershipsRes.isFailure) {
        final err = membershipsRes.errorOrNull!;
        if (OfflineSyncQueue.isNetworkErrorCode(err.code)) {
          _connectivityMonitor?.reportNetworkFailure();
          await _restoreCachedSnapshotIfAvailable();
        }
        return membershipsRes;
      }
      if (!_repository.isDemoMode) {
        final hydrateRes = await hydrateActiveCloudComplex();
        if (hydrateRes.isFailure) {
          return AppFailure<List<RemoteComplexMembership>>(
            hydrateRes.errorOrNull!,
          );
        }
      }
      return membershipsRes;
    }
  }

  Future<bool> _restoreCachedSnapshotIfAvailable() async {
    if (_repository.isDemoMode) return false;
    final cached = await _snapshotCache.load(
      expectedAuthUid: cloudAuth?.currentFirebaseUser?.uid,
    );
    if (cached == null || !cached.profile.hasActiveComplex) return false;
    final hydrated = SupabaseSnapshotHydrator.buildRepository(
      profile: cached.profile,
      snapshot: cached.snapshot,
      existingSyncQueue: _repository.syncQueue,
    );
    hydrated.syncQueue.setOnline(false);
    _activeCloudComplexId = cached.profile.complexId;
    _isUsingCachedOfflineSnapshot = true;
    _cachedSnapshotSavedAtUtc = cached.savedAtUtc;
    openComplex(
      hydrated,
      initialRoute: _resolveRouteForProfile(
        cached.profile,
        myOnboarding: cached.snapshot.myOnboarding,
      ),
    );
    return true;
  }

  Future<AppResult<List<RemoteComplexMembership>>>
  refreshCloudMemberships() async {
    final rpc = effectiveRpcGateway;
    if (rpc == null ||
        (cloudAuth != null && cloudAuth!.currentFirebaseUser == null)) {
      _cloudMemberships = const <RemoteComplexMembership>[];
      _activeCloudComplexId = null;
      notifyListeners();
      return const AppSuccess<List<RemoteComplexMembership>>(
        <RemoteComplexMembership>[],
      );
    }
    final res = await rpc.myComplexes();
    if (res.isSuccess) {
      _connectivityMonitor?.reportNetworkSuccess();
      _cloudMemberships = res.valueOrNull!;
      final active = _cloudMemberships
          .where((m) => m.isActiveChoice)
          .firstOrNull;
      _activeCloudComplexId =
          active?.complexId ??
          (_cloudMemberships.isNotEmpty
              ? _cloudMemberships.first.complexId
              : null);
      notifyListeners();
    }
    return res;
  }

  /// Fetches `get_my_session_profile` + `fetchComplexSnapshot` from Supabase,
  /// caches the snapshot locally for offline cold starts, and either updates
  /// the active repository IN-PLACE (when [inPlaceIfSameComplex] is true for
  /// Realtime events so open forms & backstack are preserved) or opens the
  /// complex cleanly (`F4.3`–`F4.9`, `P0.10`).
  Future<AppResult<KomplekRepository>> hydrateActiveCloudComplex({
    bool preserveRoute = false,
    bool inPlaceIfSameComplex = false,
  }) async {
    final rpc = effectiveRpcGateway;
    if (rpc == null) {
      return const AppFailure<KomplekRepository>(
        AppException(
          code: 'CLOUD_UNAVAILABLE',
          message: 'Sesi cloud belum aktif.',
        ),
      );
    }
    while (_hydratingSnapshot) {
      if (preserveRoute && inPlaceIfSameComplex) {
        _refreshQueued = true;
        return AppSuccess<KomplekRepository>(_repository);
      }
      final inFlight = _hydrateInFlight;
      if (inFlight == null) break;
      await inFlight;
      if (_disposed) {
        return AppSuccess<KomplekRepository>(_repository);
      }
    }
    final future = _runHydrateActiveCloudComplex(
      rpc: rpc,
      preserveRoute: preserveRoute,
      inPlaceIfSameComplex: inPlaceIfSameComplex,
    );
    _hydrateInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_hydrateInFlight, future)) {
        _hydrateInFlight = null;
      }
    }
  }

  Future<AppResult<KomplekRepository>> _runHydrateActiveCloudComplex({
    required SupabaseRpcGateway rpc,
    required bool preserveRoute,
    required bool inPlaceIfSameComplex,
  }) async {
    final epoch = _sessionEpoch;
    _hydratingSnapshot = true;
    // Titik sinkron berikutnya: saat pemuatan dimulai, bukan selesai, supaya
    // perubahan yang tercatat selama pemuatan tetap terambil lagi.
    try {
      // Jam server, bukan jam HP: HP yang jamnya maju akan melewatkan
      // perubahan, misalnya pembayaran yang baru diverifikasi.
      final serverTime = rpc.getChangesSince(ServerClock.nowUtc());
      final profileRes = await rpc.getMySessionProfile();
      final serverTimeUtc = (await serverTime).valueOrNull?.serverTimeUtc;
      if (serverTimeUtc != null) ServerClock.sync(serverTimeUtc);
      final hydrationStartedUtc = serverTimeUtc ?? ServerClock.nowUtc();
      if (_disposed || epoch != _sessionEpoch) {
        return AppSuccess<KomplekRepository>(_repository);
      }
      if (profileRes.isFailure) {
        final err = profileRes.errorOrNull!;
        if (err.code == 'POS_REVOKED') {
          await handlePosDeviceRevoked(err.message);
          return AppFailure<KomplekRepository>(err);
        }
        if (OfflineSyncQueue.isNetworkErrorCode(err.code)) {
          _connectivityMonitor?.reportNetworkFailure();
          if (_repository.config.complexId ==
                  '00000000-0000-0000-0000-000000000000' &&
              await _restoreCachedSnapshotIfAvailable()) {
            return AppSuccess<KomplekRepository>(_repository);
          }
        }
        return AppFailure<KomplekRepository>(err);
      }
      final profile = profileRes.valueOrNull!;
      if (!profile.hasActiveComplex ||
          profile.complexId == null ||
          profile.complexId!.trim().isEmpty) {
        unawaited(_liveEventsSubscription?.cancel());
        _liveEventsSubscription = null;
        _isUsingCachedOfflineSnapshot = false;
        final emptyRepo = SupabaseSnapshotHydrator.createAwaitingAuthRepository(
          existingSyncQueue: _repository.syncQueue,
        );
        if (profile.hasPendingOrRejectedRegistration) {
          if (profile.registrationJoinCode.isNotEmpty) {
            activeJoinCode = profile.registrationJoinCode;
            activeJoinComplexName = profile.registrationComplexName;
          }
          pendingOrRejectedRegistration = RemoteMyRegistration(
            requestId: profile.registrationRequestId ?? '',
            status: profile.registrationStatus == 'rejected'
                ? RemoteRegistrationStatus.rejected
                : RemoteRegistrationStatus.pending,
            block: profile.registrationBlock ?? '',
            number: profile.registrationNumber ?? '',
            memberType: profile.registrationMemberType ?? 'owner',
            houseRented: profile.registrationHouseStatus == 'rented',
            rejectionNote: profile.registrationRejectionNote,
            ownerConflict: profile.registrationOwnerConflict,
            complexName: profile.registrationComplexName,
            joinCode: profile.registrationJoinCode,
            fullName: profile.fullName,
            phone: profile.phone,
          );
        } else {
          pendingOrRejectedRegistration = null;
        }
        if (cloudAuth != null &&
            !_repository.isDemoMode &&
            profile.registrationStatus == 'pending') {
          unawaited(
            cloudAuth!.pushService.syncTokenIfPermitted(
              complexId: 'pending:${profile.registrationRequestId ?? ''}',
            ),
          );
        }
        // No complex yet: go where the person asked to go before signing in,
        // or to the invite they opened; if the account has a pending or rejected
        // registration, return them to `wargaMenunggu` so they can track status,
        // read rejection notes, resubmit, or cancel.
        final asked = _consumePostLoginIntent();
        final intent =
            asked == AppRoute.createComplex || asked == AppRoute.joinInvite
            ? asked
            : null;
        openComplex(
          emptyRepo,
          initialRoute:
              intent ??
              (pendingInviteCode != null
                  ? AppRoute.joinInvite
                  : profile.hasPendingOrRejectedRegistration
                  ? AppRoute.wargaMenunggu
                  : AppRoute.startChoice),
        );
        return AppSuccess<KomplekRepository>(emptyRepo);
      }
      pendingOrRejectedRegistration = null;

      final complexId = profile.complexId!;
      _activeCloudComplexId = complexId;

      final fetchFn =
          _fetchSnapshotOverride ?? cloudAuth?.dataGateway.fetchComplexSnapshot;
      if (fetchFn == null) {
        return const AppFailure<KomplekRepository>(
          AppException(
            code: 'DATA_GATEWAY_UNAVAILABLE',
            message: 'Koneksi data komplek belum siap.',
          ),
        );
      }

      final snapRes = await fetchFn(complexId);
      if (_disposed || epoch != _sessionEpoch) {
        return AppSuccess<KomplekRepository>(_repository);
      }
      if (snapRes.isFailure) {
        final err = snapRes.errorOrNull!;
        if (OfflineSyncQueue.isNetworkErrorCode(err.code)) {
          _connectivityMonitor?.reportNetworkFailure();
          if (_repository.config.complexId ==
                  '00000000-0000-0000-0000-000000000000' &&
              await _restoreCachedSnapshotIfAvailable()) {
            return AppSuccess<KomplekRepository>(_repository);
          }
        }
        return AppFailure<KomplekRepository>(err);
      }

      final snapshot = snapRes.valueOrNull!;
      _connectivityMonitor?.reportNetworkSuccess();
      _isUsingCachedOfflineSnapshot = false;
      _cachedSnapshotSavedAtUtc = DateTime.now().toUtc();
      if (epoch == _sessionEpoch) {
        unawaited(
          _snapshotCache.save(
            profile: profile,
            snapshot: snapshot,
            authUid: cloudAuth?.currentFirebaseUser?.uid,
            savedAtUtc: _cachedSnapshotSavedAtUtc,
          ),
        );
      }

      final hydrated = SupabaseSnapshotHydrator.buildRepository(
        profile: profile,
        snapshot: snapshot,
        existingSyncQueue: _repository.syncQueue,
      );

      if (inPlaceIfSameComplex && _repository.config.complexId == complexId) {
        _repository.applyRemoteHydration(hydrated);
        _repository.syncQueue.setOnline(true);
        notifyListeners();
      } else {
        final targetRoute = preserveRoute
            ? _initialRoute
            : _resolveRouteForProfile(
                profile,
                myOnboarding: snapshot.myOnboarding,
              );
        openComplex(hydrated, initialRoute: targetRoute);
      }

      if (cloudAuth != null && !_repository.isDemoMode) {
        unawaited(
          cloudAuth!.pushService.syncTokenIfPermitted(complexId: complexId),
        );
      }
      if (_repository.syncQueue.pendingCount > 0) {
        unawaited(flushOfflineQueueWithBackoff());
      }
      _lastHydratedAtUtc = DateTime.now().toUtc();
      _lastServerSyncUtc = hydrationStartedUtc;
      return AppSuccess<KomplekRepository>(_repository);
    } finally {
      _hydratingSnapshot = false;
      if (_refreshQueued && !_disposed) {
        _refreshQueued = false;
        _scheduleRealtimeRefresh();
      }
    }
  }

  /// Syncs only tables/slices changed since [_lastServerSyncUtc] (`0066` / TA-02),
  /// avoiding a ~25-query full hydration after brief disconnects or resume.
  Future<AppResult<void>> syncDeltaSinceLastSync() async {
    if (_disposed) return const AppSuccess<void>(null);
    final rpc = effectiveRpcGateway;
    final complexId = _repository.config.complexId;
    final canFetchSlice = _fetchSliceOverride != null || cloudAuth != null;
    final since = _lastServerSyncUtc;
    if (rpc == null ||
        !canFetchSlice ||
        since == null ||
        complexId.isEmpty ||
        complexId == '00000000-0000-0000-0000-000000000000') {
      final full = await hydrateActiveCloudComplex(
        preserveRoute: true,
        inPlaceIfSameComplex: true,
      );
      return full.isSuccess
          ? const AppSuccess<void>(null)
          : AppFailure<void>(full.errorOrNull!);
    }

    final epoch = _sessionEpoch;
    final deltaRes = await rpc.getChangesSince(since);
    if (_disposed || epoch != _sessionEpoch) {
      return const AppSuccess<void>(null);
    }
    if (deltaRes.isFailure) {
      final err = deltaRes.errorOrNull!;
      if (err.code == 'POS_REVOKED') {
        await handlePosDeviceRevoked(err.message);
        return AppFailure<void>(err);
      }
      // Fall back to full hydration if server hasn't deployed 0066 yet.
      final full = await hydrateActiveCloudComplex(
        preserveRoute: true,
        inPlaceIfSameComplex: true,
      );
      return full.isSuccess
          ? const AppSuccess<void>(null)
          : AppFailure<void>(full.errorOrNull!);
    }

    final delta = deltaRes.valueOrNull!;
    ServerClock.sync(delta.serverTimeUtc);
    _lastHydratedAtUtc = DateTime.now().toUtc();
    final slices = delta.changedSlices
        .map(SupabaseDataGateway.sliceFromServerName)
        .whereType<SnapshotSlice>()
        .toSet();
    if (slices.isEmpty) {
      _lastServerSyncUtc = delta.serverTimeUtc;
      _connectivityMonitor?.reportNetworkSuccess();
      return const AppSuccess<void>(null);
    }
    final allApplied = await _fetchAndApplySlices(
      complexId: complexId,
      slices: slices,
      epoch: epoch,
    );
    // Titik sinkron hanya maju bila semua bagian berhasil dimuat; bila ada
    // yang gagal, sinkron berikutnya mengulang dari titik lama.
    if (allApplied && !_disposed && epoch == _sessionEpoch) {
      _lastServerSyncUtc = delta.serverTimeUtc;
    }
    return const AppSuccess<void>(null);
  }

  /// Loads the newest data from the server when a screen is opened or the
  /// app comes back to the front, so pages never show stale data. Skipped
  /// when the last load is younger than [minInterval] (Realtime keeps the
  /// data current in between), in demo mode, and without a cloud complex.
  void refreshOnScreenOpen({
    Duration minInterval = const Duration(seconds: 10),
  }) {
    if (_disposed || _repository.isDemoMode) return;
    // Never during sign-in: the Google picker pauses and resumes the app.
    if (!isSignedIn || _restoringCloudSession) return;
    if (effectiveRpcGateway == null) return;
    final complexId = _repository.config.complexId;
    if (complexId.isEmpty ||
        complexId == '00000000-0000-0000-0000-000000000000') {
      return;
    }
    _touchPosDeviceThrottled();
    final last = _lastHydratedAtUtc;
    if (last != null && DateTime.now().toUtc().difference(last) < minInterval) {
      return;
    }
    if (_lastServerSyncUtc != null &&
        (_fetchSliceOverride != null || cloudAuth != null)) {
      unawaited(syncDeltaSinceLastSync());
      return;
    }
    _needsFullRefresh = true;
    _scheduleRealtimeRefresh();
  }

  DateTime? _lastPosTouchUtc;

  /// D-07: HP Pos sends "masih hidup" at most once per 10 minutes, so pengurus
  /// see "Terakhir aktif" on the HP Pos list. A revoked device signs out.
  void _touchPosDeviceThrottled() {
    if (!_repository.isGuardPostDevice) return;
    final gateway = effectiveRpcGateway;
    if (gateway == null) return;
    final now = DateTime.now().toUtc();
    final last = _lastPosTouchUtc;
    if (last != null && now.difference(last) < const Duration(minutes: 10)) {
      return;
    }
    _lastPosTouchUtc = now;
    unawaited(() async {
      final res = await gateway.touchPosDevice();
      final err = res.errorOrNull;
      if (err != null && err.code == 'POS_REVOKED' && !_disposed) {
        await handlePosDeviceRevoked(err.message);
      }
    }());
  }

  AppRoute _resolveRouteForProfile(
    RemoteSessionProfile profile, {
    Map<String, dynamic> myOnboarding = const <String, dynamic>{},
  }) {
    final route = _baseRouteForProfile(profile);
    // An accepted resident or committee member goes straight home: name and
    // phone were already asked on the registration form. "Lengkapi data diri"
    // only comes first when one of those required fields is really missing.
    if (myOnboarding.isNotEmpty) {
      final onboarding = RemoteOnboardingState.fromJson(myOnboarding);
      if ((route == AppRoute.wargaHome ||
              route == AppRoute.pengurusDashboard) &&
          onboarding.needsProfilePage &&
          onboarding.missing.isNotEmpty) {
        return AppRoute.wargaDataDiri;
      }
    }
    return route;
  }

  AppRoute _baseRouteForProfile(RemoteSessionProfile profile) {
    final rawIntent = _consumePostLoginIntent();
    // Creating a new complex must never be hijacked by an older invite code
    // saved on this device before the user decided to create their own complex.
    if (rawIntent == AppRoute.pengurusPersiapan ||
        rawIntent == AppRoute.createComplex) {
      pendingInviteCode = null;
    }
    if (profile.isPosDevice) {
      if (_repository.currentGuard != null) {
        if (rawIntent == AppRoute.wargaDarurat ||
            rawIntent == AppRoute.satpamDarurat) {
          return AppRoute.satpamDarurat;
        }
        return AppRoute.satpamHome;
      }
      return AppRoute.satpamMasukShift;
    }
    final accepted =
        profile.committeeRoles.isNotEmpty ||
        (profile.isApproved && profile.houseIds.isNotEmpty);
    if (accepted &&
        profile.joinCode.isNotEmpty &&
        pendingInviteCode?.trim().toUpperCase() ==
            profile.joinCode.trim().toUpperCase()) {
      // The resident link of the complex they already live in.
      pendingInviteCode = null;
      inviteAcceptedBeforeSignIn = false;
      _pendingNotice ??= alreadyMemberNotice(profile.complexName ?? '');
    }
    if (pendingInviteCode != null && pendingInviteCode!.trim().isNotEmpty) {
      return AppRoute.joinInvite;
    }
    final home = _homeRouteForProfile(profile);
    final intent = _adaptIntentForProfile(rawIntent, profile);
    if (intent != null && _intentAllowed(intent, profile, home)) return intent;
    return home;
  }

  static AppRoute? _adaptIntentForProfile(
    AppRoute? intent,
    RemoteSessionProfile profile,
  ) {
    if (intent == null) return null;
    if (intent == AppRoute.wargaDarurat && profile.primaryRole == 'satpam') {
      return AppRoute.satpamDarurat;
    }
    if (intent.path.startsWith('/satpam') &&
        profile.primaryRole != 'satpam' &&
        profile.committeeRoles.isNotEmpty) {
      return AppRoute.pengurusDashboard;
    }
    return intent;
  }

  AppRoute _homeRouteForProfile(RemoteSessionProfile profile) {
    if (profile.primaryRole == 'satpam') {
      return AppRoute.satpamHome;
    }
    if (!profile.isApproved && profile.committeeRoles.isEmpty) {
      return AppRoute.wargaMenunggu;
    }
    if (profile.committeeRoles.isNotEmpty && profile.houseIds.isEmpty) {
      return AppRoute.pengurusDashboard;
    }
    return AppRoute.wargaHome;
  }

  /// A screen asked for before signing in (an opened link) is only honoured
  /// when it fits the account that signed in: a resident still waiting for
  /// approval stays on the waiting screen, a member of a complex is not sent
  /// back to "Baru pertama kali?", and committee or guard screens need that
  /// role. Anything else falls back to the account's own home.
  static bool _intentAllowed(
    AppRoute intent,
    RemoteSessionProfile profile,
    AppRoute home,
  ) {
    if (intent == AppRoute.login ||
        intent == AppRoute.loading ||
        intent == AppRoute.startChoice) {
      return false;
    }
    if (intent == AppRoute.createComplex || intent == AppRoute.joinInvite) {
      return true;
    }
    if (home == AppRoute.wargaMenunggu) return false;
    final path = intent.path;
    if (path.startsWith('/pengurus')) return profile.committeeRoles.isNotEmpty;
    if (path.startsWith('/satpam')) return profile.primaryRole == 'satpam';
    if (home == AppRoute.satpamHome) return false;
    return true;
  }

  /// Whether the app is visible. While hidden (screen off, other app on top)
  /// Realtime events only mark the data stale; the refresh runs once on
  /// resume instead of downloading every table in the background, which
  /// drained battery and memory on low-spec phones.
  bool _appInForeground = true;
  bool _staleWhileHidden = false;

  /// Shortest gap between two full snapshot downloads triggered by Realtime.
  /// A busy complex fires many row events in a burst; without this gap each
  /// one refetched every table and rebuilt the visible screen.
  static const Duration realtimeMinRefreshGap = Duration(seconds: 3);

  void setAppInForeground(bool inForeground) {
    if (_appInForeground == inForeground) return;
    _appInForeground = inForeground;
    if (!inForeground) {
      _realtimeDebounceTimer?.cancel();
      return;
    }
    if (_staleWhileHidden) {
      _staleWhileHidden = false;
      _scheduleRealtimeRefresh();
    }
  }

  void _scheduleRealtimeRefresh({bool urgent = false}) {
    if (_disposed) return;
    _realtimeDebounceTimer?.cancel();
    if (!_appInForeground) {
      _staleWhileHidden = true;
      return;
    }
    if (realtimeDebounceDuration == Duration.zero) {
      unawaited(_flushPendingRealtimeRefresh());
      return;
    }
    var delay = realtimeDebounceDuration;
    final last = _lastHydratedAtUtc;
    if (last != null && !urgent) {
      final sinceLast = DateTime.now().toUtc().difference(last);
      final untilGap = realtimeMinRefreshGap - sinceLast;
      if (untilGap > delay) delay = untilGap;
    }
    if (!urgent && realtimeJitterMax > Duration.zero) {
      delay += Duration(
        milliseconds: _jitterRandom.nextInt(
          realtimeJitterMax.inMilliseconds + 1,
        ),
      );
    }
    _realtimeDebounceTimer = Timer(delay, () {
      if (_disposed) return;
      unawaited(_flushPendingRealtimeRefresh());
    });
  }

  Future<void> _flushPendingRealtimeRefresh() async {
    if (_disposed) return;
    if (_hydratingSnapshot) {
      _refreshQueued = true;
      return;
    }
    final complexId = _repository.config.complexId;
    final canFetchSlices = _fetchSliceOverride != null || cloudAuth != null;
    if (_needsFullRefresh ||
        !canFetchSlices ||
        complexId.isEmpty ||
        complexId == '00000000-0000-0000-0000-000000000000' ||
        _pendingRealtimeSlices.length >= SnapshotSlice.values.length) {
      _needsFullRefresh = false;
      _pendingRealtimeSlices.clear();
      await hydrateActiveCloudComplex(
        preserveRoute: true,
        inPlaceIfSameComplex: true,
      );
      return;
    }
    final slices = _pendingRealtimeSlices.toSet();
    _pendingRealtimeSlices.clear();
    if (slices.isEmpty) {
      await hydrateActiveCloudComplex(
        preserveRoute: true,
        inPlaceIfSameComplex: true,
      );
      return;
    }
    await _fetchAndApplySlices(
      complexId: complexId,
      slices: slices,
      epoch: _sessionEpoch,
    );
  }

  /// Loads and applies [slices]. Returns true only when every slice was
  /// applied. The delta checkpoint is not moved here: a slice loaded for a
  /// Realtime event says nothing about changes in the other slices.
  Future<bool> _fetchAndApplySlices({
    required String complexId,
    required Set<SnapshotSlice> slices,
    required int epoch,
  }) async {
    final override = _fetchSliceOverride;
    final gateway = cloudAuth?.dataGateway;
    if (override == null && gateway == null) return false;
    final results = await Future.wait<AppResult<RemoteComplexSlice>>(
      <Future<AppResult<RemoteComplexSlice>>>[
        for (final s in slices)
          override != null
              ? override(complexId, s)
              : gateway!.fetchComplexSlice(complexId: complexId, slice: s),
      ],
    );
    if (_disposed ||
        epoch != _sessionEpoch ||
        _repository.config.complexId != complexId) {
      return false;
    }
    var appliedAny = false;
    var allApplied = true;
    for (final res in results) {
      if (res.isFailure) {
        final err = res.errorOrNull!;
        if (err.code == 'POS_REVOKED') {
          await handlePosDeviceRevoked(err.message);
          return false;
        }
        if (OfflineSyncQueue.isNetworkErrorCode(err.code)) {
          _connectivityMonitor?.reportNetworkFailure();
        }
        allApplied = false;
        continue;
      }
      SupabaseSnapshotHydrator.applySliceToRepository(
        _repository,
        res.valueOrNull!,
      );
      appliedAny = true;
    }
    if (appliedAny) {
      _connectivityMonitor?.reportNetworkSuccess();
      _lastHydratedAtUtc = DateTime.now().toUtc();
      notifyListeners();
    }
    return allApplied;
  }

  void _wireCloudHooksForRepository(KomplekRepository repo) {
    final rpc = effectiveRpcGateway;
    final complexId = repo.config.complexId;
    if (rpc == null ||
        complexId.isEmpty ||
        complexId == '00000000-0000-0000-0000-000000000000') {
      return;
    }

    final flushFn =
        _flushOfflineItemOverride ??
        (cloudAuth == null
            ? null
            : (String cId, OfflineSyncItem item) => cloudAuth!.dataGateway
                  .flushOfflineItem(complexId: cId, item: item));
    final blobStore =
        _photoBlobStoreOverride ?? cloudAuth?.dataGateway.photoBlobStore;
    // A full photo store must never drop a photo that is still queued.
    blobStore?.protectReferences(() => _repository.syncQueue.retainedBlobRefs);

    repo.syncQueue.setActiveScope(
      complexId: complexId,
      authUid: cloudAuth?.currentFirebaseUser?.uid,
    );
    repo.attachCloudSync(
      offlinePhotoBlobStore: blobStore,
      cloudOfflineFlusher: flushFn == null
          ? null
          : (item) => flushFn(complexId, item),
      onCloudUnauthorizedShiftReported: (attendanceId) async {
        final res = await rpc.reportUnauthorizedShiftCheckIn(
          attendanceId: attendanceId,
        );
        return res.isSuccess
            ? const AppSuccess<void>(null)
            : AppFailure<void>(res.errorOrNull!);
      },
      onCloudVerifyPayment: (payment, approve, rejectionReason) async {
        // Saat menyetujui, alasan berarti alasan tetap menyetujui bukti mirip (AB-07).
        final res = await rpc.verifyPaymentIdempotent(
          paymentId: payment.id,
          approve: approve,
          rejectionReason: approve ? null : rejectionReason,
          overrideReason: approve ? rejectionReason : null,
        );
        if (res.isFailure) return AppFailure<void>(res.errorOrNull!);
        if (!res.valueOrNull!.success) {
          return AppFailure<void>(
            AppException(
              code: 'PAYMENT_VERIFY_REJECTED',
              message: res.valueOrNull!.message,
            ),
          );
        }
        return const AppSuccess<void>(null);
      },
      onCloudReviewRegistration: (requestId, approve, rejectionNote) async {
        final res = await rpc.approveRegistration(
          requestId: requestId,
          approve: approve,
          note: rejectionNote,
        );
        return res.isSuccess
            ? const AppSuccess<void>(null)
            : AppFailure<void>(res.errorOrNull!);
      },
      onCloudTriggerEmergency: (alert) => rpc.triggerEmergencyAlert(
        houseId: alert.houseId,
        incidentType: (alert.incidentType?.name ?? 'medis'),
      ),
      onCloudResolveEmergency: (alertId, status, resolutionNote) =>
          rpc.resolveEmergencyAlert(
            alertId: alertId,
            status: status,
            resolutionNote: resolutionNote,
          ),
      onCloudPublishAnnouncement: (announcement) => rpc.publishAnnouncement(
        title: announcement.title,
        body: announcement.body,
        isImportant: announcement.isImportant,
        eventAtWib: announcement.eventAtWib,
        targetBlocks: announcement.targetBlocks,
      ),
      onCloudUpdateAnnouncement: (announcement, {required notifyAgain}) =>
          rpc.updateAnnouncement(
            announcementId: announcement.id,
            title: announcement.title,
            body: announcement.body,
            isImportant: announcement.isImportant,
            eventAtWib: announcement.eventAtWib,
            targetBlocks: announcement.targetBlocks,
            notifyAgain: notifyAgain,
          ),
      onCloudDeleteAnnouncement: (announcementId) =>
          rpc.deleteAnnouncement(announcementId: announcementId),
      onCloudSubmitComplaint: (complaint) async {
        String? beforeUrl;
        AppException? photoIssue;
        if (complaint.beforePhotoBytes != null &&
            complaint.beforePhotoBytes!.isNotEmpty &&
            cloudAuth?.storageService != null) {
          final up = await cloudAuth!.storageService.uploadJpeg(
            bucket: StorageBuckets.complaints,
            complexId: complexId,
            // AB-15: foto keluhan tanpa nama tidak memuat id akun di nama
            // file, karena isi folder bisa dilihat anggota komplek.
            objectName: complaint.isAnonymous
                ? 'before_${SupabaseDataGateway.normalizeOperationUuid('anon_before_${DateTime.now().microsecondsSinceEpoch}_${complaint.id}')}.jpg'
                : '${cloudAuth?.currentFirebaseUser?.uid ?? "anon"}/before_${DateTime.now().millisecondsSinceEpoch}.jpg',
            bytes: complaint.beforePhotoBytes!,
          );
          if (up.isFailure) {
            // Foto hanya pelengkap: keluhan tetap dikirim tanpa foto supaya
            // laporan warga tidak hilang hanya karena unggahan gagal.
            photoIssue = up.errorOrNull;
          } else {
            beforeUrl = up.valueOrNull;
          }
        }
        // Satu id operasi untuk kiriman ulang tanpa foto, supaya server tidak
        // mencatat keluhan dua kali.
        final opId = SupabaseDataGateway.normalizeOperationUuid(
          'complaint_${complaint.id}',
        );
        var res = await rpc.submitComplaint(
          houseId: complaint.houseId,
          category: complaint.category.label,
          description: complaint.description,
          isAnonymous: complaint.isAnonymous,
          locationLabel: complaint.locationLabel,
          beforePhotoUrl: beforeUrl,
          clientOperationId: opId,
        );
        final rpcCode = res.errorOrNull?.code;
        if (beforeUrl != null &&
            (rpcCode == 'INVALID_PHOTO_PATH' || rpcCode == 'PHOTO_TOO_OLD')) {
          photoIssue = res.errorOrNull;
          res = await rpc.submitComplaint(
            houseId: complaint.houseId,
            category: complaint.category.label,
            description: complaint.description,
            isAnonymous: complaint.isAnonymous,
            locationLabel: complaint.locationLabel,
            clientOperationId: SupabaseDataGateway.normalizeOperationUuid(
              'complaint_nophoto_${complaint.id}',
            ),
          );
        }
        if (res.isSuccess && photoIssue != null) {
          _handleCloudWriteFailure(
            AppException(
              code: 'COMPLAINT_PHOTO_SKIPPED',
              message:
                  'Keluhan sudah terkirim, tapi fotonya belum bisa diunggah '
                  '(${photoIssue.message}). Tambahkan keterangan bila perlu.',
            ),
          );
        }
        return res;
      },
      onCloudRecordExpense: (clientOpId, expense) async {
        // Nota diunggah dulu supaya pengurus lain dan laporan bisa melihatnya.
        final receipt = await _uploadFinancePhoto(
          cloudAuth: cloudAuth,
          complexId: complexId,
          objectName: 'expense_$clientOpId',
          bytes: expense.receiptPhotoBytes,
        );
        if (receipt.isFailure) return AppFailure(receipt.errorOrNull!);
        final d = expense.txDateWib;
        final txDateIso =
            '${d.year.toString().padLeft(4, '0')}-'
            '${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}';
        return rpc.recordExpenseIdempotent(
          clientOperationId: clientOpId,
          bankAccountId: expense.bankAccountId,
          category: expense.category,
          amountIdr: expense.amountIdr,
          description: expense.description,
          txDateIso: txDateIso,
          linkedComponentId: expense.linkedFeeComponentId,
          proofUrl: receipt.valueOrNull,
        );
      },
      onCloudSetGuardPhoto: (guardId, photoBytes) async {
        String? photoUrl;
        if (photoBytes != null &&
            photoBytes.isNotEmpty &&
            cloudAuth?.storageService != null) {
          final up = await cloudAuth!.storageService.uploadJpeg(
            bucket: StorageBuckets.avatars,
            complexId: complexId,
            objectName:
                'guard_${guardId}_${DateTime.now().millisecondsSinceEpoch}.jpg',
            bytes: photoBytes,
          );
          if (up.isFailure) return AppFailure<void>(up.errorOrNull!);
          photoUrl = up.valueOrNull;
        }
        return rpc.setGuardPhoto(guardId: guardId, photoUrl: photoUrl);
      },
      onCloudAssignComplaint: (complaintId, guardId, note) =>
          rpc.assignComplaint(
            complaintId: complaintId,
            guardId: guardId,
            note: note,
          ),
      onCloudResolveComplaint: (complaintId, afterPhotoBytes, note) async {
        String? afterUrl;
        if (afterPhotoBytes != null &&
            afterPhotoBytes.isNotEmpty &&
            cloudAuth?.storageService != null) {
          final up = await cloudAuth!.storageService.uploadJpeg(
            bucket: StorageBuckets.complaints,
            complexId: complexId,
            objectName:
                '${cloudAuth?.currentFirebaseUser?.uid ?? "anon"}/after_${DateTime.now().millisecondsSinceEpoch}.jpg',
            bytes: afterPhotoBytes,
          );
          if (up.isFailure) return AppFailure<void>(up.errorOrNull!);
          afterUrl = up.valueOrNull;
        }
        if (afterUrl == null || afterUrl.isEmpty) {
          return const AppFailure<void>(
            AppException(
              code: 'PHOTO_REQUIRED',
              message: 'Foto after wajib diunggah.',
            ),
          );
        }
        return rpc.resolveComplaint(
          complaintId: complaintId,
          afterPhotoUrl: afterUrl,
          note: note,
        );
      },
      onCloudSubmitExtraActivity:
          (
            clientOpId,
            guardId,
            activityType,
            notes,
            beforeBytes,
            afterBytes,
          ) async {
            String beforeUrl = '';
            String afterUrl = '';
            final storage = cloudAuth?.storageService;
            if (beforeBytes == null ||
                beforeBytes.isEmpty ||
                afterBytes == null ||
                afterBytes.isEmpty ||
                storage == null) {
              return const AppFailure<String>(
                AppException(
                  code: 'PHOTO_REQUIRED',
                  message: 'Foto before dan after wajib diunggah.',
                ),
              );
            }
            final beforeUpload = await storage.uploadJpeg(
              bucket: StorageBuckets.patrolPhotos,
              complexId: complexId,
              objectName:
                  'activity/before_${DateTime.now().millisecondsSinceEpoch}.jpg',
              bytes: beforeBytes,
            );
            if (beforeUpload.isFailure) {
              return AppFailure<String>(beforeUpload.errorOrNull!);
            }
            beforeUrl = beforeUpload.valueOrNull ?? '';
            if (beforeUrl.isEmpty) {
              return const AppFailure<String>(
                AppException(
                  code: 'PHOTO_UPLOAD_FAILED',
                  message: 'Foto before gagal diunggah.',
                ),
              );
            }

            final afterUpload = await storage.uploadJpeg(
              bucket: StorageBuckets.patrolPhotos,
              complexId: complexId,
              objectName:
                  'activity/after_${DateTime.now().millisecondsSinceEpoch}.jpg',
              bytes: afterBytes,
            );
            if (afterUpload.isFailure) {
              return AppFailure<String>(afterUpload.errorOrNull!);
            }
            afterUrl = afterUpload.valueOrNull ?? '';
            if (afterUrl.isEmpty) {
              return const AppFailure<String>(
                AppException(
                  code: 'PHOTO_UPLOAD_FAILED',
                  message: 'Foto after gagal diunggah.',
                ),
              );
            }
            return rpc.submitExtraActivityIdempotent(
              clientOperationId: clientOpId,
              guardId: guardId,
              activityType: activityType,
              notes: notes,
              beforePhotoUrl: beforeUrl,
              afterPhotoUrl: afterUrl,
            );
          },
      onCloudDecideExtraActivity: (activityId, approve, note) =>
          rpc.decideExtraActivity(
            activityId: activityId,
            approve: approve,
            note: note,
          ),
      onCloudReopenComplaint: (complaintId, reason) =>
          rpc.reopenComplaint(complaintId: complaintId, reason: reason),
      onCloudAddVehicle: (houseId, plateNumber, vehicleType, label) =>
          rpc.addVehicle(
            houseId: houseId,
            plateNumber: plateNumber,
            vehicleType: vehicleType,
            label: label,
          ),
      onCloudRemoveVehicle: (vehicleId) =>
          rpc.removeVehicle(vehicleId: vehicleId),
      onCloudRegisterTenant:
          (houseId, tenantName, tenantPhone, leaseEndDateWib, tenantEmail) =>
              rpc.registerTenant(
                houseId: houseId,
                tenantName: tenantName,
                tenantPhone: tenantPhone,
                leaseEndDateWib: leaseEndDateWib,
                tenantEmail: tenantEmail,
              ),
      onCloudUpdateHouseStatus:
          (houseId, status, vacantFeeMode, heirProcess, agreementNote) =>
              rpc.updateHouseStatus(
                houseId: houseId,
                status: status.name,
                vacantFeeMode: vacantFeeMode?.name,
                heirProcess: heirProcess,
                agreementNote: agreementNote,
              ),
      onCloudMergeHouses: (childHouseId, targetHouseId) => rpc.mergeHouses(
        childHouseId: childHouseId,
        targetHouseId: targetHouseId,
      ),
      onCloudImportHouses: (rows) => rpc.importHouses(rows),
      onCloudRecordPayrollPaid: (guardId, month, slip) => rpc.recordPayrollPaid(
        guardId: guardId,
        month: DateTime(month.year, month.month),
        netPayIdr: slip.netPayIdr,
        // Gaji satu bulan penuh; server yang menghitung bagian hadirnya.
        baseSalaryIdr: slip.fullBaseIdr,
        scheduledShifts: slip.scheduledShifts,
        attendedShifts: slip.attendedShifts,
        bonusIdr: slip.bonusIdr,
        patrolDeductionIdr: slip.patrolDeductionAppliedIdr,
        cashAdvanceDeductionIdr: slip.cashAdvanceDeductionIdr,
      ),
      onCloudRequestCashAdvance: (guardId, amountIdr, reason) =>
          rpc.requestCashAdvance(
            guardId: guardId,
            amountIdr: amountIdr,
            reason: reason,
          ),
      onCloudApproveCashAdvance: (cashAdvanceId) =>
          rpc.approveCashAdvance(cashAdvanceId: cashAdvanceId),
      onCloudRejectCashAdvance: (cashAdvanceId, reason) =>
          rpc.rejectCashAdvance(cashAdvanceId: cashAdvanceId, reason: reason),
      onCloudRequestLeaveOrSwap: (guardId, assignmentId, requestType, reason) =>
          rpc.requestLeaveOrSwap(
            guardId: guardId,
            assignmentId: assignmentId,
            requestType: requestType,
            reason: reason,
          ),
      onCloudClaimShiftOffer: (offerId, guardId) =>
          rpc.claimShiftOffer(offerId: offerId, guardId: guardId),
      onCloudApproveShiftOffer: (offerId) =>
          rpc.approveShiftOffer(offerId: offerId),
      onCloudSubmitGuardRatings: (month, ratings) => rpc.submitGuardRatings(
        month: DateTime(month.year, month.month),
        ratings: ratings,
      ),
      onCloudUpdateCoordinatorRating: (guardId, month, stars) =>
          rpc.updateCoordinatorRating(
            guardId: guardId,
            month: DateTime(month.year, month.month),
            stars: stars,
          ),
      onCloudLockMonthlyGuardRatings: (month) =>
          rpc.lockMonthlyGuardRatings(month: DateTime(month.year, month.month)),
      onCloudRecordCashPayment:
          (
            houseId,
            month, {
            amountIdr,
            paidAtDate,
            receiverLabel,
            notes,
            clientOperationId,
          }) => rpc.recordCashPayment(
            houseId: houseId,
            month: DateTime(month.year, month.month),
            amountIdr: amountIdr,
            paidAtDate: paidAtDate,
            receiverLabel: receiverLabel,
            notes: notes,
            clientOperationId: clientOperationId,
          ),
      onCloudReverseCashPayment: (paymentId, reason, clientOperationId) =>
          rpc.reverseCashPayment(
            paymentId: paymentId,
            reason: reason,
            clientOperationId: clientOperationId,
          ),
      onCloudUploadCommitteePaymentProof: cloudAuth == null
          ? null
          : (houseId, bytes, clientOperationId) async {
              final up = await cloudAuth!.dataGateway
                  .uploadCommitteePaymentProof(
                    complexId: complexId,
                    houseId: houseId,
                    bytes: bytes,
                    operationId: clientOperationId,
                  );
              if (up.isFailure) {
                return AppFailure(up.errorOrNull!);
              }
              final uploaded = up.valueOrNull!;
              return AppSuccess((
                storagePath: uploaded.storagePath,
                sha256: uploaded.sha256,
                dhash: uploaded.dhash,
              ));
            },
      onCloudRecordCommitteePayment:
          ({
            required String houseId,
            required List<BillingMonth> billingMonths,
            required CommitteePaymentMethod method,
            String? bankAccountId,
            int? amountIdr,
            DateTime? paidAtDate,
            String? proofUrl,
            String? proofSha256,
            String? proofDhash,
            String? bankReference,
            String? senderName,
            String? receiverLabel,
            String? notes,
            required String clientOperationId,
          }) async {
            final res = await rpc.recordCommitteePayment(
              houseId: houseId,
              billingMonths: billingMonths
                  .map((m) => DateTime(m.year, m.month))
                  .toList(growable: false),
              paymentMethod: method.apiValue,
              bankAccountId: bankAccountId,
              amountIdr: amountIdr,
              paidAtDate: paidAtDate,
              proofUrl: proofUrl,
              proofSha256: proofSha256,
              proofDhash: proofDhash,
              bankReference: bankReference,
              senderName: senderName,
              receiverLabel: receiverLabel,
              notes: notes,
              clientOperationId: clientOperationId,
            );
            if (res.isFailure) return AppFailure(res.errorOrNull!);
            final data = res.valueOrNull!;
            DateTime? parsedPaidDate;
            if (data.paidAtDateIso != null && data.paidAtDateIso!.isNotEmpty) {
              final dt = DateTime.tryParse(data.paidAtDateIso!);
              if (dt != null) {
                parsedPaidDate = DateTime(dt.year, dt.month, dt.day);
              }
            }
            final parsedMonths = <BillingMonth>[
              for (final iso in data.billingMonthsIso)
                if (DateTime.tryParse(iso) case final dt?)
                  BillingMonth(dt.year, dt.month),
            ];
            return AppSuccess((
              paymentId: data.paymentId,
              status: data.status,
              paymentChannel: data.paymentChannel,
              receiptNumber: data.receiptNumber,
              amountIdr: data.amountIdr,
              allocatedIdr: data.allocatedIdr,
              surplusIdr: data.surplusIdr,
              creditStatus: data.creditStatus,
              creditApprovalId: data.creditApprovalId,
              bankAccountId: data.bankAccountId,
              paidAtDateWib: parsedPaidDate,
              billingMonths: parsedMonths.isEmpty
                  ? billingMonths
                  : parsedMonths,
            ));
          },
      onCloudReverseCommitteePayment:
          (paymentId, reason, clientOperationId) async {
            final res = await rpc.reverseCommitteePayment(
              paymentId: paymentId,
              reason: reason,
              clientOperationId: clientOperationId,
            );
            if (res.isFailure) return AppFailure(res.errorOrNull!);
            final data = res.valueOrNull!;
            return AppSuccess((
              pendingApproval: data.pendingApproval,
              approvalId: data.approvalId,
              status: data.status,
              reversedAmountIdr: data.reversedAmountIdr,
            ));
          },
      onCloudFetchPaymentsForHouse: cloudAuth == null
          ? null
          : (houseId) async {
              final res = await cloudAuth!.dataGateway.fetchPaymentsForHouse(
                complexId: complexId,
                houseId: houseId,
              );
              if (res.isFailure) return AppFailure(res.errorOrNull!);
              final rows = res.valueOrNull ?? const <Map<String, dynamic>>[];
              final houseById = <String, House>{
                for (final h in repo.houses) h.id: h,
              };
              final userById = <String, Map<String, dynamic>>{
                for (final u in repo.demoAccounts)
                  u.id: <String, dynamic>{'id': u.id, 'full_name': u.fullName},
              };
              final nowWib = repo.nowWib;
              final mapped = rows
                  .map(
                    (row) => SupabaseSnapshotHydrator.mapPaymentRow(
                      row: row,
                      complexId: complexId,
                      houseById: houseById,
                      userById: userById,
                      nowWib: nowWib,
                    ),
                  )
                  .toList(growable: false);
              return AppSuccess<List<PaymentSubmission>>(mapped);
            },
      onCloudRefreshCommitteePayments: () async {
        await _fetchAndApplySlices(
          complexId: complexId,
          slices: const <SnapshotSlice>{
            SnapshotSlice.paymentsAndBills,
            SnapshotSlice.finance,
          },
          epoch: _sessionEpoch,
        );
      },
      onCloudRecordOtherIncome:
          (
            bankAccountId,
            category,
            amountIdr,
            description,
            clientOperationId,
          ) => rpc.recordOtherIncome(
            bankAccountId: bankAccountId,
            category: category,
            amountIdr: amountIdr,
            description: description,
            clientOperationId: clientOperationId,
          ),
      onCloudCreateAccountTransfer:
          (fromAccountId, toAccountId, amountIdr, note, clientOperationId) =>
              rpc.createAccountTransfer(
                fromAccountId: fromAccountId,
                toAccountId: toAccountId,
                amountIdr: amountIdr,
                note: note,
                clientOperationId: clientOperationId,
              ),
      onCloudApproveSecondExpense: (txId) =>
          rpc.approveSecondExpense(txId: txId),
      onCloudRejectSecondExpense: (txId, reason) =>
          rpc.rejectSecondExpense(txId: txId, reason: reason),
      onCloudSubmitReconciliation:
          (accountId, statementBalanceIdr, varianceNote, photoBytes) async {
            final photo = await _uploadFinancePhoto(
              cloudAuth: cloudAuth,
              complexId: complexId,
              objectName:
                  'reconcile_${accountId}_${DateTime.now().millisecondsSinceEpoch}',
              bytes: photoBytes,
            );
            if (photo.isFailure) return AppFailure(photo.errorOrNull!);
            return rpc.submitReconciliation(
              accountId: accountId,
              statementBalanceIdr: statementBalanceIdr,
              varianceNote: varianceNote,
              photoPath: photo.valueOrNull,
            );
          },
      onCloudMarkReconciliationAudited: (recId) =>
          rpc.markReconciliationAudited(recId: recId),
      onCloudCloseMonthlyBook: (month, notes) => rpc.closeMonthlyBook(
        month: DateTime(month.year, month.month),
        notes: notes,
      ),
      onCloudMarkReportAudited: (reportId) =>
          rpc.markReportAudited(reportId: reportId),
      onCloudSubmitPaymentDispute: (paymentId, reason) =>
          rpc.submitPaymentDispute(paymentId: paymentId, reason: reason),
      onCloudSubmitPatrolDispute:
          (roundId, guardId, reasonCategory, explanation) =>
              rpc.submitPatrolDispute(
                roundId: roundId,
                guardId: guardId,
                reasonCategory: reasonCategory,
                explanation: explanation,
              ),
      onCloudDecidePatrolDispute: (disputeId, accept, decisionNote) =>
          rpc.decidePatrolDispute(
            disputeId: disputeId,
            accept: accept,
            decisionNote: decisionNote,
          ),
      onCloudDecidePaymentDispute: (disputeId, accept, decisionNote) =>
          rpc.decidePaymentDispute(
            disputeId: disputeId,
            accept: accept,
            decisionNote: decisionNote,
          ),
      onCloudCreateAdHocFee:
          (
            name,
            monthlyAmountIdr,
            startMonth,
            installmentMonths,
            targetStatuses,
          ) => rpc.createAdHocFee(
            name: name,
            monthlyAmountIdr: monthlyAmountIdr,
            startMonth: DateTime(startMonth.year, startMonth.month),
            installmentMonths: installmentMonths,
            targetStatuses: targetStatuses,
          ),
      onCloudUpdateComplexConfig: (entries) => rpc.updateComplexConfig(entries),
      onCloudLockInitialSetup: () => rpc.lockInitialSetup(),
      onCloudUpdateNotificationPrefs: (whatsappReminder) =>
          rpc.updateNotificationPreferences(whatsappReminder: whatsappReminder),
      onCloudSetAnnouncementPush: (enabled) =>
          rpc.setAnnouncementPush(enabled: enabled),
      onCloudMarkAnnouncementRead: (announcementId) =>
          rpc.markAnnouncementRead(announcementId: announcementId),
      onCloudAcknowledgeSchedule: (assignmentId) =>
          rpc.acknowledgeScheduleChange(assignmentId: assignmentId),
      onCloudSubmitFeedback: (rating, category, message) =>
          rpc.submitAppFeedback(
            rating: rating,
            category: category,
            message: message,
          ),
      onCloudAllowGuestVisit: (visitId) =>
          rpc.allowGuestVisit(visitId: visitId),
      onCloudMarkPackagePickedUp: (packageId, pickerName) =>
          rpc.markPackagePickedUp(packageId: packageId, pickerName: pickerName),
      onCloudCreateLogbookEntry: (guardId, notes, inventorySummary) =>
          rpc.createLogbookEntry(
            guardId: guardId,
            notes: notes,
            inventorySummary: inventorySummary,
          ),
      onCloudRecordPaperFallback: (roundId, note) =>
          rpc.recordPaperLogbookFallback(roundId: roundId, note: note),
      onCloudMarkEntrustedChecked:
          (houseId, note, photoBytes, suspicious, clientOperationId) async {
            String? photoUrl;
            if (photoBytes != null &&
                photoBytes.isNotEmpty &&
                cloudAuth?.storageService != null) {
              final up = await cloudAuth!.storageService.uploadJpeg(
                bucket: StorageBuckets.patrolPhotos,
                complexId: complexId,
                objectName:
                    'house_watch/${DateTime.now().millisecondsSinceEpoch}.jpg',
                bytes: photoBytes,
              );
              if (up.isFailure) return AppFailure<String>(up.errorOrNull!);
              photoUrl = up.valueOrNull;
            }
            return rpc.markEntrustedChecked(
              houseId: houseId,
              note: note,
              photoUrl: photoUrl,
              suspicious: suspicious,
              clientOperationId: clientOperationId,
            );
          },
      onCloudSubmitHouseWatch:
          (
            clientOperationId,
            houseId,
            startDateWib,
            endDateWib,
            notes,
            emergencyContact,
          ) => rpc.submitHouseWatch(
            houseId: houseId,
            startDateWib: startDateWib,
            endDateWib: endDateWib,
            notes: notes,
            emergencyContact: emergencyContact,
            clientOperationId: clientOperationId,
          ),
      onCloudCancelHouseWatch: (watchId, newStatus) =>
          rpc.cancelHouseWatch(watchId: watchId, newStatus: newStatus),
      onCloudWriteFailure: _handleCloudWriteFailure,
      offlineFlushScheduler: flushOfflineQueueWithBackoff,
    );

    final primaryRoleCode = switch (repo.currentUser.primaryRole) {
      AppRole.satpam => 'satpam',
      AppRole.adminSistem => 'admin_sistem',
      AppRole.warga => 'warga',
    };
    final liveStream = _subscribeLiveEventsOverride != null
        ? _subscribeLiveEventsOverride(complexId)
        : cloudAuth?.dataGateway.subscribeComplexLiveEvents(
            complexId,
            primaryRole: primaryRoleCode,
            isCommittee: repo.currentUser.hasCommitteeRole,
            isPosDevice: repo.isGuardPostDevice,
          );
    unawaited(_liveEventsSubscription?.cancel());
    _liveEventsSubscription = null;
    if (liveStream != null) {
      _liveEventsSubscription = liveStream.listen((event) {
        final urgent =
            event.kind == ComplexLiveEventKind.emergencyChanged ||
            event.kind == ComplexLiveEventKind.activeGuardChanged;
        final slice = SupabaseDataGateway.sliceForTable(
          event.table,
          fallbackKind: event.kind,
        );
        final canFetchSlices = _fetchSliceOverride != null || cloudAuth != null;
        if (slice != null && canFetchSlices) {
          _pendingRealtimeSlices.add(slice);
        } else {
          _needsFullRefresh = true;
        }
        // Emergencies and guard changes must reach every phone at once;
        // routine data changes are batched (see realtimeMinRefreshGap).
        _scheduleRealtimeRefresh(urgent: urgent);
      });
    }
  }

  Future<AppResult<void>> switchCloudComplex(String complexId) async {
    final rpc = effectiveRpcGateway;
    if (rpc == null) {
      return const AppFailure<void>(
        AppException(
          code: 'CLOUD_UNAVAILABLE',
          message: 'Sesi cloud belum aktif.',
        ),
      );
    }
    final res = await rpc.switchActiveComplex(complexId);
    if (res.isSuccess) {
      _sessionEpoch++;
      _realtimeDebounceTimer?.cancel();
      _offlineRetryTimer?.cancel();
      _pendingRealtimeSlices.clear();
      _needsFullRefresh = false;
      _lastServerSyncUtc = null;
      _lastHydratedAtUtc = null;
      _lastPosTouchUtc = null;
      _isUsingCachedOfflineSnapshot = false;
      _cachedSnapshotSavedAtUtc = null;
      _activeCloudComplexId = complexId;
      await refreshCloudMemberships();
      if (!_repository.isDemoMode) {
        await hydrateActiveCloudComplex();
      }
    }
    return res;
  }

  /// Local keys that belong to the signed-in person (not to the phone).
  /// "Keluar" removes them so the next person starts clean. Theme, language,
  /// the intro splash flag, and the POS PIN state stay because they belong
  /// to the device.
  static const List<String> sessionPrefKeys = <String>[
    _pendingInvitePrefKey,
    _signedInPrefKey,
    'jk_push_banner_dismissed_v1',
    'jk_noon_reminder_last_date_v1',
  ];

  /// Key prefixes of per-account drafts kept on the phone.
  static const List<String> sessionPrefPrefixes = <String>[
    'create_complex_draft_v1_',
  ];

  /// Removes every per-account value kept in local storage.
  @visibleForTesting
  static Future<void> wipeLocalSessionPrefs({
    bool keepPendingInvite = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in sessionPrefKeys) {
        if (keepPendingInvite && key == _pendingInvitePrefKey) continue;
        await prefs.remove(key);
      }
      for (final key in prefs.getKeys().toList()) {
        if (sessionPrefPrefixes.any(key.startsWith)) {
          await prefs.remove(key);
        }
      }
    } catch (_) {
      // Storage unavailable (tests/headless): nothing to wipe.
    }
  }

  /// "Keluar" from the app: ends the cloud session and deletes what this
  /// account left on the phone (cached data, biometric unlock, drafts, and a
  /// pending invite unless [keepPendingInvite]). Offline data that has not
  /// reached the server yet stays, visible and sendable only by this same
  /// account when it signs in again.
  Future<void> signOutAndWipeSession({bool keepPendingInvite = false}) async {
    if (!keepPendingInvite) {
      _pendingInviteCode = null;
    }
    if (_repository.isDemoMode && cloudAuth == null) {
      // Demo mode keeps no cloud session, but its offline queue still
      // belongs to the person who just left.
      await _repository.syncQueue.clear();
      await _snapshotCache.clear();
    } else {
      await signOutCloud();
    }
    await wipeLocalSessionPrefs(keepPendingInvite: keepPendingInvite);
    notifyListeners();
  }

  /// Empties the offline queue at sign-out.
  ///
  /// With [keepUnsentData], items that carry their complex and account stay
  /// on the phone (hidden from every other account) together with their
  /// photos, and are sent when that account signs in to that complex again.
  /// Without it (account deleted, POS revoked) everything is deleted.
  Future<void> _releaseOfflineQueue({required bool keepUnsentData}) async {
    final queue = _repository.syncQueue;
    final blobStore =
        _photoBlobStoreOverride ?? cloudAuth?.dataGateway.photoBlobStore;
    if (!keepUnsentData) {
      await queue.clear();
      await blobStore?.clear();
      return;
    }
    await queue.releaseForSignOut();
    await blobStore?.clearExcept(queue.retainedBlobRefs);
  }

  /// Signs out of the cloud session.
  ///
  /// Unsent offline data of this account is kept for its next sign-in unless
  /// [keepUnsentOfflineData] is false (account deletion, POS revoked).
  Future<void> signOutCloud({
    String? fcmToken,
    bool preserveNotices = false,
    bool keepUnsentOfflineData = true,
  }) async {
    _sessionEpoch++;
    final auth = cloudAuth;
    _realtimeDebounceTimer?.cancel();
    _offlineRetryTimer?.cancel();
    await _liveEventsSubscription?.cancel();
    _liveEventsSubscription = null;
    auth?.storageService.clearCache();
    await _releaseOfflineQueue(keepUnsentData: keepUnsentOfflineData);
    await BiometricUnlockService.instance.clearAll();
    _cloudMemberships = const <RemoteComplexMembership>[];
    _activeCloudComplexId = null;
    _pendingRealtimeSlices.clear();
    _needsFullRefresh = false;
    _lastServerSyncUtc = null;
    _lastHydratedAtUtc = null;
    _lastPosTouchUtc = null;
    pendingOrRejectedRegistration = null;
    activeJoinCode = null;
    activeJoinComplexName = null;
    _pendingNotice = null;
    rejectedRegistration = null;
    // The next person on this phone must not inherit a screen or an invite
    // answer that belonged to the account that just signed out. An opened
    // invite code itself stays, so "Ganti akun" keeps the invite.
    postLoginIntent = null;
    inviteAcceptedBeforeSignIn = false;
    _isUsingCachedOfflineSnapshot = false;
    _cachedSnapshotSavedAtUtc = null;
    if (!preserveNotices) {
      _posRevokedReason = null;
      _pendingCloudError = null;
    }
    await _snapshotCache.clear();
    if (auth != null) {
      _signingOutOnPurpose = true;
      try {
        await _rememberSignedIn(false);
        await auth.dataGateway.unsubscribeLiveEvents();
        await auth.signOut(fcmToken: fcmToken);
      } finally {
        _signingOutOnPurpose = false;
        _hadFirebaseUser = false;
      }
    }
    if (!_repository.isDemoMode) {
      _repository = SupabaseSnapshotHydrator.createAwaitingAuthRepository(
        offlineQueueStorage: const SharedPrefsOfflineQueueStorage(),
        existingSyncQueue: _repository.syncQueue,
      );
      _initialRoute = AppRoute.login;
    }
    notifyListeners();
  }

  void openComplex(
    KomplekRepository repository, {
    AppRoute initialRoute = AppRoute.pengurusDashboard,
  }) {
    if (identical(repository, _repository)) return;
    _repository = repository;
    _initialRoute = initialRoute;
    if (!repository.isDemoMode && isCloudBackendWired) {
      _wireCloudHooksForRepository(repository);
      // The queue now knows whose items it holds: show them over the data
      // that was just loaded (bills paid offline stay "menunggu").
      repository.reapplyPendingOfflineItems();
      if (cloudAuth != null || _connectivityMonitor != null) {
        _startConnectivityTracking();
        if (_connectivityMonitor != null) {
          repository.syncQueue.setOnline(_connectivityMonitor!.isOnline);
        }
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    pendingInviteSignal.dispose();
    _realtimeDebounceTimer?.cancel();
    _offlineRetryTimer?.cancel();
    unawaited(_connectivitySubscription?.cancel());
    if (_ownsConnectivityMonitor) {
      _connectivityMonitor?.dispose();
    }
    unawaited(_authSubscription?.cancel());
    unawaited(_liveEventsSubscription?.cancel());
    unawaited(cloudAuth?.pushService.dispose());
    super.dispose();
  }
}

class AppSessionScope extends InheritedWidget {
  const AppSessionScope({
    super.key,
    required this.session,
    required super.child,
  });

  final AppSession session;

  static AppSession? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppSessionScope>()?.session;

  @override
  bool updateShouldNotify(AppSessionScope oldWidget) =>
      session != oldWidget.session;
}

/// Uploads a receipt or balance photo; returns its storage path, or null when
/// there is no photo or no cloud storage.
Future<AppResult<String?>> _uploadFinancePhoto({
  required FirebaseSupabaseSessionService? cloudAuth,
  required String complexId,
  required String objectName,
  required Uint8List? bytes,
}) async {
  final storage = cloudAuth?.storageService;
  if (storage == null || bytes == null || bytes.isEmpty) {
    return const AppSuccess<String?>(null);
  }
  final up = await storage.uploadJpeg(
    bucket: StorageBuckets.expenseReceipts,
    complexId: complexId,
    objectName: objectName,
    bytes: bytes,
  );
  if (up.isFailure) return AppFailure<String?>(up.errorOrNull!);
  return AppSuccess<String?>(up.valueOrNull);
}

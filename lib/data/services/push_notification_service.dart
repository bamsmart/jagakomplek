import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/data/services/sos_alarm.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/web_push_display_stub.dart'
    if (dart.library.js_interop) 'package:jaga_komplek/data/services/web_push_display_web.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Canonical Android notification channels matching `notification_outbox.channel` (F6.2).
final class PushChannels {
  const PushChannels._();

  static const String darurat = 'darurat';
  static const String patroli = 'patroli';
  static const String jadwal = 'jadwal';
  static const String iuran = 'iuran';
  static const String umum = 'umum';
}

/// Maps FCM `data` payloads to in-app routes for deep-linking on notification tap (F6.6).
final class PushRouteResolver {
  const PushRouteResolver._();

  static AppRoute? resolveRoute(Map<String, dynamic> data) {
    final type = (data['type'] as String? ?? '').trim().toLowerCase();
    final channel = (data['channel'] as String? ?? '').trim().toLowerCase();
    if (type == 'emergency' || channel == PushChannels.darurat) {
      return AppRoute.wargaDarurat;
    }
    return switch (type) {
      'payment_verified' => AppRoute.wargaRiwayatBayar,
      'payment_submitted' => AppRoute.pengurusDashboard,
      'bill_issued' ||
      'bill_reminder' ||
      'bill_daily_noon_reminder' => AppRoute.wargaTagihan,
      'patrol_reminder' || 'patrol_late' => AppRoute.satpamPatroli,
      'schedule_changed' ||
      'shift_offer' ||
      'shift_started' ||
      'shift_assigned' => AppRoute.satpamJadwal,
      'shift_hijack_reported' ||
      'registration_submitted' ||
      'phone_change_requested' ||
      // Onboarding approvals wait on the dashboard's "Perlu tindakan" (0118).
      'committee_join_request' ||
      'committee_joined' ||
      'committee_join_approved' ||
      'guard_link_pending' ||
      // Titik absen satpam (0131).
      'check_in_permit_requested' ||
      'check_in_fake_gps' ||
      'check_in_point_changed' ||
      'check_in_selfie_review' ||
      'owner_claim' => AppRoute.pengurusDashboard,
      'guard_link_approved' ||
      'check_in_point_info' ||
      'check_in_permit_decided' => AppRoute.satpamMasukShift,
      // Untuk warga (misalnya calon penerima jabatan) [resolveForUser]
      // mengalihkan ke beranda, tempat kartu serah terima tampil.
      'committee_handover_offer' ||
      'committee_handover_accepted' ||
      'committee_handover_rejected' ||
      'committee_handover_cancelled' ||
      'committee_handover_ready' ||
      'committee_handover_transfer_recorded' ||
      'committee_handover_variance' ||
      'committee_handover_completed' ||
      'committee_removal_requested' ||
      'committee_removal_approved' ||
      'committee_removal_scheduled' ||
      'committee_removal_cancelled' ||
      'committee_resigned' ||
      'committee_account_deleted' ||
      'committee_access_changed' ||
      'finance_approval_decided' ||
      'weekly_finance_summary' ||
      'bank_account_change' ||
      'opening_balance_changed' ||
      'legacy_setup_locked' ||
      'config_changed' ||
      'complex_link_changed' ||
      'pin_throttled' => AppRoute.pengurusDashboard,
      'emergency_closed' => AppRoute.wargaDarurat,
      'emergency_neighbor' ||
      'committee_join_rejected' ||
      'committee_removed' => AppRoute.wargaHome,
      'registration_approved' ||
      // Untuk pemilik yang mengajukan penyewa (0141).
      'tenant_registration_approved' ||
      'tenant_registration_rejected' => AppRoute.wargaHome,
      'registration_received' ||
      'house_member_removed' ||
      'registration_rejected' => AppRoute.wargaMenunggu,
      'schedule_ending' => AppRoute.pengurusTerbitkanJadwal,
      'rating_reminder' => AppRoute.wargaRating,
      'announcement' => AppRoute.wargaPengumuman,
      'complaint' || 'complaint_resolved' => AppRoute.wargaKeluhan,
      'complaint_submitted' ||
      'complaint_reopened' ||
      'content_reported' ||
      'cash_advance_requested' ||
      'patrol_dispute' ||
      'payment_dispute' ||
      'shift_leave' ||
      'finance_approval' ||
      'expense_second_approval' ||
      'house_watch_unchecked' ||
      'legacy_dispute_submitted' ||
      'emergency_needs_confirmation' => AppRoute.pengurusDashboard,
      'complaint_assigned' => AppRoute.satpamTugasKeluhan,
      'house_watch' => AppRoute.satpamRumahTitipan,
      'house_watch_summary' ||
      'house_watch_issue' ||
      'house_watch_ended' => AppRoute.wargaTitipRumah,
      'payment_dispute_decided' ||
      'committee_payment_recorded' ||
      'committee_payment_reversed' ||
      'payment_superseded_by_cash' ||
      'payment_superseded_by_committee' ||
      'house_credit_added' => AppRoute.wargaRiwayatBayar,
      'legacy_bill_adjusted' ||
      'legacy_dispute_decided' ||
      'revision_limit_reset' => AppRoute.wargaTagihan,
      'patrol_dispute_decided' => AppRoute.satpamRiwayatPatroli,
      'shift_offer_claimed' => AppRoute.satpamJadwal,
      'extra_activity_decided' => AppRoute.satpamAktivitas,
      'cash_advance_approved' ||
      'cash_advance_rejected' => AppRoute.satpamKasbon,
      _ => null,
    };
  }

  /// Adapts a notification deep-link [route] to the currently active [user] so
  /// tapping a push never lands on an unauthorized screen (e.g. a guard tapping
  /// an emergency alert opens `satpamDarurat`, and a coordinator tapping
  /// `patrol_late` opens `pengurusDashboard`).
  static AppRoute resolveForUser(
    AppRoute route, {
    required UserAccount user,
    required bool isDemoMode,
    bool hasActiveGuard = false,
  }) {
    final isGuard = user.primaryRole == AppRole.satpam || hasActiveGuard;
    if (route == AppRoute.wargaDarurat && isGuard) {
      return AppRoute.satpamDarurat;
    }
    if (AppRouteGuard.canAccess(
      route,
      user: user,
      isDemoMode: isDemoMode,
      hasActiveGuard: hasActiveGuard,
    )) {
      return route;
    }
    if (user.hasCommitteeRole) {
      return AppRoute.pengurusDashboard;
    }
    if (isGuard) {
      return AppRoute.satpamHome;
    }
    return AppRoute.wargaHome;
  }
}

/// Turns errors from the browser / Firebase Messaging token request into a
/// message the resident can act on (F6.8).
///
/// Without this every `getToken()` failure fell through to the Supabase error
/// mapper and showed "Terjadi kendala pada server", although the server was
/// never called. The short code at the end lets the team tell causes apart
/// from a screenshot.
final class PushErrorMapper {
  const PushErrorMapper._();

  static AppException map(Object error) {
    if (error is AppException) return error;
    final raw = error.toString();
    final lower = raw.toLowerCase();
    final code = _code(raw);

    if (lower.contains('permission-blocked') ||
        lower.contains('permission denied') ||
        lower.contains('notallowederror')) {
      return AppException(
        code: 'NOTIF_DENIED',
        message:
            'Izin notifikasi diblokir browser. Buka ikon gembok di samping '
            'alamat situs → Notifikasi → Izinkan, lalu coba lagi. ($code)',
      );
    }
    if (lower.contains('invalidaccesserror') ||
        lower.contains('applicationserverkey')) {
      return AppException(
        code: 'NOTIF_CONFIG_INVALID',
        message:
            'Pengaturan notifikasi web di server belum benar (kunci VAPID). '
            'Hubungi admin aplikasi. ($code)',
      );
    }
    if (lower.contains('permission-default')) {
      return AppException(
        code: 'NOTIF_NOT_ANSWERED',
        message:
            'Izin notifikasi belum dipilih. Ketuk Aktifkan lagi lalu pilih '
            '"Izinkan". ($code)',
      );
    }
    if (lower.contains('unsupported-browser') ||
        lower.contains('only-available-in-window') ||
        (lower.contains('pushmanager') && lower.contains('undefined'))) {
      return AppException(
        code: 'NOTIF_UNSUPPORTED',
        message:
            'Browser ini belum mendukung notifikasi. Buka lewat Chrome terbaru, '
            'atau pasang aplikasi Android Jaga Komplek. ($code)',
      );
    }
    if (lower.contains('push service error') ||
        lower.contains('push service not available')) {
      return AppException(
        code: 'NOTIF_PUSH_SERVICE',
        message:
            'Layanan push di browser ini tidak tersedia (sering terjadi di '
            'browser bawaan HP tanpa layanan Google). Coba buka di Chrome, '
            'atau pasang aplikasi Android Jaga Komplek. ($code)',
      );
    }
    if (lower.contains('service worker') ||
        lower.contains('serviceworker') ||
        lower.contains('failed-service-worker-registration')) {
      return AppException(
        code: 'NOTIF_SW_NOT_READY',
        message:
            'Notifikasi belum siap di browser ini. Muat ulang halaman lalu '
            'ketuk Aktifkan lagi. ($code)',
      );
    }
    if (lower.contains('network') ||
        lower.contains('failed to fetch') ||
        lower.contains('timeout')) {
      return AppException(
        code: 'NOTIF_NETWORK',
        message:
            'Koneksi terputus saat mendaftarkan notifikasi. Periksa sinyal '
            'lalu coba lagi. ($code)',
      );
    }
    if (kDebugMode) {
      final safe = SensitiveRedactor.redact(raw, singleLine: true);
      debugPrint('PushErrorMapper FCM_TOKEN_FAILED: $safe');
    }
    return AppException(
      code: 'FCM_TOKEN_FAILED',
      message:
          'Notifikasi gagal didaftarkan di perangkat ini. Muat ulang halaman '
          'lalu coba lagi. ($code)',
    );
  }

  /// Whether one more `getToken()` attempt after a short pause may succeed:
  /// the messaging worker was still activating, or the push subscription was
  /// aborted mid-way.
  static bool isRetryable(Object error) {
    final lower = error.toString().toLowerCase();
    return lower.contains('no active service worker') ||
        lower.contains('aborterror') ||
        lower.contains('token-subscribe-failed') ||
        lower.contains('failed-service-worker-registration');
  }

  /// `[firebase_messaging/token-subscribe-failed] ...` → `token-subscribe-failed`.
  static String _code(String raw) {
    final bracket = RegExp(
      r'\[(?:firebase_)?messaging/([a-z0-9-]+)\]',
    ).firstMatch(raw);
    if (bracket != null) return 'kode: ${bracket.group(1)}';
    final plain = RegExp(r'messaging/([a-z0-9-]+)').firstMatch(raw);
    if (plain != null) return 'kode: ${plain.group(1)}';
    final dom = RegExp(r'([A-Z][A-Za-z]+Error)').firstMatch(raw);
    if (dom != null) return 'kode: ${dom.group(1)}';
    return 'kode: fcm';
  }
}

/// Manages Firebase Cloud Messaging (Android + Web Push PWA) and local
/// notification channels without requesting `POST_NOTIFICATIONS` on cold start
/// (F6.1–F6.3, F6.6–F6.8).
class PushNotificationService {
  PushNotificationService({
    required this.rpcGateway,
    this.webVapidKey = '',
    this.retryDelay = const Duration(seconds: 2),
    FirebaseMessaging? messaging,
    FlutterLocalNotificationsPlugin? localNotifications,
  }) : _messaging = messaging ?? FirebaseMessaging.instance,
       _local = localNotifications ?? FlutterLocalNotificationsPlugin();

  final SupabaseRpcGateway rpcGateway;
  final String webVapidKey;

  late final String? _usableVapidKey = _resolveVapidKey(webVapidKey);

  static String? _resolveVapidKey(String raw) {
    final key = normalizeVapidKey(raw);
    if (key == null && raw.trim().isNotEmpty) {
      // A wrong key makes the browser refuse every push subscription
      // (`InvalidAccessError`). Firebase's default key still gives a token
      // that `send-push` can target, so fall back to it.
      debugPrint(
        'FIREBASE_WEB_VAPID_KEY bukan kunci publik VAPID yang valid; '
        'memakai kunci bawaan Firebase.',
      );
    }
    return key;
  }

  /// Returns the Web Push public key in base64url form, or null when [raw]
  /// is empty or not a valid public key.
  ///
  /// A valid key decodes to 65 bytes starting with 0x04 (an uncompressed
  /// P-256 point; about 87 characters). The 43-character private key, the
  /// Firebase server key, quotes or a cut-off copy are all rejected: the
  /// browser would answer them with `InvalidAccessError`.
  static String? normalizeVapidKey(String raw) {
    var key = raw.trim();
    if (key.length >= 2 &&
        ((key.startsWith('"') && key.endsWith('"')) ||
            (key.startsWith("'") && key.endsWith("'")))) {
      key = key.substring(1, key.length - 1).trim();
    }
    key = key.replaceAll(RegExp(r'\s'), '').replaceAll('=', '');
    if (key.isEmpty) return null;
    final urlSafe = key.replaceAll('+', '-').replaceAll('/', '_');
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(urlSafe)) return null;
    try {
      final bytes = base64Url.decode(base64Url.normalize(urlSafe));
      if (bytes.length != 65 || bytes.first != 0x04) return null;
    } on FormatException {
      return null;
    }
    return urlSafe;
  }

  /// Pause before the single `getToken()` retry (see [PushErrorMapper.isRetryable]).
  final Duration retryDelay;
  final FirebaseMessaging _messaging;
  final FlutterLocalNotificationsPlugin _local;

  final ValueNotifier<String?> _tokenNotifier = ValueNotifier<String?>(null);
  final StreamController<Map<String, dynamic>> _foregroundMessageController =
      StreamController<Map<String, dynamic>>.broadcast();
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundMsgSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;
  bool _initialized = false;
  bool _disposed = false;
  bool _isRegisteringManually = false;
  bool _syncedInCurrentSession = false;
  String? _syncedComplexId;
  Future<bool>? _syncPermittedInFlight;
  String? _syncPermittedInFlightComplexId;

  static const String notMeActionId = 'not_me';

  /// White status-bar icon (`res/drawable/ic_stat_jaga.xml`). The adaptive
  /// launcher icon renders as a grey square (or not at all on Android 8.0).
  static const String androidSmallIcon = 'ic_stat_jaga';
  static const String _registeredTokenPrefKey = 'jk_fcm_registered_token_v1';

  String? get registeredToken => _tokenNotifier.value;

  /// Broadcast stream of FCM `data` payloads received while the app is open
  /// or opened from a notification, so active views (like approval waiting
  /// screens) can react instantaneously without waiting for the next timer tick.
  Stream<Map<String, dynamic>> get foregroundMessages =>
      _foregroundMessageController.stream;

  /// Reactive listenable reflecting the currently registered FCM token so UI
  /// activation cards update immediately across cold-start restores and token
  /// rotations.
  ValueListenable<String?> get tokenListenable => _tokenNotifier;

  void _setToken(String? token) {
    if (_disposed) return;
    final clean = token?.trim();
    _tokenNotifier.value = (clean == null || clean.isEmpty) ? null : clean;
  }

  Future<void> _persistToken(String? token) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final clean = token?.trim() ?? '';
      if (clean.isEmpty) {
        await prefs.remove(_registeredTokenPrefKey);
      } else {
        await prefs.setString(_registeredTokenPrefKey, clean);
      }
    } catch (_) {
      // Safe in unit-test / headless environments.
    }
  }

  Future<String?> _loadPersistedToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_registeredTokenPrefKey)?.trim();
      return (stored == null || stored.isEmpty) ? null : stored;
    } catch (_) {
      return null;
    }
  }

  static String encodeNotificationPayload(Map<String, dynamic> data) {
    final type = (data['type'] as String? ?? '').trim();
    final attendanceId = (data['attendance_id'] as String? ?? '').trim();
    if (attendanceId.isNotEmpty) {
      return '$type::$attendanceId';
    }
    return type;
  }

  static ({String type, String? attendanceId}) decodeNotificationPayload(
    String? payload,
  ) {
    final raw = (payload ?? '').trim();
    final idx = raw.indexOf('::');
    if (idx == -1) {
      return (type: raw, attendanceId: null);
    }
    final type = raw.substring(0, idx).trim();
    final att = raw.substring(idx + 2).trim();
    return (type: type, attendanceId: att.isEmpty ? null : att);
  }

  /// Processes a local notification tap or action button (`not_me` for F3.7).
  Future<void> handleNotificationResponse({
    required String? actionId,
    required String? payload,
    void Function(AppRoute route)? onNotificationRoute,
    Future<void> Function(String? attendanceId)? onUnauthorizedShiftReported,
  }) async {
    final decoded = decodeNotificationPayload(payload);
    if (actionId == notMeActionId) {
      if (onUnauthorizedShiftReported != null) {
        await onUnauthorizedShiftReported(decoded.attendanceId);
      } else {
        await rpcGateway.reportUnauthorizedShiftCheckIn(
          attendanceId: decoded.attendanceId,
        );
      }
      onNotificationRoute?.call(AppRoute.satpamJadwal);
      return;
    }
    if (decoded.type.isEmpty || onNotificationRoute == null) {
      return;
    }
    final route = PushRouteResolver.resolveRoute(<String, dynamic>{
      'type': decoded.type,
    });
    if (route != null) {
      onNotificationRoute(route);
    }
  }

  /// Initializes Android notification channels & foreground listeners (does NOT
  /// prompt for OS permission yet — call [requestPermissionAndRegister] from a
  /// user tap in settings or post-login prompt per F6.1 & F6.8).
  Future<void> initialize({
    bool hasSignedInUser = true,
    void Function(AppRoute route)? onNotificationRoute,
    Future<void> Function(String? attendanceId)? onUnauthorizedShiftReported,
  }) async {
    if (_initialized || _disposed) return;
    _initialized = true;

    // Restore any previously registered token only for an active signed-in
    // session so activation status and signOut cleanup stay accurate.
    if (hasSignedInUser) {
      final persisted = await _loadPersistedToken();
      if (persisted != null && registeredToken == null) {
        _setToken(persisted);
      }
    }

    if (!kIsWeb) {
      const initSettings = InitializationSettings(
        android: AndroidInitializationSettings(androidSmallIcon),
      );
      try {
        await _local.initialize(
          settings: initSettings,
          onDidReceiveNotificationResponse: (response) {
            unawaited(
              handleNotificationResponse(
                actionId: response.actionId,
                payload: response.payload,
                onNotificationRoute: onNotificationRoute,
                onUnauthorizedShiftReported: onUnauthorizedShiftReported,
              ),
            );
          },
        );
        await _createAndroidChannels();
      } catch (err) {
        final safe = SensitiveRedactor.redact('$err', singleLine: true);
        debugPrint('Skip local notifications initialization: $safe');
      }
      // Cold-start action recovery: if the guard tapped "Bukan saya" while the
      // app process was terminated, process that launch response immediately.
      try {
        final launchDetails = await _local.getNotificationAppLaunchDetails();
        final launchResp = launchDetails?.notificationResponse;
        if (launchDetails?.didNotificationLaunchApp == true &&
            launchResp != null) {
          unawaited(
            handleNotificationResponse(
              actionId: launchResp.actionId,
              payload: launchResp.payload,
              onNotificationRoute: onNotificationRoute,
              onUnauthorizedShiftReported: onUnauthorizedShiftReported,
            ),
          );
        }
      } catch (err) {
        final safe = SensitiveRedactor.redact('$err', singleLine: true);
        debugPrint('Skip notification launch details check: $safe');
      }
    }

    _foregroundMsgSub = FirebaseMessaging.onMessage.listen(_showForeground);
    _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      if (!_disposed && !_foregroundMessageController.isClosed) {
        _foregroundMessageController.add(Map<String, dynamic>.from(msg.data));
      }
      final route = PushRouteResolver.resolveRoute(msg.data);
      if (route != null && onNotificationRoute != null) {
        onNotificationRoute(route);
      }
    });

    if (onNotificationRoute != null) {
      listenWebNotificationTaps((data) {
        if (_disposed) return;
        final route = PushRouteResolver.resolveRoute(data);
        if (route != null) onNotificationRoute(route);
      });
    }

    try {
      final initialMsg = await _messaging.getInitialMessage();
      if (initialMsg != null && onNotificationRoute != null) {
        final route = PushRouteResolver.resolveRoute(initialMsg.data);
        if (route != null) {
          onNotificationRoute(route);
        }
      }
    } catch (err) {
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Skip initial push message check: $safe');
    }

    // Use FCM registration tokens (`onTokenRefresh` + `getToken`) rather than
    // FID (`register`): Android FID mode throws unless enabled in the manifest
    // and requires newer GMS, while `send-push` targets `message.token`.
    // ignore: deprecated_member_use
    _tokenRefreshSub = _messaging.onTokenRefresh.listen((newToken) {
      final clean = newToken.trim();
      if (clean.isEmpty || _isRegisteringManually) return;
      unawaited(_syncRefreshedToken(clean));
    });

    // If the user is already signed in and previously granted OS/browser push
    // permission, silently refresh and upload the FCM token without prompting.
    if (hasSignedInUser) {
      unawaited(syncTokenIfPermitted());
    }
  }

  Future<String?> _fetchFcmToken() async {
    if (kIsWeb) {
      await ensureWebMessagingServiceWorker();
    }
    try {
      return await _getTokenOnce();
    } catch (err) {
      if (!PushErrorMapper.isRetryable(err)) rethrow;
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Retry FCM getToken after: $safe');
      await Future<void>.delayed(retryDelay);
      if (kIsWeb) {
        await ensureWebMessagingServiceWorker();
      }
      return _getTokenOnce();
    }
  }

  Future<String?> _getTokenOnce() {
    // ignore: deprecated_member_use
    return _messaging.getToken(vapidKey: kIsWeb ? _usableVapidKey : null);
  }

  /// Silently checks OS/browser push permission and uploads the FCM
  /// registration token to Supabase `push_tokens` when already granted.
  ///
  /// Safe to call after sign-in, waiting approval, or complex hydration
  /// (including complex switches via [complexId]) without prompting.
  Future<bool> syncTokenIfPermitted({
    String? complexId,
    bool force = false,
  }) async {
    if (_disposed || _isRegisteringManually) {
      return false;
    }
    final inFlight = _syncPermittedInFlight;
    if (inFlight != null) {
      if (!force &&
          (complexId == null || complexId == _syncPermittedInFlightComplexId)) {
        return inFlight;
      }
      await inFlight;
      if (_disposed || _isRegisteringManually) return false;
    }
    _syncPermittedInFlightComplexId = complexId;
    final run = _syncTokenIfPermittedOnce(complexId: complexId, force: force)
        .whenComplete(() {
          _syncPermittedInFlight = null;
          _syncPermittedInFlightComplexId = null;
        });
    _syncPermittedInFlight = run;
    return run;
  }

  Future<bool> _syncTokenIfPermittedOnce({
    String? complexId,
    bool force = false,
  }) async {
    try {
      await flushPendingTokenDeletions();
      final settings = await _messaging.getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return false;
      }
      final token = (await _fetchFcmToken())?.trim() ?? '';
      if (token.isEmpty) return false;
      if (!force &&
          _syncedInCurrentSession &&
          registeredToken == token &&
          (complexId == null || complexId == _syncedComplexId)) {
        return true;
      }
      final res = await rpcGateway.upsertPushToken(
        token: token,
        platform: kIsWeb ? 'web' : 'android',
      );
      if (res.isFailure) return false;
      _syncedInCurrentSession = true;
      if (complexId != null) {
        _syncedComplexId = complexId;
      }
      _setToken(token);
      await _persistToken(token);
      return true;
    } catch (err) {
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Skip silent push token refresh: $safe');
      return false;
    }
  }

  Future<void> _syncRefreshedToken(String token) async {
    final res = await rpcGateway.upsertPushToken(
      token: token,
      platform: kIsWeb ? 'web' : 'android',
    );
    if (res.isSuccess) {
      _syncedInCurrentSession = true;
      _setToken(token);
      await _persistToken(token);
    }
  }

  Future<void> _createAndroidChannels() async {
    final androidPlugin = _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidPlugin == null) return;

    const channels = <AndroidNotificationChannel>[
      AndroidNotificationChannel(
        PushChannels.darurat,
        'Alarm Darurat Komplek',
        description: 'Peringatan darurat warga & pos satpam (prioritas tinggi)',
        importance: Importance.max,
      ),
      AndroidNotificationChannel(
        PushChannels.patroli,
        'Pengingat Patroli',
        description: 'Pengingat jadwal ronde patroli satpam',
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        PushChannels.jadwal,
        'Jadwal & Shift Satpam',
        description: 'Perubahan jadwal, tawaran tukar shift, dan mulai shift',
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        PushChannels.iuran,
        'Iuran & Pembayaran',
        description: 'Tagihan bulanan dan status verifikasi pembayaran',
      ),
      AndroidNotificationChannel(
        PushChannels.umum,
        'Pengumuman & Informasi Komplek',
        description: 'Pengumuman pengurus, keluhan, tamu, dan paket',
      ),
    ];

    for (final channel in channels) {
      await androidPlugin.createNotificationChannel(channel);
    }
    await androidPlugin.createNotificationChannel(SosAlarm.channel);
  }

  Future<void> _showForeground(RemoteMessage message) async {
    if (!_disposed && !_foregroundMessageController.isClosed) {
      _foregroundMessageController.add(Map<String, dynamic>.from(message.data));
    }
    final title =
        message.notification?.title ??
        (message.data['title'] as String?) ??
        'Jaga Komplek';
    final body =
        message.notification?.body ??
        (message.data['body'] as String?) ??
        'Ada pembaruan baru.';
    if (kIsWeb) {
      // Browsers never show a push themselves while the PWA tab is open and
      // focused: FCM hands it to `onMessage` only, so show it here through
      // the messaging service worker (its `notificationclick` routes the tap).
      showWebForegroundNotification(
        title: title,
        body: body,
        data: message.data,
      );
      return;
    }
    await SosAlarm.handle(_local, message.data, body: body);
    final channelId = _resolveChannelId(message.data);
    final isEmergency = channelId == PushChannels.darurat;
    final msgType = (message.data['type'] as String? ?? '')
        .trim()
        .toLowerCase();
    final isShiftStarted = msgType == 'shift_started';

    try {
      await _local.show(
        id: message.hashCode & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelId == PushChannels.darurat
                ? 'Alarm Darurat Komplek'
                : 'Notifikasi Jaga Komplek',
            importance: isEmergency ? Importance.max : Importance.high,
            priority: isEmergency ? Priority.max : Priority.high,
            fullScreenIntent: isEmergency,
            actions: isShiftStarted
                ? const <AndroidNotificationAction>[
                    AndroidNotificationAction(
                      notMeActionId,
                      'Bukan saya (Kunci PIN)',
                      showsUserInterface: true,
                    ),
                  ]
                : null,
          ),
        ),
        payload: encodeNotificationPayload(message.data),
      );
    } catch (_) {
      // Safe when local notification plugin is not initialized in tests.
    }
  }

  String _resolveChannelId(Map<String, dynamic> data) {
    final raw = (data['channel'] as String? ?? '').trim().toLowerCase();
    return switch (raw) {
      PushChannels.darurat => PushChannels.darurat,
      PushChannels.patroli => PushChannels.patroli,
      PushChannels.jadwal => PushChannels.jadwal,
      PushChannels.iuran => PushChannels.iuran,
      _ => PushChannels.umum,
    };
  }

  /// Daily 12:30 WIB local notification ID (`#15`).
  static const int dailyNoonReminderId = 1230;
  static const String _noonReminderPrefKey = 'jk_noon_reminder_last_date_v1';

  /// Computes the duration until the next 12:30 WIB reminder window.
  static Duration nextNoonWibDelay(DateTime nowWib) {
    var next = DateTime(nowWib.year, nowWib.month, nowWib.day, 12, 30);
    if (!next.isAfter(nowWib)) {
      next = next.add(const Duration(days: 1));
    }
    return next.difference(nowWib);
  }

  /// Evaluates whether the local 12:30 WIB unpaid-dues reminder should fire
  /// today (`#15`). Cancels automatically when [hasUnpaidBill] becomes false.
  Future<bool> syncDailyUnpaidNoonReminder({
    required bool hasUnpaidBill,
    required String houseLabel,
    required int unpaidAmountIdr,
    required DateTime nowWib,
  }) async {
    if (!hasUnpaidBill || unpaidAmountIdr <= 0) {
      if (!kIsWeb) {
        try {
          await _local.cancel(id: dailyNoonReminderId);
        } catch (_) {
          // Safe in unit test / headless environments.
        }
      }
      return false;
    }

    final isPastNoonWindow =
        nowWib.hour > 12 || (nowWib.hour == 12 && nowWib.minute >= 30);
    if (!isPastNoonWindow) return false;

    final todayKey =
        '${nowWib.year.toString().padLeft(4, '0')}-${nowWib.month.toString().padLeft(2, '0')}-${nowWib.day.toString().padLeft(2, '0')}';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_noonReminderPrefKey) == todayKey) {
        return false;
      }
      await prefs.setString(_noonReminderPrefKey, todayKey);
    } catch (_) {
      // Continue safely if SharedPreferences is unavailable.
    }

    if (!kIsWeb) {
      try {
        await _local.show(
          id: dailyNoonReminderId,
          title: 'Pengingat Iuran · Rumah $houseLabel',
          body:
              'Iuran sebesar ${RupiahFormatter.format(unpaidAmountIdr)} belum tercatat lunas. Ketuk untuk bayar atau kirim bukti transfer.',
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              PushChannels.iuran,
              'Iuran & Pembayaran',
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
          payload: encodeNotificationPayload(const <String, dynamic>{
            'type': 'bill_daily_noon_reminder',
          }),
        );
      } catch (_) {
        // Safe in non-Android / unit-test environments.
      }
    }
    return true;
  }

  /// Asks for the OS/browser permission only. The registration form calls this
  /// from the "Kirim pendaftaran" tap (browsers only allow the question during
  /// a tap); the token itself can be stored only after the server has the
  /// registration, through [syncTokenIfPermitted].
  Future<bool> askPermission() async {
    try {
      final settings = await _messaging.requestPermission();
      return settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (err) {
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Skip push permission request: $safe');
      return false;
    }
  }

  /// Requests OS/browser push permission (call from user tap!) and registers
  /// the resulting FCM token in Supabase `push_tokens` (`F6.1`, `F6.3`, `F6.8`).
  Future<AppResult<String>> requestPermissionAndRegister() async {
    try {
      await flushPendingTokenDeletions();
      final settings = await _messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return const AppFailure<String>(
          AppException(
            code: 'NOTIF_DENIED',
            message:
                'Izin notifikasi ditolak. Aktifkan di pengaturan HP/browser agar info darurat & bayar masuk.',
          ),
        );
      }

      // Chrome may close the prompt by itself ("quiet" notification UI) or
      // the user may dismiss it: the permission stays "default" and
      // getToken() would fail with `permission-default`.
      if (kIsWeb &&
          settings.authorizationStatus == AuthorizationStatus.notDetermined) {
        return const AppFailure<String>(
          AppException(
            code: 'NOTIF_NOT_ANSWERED',
            message:
                'Izin notifikasi belum dipilih. Ketuk Aktifkan lagi lalu pilih "Izinkan". '
                'Jika tidak muncul, ketuk ikon gembok di samping alamat situs → Notifikasi → Izinkan.',
          ),
        );
      }

      if (!kIsWeb) {
        try {
          final androidPlugin = _local
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >();
          await androidPlugin?.requestNotificationsPermission();
        } catch (_) {
          // Safe in non-Android / unit-test environments where local
          // notifications platform singleton is not registered.
        }
      }

      _isRegisteringManually = true;
      final String token;
      try {
        token = (await _fetchFcmToken())?.trim() ?? '';
      } catch (err) {
        return AppFailure<String>(PushErrorMapper.map(err));
      } finally {
        _isRegisteringManually = false;
      }
      if (token.isEmpty) {
        return const AppFailure<String>(
          AppException(
            code: 'FCM_TOKEN_EMPTY',
            message:
                'Token notifikasi belum tersedia di browser/perangkat ini.',
          ),
        );
      }

      final upsertRes = await rpcGateway.upsertPushToken(
        token: token,
        platform: kIsWeb ? 'web' : 'android',
      );
      if (upsertRes.isFailure) {
        return AppFailure<String>(upsertRes.errorOrNull!);
      }
      _syncedInCurrentSession = true;
      _setToken(token);
      await _persistToken(token);
      return AppSuccess<String>(token);
    } catch (err) {
      final raw = '$err';
      // Permission prompt / Firebase errors are not server errors.
      if (raw.contains('firebase_messaging/') ||
          raw.contains('messaging/') ||
          raw.contains('Notification')) {
        return AppFailure<String>(PushErrorMapper.map(err));
      }
      return AppFailure<String>(SupabaseErrorMapper.map(err));
    }
  }

  /// Shows an immediate local patrol reminder on the guard post phone so alarms
  /// still fire even when cellular signal is offline (`F6.7`).
  Future<void> showLocalPatrolReminder({
    required int id,
    required String title,
    required String body,
  }) async {
    if (kIsWeb) return;
    await _local.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          PushChannels.patroli,
          'Pengingat Patroli',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      payload: 'patrol_reminder',
    );
  }

  Future<void> unregisterCurrentToken({String? explicitToken}) async {
    final explicit = explicitToken?.trim();
    final stored = registeredToken ?? await _loadPersistedToken();
    _syncedInCurrentSession = false;
    _syncedComplexId = null;
    _setToken(null);
    await _persistToken(null);
    final List<String> tokensToDelete;
    // Collect tokens and persist them as pending-delete BEFORE clearing local state.
    final pendingBefore = await _loadPendingDeleteTokens();
    final combined = <String>{
      ...pendingBefore,
      if (explicit != null && explicit.isNotEmpty) explicit,
      if (stored != null && stored.isNotEmpty) stored,
    };
    tokensToDelete = combined.toList();
    await _savePendingDeleteTokens(tokensToDelete);
    try {
      // ignore: deprecated_member_use
      await _messaging.deleteToken();
    } catch (_) {
      // Best-effort FCM deleteToken; server cleanup is tracked below.
    }
    final remaining = <String>[];
    for (final token in tokensToDelete) {
      try {
        final res = await rpcGateway.deletePushToken(token);
        if (res.isFailure) remaining.add(token);
      } catch (_) {
        remaining.add(token);
      }
    }
    await _savePendingDeleteTokens(remaining);
  }

  static const String _pendingDeleteKey = 'jk_pending_push_token_delete_v1';

  Future<List<String>> _loadPendingDeleteTokens() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_pendingDeleteKey) ?? const <String>[];
    } catch (_) {
      return const <String>[];
    }
  }

  Future<void> _savePendingDeleteTokens(List<String> tokens) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (tokens.isEmpty) {
        await prefs.remove(_pendingDeleteKey);
      } else {
        await prefs.setStringList(_pendingDeleteKey, tokens);
      }
    } catch (_) {
      // Ignore prefs errors.
    }
  }

  /// Retries deleting any push tokens whose remote cleanup failed while offline.
  Future<void> flushPendingTokenDeletions() async {
    final pending = await _loadPendingDeleteTokens();
    if (pending.isEmpty) return;
    final remaining = <String>[];
    for (final token in pending) {
      try {
        final res = await rpcGateway.deletePushToken(token);
        if (res.isFailure) remaining.add(token);
      } catch (_) {
        remaining.add(token);
      }
    }
    await _savePendingDeleteTokens(remaining);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _tokenRefreshSub?.cancel();
    await _foregroundMsgSub?.cancel();
    await _openedAppSub?.cancel();
    listenWebNotificationTaps(null);
    await _foregroundMessageController.close();
    _tokenNotifier.dispose();
  }
}

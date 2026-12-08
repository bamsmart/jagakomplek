import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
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
      'payment_verified' || 'payment_submitted' => AppRoute.wargaRiwayatBayar,
      'bill_issued' ||
      'bill_reminder' ||
      'bill_daily_noon_reminder' => AppRoute.wargaTagihan,
      'patrol_reminder' || 'patrol_late' => AppRoute.satpamPatroli,
      'schedule_changed' ||
      'shift_offer' ||
      'shift_started' => AppRoute.satpamJadwal,
      'shift_hijack_reported' => AppRoute.pengurusDashboard,
      'announcement' => AppRoute.wargaPengumuman,
      'complaint' => AppRoute.wargaKeluhan,
      _ => null,
    };
  }
}

/// Manages Firebase Cloud Messaging (Android + Web Push PWA) and local
/// notification channels without requesting `POST_NOTIFICATIONS` on cold start
/// (F6.1–F6.3, F6.6–F6.8).
class PushNotificationService {
  PushNotificationService({
    required this.rpcGateway,
    this.webVapidKey = '',
    FirebaseMessaging? messaging,
    FlutterLocalNotificationsPlugin? localNotifications,
  }) : _messaging = messaging ?? FirebaseMessaging.instance,
       _local = localNotifications ?? FlutterLocalNotificationsPlugin();

  final SupabaseRpcGateway rpcGateway;
  final String webVapidKey;
  final FirebaseMessaging _messaging;
  final FlutterLocalNotificationsPlugin _local;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundMsgSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;
  String? _registeredToken;
  bool _initialized = false;

  static const String notMeActionId = 'not_me';

  String? get registeredToken => _registeredToken;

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
    void Function(AppRoute route)? onNotificationRoute,
    Future<void> Function(String? attendanceId)? onUnauthorizedShiftReported,
  }) async {
    if (_initialized) return;
    _initialized = true;

    if (!kIsWeb) {
      const initSettings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      );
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
        debugPrint('Skip notification launch details check: $err');
      }
    }

    _foregroundMsgSub = FirebaseMessaging.onMessage.listen(_showForeground);
    _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      final route = PushRouteResolver.resolveRoute(msg.data);
      if (route != null && onNotificationRoute != null) {
        onNotificationRoute(route);
      }
    });

    final initialMsg = await _messaging.getInitialMessage();
    if (initialMsg != null && onNotificationRoute != null) {
      final route = PushRouteResolver.resolveRoute(initialMsg.data);
      if (route != null) {
        onNotificationRoute(route);
      }
    }

    _tokenRefreshSub = _messaging.onRegistered.listen((newToken) {
      _registeredToken = newToken;
      unawaited(
        rpcGateway.upsertPushToken(
          token: newToken,
          platform: kIsWeb ? 'web' : 'android',
        ),
      );
    });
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
  }

  Future<void> _showForeground(RemoteMessage message) async {
    if (kIsWeb) return;
    final title =
        message.notification?.title ??
        (message.data['title'] as String?) ??
        'Jaga Komplek';
    final body =
        message.notification?.body ??
        (message.data['body'] as String?) ??
        'Ada pembaruan baru.';
    final channelId = _resolveChannelId(message.data);
    final isEmergency = channelId == PushChannels.darurat;
    final msgType = (message.data['type'] as String? ?? '')
        .trim()
        .toLowerCase();
    final isShiftStarted = msgType == 'shift_started';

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

  /// Requests OS/browser push permission (call from user tap!) and registers
  /// the resulting FCM token in Supabase `push_tokens` (`F6.1`, `F6.3`, `F6.8`).
  Future<AppResult<String>> requestPermissionAndRegister() async {
    try {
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

      if (!kIsWeb) {
        final androidPlugin = _local
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        await androidPlugin?.requestNotificationsPermission();
      }

      final tokenFuture = _messaging.onRegistered.first.timeout(
        const Duration(seconds: 10),
        onTimeout: () => _registeredToken ?? '',
      );
      await _messaging.register(
        vapidKey: kIsWeb && webVapidKey.isNotEmpty ? webVapidKey : null,
      );
      final token = await tokenFuture;
      if (token.isEmpty) {
        return const AppFailure<String>(
          AppException(
            code: 'FCM_TOKEN_EMPTY',
            message:
                'Token notifikasi belum tersedia di browser/perangkat ini.',
          ),
        );
      }

      _registeredToken = token;
      final upsertRes = await rpcGateway.upsertPushToken(
        token: token,
        platform: kIsWeb ? 'web' : 'android',
      );
      if (upsertRes.isFailure) {
        return AppFailure<String>(upsertRes.errorOrNull!);
      }
      return AppSuccess<String>(token);
    } catch (err) {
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

  Future<void> unregisterCurrentToken() async {
    final token = _registeredToken;
    _registeredToken = null;
    if (token != null && token.isNotEmpty) {
      await rpcGateway.deletePushToken(token);
    }
  }

  Future<void> dispose() async {
    await _tokenRefreshSub?.cancel();
    await _foregroundMsgSub?.cancel();
    await _openedAppSub?.cancel();
  }
}

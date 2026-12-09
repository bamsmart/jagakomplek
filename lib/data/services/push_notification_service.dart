import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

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
      'bill_issued' || 'bill_reminder' => AppRoute.wargaTagihan,
      'patrol_reminder' || 'patrol_late' => AppRoute.satpamPatroli,
      'schedule_changed' ||
      'shift_offer' ||
      'shift_started' => AppRoute.satpamJadwal,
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

  String? get registeredToken => _registeredToken;

  /// Initializes Android notification channels & foreground listeners (does NOT
  /// prompt for OS permission yet — call [requestPermissionAndRegister] from a
  /// user tap in settings or post-login prompt per F6.1 & F6.8).
  Future<void> initialize({
    void Function(AppRoute route)? onNotificationRoute,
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
          final payload = response.payload;
          if (payload == null ||
              payload.isEmpty ||
              onNotificationRoute == null) {
            return;
          }
          final route = PushRouteResolver.resolveRoute(<String, dynamic>{
            'type': payload,
          });
          if (route != null) {
            onNotificationRoute(route);
          }
        },
      );
      await _createAndroidChannels();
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
        ),
      ),
      payload: message.data['type'] as String?,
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

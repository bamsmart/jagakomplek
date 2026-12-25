import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';

/// Rings the Android phones of the guard post, guards, and pengurus like an
/// alarm clock when a resident presses SOS.
///
/// The push itself still shows its own notification on the `darurat` channel,
/// so the SOS stays readable after the ringing one times out, and phones on an
/// older app version keep getting it.
final class SosAlarm {
  const SosAlarm._();

  static const String channelId = 'darurat_berdering';

  /// Android keeps repeating the sound until the notification is closed.
  static const int flagInsistent = 4;

  static const Duration ringLimit = Duration(minutes: 5);

  static const _sound = UriAndroidNotificationSound(
    'content://settings/system/alarm_alert',
  );
  static final _vibration = Int64List.fromList(<int>[0, 800, 400, 800, 400]);

  /// A channel's sound cannot change once created, so ringing needs its own
  /// channel instead of reusing `darurat`.
  static final AndroidNotificationChannel channel = AndroidNotificationChannel(
    channelId,
    'SOS berdering',
    description: 'Berdering seperti alarm saat warga menekan tombol darurat',
    importance: Importance.max,
    sound: _sound,
    audioAttributesUsage: AudioAttributesUsage.alarm,
    vibrationPattern: _vibration,
  );

  static final AndroidNotificationDetails details = AndroidNotificationDetails(
    channelId,
    'SOS berdering',
    channelDescription: channel.description,
    importance: Importance.max,
    priority: Priority.max,
    category: AndroidNotificationCategory.alarm,
    visibility: NotificationVisibility.public,
    sound: _sound,
    audioAttributesUsage: AudioAttributesUsage.alarm,
    vibrationPattern: _vibration,
    additionalFlags: Int32List.fromList(<int>[flagInsistent]),
    timeoutAfter: ringLimit.inMilliseconds,
  );

  static String _type(Map<String, dynamic> data) =>
      (data['type'] as String? ?? '').trim().toLowerCase();

  static bool shouldRing(Map<String, dynamic> data) =>
      _type(data) == 'emergency';

  static bool shouldStop(Map<String, dynamic> data) =>
      _type(data) == 'emergency_closed';

  /// Same id for the same alert on every isolate, so closing the alert can
  /// stop the ringing it started.
  static int notificationId(Map<String, dynamic> data) {
    final alertId = (data['alert_id'] as String? ?? '').trim();
    return alertId.codeUnits.fold<int>(
      7,
      (hash, unit) => (hash * 31 + unit) & 0x3fffffff,
    );
  }

  static Future<void> handle(
    FlutterLocalNotificationsPlugin local,
    Map<String, dynamic> data, {
    String? body,
  }) async {
    if (kIsWeb) return;
    try {
      if (shouldRing(data)) {
        await local.show(
          id: notificationId(data),
          title: 'SOS! Ketuk untuk membuka',
          body: body ?? 'Warga menekan tombol darurat. Segera cek lokasi!',
          notificationDetails: NotificationDetails(android: details),
          payload: 'emergency',
        );
      } else if (shouldStop(data)) {
        await local.cancel(id: notificationId(data));
      }
    } catch (err) {
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Skip SOS alarm: $safe');
    }
  }

  /// Entry for the FCM background isolate, where nothing is initialized yet.
  static Future<void> handleInBackground(
    Map<String, dynamic> data, {
    String? body,
  }) async {
    if (kIsWeb || !(shouldRing(data) || shouldStop(data))) return;
    final local = FlutterLocalNotificationsPlugin();
    try {
      DartPluginRegistrant.ensureInitialized();
      await local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_jaga'),
        ),
      );
      // The app may have been updated without being opened since.
      await local
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(channel);
    } catch (err) {
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Skip SOS alarm setup: $safe');
      return;
    }
    await handle(local, data, body: body);
  }
}

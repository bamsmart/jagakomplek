import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/sos_alarm.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const plugin = MethodChannel('dexterous.com/flutter/local_notifications');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(plugin, (call) async {
          calls.add(call);
          return call.method == 'initialize' ? true : null;
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(plugin, null);
  });

  const alert = <String, dynamic>{
    'type': 'emergency',
    'channel': 'darurat',
    'alert_id': '98000000-0000-0000-0000-00000000e001',
  };

  test('SOS berdering dengan nada alarm sampai ditutup', () async {
    await SosAlarm.handleInBackground(alert, body: 'Rumah A-12 menekan SOS');

    final channel =
        calls
                .firstWhere((c) => c.method == 'createNotificationChannel')
                .arguments
            as Map;
    expect(channel['id'], SosAlarm.channelId);
    expect(channel['sound'], 'content://settings/system/alarm_alert');
    expect(channel['audioAttributesUsage'], AudioAttributesUsage.alarm.value);

    final shown = calls.firstWhere((c) => c.method == 'show').arguments as Map;
    final android = shown['platformSpecifics'] as Map;
    expect(shown['body'], 'Rumah A-12 menekan SOS');
    expect(shown['payload'], 'emergency');
    expect(android['channelId'], SosAlarm.channelId);
    expect(android['additionalFlags'], <int>[SosAlarm.flagInsistent]);
    expect(android['timeoutAfter'], 5 * 60 * 1000);
  });

  test('alarm yang ditutup menghentikan bunyi alarm yang sama', () async {
    await SosAlarm.handleInBackground(alert);
    await SosAlarm.handleInBackground(<String, dynamic>{
      ...alert,
      'type': 'emergency_closed',
      'channel': 'umum',
    });
    final shown = calls.firstWhere((c) => c.method == 'show').arguments as Map;
    final cancelled =
        calls.firstWhere((c) => c.method == 'cancel').arguments as Map;
    expect(cancelled['id'], shown['id']);
  });

  test('notifikasi untuk warga lain tidak berdering', () async {
    const neighbor = <String, dynamic>{
      'type': 'emergency_neighbor',
      'channel': 'umum',
    };
    await SosAlarm.handleInBackground(neighbor);
    expect(calls, isEmpty);
    expect(PushRouteResolver.resolveRoute(neighbor), AppRoute.wargaHome);
    expect(
      File('web/firebase-messaging-sw.js').readAsStringSync(),
      contains("case 'emergency_neighbor':"),
    );
  });
}

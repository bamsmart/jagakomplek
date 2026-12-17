import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';

/// Guards the wiring that makes FCM pushes visible on Android and the PWA.
void main() {
  group('Push notification display config', () {
    test('Android small icon is a white drawable used by FCM and local', () {
      const icon = PushNotificationService.androidSmallIcon;
      expect(
        File('android/app/src/main/res/drawable/$icon.xml').existsSync(),
        isTrue,
      );
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(
        manifest,
        contains('com.google.firebase.messaging.default_notification_icon'),
      );
      expect(manifest, contains('@drawable/$icon'));
    });

    test('PWA loads the foreground push helper', () {
      final index = File('web/index.html').readAsStringSync();
      expect(index, contains('push_foreground.js'));
      final helper = File('web/push_foreground.js').readAsStringSync();
      expect(helper, contains('window.jkShowForegroundNotification'));
    });

    test('service worker does not show SDK-displayed pushes twice', () {
      final sw = File('web/firebase-messaging-sw.js').readAsStringSync();
      expect(sw, contains('if (payload.notification) return;'));
    });

    test('send-push sends web pushes as data-only', () {
      final fn = File(
        'supabase/functions/send-push/index.ts',
      ).readAsStringSync();
      expect(fn, contains("target.platform === 'web'"));
      expect(
        fn,
        contains('data: { ...data, title: item.title, body: item.body }'),
      );
    });
  });
}

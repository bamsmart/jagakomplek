/// Non-web builds show foreground pushes through flutter_local_notifications.
void showWebForegroundNotification({
  required String title,
  required String body,
  required Map<String, dynamic> data,
}) {}

/// Only the web build registers a messaging service worker.
Future<bool> ensureWebMessagingServiceWorker() async => true;

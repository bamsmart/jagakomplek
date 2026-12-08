// Firebase Cloud Messaging Web Push Service Worker for Jaga Komplek PWA (F6.8).
// Build-time placeholders are replaced during CI/CD web release build;
// never commit live API keys to version control.
importScripts('https://www.gstatic.com/firebasejs/11.10.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/11.10.0/firebase-messaging-compat.js');

const firebaseConfig = {
  apiKey: '__FIREBASE_WEB_API_KEY__',
  authDomain: '__FIREBASE_AUTH_DOMAIN__',
  projectId: '__FIREBASE_PROJECT_ID__',
  storageBucket: '__FIREBASE_STORAGE_BUCKET__',
  messagingSenderId: '__FIREBASE_MESSAGING_SENDER_ID__',
  appId: '__FIREBASE_WEB_APP_ID__'
};

if (firebaseConfig.apiKey && !firebaseConfig.apiKey.startsWith('__')) {
  firebase.initializeApp(firebaseConfig);
  const messaging = firebase.messaging();

  messaging.onBackgroundMessage(function (payload) {
    const notif = payload.notification || {};
    const data = payload.data || {};
    const title = notif.title || data.title || 'Jaga Komplek';
    const isEmergency = data.channel === 'darurat' || data.type === 'emergency';

    self.registration.showNotification(title, {
      body: notif.body || data.body || 'Ada pembaruan baru dari komplek Anda.',
      icon: '/icons/Icon-192.png',
      badge: '/icons/Icon-192.png',
      requireInteraction: isEmergency,
      tag: data.type || 'jaga-komplek-notif',
      data: data
    });
  });
}

self.addEventListener('notificationclick', function (event) {
  event.notification.close();
  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (clientList) {
      for (const client of clientList) {
        if ('focus' in client) {
          return client.focus();
        }
      }
      if (clients.openWindow) {
        return clients.openWindow('/');
      }
    })
  );
});

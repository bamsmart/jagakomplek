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

function resolveNotificationPath(data) {
  const type = String((data && data.type) || '').trim().toLowerCase();
  const channel = String((data && data.channel) || '').trim().toLowerCase();
  if (type === 'emergency' || channel === 'darurat') return '/warga/darurat';
  switch (type) {
    case 'payment_submitted':
    case 'shift_hijack_reported':
    case 'registration_submitted':
    case 'phone_change_requested':
    case 'patrol_late':
    case 'shift_offer':
      return '/pengurus';
    case 'payment_verified':
      return '/warga/riwayat-bayar';
    case 'bill_issued':
    case 'bill_reminder':
    case 'bill_daily_noon_reminder':
      return '/warga/tagihan';
    case 'patrol_reminder':
      return '/satpam/patroli';
    case 'schedule_changed':
    case 'shift_started':
    case 'shift_assigned':
      return '/satpam/jadwal';
    case 'registration_approved':
      return '/warga';
    case 'registration_rejected':
      return '/warga/menunggu';
    case 'rating_reminder':
      return '/warga/rating';
    case 'announcement':
      return '/warga/pengumuman';
    case 'complaint':
      return '/warga/keluhan';
    default:
      return '/';
  }
}

if (firebaseConfig.apiKey && !firebaseConfig.apiKey.startsWith('__')) {
  firebase.initializeApp(firebaseConfig);
  const messaging = firebase.messaging();

  messaging.onBackgroundMessage(function (payload) {
    // A message with a `notification` block is already shown by the Firebase
    // SDK; showing it again here doubled every push. `send-push` sends web
    // pushes as data-only so this worker shows them and routes the tap.
    if (payload.notification) return;
    const notif = {};
    const data = payload.data || {};
    const title = notif.title || data.title || 'Jaga Komplek';
    const isEmergency = data.channel === 'darurat' || data.type === 'emergency';

    self.registration.showNotification(title, {
      body: notif.body || data.body || 'Ada pembaruan baru dari komplek Anda.',
      icon: '/icons/Icon-192.png',
      badge: '/icons/Icon-192.png',
      requireInteraction: isEmergency,
      tag: data.outbox_id || data.type || 'jaga-komplek-notif',
      data: data
    });
  });
}

self.addEventListener('notificationclick', function (event) {
  event.notification.close();
  const targetPath = resolveNotificationPath(event.notification.data || {});
  const targetUrl = new URL(targetPath, self.location.origin).href;

  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (clientList) {
      for (const client of clientList) {
        if ('focus' in client) {
          if ('navigate' in client && targetPath !== '/') {
            return client.navigate(targetUrl).then(function (navigated) {
              return navigated ? navigated.focus() : client.focus();
            }).catch(function () {
              return client.focus();
            });
          }
          return client.focus();
        }
      }
      if (clients.openWindow) {
        return clients.openWindow(targetUrl);
      }
    })
  );
});

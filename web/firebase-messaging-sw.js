// Firebase Cloud Messaging Web Push Service Worker for Jaga Komplek PWA (F6.8).
importScripts('https://www.gstatic.com/firebasejs/11.10.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/11.10.0/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyAFuqHLmO8bFNKWnWFHOSpeqoRM33WBRVg',
  authDomain: 'jagakomplek.firebaseapp.com',
  projectId: 'jagakomplek',
  storageBucket: 'jagakomplek.firebasestorage.app',
  messagingSenderId: '290242068139',
  appId: '1:290242068139:web:d673a6857730a9462841ee'
});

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

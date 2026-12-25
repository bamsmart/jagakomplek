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
    case 'payment_verified':
    case 'payment_dispute_decided':
    case 'committee_payment_recorded':
    case 'committee_payment_reversed':
    case 'payment_superseded_by_cash':
    case 'payment_superseded_by_committee':
    case 'house_credit_added':
      return '/warga/riwayat-bayar';
    case 'payment_submitted':
    case 'shift_hijack_reported':
    case 'registration_submitted':
    case 'phone_change_requested':
    case 'committee_join_request':
    case 'committee_joined':
    case 'committee_join_approved':
    case 'guard_link_pending':
    case 'check_in_permit_requested':
    case 'check_in_fake_gps':
    case 'check_in_point_changed':
    case 'check_in_selfie_review':
    case 'owner_claim':
    case 'committee_handover_offer':
    case 'committee_handover_accepted':
    case 'committee_handover_rejected':
    case 'committee_handover_cancelled':
    case 'committee_handover_ready':
    case 'committee_handover_transfer_recorded':
    case 'committee_handover_variance':
    case 'committee_handover_completed':
    case 'committee_removal_requested':
    case 'committee_removal_approved':
    case 'committee_removal_scheduled':
    case 'committee_removal_cancelled':
    case 'committee_resigned':
    case 'committee_account_deleted':
    case 'committee_access_changed':
    case 'finance_approval_decided':
    case 'weekly_finance_summary':
    case 'bank_account_change':
    case 'opening_balance_changed':
    case 'legacy_setup_locked':
    case 'config_changed':
    case 'complex_link_changed':
    case 'pin_throttled':
    case 'complaint_submitted':
    case 'complaint_reopened':
    case 'content_reported':
    case 'cash_advance_requested':
    case 'patrol_dispute':
    case 'payment_dispute':
    case 'shift_leave':
    case 'finance_approval':
    case 'expense_second_approval':
    case 'house_watch_unchecked':
    case 'legacy_dispute_submitted':
    case 'emergency_needs_confirmation':
      return '/pengurus';
    case 'bill_issued':
    case 'bill_reminder':
    case 'bill_daily_noon_reminder':
    case 'legacy_bill_adjusted':
    case 'legacy_dispute_decided':
    case 'revision_limit_reset':
      return '/warga/tagihan';
    case 'patrol_reminder':
    case 'patrol_late':
      return '/satpam/patroli';
    case 'schedule_changed':
    case 'shift_offer':
    case 'shift_started':
    case 'shift_assigned':
    case 'shift_offer_claimed':
      return '/satpam/jadwal';
    case 'guard_link_approved':
    case 'check_in_point_info':
    case 'check_in_permit_decided':
      return '/satpam/masuk-shift';
    case 'emergency_closed':
      return '/warga/darurat';
    case 'emergency_neighbor':
    case 'committee_join_rejected':
    case 'committee_removed':
    case 'registration_approved':
    case 'tenant_registration_approved':
    case 'tenant_registration_rejected':
      return '/warga';
    case 'registration_received':
    case 'house_member_removed':
    case 'registration_rejected':
      return '/warga/menunggu';
    case 'schedule_ending':
      return '/pengurus/satpam/terbitkan-jadwal';
    case 'rating_reminder':
      return '/warga/rating';
    case 'announcement':
      return '/warga/pengumuman';
    case 'complaint':
    case 'complaint_resolved':
      return '/warga/keluhan';
    case 'complaint_assigned':
      return '/satpam/tugas-keluhan';
    case 'house_watch':
      return '/satpam/rumah-titipan';
    case 'house_watch_summary':
    case 'house_watch_issue':
    case 'house_watch_ended':
      return '/warga/titip-rumah';
    case 'patrol_dispute_decided':
      return '/satpam/riwayat-patroli';
    case 'extra_activity_decided':
      return '/satpam/aktivitas';
    case 'cash_advance_approved':
    case 'cash_advance_rejected':
      return '/satpam/kasbon';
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
      vibrate: isEmergency ? [800, 300, 800, 300, 800, 300, 800, 300, 800] : [200],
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
              // This worker has its own scope, so it never controls the app
              // page and navigate() is refused. Ask the page to open the
              // right screen instead (see push_foreground.js).
              client.postMessage({
                type: 'jk-notification-tap',
                path: targetPath,
                data: event.notification.data || {}
              });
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

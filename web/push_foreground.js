// Shows an FCM push that arrives while the Jaga Komplek PWA tab is open.
// FCM only hands such messages to the page (onMessage); the browser shows
// nothing by itself. Displaying through the messaging service worker keeps
// the tap handling (`notificationclick` in firebase-messaging-sw.js) in one
// place.
(function () {
  'use strict';

  function findMessagingRegistration() {
    if (!('serviceWorker' in navigator)) return Promise.resolve(null);
    return navigator.serviceWorker.getRegistrations().then(function (regs) {
      for (var i = 0; i < regs.length; i++) {
        var sw = regs[i].active || regs[i].waiting || regs[i].installing;
        if (sw && /firebase-messaging-sw\.js/.test(sw.scriptURL)) {
          return regs[i];
        }
      }
      return null;
    });
  }

  window.jkShowForegroundNotification = function (title, body, dataJson) {
    if (typeof Notification === 'undefined' ||
        Notification.permission !== 'granted') {
      return Promise.resolve(false);
    }
    var data = {};
    try {
      data = JSON.parse(dataJson || '{}') || {};
    } catch (_) {
      data = {};
    }
    var isEmergency = data.channel === 'darurat' || data.type === 'emergency';
    var options = {
      body: body || 'Ada pembaruan baru dari komplek Anda.',
      icon: '/icons/Icon-192.png',
      badge: '/icons/Icon-192.png',
      requireInteraction: isEmergency,
      vibrate: isEmergency ? [800, 300, 800, 300, 800, 300, 800, 300, 800] : [200],
      tag: data.outbox_id || data.type || 'jaga-komplek-notif',
      data: data
    };
    return findMessagingRegistration().then(function (reg) {
      if (reg) {
        return reg.showNotification(title || 'Jaga Komplek', options)
          .then(function () { return true; });
      }
      // No service worker yet: a plain page notification still informs the
      // user, though tapping it only focuses this tab.
      new Notification(title || 'Jaga Komplek', options);
      return true;
    }).catch(function () {
      return false;
    });
  };

  // A tapped notification while the app is already open: the worker cannot
  // navigate this page, so it sends the target here. The app routes in place
  // when it is running (jkOnNotificationTap); otherwise the page is loaded.
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.addEventListener('message', function (event) {
      var msg = event.data;
      if (!msg || msg.type !== 'jk-notification-tap') return;
      if (typeof window.jkOnNotificationTap === 'function') {
        window.jkOnNotificationTap(JSON.stringify(msg.data || {}));
        return;
      }
      var path = String(msg.path || '/');
      if (path.charAt(0) === '/' && path.charAt(1) !== '/') {
        window.location.assign(path);
      }
    });
    if (navigator.serviceWorker.startMessages) {
      navigator.serviceWorker.startMessages();
    }
  }

  // Firebase registers its messaging worker inside getToken() and then asks
  // the push manager to subscribe. On a first visit (or right after an app
  // update) that worker is still installing, so Chrome answers "Subscription
  // failed - no active Service Worker" and activation fails. Register it here
  // with the same URL and scope Firebase uses, and wait until it is active,
  // so getToken() finds a ready worker.
  var FCM_SW_URL = '/firebase-messaging-sw.js';
  var FCM_SW_SCOPE = '/firebase-cloud-messaging-push-scope';

  function waitUntilActive(reg, timeoutMs) {
    if (reg.active) return Promise.resolve(true);
    var sw = reg.installing || reg.waiting;
    if (!sw) return Promise.resolve(!!reg.active);
    return new Promise(function (resolve) {
      var done = false;
      function finish(ok) {
        if (done) return;
        done = true;
        sw.removeEventListener('statechange', onChange);
        resolve(ok);
      }
      function onChange() {
        if (sw.state === 'activated') finish(true);
        if (sw.state === 'redundant') finish(false);
      }
      sw.addEventListener('statechange', onChange);
      setTimeout(function () { finish(!!reg.active); }, timeoutMs);
    });
  }

  window.jkEnsureMessagingServiceWorker = function () {
    if (!('serviceWorker' in navigator)) return Promise.resolve(false);
    return navigator.serviceWorker
      .register(FCM_SW_URL, { scope: FCM_SW_SCOPE })
      .then(function (reg) { return waitUntilActive(reg, 10000); })
      .catch(function (e) {
        console.warn('Service worker notifikasi gagal dipasang:', e);
        return false;
      });
  };
})();

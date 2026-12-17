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
})();

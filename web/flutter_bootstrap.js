// Custom Flutter web bootstrap (Jaga Komplek).
//
// Why custom:
// - The engine starts right away. The default bootstrap first waits (up to
//   4 s) for the service worker, whose install downloads main.dart.js a
//   second time; on low-spec phones that doubled the first load.
// - The service worker is registered after the first frame, so offline
//   caching still works without competing with startup.
// - A watchdog turns a stuck load (white page) into a message with
//   "Muat ulang" and "Bersihkan data sementara" buttons.
{{flutter_js}}
{{flutter_build_config}}

(function () {
  var splash = document.getElementById('jk-splash');
  var msg = document.getElementById('jk-msg');
  var firstFrame = false;

  function setMsg(text) {
    if (msg) msg.textContent = text;
  }

  function hideSplash() {
    if (!splash) return;
    splash.classList.add('jk-hide');
    setTimeout(function () {
      if (splash && splash.parentNode) splash.parentNode.removeChild(splash);
      splash = null;
    }, 300);
  }

  function showStuck(text) {
    if (!splash || firstFrame) return;
    splash.classList.add('jk-stuck');
    setMsg(text);
  }

  function clearAndReload() {
    var jobs = [];
    try {
      if ('serviceWorker' in navigator) {
        jobs.push(navigator.serviceWorker.getRegistrations().then(function (regs) {
          return Promise.all(regs.map(function (r) { return r.unregister(); }));
        }));
      }
      if (window.caches && caches.keys) {
        jobs.push(caches.keys().then(function (keys) {
          return Promise.all(keys.map(function (k) { return caches.delete(k); }));
        }));
      }
    } catch (e) { /* ignore */ }
    // Login and offline queue live in localStorage/IndexedDB and are kept.
    Promise.all(jobs).catch(function () {}).then(function () {
      window.location.reload();
    });
  }

  // Files under assets/ and canvaskit/ keep their name between builds, and an
  // earlier release let browsers keep them for a year without asking. Always
  // check them with the server (an empty 304 when unchanged), so a new icon or
  // font is never drawn from an old file.
  var nativeFetch = window.fetch;
  function isBuildFile(url) {
    try {
      var u = new URL(url, document.baseURI);
      return u.origin === window.location.origin &&
        /^\/(assets|canvaskit)\//.test(u.pathname);
    } catch (e) {
      return false;
    }
  }
  window.fetch = function (input, init) {
    if (typeof input === 'string' && isBuildFile(input) && !(init && init.cache)) {
      init = Object.assign({}, init, { cache: 'no-cache' });
    }
    return nativeFetch.call(window, input, init);
  };

  // The service worker may have stored such an old file as if it were new.
  // Drop the stored assets once; they are fetched again as they are used.
  function dropOldAssets() {
    var flag = 'jk-assets-checked';
    try {
      if (!window.caches || !navigator.onLine || localStorage.getItem(flag)) {
        return Promise.resolve();
      }
    } catch (e) {
      return Promise.resolve();
    }
    return caches.open('flutter-app-cache').then(function (cache) {
      return cache.keys().then(function (keys) {
        return Promise.all(keys.filter(function (k) { return isBuildFile(k.url); })
          .map(function (k) { return cache.delete(k); }));
      });
    }).then(function () { localStorage.setItem(flag, '1'); })
      .catch(function (e) { console.warn('Cache aset lama gagal dibersihkan:', e); });
  }

  var reloadBtn = document.getElementById('jk-reload');
  var resetBtn = document.getElementById('jk-reset');
  if (reloadBtn) reloadBtn.onclick = function () { window.location.reload(); };
  if (resetBtn) resetBtn.onclick = clearAndReload;

  window.addEventListener('flutter-first-frame', function () {
    firstFrame = true;
    hideSplash();
    registerServiceWorker();
  });

  // Slow networks: reassure first, then offer recovery.
  setTimeout(function () {
    if (!firstFrame) setMsg('Masih memuat. Sinyal lambat, mohon tunggu sebentar…');
  }, 8000);
  setTimeout(function () {
    showStuck('Aplikasi belum terbuka. Coba muat ulang. Jika tetap putih, bersihkan data sementara (akun tetap masuk).');
  }, 30000);

  function registerServiceWorker() {
    if (!('serviceWorker' in navigator)) return;
    var version = {{flutter_service_worker_version}};
    // A page that was already controlled by an older service worker is
    // running the previous build. When the new worker takes over, ask the
    // user to reload instead of leaving them on the old version until the
    // installed PWA happens to be closed.
    var hadController = !!navigator.serviceWorker.controller;
    var updateReady = false;
    navigator.serviceWorker.addEventListener('controllerchange', function () {
      if (hadController) {
        updateReady = true;
        showUpdateBanner();
      }
      hadController = true;
    });
    // If the new build is ready and the app was away 5+ minutes, reload on
    // return without waiting for a tap. A quick switch to WhatsApp mid-form
    // never reloads, so what the user typed is kept.
    var hiddenAt = 0;
    document.addEventListener('visibilitychange', function () {
      if (document.visibilityState === 'hidden') {
        hiddenAt = Date.now();
      } else if (updateReady && hiddenAt && Date.now() - hiddenAt >= 5 * 60 * 1000) {
        window.location.reload();
      }
    });
    var register = function () {
      navigator.serviceWorker
        .register('flutter_service_worker.js?v=' + version)
        .then(function (reg) {
          // An installed PWA can stay open for days: look for a new deploy
          // when it comes back to the foreground and every 30 minutes.
          var check = function () { reg.update().catch(function () {}); };
          document.addEventListener('visibilitychange', function () {
            if (document.visibilityState === 'visible') check();
          });
          setInterval(check, 30 * 60 * 1000);
        })
        .catch(function (e) { console.warn('Service worker gagal dipasang:', e); });
    };
    if ('requestIdleCallback' in window) {
      window.requestIdleCallback(register, { timeout: 5000 });
    } else {
      setTimeout(register, 3000);
    }
  }

  function showUpdateBanner() {
    if (document.getElementById('jk-update')) return;
    var bar = document.createElement('div');
    bar.id = 'jk-update';
    bar.setAttribute('role', 'status');
    bar.style.cssText = 'position:fixed;left:50%;bottom:calc(16px + env(safe-area-inset-bottom));' +
      'transform:translateX(-50%);z-index:2147483647;display:flex;gap:12px;align-items:center;' +
      'max-width:calc(100% - 32px);padding:10px 12px 10px 16px;border-radius:12px;' +
      'background:#1f2933;color:#fff;font:500 14px/1.35 system-ui,-apple-system,Roboto,sans-serif;' +
      'box-shadow:0 6px 24px rgba(0,0,0,.25)';
    var text = document.createElement('span');
    text.textContent = 'Versi baru aplikasi tersedia.';
    var btn = document.createElement('button');
    btn.type = 'button';
    btn.textContent = 'Muat ulang';
    btn.style.cssText = 'border:0;border-radius:8px;padding:8px 14px;background:#fff;color:#1f2933;' +
      'font:600 14px system-ui,-apple-system,Roboto,sans-serif;cursor:pointer;white-space:nowrap';
    btn.onclick = function () { window.location.reload(); };
    bar.appendChild(text);
    bar.appendChild(btn);
    document.body.appendChild(bar);
  }

  // Low-memory phones: keep the engine lean.
  var lowEnd = (navigator.deviceMemory && navigator.deviceMemory <= 2) ||
    (navigator.hardwareConcurrency && navigator.hardwareConcurrency <= 4);

  var config = {};
  // WebGL that is missing or blocklisted on cheap GPUs causes a white canvas
  // or flicker; draw with the CPU instead (slower, but stable).
  try {
    var canvas = document.createElement('canvas');
    var gl = canvas.getContext('webgl2') || canvas.getContext('webgl');
    if (!gl) config.canvasKitForceCpuOnly = true;
  } catch (e) {
    config.canvasKitForceCpuOnly = true;
  }
  if (lowEnd) {
    // Fewer offscreen canvases means less GPU memory on 2-3 GB phones.
    config.canvasKitMaximumSurfaces = 4;
  }

  function startApp() {
    try {
      _flutter.loader.load({
        config: config,
        onEntrypointLoaded: function (engineInitializer) {
          setMsg('Menyiapkan tampilan…');
          return engineInitializer.initializeEngine(config).then(function (appRunner) {
            return appRunner.runApp();
          });
        },
      }).catch(function (e) {
        console.error(e);
        showStuck('Aplikasi gagal dimuat. Periksa sinyal lalu muat ulang.');
      });
    } catch (e) {
      console.error(e);
      showStuck('Browser ini belum didukung. Perbarui browser lalu muat ulang.');
    }
  }
  dropOldAssets().then(startApp);
})();

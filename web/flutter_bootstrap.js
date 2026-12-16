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
    var register = function () {
      navigator.serviceWorker
        .register('flutter_service_worker.js?v=' + version)
        .catch(function (e) { console.warn('Service worker gagal dipasang:', e); });
    };
    if ('requestIdleCallback' in window) {
      window.requestIdleCallback(register, { timeout: 5000 });
    } else {
      setTimeout(register, 3000);
    }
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
})();

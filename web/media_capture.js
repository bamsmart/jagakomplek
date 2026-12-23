// Web/PWA camera capture & canvas JPEG compression for Jaga Komplek (F3.4 / P1.2 / F5.3).
// Re-encoding through <canvas> compresses patrol photos (~70 KB) and strips camera EXIF.
(function () {
  'use strict';

  function compressImageSourceToJpegBytes(source, srcWidth, srcHeight, maxDim, quality) {
    return new Promise(function (resolve, reject) {
      var scale = 1;
      var longest = Math.max(srcWidth, srcHeight);
      if (longest > maxDim && maxDim > 0) {
        scale = maxDim / longest;
      }
      var targetW = Math.max(1, Math.round(srcWidth * scale));
      var targetH = Math.max(1, Math.round(srcHeight * scale));
      var canvas = document.createElement('canvas');
      canvas.width = targetW;
      canvas.height = targetH;
      var ctx = canvas.getContext('2d');
      if (!ctx) {
        reject(new Error('Canvas tidak tersedia di browser ini.'));
        return;
      }
      ctx.drawImage(source, 0, 0, targetW, targetH);
      canvas.toBlob(
        function (blob) {
          if (!blob) {
            reject(new Error('Gagal memproses hasil foto.'));
            return;
          }
          blob.arrayBuffer().then(
            function (buf) { resolve(new Uint8Array(buf)); },
            function (err) { reject(err); }
          );
        },
        'image/jpeg',
        Math.min(0.95, Math.max(0.35, (quality || 75) / 100))
      );
    });
  }

  function pickViaFileInput(captureMode, maxDim, quality) {
    return new Promise(function (resolve, reject) {
      var input = document.createElement('input');
      input.type = 'file';
      input.accept = 'image/*';
      if (captureMode) {
        input.setAttribute('capture', captureMode);
      }
      input.style.display = 'none';
      document.body.appendChild(input);

      var settled = false;
      function cleanup() {
        if (input.parentNode) {
          input.parentNode.removeChild(input);
        }
      }

      input.addEventListener('cancel', function () {
        if (settled) return;
        settled = true;
        cleanup();
        resolve(null);
      });

      input.addEventListener('change', function () {
        if (settled) return;
        settled = true;
        var file = input.files && input.files[0];
        cleanup();
        if (!file) {
          resolve(null);
          return;
        }
        var url = URL.createObjectURL(file);
        var img = new Image();
        img.onload = function () {
          URL.revokeObjectURL(url);
          compressImageSourceToJpegBytes(
            img,
            img.naturalWidth || img.width,
            img.naturalHeight || img.height,
            maxDim,
            quality
          ).then(resolve, reject);
        };
        img.onerror = function () {
          URL.revokeObjectURL(url);
          reject(new Error('Gagal membaca file gambar.'));
        };
        img.src = url;
      });

      input.click();
    });
  }

  function captureWithGetUserMedia(preferFront, maxDim, quality) {
    var facing = preferFront ? 'user' : 'environment';
    return navigator.mediaDevices
      .getUserMedia({
        video: {
          facingMode: { ideal: facing },
          width: { ideal: 1280 },
          height: { ideal: 960 }
        },
        audio: false
      })
      .then(function (stream) {
        return new Promise(function (resolve, reject) {
          var overlay = document.createElement('div');
          overlay.style.cssText =
            'position:fixed;inset:0;z-index:999999;background:#0C1411;display:flex;' +
            'flex-direction:column;align-items:center;justify-content:space-between;' +
            'padding:16px;box-sizing:border-box;font-family:system-ui,sans-serif;';

          var header = document.createElement('div');
          header.style.cssText =
            'width:100%;max-width:520px;display:flex;justify-content:space-between;' +
            'align-items:center;color:#fff;font-size:15px;font-weight:600;';
          header.textContent = preferFront ? 'Ambil Selfie di Pos' : 'Ambil Foto Patroli';

          var cancelBtn = document.createElement('button');
          cancelBtn.type = 'button';
          cancelBtn.textContent = 'Batal';
          cancelBtn.style.cssText =
            'background:rgba(255,255,255,0.14);color:#fff;border:none;border-radius:10px;' +
            'padding:8px 14px;font-size:14px;font-weight:600;cursor:pointer;';
          header.appendChild(cancelBtn);

          var video = document.createElement('video');
          video.setAttribute('playsinline', '');
          video.muted = true;
          video.autoplay = true;
          video.srcObject = stream;
          video.style.cssText =
            'width:100%;max-width:520px;max-height:70vh;border-radius:16px;' +
            'object-fit:cover;background:#000;';

          var shutterBtn = document.createElement('button');
          shutterBtn.type = 'button';
          shutterBtn.textContent = 'Ambil Foto';
          shutterBtn.style.cssText =
            'width:100%;max-width:320px;height:52px;border:none;border-radius:14px;' +
            'background:#1B5E47;color:#fff;font-size:16px;font-weight:700;cursor:pointer;';

          overlay.appendChild(header);
          overlay.appendChild(video);
          overlay.appendChild(shutterBtn);
          document.body.appendChild(overlay);

          var settled = false;

          function stopAndClose() {
            try {
              stream.getTracks().forEach(function (t) { t.stop(); });
            } catch (_) {}
            if (overlay.parentNode) {
              overlay.parentNode.removeChild(overlay);
            }
          }

          function finishResolve(value) {
            if (settled) return;
            settled = true;
            stopAndClose();
            resolve(value);
          }

          function finishReject(err) {
            if (settled) return;
            settled = true;
            stopAndClose();
            reject(err);
          }

          cancelBtn.addEventListener('click', function () {
            finishResolve(null);
          });

          shutterBtn.addEventListener('click', function () {
            if (settled || shutterBtn.disabled) return;
            if (!video.videoWidth || !video.videoHeight) {
              return;
            }
            shutterBtn.disabled = true;
            shutterBtn.textContent = 'Memproses...';
            var w = video.videoWidth;
            var h = video.videoHeight;
            compressImageSourceToJpegBytes(video, w, h, maxDim, quality).then(
              finishResolve,
              finishReject
            );
          });
        });
      });
  }

  window.jagaKomplekCapturePhoto = function (preferFront, maxDim, quality) {
    if (navigator.mediaDevices && typeof navigator.mediaDevices.getUserMedia === 'function') {
      return captureWithGetUserMedia(!!preferFront, maxDim || 1024, quality || 70).catch(
        function (err) {
          if (err && (err.name === 'NotAllowedError' || err.name === 'PermissionDeniedError')) {
            throw new Error('Izin kamera ditolak. Izinkan kamera di pengaturan browser lalu coba lagi.');
          }
          // Selfie absen: pemilih berkas bisa mengambil foto lama, jadi tidak dipakai.
          if (preferFront) {
            throw new Error('Kamera depan tidak bisa dibuka. Tutup aplikasi lain yang memakai kamera, atau pakai aplikasi Android.');
          }
          // Fallback to native HTML5 camera capture input (useful on some iOS Safari builds).
          return pickViaFileInput('environment', maxDim || 1024, quality || 70);
        }
      );
    }
    if (preferFront) {
      return Promise.reject(new Error('Browser ini tidak mendukung kamera langsung. Pakai Chrome terbaru atau aplikasi Android.'));
    }
    return pickViaFileInput('environment', maxDim || 1024, quality || 70);
  };

  window.jagaKomplekPickImage = function (maxDim, quality) {
    return pickViaFileInput(null, maxDim || 1600, quality || 82);
  };

  window.jagaKomplekDownloadBytes = function (bytes, fileName, mimeType) {
    try {
      var blob = new Blob([bytes], { type: mimeType || 'application/octet-stream' });
      var url = URL.createObjectURL(blob);
      var anchor = document.createElement('a');
      anchor.href = url;
      anchor.download = fileName || 'download.bin';
      anchor.style.display = 'none';
      document.body.appendChild(anchor);
      anchor.click();
      setTimeout(function () {
        URL.revokeObjectURL(url);
        if (anchor.parentNode) {
          anchor.parentNode.removeChild(anchor);
        }
      }, 1500);
      return true;
    } catch (_) {
      return false;
    }
  };

  window.jagaKomplekPickFileBytes = function (accept) {
    return new Promise(function (resolve) {
      var input = document.createElement('input');
      input.type = 'file';
      if (accept) input.accept = accept;
      input.style.display = 'none';
      document.body.appendChild(input);
      var settled = false;
      function done(value) {
        if (settled) return;
        settled = true;
        if (input.parentNode) input.parentNode.removeChild(input);
        resolve(value);
      }
      input.addEventListener('change', function () {
        var file = input.files && input.files[0];
        if (!file) {
          done(null);
          return;
        }
        var reader = new FileReader();
        reader.onload = function () {
          done(new Uint8Array(reader.result));
        };
        reader.onerror = function () {
          done(null);
        };
        reader.readAsArrayBuffer(file);
      });
      input.addEventListener('cancel', function () {
        done(null);
      });
      input.click();
    });
  };
})();

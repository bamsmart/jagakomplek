# Tasklist Go-Live: Supabase + Firebase Auth + FCM

Versi: 14 Desember 2026 · Status: sedang dikerjakan (migrasi 0001–0040, F1.2–F1.8, F2–F7, CI F9.2–F9.6, F10.1/F10.6–F10.13 selesai di repo; tersisa provisioning konsol 🙋 BAMS, sinkronisasi sisa aksi lokal di `docs/tasklist.md`, & uji perangkat/pilot)
Acuan: `README.md`, `docs/tasklist.md`, `docs/status-sinkron-server.md`,
`docs/panduan-tahap0-akun.md`, `supabase/migrations/0001–0040`.

Dokumen ini memecah langkah dari **mode demo** (data di memori HP) sampai **aplikasi
nyata di Play Store dan PWA**, dengan database Supabase, login Firebase Auth, dan
notifikasi FCM. Urutannya sudah memperhitungkan ketergantungan antar-tugas.

**Tanda**

| Tanda | Arti |
|---|---|
| `[ ]` / `[~]` / `[x]` | belum / sedang / selesai |
| 🙋 **BAMS** | perlu tangan Bams (akun, kunci, pembayaran, keputusan). Developer tidak bisa mengerjakannya sendiri. |
| **P0 / P1 / P2** | P0 wajib sebelum pilot, P1 wajib sebelum dibuka ke semua warga, P2 boleh setelah pilot |
| Estimasi | hari kerja untuk 1 developer (sudah termasuk tes), bukan hari kalender |
| ✅ Selesai bila | kriteria penerimaan: tugas dianggap selesai hanya kalau semua butir ini terbukti |

---

## 0. Ringkasan dan keputusan arsitektur

### 0.1 Gambaran besar

```
 HP warga/pengurus (Android, PWA)        HP pos satpam (Android)
   Firebase Auth: Google                    Firebase Auth: Anonymous (dipasangkan via QR)
          │  ID token (JWT, klaim role=authenticated, sub = Firebase UID)
          ▼
 Supabase (SATU proyek untuk semua komplek, region Singapura)
   • Postgres + RLS per complex_id   (cek identitas pakai auth.jwt()->>'sub')
   • Storage: foto patroli, selfie, bukti bayar, nota, keluhan
   • Edge Functions: set-klaim Firebase, kirim FCM, arsip foto ke Drive, cek kuota
   • pg_cron + pg_net: tagihan tgl 1, cek ronde telat, pengingat, retensi foto
          │
          ├──► FCM HTTP v1 ──► Android (firebase_messaging + flutter_local_notifications)
          │                └─► Web push PWA (iPhone iOS 16.4+ yang sudah "Tambahkan ke Layar Utama")
          └──► Google Drive komplek: arsip foto > 30 hari, backup harian
 GitHub Actions: CI, deploy migrasi & Edge Functions, build APK/AAB/PWA, backup harian
 Cloudflare Pages: PWA warga + web admin
```

### 0.2 Login dengan Firebase Auth (pilihan Bams) dan dampaknya

Supabase mendukung Firebase Auth sebagai **third-party auth**: aplikasi login ke
Firebase, lalu ID token Firebase dikirim ke Supabase dan dipakai RLS. Konsekuensi
teknis yang harus dikerjakan (sudah masuk ke tasklist di bawah):

1. **Klaim `role: "authenticated"` wajib ada di token.** Token Firebase bawaan tidak
   punya klaim ini, jadi Supabase menganggapnya `anon` dan semua RLS menolak.
   - Cara di dokumentasi Supabase (Cloud Functions *blocking*/`onCreate`) butuh
     **paket Blaze (kartu kredit)** karena Cloud Functions tidak tersedia di paket
     gratis Spark.
   - **Rekomendasi (tetap Rp0):** Edge Function Supabase `firebase-set-claims`
     memverifikasi ID token Firebase, lalu memasang custom claim lewat Identity
     Toolkit REST API memakai service account. Aplikasi lalu memuat ulang token
     (`getIdToken(true)`). Satu kali per akun baru.
2. **`auth.uid()` tidak bisa dipakai.** Fungsi ini mengubah `sub` ke UUID, padahal UID
   Firebase bukan UUID (28 karakter). Semua migrasi kita (0002, 0005) memakai
   `auth.uid()` dan kolom `auth_uid UUID`. Perlu migrasi `0006`: kolom jadi `TEXT`
   dan semua pengecekan memakai `(select auth.jwt()->>'sub')`.
3. **Fitur Supabase Auth tidak dipakai** (sesi, reset password, Google provider di
   Supabase). Klien Supabase diinisialisasi dengan callback `accessToken` yang
   mengembalikan ID token Firebase.
4. Paket gratis Firebase (Spark): login Google & Anonymous gratis; FCM gratis.
   **Login nomor HP (SMS) tidak tersedia** di Spark, sesuai prinsip tanpa SMS OTP.

**Perbandingan singkat** (untuk catatan, rencana tetap Firebase):

| Aspek | Firebase Auth (dipilih) | Supabase Google Auth (alternatif) |
|---|---|---|
| Bagian yang harus dirawat | 2 sistem + Edge Function klaim | 1 sistem |
| Migrasi skema | perlu 0006 (UID teks) | tidak perlu, skema sekarang langsung jalan |
| Login HP pos tanpa akun Google | **Anonymous Auth** gratis, rapi | perlu trik (akun teknis/anonymous Supabase) |
| Satu SDK dengan FCM | ya (Firebase sudah dipakai untuk notifikasi) | FCM tetap butuh Firebase terpisah |
| Kuota gratis | 50.000 MAU (Spark) | 50.000 MAU (Free) |
| Risiko | klaim lupa terpasang → user "anon"; token 1 jam harus disegarkan | lebih sedikit bagian bergerak |

### 0.3 Strategi foto

- Semua foto masuk **Supabase Storage** (bucket privat) dengan path
  `{complex_id}/{jenis}/{yyyy}/{mm}/{uuid}.jpg`, dikompres di HP (patroli ~70 KB,
  bukti/nota maks 300 KB). Kuota gratis 1 GB untuk semua komplek.
- Foto patroli & selfie > 30 hari **dipindah ke Google Drive komplek** oleh tugas
  terjadwal, metadata (waktu, GPS, hash) tetap di database; dihapus total setelah
  3 bulan. Bukti bayar, nota, keluhan tetap di Supabase (permanen).
- Penting: **service account Google tidak punya kuota Drive** dan tidak bisa
  menyimpan file di "My Drive" akun Gmail biasa. Jadi arsip ke Drive memakai
  **OAuth refresh token akun Google komplek** (izin sekali oleh pengurus), bukan
  service account.
- Rencana jangka panjang (P2/P3): tabel **direktori komplek** di server pusat
  (`kode komplek → URL server + publishable key`) supaya komplek besar bisa pindah ke
  server sendiri tanpa ganti aplikasi.

### 0.4 Batas paket gratis yang memengaruhi desain

| Layanan | Batas gratis | Dampak |
|---|---|---|
| Supabase DB | 500 MB, 2 proyek aktif | index & arsip data > 2 tahun |
| Supabase Storage | 1 GB, file maks 50 MB | arsip foto ke Drive tiap bulan |
| Supabase egress | 5 GB (+5 GB cache) | thumbnail kecil, signed URL dengan cache |
| Edge Functions | 500.000 panggilan/bulan | kirim FCM berkelompok |
| Realtime | 200 koneksi serentak | hanya layar yang butuh (darurat, satpam bertugas) |
| **Pause** | proyek di-pause setelah 1 minggu tidak aktif | ping terjadwal selama masa uji |
| **Backup** | tidak ada backup otomatis | backup harian sendiri (GitHub Actions → Drive) |
| Firebase Spark | Auth 50K MAU, FCM gratis, **tanpa Cloud Functions** | logika server di Supabase Edge Functions |

---

## 1. Peta urutan dan jalur kritis

```
F0 Akun & kunci (BAMS) ──┬─► F1 Database 0006+ ──► F4 Repository nyata ──► F8 Pilot
                         ├─► F2 Login Firebase ──┤        ▲
                         │        └─► F3 Satpam  ─┤        │
                         ├─► F5 Storage foto ─────┘        │
                         ├─► F6 Notifikasi FCM ────────────┤
                         └─► F9 CI/CD & rilis Play ────────┘
 F7 Jadwal otomatis (pg_cron) butuh F1 + F6.  F10 Tes & pemantauan berjalan sejak F1.
```

**Jalur kritis:** F0 → F1 → F2 → F4 → uji pilot. F5, F6, F9 bisa berjalan paralel
setelah F0 dan F1.

**Ringkasan estimasi (1 developer)**

| Fase | Isi | Estimasi |
|---|---|---|
| F0 | Akun, kunci, keputusan (BAMS) | 1–2 hari Bams (bisa dicicil) + 1 hari dev |
| F1 | Database: migrasi, RLS, tes RLS | 5–6 hari |
| F2 | Login Firebase + penjaga rute | 4–5 hari |
| F3 | Satpam: HP pos, PIN, selfie, GPS | 4–5 hari |
| F4 | Repository nyata per modul + offline | 12–15 hari |
| F5 | Storage foto + arsip Drive | 4 hari |
| F6 | Notifikasi FCM + lokal | 5–6 hari |
| F7 | Tugas terjadwal (pg_cron) | 3 hari |
| F9 | CI/CD, signing, Play Store, PWA | 4–5 hari |
| F10 | Tes menyeluruh, pemantauan, keamanan | 5 hari |
| F8 | Pilot (2 minggu kalender) + perbaikan | 5 hari dev |
| **Total** | | **± 52–60 hari kerja** (≈ 11–13 minggu) |

---

## Hal yang butuh tangan Bams (ringkasan)

Detail tiap butir ada di F0. Urutan disarankan:

1. 🙋 **Keputusan nama paket Android (applicationId).** Sekarang
   `com.yubana.jagakomplek.app.jaga_komplek`. **Tidak bisa diganti setelah terbit di
   Play Store.** Usul: `id.jagakomplek.app` atau `com.yubana.jagakomplek`.
2. 🙋 Akun Google layanan (sudah di panduan Tahap 0) + 2FA.
3. 🙋 Proyek Supabase (Singapura, Free) + undang developer.
4. 🙋 Proyek Firebase (Spark) + aktifkan **Google** dan **Anonymous** di
   Authentication + undang developer sebagai Editor.
5. 🙋 Di Supabase: **Authentication → Third-party Auth → Add Firebase**, isi
   Firebase Project ID.
6. 🙋 Service account Firebase (JSON) → ditempel sendiri oleh Bams ke **Supabase
   Edge Function Secrets** (jangan dikirim lewat chat).
7. 🙋 Keystore upload Android: dibuat bersama dev, disimpan Bams di 2 tempat aman.
8. 🙋 Akun Google Play Console (biaya pendaftaran sekali bayar, USD 25 bila belum
   punya) + verifikasi identitas. Akun pribadi baru wajib **uji tertutup minimal
   12 penguji selama 14 hari** sebelum boleh rilis produksi.
9. 🙋 Cloudflare (Pages) untuk PWA + domain/subdomain.
10. 🙋 Google Drive komplek: izinkan akses arsip (OAuth sekali klik) saat F5.
11. 🙋 GitHub Secrets: Bams yang menempel kunci rahasia (daftar di F9).
12. 🙋 Dokumen kebijakan privasi & penghapusan akun (dev siapkan draf, Bams setujui).

---

## F0. Akun, kunci, dan keputusan (P0)

Dependensi: tidak ada. Estimasi: Bams 1–2 hari (dicicil), dev 1 hari.

- [x] **F0.1** 🙋 BAMS · Tetapkan applicationId final (`com.yubana.jagakomplek`) + nama aplikasi di Play Store.
  ✅ Selesai bila: tertulis di `docs/` dan `android/app/build.gradle.kts` diubah dev.
- [ ] **F0.2** 🙋 BAMS · Akun Google layanan + 2FA + dokumen "kepemilikan akun" (2 pemegang).
- [x] **F0.3** 🙋 BAMS · Proyek Supabase `jaga-komplek` (Free, Singapura). Kirim
  ke dev: **Project URL** + **Publishable key** (tersimpan di `.env` lokal, gitignored). Undang dev (peran Developer).
  ✅ Selesai bila: dev bisa `supabase link` dan melihat dashboard.
- [ ] **F0.4** 🙋 BAMS · Proyek Firebase (pilih proyek Google Cloud yang sama),
  Analytics mati, Authentication → Sign-in method: **Google** dan **Anonymous**
  aktif, Authorized domains: domain PWA. Undang dev (Editor).
- [x] **F0.5** Dev · Daftarkan app Android (`com.yubana.jagakomplek`) + Web di proyek `jagakomplek`,
  hasilkan `lib/firebase_options.dart` + `android/app/google-services.json`, pasang plugin Gradle `google-services`.
  *(Catatan: tambah SHA-1/SHA-256 debug & upload key ke Firebase Console sebelum uji Google Sign-In Android.)*
- [ ] **F0.6** 🙋 BAMS · Supabase → Third-party Auth → Firebase (Project ID).
- [ ] **F0.7** 🙋 BAMS · Firebase → Project settings → Service accounts → buat
  kunci JSON → tempel isinya ke Supabase Secrets `FIREBASE_SERVICE_ACCOUNT`.
  File JSON lalu dihapus dari laptop. (Dipakai Edge Function klaim & kirim FCM.)
- [x] **F0.8** 🙋 BAMS · Firebase → Cloud Messaging → Web Push certificates →
  Generate key pair → kirim **VAPID public key** ke dev (tersimpan di `.env` lokal).
- [ ] **F0.9** 🙋 BAMS + dev · Keystore upload Android (`keytool`), simpan file +
  password di pengelola password, base64 ke GitHub Secrets.
- [ ] **F0.10** 🙋 BAMS · Play Console: buat aplikasi, aktifkan Play App Signing,
  siapkan grup 12+ penguji (email Google) untuk uji tertutup.
- [ ] **F0.11** 🙋 BAMS · Cloudflare Pages: proyek `jaga-komplek-pwa`, API token
  terbatas (Pages edit) ke GitHub Secrets.
- [x] **F0.12** Dev · Perbarui `docs/panduan-tahap0-akun.md`: login Google pindah dari
  Supabase ke Firebase (Langkah 3 lama tidak dipakai lagi), tambah langkah F0.4–F0.8.

---

## F1. Database Supabase (P0)

Dependensi: F0.3. Estimasi: 5–6 hari.

- [~] **F1.1** Pasang Supabase CLI + `supabase/config.toml` (sudah dibuat), jalankan lokal
  (`supabase start`), `supabase db reset` memasang 0001–0008 tanpa error.
- [x] **F1.2** Migrasi **`0006_firebase_identity.sql`**:
  - `users.auth_uid`, `user_active_complex.auth_uid`,
    `complexes.created_by_auth_uid` → `TEXT`.
  - Fungsi bantu `app.current_sub()` = `(select auth.jwt()->>'sub')`; ganti semua
    `auth.uid()` di 0002/0005 (fungsi `current_user_id`, `current_complex_id`, RPC
    `create_complex`, undangan, pendaftaran) memakai fungsi ini.
  - Email diambil dari `auth.jwt()->>'email'` (tetap jalan dengan token Firebase).
  - Kebijakan pembatas (restrictive) opsional: tolak token yang `iss`-nya bukan
    `https://securetoken.google.com/<project-id>` (hosted Supabase sudah menolak
    proyek yang tidak terdaftar; ini lapisan kedua).
  ✅ Selesai bila: tidak ada lagi `auth.uid()` di skema aktif (`grep`), semua RPC
  jalan dengan JWT uji yang `sub`-nya string non-UUID.
- [x] **F1.3** Migrasi **`0007_devices_push_pin.sql`** (tabel baru):
  - `push_tokens` (user/device, token, platform android/web, `last_seen_at`).
  - `notification_outbox` (penerima, jenis, payload, status, percobaan, `client_op_id`).
  - `pos_devices` + `device_pairing_codes` (kode QR sekali pakai, kedaluwarsa 10 menit).
  - PIN satpam di server: `guards.pin_hash` (pgcrypto `crypt(..., gen_salt('bf'))`),
    `pin_failed_attempts`, `pin_locked_at`. PIN tidak pernah disimpan polos.
  - `client_errors` (log error ringan dari aplikasi web/Android).
- [x] **F1.4** RPC idempoten untuk semua tulis penting (`0008_rls_hardening_rpcs_and_indexes.sql`): setiap RPC tulis menerima
  `p_client_operation_id`; ulangan dengan id sama mengembalikan hasil pertama
  (pakai `sync_queue_receipts`).
- [x] **F1.5** Review RLS semua tabel (`0008`) untuk peran warga, satpam (sesi pos), pengurus
  per jabatan, pemeriksa kas (baca saja). Pastikan aturan potongan 20% tidak
  terbaca oleh satpam.
- [x] **F1.6** Index `complex_id` + kolom filter utama (`0008`: bulan tagihan, tanggal shift,
  status pembayaran, antrean notifikasi); cek `EXPLAIN` query beranda.
- [x] **F1.7** Tes RLS otomatis dengan **pgTAP** (`supabase/tests/01_rls_and_firebase_identity_test.sql`): matriks peran ×
  tabel × aksi, termasuk lintas komplek (komplek A tidak bisa baca komplek B).
  ✅ Selesai bila: ≥ 1 tes per tabel sensitif, semua hijau di CI.
- [x] **F1.8** Seed 0004 dipisah ke `supabase/seed.sql`: seed demo hanya untuk lokal/staging, **tidak** ikut
  ke produksi.
- [ ] **F1.9** Dua lingkungan: proyek **staging** (proyek gratis kedua) dan
  **produksi**. Migrasi selalu ke staging dulu.

✅ F1 selesai bila: `supabase db reset` + `supabase test db` hijau lokal dan di CI;
migrasi terpasang di staging.

---

## F2. Login Firebase di aplikasi (P0)

Dependensi: F0.4–F0.6, F1.2. Estimasi: 4–5 hari.

- [x] **F2.1** Tambah paket: `firebase_core`, `firebase_auth`, `supabase_flutter`.
  Inisialisasi `Supabase.initialize(url, publishableKey, accessToken: ...)` di `firebase_supabase_bootstrap.dart` & `main.dart` yang
  mengembalikan `FirebaseAuth.instance.currentUser?.getIdToken()`.
- [x] **F2.2** Edge Function **`firebase-set-claims`** (`supabase/functions/firebase-set-claims/index.ts`): terima ID token, verifikasi
  tanda tangan (JWKS Google, `aud`/`iss` = project), pasang custom claim
  `{"role":"authenticated"}` via Identity Toolkit API bila belum ada.
  Aplikasi memanggilnya setelah login pertama lalu `getIdToken(true)`.
  ✅ Selesai bila: user baru → panggilan RPC pertama sudah sebagai `authenticated`
  (bukan `anon`), tercatat di tes integrasi.
- [~] **F2.3** Login Google (`LoginView` & `FirebaseSupabaseSessionService.signInWithGoogle()` selesai di kode; siap uji perangkat setelah SHA-1 + Edge Function di-deploy):
  - Android: `FirebaseAuth.signInWithProvider(GoogleAuthProvider())`.
  - Web/PWA: `signInWithPopup` + fallback `signInWithRedirect`.
- [x] **F2.4** Pengelola sesi: `AppSession` memantau `authStateChanges`, sinkronisasi klaim + `myComplexes()`, pemilih "Pindah komplek" di profil (`HouseProfileView`), dan `signOutCloud()` bersih.
- [x] **F2.5** **Penjaga rute per peran** (P0.11): saat `DEMO_MODE=false` + Supabase aktif, aplikasi mulai di `AppRoute.login` (tidak lagi langsung terbuka sebagai "Keluarga Budi") dan `AppRouteGuard` mengunci `/pengurus` & `/satpam`.
- [x] **F2.6** Mode demo hanya lewat `--dart-define=DEMO_MODE=true`; build produksi (`DEMO_MODE=false`)
  menyembunyikan akun demo dan tombol simulasi (P1.8).
- [x] **F2.7** Alur warga baru & onboarding: `CreateComplexView`, `JoinWithCodeView`, dan `RegisterHouseView` terhubung ke RPC `create_complex`, `accept_committee_invite`, `accept_guard_invite`, dan `submit_registration_by_address` → layar menunggu persetujuan (`PendingApprovalView`).

✅ F2 selesai bila: 3 akun Google uji (warga, bendahara, ketua) masing-masing hanya
melihat menu dan data sesuai perannya, di Android dan PWA.

---

## F3. Satpam: HP pos, PIN, selfie, GPS (P0)

Dependensi: F1.3, F2.1–F2.2. Estimasi: 4–5 hari.

- [x] **F3.1** Pemasangan HP pos: pengurus membuat QR 10 menit (`create_pos_pairing_code` di `_GuardSetupSheet`) →
  HP pos login **Firebase Anonymous** (`signInAsPosDevice`) → RPC `pair_pos_device(code)` mengikat UID
  anonim ke `pos_devices` + komplek → `ensureSupabaseClaims(forceSync: true)` memasang klaim
  `{"role":"authenticated","kind":"pos"}`.
- [x] **F3.2** Masuk shift via RPC `guard_check_in(guard_id, pin, selfie_path, lat, lng, client_op_id)` di `GuardShiftCheckInView`: unggah selfie ke bucket privat `selfies`, cek GPS & tolak lokasi palsu, cek PIN hash di server, kunci setelah 5x salah.
- [x] **F3.3** Satpam HP pribadi: `add_guard_quick(phone_mode='personal')` + `JoinWithCodeView` (`accept_guard_invite`) mengikat perangkat & PIN satpam.
- [x] **F3.4** Selfie & foto patroli dari kamera (Android MethodChannel + **kamera PWA Web** `web/media_capture.js` via `getUserMedia` + kompresi `<canvas>` JPEG tanpa galeri, P1.2).
- [x] **F3.5** GPS (`GeolocatorLocationService` mendeteksi `isMocked`) + `ClockIntegrityMonitor` (`monotonicUptimeMs` + deteksi loncatan jam HP > 5 menit) mendampingi cap waktu server.
- [x] **F3.6** RLS (`0008`): semua tulis data satpam hanya lewat RPC; HP pos tidak bisa membaca data keuangan/warga selain rumah titipan.
- [x] **F3.7** Reset PIN oleh koordinator (`reset_guard_pin` di `_GuardSetupSheet`), notifikasi `"Shift Anda dimulai"` dengan tombol aksi `"Bukan saya"` (`PushNotificationService.notMeActionId`), kartu sanggah `"Bukan saya (Kunci PIN)"` di `GuardScheduleAndOffersView`, serta RPC `report_unauthorized_shift_checkin` (`0011`) yang menghentikan shift aktif, mengunci PIN otomatis, dan memberi tahu koordinator & ketua.

✅ F3 selesai bila: di 1 HP pos, 2 satpam bergantian masuk shift; PIN salah 5x
terkunci; selfie & 3 foto patroli tersimpan di Storage dengan GPS dan cap waktu
server; satpam tidak bisa membuka menu pengurus.

---

## F4. Repository nyata per modul + antrean offline (P0)

Dependensi: F1, F2 (F3 untuk modul satpam, F5 untuk foto). Estimasi: 12–15 hari.

- [x] **F4.1** Pecah `komplek_repository.dart` (5.100+ baris) per modul (P2.1) di `lib/data/repositories/modules/repository_modules.dart`:
  `OnboardingRepository`, `RumahWargaRepository`, `IuranRepository`,
  `SatpamRepository`, `KeuanganRepository`, `KomunitasRepository`. Tiap modul:
  `interface` + implementasi `InMemory` (demo/tes) + siap `Supabase`.
  ✅ Selesai bila: semua tes lama tetap hijau dengan implementasi InMemory.
- [x] **F4.2** Mulai pakai 4 langkah → RPC 0005/0006 (`create_complex`, `create_committee_invite`, `accept_committee_invite`, `add_guard_quick`, `create_pos_pairing_code`, `pair_pos_device`, `approve_registration`) tersedia di `SupabaseRpcGateway` dan terhubung di layar onboarding & setup satpam.
- [x] **F4.3**–**F4.7** Hidrasi penuh snapshot server (`SupabaseSnapshotHydrator` + `AppSession.hydrateActiveCloudComplex()` + RPC `get_my_session_profile` di `0011`) tanpa bocoran data demo saat produksi (`createAwaitingAuthRepository`), dilengkapi `SupabaseDataGateway.fetchComplexSnapshot` lintas seluruh tabel domain, Realtime auto-refresh, serta RPC idempoten (`submit_patrol_photo_idempotent`, `submit_payment_idempotent`, `verify_payment_idempotent`).
- [x] **F4.8** Realtime terbatas hanya pada 3 tabel kritis (`attendance`, `emergency_alerts`, `payments`) via 1 kanal ter-multiplex per `complex_id` (`SupabaseDataGateway.subscribeComplexLiveEvents`).
- [x] **F4.9** Antrean offline ditingkatkan (`OfflineSyncQueue` + `OfflinePhotoBlobStore` berbasis file di Android/desktop & `backoffDelayForRetry` eksponensial + `SyncOperationType.paymentProof` + `isOfflineQueued` + `SupabaseDataGateway.flushOfflineItem`).
- [x] **F4.10** Paging (`PagedResult<T>` dengan range query + `hasMore` tanpa `COUNT(*)`) untuk `transactions`, `payments`, dan `patrol_rounds` di `SupabaseDataGateway`.
- [x] **F4.11** Ganti periode bulan tertanam (P1.4: `PaymentDraftController.forRepository`) dan daftar satpam tetap di rating (P1.5: `guardsEligibleForRating` dari rekap kehadiran nyata).
- [x] **F4.12** Pesan error awam & konsisten (`SupabaseErrorMapper` di `lib/data/services/supabase_rpc_gateway.dart`, P2.4): jaringan putus, sesi habis,
  ditolak RLS, PIN terkunci, kode QR/undangan kedaluwarsa.

✅ F4 selesai bila: data yang diisi di HP A muncul di HP B; aplikasi ditutup/dibuka
data tetap ada; mode pesawat 2 jam lalu online → semua foto terkirim tanpa dobel.

---

## F5. Storage foto + arsip ke Google Drive (P0 untuk storage, P1 untuk arsip)

Dependensi: F1, F2. Estimasi: 4 hari.

- [x] **F5.1** Bucket privat (`0008`): `patrol-photos`, `selfies`, `payment-proofs`,
  `expense-receipts`, `complaints`, `avatars`. Path diawali `{complex_id}/`.
- [x] **F5.2** RLS `storage.objects` (`0008`): baca/tulis hanya bila prefix path = komplek user
  dan peran sesuai (warga hanya bukti miliknya; satpam hanya unggah patroli/selfie).
- [x] **F5.3** Kompresi JPEG (Android `MainActivity` native downscale+compress + Web `<canvas>` di `web/media_capture.js` yang otomatis menghapus EXIF; patroli `1024px/q70` ±70 KB, bukti/nota `1600px/q82`).
- [x] **F5.4** Upload privat + signed URL berumur pendek + cache (`SupabaseStorageService`).
- [ ] **F5.5** 🙋 BAMS (sekali) · Pengurus/Bams memberi izin OAuth Google Drive akun
  komplek → refresh token disimpan di Supabase Secrets.
- [x] **F5.6** Edge Function **`archive-photos`** (`supabase/functions/archive-photos/index.ts`, dipanggil pg_cron tiap malam):
  foto patroli/selfie > 30 hari → unggah ke Drive folder
  `Jaga Komplek/{komplek}/{yyyy-mm}/` (pakai OAuth refresh token) → simpan `drive_file_id` → hapus dari Storage.
  > 90 hari → hapus dari Drive. Batasi 300 foto per jalan + catat ke `job_runs`.
- [x] **F5.7** Hitung ulang kebutuhan: ±2.400 foto × 70 KB ≈ 170 MB/bulan/komplek;
  dengan arsip bergulir 30 hari ke Google Drive, kuota 1 GB cukup ± 4–5 komplek. Ditampilkan dinamis beserta metrik live `get_system_capacity_metrics` & peringatan > 80% di P29 (`AdminSystemAndSetupSection`).
- [x] **F5.8** (P2) Tabel `complex_directory` + RPC `lookup_complex_server(p_join_code)` (`0011`) dan `SupabaseRpcGateway.lookupComplexServer` terhubung di `JoinWithCodeView` untuk memeriksa routing server komplek saat bergabung dengan kode.

✅ F5 selesai bila: warga lain tidak bisa membuka URL bukti bayar rumah lain (tes
RLS Storage); arsip uji memindahkan foto lama ke Drive dan menghapusnya dari Storage.

---

## F6. Notifikasi: FCM + flutter_local_notifications (P1, darurat = P0)

Dependensi: F0.4, F0.7, F0.8, F1.3, F2. Estimasi: 5–6 hari.

- [x] **F6.1** Paket `firebase_messaging` + `flutter_local_notifications` terpasang; `POST_NOTIFICATIONS` di manifest Android 13+ diminta on-demand lewat tombol di W06 (`NotificationSettingsView`), bukan saat aplikasi pertama dibuka.
- [x] **F6.2** 5 Kanal Android di `PushNotificationService`: `darurat` (prioritas maks, `fullScreenIntent`), `patroli`, `jadwal`, `iuran`, `umum`.
- [x] **F6.3** Simpan/perbarui token ke `push_tokens` lewat `requestPermissionAndRegister()` & `onRegistered`; otomatis dihapus saat `signOut()`.
- [x] **F6.4** Edge Function **`send-push`** (`supabase/functions/send-push/index.ts`): ambil baris `notification_outbox`
  berstatus baru, kirim lewat **FCM HTTP v1** (OAuth dari service account), kirim
  berkelompok, tandai terkirim/gagal, hapus token `UNREGISTERED`.
- [x] **F6.5** Pemicu notifikasi DB (`0009_notifications_cron_and_pdp.sql`): bukti bayar masuk, bayar diverifikasi/ditolak (`0008`), alarm darurat, pengumuman, shift satpam dimulai (+ aksi `"Bukan saya"`), ronde telat, dan satpam belum masuk > 15 menit.
- [x] **F6.6** Deep-link notifikasi (`PushRouteResolver`) memetakan payload FCM ke rute layar terkait di Android & Web.
- [x] **F6.7** Pengingat patroli lokal (`showLocalPatrolReminder`) di kanal `patroli` tanpa izin exact alarm.
- [x] **F6.8** Web push PWA: `web/firebase-messaging-sw.js`, VAPID key dari `.env`, izin diminta dari ketukan tombol W06, panduan iOS 16.4+ "Tambah ke Layar Utama" diperbarui di W42 (`InstallAppGuideView`).
- [x] **F6.9** Cadangan bila push gagal: darurat tetap menampilkan nomor telepon; pengingat tagihan tetap bisa disalin ke WhatsApp.

---

## F7. Tugas terjadwal: pg_cron + pg_net (P1)

Dependensi: F1, F6.4. Estimasi: 3 hari.

> Catatan: pg_cron berjalan dalam **UTC**. 00.00 WIB = 17.00 UTC hari sebelumnya.

- [x] **F7.1**–**F7.7** Migrasi **`0009_notifications_cron_and_pdp.sql`** & **`0010_edge_function_cron_schedules.sql`**:
  - `job_generate_monthly_bills()` (tanggal 1 pukul 00.05 WIB, idempoten `NOT EXISTS`).
  - `job_check_patrol_and_late_guards()` (tiap 5 menit: ronde lewat batas 15 mnt & satpam belum masuk > 15 mnt → outbox koordinator).
  - `job_daily_maintenance()` (harian: tutup tamu 23.59 WIB, bersihkan outbox > 30 hari & kode QR kedaluwarsa).
  - `job_monthly_rating_reminder()` (bulanan: pengingat rating satpam).
  - `pg_cron` + `pg_net` (`0010`): `jk-invoke-send-push` (tiap 1 menit hanya bila outbox ada antrean `pending` + pemicu instan untuk kanal `darurat`), `jk-invoke-archive-photos` (03.00 WIB), `jk-invoke-quota-check` (06.00 WIB) memakai Supabase Vault (`project_url`, `cron_secret`).
  - Pendaftaran jadwal `pg_cron` aman (otomatis aktif bila ekstensi `pg_cron` menyala di Supabase) + seluruh job mencatat log ke tabel `job_runs`.

---

## F8. Pilot dan peralihan (P0)

Dependensi: F1–F7, F9.1–F9.5. Estimasi: 2 minggu kalender, ±5 hari dev.

- [ ] **F8.1** Komplek pilot dibuat lewat 4 langkah Mulai pakai di build uji tertutup.
- [ ] **F8.2** Pilot kecil: pengurus + 5–10 rumah + 1 satpam, 2 minggu. Modul: iuran +
  patroli (tasklist 8.3).
- [ ] **F8.3** Rencana mundur: bila server bermasalah, satpam pakai buku patroli kertas
  + input susulan (sudah ada di P10/P11).
- [ ] **F8.4** Daftar masalah harian → perbaiki → rilis ulang ke jalur uji.
- [ ] **F8.5** Perluas: semua satpam + jadwal bulan penuh, lalu semua warga.

---

## F9. CI/CD, rilis Play Store & PWA (P0 untuk uji tertutup, P1 untuk produksi)

Dependensi: F0.9–F0.11. Estimasi: 4–5 hari.

- [ ] **F9.1** GitHub Secrets (🙋 BAMS menempel): `SUPABASE_URL`,
  `SUPABASE_PUBLISHABLE_KEY` (staging & prod), `SUPABASE_ACCESS_TOKEN`,
  `SUPABASE_DB_PASSWORD`, `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_PASSWORD`,
  `PLAY_SERVICE_ACCOUNT_JSON`, `CLOUDFLARE_API_TOKEN`, `FIREBASE_WEB_VAPID_KEY`.
  Pakai GitHub **Environments** (`staging`, `production`) dengan persetujuan manual
  untuk produksi.
- [x] **F9.2** Job database: guard migrasi SQL di `.github/workflows/ci.yml` + auto-deploy migrasi ke staging & manual produksi di `.github/workflows/deploy.yml`.
- [x] **F9.3** Job Edge Functions: `deno check` semua 4 Edge Functions (`firebase-set-claims`, `send-push`, `quota-check`, `archive-photos`) + deploy otomatis di `deploy.yml`.
- [x] **F9.4** Job Flutter (`ci.yml` & `deploy.yml`): Flutter `stable`, `--dart-define` dari secrets, konfigurasi release signing `android/key.properties` di `android/app/build.gradle.kts`, dan build AAB `--build-number`.
- [~] **F9.5** Rilis via tag (`release.yml`): `vX.Y.Z-beta.N` → APK ke Firebase App Distribution (`internal-team`), `vX.Y.Z` → AAB ke Play **internal testing**. `deploy.yml` tidak lagi mengunggah ke Play. Sisa: isi secret & upload AAB pertama manual (lihat `docs/panduan-rilis-otomatis.md`).
- [x] **F9.6** PWA: `flutter build web --release` → Cloudflare Pages deploy job di `.github/workflows/deploy.yml`.
- [~] **F9.7** Draf lengkap kebijakan privasi, ringkasan Data Safety, & panduan hapus akun tersedia di `docs/kebijakan-privasi-dan-hapus-akun.md` (menunggu publikasi URL & aset Play listing oleh Bams).
- [~] **F9.8** Target SDK dikunci minimal 36 (syarat Play sejak 31 Agu 2026) dan dicek CI dari APK jadi; edge-to-edge sudah aktif (`system_bars.dart`). Sisa: uji tampilan di HP Android 15/16 nyata.
- [ ] **F9.9** Uji tertutup 12+ penguji × 14 hari (syarat akun pribadi) → ajukan produksi.

---

## F10. Tes menyeluruh, keamanan, pemantauan (berjalan sejak F1)

Estimasi: 5 hari (tersebar).

**Tes**
- [x] **F10.1** Unit & widget: seluruh tes lama + tes baru untuk `KomplekRepositoryModules`, `SupabaseRpcGateway`, `SupabaseSnapshotHydrator`, `ClockIntegrityMonitor`, `SupabaseStorageService`, `OfflineSyncQueue` (`opblob://` payment & patrol flush), `PushRouteResolver`, aksi `"Bukan saya"`, `lookupComplexServer`, proyeksi kapasitas P29, serta alur lengkap semua peran tanpa data tertanam (`test/ui/non_embedded_role_flows_test.dart`).
- [~] **F10.2** Integrasi: kontrak hidrasi cloud, Realtime, antrean offline, & RPC teruji otomatis di `test/data/golive_hydration_hijack_and_directory_test.dart`; uji terhadap `supabase start` lokal berjalan di job DB CI (`pgTAP`).
- [ ] **F10.3** Alur utama per peran (P2.6): uji end-to-end perangkat nyata warga, bendahara, satpam, pengurus.
- [ ] **F10.4** Perangkat: Android murah RAM 2–3 GB, Android 15/16, iPhone PWA iOS 16.4+, sinyal lemah tiap gang.
- [ ] **F10.5** Uji pulihkan backup ke proyek Supabase kosong lewat `restore-backup.yml` (tasklist 7.6, `docs/panduan-backup-dan-pulihkan.md`). Uji pulih di database sekali pakai sudah otomatis di setiap backup.

**Keamanan & privasi**
- [x] **F10.6** Tidak ada kunci rahasia di repo/APK (`service_role`, service account);
  pindai dengan `gitleaks` di CI (`.github/workflows/ci.yml`) & `.env` ditambahkan ke `.gitignore`.
- [x] **F10.7** Batas laju RPC sensitif (`create_complex` maks 3/hari, PIN lockout 5x salah, `log_client_error` maks 20/jam).
- [x] **F10.8** Hapus akun & anonimisasi data pribadi (Play + UU PDP): RPC `request_account_deletion()` di `0009` + tombol & dialog konfirmasi di `HouseProfileView` + dokumen `docs/kebijakan-privasi-dan-hapus-akun.md`.
- [x] **F10.9** Audit log tetap tidak bisa diubah (`audit_logs` append-only RLS di `0008` + pgTAP test).

**Pemantauan**
- [x] **F10.10** Pelaporan error runtime ringan Web & Android ke tabel `client_errors` (`ClientErrorReporter` di `main.dart`, rate-limited 10 detik per error).
- [x] **F10.11** Edge Function **`quota-check`** harian (`supabase/functions/quota-check/index.ts`): ukuran DB, Storage, egress, jumlah MAU → peringatan di 80%.
- [x] **F10.12** Backup harian: `.github/workflows/backup-and-keepalive.yml` (`pg_dump` + enkripsi AES-256 `gpg`, retensi 30 hari, diuji pulih otomatis). Gagal dengan jelas bila `BACKUP_ENCRYPTION_PASSPHRASE` belum diisi. Backup juga dibuat sebelum setiap migrasi (`deploy.yml`).
- [x] **F10.13** Cegah proyek di-pause: ping ringan terjadwal harian di `.github/workflows/backup-and-keepalive.yml`.
- [x] **1.17** Peringatan tugas terjadwal gagal: `job_health_report()` (0016) dicek tiap 6 jam; backup/keep-alive/cek gagal → issue GitHub `ops-alert` (email ke pemilik repo). Lewat koneksi database yang sama dengan backup, tanpa kunci service_role.

---

## Lampiran A. Paket Flutter yang akan ditambah

`firebase_core`, `firebase_auth`, `firebase_messaging`, `firebase_crashlytics`,
`supabase_flutter`, `flutter_local_notifications`, `timezone`, `camera` /
`image_picker`, `flutter_image_compress`, `path_provider`, `connectivity_plus`,
`go_router` (bila penjaga rute dipindah), `local_auth` (P2, sidik jari satpam).
Versi dipilih saat implementasi (cek pub.dev terbaru).

## Lampiran B. Edge Functions

| Nama | Dipicu oleh | Rahasia yang dipakai |
|---|---|---|
| `firebase-set-claims` | aplikasi setelah login pertama / pasang HP pos | `FIREBASE_SERVICE_ACCOUNT` |
| `send-push` | trigger outbox + pg_cron tiap menit | `FIREBASE_SERVICE_ACCOUNT` |
| `archive-photos` | pg_cron malam | `DRIVE_OAUTH_REFRESH_TOKEN`, client id/secret |
| `quota-check` | pg_cron harian | Management API token |

## Lampiran C. Hubungan dengan tasklist lama

| Tasklist lama | Ditangani di |
|---|---|
| Tahap 0 (0.3–0.11), P0.9 | F0 |
| 1.6 Login Google, P0.11 | F2 |
| 1.7–1.8 PIN satpam, P0.3 | F3 |
| 1.14 FCM, P1.7 | F6 |
| 1.15 CI, 1.16 backup, 1.17 peringatan | F9, F10.12, F7.7 |
| 2.7c Mulai pakai ke RPC, P0.10 | F4.2 |
| 3.6 tagihan tgl 1, P1.6 | F7.2 |
| P1.2 kamera PWA, P1.3 antrean offline | F3.4, F4.9 |
| P1.4, P1.5 data tertanam | F4.11 |
| P2.1 pecah repository | F4.1 |
| 7.x kualitas sebelum pilot | F10 |
| 8.x pilot, 9.1–9.2 rilis | F8, F9 |

## Sumber (dicek 8 Desember 2026)

- Supabase Third-party Auth: Firebase — https://supabase.com/docs/guides/auth/third-party/firebase-auth
- Supabase Pricing (batas paket Free) — https://supabase.com/pricing
- Firebase Pricing (Spark: Auth, FCM, Cloud Functions) — https://firebase.google.com/pricing
- Web Push untuk aplikasi web di iOS/iPadOS — https://webkit.org/blog/13878/web-push-for-web-apps-on-ios-and-ipados/
- FCM pada Flutter — https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages

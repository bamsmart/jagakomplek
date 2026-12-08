# Tasklist Go-Live: Supabase + Firebase Auth + FCM

Versi: 8 Desember 2026 · Status: rencana (belum dikerjakan)
Acuan: `README.md`, `docs/tasklist.txt` (Tahap 0–11), `docs/tasklist-prioritas.txt` (P0–P3),
`docs/panduan-tahap0-akun.md`, `supabase/migrations/0001–0005`.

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

- [ ] **F0.1** 🙋 BAMS · Tetapkan applicationId final + nama aplikasi di Play Store.
  ✅ Selesai bila: tertulis di `docs/` dan `android/app/build.gradle.kts` diubah dev.
- [ ] **F0.2** 🙋 BAMS · Akun Google layanan + 2FA + dokumen "kepemilikan akun" (2 pemegang).
- [ ] **F0.3** 🙋 BAMS · Proyek Supabase `jaga-komplek` (Free, Singapura). Kirim
  ke dev: **Project URL** + **Publishable key**. Undang dev (peran Developer).
  ✅ Selesai bila: dev bisa `supabase link` dan melihat dashboard.
- [ ] **F0.4** 🙋 BAMS · Proyek Firebase (pilih proyek Google Cloud yang sama),
  Analytics mati, Authentication → Sign-in method: **Google** dan **Anonymous**
  aktif, Authorized domains: domain PWA. Undang dev (Editor).
- [ ] **F0.5** Dev · `flutterfire configure`: daftarkan app Android + Web, hasilkan
  `firebase_options.dart`. Tambah SHA-1/SHA-256 debug, upload key, dan **app signing
  key Play** ke Firebase.
  ✅ Selesai bila: login Google sukses di build debug Android dan di web localhost.
- [ ] **F0.6** 🙋 BAMS · Supabase → Third-party Auth → Firebase (Project ID).
- [ ] **F0.7** 🙋 BAMS · Firebase → Project settings → Service accounts → buat
  kunci JSON → tempel isinya ke Supabase Secrets `FIREBASE_SERVICE_ACCOUNT`.
  File JSON lalu dihapus dari laptop. (Dipakai Edge Function klaim & kirim FCM.)
- [ ] **F0.8** 🙋 BAMS · Firebase → Cloud Messaging → Web Push certificates →
  Generate key pair → kirim **VAPID public key** ke dev (aman dibagikan).
- [ ] **F0.9** 🙋 BAMS + dev · Keystore upload Android (`keytool`), simpan file +
  password di pengelola password, base64 ke GitHub Secrets.
- [ ] **F0.10** 🙋 BAMS · Play Console: buat aplikasi, aktifkan Play App Signing,
  siapkan grup 12+ penguji (email Google) untuk uji tertutup.
- [ ] **F0.11** 🙋 BAMS · Cloudflare Pages: proyek `jaga-komplek-pwa`, API token
  terbatas (Pages edit) ke GitHub Secrets.
- [ ] **F0.12** Dev · Perbarui `docs/panduan-tahap0-akun.md`: login Google pindah dari
  Supabase ke Firebase (Langkah 3 lama tidak dipakai lagi), tambah langkah F0.4–F0.8.

---

## F1. Database Supabase (P0)

Dependensi: F0.3. Estimasi: 5–6 hari.

- [ ] **F1.1** Pasang Supabase CLI + `supabase/config.toml`, jalankan lokal
  (`supabase start`), `supabase db reset` memasang 0001–0005 tanpa error.
- [ ] **F1.2** Migrasi **`0006_firebase_identity.sql`**:
  - `users.auth_uid`, `user_account_complexes.auth_uid`,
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
- [ ] **F1.3** Migrasi **`0007_devices_push_pin.sql`** (tabel baru):
  - `push_tokens` (user/device, token, platform android/web, `last_seen_at`).
  - `notification_outbox` (penerima, jenis, payload, status, percobaan, `client_op_id`).
  - `pos_devices` + `device_pairing_codes` (kode QR sekali pakai, kedaluwarsa 10 menit).
  - PIN satpam di server: `guards.pin_hash` (pgcrypto `crypt(..., gen_salt('bf'))`),
    `pin_failed_attempts`, `pin_locked_at`. PIN tidak pernah disimpan polos.
  - `client_errors` (log error ringan dari aplikasi web/Android).
- [ ] **F1.4** RPC idempoten untuk semua tulis penting: setiap RPC tulis menerima
  `p_client_operation_id`; ulangan dengan id sama mengembalikan hasil pertama
  (pakai `sync_queue_receipts`).
- [ ] **F1.5** Review RLS 53 tabel untuk peran warga, satpam (sesi pos), pengurus
  per jabatan, pemeriksa kas (baca saja). Pastikan aturan potongan 20% tidak
  terbaca oleh satpam.
- [ ] **F1.6** Index `complex_id` + kolom filter utama (bulan tagihan, tanggal shift,
  status pembayaran); cek `EXPLAIN` query beranda.
- [ ] **F1.7** Tes RLS otomatis dengan **pgTAP** (`supabase test db`): matriks peran ×
  tabel × aksi, termasuk lintas komplek (komplek A tidak bisa baca komplek B).
  ✅ Selesai bila: ≥ 1 tes per tabel sensitif, semua hijau di CI.
- [ ] **F1.8** Seed 0004 dipisah: seed demo hanya untuk lokal/staging, **tidak** ikut
  ke produksi.
- [ ] **F1.9** Dua lingkungan: proyek **staging** (proyek gratis kedua) dan
  **produksi**. Migrasi selalu ke staging dulu.

✅ F1 selesai bila: `supabase db reset` + `supabase test db` hijau lokal dan di CI;
migrasi terpasang di staging.

---

## F2. Login Firebase di aplikasi (P0)

Dependensi: F0.4–F0.6, F1.2. Estimasi: 4–5 hari.

- [ ] **F2.1** Tambah paket: `firebase_core`, `firebase_auth`, `supabase_flutter`.
  Ganti `BackendEnvironment` (`lib/data/services/supabase_rest_client.dart`) dengan
  inisialisasi `Supabase.initialize(url, publishableKey, accessToken: ...)` yang
  mengembalikan `FirebaseAuth.instance.currentUser?.getIdToken()`.
- [ ] **F2.2** Edge Function **`firebase-set-claims`**: terima ID token, verifikasi
  tanda tangan (JWKS Google, `aud`/`iss` = project), pasang custom claim
  `{"role":"authenticated"}` via Identity Toolkit API bila belum ada.
  Aplikasi memanggilnya setelah login pertama lalu `getIdToken(true)`.
  ✅ Selesai bila: user baru → panggilan RPC pertama sudah sebagai `authenticated`
  (bukan `anon`), tercatat di tes integrasi.
- [ ] **F2.3** Login Google:
  - Android: `FirebaseAuth.signInWithProvider(GoogleAuthProvider())` (atau
    `google_sign_in` versi terbaru + Credential Manager).
  - Web/PWA: `signInWithPopup`; **spike khusus iPhone PWA mode standalone**
    (popup/redirect sering bermasalah). Siapkan cadangan `signInWithRedirect`.
  ✅ Selesai bila: login sukses di Android murah, Chrome desktop, dan iPhone PWA
  yang dipasang ke layar utama.
- [ ] **F2.4** Pengelola sesi: `authStateChanges` → muat profil (`my_complexes`),
  pilih komplek bila tergabung di beberapa komplek, keluar akun menghapus token FCM
  dan cache lokal.
- [ ] **F2.5** **Penjaga rute per peran** (P0.11): aplikasi tidak lagi langsung
  terbuka sebagai "Keluarga Budi"; `/pengurus` di web hanya untuk pengurus;
  satpam hanya rute satpam.
- [ ] **F2.6** Mode demo hanya lewat `--dart-define=DEMO_MODE=true`; build produksi
  menyembunyikan akun demo dan tombol simulasi (P1.8).
- [ ] **F2.7** Alur warga baru: login → `submit_registration_by_address` → layar
  menunggu persetujuan (W03) → disetujui → beranda.

✅ F2 selesai bila: 3 akun Google uji (warga, bendahara, ketua) masing-masing hanya
melihat menu dan data sesuai perannya, di Android dan PWA.

---

## F3. Satpam: HP pos, PIN, selfie, GPS (P0)

Dependensi: F1.3, F2.1–F2.2. Estimasi: 4–5 hari.

- [ ] **F3.1** Pemasangan HP pos: pengurus menampilkan QR (kode sekali pakai) →
  HP pos login **Firebase Anonymous** → RPC `pair_pos_device(code)` mengikat UID
  anonim ke `pos_devices` + komplek → Edge Function memasang klaim
  `{"role":"authenticated","kind":"pos"}`.
  Data aplikasi dihapus/HP ganti = pasangkan ulang lewat QR.
- [ ] **F3.2** Masuk shift via RPC `guard_check_in(guard_id, pin, selfie_path, lat,
  lng, client_op_id)`: cek PIN hash di server, kunci setelah 5x salah, cek jadwal
  (paling cepat 30 menit sebelum), satu pos satu satpam aktif, waktu dari server.
- [ ] **F3.3** Satpam HP pribadi (pilihan): link WA → login Anonymous/Google →
  satpam buat PIN → HP terikat ke satpam itu.
- [ ] **F3.4** Selfie & foto patroli dari kamera (paket `camera`/`image_picker`
  tanpa galeri); **kamera untuk PWA** (P1.2) via `getUserMedia`.
- [ ] **F3.5** GPS (`geolocator` sudah ada): tandai lokasi palsu (mock) dan di luar
  radius; jam foto = jam server saat diterima + jam HP + uptime untuk deteksi jam
  diubah.
- [ ] **F3.6** RLS: semua tulis data satpam hanya lewat RPC yang memeriksa sesi shift
  aktif; HP pos tidak bisa membaca data keuangan/warga selain rumah titipan.
- [ ] **F3.7** Reset PIN oleh koordinator + "PIN baru" + notifikasi "Shift Anda
  dimulai" + tombol "Bukan saya" (butuh F6).

✅ F3 selesai bila: di 1 HP pos, 2 satpam bergantian masuk shift; PIN salah 5x
terkunci; selfie & 3 foto patroli tersimpan di Storage dengan GPS dan cap waktu
server; satpam tidak bisa membuka menu pengurus.

---

## F4. Repository nyata per modul + antrean offline (P0)

Dependensi: F1, F2 (F3 untuk modul satpam, F5 untuk foto). Estimasi: 12–15 hari.

- [ ] **F4.1** Pecah `komplek_repository.dart` (5.100+ baris) per modul (P2.1):
  `OnboardingRepository`, `RumahWargaRepository`, `IuranRepository`,
  `SatpamRepository`, `KeuanganRepository`, `KomunitasRepository`. Tiap modul:
  `interface` + implementasi `InMemory` (demo/tes) + `Supabase`.
  ✅ Selesai bila: semua tes lama tetap hijau dengan implementasi InMemory.
- [ ] **F4.2** Mulai pakai 4 langkah → RPC 0005 (`create_complex`, undangan,
  `add_guard_quick`, HP pos, `approve_registration`) (tasklist 2.7c).
- [ ] **F4.3** Rumah & warga: daftar, setujui, pemilik/penyewa, gabung rumah.
- [ ] **F4.4** Iuran: tagihan, bayar, upload bukti, verifikasi 1 ketukan, mutasi CSV,
  kuitansi. Semua hitungan uang tetap di mesin yang sudah teruji; server menyimpan
  dan memvalidasi ulang total.
- [ ] **F4.5** Satpam: jadwal terbit, tukar/tawaran shift (atomik di RPC), kehadiran,
  ronde, poin, slip gaji, kasbon (rekap kehadiran nyata P0.2 dari DB).
- [ ] **F4.6** Keuangan: pengeluaran, transfer, rekonsiliasi, tutup buku, serah terima.
- [ ] **F4.7** Pelengkap inti: keluhan, pengumuman, darurat, buku tamu (opsional),
  paket. Modul komunitas tetap di belakang FeatureFlags (dibaca dari `configurations`).
- [ ] **F4.8** Realtime hanya untuk: kartu "Satpam bertugas sekarang", alarm darurat,
  status verifikasi bayar. Lainnya tarik-ulang (pull to refresh) + cache.
- [ ] **F4.9** Antrean offline (lanjutan P1.3): semua tulis satpam (foto patroli,
  aktivitas, buku tamu, mutasi jaga) + upload bukti bayar masuk antrean dengan
  `client_operation_id`; file foto disimpan di folder aplikasi (`path_provider`),
  bukan di shared_preferences; kirim ulang dengan jeda bertahap; tandai "dikirim
  offline". Web: IndexedDB.
- [ ] **F4.10** Paging untuk daftar panjang (transaksi, riwayat bayar, patroli).
- [ ] **F4.11** Ganti periode bulan yang tertanam (P1.4) dan daftar satpam tetap di
  rating (P1.5) dengan data server.
- [ ] **F4.12** Pesan error awam & konsisten (P2.4): jaringan putus, sesi habis,
  ditolak RLS.

✅ F4 selesai bila: data yang diisi di HP A muncul di HP B; aplikasi ditutup/dibuka
data tetap ada; mode pesawat 2 jam lalu online → semua foto terkirim tanpa dobel.

---

## F5. Storage foto + arsip ke Google Drive (P0 untuk storage, P1 untuk arsip)

Dependensi: F1, F2. Estimasi: 4 hari.

- [ ] **F5.1** Bucket privat: `patrol-photos`, `selfies`, `payment-proofs`,
  `expense-receipts`, `complaints`, `avatars`. Path diawali `{complex_id}/`.
- [ ] **F5.2** RLS `storage.objects`: baca/tulis hanya bila prefix path = komplek user
  dan peran sesuai (warga hanya bukti miliknya; satpam hanya unggah patroli/selfie).
- [ ] **F5.3** Kompres di HP (`flutter_image_compress`; web: canvas): patroli ±70 KB,
  maks 300 KB untuk bukti/nota; hapus EXIF lokasi bawaan kamera (GPS dicatat di DB).
- [ ] **F5.4** Tampil pakai signed URL berumur pendek + thumbnail; cache di HP.
- [ ] **F5.5** 🙋 BAMS (sekali) · Pengurus/Bams memberi izin OAuth Google Drive akun
  komplek → refresh token disimpan di Supabase Secrets.
- [ ] **F5.6** Edge Function **`archive-photos`** (dipanggil pg_cron tiap malam):
  foto patroli/selfie > 30 hari → unggah ke Drive folder
  `Jaga Komplek/{komplek}/{yyyy-mm}/` → simpan `drive_file_id` → hapus dari Storage.
  > 90 hari → hapus dari Drive. Batasi jumlah per jalan (mis. 300 foto).
- [ ] **F5.7** Hitung ulang kebutuhan: ±2.400 foto × 70 KB ≈ 170 MB/bulan/komplek;
  dengan arsip 30 hari, kuota 1 GB cukup ± 4–5 komplek. Tampilkan di P29.
- [ ] **F5.8** (P2) Tabel `complex_directory` (kode komplek → URL server + key) dan
  aplikasi mencari server berdasarkan kode komplek saat login. Disiapkan, belum dipakai.

✅ F5 selesai bila: warga lain tidak bisa membuka URL bukti bayar rumah lain (tes
RLS Storage); arsip uji memindahkan foto lama ke Drive dan menghapusnya dari Storage.

---

## F6. Notifikasi: FCM + flutter_local_notifications (P1, darurat = P0)

Dependensi: F0.4, F0.7, F0.8, F1.3, F2. Estimasi: 5–6 hari.

- [ ] **F6.1** Paket `firebase_messaging` + `flutter_local_notifications`.
  Android 13+: minta izin `POST_NOTIFICATIONS` di saat yang tepat (setelah login,
  dengan penjelasan), bukan saat aplikasi pertama dibuka.
- [ ] **F6.2** Kanal Android: `darurat` (prioritas maks, suara khusus, layar penuh),
  `patroli` (pengingat ronde), `jadwal`, `iuran`, `umum`. Hormati preferensi W06.
- [ ] **F6.3** Simpan/perbarui token ke `push_tokens` saat login & `onTokenRefresh`;
  hapus saat keluar.
- [ ] **F6.4** Edge Function **`send-push`**: ambil baris `notification_outbox`
  berstatus baru, kirim lewat **FCM HTTP v1** (OAuth dari service account), kirim
  berkelompok, tandai terkirim/gagal, hapus token `UNREGISTERED`. Dipicu
  trigger DB (`pg_net`) + sapuan pg_cron tiap menit untuk yang tertinggal.
- [ ] **F6.5** Pemicu notifikasi (insert ke outbox dari RPC/trigger): bukti bayar
  masuk (ke pemilik rekening), bayar diverifikasi/ditolak (ke warga), tagihan terbit,
  jadwal berubah (S11, tombol "Oke"), tawaran shift (S13, tombol "Terima"), shift
  dimulai + "Bukan saya", ronde dibuka & 10 menit sebelum batas, ronde telat
  (ke koordinator), satpam belum masuk 15 menit, keluhan baru/ditugaskan, darurat,
  pengumuman.
- [ ] **F6.6** Tombol aksi di notifikasi (Android) → panggil RPC langsung atau buka
  layar terkait (deep link). Di web push tombol aksi terbatas → cukup buka layar.
- [ ] **F6.7** Pengingat ronde **juga dijadwalkan lokal** (`zonedSchedule`) di HP pos
  dari jadwal terbit, supaya tetap bunyi saat sinyal hilang. Hindari izin exact alarm
  bila tidak perlu (aturan Play ketat); pakai inexact + jendela 15 menit.
- [ ] **F6.8** Web push PWA: `web/firebase-messaging-sw.js`, VAPID key, manifest
  lengkap. **iPhone: hanya iOS 16.4+ dan hanya setelah "Tambahkan ke Layar Utama"**;
  izin harus diminta dari ketukan tombol. Tambahkan langkah ini ke panduan W42.
- [ ] **F6.9** Cadangan bila push gagal: darurat tetap menampilkan nomor telepon;
  pengingat tagihan tetap bisa disalin ke WhatsApp (sudah ada).

✅ F6 selesai bila: di Android (aplikasi tertutup, layar mati) dan iPhone PWA,
notifikasi bayar diverifikasi tiba < 30 detik; alarm darurat berbunyi di HP pos
dan HP pengurus; token mati terhapus otomatis.

---

## F7. Tugas terjadwal: pg_cron + pg_net (P1)

Dependensi: F1, F6.4. Estimasi: 3 hari.

> Catatan: pg_cron berjalan dalam **UTC**. 00.00 WIB = 17.00 UTC hari sebelumnya.

- [ ] **F7.1** Aktifkan ekstensi `pg_cron`, `pg_net`; simpan URL & kunci Edge Function
  di **Vault**, bukan di teks SQL.
- [ ] **F7.2** Tagihan otomatis tanggal 1 pukul 00.05 WIB (tasklist 3.6), idempoten
  (jalan dua kali tidak membuat tagihan dobel).
- [ ] **F7.3** Tiap 5 menit: cek ronde lewat batas → potongan + notifikasi koordinator;
  cek satpam belum masuk 15 menit → tawarkan ke cadangan.
- [ ] **F7.4** Harian: pengingat tagihan (H-3, jatuh tempo, terlambat) sesuai
  preferensi; tutup kunjungan tamu 23.59; kedaluwarsa undangan & kode QR.
- [ ] **F7.5** Malam: `archive-photos` (F5.6), bersihkan `notification_outbox` > 30 hari.
- [ ] **F7.6** Bulanan: rekap kehadiran & draf slip gaji, pengingat rating satpam.
- [ ] **F7.7** Tabel `job_runs` + peringatan ke developer bila tugas gagal/terlewat
  (tasklist 1.17), tampil di P29.

✅ F7 selesai bila: di staging, simulasi pergantian bulan membuat tagihan tepat
sekali; ronde yang sengaja dilewatkan memicu notifikasi koordinator.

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
- [ ] **F9.2** Job database: `supabase db lint` + `supabase test db` di setiap PR;
  `supabase db push` ke staging otomatis saat merge ke main; ke produksi manual.
- [ ] **F9.3** Job Edge Functions: `deno check` + tes + `supabase functions deploy`.
- [ ] **F9.4** Job Flutter: naikkan versi Flutter di CI (P2.5), build dengan
  `--dart-define` dari secrets, **signing release** (bukan debug key seperti
  sekarang), `flutter build appbundle`, nomor build otomatis.
- [ ] **F9.5** Unggah AAB ke Play **internal testing** otomatis (fastlane atau action
  upload Play), lalu promosi manual ke uji tertutup → produksi.
- [ ] **F9.6** PWA: `flutter build web` → Cloudflare Pages (preview per PR, produksi
  dari main), header cache benar untuk service worker.
- [ ] **F9.7** Play listing: ikon, tangkapan layar, **kebijakan privasi** (URL),
  **Data safety** (lokasi, foto, kamera, nama/email, tidak dijual), deklarasi izin
  lokasi (hanya saat dipakai, **tanpa** lokasi latar belakang), rating konten,
  **URL/halaman hapus akun** (wajib Play).
- [ ] **F9.8** Target SDK Android sesuai syarat Play terbaru saat rilis; uji edge-to-edge.
- [ ] **F9.9** Uji tertutup 12+ penguji × 14 hari (syarat akun pribadi) → ajukan produksi.

✅ F9 selesai bila: merge ke main otomatis menghasilkan build internal testing dan
PWA staging; rilis produksi hanya lewat persetujuan manual.

---

## F10. Tes menyeluruh, keamanan, pemantauan (berjalan sejak F1)

Estimasi: 5 hari (tersebar).

**Tes**
- [ ] **F10.1** Unit & widget: semua tes lama tetap hijau; tes baru untuk repository
  Supabase memakai klien palsu.
- [ ] **F10.2** Integrasi: `integration_test` terhadap Supabase lokal. Untuk tes,
  JWT bergaya Firebase dibuat sendiri dan ditandatangani kunci lokal (emulator
  Firebase Auth tidak menghasilkan token yang diterima Supabase hosted).
- [ ] **F10.3** Alur utama per peran (P2.6): warga bayar → bendahara verifikasi →
  warga dapat kuitansi; satpam ronde penuh offline/online; pengurus terbitkan jadwal.
- [ ] **F10.4** Perangkat: Android murah RAM 2–3 GB, Android 15/16, iPhone PWA
  iOS 16.4+, sinyal lemah tiap gang (tasklist 7.3–7.4).
- [ ] **F10.5** Uji pulihkan backup ke proyek staging (tasklist 7.6).

**Keamanan & privasi**
- [ ] **F10.6** Tidak ada kunci rahasia di repo/APK (`service_role`, service account);
  pindai dengan `gitleaks` di CI.
- [ ] **F10.7** Batas laju RPC sensitif (buat komplek, pendaftaran, PIN, upload).
- [ ] **F10.8** Hapus akun & data pribadi atas permintaan (Play + UU PDP); data
  keuangan komplek dianonimkan, bukan dihapus.
- [ ] **F10.9** Audit log tetap tidak bisa diubah setelah pindah ke UID teks.

**Pemantauan**
- [ ] **F10.10** Crash Android: Firebase Crashlytics (gratis). Web: error ke tabel
  `client_errors`.
- [ ] **F10.11** Edge Function **`quota-check`** harian: ukuran DB, Storage, egress,
  jumlah MAU → P29 + notifikasi ke admin sistem di 80%.
- [ ] **F10.12** Backup harian: GitHub Actions `pg_dump` (skema + data) → enkripsi →
  Google Drive layanan, simpan 30 hari (tasklist 1.16).
- [ ] **F10.13** Cegah proyek di-pause (1 minggu tanpa aktivitas) selama masa
  sepi uji: ping terjadwal ringan dari GitHub Actions.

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

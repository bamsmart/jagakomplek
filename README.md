# jaga_komplek

Patroli satpam terpantau, iuran tercatat, warga tenang

> **README ini adalah sumber kebenaran tunggal** untuk Aplikasi Komplek Perumahan.
> Kalau ada perbedaan antara README ini dan dokumen lain, yang dipakai adalah README ini.
> Setiap perubahan keputusan harus dicatat di sini dulu.

## Isi folder dokumentasi

| File | Isi |
| --- | --- |
| [`docs/tasklist.md`](docs/tasklist.md) | Daftar tugas teknis, temuan audit, edge case, & matriks cakupan use case |
| [`docs/status-sinkron-server.md`](docs/status-sinkron-server.md) | Status sinkronisasi aksi aplikasi ke server Supabase (Cloud vs Lokal) |
| [`docs/tasklist-golive-supabase-firebase.md`](docs/tasklist-golive-supabase-firebase.md) | Langkah provisioning akun, Supabase/Firebase, CI/CD, pilot, & Play Store |
| [`docs/panduan-rilis-otomatis.md`](docs/panduan-rilis-otomatis.md) | Rilis Android via tag: Firebase App Distribution & Google Play internal testing |
| [`docs/desain/screens/`](docs/desain/screens/) | 98 layar desain UI: `P..` web admin pengurus, `S..` aplikasi satpam, `W..` aplikasi warga |
| [`docs/desain/canvas.json`](docs/desain/canvas.json) | Susunan kanvas desain |
| [`docs/rancangan/Rancangan-Aplikasi-Komplek.md`](docs/rancangan/Rancangan-Aplikasi-Komplek.md) | Dokumen rancangan lengkap (isinya sama dengan bagian *Rancangan aplikasi* di README ini, per 20 Des 2026) |
| [`docs/usecase/Onboarding.md`](docs/usecase/Onboarding.md) | Use case onboarding lengkap: komplek baru, undangan dan persetujuan pengurus, warga dan penyewa, mengeluarkan warga, satpam, HP Pos, hapus akun, dan alur yang belum tertutup |
| [`docs/usecase/Pergantian_pengurus.md`](docs/usecase/Pergantian_pengurus.md) | Use case pergantian pengurus dan serah terima jabatan (Tahap 1–5) |
| [`docs/usecase/Absen_satpam.md`](docs/usecase/Absen_satpam.md) | Use case absen satpam: masuk shift, titik lokasi absen, izin sekali pakai, akhiri shift, dan pencegahan kecurangan |
| [`docs/tasklist-security-abuse.md`](docs/tasklist-security-abuse.md) | Daftar celah penyalahgunaan AB-01 sampai AB-31, perbaikan, dan status PR-nya |
| [`docs/panduan-penerapan-keamanan.md`](docs/panduan-penerapan-keamanan.md) | Urutan migrasi, fungsi server, jadwal pg_cron, dan pengaturan konsol untuk perbaikan keamanan |
| [`docs/panduan-secrets-dan-konfigurasi.md`](docs/panduan-secrets-dan-konfigurasi.md) | Rujukan tunggal seluruh secret, token, Supabase Vault, GitHub Secrets/Variables, dan `.env` (dapat nilainya dari mana & ditaruh di mana) |
| [`docs/panduan-backup-dan-pulihkan.md`](docs/panduan-backup-dan-pulihkan.md) | Cara mengaktifkan backup harian, membuat backup manual, dan memulihkannya |
| [`docs/tasklist-next.md`](docs/tasklist-next.md), [`docs/tasklist-edgecase-advance.md`](docs/tasklist-edgecase-advance.md) | Tugas berikutnya dan edge case lanjutan |
| [`docs/skenario-uat-dan-golive.md`](docs/skenario-uat-dan-golive.md) | Skenario uji penerimaan dan go-live |
| [`docs/panduan-uji-hp-fisik.md`](docs/panduan-uji-hp-fisik.md), [`docs/panduan-reset-staging.md`](docs/panduan-reset-staging.md), [`docs/panduan-tahap0-akun.md`](docs/panduan-tahap0-akun.md) | Uji di HP fisik, reset data staging, dan persiapan akun tahap 0 |
| [`docs/kebijakan-privasi-dan-hapus-akun.md`](docs/kebijakan-privasi-dan-hapus-akun.md) | Kebijakan privasi dan cara hapus akun |
| [`docs/upgrade-flutter.md`](docs/upgrade-flutter.md) | Catatan naik versi Flutter |

Sumber online: [dokumen rancangan](https://claude.ai/artifact/8t52MRBfANQrhb6a7NNQQE) · [desain layar](https://claude.ai/artifact/RDVCHw7L7LzAXubPKN51j8)

## Menjalankan proyek

```bash
flutter pub get

# Mode demo (data contoh, tanpa server)
flutter run --flavor demo -t lib/main_demo.dart

# Mode server sungguhan (login Google + Supabase) di HP Android fisik
cp .env.example .env    # lalu isi nilainya, DEMO_MODE=false
flutter run --flavor prod --dart-define-from-file=.env

flutter run -d chrome --dart-define-from-file=.env  # versi web / PWA
```

Aplikasi Android punya dua *flavor*, jadi `--flavor` wajib diisi. Tanpa
`--dart-define-from-file=.env`, aplikasi jalan dalam mode demo. Untuk login
Google di HP, SHA-1 dan SHA-256 dari keystore debug (`cd android && ./gradlew
signingReport`) harus didaftarkan di Firebase.

Di layar Masuk ada dua jalan: data contoh pilot (Komplek Melati Asri) untuk mencoba semua fitur, atau **Buat komplek baru** untuk mencoba alur mulai pakai dari nol. Selama aplikasi belum tersambung ke server, data komplek baru hanya tersimpan di HP itu.

## Rilis Android (Firebase App Distribution & Google Play)

Rilis Android dipicu oleh **tag Git**, bukan oleh push biasa. Workflow-nya
`.github/workflows/release.yml` ("Rilis Android (tag)"). Langkah setup lengkap
(keystore, service account, grup tester, upload pertama ke Play) ada di
[`docs/panduan-rilis-otomatis.md`](docs/panduan-rilis-otomatis.md).

| Tag | Hasil build | Tujuan |
| --- | --- | --- |
| `vX.Y.Z-beta.N`, mis. `v1.0.0-beta.1` | APK rilis (flavor `prod`) | Firebase App Distribution, grup tester `internal-team` |
| `vX.Y.Z`, mis. `v1.0.0` | AAB rilis (flavor `prod`) | Google Play, jalur **Internal testing** |

- **versionName** diambil dari tag tanpa `v` (`1.0.0-beta.1` atau `1.0.0`).
- **versionCode** = nomor run workflow + `VERSION_CODE_OFFSET` (bawaan 10000), jadi selalu naik dan tidak pernah dobel di Play.
- `flutter test` dijalankan dulu. Kalau tes gagal, tidak ada yang diunggah.
- APK/AAB juga disimpan sebagai artifact di halaman run GitHub Actions selama 30 hari.
- Promosi dari Internal testing ke Closed/Production dilakukan manual di Play Console.
- Tag dengan pola lain (`v1.2`, `1.2.0`, `v1.2.0-rc1`) langsung gagal dengan pesan jelas.

### Cara merilis

Tag harus dibuat **dan di-push** ke GitHub. Tag yang hanya ada di laptop tidak
menjalankan apa pun.

```bash
git checkout main
git pull

# Beta untuk pengurus/satpam (Firebase App Distribution)
git tag v1.0.0-beta.1
git push origin v1.0.0-beta.1

# Versi final ke Google Play internal testing
git tag v1.0.0
git push origin v1.0.0

# Cek tag yang sudah ada
git tag                       # di laptop
git ls-remote --tags origin   # di GitHub
```

Supaya login Google jalan di APK beta, SHA-1 dan SHA-256 dari keystore upload harus didaftarkan di aplikasi Android proyek Firebase (lihat langkah 1 di panduan rilis).

Pantau hasilnya di tab **Actions → Rilis Android (tag)**. Tag yang salah bisa
dihapus dengan `git push origin :refs/tags/v1.0.0` lalu `git tag -d v1.0.0`.
Build yang sudah terunggah ke Firebase atau Play tidak ikut terhapus.

### Rilis ke Google Play Console

**Sebelum push tag final**, pastikan:

1. Run [`deploy.yml`](https://github.com/bamsmart/jagakomplek/actions/workflows/deploy.yml) terakhir di `main` sudah hijau, supaya server sesuai dengan aplikasi yang dirilis.
2. Secret `PLAY_SERVICE_ACCOUNT_JSON` sudah terisi. Tanpa secret ini workflow berhenti sebelum build, jadi AAB tidak terbentuk, termasuk untuk unggahan pertama yang manual.
3. Service account-nya sudah diundang di Play Console → **Users and permissions** (izin lengkap ada di [langkah 2 panduan rilis](docs/panduan-rilis-otomatis.md#langkah-2-service-account-google-cloud)).
4. Selama aplikasi masih berstatus draft di Play Console, variabel `PLAY_RELEASE_STATUS` berisi `draft`.
5. Nomor versi belum pernah dipakai. Kalau `v1.0.0` sudah ada, naikkan jadi `v1.0.1`.

**Unggahan pertama (manual, sekali saja).** Google Play belum menerima unggahan
otomatis sebelum aplikasi punya rilis pertama, jadi langkah *Unggah ke Google
Play* kemungkinan gagal. Itu wajar, karena AAB sudah disimpan lebih dulu:

1. Buka run tag itu di [Actions](https://github.com/bamsmart/jagakomplek/actions/workflows/release.yml), lalu unduh artifact `jaga-komplek-v1.0.0`.
2. Ekstrak dan ambil `app-prod-release.aab`.
3. Di Play Console, buka **Testing → Internal testing → Create new release**, unggah AAB itu, lalu **Start rollout to Internal testing**.
4. Jangan jalankan ulang run yang gagal tadi. Nomor versionCode-nya sama dan sudah terpakai, jadi Play akan menolaknya. Rilis berikutnya memakai tag baru.
5. Daftarkan SHA-1 dan SHA-256 *App signing key certificate* dari Play Console ke Firebase, supaya login Google jalan di versi dari Play ([langkah 5 panduan rilis](docs/panduan-rilis-otomatis.md#langkah-5-opsional-app-links-setelah-play-app-signing-aktif)).

**Rilis berikutnya (otomatis).** Cukup push tag `vX.Y.Z` baru; AAB masuk sendiri
ke Internal testing. Kalau `PLAY_RELEASE_STATUS` masih `draft`, tekan **Start
rollout** sendiri di Play Console. Setelah aplikasi aktif, hapus variabel itu
supaya rilis langsung tersedia untuk tester.

Naik dari Internal testing ke Production tetap dilakukan di Play Console.

### Di mana menyimpan secret

Proyek ini hanya punya **satu project Supabase, dan itu production**. Di
GitHub, `staging` dan `production` hanyalah nama tempat menyimpan secret
(GitHub Environments). Keduanya boleh menunjuk ke Supabase yang sama.

- `deploy.yml` (jalan otomatis setiap push ke main) memakai Environment `staging`. Workflow ini menjalankan migrasi database dan memasang fungsi server `firebase-set-claims`, `send-push`, `quota-check`, dan `archive-photos`. Karena Supabase-nya satu, migrasi yang di-merge ke `main` langsung berlaku di server yang dipakai. Fungsi `cleanup-uploads` belum ikut dan dipasang manual (lihat [`docs/panduan-penerapan-keamanan.md`](docs/panduan-penerapan-keamanan.md)).
- `release.yml` (jalan saat tag di-push) memakai Environment `production`.

Cara paling simpel: simpan semua secret di **Repository secrets**
(Settings → Secrets and variables → Actions → tab *Secrets* → *Repository
secrets*). Secret di level repo terbaca oleh semua Environment, jadi cukup
diisi sekali. Kalau suatu nama secret diisi di Environment juga, nilai
Environment yang dipakai.

| Secret | Dipakai untuk | Keterangan |
| --- | --- | --- |
| `ANDROID_KEYSTORE_BASE64` | beta & final | Keystore upload dalam base64 (`base64 -i upload-keystore.jks \| pbcopy`) |
| `ANDROID_KEYSTORE_PASSWORD` | beta & final | Password keystore |
| `ANDROID_KEY_PASSWORD` | beta & final | Password key; boleh kosong bila sama dengan password keystore |
| `ANDROID_KEY_ALIAS` | beta & final | Alias key, mis. `upload` |
| `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` | beta & final | Dari Supabase → Project settings → API |
| `FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_ANDROID_API_KEY` | beta & final | Dari Firebase → Project settings |
| `FIREBASE_ANDROID_APP_ID` | beta & final | Format `1:xxxx:android:xxxx`; juga dipakai sebagai App ID App Distribution |
| `FIREBASE_STORAGE_BUCKET`, `GOOGLE_WEB_CLIENT_ID`, `GOOGLE_SERVICES_JSON_BASE64` | beta & final | Opsional |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | beta → Firebase | Isi lengkap JSON service account dengan role *Firebase App Distribution Admin* |
| `PLAY_SERVICE_ACCOUNT_JSON` | final → Play | Isi lengkap JSON service account yang diundang di Play Console; boleh JSON yang sama |
| `FIREBASE_WEB_VAPID_KEY` | PWA (`deploy.yml`) | Kunci Web Push dari Firebase → Project settings → Cloud Messaging → Web Push certificates; tanpa ini PWA tidak bisa menerima notifikasi |

Variabel opsional (tab *Variables*): `VERSION_CODE_OFFSET` (bawaan `10000`),
`FIREBASE_TESTER_GROUPS` (bawaan `internal-team`), `PLAY_RELEASE_STATUS`
(bawaan `completed`; isi `draft` selama aplikasi masih berstatus draft di Play).

### Langkah "Cek secrets rilis"

Langkah pertama di job build memeriksa semua secret yang wajib untuk jalur tag
itu (beta butuh `FIREBASE_SERVICE_ACCOUNT_JSON`, final butuh
`PLAY_SERVICE_ACCOUNT_JSON`, keduanya butuh keystore, Supabase, dan Firebase).
Kalau ada yang kosong, workflow langsung berhenti sebelum build dan menulis
pesan seperti:

```
Secret belum diisi di Environment 'production': FIREBASE_SERVICE_ACCOUNT_JSON
```

Isi secret yang disebut (di Repository secrets atau Environment `production`),
lalu jalankan ulang run itu dengan **Re-run jobs**. Tag tidak perlu dibuat ulang.
Nilai secret tidak pernah ditampilkan di log.

---

## Rancangan aplikasi

Dec 8, 2026 · @Bams · diperbarui 20 Des 2026: serah terima jabatan v2 (migrasi `0078`), perbaikan keamanan AB-01 sampai AB-31 (migrasi `0079`–`0110`), pemindai QR patroli (`0098`), perapian keuangan/satpam/sinkronisasi (`0111`–`0117`), onboarding pengurus tanpa gantung & audit log terbaca (`0118`–`0121`), cron & FCM instan (`0122`–`0123`), kode unik penanda (`0124`), ubah nama perumahan (`0125`), pendaftaran warga tanpa buntu dan pengurus bisa mengeluarkan warga (`0140`–`0142`, 25 Des 2026), lokalisasi 5 bahasa, sanitasi & hardening kode, serta rilis Android lewat tag. Ringkasan aturan keamanan ada di [Keamanan dan pembatasan penyalahgunaan](#keamanan-dan-pembatasan-penyalahgunaan).

> **Status kode.** Dokumen ini mengikuti `main` per 20 Des 2026 (migrasi `0001`–`0125`, seluruh AB-01 sampai AB-31 termasuk PR #55 sudah masuk di `main`). Bagian pendaftaran warga mengikuti migrasi `0140`–`0142` (25 Des 2026). Fitur yang belum dibuat ditandai **belum dibuat**.

### Ringkasan

Satu aplikasi Flutter untuk warga dan satpam (Android, plus versi web untuk iPhone), ditambah web admin untuk pengurus, yang membuat iuran, patroli satpam, dan keuangan komplek transparan bagi semua warga.

Prinsip desain:

- **Simpel dulu.** Warga dan satpam cukup beberapa ketukan. Kalau rumit, orang tidak mau pakai. Isian yang tidak wajib selalu opsional dan tidak pernah menghalangi pengguna, dan setiap modul tambahan (buku tamu, kendaraan, paket, kegiatan, kerukunan) bisa dinyalakan atau dimatikan pengurus. Buku tamu mati secara default, dan keuangan cukup memakai satu rekening.
- **Transparan.** Status bayar tiap rumah dan laporan keuangan bisa dilihat semua warga.
- **Sulit dicurangi.** Foto langsung dari kamera, jam dari server, lokasi GPS, dan semua persetujuan tercatat siapa yang menyetujui.
- **Semua bisa diatur.** Nominal iuran, jadwal shift, interval patroli, nilai poin, dan jabatan pengurus diatur dari web admin, bukan di kode.
- **Ringan untuk pengurus.** Yang valid berjalan otomatis; pengurus hanya mengurus yang perlu dicek.
- **Siap dipakai siapa saja.** Komplek mana pun bisa mulai sendiri dari HP: wizard Buat komplek 4 langkah, lalu Persiapan komplek (undang pengurus, shift satpam, satpam aktif) dan kartu Kesiapan komplek, tanpa Excel, tanpa web admin, dan tanpa bantuan developer (lihat [Mulai pakai dari HP](#mulai-pakai-dari-hp)).

Modul utama:

1. Rumah dan warga (termasuk penyewa dan rumah kosong)
2. Iuran dan verifikasi bukti transfer
3. Satpam: shift, patroli, reminder, tukar shift
4. Poin, aktivitas tambahan, dan gaji satpam
5. Keuangan komplek
6. Keluhan warga
7. Pusat informasi: CCTV, sosmed, grup WhatsApp, satpam yang bertugas

### Peran pengguna

Ada tiga peran: warga, satpam, dan pengurus (ditambah peran warga **Pemeriksa Kas** untuk audit). Pengurus eksekutif kini memiliki **hak akses setara untuk mengatur seluruh fitur pengurus**, sementara jabatan tetap tercatat untuk kejelasan tanggung jawab harian.

| Peran / Jabatan | Pakai | Bisa melakukan |
| --- | --- | --- |
| Warga (pemilik / penyewa) | Aplikasi mobile / PWA | Lihat tagihan dan kalender bayar rumahnya, upload bukti transfer, lapor **Titip Rumah** miliknya sendiri, lihat status bayar semua rumah, lihat laporan keuangan, kirim keluhan, lihat satpam yang bertugas, buka CCTV dan link komplek |
| Satpam | Aplikasi mobile | Login awal shift, patroli dengan foto, cek daftar **Titip Rumah** aktif beserta foto patroli, terima reminder, lapor aktivitas tambahan, ajukan tukar shift, lihat poin dan slip gajinya sendiri |
| Pengurus eksekutif (**Ketua, Bendahara, Koordinator Keamanan, Sekretaris**) | Aplikasi & web admin | **Akses penuh & setara ke semua fitur pengurus**: mengelola data warga/rumah, iuran, rekening, verifikasi transfer, pengeluaran, satpam (**tambah, ubah profil/gaji, hapus bila belum terjadwal, nonaktifkan bila sudah bekerja, & atur PIN custom**), buat QR HP pos, jadwal shift & gaji/kasbon, keluhan, titip rumah, serta pengaturan komplek (termasuk **nama perumahan**) |
| **Pemeriksa Kas** (2 warga non-pengurus) | Aplikasi & web admin (audit) | **Tetap baca-saja (read-only)** ke seluruh transaksi, bukti, dan audit log serta memberi tanda sudah diperiksa / persetujuan pencairan audit; tidak dapat mengubah data atau menyetujui operasional |

Aturan persetujuan: cukup **satu pengurus eksekutif** yang menyetujui, dan aplikasi selalu mencatat **siapa dan kapan** menyetujui. Pengecualian yang butuh **pengurus inti kedua** (lewat kartu **Perlu persetujuan pengurus** di beranda pengurus): perubahan gaji pokok satpam, pengeluaran di atas batas nominal tertentu, perubahan nomor rekening iuran, gabung rumah, mengubah rumah jadi kosong, kenaikan tarif lebih dari 2x (dibanding tarif bulan berjalan, `0113`), iuran tambahan lebih dari 2x iuran rutin, kelebihan transfer besar yang akan jadi saldo rumah, pendaftaran pemilik kedua untuk rumah yang sudah punya pemilik, pemberhentian pengurus, dan pengumuman yang berisi link atau nomor panjang (`0109`). Pengurus baru yang bergabung lewat undangan juga baru aktif setelah disetujui pengurus inti (bukan dirinya sendiri). Komplek yang hanya punya satu pengurus inti tetap bisa berjalan: sebagian besar langkah itu langsung berlaku dan pengurus lain diberi tahu bila nanti ada. Aturan anti-benturan kepentingan tetap berlaku: pengurus tidak bisa menyetujui pembayaran rumahnya sendiri, pengeluaran yang ia input, maupun keluhan/urusannya sendiri, dan tidak bisa mencatat bayar tunai, menggabungkan, atau mengubah status rumahnya sendiri. Rinciannya di [Keamanan dan pembatasan penyalahgunaan](#keamanan-dan-pembatasan-penyalahgunaan).

#### Pengurus juga warga

Pengurus memakai aplikasi dan membayar iuran seperti warga lain; jabatannya hanya peran tambahan pada akun warganya.

- **Satu akun, dua mode.** Di halaman profil ada pilihan **Mode warga** dan **Mode pengurus**. Mode warga sama persis dengan warga lain; mode pengurus membuka layar/panel pengurus (setara untuk seluruh pengurus eksekutif; baca-saja & audit untuk Pemeriksa Kas).
- **Tetap ditagih iuran** sesuai status rumahnya. Tidak ada potongan atau pembebasan iuran karena jabatan.
- **Bayar ke rekening pengurus lain (jika ada).** Bila komplek memakai lebih dari satu rekening, pengurus pemegang rekening mentransfer iuran rumahnya ke rekening pengurus lain (misalnya Rina ke Mandiri Hendra), supaya pengurus lain yang memverifikasi lewat mutasinya sendiri. Bila hanya ada satu rekening, pembayaran rumah pemegang rekening tetap diverifikasi pengurus lain lewat screenshot mutasi.
- **Tidak memverifikasi urusan sendiri:** pembayaran rumahnya, pengeluaran yang ia input, kasbon atau gaji keluarganya, maupun keluhan dari rumahnya selalu disetujui pengurus lain.
- **Ikut rating satpam sebagai warga**, kecuali rumah koordinator keamanan, karena ia sudah memberi nilai sebagai pengurus.
- **Tidak ikut lomba hadiah warga teraktif**, tetapi skor keaktifannya tetap tampil untuk dirinya sendiri.
- Saat masa jabatan selesai, mode pengurus hilang otomatis dan akunnya tetap berjalan sebagai akun warga.

### Tech stack dan arsitektur

Satu backend Supabase dipakai bersama oleh aplikasi Flutter (warga, satpam, dan pengurus) dan web admin, **untuk semua komplek sekaligus**. Setiap data diberi penanda `complex_id` dan Row Level Security memastikan satu komplek tidak bisa melihat data komplek lain, jadi komplek baru tidak perlu dibuatkan server sendiri.

| Bagian | Teknologi | Alasan |
| --- | --- | --- |
| Aplikasi mobile (warga + satpam, satu aplikasi, tampilan sesuai peran) | Flutter | Satu kode untuk Android dan iPhone, kamera dan GPS mudah diakses, mendukung mode offline |
| Web admin pengurus | Aplikasi Flutter yang sama, dibangun sebagai web/PWA (layar `P..` di `lib/ui/features/pengurus`) | Satu kode untuk semua peran. Rencana awal memakai Next.js; tidak ada proyek Next.js di repo ini |
| Database | Supabase Postgres | Relasional, cocok untuk tagihan, keuangan, dan riwayat |
| Login | Firebase Authentication (masuk dengan akun Google) sebagai *third-party auth* Supabase. Edge Function `firebase-set-claims` memberi klaim peran ke token Firebase. Satpam masuk dengan PIN + selfie | Warga tidak perlu ingat password, tanpa biaya SMS. Akun anonim Firebase hanya dipakai HP Pos dan tidak bisa mendaftar sebagai warga |
| Penyimpanan foto | Supabase Storage | Bukti transfer, foto patroli, nota, foto keluhan |
| Hak akses | Row Level Security Postgres | Satpam hanya lihat slipnya sendiri, warga hanya ubah data rumahnya |
| Tugas terjadwal | Supabase Edge Functions + pg\_cron | Membuat tagihan bulanan, reminder patroli, menandai patroli terlewat, menghitung slip gaji |
| Notifikasi | Firebase Cloud Messaging | Reminder satpam, status bayar, status keluhan |
| Baca bukti transfer | Google ML Kit (OCR di HP) | Membaca nominal, tanggal, dan nomor referensi tanpa biaya per gambar |
| Penyimpanan offline | Antrean kiriman (`offline_sync_queue.dart`) + cache snapshot lokal lengkap (`local_snapshot_cache.dart`, disimpan lewat `shared_preferences`) | Antrean foto patroli, bukti bayar, dan laporan saat tidak ada sinyal, plus cache lengkap tarif, rekening, rekonsiliasi, laporan, kasbon, dan aktivitas agar data tetap tampil saat offline. Rencana awal SQLite / Drift belum dipakai |
| Lokalisasi | `flutter_localizations` + `intl` (`l10n.yaml`, `lib/l10n/*.arb`, `RegionalLocalizationsDelegates`) | 5 bahasa: Indonesia (`id`), Inggris (`en`), Jawa (`jv`), Sunda (`su`), dan Betawi (`bew`) |
| Pemindai QR | `mobile_scanner` | Scan stiker QR di pos patroli (migrasi `0098`) |
| Hosting web (PWA) | Cloudflare Workers (aset statis, `wrangler.jsonc`), dideploy `deploy.yml` | Gratis, tanpa server sendiri |
| CI/CD | GitHub Actions: `ci.yml` (format, analyze, test, pgTAP, Deno, gitleaks), `deploy.yml` (migrasi, Edge Function, PWA, AAB), `release.yml` (rilis Android lewat tag), `backup-and-keepalive.yml` (backup harian dan cek jadwal) | Lihat README bagian Rilis Android dan `docs/panduan-rilis-otomatis.md` |

Aplikasi warga dan satpam dibuat sebagai **satu aplikasi**; menu yang tampil mengikuti peran akun. Ini memudahkan distribusi ke seluruh komplek. Distribusi tanpa biaya tambahan: dari kode Flutter yang sama dibuat dua bentuk. (1) Aplikasi Android untuk warga pengguna Android dan satpam, diterbitkan lewat akun Play Console milik Bams (pengembang Android) yang sudah ada dan terverifikasi, sehingga sesuai aturan verifikasi pengembang Android dan tanpa batas jumlah perangkat. (2) Versi web (PWA) untuk warga pengguna iPhone dan untuk web admin: buka link dari grup WhatsApp, lalu "Tambahkan ke Layar Utama". Di iPhone, notifikasi baru jalan setelah PWA dipasang ke layar utama. HP satpam (pos maupun pribadi) harus Android.

Biaya layanan: Rp0. Semua layanan dipakai dalam paket gratisnya; rinciannya ada di bagian Biaya nol.

### Biaya nol

Aplikasi ini dirancang tanpa biaya layanan bulanan maupun sekali bayar: semua layanan dipakai dalam paket gratisnya, dan fitur yang memungut biaya tidak dipakai.

| Kebutuhan | Pilihan gratis | Batas gratis yang relevan |
| --- | --- | --- |
| Login warga dan pengurus | Masuk dengan akun Google lewat Supabase Auth | Paket gratis Supabase: 50.000 pengguna aktif per bulan |
| Login satpam | PIN + selfie, tanpa SMS | — |
| Database, file, fungsi server | Supabase paket gratis | 500 MB database, 1 GB file, 5 GB egress, proyek berhenti jika 7 hari tidak dipakai |
| Notifikasi | Firebase Cloud Messaging | Gratis |
| Baca bukti transfer (OCR) | Google ML Kit di HP | Gratis, berjalan di HP |
| Laporan crash | Firebase Crashlytics + paket gratis Sentry | Gratis |
| Hosting versi web (PWA) dan web admin | Cloudflare Pages atau Firebase Hosting, alamat subdomain gratis (misalnya komplekkita.pages.dev) | Gratis; domain sendiri tidak dipakai karena berbayar tahunan |
| Distribusi aplikasi Android (warga dan satpam) | Play Store lewat akun Play Console Bams yang sudah ada (jalur tes tertutup atau publik) | Tanpa biaya tambahan; akun sudah terverifikasi, tanpa batas perangkat |
| Kode dan tugas terjadwal | GitHub + GitHub Actions | Gratis untuk repositori pribadi dalam kuota bulanan |
| Backup dan arsip foto | Google Drive akun komplek | 15 GB gratis |
| Peta | Tidak dipakai; cukup koordinat GPS | — |

#### Yang sengaja tidak dipakai

- **SMS OTP**: berbayar per SMS, diganti login Google.
- **Payment gateway** (Midtrans, Xendit): berbayar per transaksi; tetap pakai transfer + nominal unik + cocokkan mutasi.
- **Play Store dan App Store**: Play Store memakai akun Bams yang sudah ada; App Store tidak dipakai karena akun Apple berbayar tahunan, jadi warga iPhone memakai versi web (PWA).
- **Paket Pro Supabase**: semua batas dijaga lewat kompresi dan arsip foto.
- **Domain sendiri**: memakai subdomain gratis.

#### Distribusi Android dan aturan verifikasi pengembang

Sejak 30 September 2026, aplikasi yang dipasang di HP Android bersertifikat di Indonesia harus terdaftar atas nama pengembang terverifikasi, termasuk yang dibagikan di luar Play Store. Bams sudah punya akun Play Store, dan akun Play Console yang sudah terverifikasi otomatis memenuhi aturan ini. Karena itu aplikasi Android dibagikan lewat Play Store untuk semua warga Android dan satpam, tanpa batas jumlah perangkat dan tanpa biaya baru. Warga iPhone tetap memakai versi web (PWA).

#### Menjaga tetap di batas gratis

- Foto patroli dikompres ke sekitar 70 KB dan hanya disimpan 1 bulan di server, lalu dipindah ke Google Drive komplek.
- Daftar dan riwayat memakai thumbnail kecil supaya egress hemat.
- Aplikasi dipakai setiap hari oleh satpam, jadi proyek Supabase tidak akan berhenti karena 7 hari tidak dipakai.
- Admin sistem mendapat peringatan di 80% batas mana pun.

Biaya di luar layanan aplikasi, seperti bingkisan warga teraktif, dana lomba gang, dan gaji satpam, tetap dari kas komplek seperti biasa. Batas dan aturan layanan gratis bisa berubah, jadi dicek ulang saat mulai membangun dan setiap pemeriksaan tahunan.

### Rumah dan pendaftaran warga

Semua data berbasis **rumah**, bukan orang: tagihan menempel di rumah, jadi riwayat bayar tetap utuh walau penghuninya berganti.

Status rumah (diubah hanya oleh pengurus, tercatat siapa yang mengubah):

| Status | Arti |
| --- | --- |
| Dihuni pemilik | Pemilik tinggal di rumah itu |
| Disewakan | Ada penyewa aktif |
| Kosong | Tidak dihuni; komponen iuran yang ditagih mengikuti aturan rumah kosong |

Alur pendaftaran:

1. Pengurus membagikan **satu link undangan warga** (atau poster QR) ke grup WhatsApp. Daftar rumah tidak perlu diisi dulu.
2. Warga pasang aplikasi, buka link, masuk dengan akun Google, mengisi nomor HP untuk kontak, **mengetik blok dan nomor rumahnya sendiri**, lalu menjawab **Anda di rumah ini sebagai** (pemilik, penyewa, atau keluarga) dan **Siapa yang menempati rumah ini?** (tidak ditanyakan kepada penyewa; rumahnya selalu tercatat disewa). Kode komplek dari link tidak tampil di formulir. Aplikasi memberi tahu kalau rumah itu sudah ada di daftar atau belum.
3. Pengurus cukup mengetuk **Setujui** supaya orang luar tidak bisa masuk. Kalau rumahnya belum ada di daftar, rumah itu **dibuat otomatis** saat disetujui, lengkap dengan kode unik 3 digit untuk nominal transfer dan tagihan mulai bulan berjalan.
4. Daftar rumah bisa juga diimpor dari Excel, tetapi ini opsional (item opsional di kartu Kesiapan komplek).

Penyewa:

- Pemilik (atau pengurus) mengajukan penyewa lewat menu **Daftarkan penyewa**. Setelah pengurus inti menyetujui, pemilik mendapat kabar berisi kode komplek, lalu penyewa memasang aplikasi dan mendaftar sendiri dengan nomor HP yang sama. Penyewa juga bisa langsung mendaftar sendiri tanpa diajukan pemilik. Keduanya disetujui pengurus inti.
- Tanggal akhir sewa dicatat (opsional). Mengajukan lagi penyewa yang sudah tinggal berarti memperpanjang sewanya. Saat penyewa pindah, pengurus inti mengeluarkannya dari rumah; data rumah dan riwayat bayar tetap aman.
- Pemilik tetap bisa melihat tagihan rumahnya walau sedang disewakan. Siapa pun penghuninya bisa membayar.

Satu rumah bisa punya beberapa akun (misalnya suami dan istri) yang terhubung ke rumah yang sama. Status tiap orang (Pemilik, Penyewa, Keluarga) tampil di samping namanya di daftar dan detail rumah pengurus serta di Profil. Anggota keluarga pengurus tidak ikut mendapat menu pengurus; akses itu melekat pada akun yang memegang jabatan.

Mengeluarkan warga (`0142`):

- Kalau ada yang pindah atau salah disetujui, pengurus inti membuka detail rumah, menekan **Keluarkan** di samping namanya, dan menulis alasan. Pengurus tidak bisa mengeluarkan dirinya sendiri.
- Tagihan, riwayat bayar, dan status rumah tidak berubah. Kalau rumahnya jadi kosong, pengurus mengubah statusnya sendiri.
- Orang yang tidak punya rumah lain, jabatan, atau tugas satpam di komplek itu kehilangan akses, melihat alasannya, dan bisa mendaftar lagi.

#### Ubah profil sendiri

- Di halaman **Profil & menu lainnya**, tombol **Ubah** di kartu rumah membuka lembar **Ubah profil**: nama pemilik/penghuni dan nomor WhatsApp.
- **Nama** langsung tersimpan dan ikut berubah di daftar rumah serta kuitansi (`update_my_profile`).
- **Nomor WhatsApp** harus nomor HP Indonesia (diawali 08, sama dengan aturan server). Nomor pertama langsung tersimpan; ganti nomor diajukan ke ketua atau sekretaris dan nomor lama tetap dipakai sampai disetujui. Nomor yang masih menunggu persetujuan ditampilkan di lembar itu. Paling banyak 3 kali ganti nomor per minggu (`0102`).
- Pengurus yang sudah punya rumah juga bisa membetulkan blok/nomor rumahnya dari lembar yang sama (**Ubah blok / nomor rumah**), jadi kartu profil cukup punya satu tombol ubah.

#### Pemilik meninggal atau ahli waris belum jelas

- Pengurus menandai rumah dengan status tambahan **"Proses ahli waris"**. Akun pemilik dinonaktifkan, tetapi data dan riwayat rumah tetap utuh.
- Tagihan tetap berjalan dan menempel di rumah; siapa pun boleh membayar. Penyewa yang ada tetap aktif.
- Pengurus bisa mendaftarkan satu **perwakilan keluarga** sementara sebagai kontak, setelah keluarga menunjukkan surat keterangan waris atau kesepakatan keluarga. Aplikasi hanya mencatat bahwa dokumen sudah diperiksa, tanpa menyimpan salinannya.
- Setelah ahli waris jelas, pengurus menetapkan pemilik baru, lalu tunggakan dan riwayat berpindah bersama rumahnya.
- Aplikasi tidak memutuskan sengketa; urusan hukumnya diselesaikan keluarga di luar aplikasi.

### Iuran dan verifikasi pembayaran

Tiap rumah punya kalender tagihan per bulan, dirinci per item, dan semua warga bisa melihat status lunas atau belum tiap rumah.

#### Komponen iuran

- **Iuran rutin**: misalnya kebersihan dan keamanan, nominal diatur pengurus.
- **Aturan per status rumah**: tiap komponen punya centang status rumah mana yang ditagih. Default: rumah dihuni dan disewakan bayar keamanan Rp100.000 + kebersihan Rp100.000 = Rp200.000 per bulan; rumah kosong diatur per rumah oleh pengurus, bayar keamanan saja (Rp100.000) atau dibebaskan.
- **Iuran tambahan (ad hoc)**: contoh "CCTV Rp50.000 per bulan selama 6 bulan" atau "Pagar". Pengurus mengisi nama, nominal per bulan, bulan mulai, jumlah bulan, dan status rumah yang ditagih. Tagihan otomatis muncul di semua rumah yang memenuhi syarat.
- Perubahan nominal berlaku mulai bulan berikutnya; tagihan yang sudah terbit tidak berubah.

#### Tampilan per rumah

- **Kalender bulanan berkelanjutan**: tiap bulan berwarna hijau (lunas), kuning (menunggu verifikasi), merah (belum bayar), abu-abu (tidak ditagih).
- **Rincian per item**: keamanan, kebersihan, lalu iuran tambahan dengan progres, misalnya "CCTV, cicilan 2 dari 6".
- **Total tunggakan** di bagian atas.
- Daftar semua rumah dengan status bulan ini, bisa dilihat semua warga (keputusan: transparan). Daftar per rumah ada di menu dalam (Kas komplek → Status bayar). Beranda memberi dorongan secara pribadi tanpa memajang nomor rumah tetangga: kartu iuran menampilkan progres komplek ("32 dari 40 rumah sudah lunas"). Jika rumah itu belum bayar, kartu berwarna merah dengan tulisan "Rumah Anda termasuk 5 rumah yang belum bayar bulan ini"; jika sudah lunas, kartu hijau dengan ucapan terima kasih. Satu ketukan pada progres membuka daftar lengkap. Yang ditampilkan hanya nomor rumah, tanpa nominal; rumah yang sudah transfer dan menunggu dicek dipisahkan sehingga tidak ikut tampil sebagai belum bayar, dan rumah kosong yang dibebaskan tidak ditampilkan.

#### Alur bayar

1. Warga tekan **Bayar**, pilih bulan yang mau dibayar: satu bulan, beberapa bulan, atau setahun penuh. Total dihitung otomatis.
2. Warga memilih rekening tujuan (jika komplek hanya punya satu rekening, langsung terpilih), lalu aplikasi menampilkan nomor rekening itu dan **nominal unik** rumah itu (total + kode rumah di tiga digit terakhir, misalnya Rp150.012 untuk rumah A-12).
3. Warga transfer, lalu upload screenshot bukti.
4. Pengurus pemilik rekening tujuan melihat daftar "menunggu verifikasi", mencocokkan dengan mutasi rekening, lalu tekan **Terima** atau **Tolak** (dengan alasan). Bisa terima banyak sekaligus.
5. Setelah diterima, semua bulan yang dipilih langsung tercentang lunas, warga dapat notifikasi, dan pemasukan otomatis tercatat di keuangan komplek.

Bayar tunai ke bendahara juga bisa: bendahara mencatat pembayaran manual dengan foto kuitansi.

#### Pembayaran lintas tahun

Tagihan berjalan sebagai deretan bulan yang tidak terputus di Desember, sehingga pembayaran dan tunggakan yang melewati pergantian tahun tercatat dengan benar.

- Kalender bisa digeser ke tahun sebelumnya dan berikutnya; tunggakan tahun lalu tetap tampil merah sampai dibayar.
- Warga bisa bayar rentang bulan lintas tahun, misalnya Juli 2026 sampai Juni 2027, dalam satu pembayaran.
- Saat membayar, **bulan tunggakan terlama diisi lebih dulu**, kecuali warga memilih bulan tertentu dan pengurus menyetujuinya.
- Jika nominal iuran naik, bulan yang sudah lunas dibayar di muka tetap tercatat lunas, tetapi selisih kenaikannya ditagihkan untuk bulan-bulan yang jatuh di tahun berjalan tarif baru. Selisih muncul sebagai item terpisah "Selisih kenaikan tarif" di tagihan bulan pertama tarif baru dan boleh dibayar sekaligus. Bulan yang dibayar di muka untuk tahun berikutnya ditagih selisihnya saat tahun itu mulai berjalan.
- Di laporan keuangan, uang dicatat sebagai pemasukan pada bulan diterima. Laporan juga menampilkan total **iuran dibayar di muka** untuk bulan-bulan mendatang, supaya kas tidak terlihat lebih besar dari yang sebenarnya menjadi hak bulan berjalan.

#### Perubahan tarif iuran

1. Bendahara membuka pengaturan iuran di web admin, mengisi tarif baru dan bulan mulai berlaku (minimal bulan depan).
2. Pengurus lain menyetujui; tercatat siapa dan kapan.
3. Tarif lama tetap tersimpan sebagai riwayat. Bulan sebelumnya tidak berubah. Untuk bulan yang sudah lunas di muka dalam tahun berjalan tarif baru, aplikasi otomatis membuat tagihan selisih dan memberi tahu rumah yang bersangkutan.
4. Aplikasi otomatis mengirim notifikasi ke semua warga, memasang pengumuman di beranda, dan menyiapkan pesan siap salin untuk grup WhatsApp.
5. Tagihan mulai bulan berlaku otomatis memakai tarif baru, tanpa diubah satu per satu.

Sejak migrasi `0091` (AB-26), kenaikan tarif lebih dari 2x dan iuran tambahan lebih dari 2x iuran rutin bulanan menunggu persetujuan pengurus lain lewat kartu **Perlu persetujuan pengurus**. Kenaikan tarif dan iuran tambahan otomatis diumumkan ke warga.

##### Rekening tujuan iuran

- Rekening pertama dan ganti label rekening langsung berlaku.
- **Mengganti nomor rekening** perlu disetujui pengurus inti lain dan baru berlaku **24 jam setelah disetujui**. Pengurus lain diberi tahu (migrasi `0080`, AB-02). Pengajuan bisa dibatalkan sebelum berlaku.
- Pengumuman tidak boleh menjadi jalan pintas untuk rekening lain: pengumuman yang berisi link atau nomor panjang diberi peringatan "bayar iuran hanya ke rekening di halaman pembayaran aplikasi" (`0109`).

#### Nominal unik dalam pembukuan

Kode unik ditambahkan sebagai rupiah di belakang total, misalnya rumah nomor 12 membayar Rp200.012. Kelebihan Rp12 dicatat otomatis sebagai pemasukan lain-lain "kode unik", sehingga saldo aplikasi tetap sama persis dengan mutasi rekening.

**Kode unik hanya penanda, bukan syarat (PR #63, `0124`).** Syarat pembayaran sah hanya satu: **nominal transfer tidak kurang dari tagihan**. Kode unik dipisahkan sebagai pemasukan lain-lain hanya bila sisa transfer tetap menutup tagihan; warga yang transfer tepat sebesar tagihan (tanpa kode unik) tetap lunas. Bukti tanpa kode unik tidak lagi ditandai mencurigakan, cek kemiripan struk menganggap nominal ≥ tagihan sebagai sesuai, dan verifikasi di server (`app.verify_payment_atomic_impl`) memakai aturan yang sama, jadi bukti lama yang masih menunggu ikut beres tanpa kirim ulang.

#### Pencegahan bukti palsu

- **Nominal unik per rumah** membuat setiap transfer bisa dicocokkan dengan mutasi bank. Ini lapisan paling kuat.
- **OCR** membaca nominal, tanggal, dan nomor referensi dari screenshot. Kalau nominal atau tanggal tidak cocok, pembayaran ditandai merah untuk dicek.
- **Cek duplikat**: nomor referensi atau gambar yang sama (dicek dengan hash gambar) yang pernah dipakai langsung ditandai.
- **Bukti dari kamera atau galeri** boleh, tapi metadata gambar dicatat.
- **Keputusan akhir tetap di bendahara** setelah cek mutasi. Pembayaran tidak pernah diterima otomatis hanya dari screenshot.
- **Batas kiriman bukti (`0092`–`0094`):** foto bukti wajib, hanya untuk bulan yang memang bertagihan, paling banyak 24 bulan sekali kirim, dengan nominal wajar dan batas jumlah kiriman yang menunggu. Notifikasi ke bendahara digabung supaya tidak membanjiri.
- **Bukti yang sama tidak bisa dipakai dua kali** (dicek di server, bukan hanya di HP). Bukti yang mirip bukti lama tetap bisa disetujui bendahara dengan menulis alasannya.
- **Batas 3 kali perbaikan bukti dihitung per pengirim**, jadi pemilik tidak ikut terkunci oleh kiriman penyewa. Kalau batas tercapai, warga menekan **Minta dibuka** dan pengurus menyetujuinya dari kartu persetujuan.
- **Kelebihan transfer besar** (di atas Rp1 juta atau di atas 3x tagihan) baru menjadi saldo rumah setelah pengurus inti kedua setuju. Pembayarannya sendiri tetap diterima.
- Payment gateway (Midtrans, Xendit, dan sejenisnya) tidak dipakai, karena memungut biaya per transaksi.

#### Pengingat

- Notifikasi otomatis ke rumah yang belum bayar, misalnya tanggal 5 dan 15 tiap bulan (bisa diatur).
- Rekap tunggakan per rumah untuk pengurus.

#### Kuitansi

- Setiap pembayaran yang sudah diterima otomatis menghasilkan **kuitansi PDF** yang bisa diunduh warga dari riwayat bayar.
- Isinya: nomor kuitansi unik, rumah, bulan yang dibayar, rincian per komponen, tanggal, rekening tujuan, dan nama pengurus yang memverifikasi.
- Ada kode QR yang membuka halaman cek keaslian kuitansi, sehingga kuitansi palsu mudah ketahuan.
- Warga juga bisa mengunduh **surat keterangan lunas** (tidak ada tunggakan sampai bulan tertentu), misalnya untuk keperluan pindah atau jual rumah.

#### Aturan tambahan iuran

- **Tidak ada denda keterlambatan.** Tunggakan hanya ditampilkan dan diingatkan.
- **Rumah usaha** (warung, kos-kosan) diperlakukan sama seperti rumah dihuni; tidak ada tarif khusus.
- **Rumah yang digabung** (misalnya A-12 dan A-13 menjadi satu bangunan) dihitung **satu rumah**, dengan satu tagihan. Pengurus menggabungkan datanya, riwayat bayar kedua nomor tetap tersimpan, dan kode unik memakai nomor pertama.
- **Keringanan dan cicilan tunggakan** belum diatur di versi pertama. Pengurus bisa menulis catatan kesepakatan di data rumah, sedangkan tagihannya tetap tampil belum lunas sampai dibayar.

### Satpam: shift, patroli, dan pencegahan curang

Satpam cukup menekan satu tombol **Patroli** tiap jadwal; kamera terbuka, foto dicap jam server dan lokasi GPS, dan yang valid langsung tercatat tanpa perlu persetujuan.

#### Shift

Pengurus memilih **2 atau 3 shift** per hari di langkah Persiapan komplek (dan bisa diubah lagi kapan saja dari kartu Kesiapan komplek). Yang diatur cukup **jam mulai** tiap shift; jam selesai otomatis sama dengan jam mulai shift berikutnya.

| Pilihan | Bawaan | Catatan |
| --- | --- | --- |
| 3 shift (8 jam) | Pagi 06.00–14.00, Siang 14.00–22.00, Malam 22.00–06.00 | Bawaan komplek baru |
| 2 shift (12 jam) | Pagi 06.00–18.00, Malam 18.00–06.00 | Dua shift selalu Pagi dan Malam |

Aturan yang dicek di aplikasi dan di server (`set_shift_configs`):

- Semua shift harus **bersambung dan menutup 24 jam**: tiap shift mulai di jam berbeda dan selesai tepat saat shift lain mulai. Jam yang tumpang tindih atau berlubang ditolak, walaupun totalnya 24 jam.
- Jam berupa angka bulat 0 sampai 23. Shift malam yang melewati tengah malam diperbolehkan.
- Setiap pengurus eksekutif (`ketua`, `bendahara`, `koordinator keamanan`, `sekretaris`) dapat mengubah shift; **pemeriksa kas** tetap baca-saja.
- Shift yang tidak dipakai lagi **dinonaktifkan, bukan dihapus**, supaya riwayat absensi lama tetap utuh. Jadwal ke depan untuk shift itu yang belum ada absensinya ikut dihapus.

Jadwal:

- Penerbitan jadwal dilakukan di **halaman Terbitkan Jadwal Shift tersendiri** (terpisah dari halaman Tambah Satpam dan halaman Buat QR HP Pos), dengan satu ketukan **Terbitkan jadwal & selesai**. Titik patroli tidak lagi wajib sebelum jadwal terbit; titik patroli tetap ada sebagai item di kartu Kesiapan komplek.
- Pengurus eksekutif dapat menyusun ulang jadwal bulanan (siapa jaga shift apa, tanggal berapa). Shift yang sudah lewat atau sudah ada absensinya tidak diubah.
- Warga melihat di beranda aplikasi: **satpam yang bertugas sekarang**, dengan foto, nama, dan tombol telepon. **Selama jadwal satpam belum terbit, kartu satpam bertugas dan tombol rating satpam disembunyikan** dari beranda warga, supaya warga tidak melihat info kosong. Kartu tamu tetap tampil.
- Satpam yang mencoba masuk shift sebelum jadwal terbit mendapat pesan "Jadwal satpam belum diterbitkan".

#### Patroli

- Titik patroli = daftar gang, masing-masing dengan koordinat GPS dan radius (misalnya 30 meter), diatur pengurus.
- Interval inspeksi default **3 jam**, toleransi **15 menit**, keduanya bisa diatur.
- Jendela patroli dihitung dari awal shift setiap 3 jam dan dipotong di akhir shift: untuk shift 8 jam menjadi jam ke-0–3, 3–6, dan 6–8, jadi 3 ronde per shift dan 9 ronde per hari. Satu ronde = minimal 3 foto di setiap gang (3 gang, jadi minimal 9 foto) dalam jendela itu. Ketiga foto diambil berurutan dalam satu kunjungan dari sudut berbeda, dengan jeda minimal 5 detik; foto yang identik atau terlalu mirip ditolak dan harus diulang. Satpam memilih gang, kamera terbuka, foto diambil.
- Ronde lengkap tepat waktu = **valid**. Ronde yang lewat batas atau gang yang terlewat = **terlewat**, dan dipotong sesuai aturan.
- **Foto patroli hanya diterima dari satpam yang sedang shift** (absen masuk tercatat), dari HP satpam itu atau HP Pos tempat ia masuk shift (`0089`, `0106`).
- **Foto tidak bisa dipakai ulang:** foto yang sama ditolak dalam 30 hari. Foto yang jauh dari titik (lebih dari 75 meter atau radius titik itu) atau diambil lebih dari 2 jam sebelum dikirim **ditandai** untuk dicek pengurus, tidak ditolak (`0101`).

##### Scan QR di pos patroli

Supaya terbukti satpam benar-benar berdiri di pos, tiap titik patroli punya stiker QR (migrasi `0098`, PR #51).

1. Pengurus membuka **Pengaturan → Lihat QR pos untuk dicetak**, mencetak QR tiap pos beserta **kode cadangan 8 huruf** di bawahnya, lalu menempelnya di pos.
2. Di tiap pos satpam menekan **Scan QR pos**, memindai stiker, lalu mengambil foto. Satu scan berlaku 15 menit untuk pos itu. Kalau kamera tidak bisa membaca stiker, satpam menekan **Ketik kode** dan mengetik kode cadangan.
3. Pemeriksaan QR **baru berlaku setelah pengurus menyalakan Wajib scan QR di pos patroli** (modul `qrCheckpoint`), supaya patroli tidak terhenti sebelum stiker terpasang. Sejak dinyalakan, server menolak foto patroli di pos tanpa QR atau kode cadangan pos itu.
4. Isi QR ikut tersimpan di antrean offline. Foto offline yang diambil sebelum modul dinyalakan (tanpa scan) ditolak saat terkirim, jadi nyalakan modul setelah antrean di HP satpam kosong.

#### Reminder

- Notifikasi ke HP satpam yang sedang bertugas saat jendela patroli dibuka, lalu sekali lagi 10 menit sebelum batas.
- Kalau lewat batas tanpa ronde lengkap, koordinator keamanan dapat notifikasi.

#### Tukar shift (backup)

1. Satpam yang berhalangan tekan **Minta Pengganti**, pilih tanggal, shift, dan nama pengganti, plus alasan.
2. Satpam pengganti menerima di aplikasinya.
3. Salah satu pengurus (jabatan keamanan atau ketua) menyetujui; tercatat siapa yang menyetujui.
4. Jadwal, reminder, patroli, dan poin otomatis pindah ke pengganti. Warga melihat nama pengganti.

Darurat: pengurus bisa langsung menunjuk pengganti dari web admin. Menggantikan dihitung sebagai shift biasa (tidak ada lembur).

#### Satpam cadangan, libur, dan pengganti

Pengganti bisa satpam tetap yang sedang atau baru selesai jaga, atau satpam cadangan; aplikasi menyarankan cadangan lebih dulu supaya tidak ada yang jaga terlalu lama.

**Satpam cadangan**

- Pengurus mendaftarkan 1–2 satpam cadangan dengan akun sendiri dan peran "Satpam cadangan". Mereka tidak masuk jadwal tetap.
- Dibayar **per shift** dengan tarif default Rp100.000 per shift (bisa diubah pengurus), direkap dalam slip bulanan sendiri.
- Aturan patroli, reminder, pencegahan curang, poin, dan potongan sama dengan satpam tetap.
- Cadangan ikut rating bulanan hanya jika jaga minimal 4 shift di bulan itu.

**Libur mingguan**

- Tiap satpam tetap mendapat 1 hari libur per minggu (default, bisa diubah), dijadwalkan bergilir oleh koordinator keamanan.
- Slot libur otomatis ditawarkan ke satpam cadangan. Dengan 3 satpam, perkiraannya sekitar 13 shift cadangan per bulan.
- Libur yang terjadwal tidak memotong gaji.

**Alur mencari pengganti** (untuk libur, izin, sakit, atau tukar shift)

1. Aplikasi menampilkan calon pengganti berurutan: satpam cadangan yang tersedia, lalu satpam tetap yang shift-nya bersebelahan.
2. Penawaran dikirim lewat notifikasi; yang pertama menerima mendapat shift itu.
3. Koordinator keamanan menyetujui. Untuk slot libur yang sudah terjadwal, persetujuan cukup sekali saat jadwal bulanan dibuat.
4. Jika belum ada yang menerima 2 jam sebelum shift, koordinator keamanan mendapat peringatan dan bisa menunjuk langsung.

**Batas jaga beruntun**

- Satpam tetap boleh jaga dua shift berturut-turut (maksimal 16 jam), tidak boleh tiga.
- Setelah dua shift beruntun, wajib istirahat minimal 8 jam sebelum shift berikutnya; aplikasi menolak penugasan yang melanggar.
- Shift tambahan satpam tetap dibayar dengan tarif per shift (gaji pokok dibagi jumlah shift terjadwal bulan itu).

**Lebaran dan libur panjang**

- Koordinator keamanan menyusun jadwal khusus minimal sebulan sebelumnya, dengan cadangan diprioritaskan untuk mengisi satpam yang pulang kampung.

**Rotasi adil**

- Jenis shift digilir per minggu (pagi → siang → malam) supaya tidak ada satpam yang jaga malam terus-menerus.
- Saat membuat jadwal otomatis, aplikasi menyeimbangkan jumlah shift malam dan jumlah shift akhir pekan tiap satpam dalam sebulan. Selisih lebih dari 2 shift ditandai untuk dicek sebelum diterbitkan.

**Mengubah jadwal yang sudah terbit**

- Pengurus bisa mengubah jadwal dari web admin kapan saja. Satpam yang terkena dapat notifikasi dan harus menekan **Oke** sebagai tanda sudah membaca.
- Kalau perubahan untuk shift dalam 24 jam ke depan belum di-Oke 2 jam sebelum shift, koordinator keamanan mendapat peringatan.
- Semua perubahan tercatat di riwayat: siapa yang mengubah, kapan, dan dari siapa ke siapa.

**Satpam keluar, masuk, atau diubah di tengah bulan**

- **Ubah data satpam:** pengurus eksekutif dapat mengubah profil satpam (nama, jenis tetap/cadangan, gaji pokok/upah per shift, mode HP pos/pribadi, dan nomor WA) kapan saja melalui tombol **Ubah** di layar Satpam.
- **Hapus vs Nonaktifkan satpam:**
  - Satpam yang **belum memiliki jadwal aktif atau riwayat tugas** dapat **dihapus secara permanen**.
  - Satpam yang **sudah memiliki jadwal aktif atau pernah bekerja** tidak dapat dihapus permanen agar riwayat absensi dan slip gaji tetap tersimpan, namun dapat **dinonaktifkan** (`isActive = false`) sehingga tidak muncul di jadwal baru.
  - Seluruh tindakan hapus dan nonaktifkan dilindungi oleh **dialog konfirmasi wajib**.
- **Tambah Satpam:** dialog/sheet tambah satpam otomatis ditutup setelah berhasil disimpan dan menampilkan `SnackBar` pemberitahuan.
- Satpam yang keluar: sisa jadwalnya otomatis dibuka menjadi tawaran untuk satpam cadangan dan satpam tetap lain, dengan alur mencari pengganti yang sama.
- Satpam baru: mulai masuk jadwal sejak tanggal mulai kerjanya.
- Gaji pokok keduanya dihitung dari shift masuk dibanding shift terjadwal miliknya sendiri, sehingga pembagi gaji ikut menyesuaikan dan tidak ada yang dirugikan.

##### Jadwal dan kehadiran yang tampil di aplikasi warga

Prinsip: **satu sumber data**. Jadwal (siapa seharusnya jaga) dan kehadiran (siapa yang benar-benar masuk, dari login PIN + selfie) disimpan di server. Aplikasi warga, satpam, dan web admin membaca dari sumber yang sama, jadi tidak ada versi jadwal yang berbeda.

- Kartu **Satpam bertugas sekarang** di aplikasi warga diambil dari **kehadiran**, bukan dari jadwal. Yang tampil adalah satpam yang sudah login di awal shift.
- Warga juga bisa melihat jadwal hari ini dan besok (hanya baca). Pengganti diberi label "Pengganti", tanpa alasan penggantiannya (sakit, izin) supaya privasi satpam terjaga.
- Tombol telepon selalu mengarah ke nomor yang sedang bertugas: nomor HP pos, atau nomor pribadi satpam yang sedang jaga. Nomor satpam cadangan hanya tampil selama ia bertugas.
- Data diperbarui seketika. Kalau HP warga sedang offline, kartu menampilkan "Diperbarui jam \[jam\]".
- Warga tidak mendapat notifikasi setiap kali jadwal berganti, supaya tidak berisik. Perubahan cukup terlihat di kartu.

| Keadaan | Yang tampil di aplikasi warga |
| --- | --- |
| Satpam terjadwal sudah login | Foto, nama, jam shift, tombol telepon |
| Pengganti sudah login | Sama, ditambah label "Pengganti" |
| Shift sudah mulai, belum ada yang login | "Pergantian jaga sedang berlangsung" + nomor koordinator keamanan |
| Slot kosong, belum ada pengganti | "Belum ada satpam bertugas" + nomor koordinator keamanan dan nomor darurat |
| Satpam memakai versi web darurat | Nama satpam dengan label "Mode darurat" |
| Satpam sebelumnya lanjut jaga karena pengganti terlambat | Satpam sebelumnya tetap tampil sampai pengganti login |

##### Edge case jadwal dan pergantian di tengah jalan

| Kasus | Aturan |
| --- | --- |
| Satpam terjadwal tidak login 15 menit setelah shift mulai | Koordinator keamanan mendapat peringatan. Slot otomatis ditawarkan ke cadangan. Satpam shift sebelumnya diminta bertahan bila masih dalam batas 16 jam. |
| Satpam sakit di tengah shift | Ia menekan **Minta pengganti sekarang**. Shift dibagi dua pada jam serah terima. Masing-masing dihitung proporsional jam jaganya, dibulatkan ke 0,5 shift. |
| Serah terima terjadi saat ronde patroli berjalan | Ronde itu menjadi tanggung jawab pengganti. Batas ronde diperpanjang 30 menit dari jam serah terima, supaya pengganti tidak langsung kena potongan. |
| Pengganti terlambat datang | Satpam sebelumnya tetap tercatat jaga sampai pengganti login, dalam batas 16 jam. Jam tambahannya dihitung proporsional. |
| Pengganti login di HP pos saat satpam sebelumnya masih login | Login pengganti menutup sesi sebelumnya dengan serah terima. Satu pos hanya punya satu satpam aktif. |
| Dua satpam menerima tawaran yang sama hampir bersamaan | Server hanya menerima yang pertama (dikunci di database). Yang kedua mendapat pesan "Shift sudah diambil". |
| Pengganti membatalkan setelah menerima | Lebih dari 2 jam sebelum shift: slot kembali ditawarkan. Kurang dari 2 jam: tercatat sebagai batal mendadak dan koordinator diberi tahu. |
| Tukar silang antar dua satpam | Kedua shift ditukar sekaligus dengan satu persetujuan. Kalau salah satu gagal, keduanya batal. |
| Shift malam melewati tengah malam (22.00–06.00) | Shift milik tanggal mulainya. Jam 01.00 warga tetap melihat satpam shift malam tanggal sebelumnya. Shift malam 31 Desember dihitung untuk bulan Desember. |
| Jam atau jumlah shift diubah di tengah bulan | Shift yang tetap dipakai langsung memakai jam baru. Shift yang dimatikan (misalnya dari 3 menjadi 2 shift) dinonaktifkan; jadwal ke depannya yang belum ada absensinya dihapus, lalu koordinator menerbitkan ulang jadwal sisa bulan itu. Absensi yang sudah terjadi tidak berubah. |
| Jam shift tumpang tindih atau berlubang (misalnya 06–14, 06–14, 14–22) | Ditolak di aplikasi dan di server dengan pesan "Jam shift harus bersambung". |
| Jumlah satpam tidak cukup untuk semua shift | Pembuat jadwal menandai slot kosong dan langsung menawarkannya ke cadangan. Jadwal tidak bisa diterbitkan sebelum slot kosong diisi atau disetujui tetap kosong oleh koordinator. |
| Jadwal hari yang sudah lewat perlu dikoreksi | Hanya koordinator keamanan, wajib dengan alasan, tercatat di riwayat. Setelah slip gaji bulan itu terbit, koreksi masuk sebagai penyesuaian di slip bulan berikutnya. |
| Rating dan keluhan warga untuk satpam | Selalu dikaitkan ke satpam yang benar-benar jaga saat itu (dari data kehadiran), bukan ke yang dijadwalkan. |
| Riwayat "siapa jaga tanggal X" | Diambil dari data kehadiran, jadi tetap benar walaupun jadwal berubah di tengah jalan. |

**Tes otomatis wajib untuk jadwal:** pergantian sebelum, tepat saat, dan sesudah shift mulai; serah terima saat ronde berjalan; shift malam lintas tanggal dan lintas bulan; dua penerima bersamaan; dan kartu "Satpam bertugas sekarang" di setiap keadaan pada tabel di atas.

#### HP satpam

Dua cara didukung dan bisa jalan bersamaan. **HP pos adalah bawaan**, HP pribadi adalah pilihan per satpam:

- **HP pos bersama (bawaan)**: pengurus membuka halaman **Buat QR HP Pos** (terpisah dari halaman Tambah Satpam) lalu memindai QR / menyalakan **Jadikan HP ini HP pos** di HP pos. Di halaman khusus **Tambah Satpam**, pengurus cukup mengisi nama dan memilih mode HP pos: pengurus bisa **menentukan PIN 6 angka secara manual (custom)** atau membiarkannya kosong agar dibuat acak otomatis oleh sistem (PIN lemah/berurutan ditolak). Saat ganti shift, satpam memilih namanya, memasukkan PIN, lalu selfie. Selfie inilah bukti siapa yang jaga, dan fotonya tampil di beranda warga. Satpam tidak perlu punya HP atau nomor WhatsApp sendiri. Di akhir shift akun otomatis keluar.
  - **Pemasangan HP Pos diperketat (`0087`):** QR pemasangan berlaku 3 menit. HP yang memindainya masuk status **menunggu persetujuan**, dan pengurus menyetujuinya di layar QR dalam 10 menit. HP Pos yang 72 jam tidak dipakai otomatis nonaktif dan perlu dipasang ulang.
  - Daftar **Titip Rumah** di HP Pos hanya terbuka saat ada satpam yang sedang masuk shift di HP Pos itu.
  - **PIN satpam di HP Pos untuk aksi penting (`0106`):** di HP Pos, kasbon, izin, dan akhiri shift hanya untuk satpam yang sedang masuk shift di HP itu, dan meminta PIN satpam itu sekali per aksi (berlaku 5 menit). PIN salah dihitung bersama PIN salah saat absen masuk.
- **HP pribadi (pilihan)**: pengurus mengirim link undangan ke WhatsApp satpam dari halaman **Tambah Satpam**. Satpam pasang aplikasi, membuka link, lalu membuat PIN sendiri. HP itu terikat ke satpam tersebut, jadi tidak perlu memilih nama setiap kali. Kelebihannya: pengingat patroli dan tawaran tukar shift langsung masuk ke HP satpam, termasuk saat libur. Tetap wajib selfie saat masuk shift. Supaya tidak bisa absen dari rumah, pengurus mengatur **titik absen** (`0131`, lihat `docs/usecase/Absen_satpam.md`). Satu satpam hanya aktif di satu HP pribadi; pindah HP lewat link baru dari pengurus. **Link satpam berlaku 24 jam** dan sekali pakai; setelah satpam membuka link, pengurus eksekutif menekan **Benar, ini HP-nya** di beranda pengurus sebelum HP itu aktif. Daftar satpam punya tombol **Link baru** (`0090`).
- **Atur PIN satpam oleh pengurus**: kalau satpam lupa atau pengurus ingin mengganti PIN satpam, pengurus eksekutif (ketua, bendahara, koordinator keamanan, sekretaris) mengetuk **Atur PIN** di daftar satpam lalu memilih **masukkan PIN 6 angka baru secara manual** atau **Buat acak**; PIN lama langsung tidak berlaku dan kunci 5 kali salah ikut terbuka.

#### Tanpa paket data (offline)

- Foto, lokasi GPS, dan waktu disimpan dulu di HP, lalu terkirim otomatis saat ada sinyal atau WiFi.
- GPS tetap jalan tanpa paket data.
- Waktu dicatat dari jam internal sistem (waktu sejak HP menyala), yang tidak bisa diubah pengguna, lalu dicocokkan server saat data masuk. Selisih yang janggal ditandai untuk dicek.
- Saran: pasang WiFi di pos satpam supaya data terkirim setiap kembali ke pos.

#### Pencegahan curang

| Celah | Pencegahan |
| --- | --- |
| Pakai foto lama | Foto hanya dari kamera di aplikasi, galeri tidak bisa dipilih |
| Mengubah jam HP | Jam dari server; saat offline pakai jam internal yang tidak bisa diubah |
| Foto dari satu tempat saja | GPS harus dalam radius gang yang dipilih |
| Aplikasi GPS palsu | Deteksi mock location di Android; ditandai mencurigakan |
| Dititipkan ke orang lain | Login PIN + selfie di awal shift; satu akun satu HP |
| Foto yang sama berulang | Hash foto dicek; foto mirip ditandai |

Yang ditandai mencurigakan masuk ke daftar cek koordinator keamanan. Yang normal tidak perlu disentuh pengurus.

### Rencana cadangan saat HP atau sistem bermasalah

Patroli dan tugas satpam tidak boleh berhenti hanya karena HP rusak atau aplikasi tidak bisa dibuka. Ada empat lapis cadangan, dari yang paling ketat sampai input manual, dan semuanya tercatat di audit log.

| Lapis | Kapan dipakai | Cara | Tingkat kepercayaan data |
| --- | --- | --- | --- |
| 1. HP pos cadangan | HP pribadi satpam rusak, hilang, atau baterai habis | Satpam masuk di HP Android cadangan di pos dengan PIN + selfie, sama seperti biasa | Penuh, seperti normal |
| 2. HP Android lain | Tidak ada HP cadangan | Masuk di HP Android lain (misalnya HP koordinator keamanan) dengan PIN + selfie. Perangkat baru disetujui koordinator dengan satu ketukan dari jarak jauh, berlaku sementara satu shift | Penuh, perangkat ditandai sementara |
| 3. Versi web darurat | Tidak ada HP Android sama sekali, misalnya hanya ada iPhone atau HP keluarga | Buka link satpam darurat di browser, masuk dengan PIN + selfie. Foto diambil lewat kamera browser, lokasi dari GPS browser, jam dari server | Ditandai "mode darurat" dan dicek koordinator, karena browser tidak bisa sepenuhnya memblokir pilihan galeri dan tidak bekerja offline |
| 4. Manual | Tidak ada perangkat, internet mati, atau server bermasalah | Satpam mengisi buku patroli kertas di pos (jam, gang, paraf) dan bisa mengirim foto lewat WhatsApp ke koordinator. Koordinator memasukkan "input susulan" di web admin paling lambat 48 jam, dengan alasan dan foto halaman buku | Ditandai "manual", wajib disetujui pengurus lain |

#### Cara melapor dan keadilan potongan

- Satpam menekan **Lapor HP bermasalah** dari perangkat apa pun (atau menelepon koordinator), lalu memilih penyebab: rusak, hilang, baterai habis, aplikasi error.
- Selama laporan disetujui, jendela patroli yang terdampak **tidak dipotong otomatis**; patroli lapis 3 dan 4 dihitung setelah dicek koordinator.
- Laporan yang sama lebih dari 2 kali sebulan oleh satpam yang sama ditandai untuk dibicarakan, supaya tidak menjadi celah.

#### Deteksi otomatis

- Selama shift, aplikasi satpam mengirim tanda aktif setiap 15 menit. Jika 30 menit tidak ada tanda aktif, koordinator keamanan mendapat notifikasi "HP satpam tidak terhubung".
- Saat HP satpam yang bertugas tidak terhubung, tombol darurat warga juga diteruskan ke satpam cadangan, semua pengurus, dan warga ditampilkan tombol telepon pos serta 112.
- Disarankan nomor telepon pos memakai HP sederhana atau kartu terpisah, supaya tetap bisa ditelepon walau HP aplikasi bermasalah.

#### Akses darurat lainnya (backdoor resmi)

Semua jalan pintas ini disengaja, terbatas, dan selalu tercatat siapa, kapan, dan alasannya.

- **Lupa PIN satpam:** koordinator keamanan mengatur ulang PIN dari web admin; PIN lama langsung tidak berlaku.
- **Input atas nama satpam:** koordinator bisa mencatat patroli, kejadian, atau paket atas nama satpam dengan alasan wajib; tampil berlabel "dicatat koordinator".
- **Semua pengurus tidak bisa masuk** (akun Google hilang atau semua pengurus berganti mendadak): admin sistem (developer yang diundang) memulihkan peran ketua langsung di database atas permintaan tertulis dua warga pemeriksa kas atau rapat warga.
- **Aplikasi warga tidak bisa dibuka:** warga tetap bisa membayar ke rekening seperti biasa dan mengirim bukti lewat WhatsApp ke bendahara; bendahara mencatatnya sebagai pembayaran manual.
- **Server mati total:** grup WhatsApp pengurus dan satpam menjadi jalur sementara, buku patroli kertas dipakai, lalu semua dimasukkan susulan; data dari backup harian bisa dipulihkan lewat fitur pulihkan data.
- **PIN salah berkali-kali:** setelah 5 kali salah, PIN dikunci. **Kunci dihitung per HP** (`0086`): kalau satu HP Pos terkunci, satpam tetap bisa masuk dari HP lain, dan satu HP Pos tidak bisa mengunci PIN semua satpam. Koordinator keamanan membukanya dari web admin (reset PIN), dan kejadiannya tercatat di riwayat.
- **PIN dipakai orang lain:** PIN hanya berlaku di HP yang sudah didaftarkan pengurus. Saat shift dimulai, satpam pemilik akun mendapat notifikasi "Shift Anda dimulai jam \[jam\]" di HP pribadinya (jika ada) dengan tombol **Bukan saya**. Tombol itu langsung memberi tahu koordinator keamanan dan menandai shift tersebut untuk dicek, dengan selfie awal shift sebagai bukti. **(PR #55, `0108`)** Tombol ini hanya untuk absen yang masih berjalan atau selesai kurang dari 12 jam, sekali per absen, dan mengunci PIN satpam 24 jam (sebelumnya jauh lebih lama). Untuk absen yang lebih lama, satpam menghubungi koordinator keamanan.
- **Selfie absen harus baru:** selfie masuk shift harus diunggah dari HP itu paling lama 10 menit sebelumnya (`0101`).
- **Titik absen (opsional, `0131`):** pengurus boleh mengatur sampai 5 titik absen dengan jarak 20 sampai 200 meter. Selama belum ada titik, absen berjalan seperti biasa. Begitu ada satu titik, absen masuk hanya diterima di titik itu, dan server yang memutuskan. Kalau GPS HP bermasalah, satpam meminta izin dan pengurus mengizinkan sekali untuk shift itu. Lokasi palsu selalu ditolak. Rinciannya di `docs/usecase/Absen_satpam.md`.
- **Ganti PIN sendiri:** satpam bisa mengganti PIN kapan saja dari menu Profil dengan memasukkan PIN lama. Bila curiga PIN-nya diketahui orang lain, aplikasi menyarankan untuk langsung menggantinya.

### Poin, aktivitas tambahan, dan gaji satpam

Gaji satpam tiap bulan = gaji pokok + bonus poin − potongan patroli terlewat, dan slip tersusun otomatis.

#### Aktivitas tambahan

- Satpam tekan **Lapor Aktivitas**, pilih jenis (misalnya bersih-bersih, membantu warga, membetulkan lampu), lalu ambil foto **before** dan **after** dari kamera aplikasi.
- Foto before dan after harus di lokasi GPS yang sama dengan jeda waktu wajar.
- Koordinator keamanan menyetujui atau menolak; poin baru masuk setelah disetujui.
- Daftar jenis aktivitas dan poinnya diatur di konfigurasi. Aktivitas tambahan dibatasi maksimal 2 kali (10 poin) per hari, dan total bonus (patroli + aktivitas) maksimal Rp300.000 per satpam per bulan, supaya tidak "memborong" aktivitas kecil.

#### Poin dan potongan

| Kejadian | Efek (contoh default, bisa diatur) |
| --- | --- |
| Ronde patroli lengkap tepat waktu | +1 poin |
| Ronde patroli terlewat | Potongan Rp10.000 per ronde |
| Aktivitas tambahan disetujui | +5 poin (default, bisa beda per jenis) |

- Nilai rupiah per poin diatur pengurus, default 1 poin = Rp2.000.
- Poin **dicairkan tiap bulan** bersama gaji, lalu kembali ke nol di bulan berikutnya.
- Satpam bisa melihat poinnya berjalan selama bulan itu.

#### Rating bulanan satpam

Setiap bulan satpam mendapat rating 1–5 bintang, dan rating itu menjadi pengali bonus poinnya.

- **Dari warga:** mulai tanggal 20 tiap bulan warga mendapat notifikasi untuk memberi bintang ke tiap satpam, plus komentar opsional. Cukup satu ketukan per satpam; boleh dilewati.
- **Dari pengurus:** koordinator keamanan memberi bintang tiap satpam berdasarkan kedisiplinan dan sikap.
- **Nilai akhir** = 50% rata-rata warga + 50% pengurus. Jika rating warga kurang dari 5, nilai pengurus saja yang dipakai.

| Nilai akhir | Bonus poin dikali |
| --- | --- |
| 4,5 – 5,0 | 1,2 |
| 3,5 – 4,4 | 1,0 |
| 2,5 – 3,4 | 0,8 |
| Di bawah 2,5 | 0,5 |

- Total bonus tetap dibatasi maksimal Rp300.000 per satpam per bulan.
- **Pencegahan curang dan keadilan:** satu rating per rumah per satpam per bulan, hanya dari warga yang sudah disetujui; pengurus tidak bisa mengubah rating warga. Satpam melihat nilai rata-ratanya dan ringkasan komentar, tetapi tidak tahu rumah mana yang memberi rating.
- Rating di bawah 2,5 dua bulan berturut-turut memunculkan peringatan untuk dibicarakan pengurus dengan satpamnya.
- Pengali dan bobot bisa diubah di konfigurasi.

**Jendela penilaian (AB-22, migrasi `0107`):**

- Warga hanya bisa menilai satpam untuk **bulan berjalan**, mulai **tanggal 20 sampai akhir bulan** (jam WIB). Sebelum tanggal 20 layar penilaian menampilkan "Penilaian dibuka tanggal 20–[akhir bulan] [bulan]" dan tombol kirim belum aktif. Setelah bulan berganti, penilaian bulan itu tertutup sendiri; pengurus tetap bisa menguncinya lebih awal. Bulan lalu tidak bisa dinilai lagi.
- Notifikasi pengingat penilaian dikirim tanggal 20 pukul 08.00 WIB (jadwal `jk-monthly-rating-reminder`).
- Satpam yang dinilai harus satpam komplek itu, satu nilai per satpam, paling banyak 50 satpam per kiriman.
- **Rumah baru** (anggota pertamanya disetujui kurang dari 14 hari) tetap bisa mengirim nilai, tetapi nilainya disimpan dengan `is_counted = false` dan tidak ikut menentukan bonus satpam.
- Slip gaji tetap memakai nilai bulan yang sudah lewat.

#### Hadiah warga teraktif

Setiap bulan, **satu rumah dengan skor keaktifan tertinggi** dicatat sebagai pemenang bulan itu. Hadiahnya berupa **bingkisan** (misalnya barang pecah belah), dikumpulkan dan diserahkan **setahun sekali**.

**Skor keaktifan bulanan per rumah** (nilai default, bisa diubah di konfigurasi):

| Aktivitas | Poin | Batas per bulan |
| --- | --- | --- |
| Memberi rating ke semua satpam dalam jendela penilaian (tanggal 20 sampai akhir bulan, WIB) | 10 | 1 kali |
| Rating selesai dalam 24 jam pertama sejak penilaian dibuka (tanggal 20 sebelum pukul 24.00 WIB) | +5 | 1 kali |
| Keluhan atau laporan yang valid (diproses atau selesai) | 5 per keluhan | 3 keluhan (15 poin) |
| Membayar iuran bulan itu paling lambat tanggal 10 | 5 | 1 kali |
| Hadir di kegiatan warga (tercatat lewat absen kegiatan) | 5 per kegiatan | 2 kegiatan (10 poin) |

- **Ikut jendela penilaian (AB-22, migrasi `0107`):** poin rating dan bonus 24 jam pertama memakai jendela tanggal 20 sampai akhir bulan. Waktu kirim diambil dari server (`ratings.created_at`), jadi tetap terbaca setelah aplikasi dibuka ulang.
- **Skor maksimal 45 poin per bulan.** Jika skor sama, pemenangnya rumah yang paling cepat menyelesaikan rating (jam server, sampai detik).
- **Keluhan hanya dihitung jika valid:** keluhan yang ditolak, duplikat (digabung dengan laporan warga lain), atau bercanda tidak mendapat poin. Untuk keluhan yang digabung, hanya pelapor pertama yang mendapat poin.
- Keluhan dihitung pada bulan statusnya menjadi diproses. Pengurus tidak bisa menilai keluhan dari rumahnya sendiri.
- **Keluhan anonim tidak dihitung**, supaya kerahasiaan pelapornya tetap terjaga.
- **Bintang yang diberikan tidak mempengaruhi skor**, supaya warga tidak terdorong asal memberi bintang.

| Aturan | Keputusan |
| --- | --- |
| Pemenang | 1 rumah per bulan dengan skor keaktifan tertinggi |
| Hadiah | Bingkisan senilai sekitar Rp25.000 per kemenangan (bisa diubah di konfigurasi) |
| Penyerahan | Setahun sekali, bulan penyerahan diatur pengurus (misalnya Desember atau acara 17 Agustus) |
| Biaya kas | Sekitar Rp300.000 per tahun untuk 12 pemenang |

- **Pemenang diumumkan** di beranda aplikasi pada tanggal 8, dan masuk ke **papan pemenang tahunan** yang bisa dilihat semua warga. Tiap rumah bisa melihat skornya sendiri selama bulan berjalan.
- **Satu rumah maksimal menang sekali tiap 3 bulan**, jadi paling banyak 4 kali setahun. Rumah yang menang beberapa kali mendapat bingkisan sesuai jumlah kemenangannya.
- **Pencegahan curang:** hanya akun warga yang sudah disetujui; satu rumah dihitung sekali walau punya beberapa akun; akun pengurus tidak ikut.
- **Penyerahan bingkisan:** pembelian dicatat sebagai pengeluaran kategori "hadiah warga teraktif" dengan foto nota, lalu pengurus menandai tiap bingkisan sudah diserahkan dengan foto serah terima.
- Hadiah tidak bisa diuangkan atau dipotongkan ke iuran. Rumah kosong tidak ikut.

#### Gaji pokok

- Gaji pokok diatur **per satpam** di profilnya, jadi boleh berbeda antar satpam (sesuai kondisi sekarang).
- Perubahan gaji diajukan koordinator keamanan dan harus disetujui pengurus lain; riwayat perubahan tercatat.
- Belum ada tunjangan dan lembur pada versi pertama.

#### Slip gaji dan privasi

- Akhir bulan slip tersusun otomatis: gaji pokok, bonus poin, potongan, total.
- Satpam hanya bisa melihat slipnya sendiri.
- Pembayaran gaji tetap dicatat sebagai pengeluaran dengan bukti transfer, dan nominalnya harus cocok dengan slip.
- Di laporan keuangan untuk warga, gaji satpam tampil sebagai **total** saja, tidak per orang, supaya tidak jadi bahan perbandingan.

#### Kehadiran dan gaji pokok

Gaji pokok dibayar sesuai jumlah shift yang benar-benar dijalani.

```latex
\text{Gaji pokok dibayar} = \text{gaji pokok} \times \frac{\text{shift masuk}}{\text{shift terjadwal}}
```

Contoh: gaji pokok Rp2.600.000, terjadwal 26 shift (libur mingguan tidak dihitung), masuk 24 shift, maka dibayar Rp2.400.000.

- **Dihitung masuk** jika satpam login di awal shift (PIN + selfie) dan menjalankan minimal satu ronde patroli.
- **Izin dan sakit sama-sama dipotong** untuk saat ini: tidak masuk berarti shift itu tidak dibayar. Izin dan sakit tetap diajukan lewat aplikasi (tanggal dan alasan) supaya pengganti bisa dicari.
- **Tidak masuk tanpa izin** juga dipotong, dan ditandai di riwayat satpam.
- **Tidak ada potongan ganda:** shift yang tidak dijalani tidak dikenai potongan patroli terlewat, karena sudah dipotong lewat kehadiran. Batas 20% hanya berlaku untuk potongan patroli.

Susunan slip bulanan: gaji pokok sesuai kehadiran + shift tambahan + bonus poin (dikali rating) − potongan patroli (maks 20% gaji pokok) − cicilan kasbon.

#### THR

THR dikumpulkan dari warga sebagai **iuran tambahan "THR Satpam"**.

- Besaran default: 1 kali gaji pokok untuk satpam dengan masa kerja minimal 12 bulan, dan proporsional (masa kerja dibagi 12, dikali gaji pokok) untuk yang kurang. THR satpam cadangan diputuskan pengurus (default: tidak ada).
- Aplikasi menghitung total THR, lalu membaginya ke rumah yang membayar komponen keamanan, dicicil 3 bulan sebelum bulan Lebaran (default). Contoh: total Rp7.500.000 dibagi 40 rumah = Rp187.500, atau Rp62.500 per bulan selama 3 bulan.
- THR dibayarkan paling lambat 7 hari sebelum Lebaran, dicatat sebagai pengeluaran dengan bukti transfer dan ditautkan ke iuran tambahannya, sehingga warga melihat terkumpul vs dibayar.
- Jika ada kekurangan karena tunggakan, kas umum menalangi dulu; jika ada sisa, masuk kas umum.

#### Kasbon

- Satpam mengajukan kasbon lewat aplikasi: nominal dan alasan. Batas 50% gaji pokok (Rp1.000.000 bila gaji pokok belum diisi), dan hanya satu kasbon yang boleh berjalan. Batas ini dicek di server (`0091`).
- Disetujui koordinator keamanan; yang menyetujui bukan yang mengajukan. Nominal di atas batas pengeluaran besar juga butuh pengurus kedua.
- Kasbon hanya bisa diajukan untuk diri sendiri. Di HP Pos, kasbon hanya untuk satpam yang sedang masuk shift di HP itu dan meminta PIN-nya (`0106`).
- Diberikan dengan bukti transfer dan dicatat sebagai **kasbon satpam (piutang)**, bukan pengeluaran biasa.
- **Dipotong dari gaji bulan berikutnya.** Jika gaji bersih bulan itu tidak cukup (misalnya banyak izin), sisanya otomatis dibawa ke bulan berikutnya.
- Satpam yang berhenti: kasbon dipotong dari gaji terakhir; sisanya tetap tercatat sebagai piutang.
- Potongan kasbon tidak termasuk dalam batas 20%.
- Laporan warga menampilkan total kasbon yang masih berjalan, tidak per orang.

### Keuangan dan transparansi

Saldo kas, pemasukan, dan pengeluaran beserta foto buktinya bisa dilihat semua warga; tidak ada pengeluaran yang tercatat tanpa bukti.

#### Pemasukan

- Otomatis dari iuran yang sudah diterima bendahara, per komponen (keamanan, kebersihan, iuran tambahan).
- Pemasukan lain (donasi, sewa fasilitas) diinput manual dengan bukti.

#### Pengeluaran

- **Selalu lewat form**: tanggal, kategori (gaji satpam, sampah, listrik pos, perbaikan, dan lain-lain), nominal, keterangan, dan **foto nota atau bukti transfer wajib**.
- Tercatat siapa yang menginput.
- Pengeluaran di atas batas tertentu (misalnya Rp1.000.000, bisa diatur) wajib disetujui pengurus kedua.
- Pengeluaran rutin (gaji, angkut sampah) hanya jadi **pengingat** tiap bulan; tetap harus diinput dengan bukti.
- Pengeluaran untuk iuran tambahan (misalnya pembelian CCTV) bisa ditautkan ke iuran tambahan itu, sehingga warga melihat dana terkumpul vs terpakai.

#### Saldo awal

Saat aplikasi mulai dipakai, keuangan dimulai dari saldo awal yang disepakati, bukan dari nol.

- Bendahara menginput **saldo awal per rekening** (cukup satu rekening plus kas tunai) pada tanggal mulai, dengan foto bukti saldo (screenshot saldo rekening atau buku kas lama).
- Saldo awal harus dikonfirmasi oleh pengurus lain sebelum laporan dibuka ke warga.
- Data iuran lama diinput sekali sebelum aplikasi dibuka, per rumah: bulan terakhir yang sudah lunas (boleh di tahun depan, misalnya lunas sampai Juni 2027) dan daftar bulan yang masih menunggak (boleh dari tahun-tahun sebelumnya). Bisa diisi lewat import Excel dari catatan lama, lalu tiap warga diminta mengecek kalendernya dan menyanggah jika ada yang salah, sebelum data dikunci.
- Setelah dikunci, saldo awal tidak bisa diubah; koreksi hanya lewat transaksi penyesuaian dengan alasan dan persetujuan, dan tercatat di audit log. Setiap perubahan saldo awal diberitahukan ke pengurus lain (`0091`).
- Pengurus tidak bisa mencatat bayar tunai, membatalkan bayar tunai, menggabungkan, atau mengubah status rumahnya sendiri. Gabung rumah tidak lagi menghapus tagihan lama otomatis; pengurus yang menyetujui bisa mencentang **Hapus juga tagihan lama**.
- Semua pengurus menerima **ringkasan keuangan mingguan** tiap Senin 08.00 WIB (jadwal `ab26_weekly_finance_summary`, butuh pg_cron).
- Laporan warga menampilkan: saldo awal, ditambah pemasukan, dikurangi pengeluaran, sama dengan saldo akhir, per rekening dan total.

#### Laporan untuk warga

- Saldo kas per rekening beserta totalnya, saat ini dan per bulan.
- Pemasukan dan pengeluaran per kategori, dengan foto bukti bisa dibuka.
- Progres tiap iuran tambahan: terkumpul, terpakai, sisa.
- Status bayar semua rumah (keputusan: ditampilkan ke semua warga, supaya adil).
- Gaji satpam tampil sebagai total.
- Laporan bulanan bisa diunduh PDF dari web admin untuk dibagikan ke grup WhatsApp.

Saran: tiap bulan setiap pengurus pemegang rekening mencocokkan saldo di aplikasi dengan saldo rekeningnya (rekonsiliasi), dan aplikasi menyediakan kolom untuk mencatat hasilnya.

#### Kas tunai

- Uang tunai di tangan bendahara dicatat sebagai "rekening" tersendiri bernama **Kas tunai**, dengan saldo yang tampil di laporan warga seperti rekening lain.
- Pembayaran tunai warga masuk ke Kas tunai dengan foto kuitansi yang ditandatangani.
- Setoran tunai ke bank dicatat sebagai transfer antar rekening dengan bukti setor.
- **Saldo maksimal Kas tunai Rp1.000.000** (default). Jika lewat, bendahara mendapat pengingat untuk menyetorkan ke bank.
- **Hitung fisik tiap akhir bulan:** bendahara menghitung uang tunai, memfotonya, dan memasukkan jumlahnya. Selisih dengan saldo aplikasi tercatat dan wajib dijelaskan.

#### Laporan tahunan dan pemeriksaan kas

- Setiap awal Januari, aplikasi otomatis menyusun **laporan tahunan** (PDF): saldo awal dan akhir per rekening, pemasukan dan pengeluaran per kategori per bulan, iuran tambahan dan penggunaannya, total gaji, THR, dan hadiah, tunggakan per rumah, serta kasbon yang masih berjalan.
- Ada peran **Pemeriksa kas**: 2 warga yang bukan pengurus, dipilih warga, dengan akses baca ke semua transaksi beserta buktinya, tanpa hak mengubah apa pun.
- Pemeriksa kas menandai tiap bulan "sudah diperiksa" atau memberi catatan temuan. Hasil pemeriksaan tampil di laporan tahunan untuk semua warga.
- Laporan tahunan menjadi bahan rapat warga dan serah terima pengurus.

#### Apresiasi pengurus

Pengurus mendapat dana apresiasi yang **besarnya ikut naik jika iuran terkumpul lebih banyak**, dan **baru cair setelah kas dinyatakan beres oleh pemeriksa kas**. Dengan begitu, imbalan pengurus sejalan dengan kepentingan warga: iuran tertib dan uang tercatat rapi. Keputusan saat ini: pengurus tidak mendapat apresiasi, dan fitur ini tidak aktif di versi pertama. Rancangannya disimpan sebagai opsi; jika suatu saat disahkan rapat warga, fitur cukup dinyalakan dari konfigurasi tanpa mengubah kode.

**Besarnya**

- Dana apresiasi = **3% dari iuran rutin yang benar-benar diterima** setiap bulan (keamanan dan kebersihan; tidak termasuk iuran tambahan seperti THR atau CCTV). Persentase bisa diubah lewat keputusan rapat warga.
- Contoh: jika iuran yang masuk Rp7.500.000 sebulan, dana apresiasi Rp225.000 per bulan, atau sekitar Rp2.700.000 per tahun, sekitar Rp900.000 per pengurus per tahun.
- Dana dicatat tiap bulan sebagai **dana apresiasi tertahan**, belum dibayar, dan tampil di laporan warga.

**Syarat per pengurus per bulan**

Bagian seorang pengurus untuk bulan itu hanya dihitung jika tugas pokok jabatannya beres:

| Jabatan | Syarat bulanan |
| --- | --- |
| Semua pengurus pemegang rekening | Rekonsiliasi rekening selesai, tidak ada selisih yang belum dijelaskan, pembayaran ke rekeningnya diverifikasi paling lama 3 hari |
| Bendahara | Laporan bulanan terbit paling lambat tanggal 10, hitung fisik Kas tunai selesai |
| Koordinator keamanan | Jadwal shift bulan berikutnya terbit paling lambat tanggal 25, patroli yang ditandai dicek paling lama 3 hari, slip gaji satpam terbit tepat waktu |
| Ketua | Keluhan direspons (status Diterima) paling lama 2 hari, keluhan tentang pengurus atau satpam ditindaklanjuti paling lama 7 hari |

- Syarat dicek otomatis oleh aplikasi dari data yang sudah ada; pengurus bisa melihat status syaratnya sendiri sepanjang bulan.
- Jika syarat tidak terpenuhi, bagian pengurus itu untuk bulan tersebut **kembali ke kas umum**, bukan dibagi ke pengurus lain.

**Pencairan**

- Dicairkan **setahun sekali**, setelah laporan tahunan diperiksa dan disetujui oleh **dua pemeriksa kas** (warga bukan pengurus).
- Jika pemeriksa kas menemukan selisih kas yang tidak bisa dijelaskan, apresiasi pengurus pemegang rekening tersebut ditahan sampai selisih diselesaikan.
- Pembayaran dicatat sebagai pengeluaran kategori "apresiasi pengurus" dengan bukti transfer, nominal per pengurus tampil di laporan.
- **Pengurus tidak bisa menyetujui apresiasinya sendiri**; pencairan disetujui oleh pemeriksa kas.
- Pengurus yang berhenti di tengah tahun tetap menerima bagian untuk bulan-bulan yang syaratnya terpenuhi, setelah serah terima selesai.

**Penghargaan non-uang**

- Nama pengurus dan pencapaiannya (tingkat iuran terkumpul, keluhan selesai, laporan tepat waktu) dicantumkan di laporan tahunan.
- Ucapan terima kasih dan sertifikat atau plakat di akhir masa jabatan, dibuat otomatis dari data aplikasi.
- Pekerjaan yang lebih ringan dan catatan yang transparan juga melindungi pengurus dari tuduhan soal uang.

### Keluhan warga dan pusat informasi

#### Keluhan warga

Warga melapor dengan foto **before**, pengurus menutupnya dengan foto **after**, dan setiap perubahan status tercatat di riwayat.

1. Warga tekan **Lapor**, pilih kategori (lampu jalan, sampah, jalan rusak, keamanan, lainnya), tulis keterangan, ambil foto before, lokasi terisi otomatis.
2. Status: **Diterima → Diproses → Selesai** (atau Ditolak dengan alasan).
3. Pengurus bisa menugaskan ke satpam atau petugas; saat selesai wajib upload foto after.
4. Warga dapat notifikasi tiap perubahan status dan bisa melihat before/after berdampingan.
5. Riwayat: setiap perubahan status tercatat dengan waktu dan siapa yang menangani.
6. Warga bisa melihat riwayat keluhannya sendiri; keluhan fasilitas umum juga bisa dilihat warga lain supaya tidak dilaporkan berulang.

Batas dari server (`0099`, `0088`, `0100`):

- Paling banyak **5 keluhan per akun per hari**. Keluhan serupa dalam 24 jam **digabung** ke keluhan pertama.
- Keluhan yang sudah selesai bisa dibuka ulang paling banyak 3 kali, paling lambat 14 hari setelah selesai. Pengurus inti tidak kena batas ini.
- Pengurus boleh menutup semua keluhan. Satpam hanya menutup keluhan yang ditugaskan kepadanya; keluhan kategori keamanan hanya ditutup pengurus. Pelapor selalu diberi tahu dan bisa membuka ulang.
- Foto keluhan hanya bisa diganti oleh akun yang mengunggahnya.

#### Pusat informasi

Semua link penting komplek ada di satu menu, diatur dari web admin:

- **Satpam yang bertugas sekarang** (di beranda).
- **CCTV**: tombol yang membuka link atau aplikasi CCTV yang sudah ada, hanya bisa dibuka warga yang sudah login dan disetujui.
- **Sosial media** komplek (Instagram, Facebook, dan lainnya).
- **Grup WhatsApp** warga, dengan link undangan.
- Nomor penting: pos satpam, pengurus, RT/RW, puskesmas, pemadam kebakaran.
- Pengumuman dari pengurus, dengan notifikasi.

#### Menu dalam tambahan

Ketiganya ada di menu Lainnya, bukan di beranda, supaya beranda tetap berisi urusan pribadi warga.

- **Nomor darurat:** daftar nomor penting yang bisa langsung ditelepon dengan satu ketukan: 112, polisi (110), pemadam kebakaran (113), ambulans (118/119), rumah sakit dan puskesmas terdekat, kantor polisi terdekat, PLN dan PDAM, pos satpam, pengurus, dan RT/RW. Pengurus mengisi nomor lokal di kartu Kesiapan komplek (Info komplek).
- **Jadwal ronda warga (opsional):** untuk komplek yang masih menjalankan siskamling. Pengurus membuat jadwal bergilir per rumah; warga mendapat pengingat sehari sebelumnya, bisa tukar jadwal dengan tetangga, dan menandai hadir. Modul ini mati secara default.
- **Laporkan masalah aplikasi:** warga, satpam, dan pengurus bisa mengirim laporan bug atau masukan langsung ke developer, otomatis disertai versi aplikasi, jenis HP, dan halaman terakhir yang dibuka, plus tangkapan layar opsional. Pelapor bisa melihat status laporannya (diterima, sedang diperbaiki, selesai).

#### Tombol darurat

Warga bisa memanggil satpam yang sedang bertugas dengan satu tombol, dan melihat bahwa satpam sedang menuju rumahnya.

1. Tombol merah besar di beranda warga, **ditahan 2 detik** supaya tidak terpencet tidak sengaja.
2. Warga memilih jenis kejadian (maling, kebakaran, medis, lainnya) atau langsung kirim tanpa memilih.
3. Satpam yang bertugas mendapat **alarm berbunyi keras di layar penuh**, walau HP dalam mode senyap, berisi nomor rumah, jenis kejadian, dan lokasi. Satpam cadangan yang sedang aktif dan semua pengurus mendapat notifikasi.
4. Satpam tekan **Menuju**, dan warga melihat "Satpam \[nama\] sedang menuju". Setelah selesai, satpam tekan **Selesai** dengan catatan singkat.
5. Jika 2 menit belum ada satpam yang merespons, alarm dikirim ulang dan pengurus ditelepon otomatis lewat tombol panggilan di notifikasinya.

- **Tanpa internet:** tombol berubah menjadi panggilan telepon langsung ke HP pos satpam.
- **Kebakaran dan medis:** layar juga menampilkan tombol panggil 112.
- Semua kejadian tercatat dengan waktu respons satpam, dan bisa dilihat pengurus.
- Alarm palsu yang disengaja tercatat; pengurus bisa memberi teguran.
- **Batas tekanan (`0083`):** tekanan berulang untuk rumah yang sama digabung ke alarm yang masih aktif. Lebih dari 3 tekanan dalam 1 jam atau 5 dalam 24 jam dari satu akun diteruskan ke pengurus untuk dikonfirmasi dulu.
- **Menutup alarm (`0088`):** pelapor dan pengurus boleh menutup alarm. Satpam hanya boleh menandai "selesai ditangani" saat sedang masuk shift; "Salah tekan" hanya oleh pelapor atau pengurus. Penutupan oleh orang selain pelapor memberi tahu pelapor dan pengurus, supaya pelapor bisa menekan tombol lagi bila belum aman. Warga tidak bisa melihat riwayat alarm rumah lain (`0096`).
- Karena HP satpam wajib Android, alarm keras bisa diandalkan. Warga pengguna versi web di iPhone tetap bisa menekan tombol darurat.

#### Keluhan anonim

- Saat melapor, warga bisa memilih **Kirim tanpa nama**, misalnya untuk keluhan soal tetangga.
- Nama dan nomor rumah pelapor disembunyikan dari pengurus dan warga lain. Lokasi otomatis tidak dilampirkan, dan metadata foto dihapus supaya pelapor tidak bisa ditebak.
- Sistem tetap menyimpan pelapor secara tertutup untuk mencegah penyalahgunaan; hanya Admin Sistem yang secara teknis bisa membukanya, dan setiap akses tercatat di audit log. Sejak `0099`, pelapor disimpan di tabel terpisah (`app.complaint_reporters`) yang tidak terbaca pengurus. Keluhan tanpa nama yang memakai foto dari aplikasi versi lama ditolak sampai warga memperbarui aplikasi.
- Pelapor tetap menerima notifikasi perubahan status keluhannya.
- Maksimal 2 keluhan anonim per rumah per bulan.

### Kegiatan warga

Semua kegiatan komplek (kerja bakti, rapat warga, 17 Agustus, kegiatan keagamaan, olahraga) diumumkan, dikonfirmasi, dicatat kehadirannya, dan dilaporkan dananya di satu tempat.

#### Membuat kegiatan

- Pengurus membuat kegiatan: nama, kategori, tanggal dan jam, lokasi, deskripsi, poster opsional.
- Pengurus bisa menunjuk warga sebagai **panitia** satu kegiatan, dengan hak terbatas: mengubah info kegiatan, mencatat kehadiran, dan mengajukan pengeluaran kegiatan.
- Kegiatan tampil di **kalender kegiatan** dan di beranda warga menjelang hari H. Satpam yang bertugas juga melihat kegiatan yang berlangsung di malam hari.

#### Konfirmasi dan pengingat

- Warga menekan **Hadir**, **Mungkin**, atau **Tidak**, plus jumlah orang dari rumahnya, supaya panitia bisa menyiapkan konsumsi.
- Pengingat otomatis H-1 dan 2 jam sebelum kegiatan, hanya ke rumah yang menjawab Hadir atau Mungkin, dan ke yang belum menjawab.

#### Kehadiran

- Saat kegiatan, panitia menampilkan **kode QR kegiatan** dari HP-nya; warga memindainya dari aplikasi untuk absen, atau panitia mencentang nama rumah secara manual untuk warga tanpa HP.
- Kehadiran dicatat per rumah dan bisa dilihat di riwayat kegiatan.

#### Dana kegiatan

- Dana bisa berasal dari kas umum, **iuran tambahan** (wajib), atau **sumbangan sukarela** yang dibayar lewat alur pembayaran biasa.
- Pengeluaran kegiatan diajukan panitia dengan foto nota dan disetujui bendahara.
- Setiap kegiatan punya **laporan dana sendiri**: masuk, keluar, dan sisa. Sisa dana masuk kas umum.

#### Dokumentasi

- Setelah kegiatan, panitia dan warga bisa mengunggah foto ke **album kegiatan**, yang bisa dilihat semua warga.

#### Rapat warga dan pemungutan suara

- Rapat warga dibuat sebagai kegiatan dengan **agenda**. Setelah rapat, pengurus mengunggah **notulen dan daftar keputusan**, yang tampil di aplikasi dan bisa dicari kembali.
- **Pemungutan suara (voting):** pengurus membuat pertanyaan dengan pilihan jawaban dan batas waktu. **Satu suara per rumah**. Pilihan tiap rumah dirahasiakan, hasil total terbuka untuk semua warga.
- Voting bisa dipakai untuk keputusan yang membutuhkan persetujuan warga, misalnya iuran tambahan baru, kenaikan tarif, atau apresiasi pengurus. Hasilnya tercatat sebagai dasar perubahan konfigurasi.

### Kerukunan warga

Tujuh fitur ini membuat warga saling kenal, saling menjaga, dan saling membantu. Semua bersifat sukarela, dan data pribadi hanya tampil jika pemiliknya mengizinkan.

#### Lomba antar gang

- Setiap 3 bulan ada skor per gang: rata-rata skor keaktifan rumah di gang itu, ditambah tingkat kehadiran kerja bakti warga gang tersebut.
- Untuk kategori **gang terbersih**, pengurus atau juri warga menilai lewat foto dan kunjungan, lalu memasukkan nilainya di aplikasi.
- Peringkat gang tampil di beranda; gang pemenang mendapat **dana kegiatan gang** (default Rp150.000 per 3 bulan, bisa diubah), dicatat sebagai pengeluaran.
- Penilaiannya per kelompok, sehingga warga satu gang saling mengajak, bukan bersaing perorangan.

#### Titip rumah saat bepergian

- Warga melapor tanggal pergi dan pulang dari menu **Titip Rumah** (beserta kontak darurat dan catatan opsional untuk satpam, misalnya lampu teras atau titipan kunci), misalnya saat mudik atau dinas luar kota.
- Selama periode itu, rumah tersebut masuk daftar **Rumah Titipan** di aplikasi satpam: satpam memfoto bagian depan rumah saat patroli beserta catatan pengecekan (`house_watch_checks`).
- Pemilik rumah melihat riwayat jumlah cek, jam terakhir dicek satpam, serta foto pengecekan, dan bisa menekan **Sudah pulang** lebih awal atau **Batalkan**. Pengurus eksekutif juga dapat memantau, menambah, maupun menandai selesai/batal di tab **Titip rumah** pada panel pengurus.
- **Keamanan & privasi (RLS ketat):** data rumah yang sedang ditinggal (`house_watches`) hanya dapat dilihat oleh akun penghuni rumah tersebut, satpam bertugas, dan pengurus—**tidak pernah terlihat oleh tetangga / warga lain**, supaya rumah kosong tidak menjadi sasaran kejahatan.

#### Kabar warga

- Warga atau pengurus bisa mengirim **kabar duka**, **kelahiran**, dan **pernikahan**.
- Kabar duka langsung tampil dan dikirim sebagai notifikasi ke semua warga, karena biasanya mendesak; pengurus bisa menghapus jika keliru. Kabar lain tampil setelah disetujui pengurus.
- Kabar duka bisa disertai info takziah (waktu, lokasi) dan **sumbangan sukarela**. Sumbangan dicatat sebagai **dana titipan** yang terpisah dari kas komplek, lalu diserahkan ke keluarga dengan foto serah terima; jumlah terkumpul tampil transparan.

#### Sapa warga baru

- Saat penghuni baru disetujui, warga lain mendapat kartu perkenalan singkat: nama keluarga dan blok, plus info opsional seperti jumlah anggota keluarga atau hobi.
- Penghuni baru memilih sendiri apa yang ditampilkan; nomor HP tidak pernah tampil tanpa izin.
- Warga bisa mengirim ucapan selamat datang singkat di kartu itu.

#### Papan tolong-menolong

- Warga bisa memasang **permintaan** atau **tawaran** bantuan, misalnya antar ke rumah sakit, titip anak sebentar, atau titip terima paket.
- Setiap posting berlaku maksimal 7 hari, lalu hilang otomatis. Pembuat posting menandai "sudah terbantu".
- Tombol **Hubungi via WhatsApp** hanya muncul jika pembuat posting mengizinkan nomornya ditampilkan.
- Ada tombol **Laporkan** untuk posting yang tidak pantas; pengurus bisa menghapusnya.

#### Pinjam barang komplek

- Daftar **inventaris komplek** (tenda, kursi, meja, tangga, sound system, alat kerja bakti) dengan foto, jumlah, dan kondisi.
- Warga memesan tanggal pinjam di kalender barang, supaya tidak bentrok; pengurus menyetujui.
- Saat ambil dan kembali, kondisi barang difoto. Kerusakan atau kehilangan tercatat, dan penggantiannya diputuskan pengurus.
- Warga juga bisa menawarkan barang pribadinya untuk dipinjamkan ke tetangga (opsional).

#### Usaha warga

- Direktori usaha dan jasa milik warga: katering, kue, les, servis, laundry, dan lainnya, dengan foto, deskripsi, dan tombol WhatsApp.
- Maksimal 3 usaha per rumah, ditayangkan setelah disetujui pengurus.
- Transaksi terjadi langsung antar warga, di luar aplikasi; aplikasi tidak memungut biaya apa pun.

Tabel tambahan: **gang\_scores**, **house\_watch** (rumah titipan dan foto harian), **community\_news**, **condolence\_funds** (dana titipan), **help\_posts**, **inventory\_items** dan **inventory\_bookings**, **businesses**.

### Tampilan dan kemudahan pakai (UI/UX)

Ukuran sukses: warga dan satpam bisa memakai fitur utama tanpa diajari, dan setiap tugas utama selesai dalam paling banyak 3 ketukan.

#### Prinsip

- **Satu layar, satu tugas utama.** Tombol utama besar di bawah layar, mudah dijangkau jempol. Beranda bersifat pribadi: hanya urusan dan manfaat warga itu sendiri; data seluruh komplek (status bayar semua rumah, laporan) ada di menu dalam.
- **Setup Wizard super-mudah ("foolproof").** Wizard awal dirancang agar pengguna paling awam sekalipun bisa menyelesaikannya tanpa bantuan: satu pertanyaan/langkah per layar, nilai bawaan terisi otomatis, contoh pengisian eksplisit, bahasa sehari-hari bebas istilah teknis, dan tidak mencampur beberapa tugas sekaligus di satu layar.
- **Input nominal wajib Rupiah Formatter.** Seluruh kolom input jumlah uang (`amount`) diaudit dan wajib memakai `RupiahFormatter` (pemisah ribuan otomatis tanpa desimal membingungkan, tersimpan sebagai bilangan bulat rupiah).
- **Pilihan ringkas dengan Dropdown.** Pilihan **Bahasa** (`id`, `en`, `jv`, `su`, `bew`) dan pilihan **Desain / Tema tampilan** cukup menggunakan komponen **Dropdown** agar tidak memakan banyak tempat di layar Profil/Pengaturan.
- **Semua dialog wajib tombol tutup ikon `(X)`.** Setiap dialog/modal wajib menyediakan ikon close **`(X)`** (`Icons.close`) di pojok kanan atas sehingga pengguna selalu bisa menutup dengan satu ketukan yang konsisten.
- **Halaman setup satpam terpisah & rapi.** Layar **Tambah Satpam** hanya berisi tambah data satpam; pembuatan **QR HP Pos** dipisahkan ke halaman tersendiri; dan **Terbitkan Jadwal Shift** berada di halaman terpisah (tidak dijadikan satu page).
- **Bahasa sehari-hari**, bukan istilah teknis: "Sudah bayar", "Belum bayar", "Menunggu dicek".
- **Huruf besar dan kontras tinggi**, nyaman untuk lansia (minimal 14 px); mengikuti ukuran huruf HP.
- **Status tidak hanya warna**: selalu warna + ikon + tulisan, supaya jelas juga bagi yang buta warna.
- **Menu bawah maksimal 4 item** per peran.
- **Pesan error yang menjelaskan apa yang harus dilakukan**, misalnya "Tidak ada sinyal. Foto tersimpan dan akan terkirim otomatis."
- **Penanda offline** yang selalu terlihat di aplikasi satpam, dengan jumlah foto yang masih antre.
- **Konfirmasi hanya untuk tindakan penting** (bayar, setujui, tolak), tidak di setiap langkah.

#### Ringkasan Keputusan Desain & Fitur (15 Des 2026)

1. **Audit input nominal (`amount`):** semua input nominal uang di aplikasi wajib menggunakan `RupiahFormatter`.
2. **Pilihan bahasa memakai Dropdown:** pemilih bahasa memakai dropdown ringkas agar hemat ruang.
3. **Pilihan desain/tema memakai Dropdown:** pemilih desain/tema tampilan juga memakai dropdown ringkas agar tidak memenuhi halaman.
4. **Ikon `(X)` di semua dialog:** seluruh dialog/modal wajib menampilkan tombol tutup ikon `(X)`.
5. **Setup Wizard super-mudah:** disederhanakan maksimal agar pengguna paling awam sekalipun mudah menyelesaikan setup dari awal sampai selesai.
6. **Tambah Satpam khusus tambah satpam saja:** halaman tambah satpam tidak dicampur dengan QR HP pos maupun penerbitan jadwal.
7. **Buat QR HP Pos dipisahkan:** fitur generate/pairing QR HP pos berada di halaman tersendiri.
8. **Terbitkan Jadwal di halaman terpisah:** penerbitan dan pengaturan jadwal shift berdiri di halaman khusus, tidak menjadi satu page dengan tambah satpam atau QR HP pos.
9. **PIN satpam bisa di-set pengurus:** pengurus eksekutif dapat mengisi PIN 6 angka custom saat menambah atau mengatur ulang PIN satpam (atau memilih acak otomatis).
10. **Titip Rumah:** fitur pelaporan rumah ditinggal bepergian lengkap dengan kontak darurat, catatan, cek & foto patroli satpam, tombol "Sudah pulang" / "Batalkan", pengelolaan pengurus, dan RLS privat per rumah.
11. **Semua pengurus eksekutif setara:** Ketua, Bendahara, Koordinator Keamanan, dan Sekretaris dapat mengatur seluruh fitur pengurus (anti-benturan kepentingan tetap dijaga); **Pemeriksa Kas** tetap baca-saja & audit.
12. **Pengelolaan Satpam Lengkap (Ubah, Hapus, Nonaktifkan):** pengurus eksekutif dapat mengubah profil satpam kapan saja, menghapus satpam yang belum terjadwal secara permanen, atau menonaktifkan satpam yang sudah bekerja agar riwayat tugas tetap aman, dilengkapi dialog konfirmasi wajib.
13. **Auto-close & Toast/SnackBar Tambah Satpam:** alur penambahan satpam dalam dialog/sheet otomatis menutup dialog dan menampilkan pesan SnackBar pemberitahuan saat berhasil.

#### Beranda per peran

| Peran | Yang langsung terlihat | Tombol utama |
| --- | --- | --- |
| Warga | Status bayar bulan ini, total tunggakan, satpam yang bertugas (disembunyikan sampai jadwal satpam terbit), pengumuman terbaru | Bayar · Lapor · Info komplek |
| Satpam | Hitung mundur patroli berikutnya, gang yang belum difoto di ronde ini, poin bulan ini | Patroli · Lapor aktivitas · Tukar shift |
| Pengurus | Kartu Kesiapan komplek (sampai item wajib selesai), jumlah yang perlu dicek (pembayaran, pendaftaran warga, permintaan ganti nomor WA, patroli ditandai, tukar shift, keluhan) | Satu daftar "Perlu tindakan" yang bisa disetujui dari situ · Lanjutkan persiapan |

#### Alur paling sering, maksimal 3 ketukan

- **Warga bayar:** Bayar → pilih bulan → upload bukti.
- **Satpam patroli:** Patroli → pilih gang → jepret (tersimpan otomatis).
- **Pengurus verifikasi:** buka "Perlu tindakan" → lihat bukti → Terima.
- **Warga beri rating satpam:** buka notifikasi → ketuk bintang → selesai.

#### Pengenalan dan uji

- Saat pertama kali dibuka, ada panduan singkat 3 layar sesuai peran.
- Panduan bergambar untuk memasang versi iPhone ke layar utama, dibagikan lewat grup WhatsApp.
- Sebelum rilis, desain diuji langsung dengan 5 warga (termasuk minimal 1 lansia) dan 1 satpam. Setiap langkah yang membuat mereka bingung diperbaiki dulu.

### Interaksi minimal: cukup ketuk tombol

Setiap alur dirancang agar pengguna hanya mengetuk tombol; sistem yang mengisi, mencocokkan, dan mengingatkan. Target di tabel ini menjadi syarat lulus uji kegunaan.

#### Prinsip

- **Jangan menanyakan yang sudah diketahui sistem:** rumah, bulan tagihan, lokasi, jam, nominal, dan satpam bertugas selalu terisi otomatis.
- **Aksi langsung dari notifikasi:** Izinkan tamu, Hadir kegiatan, Sudah dibaca, dan Setujui bisa diketuk dari notifikasi tanpa membuka aplikasi (penuh di Android; di versi web iPhone, notifikasi membuka layar yang tepat).
- **Satu tombol utama per layar**, isian opsional disembunyikan di "Tambah detail".
- **Tanpa tombol Simpan:** isian tersimpan otomatis; hanya langkah akhir yang punya tombol.
- **Batalkan, bukan konfirmasi:** setelah aksi, muncul "Batalkan" selama 5 detik. Konfirmasi hanya untuk uang dan persetujuan.
- **Otomatis bila aman:** laporan bulanan, tagihan, jadwal shift, dan pengingat berjalan sendiri; pengurus hanya menangani pengecualian.

#### Target ketukan per alur

| Alur | Ketukan | Caranya |
| --- | --- | --- |
| Warga masuk pertama kali | 2 | Masuk dengan Google, pilih akun; setelah itu tidak perlu masuk lagi |
| Warga gabung dari link undangan | 3 | Terima undangan → Masuk dengan Google, pilih akun → isi form rumah lalu Kirim |
| Ketua membuat komplek | 4 layar + Buat | Isian bawaan sudah terisi; tiap layar cukup dicek lalu Lanjut |
| Warga bayar iuran | 3 + transfer | Bayar (bulan terlama sudah terpilih) → Salin nominal dan buka aplikasi bank → transfer → kembali, "Pakai screenshot terakhir" otomatis terpasang. Upload bukti bersifat opsional: jika bendahara sudah mengupload mutasi, nominal unik dicocokkan otomatis dan rumah tercatat lunas tanpa bukti |
| Warga lapor keluhan | 3 | Lapor → kamera langsung terbuka, foto → pilih kategori → terkirim; keterangan dan lokasi opsional atau otomatis |
| Warga tekan darurat | 1 | Tahan tombol 2 detik; jenis kejadian ditanyakan setelah alarm terkirim, boleh dilewati |
| Warga izinkan tamu | 1 | Ketuk Izinkan di notifikasi |
| Warga ambil paket | 0 | Tunjukkan notifikasi atau kode ambil ke satpam |
| Warga beri rating satpam | 3–4 | Buka notifikasi → ketuk bintang tiap satpam; terkirim otomatis setelah bintang terakhir |
| Warga konfirmasi kegiatan atau pengumuman penting | 1 | Ketuk Hadir atau Sudah dibaca di notifikasi |
| Warga voting | 2 | Buka notifikasi → ketuk pilihan; terkirim dengan "Batalkan" 5 detik |
| Satpam masuk shift di HP pribadi | 1 | Sidik jari atau wajah di HP sendiri; di HP pos tetap PIN + selfie |
| Satpam satu ronde patroli | 1 + 9 jepret | Mulai ronde → kamera terbuka untuk gang pertama; setelah 3 jepretan otomatis lanjut ke gang berikutnya, lalu tersimpan sendiri |
| Satpam terima paket | 2 | Foto label → sistem membaca nama dan nomor rumah, satpam ketuk Benar |
| Satpam cocokkan tamu | 1 | Ketuk Cocok; permintaan izin ke warga terkirim otomatis |
| Satpam serah terima shift | 2 | Kejadian sudah terkumpul otomatis dari shift itu; ketuk "Inventaris lengkap" → Serahkan. Satpam berikutnya ketuk Terima |
| Pengurus verifikasi pembayaran | 2 | Bagikan file mutasi dari aplikasi bank ke aplikasi komplek → "Terima semua yang cocok"; hanya yang tidak cocok diperiksa manual |
| Pengurus catat pengeluaran | 3 | Foto nota → nominal dan tanggal terbaca otomatis, kategori disarankan → Simpan |
| Pengurus menyetujui (tukar shift, aktivitas, pengurus kedua) | 1 | Ketuk Setujui di notifikasi, atau setujui sekaligus di "Perlu tindakan" |
| Pengurus jadwal shift bulanan | 1 | Jadwal dibuat otomatis dari pola sebelumnya dan giliran libur → Terbitkan |
| Pengurus laporan bulanan | 0 | Terbit otomatis tanggal 10, kecuali ditahan pengurus |

#### Buku tamu versi paling sederhana

Buku tamu opsional: mati di komplek baru dan dinyalakan pengurus bila pos gerbang memang mencatat tamu.

| Siapa | Ketukan | Caranya |
| --- | --- | --- |
| Tamu baru | Pindai QR + 3 | Ketik nama → pilih nomor rumah tujuan → Kirim. Keperluan berupa pilihan cepat (Bertamu, Antar barang, Pekerja, Lainnya) dengan default Bertamu; jumlah orang default 1; plat opsional |
| Tamu yang pernah datang | Pindai QR + 1 | HP tamu mengingat isian terakhir, cukup ketuk Kirim lagi |
| Tamu yang sudah didaftarkan warga | Pindai QR undangan | Langsung tercatat, tanpa isian |
| Satpam | 1 | Ketuk Cocok; permintaan izin ke warga terkirim otomatis. Tamu tanpa HP: satpam mengetik nama dan memilih rumah, lalu Cocok |
| Warga tujuan | 1 | Ketuk Izinkan di notifikasi |
| Saat tamu keluar | 0–1 | Satpam boleh mengetuk Keluar; jika tidak, kunjungan otomatis ditutup pukul 23.59, kecuali tamu menginap |

Warga tidak wajib mendaftarkan tamu lebih dulu; fitur undangan hanya jalan pintas.

#### Yang dimatikan secara default di pilot

Supaya aplikasi terasa ringan sejak hari pertama, modul berikut mati secara default dan bisa dinyalakan pengurus setelah warga terbiasa: **buku tamu**, kegiatan dan voting, lomba antar gang, papan tolong-menolong, pinjam barang, usaha warga, jadwal ronda, dan hadiah warga teraktif. Yang aktif sejak awal: iuran, kas, satpam dan patroli, paket, keluhan, darurat, dan pengumuman.

Buku tamu dinyalakan di **Pengurus & pengaturan → Buku tamu di pos gerbang**. Selama mati, menu satpam hanya menampilkan "Pos gerbang: Paket & Mutasi jaga", kartu izin tamu tidak muncul di beranda warga, dan pilihan notifikasi tamu disembunyikan.

#### Cara memastikan

- Uji kegunaan sebelum rilis: 5 warga (termasuk lansia) dan 1 satpam diminta menyelesaikan tiap alur tanpa bantuan; jumlah ketukan dan waktu dicatat.
- Alur yang melebihi target di tabel diperbaiki sebelum rilis.
- Setelah rilis, aplikasi mencatat secara anonim di langkah mana pengguna sering berhenti, untuk ditinjau tiap 3 bulan.

### Supaya aplikasi aktif dipakai warga

Warga akan rutin memakai aplikasi jika informasi resmi komplek hanya ada di sana, pendaftarannya dibantu langsung, dan setiap kali dibuka ada yang berguna. Aplikasi tidak bisa memaksa orang memakainya, jadi bagian ini mengatur peluncuran dan kebiasaan, bukan hanya fitur.

#### Target

| Ukuran | Target |
| --- | --- |
| Rumah yang terdaftar | 90% (36 dari 40 rumah) dalam 2 bulan pertama |
| Pembayaran iuran lewat aplikasi | 80% dalam 3 bulan |
| Rumah yang memberi rating satpam tiap bulan | 60% |
| Rumah yang membuka aplikasi minimal sekali seminggu | 70% |

Angka ini tampil di dashboard pengurus setiap bulan.

#### Peluncuran

1. **Pengumuman di rapat warga dan grup WhatsApp**, dengan penjelasan singkat manfaatnya: status bayar transparan, kuitansi otomatis, laporan keuangan terbuka, dan tombol darurat.
2. **Hari pendaftaran bersama** di pos satpam atau balai warga: pengurus membantu instal dan daftar langsung di HP warga, sekitar 5 menit per rumah.
3. **Duta gang:** satu warga per gang (3 orang) yang membantu tetangganya, terutama lansia, untuk mendaftar dan membayar lewat aplikasi.
4. **Poster dengan kode QR** di pos satpam dan papan pengumuman, mengarah ke link unduhan Android dan versi web iPhone.
5. **Video panduan singkat** (di bawah 1 menit) untuk daftar, bayar, dan memasang versi iPhone ke layar utama, dibagikan lewat WhatsApp.

#### Aplikasi sebagai kanal resmi

- Setelah masa transisi 2 bulan, **tagihan, kuitansi, laporan keuangan, jadwal satpam, dan pengumuman resmi hanya ada di aplikasi**.
- Grup WhatsApp tetap dipakai untuk mengobrol; pengumuman penting di WhatsApp cukup berupa ringkasan dengan link ke aplikasi.
- Pengurus tidak lagi mengirim rekap bayar manual di grup; warga diarahkan melihat langsung di aplikasi.

#### Alasan rutin membuka aplikasi

- Siapa satpam yang bertugas sekarang, dan tombol darurat.
- Status bayar dan kuitansi.
- Saldo kas dan pengeluaran terbaru.
- Pengumuman dan status keluhan.
- Rating satpam bulanan dan skor keaktifan rumah untuk hadiah warga teraktif.

#### Notifikasi yang tidak mengganggu

- Maksimal sekitar 3 notifikasi rutin per minggu per warga; tombol darurat, status pembayaran, dan status keluhan tidak dibatasi.
- Warga bisa mematikan notifikasi per jenis, kecuali darurat dan tagihan.
- Sesi login bertahan lama, jadi warga tidak perlu login ulang setiap kali membuka aplikasi.

#### Satu rumah, beberapa anggota keluarga

- Pemilik atau penyewa bisa mengundang anggota keluarganya, sehingga anak atau pasangan bisa membantu orang tua yang tidak terbiasa memakai HP.

#### Memantau dan menindaklanjuti

- Dashboard pengurus menampilkan rumah yang belum mendaftar dan rumah yang tidak membuka aplikasi lebih dari 30 hari.
- Duta gang menindaklanjuti rumah-rumah itu secara langsung, bukan lewat pesan massal.
- Warga yang tetap tidak bisa atau tidak mau memakai aplikasi tidak dikenai sanksi; pembayaran mereka dicatat pengurus.

#### Mendengar warga

- Tombol **Saran** di aplikasi untuk usulan fitur dan keluhan tentang aplikasinya sendiri.
- Survei kepuasan singkat (1 pertanyaan bintang + komentar opsional) setiap 3 bulan.
- Pengurus dan pengembang meninjau saran tiap 3 bulan, lalu mengumumkan apa yang diperbaiki.

### Keadilan dan pencegahan bug

Aturan yang sama berlaku untuk semua orang, setiap potongan bisa disanggah, dan perhitungan uang diuji otomatis sebelum setiap rilis. Rancangan saja tidak menjamin bebas bug; kepastiannya datang dari pengujian di bawah.

#### Aturan keadilan

- **Aturan berlaku sama untuk semua** warga dan satpam, dan bisa dibaca di aplikasi (menu Aturan).
- **Perubahan aturan diumumkan dulu** dan berlaku mulai bulan berikutnya, tidak berlaku mundur.
- **Satpam bisa menyanggah** patroli yang ditandai terlewat atau mencurigakan dalam 3 hari, dengan alasan (misalnya HP rusak, hujan deras, sedang menangani kejadian). Pengurus memutuskan, dan tercatat siapa yang memutuskan.
- **Gangguan sistem tidak merugikan satpam.** Kalau server atau notifikasi bermasalah, pengurus bisa membatalkan potongan untuk jam tersebut sekaligus.
- **Data offline yang telat terkirim tetap dihitung** sesuai waktu pengambilan foto, selama jam internalnya wajar.
- **Warga bisa menyanggah** pembayaran yang ditolak, dengan menambah bukti; riwayat tidak dihapus.
- **Satpam melihat rincian poin dan potongan** per ronde selama bulan berjalan, tidak hanya total di akhir bulan, jadi tidak ada kejutan di slip.
- **Pengurus tidak bisa menyetujui urusannya sendiri**, misalnya pembayaran rumahnya sendiri atau pengeluaran yang ia input.

#### Bagian yang paling rawan bug dan cara mengujinya

| Bagian | Risiko | Pengujian |
| --- | --- | --- |
| Tagihan per status rumah | Rumah kosong ikut tertagih penuh, atau status berubah di tengah bulan | Tes otomatis untuk setiap kombinasi status dan komponen, termasuk perubahan status di tengah bulan |
| Iuran tambahan | Cicilan ke-7 tetap muncul, atau rumah baru tertagih bulan yang sudah lewat | Tes awal, akhir, dan sesudah masa iuran |
| Bayar banyak bulan | Bulan tercentang dobel atau terlewat | Tes bayar 1, 3, 12 bulan dan bayar saat ada tunggakan |
| Shift malam | Shift 22.00–06.00 melewati tengah malam dan pergantian bulan | Tes shift di malam terakhir bulan dan malam tahun baru |
| Jendela patroli | Toleransi 15 menit salah hitung, ronde dihitung dua kali | Tes tepat di batas, 1 menit sebelum, 1 menit sesudah |
| Sinkron offline | Foto terkirim dua kali saat sinyal putus-sambung | Setiap foto punya ID unik dari HP; server menolak duplikat |
| Tukar shift | Poin dan potongan masuk ke satpam yang salah | Tes tukar sebelum, saat, dan sesudah shift dimulai |
| Slip gaji | Pembulatan rupiah, poin tidak kembali ke nol | Tes perhitungan slip dengan angka contoh yang dicek manual |
| Persetujuan bersamaan | Dua pengurus menyetujui hal yang sama di waktu yang sama | Persetujuan dikunci di database; yang kedua ditolak dengan pesan jelas |
| Zona waktu | Waktu tercatat salah jam | Semua waktu disimpan dalam WIB (Asia/Jakarta) dan dites |
| Hak akses | Satpam melihat slip satpam lain | Tes hak akses setiap peran di database |

#### Cara kerja pengembangan

- **Tes otomatis** untuk semua perhitungan uang, poin, dan jadwal, dijalankan setiap kali kode berubah.
- **Lingkungan uji terpisah** dari data asli, supaya percobaan tidak mengotori data warga.
- **Uji coba kecil dulu** setiap tahap: beberapa rumah dan satu satpam, minimal dua minggu, sebelum dibuka ke seluruh komplek.
- **Uji paralel satu bulan**: catatan lama (buku atau Excel) tetap jalan berdampingan, lalu hasilnya dibandingkan dengan aplikasi.
- **Tombol Lapor Masalah** di aplikasi, otomatis mengirim versi aplikasi dan jenis HP.
- **Backup database harian**, dan semua perubahan tercatat di audit log sehingga kesalahan bisa ditelusuri dan diperbaiki.

### Keandalan dan performa

Aplikasi harus terasa cepat di HP Android kelas menengah dan sinyal lemah, dan data penting (patroli, pembayaran) tidak boleh hilang. Target di bawah dipakai sebagai syarat lulus uji sebelum rilis.

#### Target

| Hal | Target |
| --- | --- |
| Membuka aplikasi Android | Di bawah 3 detik pada HP kelas menengah |
| Membuka daftar (tagihan, status rumah, laporan) | Di bawah 1 detik setelah data pernah dimuat (dari cache) |
| Ambil foto patroli sampai tersimpan | Di bawah 2 detik, walau tanpa sinyal |
| Ukuran foto setelah kompres | Sekitar 70 KB per foto patroli; maksimal 300 KB untuk bukti bayar, nota, dan keluhan |
| Data patroli hilang | Nol: semua tersimpan lokal dulu sampai server mengonfirmasi |
| Pembayaran atau poin tercatat dobel | Nol: dicegah oleh ID unik di database |

#### Praktik di aplikasi Flutter

- **Struktur kode rapi**: dipisah per modul (iuran, satpam, keuangan, keluhan) dengan state management Riverpod, dan aturan lint ketat.
- **Offline-first untuk satpam**: patroli dan aktivitas disimpan di antrean lokal di HP (`offline_sync_queue.dart`, disimpan lewat shared_preferences) lalu dikirim dengan coba ulang otomatis.
- **Cache data** yang sering dibuka, sehingga layar tampil langsung lalu diperbarui di belakang.
- **Kompres foto di HP** sebelum upload, dan thumbnail kecil untuk daftar.
- **Daftar panjang dimuat bertahap** (pagination), bukan sekaligus.
- **Versi web (PWA) untuk iPhone**: build Flutter web dengan cache service worker supaya pembukaan kedua cepat. Pembukaan pertama di web lebih lambat dari aplikasi Android, jadi ukuran dan halaman awal dijaga seringan mungkin dan diuji di iPhone nyata.

#### Praktik di backend

- **Aturan bisnis penting di server**, bukan di HP: perhitungan tagihan, validasi patroli, poin, dan slip gaji dijalankan di database atau Edge Function, sehingga tidak bisa diakali dari aplikasi.
- **Transaksi database** untuk persetujuan dan pembayaran: semua bulan tercentang bersamaan, atau tidak sama sekali.
- **Idempotensi**: setiap kiriman dari HP membawa ID unik; kiriman ulang karena sinyal putus tidak membuat data dobel.
- **Index database** pada kolom yang sering dicari (rumah, bulan, satpam, tanggal).
- **Row Level Security** di semua tabel, diuji per peran.
- **Backup harian** otomatis ke Google Drive komplek (lihat bagian jangka panjang); pemulihan ke titik waktu tertentu baru tersedia jika naik ke paket berbayar. Restore diuji minimal tiap 6 bulan.

#### Pemantauan

- **Laporan crash** otomatis (Firebase Crashlytics untuk Android, Sentry untuk web dan backend).
- **Peringatan ke pengembang** jika tugas terjadwal gagal, misalnya tagihan bulanan tidak terbit atau reminder patroli tidak terkirim.
- **Halaman status sederhana** di web admin: waktu terakhir sinkron tiap HP satpam dan jumlah data yang masih antre.

#### Rilis

- Uji otomatis dan build dijalankan di CI (GitHub Actions) setiap ada perubahan kode.
- Versi rilis dibangun dengan `DEMO_MODE=false`, jadi akun contoh, tombol pilot, dan komplek uji coba lokal tidak ikut. CI menjalankan tes penjaga kebocoran mode uji coba dengan pengaturan ini.
- Pengaturan server untuk PWA dan AAB diambil dari secret di GitHub Environment `staging`: SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, FIREBASE_PROJECT_ID, FIREBASE_MESSAGING_SENDER_ID, FIREBASE_WEB_API_KEY, FIREBASE_WEB_APP_ID (Android: FIREBASE_ANDROID_API_KEY dan FIREBASE_ANDROID_APP_ID). Kalau ada yang kosong, langkah deploy gagal dan menyebut nama secret yang belum diisi, sehingga PWA yang tidak tersambung ke server tidak pernah terbit.
- Setiap push ke `main` yang lolos CI otomatis dipasang ke Environment `staging` lewat `deploy.yml`: migrasi database (`supabase db push`), fungsi server `firebase-set-claims`, `send-push`, `quota-check`, dan `archive-photos`, serta PWA ke Cloudflare Workers. Fungsi `cleanup-uploads` belum ikut di workflow ini, jadi dipasang manual. Produksi dipasang lewat `workflow_dispatch` dengan target produksi. Saat ini `staging` dan `production` hanya nama tempat menyimpan secret dan menunjuk ke project Supabase yang sama, jadi migrasi yang di-merge ke `main` langsung terpasang di server yang dipakai.
- **Notifikasi push (FCM)** baru jalan setelah sisi server diisi (PR #64, sudah dicoba dan berfungsi): (1) Supabase → Edge Functions → Secrets: `FIREBASE_SERVICE_ACCOUNT` (JSON service account Firebase) dan `CRON_SECRET`; (2) Supabase Vault: `project_url`, `cron_secret` (sama dengan `CRON_SECRET`), dan `edge_gateway_jwt`; (3) ekstensi `pg_cron` dan `pg_net` aktif, lalu jalankan `select app.ensure_cron_schedules();`; (4) secret GitHub `FIREBASE_WEB_VAPID_KEY` untuk build PWA. Push web dikirim sebagai pesan data saja (judul dan isi di `data`) supaya tidak tampil ganda, notifikasi saat tab PWA terbuka ditampilkan lewat service worker, dan Android memakai ikon notifikasi putih `ic_stat_jaga`.
- Aplikasi Android dirilis lewat tag (`release.yml`): tag `vX.Y.Z-beta.N` membangun APK dan membagikannya ke penguji lewat Firebase App Distribution (grup `internal-team`), sedangkan tag `vX.Y.Z` membangun AAB untuk Play Console jalur internal. Variabel `RELEASE_TARGET` (`firebase` atau `play`) memilih tujuannya, dan secret `FIREBASE_SERVICE_ACCOUNT_JSON` dipakai untuk unggah ke App Distribution. Supaya login Google jalan di APK beta, sidik jari SHA-1 dan SHA-256 dari keystore upload harus didaftarkan di aplikasi Android proyek Firebase. Langkah lengkapnya di [panduan-rilis-otomatis.md](docs/panduan-rilis-otomatis.md).
- Rilis bertahap: dicoba dulu di HP pengurus dan satu satpam, baru dibagikan ke semua.
- Aplikasi memeriksa versi terbaru dan meminta update jika ada perbaikan penting.

### Jangka panjang dan pergantian pengurus

Data dan akun di aplikasi milik komplek, bukan milik orang tertentu, sehingga saat pengurus berganti cukup dilakukan serah terima di aplikasi tanpa mengubah kode.

#### Kepemilikan akun

- Server bersama (Supabase, Firebase, hosting web, repositori kode GitHub) didaftarkan dengan **email khusus layanan Jaga Komplek**, bukan email pribadi, dan aksesnya dipegang **minimal dua orang** dengan kata sandi di pengelola kata sandi bersama.
- Di dalam aplikasi, komplek dimiliki **pengurusnya**, bukan akun tertentu: ketua bisa menambah ketua baru lewat undangan, dan aplikasi menolak mencopot ketua terakhir. Arsip foto dan backup komplek disimpan ke Google Drive milik komplek.
- Ada peran **Admin Sistem** yang terpisah dari jabatan pengurus, untuk urusan teknis; peran ini tidak ikut menyetujui iuran atau keuangan.

#### Masa jabatan pengurus

- Setiap pengurus punya **periode jabatan** (tanggal mulai dan selesai).
- Saat periode selesai, hak pengurusnya dicabut otomatis dan akunnya kembali menjadi akun warga biasa.
- Aplikasi menolak menghapus ketua terakhir, sehingga komplek tidak pernah tanpa pengurus.
- Nama pengurus lama tetap tercatat di riwayat persetujuan dan audit log; riwayat tidak ikut hilang.

##### Pengurus baru lewat undangan

- Link undangan pengurus berlaku **10 menit** dan sekali pakai (migrasi `0079`, `0118`, `0123`, AB-01). Nomor WhatsApp penerima bersifat **opsional** sejak `0123`: pengurus cukup membuat lalu **Salin link** atau **Bagikan** (atau memilih warga tertentu). Paling banyak 4 link aktif dan 10 link per hari per komplek.
- Penerima membuka link, masuk dengan Google, mengisi nama dan rumah, lalu melihat layar **Menunggu persetujuan**. Ia baru menjadi pengurus setelah pengurus inti menekan **Setujui** di kartu permintaan di dasbor pengurus (bukan dirinya sendiri). Begitu disetujui, rumah pengurus baru langsung aktif beserta tagihan bulan berjalan (`0123`). Kartu persetujuan muncul sendiri begitu link dibuka dan ikut dihitung di "Perlu tindakan". Layar menunggu memeriksa sendiri tiap 10 detik, merespons notifikasi FCM seketika, kembali walau aplikasi ditutup, dan bisa dibatalkan oleh penerima. Permintaan yang tidak diputuskan dalam 24 jam ditutup sebagai kedaluwarsa (migrasi `0118`).
- **Satu rumah satu pengurus** (migrasi `0118`): calon pengurus yang mengisi rumah yang sudah dipakai pengurus lain, atau rumah yang sedang diajukan calon pengurus lain, ditolak dengan pesan yang menyebut rumahnya. Dicek saat membuat undangan untuk warga terpilih, saat link dibuka, dan saat Setujui ditekan.
- Rincian semua alur onboarding (komplek baru, pengurus, warga, satpam, HP Pos, hapus akun) ada di `docs/usecase/Onboarding.md`.
- Jabatan yang bisa diundang: bendahara, koordinator keamanan, sekretaris, dan pemeriksa kas. **Ketua tidak bisa diberikan lewat link**; ketua baru lewat serah terima jabatan.
- Selain ketua, pengurus yang baru menjabat kurang dari 7 hari belum bisa mengundang pengurus lain. Akun anonim dan akun HP Pos tidak bisa membuka atau menerima undangan.

##### Berhenti, diberhentikan, dan hapus akun

- **Mundur sendiri** (`resign_from_committee`) ditolak untuk ketua terakhir (`LAST_KETUA`) dan saat serah terima jabatannya masih berjalan.
- **Pemberhentian pengurus** (migrasi `0105`, AB-21): diusulkan satu pengurus dan disetujui pengurus inti lain yang sudah menjabat minimal 30 hari dan bukan orang yang baru diundang oleh pengusul. Memberhentikan **ketua** butuh 2 penyetuju (atau 1 bila pengurus inti lain hanya satu) dan masa tunggu 48 jam; ketua diberi tahu dan bisa membatalkan dengan alasan, dan semua warga ikut diberi tahu. Akibatnya komplek yang baru dibuat belum bisa memberhentikan pengurus selama 30 hari pertama.
- **Hapus akun** mengikuti aturan berhenti jadi pengurus (migrasi `0085`, AB-29): pengurus yang masih memegang jabatan tidak bisa menghapus akunnya untuk melewati aturan di atas.

#### Alur serah terima

Rincian lengkap ada di `docs/usecase/Pergantian_pengurus.md`; server di migrasi `0078_committee_handover_v2.sql`.

1. Pengurus lama menekan **Serahkan** pada jabatannya dan memilih penerus dari warga terdaftar. Ketua juga bisa diserahkan dengan cara ini. Satu jabatan hanya punya satu serah terima yang berjalan.
2. Aplikasi membuat **laporan serah terima** otomatis: saldo per rekening, pembayaran yang menunggu verifikasi, pengeluaran yang belum disetujui, kasbon, keluhan terbuka, dan rumah yang menunggak.
3. Penerus melihat tawaran di Beranda dan **menerima atau menolak** dalam 7 hari. Lewat 7 hari, tawaran kedaluwarsa. Jabatan tanpa uang (sekretaris, koordinator keamanan) langsung berpindah saat diterima.
4. Untuk jabatan yang memegang uang, penerus mendaftarkan rekening penerima. **Saldo di rekening pribadi pengurus lama dipindahkan** dan dicatat sebagai *transfer antar rekening* dengan foto bukti; kas tunai diserahkan langsung dengan foto berita acara hitung kas.
5. Penerus mengonfirmasi **saldo yang diterima** sesuai mutasi rekeningnya. Selisih sampai Rp10.000 (bisa diatur) dicatat otomatis sebagai biaya bank; di atas itu wajib dijelaskan pengurus lama.
6. Penerus atau pengurus lain menyelesaikan serah terima. Dalam satu langkah: jabatan lama berakhir, jabatan penerus dimulai, rekening lama dinonaktifkan, kas tunai berpindah pemegang, dan warga menerima pengumuman. Pengurus lama tidak bisa menyelesaikan sendiri bila masih ada pengurus lain.
7. Serah terima bisa dibatalkan selama belum ada saldo bank yang berpindah. Ketua terakhir tidak bisa mundur; ia harus menyerahkan jabatannya.

Status pembangunan (PR #45): Tahap 1 sampai 3 dan 5 di use case sudah ada. **Belum dibuat:** Tahap 4 (serah terima paksa untuk pengurus yang tidak bisa dihubungi; kolom `is_forced` sudah ada), sehingga komplek yang sudah tidak punya ketua belum bisa mendapat ketua baru lewat aplikasi. Juga belum: snapshot sinkron serah terima, realtime `committee_terms`, tombol di baris P23, entri "Perlu tindakan", dan laporan serah terima di W21/W22. Mode demo hanya bisa memulai dan membatalkan serah terima. Batas selisih saldo serah terima termasuk pengaturan yang dibatasi nilainya (`0084`, AB-30), supaya tidak bisa dinaikkan untuk menutupi kas yang hilang.

#### Hosting gratis dan batasnya

- Untuk pilot dan beberapa komplek pertama, server bersama bisa memakai **paket gratis**: Supabase (database, login, penyimpanan), Firebase (notifikasi, Crashlytics), dan Cloudflare Pages atau Firebase Hosting untuk versi web.
- Batas utama adalah **penyimpanan foto** (paket gratis Supabase sekitar 1 GB). Perkiraan: 3 gang, 9 ronde per hari, minimal 3 foto per gang per ronde (sekitar 2.400 foto per bulan), dikompres ke sekitar 70 KB, menghasilkan sekitar 170 MB foto patroli per bulan. Karena itu foto patroli disimpan **3 bulan** total: 1 bulan di server Supabase, lalu otomatis dipindah ke Google Drive komplek (gratis 15 GB) dan dihapus setelah 3 bulan; data waktu dan lokasinya tetap disimpan. Foto bukti bayar, nota, dan keluhan disimpan permanen.
- Paket gratis Supabase tidak menyediakan backup otomatis yang bisa diunduh, jadi backup harian dibuat sendiri dengan tugas terjadwal (GitHub Actions) yang menyimpan salinan database ke Google Drive komplek.
- Target: tetap di paket gratis selamanya. Admin sistem mendapat peringatan saat penyimpanan, database, atau egress mencapai 80% batas, sehingga foto bisa diarsipkan lebih cepat. Batas paket gratis perlu dicek ulang saat mulai membangun karena bisa berubah.

#### Supaya bisa dirawat bertahun-tahun

- Teknologi umum dan terbuka (Flutter, PostgreSQL), sehingga pengembang lain mudah melanjutkan dan data bisa dipindah ke layanan lain.
- **Dokumentasi** disimpan di repositori: panduan pengurus (cara verifikasi, input pengeluaran, serah terima) dan panduan teknis (cara build, deploy, restore backup).
- Semua angka dan aturan ada di konfigurasi, jadi perubahan iuran, jadwal, dan poin di tahun-tahun berikutnya tidak perlu pengembang.
- Pemeriksaan tahunan: update versi Flutter dan library, uji restore backup, dan cek batas paket hosting.

### Edge case dan penanganannya

Daftar kasus tidak biasa yang harus ditangani aplikasi, per modul. Setiap baris juga menjadi skenario uji sebelum rilis.

#### Bukti transfer, OCR, dan keaslian

OCR hanya **membantu** membaca; keputusan akhir selalu dari pencocokan mutasi rekening, karena screenshot yang diedit dengan rapi tidak bisa dideteksi dengan pasti dari gambarnya saja.

| Kasus | Penanganan |
| --- | --- |
| Format screenshot berbeda tiap bank dan e-wallet (BCA, Mandiri, BRI, BNI, BSI, DANA, GoPay, OVO, ShopeePay, QRIS) | Pembacaan per pola bank yang umum; format tidak dikenal tetap bisa diupload dan ditandai "cek manual" |
| Format angka dan tanggal beda ("Rp 200.012,00", "IDR 200,012.00", "7 Des 2026", "Dec 7") | Normalisasi ke rupiah bulat dan tanggal WIB; hasil bacaan ditampilkan di samping gambar untuk dicek pengurus |
| Screenshot gelap, terpotong, mode gelap, atau buram | OCR gagal tidak menolak upload; ditandai "tidak terbaca" dan diverifikasi manual |
| Screenshot berstatus "dalam proses" atau transfer terjadwal | Kata kunci status dibaca; bila bukan "berhasil", ditandai dan menunggu mutasi masuk |
| Screenshot yang sama diupload ulang, atau dipotong sedikit lalu diupload rumah lain | Cek hash persis dan hash kemiripan gambar, plus nomor referensi; duplikat ditandai merah |
| Screenshot hasil edit (nominal atau tanggal diubah) | Tidak bisa dipastikan dari gambar; tertangkap saat pencocokan mutasi. Ini alasan pembayaran tidak pernah diterima otomatis |
| Nomor referensi disamarkan oleh aplikasi bank | Dicocokkan lewat nominal unik dan tanggal saja |
| Transfer sudah masuk tapi warga lupa upload bukti | Pengurus bisa mencatat pembayaran dari mutasi tanpa bukti warga, dengan foto mutasi sebagai bukti |
| Upload bukti padahal transfer belum masuk (antarbank, akhir pekan) | Status menunggu; pengingat ke pengurus bila lebih dari 3 hari |

Peningkatan yang disarankan: pengurus pemilik rekening **mengupload file mutasi** (CSV atau e-statement dari m-banking/internet banking) tiap minggu. Aplikasi mencocokkan otomatis berdasarkan nominal unik dan tanggal, lalu pengurus tinggal menyetujui yang cocok sekaligus. Ini lebih kuat daripada OCR dan tetap gratis.

#### Iuran dan pembayaran

| Kasus | Penanganan |
| --- | --- |
| Warga transfer kurang dari tagihan | Status "kurang bayar"; pengurus memilih minta kekurangan atau mencatat sebagai saldo titipan rumah. Bulan baru tercentang saat lunas penuh |
| Warga transfer lebih | Kelebihan menjadi saldo titipan rumah, otomatis dipakai untuk bulan berikutnya, atau dikembalikan dengan bukti |
| Transfer tanpa kode unik | Sah selama nominal tidak kurang dari tagihan; kode unik hanya penanda untuk memudahkan pencocokan (PR #63, `0124`) |
| Satu transfer untuk beberapa rumah (pemilik punya dua rumah) | Satu pembayaran bisa dibagi ke beberapa rumah |
| Transfer dari rekening orang lain (anak, kantor) | Tidak masalah; pencocokan berdasarkan nominal unik, bukan nama |
| Transfer ke rekening pengurus yang sudah nonaktif | Tetap dicatat, ditandai, dan pengurus lama wajib meneruskannya sebagai transfer antar rekening |
| Bayar dobel untuk bulan yang sama | Ditolak saat verifikasi atau menjadi saldo titipan; pengembalian dicatat sebagai pengeluaran dengan bukti |
| Status rumah berubah di tengah bulan | Status pada tanggal 1 menentukan tagihan bulan itu; perubahan berlaku bulan berikutnya |
| Rumah dijual dengan tunggakan | Tunggakan menempel di rumah; pemilik baru melihatnya saat mendaftar, pengurus memutuskan penyelesaiannya |
| Penyewa pindah meninggalkan tunggakan | Tunggakan tetap di rumah dan ditanggung pemilik rumah; pemilik otomatis diberi tahu saat penyewanya menunggak |
| Iuran tambahan dimulai saat rumah kosong, lalu rumah dihuni | Ditagih untuk bulan-bulan sisanya saja, mengikuti aturan status per bulan |
| Iuran tambahan dibatalkan atau dananya berlebih | Sisa dana masuk kas umum, tercatat jelas asalnya di laporan |
| Warga lansia tanpa smartphone | Bayar tunai atau transfer; pengurus mencatat atas nama rumahnya, status tetap tampil |
| Pengurus salah menyetujui pembayaran | Dibatalkan dengan transaksi pembalik yang tercatat; bulan kembali belum lunas dan warga diberi tahu |

#### Keuangan

| Kasus | Penanganan |
| --- | --- |
| Pengurus memakai uang pribadi dulu untuk belanja komplek | Dicatat sebagai pengeluaran plus penggantian (reimburse) dengan bukti keduanya |
| Biaya admin transfer antarbank | Dicatat sebagai pengeluaran kategori biaya bank |
| Pengeluaran besar menunggu persetujuan pengurus kedua yang tidak merespons | Pengingat otomatis; setelah 3 hari bisa disetujui ketua |
| Saldo aplikasi tidak sama dengan saldo rekening | Rekonsiliasi bulanan mencatat selisih dan penjelasannya, terlihat di laporan |
| Pengurus berhenti mendadak atau tidak bisa dihubungi saat memegang uang | Ketua menjalankan serah terima paksa; saldo yang belum dipindahkan tercatat sebagai dana tertahan di laporan warga |
| Bukti pengeluaran hilang | Pengeluaran tetap dicatat dengan pernyataan dan persetujuan pengurus lain, ditandai "tanpa nota" di laporan |

#### Satpam, patroli, dan shift

| Kasus | Penanganan |
| --- | --- |
| Shift malam melewati tengah malam dan pergantian bulan | Shift dan patrolinya ikut tanggal mulai shift; poin dan potongan masuk ke bulan tanggal mulai |
| HP Android (Xiaomi, Oppo, Vivo, Samsung) mematikan aplikasi di latar belakang sehingga reminder tidak bunyi | Reminder memakai alarm tepat waktu dan notifikasi dari server sekaligus; saat setup, aplikasi memandu mematikan penghemat baterai untuk aplikasi ini dan mengujinya |
| Satpam datang terlambat | Jendela patroli tetap dari jam shift; jendela yang terlewat tetap dihitung terlewat |
| Satpam lupa keluar di HP pos | Keluar otomatis di akhir shift (plus toleransi 30 menit) |
| Pergantian shift di HP pos yang sama | Satpam berikutnya baru bisa masuk 30 menit sebelum shift-nya; patroli selalu tercatat ke satpam yang dijadwalkan |
| HP mati, baterai habis, atau rusak saat bertugas | Satpam menyanggah; pengurus bisa membatalkan potongan untuk jendela itu |
| Ada kejadian darurat saat jadwal patroli (maling, kebakaran, warga sakit) | Tombol "Menangani kejadian" dengan foto dan catatan; jendela itu tidak dipotong setelah disetujui pengurus |
| Hujan sangat deras atau banjir | Pengurus bisa menandai jam tersebut "patroli dibebaskan" untuk semua satpam |
| Tukar shift belum disetujui saat shift mulai | Satpam asli tetap bertanggung jawab; pengurus bisa menunjuk pengganti darurat |
| Pengganti jaga dua shift berturut-turut (16 jam) | Peringatan ke pengurus; jendela patroli berlaku di kedua shift |
| Satpam baru masuk atau berhenti di tengah bulan | Gaji pokok dihitung proporsional sesuai hari kerja |
| Potongan lebih besar dari bonus | Total potongan dibatasi maksimal 20% gaji pokok per bulan. Aturan ini internal pengurus dan tidak ditampilkan di aplikasi satpam; slip hanya menampilkan total potongan setelah batas, tanpa menyebut batasnya |
| Gang ditambah atau interval diubah di tengah bulan | Berlaku mulai shift berikutnya, tidak mengubah jendela yang sedang berjalan |
| Aktivitas tambahan disetujui setelah bulan ditutup | Poinnya masuk ke slip bulan berikutnya |
| Nilai rupiah per poin diubah di tengah bulan | Berlaku mulai bulan berikutnya |
| Slip sudah dibayar lalu ditemukan kesalahan | Koreksi dimasukkan ke slip bulan berikutnya, tercatat alasannya |

#### Akun, rumah, dan keluhan

| Kasus | Penanganan |
| --- | --- |
| Satu orang punya beberapa rumah | Satu akun terhubung ke beberapa rumah, tagihan tetap per rumah |
| Warga juga pengurus | Satu akun dengan dua peran; tetap tidak bisa menyetujui urusan rumahnya sendiri |
| Ganti nomor HP | Paling banyak 3 kali per minggu (`0102`). Nomor WA pertama langsung tersimpan. Ganti nomor diajukan ke pengurus dan muncul di kartu **Permintaan ganti nomor WA** di "Perlu tindakan" milik ketua dan sekretaris, dengan tombol Setujui dan Tolak. Nomor sendiri disetujui pengurus lain; hanya bila komplek belum punya ketua atau sekretaris lain, pemohon boleh menyetujui sendiri (tercatat di riwayat). Riwayat tetap di akun yang sama |
| Ganti nama perumahan | Pengurus pengelola aktif (bukan pemeriksa kas baca-saja) mengubahnya di **Pengurus & pengaturan → Nama perumahan → Ubah**. Nama 3–80 huruf, paling banyak 5 kali sehari, lewat RPC `rename_complex` (`0125`) karena tabel `complexes` tidak bisa diubah langsung dari aplikasi. Nama lama dan baru tercatat di riwayat pengurus (audit log) |
| HP hilang | Pengurus bisa mengeluarkan akun dari semua perangkat |
| HP dipakai bergantian oleh dua akun | Keluar akun menghapus pilihan layar dan jawaban "Terima undangan" milik akun sebelumnya. Kode undangan yang dibuka tetap tersimpan supaya "Ganti akun" tidak menghilangkan undangan |
| Link ke halaman tertentu dibuka sebelum login | Setelah login, halaman itu hanya dibuka bila cocok dengan akunnya: warga yang masih menunggu persetujuan tetap di layar Menunggu, warga biasa tidak dibawa ke layar pengurus atau satpam, dan akun tanpa komplek diarahkan ke "Baru pertama kali?" |
| Pemilik rumah kosong tidak pernah mendaftar | Tagihan tetap berjalan; pembayaran dicatat pengurus |
| Penyewa mendaftar tapi pemilik tidak aktif di aplikasi | Pengurus yang mengonfirmasi |
| Keluhan yang sama dilaporkan beberapa warga | Pengurus menggabungkan; semua pelapor mendapat notifikasi status |
| Keluhan ditutup padahal belum beres | Pelapor bisa membuka ulang dalam 7 hari |
| Keluhan tentang pengurus atau satpam | Langsung ke ketua, tidak terlihat oleh orang yang dikeluhkan |

#### Sistem

| Kasus | Penanganan |
| --- | --- |
| Server sedang bermasalah tanggal 1 saat tagihan dibuat | Tugas dicoba ulang otomatis dan aman diulang; pengembang diberi peringatan |
| Dua pengurus menyetujui hal yang sama bersamaan | Hanya yang pertama berhasil; yang kedua mendapat pesan sudah disetujui |
| Jam atau tanggal HP salah (misalnya tahun salah) | Semua waktu resmi dari server; data offline dicek dengan jam internal |
| Paket gratis hampir penuh | Peringatan ke admin sistem di 80% kapasitas |

#### Buku tamu dan kendaraan

| Kasus | Penanganan |
| --- | --- |
| Tamu datang lebih awal atau lebih lambat dari jam yang didaftarkan | QR berlaku sepanjang hari kunjungan (00.00–23.59); tamu menginap berlaku sampai tanggal pulang |
| QR dibagikan ke orang lain atau dipakai ulang | QR sekali pakai untuk masuk; satpam mencocokkan nama dan jumlah orang di layar; QR kedaluwarsa setelah dipakai atau hari berakhir |
| Jumlah orang lebih banyak dari yang didaftarkan | Satpam mengubah jumlahnya dan warga tujuan mendapat notifikasi |
| Warga tidak menjawab izin dan tidak bisa ditelepon | Tamu menunggu di pos sampai warga tujuan bisa dihubungi; satpam mencoba menelepon lagi setiap 10 menit |
| Ojek online atau kurir makanan | Kategori "antar cepat": plat dan rumah tujuan dicatat tanpa izin; jika lebih dari 15 menit belum keluar, ditandai |
| Tamu untuk rumah kosong atau rumah titipan | Otomatis ditandai merah; satpam menghubungi pemilik sebelum mengizinkan |
| Tamu menginap lebih dari 7 hari di satu rumah | Warga diingatkan untuk mendaftarkannya sebagai penghuni atau anggota keluarga |
| Warga tanpa HP | Pengurus atau duta gang bisa mendaftarkan tamu atas nama rumah itu; satpam bisa datang ke rumah untuk konfirmasi |
| HP satpam di gerbang tanpa sinyal | Daftar tamu hari ini dan data kendaraan tersimpan di HP, jadi pencarian tetap jalan; catatan masuk-keluar terkirim saat ada sinyal |
| Tamu menolak kendaraannya difoto | Plat dicatat manual; izin masuk tetap dari warga tujuan |
| Ada kejadian yang melibatkan tamu setelah 3 bulan | Pengurus bisa menandai kunjungan "ditahan" agar tidak terhapus otomatis; tindakan ini tercatat di audit log |
| Format plat berbeda (spasi, huruf kecil) | Dinormalisasi saat disimpan dan dicari, misalnya "b 1234 abc" menjadi B1234ABC |
| Kendaraan pinjaman atau baru | Warga bisa menambah kendaraan sementara dengan tanggal berakhir |
| Satu plat terdaftar di dua rumah (keluarga) | Diperbolehkan; satpam melihat kedua rumah |

Kasus tambahan untuk isi mandiri oleh tamu:

- **Tamu tanpa HP atau kuota:** satpam mengisi formulir yang sama di aplikasi satpam. Pos sebaiknya punya WiFi tamu.
- **Isian palsu atau iseng dari luar komplek:** formulir hanya terbuka lewat QR di pos, dibatasi per HP, dan tidak ada yang masuk tanpa dicocokkan satpam, jadi isian iseng tidak berdampak.
- **Tamu salah memilih rumah tujuan:** satpam bisa mengubah rumah tujuan sebelum mengirim permintaan izin.
- **Tamu yang sudah didaftarkan warga:** tetap cukup memindai QR undangannya; tidak perlu mengisi ulang.
- **Persetujuan data:** formulir menampilkan satu baris pemberitahuan bahwa data dipakai untuk keamanan dan dihapus otomatis setelah 3 bulan.

Keamanan formulir tamu, satu-satunya halaman publik aplikasi:

- **Halaman web milik aplikasi sendiri**, bukan Google Form; data langsung masuk ke database komplek dan muncul di aplikasi satpam secara langsung.
- **Hanya bisa menambah, tidak bisa membaca:** formulir tidak menampilkan nama warga, daftar rumah lengkap, atau data apa pun dari database. Rumah tujuan dipilih dari nomor rumah saja.
- **Kode QR berganti setiap hari:** ditampilkan di HP pos atau dicetak harian, sehingga foto QR lama tidak bisa dipakai dari luar.
- **Batas isian dan anti-bot:** maksimal beberapa isian per HP per jam, plus pengecekan anti-bot yang gratis.
- **Hangus otomatis:** isian yang tidak dicocokkan satpam dalam 30 menit dihapus.
- **Akses database terpisah:** formulir memakai fungsi server khusus dengan izin tulis terbatas ke tabel tamu saja, bukan akses langsung ke database.

#### Buku mutasi jaga

| Kasus | Penanganan |
| --- | --- |
| Satpam berikutnya terlambat atau tidak datang | Serah terima tercatat "tanpa penerima", koordinator keamanan diberi tahu, dan aturan jaga dua shift berlaku |
| HP pos dipakai bergantian | Satpam lama mengisi serah terima, satpam baru masuk dengan PIN-nya di HP yang sama lalu mengonfirmasi |
| Satpam lupa mengisi serah terima | Pengingat 15 menit sebelum shift berakhir; akun belum bisa keluar sebelum diisi, minimal "tidak ada kejadian" |
| Inventaris hilang atau rusak | Tercatat siapa yang terakhir menerima dalam kondisi baik. Default: penggantian ditanggung kas komplek. Pengaturan opsional memungkinkan pengurus membebankannya ke satpam, dan tetap perlu persetujuan pengurus untuk tiap kejadian |
| Kejadian dilaporkan terlambat | Waktu kejadian boleh diisi mundur maksimal 24 jam; waktu pelaporan tetap tercatat |
| Kejadian sensitif (urusan rumah tangga, warga mabuk) | Kategori "rahasia", hanya terlihat oleh ketua dan koordinator keamanan |

#### Paket dan kurir

| Kasus | Penanganan |
| --- | --- |
| Nama atau nomor rumah di label tidak jelas | Status "tujuan tidak jelas" dengan foto label, ditampilkan ke pengurus untuk dicari pemiliknya |
| Paket rusak saat diterima | Foto kondisi wajib sebelum satpam menandatangani terima dari kurir; tercatat "kemasan rusak" |
| Makanan atau barang mudah rusak | Tanda prioritas, notifikasi berulang, dan satpam menelepon jika 1 jam belum diambil |
| Diambil oleh orang lain | Hanya anggota rumah terdaftar, atau orang yang diberi kode ambil 4 digit dari aplikasi |
| Paket hilang dari pos | Foto terima, daftar paket per shift di buku mutasi, dan foto serah terima menunjukkan terakhir di tangan siapa |
| Paket lebih dari 7 hari tidak diambil | Pengingat ke pemilik dan pengurus; lewat 14 hari paket tetap disimpan di pos, dengan pengingat mingguan ke pemilik |
| Banyak paket sekaligus (musim belanja daring) | Satu foto boleh berisi beberapa paket untuk rumah yang sama |
| Warga menitipkan paket retur ke kurir | Opsional: satpam menyerahkan ke kurir dengan foto serah terima, warga mendapat notifikasi |

#### Pengingat, pengumuman, riwayat, dan ekspor

| Kasus | Penanganan |
| --- | --- |
| Nomor HP warga salah atau tidak memakai WhatsApp | Tombol menampilkan "nomor tidak valid"; pengurus memperbaiki di data rumah |
| Warga tidak mau diingatkan lewat WhatsApp | Bisa memilih "pengingat hanya lewat aplikasi" di profil |
| Rumah yang baru bayar dan masih menunggu verifikasi | Otomatis dilewati dari antrean pengingat |
| Akun WhatsApp pengurus berisiko dibatasi karena mengirim banyak pesan | Antrean dikirim manual satu per satu dengan saran jeda, maksimal sekitar 20 pesan per sesi |
| Rekap tunggakan untuk grup | Hanya menyebut nomor rumah, tanpa nominal, sesuai keputusan status bayar terbuka |
| Satu rumah punya beberapa akun | Pengumuman penting cukup dibaca satu anggota; tercatat siapa yang membaca |
| Warga tanpa aplikasi | Duta gang menandai "sudah disampaikan langsung" |
| Pengumuman penting diubah setelah dibaca | Status dibaca direset dan warga diminta membaca ulang |
| Riwayat menampilkan data pribadi lama (misalnya nomor HP) | Disamarkan untuk pemeriksa kas; terlihat utuh hanya untuk ketua |
| Riwayat sangat panjang | Ditampilkan per halaman; data di atas 2 tahun diarsipkan ke Google Drive |
| File ekspor berisi data pribadi | Hanya ketua, bendahara, dan admin sistem; file diberi kata sandi; link unduh kedaluwarsa 24 jam; setiap ekspor tercatat |
| Pulihkan ke database yang sudah berisi data | Ditolak di versi 1; pemulihan hanya ke database kosong |
| File ekspor dari versi aplikasi lama | Skema diperbarui otomatis saat impor; file dari versi yang lebih baru dari aplikasi ditolak dengan pesan untuk memperbarui aplikasi |
| Ekspor terlalu besar untuk diproses sekaligus | Dipecah per bulan, diproses di latar belakang, dan hasilnya dikirim ke Google Drive komplek |

#### Mulai pakai dan multi-komplek

| Kasus | Penanganan |
| --- | --- |
| Ketua tidak terbiasa dengan aplikasi | Wizard 4 langkah dengan nilai bawaan terisi, lalu Persiapan komplek yang menuntun langkah berikutnya. Data contoh pilot hanya ada di versi uji coba (demo), tidak di versi rilis |
| Server salah menolak isian saat Buat komplek | Wizard kembali ke langkah yang isiannya perlu diperbaiki (data komplek, rumah, rekening, atau iuran), bukan hanya menampilkan pesan di langkah terakhir. Kirim ulang tidak membuat komplek dobel |
| Salah ketik iuran (kelebihan nol) | Iuran per item dibatasi maksimal Rp10.000.000 per bulan saat membuat komplek; item yang diisi Rp0 tidak ditagih dan tidak disebut di kartu Komplek siap |
| Versi rilis dibuka tanpa server tersambung | Tidak ada komplek uji coba lokal yang dibuat. Layar Masuk menampilkan kartu "Server belum tersambung" dan pembangunan PWA/AAB di GitHub gagal dengan nama pengaturan (secret) yang belum diisi |
| Komplek dibuat dua kali atau oleh orang yang salah | Satu akun maksimal 3 komplek per hari; komplek kosong tanpa warga bisa dihapus pembuatnya; pengurus lain hanya masuk lewat undangan ketua |
| Link undangan pengurus bocor ke grup | Link terikat ke nomor WhatsApp penerima, sekali pakai, berlaku 10 menit, dan jabatannya sudah ditentukan. Pembuka link baru menjadi pengurus setelah disetujui pengurus inti, jadi link bocor tidak langsung memberi akses. Link yang belum dipakai bisa dibatalkan (`0079`) |
| Orang menerima link undangan tapi tidak mau bergabung | Layar Masuk dan layar Gabung menawarkan **Terima** atau **Tolak**. Tolak menghapus kode yang tersimpan dan kembali ke "Baru pertama kali?" |
| Orang luar memakai link warga | Link warga hanya untuk mendaftar; semua pendaftaran menunggu **Setujui** dari pengurus sebelum melihat data komplek |
| Warga salah ketik blok atau nomor rumah | Blok dan nomor dirapikan otomatis ("a" dan "012" menjadi A-12); pengurus melihat tanda **Rumah baru** sebelum menyetujui, jadi rumah fiktif bisa ditolak |
| Dua warga daftar ke rumah yang sama | Keduanya masuk ke rumah yang sama setelah disetujui (misalnya suami dan istri); rumah tidak dibuat dobel |
| Satpam belum punya jadwal di hari pertama | Di langkah Satpam aktif, pengurus menambah satpam lalu mengetuk **Terbitkan jadwal & selesai**; jadwal bergilir dibuat dari shift yang diatur, mulai dari shift yang sedang berjalan. Kalau langkah ini dilewati, info satpam di beranda warga tetap tersembunyi sampai jadwal terbit |
| Titik patroli belum disimpan | Jadwal tetap bisa terbit. Patroli jalan dengan satu titik "Keliling komplek" (GPS tetap dicatat); pencocokan per gang aktif setelah koordinator menyimpan titik |
| Rekening transfer belum diisi | Layar Bayar memberi tahu warga untuk bayar tunai ke pengurus dulu; pembayaran tunai dicatat pengurus |
| Excel salah format, kolom hilang, atau nomor rumah dobel | Ditandai per baris dengan saran perbaikan; impor Excel sendiri opsional |
| Saldo awal tidak diketahui pasti | Isi perkiraan dengan tanda "perlu dicek"; dikunci setelah dikonfirmasi pengurus kedua |
| Ada data salah setelah dipakai | Koreksi lewat transaksi penyesuaian yang tercatat di audit log |
| Komplek dibuat di tengah bulan | Tagihan pertama langsung untuk bulan berjalan (keputusan Bams, 10 Des 2026) |
| Batas paket gratis server bersama | Satu proyek Supabase untuk semua komplek; foto dikompres dan diarsip ke Drive; admin sistem diberi peringatan di 80% batas, lalu pindah ke paket berbayar yang dibiayai langganan saat komplek bertambah |
| Satu warga punya rumah di dua komplek | Satu akun Google bisa menjadi anggota beberapa komplek; komplek yang dibuka dipilih di profil |
| Satpam bertugas di dua komplek | Akun satpam terpisah per komplek |
| Komplek berhenti memakai aplikasi | Komplek menerima file ekspor lengkap, lalu data komplek itu dihapus dari server setelah 30 hari |
| Developer tidak lagi bekerja sama | Komplek tetap memegang ekspor data dan dokumentasi; server bisa diserahkan ke pengelola lain karena kodenya terbuka |

#### Keputusan terbuka dari fitur baru

- Tamu tanpa daftar yang warganya tidak bisa dihubungi sudah diputuskan: menunggu di pos.
- COD sudah diputuskan: di luar layanan, satpam tidak menerima paket COD.
- Paket lebih dari 14 hari tidak diambil sudah diputuskan: tetap disimpan di pos.
- Inventaris pos yang hilang sudah diputuskan: default ditanggung kas komplek; pembebanan ke satpam hanya opsi di pengaturan.
- Ekspor data komplek sudah diputuskan: ketua dan bendahara (ditambah admin sistem untuk perawatan).

#### Keputusan pengurus atas edge case

| Hal | Keputusan |
| --- | --- |
| Tunggakan penyewa yang pindah | Ditanggung pemilik rumah |
| Sisa dana iuran tambahan | Masuk kas umum |
| Gaji satpam masuk atau berhenti di tengah bulan | Proporsional sesuai hari kerja |
| Batas potongan satpam | Maksimal 20% gaji pokok per bulan; internal, tidak ditampilkan ke satpam |
| QR di tiap gang | Tidak dipakai di tahap awal; fitur disiapkan dan bisa dinyalakan jika perlu |
| Pengganti satpam | Satpam cadangan lebih dulu, lalu satpam tetap (maksimal 2 shift beruntun) |
| Izin dan sakit | Dipotong; gaji pokok dibayar sesuai shift yang dijalani |
| THR | Dikumpulkan sebagai iuran tambahan dari warga |
| Kasbon | Dipotong dari gaji bulan berikutnya |
| Denda telat bayar | Tidak ada |
| Keringanan atau cicilan tunggakan | Belum diatur di versi pertama |
| Rumah usaha | Tidak ada aturan khusus; sama seperti rumah dihuni |
| Rumah digabung | Dihitung satu rumah |
| Kuitansi | Ada, PDF dengan kode QR cek keaslian |
| Hadiah warga teraktif (rating, keluhan valid, bayar tepat waktu) | Bingkisan, diserahkan setahun sekali |

Batas bonus: aktivitas tambahan maksimal 2 kali (10 poin) per hari, dan total bonus patroli + aktivitas maksimal Rp300.000 per satpam per bulan. Untuk 3 satpam, total bonus paling banyak Rp900.000 per bulan.

Catatan: batas potongan adalah satu-satunya aturan yang sengaja tidak ditampilkan di menu Aturan untuk satpam. Satpam tetap melihat daftar ronde yang terlewat selama bulan berjalan, jadi bila potongannya mencapai batas, total di slip bisa lebih kecil dari jumlah ronde terlewat dikali Rp10.000.

### Keamanan dan pembatasan penyalahgunaan

Bagian ini merangkum aturan yang ditambahkan untuk menutup celah penyalahgunaan AB-01 sampai AB-31 (daftar lengkap, pelaku, dan alasannya ada di [tasklist-security-abuse.md](docs/tasklist-security-abuse.md); langkah memasangnya di server ada di [panduan-penerapan-keamanan.md](docs/panduan-penerapan-keamanan.md)). Semua batas dicek di server (RLS, fungsi database, atau Edge Function), jadi tidak bisa dilewati dengan mengubah aplikasi. Angka bawaan bisa diubah nanti di tabel pengaturan masing-masing.

#### Akun, pendaftaran, dan komplek baru

- **Akun anonim** hanya dipakai HP Pos. Server menolak akun anonim untuk pendaftaran warga, pembuatan komplek, dan undangan pengurus (AB-03, migrasi `0081`).
- **Pendaftaran warga** paling banyak 3 per akun per hari; pendaftaran yang ditolak pengurus tidak dihitung. Semua pengurus inti diberi tahu, paling banyak satu notifikasi pendaftaran per 15 menit, dan diingatkan tiap 3 hari selama masih ada pendaftaran yang belum diputuskan lebih dari sehari (`0141`). Orang yang mendaftar sebagai pemilik rumah yang sudah punya pemilik perlu disetujui dua pengurus inti, dan pemilik lama diberi tahu (AB-09, `0095`).
- **Komplek baru** paling banyak 3 per jaringan internet per hari dan 50 per hari di seluruh aplikasi. Komplek yang 30 hari tidak dipakai (hanya pendiri dan paling banyak 1 rumah) tidak dibuatkan tagihan bulanan sampai dipakai lagi (AB-20, `0104`). Batas per jaringan hanya aktif kalau fungsi `firebase-set-claims` bisa membaca alamat IP pengguna.
- **Hapus akun** mengikuti aturan berhenti jadi pengurus: pengurus yang masih memegang jabatan tidak bisa menghapus akunnya untuk melewati aturan itu (AB-29, `0085`).

#### Akses pengurus

- **Undangan pengurus** berlaku 10 menit, sekali pakai (nomor WhatsApp opsional sejak `0123`), lalu disetujui pengurus inti lain dalam 24 jam. Rinciannya di [Pengurus baru lewat undangan](#pengurus-baru-lewat-undangan) (AB-01, `0079`, `0118`, `0123`).
- **Pemberhentian pengurus** butuh penyetuju yang sudah menjabat 30 hari dan bukan undangan pengusul; ketua butuh 2 penyetuju dan masa tunggu 48 jam. Rinciannya di [Berhenti, diberhentikan, dan hapus akun](#berhenti-diberhentikan-dan-hapus-akun) (AB-21, `0105`).
- **Pengaturan komplek** hanya menerima kunci yang dikenal dengan batas nilai per kunci; toleransi selisih serah terima paling banyak Rp100.000 dan tidak bisa dinaikkan selama serah terima berjalan; perubahan nilai yang menyangkut uang dikabarkan ke semua pengurus (AB-30, `0084`).
- **HP Pos baru** perlu disetujui pengurus di layar QR, dan HP Pos yang 72 jam tidak dipakai otomatis nonaktif (AB-11, `0087`).
- **Link satpam** berlaku 24 jam dan perlu dikonfirmasi pengurus eksekutif ("Benar, ini HP-nya") (AB-14, `0090`).

#### Keuangan

- **Rekening tujuan iuran**: rekening pertama langsung tersimpan; ganti nomor rekening perlu persetujuan pengurus inti kedua dan baru berlaku 24 jam kemudian (AB-02, `0080`).
- **Perubahan besar** (gabung rumah, ubah rumah jadi kosong, kenaikan tarif lebih dari 2x dibanding tarif bulan berjalan `0113`, iuran tambahan lebih dari 2x iuran rutin) perlu pengurus inti kedua lewat kartu "Perlu persetujuan pengurus". Pengurus tidak bisa mencatat bayar tunai, membatalkan bayar tunai, menggabungkan, atau mengubah status rumahnya sendiri. Kenaikan tarif dan iuran tambahan otomatis diumumkan, dan semua pengurus menerima ringkasan keuangan tiap Senin 08.00 WIB (AB-26, `0091`, `0113`).
- **Bukti bayar**: foto wajib, paling banyak 24 bulan sekali kirim, bukti yang sama tidak bisa dipakai dua kali, batas 3 kali perbaikan dihitung per pengirim (bisa dibuka lewat "Minta dibuka"), dan kelebihan transfer di atas Rp1 juta atau di atas 3x tagihan baru jadi saldo setelah pengurus inti kedua setuju (AB-06, AB-07, AB-08, `0092`–`0094`). Catat tunai tidak membatalkan bukti transfer multi-bulan (`0112`), dan kode unik hanya penanda mutasi (`0124`).
- **Kasbon** paling banyak setengah gaji pokok (Rp1.000.000 bila gaji pokok belum diisi), satu kasbon berjalan per satpam, potongan otomatis saat gaji dibayar (`0111`), dan yang menyetujui bukan yang mengajukan (AB-26).
- **Sanggahan** hanya sekali per pembayaran (AB-19, `0103`).

#### Satpam, HP Pos, dan patroli

- **PIN salah dikunci per HP**, jadi satu HP Pos yang terkunci tidak mengunci satpam di HP lain (AB-10, `0086`).
- **Aksi atas nama sendiri**: dari akunnya, satpam hanya mengajukan kasbon, izin, ambil tawaran shift (`0114`), konfirmasi jadwal, mengakhiri shift, dan melapor aktivitas untuk dirinya. Di HP Pos, semua itu hanya untuk satpam yang sedang masuk shift di HP itu, dan kasbon, izin, serta akhiri shift minta PIN satpam itu sekali per aksi. Laporan aktivitas tambahan paling lama untuk kegiatan 24 jam sebelumnya (AB-27, `0106`, `0114`).
- **Patroli** hanya diterima saat shift (AB-28, `0089`). Foto yang sama tidak bisa dikirim ulang dalam 30 hari; foto lebih dari 75 meter dari titik (atau di luar radius titik) atau diambil lebih dari 2 jam sebelum dikirim diberi tanda untuk pengurus. Selfie absen harus diunggah dari HP itu paling lama 10 menit sebelumnya (AB-17, `0101`).
- **Scan QR pos** bisa diwajibkan pengurus lewat toggle **Wajib scan QR di pos patroli** (`0098`); lihat [Scan QR di pos patroli](#scan-qr-di-pos-patroli).
- **Tombol "Bukan saya"** hanya untuk absen yang masih berjalan atau selesai kurang dari 12 jam, dan mengunci PIN satpam 24 jam (AB-23, `0108`).

#### Data dan privasi

- **Nomor HP** tidak bisa dibaca langsung dari tabel. Warga hanya melihat nomor pengurus dan satpam; satpam melihat nomor rumah yang alarmnya aktif atau sedang dititipkan (berbasis tanggal WIB, `0115`); pengurus melihat nomor warga lewat aplikasi versi baru. Warga tidak melihat riwayat alarm rumah lain (AB-12, `0096`, `0115`).
- **Keluhan tanpa nama** benar-benar tersembunyi dari pengurus; pelapornya disimpan di tabel terpisah yang tidak bisa dibaca pengurus (AB-15, `0099`).
- **File unggahan** tidak bisa ditimpa orang lain: hanya akun pengunggah yang bisa mengganti file, foto nota pengeluaran tidak bisa diganti setelah dikirim, dan foto profil satpam hanya bisa diganti pengurus inti, satpam itu, atau HP Pos tempat satpam itu sedang shift. Fungsi `cleanup-uploads` memeriksa isi file (harus JPG, PNG, atau WEBP) (AB-16, `0100`).

#### Kuota dan biaya

- **Unggahan** paling banyak 30 per akun per hari, 400 per satpam per hari, 2.000 per komplek per hari, dan 200 MB per komplek per 30 hari (tabel `app.storage_quota_settings`). Semua bucket foto privat dengan batas ukuran dan jenis file. Berkas yatim dibersihkan `cleanup-uploads` tiap hari 04.00 WIB; mula-mula hanya mencatat, dan baru menghapus setelah secret `CLEANUP_UPLOADS_DELETE=true` diisi (AB-04, `0082`).
- **Tombol darurat** lebih dari 3 kali dalam 1 jam atau 5 kali dalam 24 jam dari satu akun perlu konfirmasi pengurus (AB-05, `0083`).
- **Fungsi server** `send-push`, `quota-check`, `archive-photos`, dan `cleanup-uploads` memakai `verify_jwt = true`; jadwal pg_cron memanggilnya dengan token dari Vault (AB-13, `0097`, dipastikan idempoten lewat `0122`). `send-push` dan `quota-check` menolak method selain POST/OPTIONS (HTTP 405), memakai perbandingan secret konstan waktu, dan menyembunyikan pesan galat internal pada HTTP 500.
- **Notifikasi**: ganti nomor WA paling banyak 3 kali per minggu, pengumuman ber-notifikasi paling banyak 5 per hari per komplek, pengumuman "penting" 1 per hari, dan paling banyak 3 HP penerima notifikasi per akun (HP ke-4 menggantikan yang paling lama) (AB-18, `0102`).
- **Tabel yang terus tumbuh** dibersihkan tiap hari 03.30 WIB, dan umpan balik aplikasi paling banyak 3 kali sehari per akun (AB-19, `0103`).

#### Pengumuman, notifikasi, dan penilaian

- Pengumuman yang berisi link atau nomor panjang (8 digit atau lebih, misalnya rekening atau nomor HP) diberi peringatan untuk warga: bayar iuran hanya ke rekening di halaman pembayaran aplikasi. Bila komplek punya lebih dari satu pengurus inti, pengumuman seperti itu ditahan sampai pengurus inti lain menyetujuinya; kalau ditolak, pengumuman dihapus. Mengubah link di Info Komplek diberitahukan ke pengurus lain (AB-24, `0109`).
- Token notifikasi milik pendaftar yang belum disetujui atau sudah ditolak dihapus (termasuk token sementara calon pengurus yang dibatalkan/ditolak/kedaluwarsa, `0123`), dan siaran "semua warga" dari `send-push` hanya ke akun yang sudah disetujui dan aktif (AB-25, `0110`, `0123`).
- Penilaian satpam hanya untuk bulan berjalan, tanggal 20 sampai akhir bulan WIB; lihat [Rating](#rating-bulanan-satpam) (AB-22, `0107`).

#### Yang dicek di dashboard, bukan di kode

Beberapa pengaman tidak bisa dipastikan dari repo karena diatur di konsol Supabase atau Firebase. Langkahnya ada di [panduan-penerapan-keamanan.md](docs/panduan-penerapan-keamanan.md):

- **Firebase App Check** belum dipasang di kode aplikasi maupun di fungsi server. Rencananya dinyalakan dulu dalam mode monitor di konsol Firebase; penegakan penuh butuh perubahan kode terpisah.
- Pendaftaran anonim di Firebase Authentication dibatasi atau dimatikan kalau tidak dipakai selain HP Pos.
- Bucket Storage privat dengan batas ukuran dan jenis file.
- Schema `graphql_public` dihapus dari API, Realtime memakai channel privat, serta spend cap dan peringatan biaya di Supabase dan Google Cloud tetap menyala (AB-13).
- Alamat IP pengguna terbaca oleh `firebase-set-claims` (syarat batas komplek baru per jaringan).

### Catatan teknis dan risiko desain

Bagian ini menutup celah teknis yang ditemukan saat meninjau rancangan; masing-masing adalah keputusan desain yang harus diikuti saat membangun.

#### Uang dan tagihan

- **Uang disimpan sebagai bilangan bulat rupiah**, bukan desimal, supaya tidak ada selisih pembulatan.
- **Tarif berversi**: setiap tarif punya tanggal mulai berlaku. Tagihan selalu mengambil tarif yang berlaku untuk bulannya.
- **Tagihan dibuat otomatis tanggal 1** tiap bulan oleh tugas terjadwal, dan tugas ini aman dijalankan ulang (tidak membuat tagihan dobel).
- **Bayar di muka**: saat warga membayar bulan yang belum terbit, tagihan bulan itu langsung dibuat dengan tarif saat itu dan ditandai lunas; tugas bulanan melewatinya. Saat tarif naik, sistem membandingkan tarif yang sudah dibayar dengan tarif baru untuk bulan di tahun berjalan, lalu membuat tagihan selisih tanpa mengubah catatan pembayaran lama.
- **Tidak ada penghapusan data keuangan.** Kesalahan dikoreksi dengan transaksi pembalik yang tercatat, bukan dengan mengedit atau menghapus.
- **Pengurus tidak memverifikasi pembayaran rumahnya sendiri**, walau masuk ke rekeningnya; pengurus lain yang memverifikasi.

#### Patroli dan GPS

- **Risiko: gang yang berdekatan.** Akurasi GPS HP sekitar 5–20 meter. Jika jarak antar gang kurang dari sekitar 50 meter, GPS tidak bisa membedakan gang. Sebelum membangun, jarak dan akurasi GPS diukur langsung di lokasi. Jarak antar gang di komplek diperkirakan kurang dari 50 meter. Keputusan: tahap awal \*\*tanpa QR\*\* supaya tetap simpel. GPS dipakai untuk memastikan satpam berada di area komplek, dan foto tiap gang dicek acak oleh koordinator keamanan. Fitur QR tetap dibangun sebagai \*\*cadangan yang bisa dinyalakan\*\* dari konfigurasi, jika ternyata ada kecurangan pindah gang.
- **HP dinyalakan ulang saat offline** membuat jam internal mulai dari nol. Karena itu yang dicatat adalah jam HP, jam internal, dan waktu sinkron terakhir dengan server. Data yang tidak bisa dipastikan waktunya ditandai untuk dicek, bukan langsung dipotong.
- **Toleransi akurasi GPS** dicatat di tiap foto; foto dengan akurasi sangat buruk (misalnya di atas 50 meter) ditandai, bukan ditolak.

#### Versi web untuk iPhone

- Notifikasi PWA di iPhone membutuhkan iOS 16.4 atau lebih baru dan harus dipasang ke layar utama. Warga dengan iPhone lebih lama tetap bisa memakai aplikasi, tanpa notifikasi.

#### Rilis dan pembaruan

- Satu kode Flutter, dua hasil build: versi web dan APK Android.
- **Versi web**: sekali deploy, semua pengguna iPhone langsung mendapat versi terbaru.
- **APK Android**: perlu dipasang ulang; aplikasi mengecek versi terbaru dan memberi tahu pengguna, serta bisa mewajibkan update untuk perbaikan penting.
- **Perubahan data tanpa deploy**: tarif, jadwal shift, poin, aturan, dan link semuanya data di server, jadi berubah langsung di kedua versi.
- Database diubah lewat file migrasi berversi di repositori, tidak diubah manual di dashboard.

#### Privasi data (UU PDP)

- Data yang dikumpulkan seminimal mungkin. Warga lain hanya melihat nomor rumah dan status bayar, bukan nomor HP atau nominal pembayaran tiap rumah.
- Saat mendaftar, warga dan satpam menyetujui penggunaan data (nomor HP, foto, lokasi patroli).
- Selfie dan foto patroli satpam punya masa simpan terbatas (3 bulan), lalu dihapus otomatis.
- Data akun yang sudah tidak aktif (misalnya penyewa yang pindah) dianonimkan setelah periode tertentu, tetapi catatan keuangannya tetap ada.

### Gerbang, mutasi jaga, dan paket

Empat fitur ini melengkapi tugas harian satpam di luar patroli, dan masuk ke tahap pengerjaan 2. Buku tamu adalah modul opsional yang dinyalakan pengurus (mati secara default). Bagi warga semuanya opsional: mendaftarkan tamu lebih dulu dan data kendaraan hanya mempercepat urusan di gerbang; tanpa itu, satpam tetap mencatat seperti biasa.

#### Buku tamu dan izin tamu

- **Daftar lebih dulu:** warga mengisi nama tamu, jumlah orang, plat kendaraan (opsional), perkiraan jam datang, dan menginap atau tidak. Tamu menerima link berisi kode QR lewat tombol bagikan ke WhatsApp.
- **Di gerbang:** satpam memindai QR atau mencari nama atau plat, lalu tamu tercatat masuk dan keluar dengan jamnya.
- **Tamu tanpa daftar:** tamu memindai poster QR di pos dengan HP-nya sendiri, lalu mengisi formulir web singkat tanpa memasang aplikasi: nama, rumah tujuan, keperluan, jumlah orang, dan plat kendaraan (opsional). Data langsung masuk ke aplikasi satpam; satpam mencocokkan orangnya dan memotret kendaraan (bukan KTP). Tamu baru boleh masuk setelah datanya masuk dan diizinkan. Warga tujuan mendapat notifikasi "Ada tamu untuk Anda" dengan tombol Izinkan atau Tolak; jika 3 menit tidak ada jawaban, satpam menelepon.
- **Tamu tetap:** asisten rumah tangga, sopir, atau guru les didaftarkan sekali dengan jadwalnya.
- **Menginap lebih dari 1×24 jam** ditandai dan dilaporkan ke pengurus.
- **Privasi:** data tamu hanya terlihat oleh rumah tujuan, satpam yang bertugas, dan pengurus, lalu dihapus otomatis setelah 3 bulan.

#### Data kendaraan warga

- Opsional: warga boleh mendaftarkan plat, jenis, dan warna kendaraan, tetapi tidak diwajibkan dan tidak ditanyakan saat mendaftar. Bisa diisi kapan saja dari profil rumah.
- Satpam bisa mencari plat di gerbang untuk membedakan kendaraan warga, tamu, atau asing.
- Plat hanya terlihat oleh satpam dan pengurus.

#### Buku mutasi jaga

- **Serah terima shift:** satpam yang selesai mengisi kejadian selama shift, titipan, kondisi pos, dan inventaris (HT, senter, kunci portal) dengan centang kondisi.
- **Konfirmasi:** satpam berikutnya menyatakan menerima. Inventaris yang kurang otomatis tercatat dan koordinator keamanan diberi tahu.
- **Log kejadian non-darurat** bisa ditambah kapan saja dengan foto: orang mencurigakan, portal rusak, lampu mati. Kejadian fasilitas bisa langsung dijadikan keluhan.
- Pengurus melihat buku mutasi per hari; isinya tidak bisa dihapus.

#### Paket dan kurir

- Satpam menerima paket, memotret paket dan labelnya, lalu memilih rumah tujuan; warga mendapat notifikasi.
- Saat diambil, satpam memotret serah terima dan mencatat siapa yang mengambil. Paket yang lebih dari 3 hari belum diambil diingatkan.
- Paket COD di luar layanan: satpam tidak menerima, menalangi, atau dititipi uang untuk paket COD; kurir diarahkan langsung ke rumah warga.
- Daftar paket yang masih di pos ikut masuk ke buku mutasi jaga.

### Fitur pendukung produk

Empat fitur ini membuat aplikasi lebih dipercaya dan lebih mudah dijual ke komplek lain. Semuanya tetap tanpa biaya layanan.

#### Pengingat tagihan lewat WhatsApp

- Di daftar tunggakan, pengurus menekan **Ingatkan via WhatsApp**. Aplikasi membuka WhatsApp dengan pesan siap kirim berisi rumah, bulan, nominal unik, dan link bayar, memakai tautan wa.me tanpa API berbayar.
- Untuk banyak rumah, aplikasi menyiapkan antrean pesan yang dikirim satu per satu, atau rekap untuk grup tanpa menyebut nominal per rumah.
- Waktu pengingat terakhir tercatat; default maksimal sekali seminggu per rumah.

#### Tanda sudah dibaca untuk pengumuman penting

- Pengurus bisa menandai pengumuman sebagai **Penting**; warga menekan "Sudah saya baca".
- Pengurus melihat rumah mana yang belum membaca, lalu mengirim pengingat atau meminta duta gang menyampaikan langsung.
- Pengumuman biasa tetap tanpa konfirmasi.

#### Riwayat aktivitas untuk pengurus

- Audit log yang sudah ada dibuka untuk semua pengurus dan pemeriksa kas, dengan pencarian, filter per orang, modul, rumah, dan rentang tanggal, serta ekspor CSV.
- Setiap rumah dan satpam punya tab Riwayat berisi perubahan yang terkait.
- Tetap tidak bisa diubah atau dihapus oleh siapa pun.

#### Ekspor dan pulihkan data komplek

- **Ekspor lengkap:** semua data satu komplek sebagai file Excel/CSV ditambah arsip foto, dalam satu file ZIP, bisa diunduh ketua, bendahara, atau admin sistem kapan saja.
- **Pulihkan:** file ekspor bisa diimpor kembali ke server bersama, atau ke server lain bila komplek pindah pengelola, dengan pemeriksaan versi skema database.
- Backup harian ke Google Drive memakai format yang sama, jadi selalu bisa dipulihkan.
- Fitur ini juga menjadi jalur pindah dari model database milik komplek (fase 3) ke layanan langganan (fase 4).

Tabel tambahan: **guests** dan **guest\_visits** (tamu dan kunjungan), **vehicles**, **guard\_logbook** (mutasi jaga, kejadian, inventaris pos), **packages**, **reminder\_logs** (pengingat WhatsApp), **announcement\_reads**, **data\_exports**.

### Mulai pakai dari HP

Komplek mana pun bisa mulai sendiri dari HP, tanpa Excel, tanpa web admin, dan tanpa developer. Server dibuat **satu untuk semua komplek** (lihat Tech stack), jadi Bams tidak perlu membuatkan Supabase per komplek. Alur ini diperbarui 10 Des 2026 sesuai keputusan Bams: rekening diisi saat membuat komplek, tagihan langsung bulan berjalan, data wajib warga lengkap sejak daftar, setiap pengurus juga punya rumah, HP pos tanpa akun Google, dan HP pribadi satpam wajib Google. Pembaruan sore 10 Des 2026: layar Masuk hanya Google atau satpam, layar "Baru pertama kali?", wizard Buat komplek 4 langkah, Persiapan komplek (pengurus, shift, satpam), dan info satpam disembunyikan sampai jadwal terbit.

#### Layar pertama dan pilihan setelah masuk

1. **Layar Masuk** hanya punya dua pilihan: **Masuk dengan Google** (warga dan pengurus) atau **Masuk sebagai satpam** (HP pos atau HP pribadi satpam). Tidak ada menu lain.
2. Kalau orang itu membuka link undangan (`/gabung/KODE`) sebelum masuk, layar Masuk menampilkan kartu undangan dengan tombol **Terima** dan **Tolak**. Terima lanjut ke Masuk dengan Google lalu ke formulir sesuai jenis undangan. Tolak menghapus kodenya.
3. Akun Google yang **belum punya komplek** masuk ke layar **Baru pertama kali?** dengan dua pilihan: **Buat komplek baru** atau **Gabung dengan undangan**, plus tombol Keluar untuk ganti akun.
4. Akun yang sudah punya komplek langsung ke berandanya (warga, pengurus, atau satpam). Akun yang sudah masuk melihat banner nama akunnya dan tombol **Lanjut**.
5. Di **versi rilis** tidak ada daftar akun contoh, tombol pilot, atau komplek uji coba lokal. Semua itu hanya ada di versi uji coba (`DEMO_MODE=true`). Kalau versi rilis belum tersambung ke server, yang tampil hanya kartu "Server belum tersambung".

#### Buat komplek: wizard 4 langkah

Pengurus pertama menjadi Ketua. Tiap langkah dicek sebelum lanjut, dan nilai bawaan sudah terisi.

| Langkah | Isian | Catatan |
| --- | --- | --- |
| 1. Data komplek | Nama komplek, nama Anda, nomor WhatsApp aktif | Nama minimal 3 huruf |
| 2. Rumah Anda | Blok, nomor, status (dihuni atau disewakan) | Pengurus juga warga dan ikut bayar iuran |
| 3. Rekening untuk iuran | Nama bank, nomor rekening (6 sampai 20 angka), nama pemilik | Rekening lain bisa ditambah nanti |
| 4. Item iuran (IPL) | Keamanan dan kebersihan, bawaan Rp100.000 + Rp100.000 | Isi 0 untuk item yang tidak dipungut; maksimal Rp10.000.000 per item; total per rumah tampil langsung |

Setelah **Buat komplek**, server menyimpan komplek, rumah ketua, rekening, dan **tagihan bulan berjalan** sekaligus. Kirim ulang karena sinyal putus tidak membuat komplek dobel (kunci idempoten). Kalau server menolak salah satu isian, wizard kembali ke langkah isian itu.

#### Persiapan komplek

Begitu komplek dibuat, muncul kartu **Komplek [nama] sudah siap** berisi ringkasan rumah, rekening, dan item iuran yang ditagih, dengan tombol **Lanjutkan** atau **Nanti saja**. Lalu tiga langkah berurutan:

| Langkah | Yang dilakukan | Syarat lanjut |
| --- | --- | --- |
| 1. Undang pengurus | Pilih jabatan (bendahara, koordinator keamanan, sekretaris, pemeriksa kas), lalu buat dan **Salin link** atau **Bagikan** (nomor WhatsApp opsional sejak `0123`). Penerima membuka link dalam 10 menit, melihat nama komplek dan jabatannya, menerima atau menolak, masuk dengan Google, lalu mengisi nomor WA serta blok dan nomor rumahnya. Ia menunggu sampai pengurus inti menekan **Setujui** di dasbor (rumah langsung aktif setelah disetujui). Link sekali pakai dan bisa dibatalkan; ada tombol kirim ulang (lihat [Pengurus baru lewat undangan](#pengurus-baru-lewat-undangan)) | Minimal 1 link pengurus dibuat atau 1 pengurus sudah bergabung |
| 2. Jadwal shift satpam | Pilih 2 atau 3 shift, lalu jam mulai tiap shift. Jam selesai mengikuti shift berikutnya | Jam harus bersambung dan menutup 24 jam |
| 3. Tambah Satpam, QR HP Pos, & Terbitkan Jadwal (dipisah per halaman) | **(a) Halaman Tambah Satpam:** hanya isi nama satpam + pilih HP pos bersama (bisa set **PIN 6 angka custom** atau acak otomatis) atau HP pribadi (link undangan). **(b) Halaman Buat QR HP Pos:** terpisah khusus untuk pairing HP pos. **(c) Halaman Terbitkan Jadwal Shift:** halaman tersendiri khusus menyusun & mengetuk **Terbitkan jadwal & selesai** | Minimal 1 satpam aktif untuk menerbitkan jadwal. Bisa dilewati; info satpam di beranda warga tetap tersembunyi sampai jadwal terbit |

Persiapan komplek bisa dibuka lagi dari kartu Kesiapan komplek (tombol **Lanjutkan persiapan**, atau baris Jadwal shift). Saat dibuka lagi, langsung ke langkah shift bila undangan pengurus sudah beres atau yang membuka bukan ketua. Setelah itu pengurus mana pun bisa **Bagikan** link warga dan poster QR untuk grup WhatsApp dan papan pos.

#### Kartu Kesiapan komplek

Kartu ini ada di beranda pengurus sampai semua item wajib selesai, dan selalu bisa dibuka lagi dari **Pengurus & pengaturan**. Selama pengurus lain belum bergabung (untuk ketua) atau jadwal belum terbit (untuk ketua dan koordinator keamanan), kartu ini punya tombol **Lanjutkan persiapan** yang membuka Persiapan komplek. Centang muncul sendiri dari data nyata di server, bukan dari tombol "sudah". Tiap baris langsung membuka formulirnya.

| Kelompok | Item wajib |
| --- | --- |
| Tim pengurus | Pengurus lain bergabung |
| Satpam | Satpam terdaftar, HP pos atau HP pribadi satpam aktif, titik patroli, jadwal shift, satpam masuk shift pertama |
| Keuangan | Rekening tujuan transfer, saldo awal kas (boleh perkiraan) |
| Warga | Link warga dibagikan, warga pertama disetujui |

Item opsional bisa ditandai **Lewati** (pilihannya tersimpan di server, sama di semua HP pengurus): tunggakan lama, info komplek (link CCTV, grup WhatsApp, nomor penting), aturan poin dan gaji satpam (sudah memakai nilai bawaan), dan impor data rumah dari Excel.

#### Warga dari daftar sampai Beranda

1. Warga membuka link komplek, menerima undangan (atau menolaknya), masuk dengan Google, dan mengisi form daftar rumah. Email diambil dari akun Google. Satu akun hanya boleh punya satu pengajuan yang menunggu.
2. Saat mengetuk kirim, HP meminta izin notifikasi, lalu warga menerima notifikasi bahwa pendaftarannya sudah masuk. Layar **Menunggu persetujuan** punya tombol **Cek status** dan tombol tutup yang mengeluarkan akun (supaya bisa ganti akun), memeriksa sendiri tiap 15 detik dan saat aplikasi dibuka kembali, dan pindah sendiri setelah disetujui. Notifikasi juga dikirim saat disetujui atau ditolak.
3. Kalau ditolak, layar menampilkan alasan dari pengurus dan tombol **Perbaiki dan ajukan ulang**.
4. Setelah disetujui, warga langsung masuk Beranda, juga kalau ia membuka lagi link undangan lama, link yang sudah diganti, atau mengetuk notifikasinya. Halaman **Lengkapi data diri** (kontak darurat dan pengingat WA, opsional) hanya muncul bila nama atau nomor HP masih kosong. Ganti nomor WA dikirim sebagai pengajuan ke pengurus dan muncul di kartu **Permintaan ganti nomor WA** milik ketua dan sekretaris.
5. Warga sampai di Beranda dengan tagihan bulan berjalan.

Kalau link warga tersebar ke orang yang tidak berhak, ketua bisa menekan **Ganti kode komplek** di lembar Undang warga. Link dan poster lama langsung tidak berlaku; pendaftaran yang sudah masuk tetap ada.

#### Kepemilikan data dan akses developer

- **Server dikelola Bams** sebagai admin sistem untuk semua komplek. Akses langsung ke database hanya untuk perawatan, tidak punya peran warga, satpam, atau pengurus di aplikasi.
- **Data tetap milik komplek.** Ketua dan bendahara bisa mengekspor seluruh data komplek kapan saja (P31). Kalau komplek berhenti memakai aplikasi, data komplek itu dihapus dari server 30 hari setelah ekspor.
- **Disepakati tertulis:** karena pengelola server bisa melihat data pribadi warga, hal ini dicantumkan di kebijakan privasi dan persetujuan saat membuat komplek: tujuan (perawatan dan pembaruan), larangan memakai data di luar keperluan itu, dan cara meminta penghapusan.
- **Jika pengelola berhenti:** kode dan skema database terbuka di repositori, sehingga server bisa diserahkan ke pengelola lain atau komplek memasang server sendiri dari file ekspor.

#### Supaya benar-benar mudah

- **Dirancang untuk pengguna paling awam sekalipun:** setiap langkah wizard memakai satu fokus jelas, nilai bawaan terisi otomatis, contoh pengisian eksplisit, bahasa sehari-hari bebas istilah teknis, dan tidak mencampur Tambah Satpam, Buat QR HP Pos, serta Terbitkan Jadwal di satu halaman.
- Semua input nominal uang (`amount`) memakai `RupiahFormatter`, pilihan Bahasa dan Desain memakai **Dropdown** ringkas, dan setiap dialog dilengkapi tombol tutup ikon `(X)`.
- Semua link bisa dibuka dengan menempelkan pesan WhatsApp utuh atau mengetik kodenya saja (tanpa huruf yang mirip seperti 0/O dan 1/I).
- Data contoh pilot hanya ada di versi uji coba (demo) untuk mencoba aplikasi. Versi rilis tidak pernah menampilkannya; CI menjalankan tes khusus dengan `DEMO_MODE=false` untuk memastikan tidak ada kebocoran mode uji coba.
- Setelah warga diundang, beranda pengurus mengingatkan langkah peluncuran: jadwalkan hari pendaftaran bersama dan tunjuk duta gang.

### Roadmap: dari pilot ke produk komersial

Aplikasi dimulai sebagai proyek pilot di komplek sendiri, tetapi sejak awal memakai **satu server untuk semua komplek**. Komplek lain cukup memasang aplikasi dan menjalankan alur Mulai pakai (wizard Buat komplek lalu Persiapan komplek); tidak ada lagi tahap database terpisah per komplek.

#### Prinsip sejak hari pertama (tanpa biaya tambahan)

- **Penanda komplek di semua data:** setiap tabel punya kolom `complex_id`, dan Row Level Security memastikan satu komplek tidak bisa melihat data komplek lain.
- **Semua aturan per komplek:** iuran, shift, patroli, poin, rating, dan hadiah sudah ada di konfigurasi, jadi tiap komplek mengatur sendiri.
- **Identitas komplek bisa diatur:** nama, logo, dan warna utama komplek tampil di aplikasi.
- **Skema database berversi:** satu database bersama diperbarui sekali untuk semua komplek.
- **Swalayan:** komplek dibuat dari aplikasi lewat fungsi server `create_complex`; undangan, HP pos, dan pendaftaran warga juga lewat fungsi server yang mengecek hak aksesnya sendiri (`supabase/migrations/0005_self_serve_onboarding.sql`).

#### Fase

| Fase | Isi | Syarat lanjut ke fase berikutnya |
| --- | --- | --- |
| 1. Pilot di komplek sendiri | Tahap pengerjaan 1–4 dibangun dan dipakai 40 rumah. Pengurus menjalankan alur Mulai pakai sendiri. Biaya layanan Rp0. | Target adopsi tercapai selama 3 bulan berturut-turut (90% rumah terdaftar, 80% bayar lewat aplikasi), tidak ada bug kritis yang terbuka, dan pengurus merasa terbantu. |
| 2. Dibuka untuk komplek lain | Server yang sama, tanpa setup teknis per komplek. Halaman perkenalan sederhana, panduan singkat, dan kebijakan privasi. Tetap paket gratis selama batasnya cukup. | Satu komplek lain berhasil mulai sendiri dalam satu hari hanya dengan aplikasi. |
| 3. Layanan langganan | Langganan per rumah per bulan saat jumlah komplek membuat paket gratis tidak cukup. Dukungan pelanggan, pemantauan, dan backup terpusat. Biaya server dibebankan ke harga langganan. | — |

#### Yang perlu disiapkan sebelum komersial (fase 2–3)

- **Legal:** kebijakan privasi dan perjanjian pemrosesan data sesuai UU Pelindungan Data Pribadi; pendaftaran sebagai Penyelenggara Sistem Elektronik lingkup privat ke Kementerian Komunikasi dan Digital. Detail kewajibannya perlu dicek ulang saat fase 2 dimulai.
- **Badan usaha** untuk menerima pembayaran langganan.
- **Nama produk** yang umum, bukan nama komplek pilot, untuk aplikasi di Play Store dan versi web.
- **Harga:** langganan per rumah per bulan belum ditentukan.
- **Dukungan:** siapa yang menjawab masalah dari komplek pelanggan, dan dalam berapa lama.
- **Pembaruan:** jadwal rilis rutin dan cara memberi tahu komplek pelanggan.

### Konfigurasi, struktur data, dan tahapan

#### Yang bisa diatur dari web admin

| Area | Pengaturan |
| --- | --- |
| Iuran | Komponen, nominal, status rumah yang ditagih, iuran tambahan, rekening, tanggal pengingat |
| Satpam | Jam shift, interval patroli (default 3 jam), toleransi (default 15 menit), titik gang dan radius GPS, mode HP |
| Poin dan gaji | Poin per ronde, potongan per ronde terlewat, jenis aktivitas dan poinnya, batas poin per hari, rupiah per poin, gaji pokok per satpam |
| Keuangan | Kategori pengeluaran, batas nominal yang butuh pengurus kedua, pengingat pengeluaran rutin |
| Pengurus | Akun, jabatan, dan hak akses tiap jabatan |
| Informasi | Link CCTV, sosmed, grup WhatsApp, nomor penting |

#### Catatan aktivitas (audit log)

Setiap persetujuan, penolakan, perubahan status rumah, perubahan nominal, perubahan gaji, dan input keuangan tercatat: siapa, kapan, apa yang berubah (nilai lama dan baru). Catatan ini tidak bisa dihapus, termasuk oleh pengurus.

#### Struktur data utama

| Tabel | Isi utama |
| --- | --- |
| houses | blok, nomor, kode unik, status rumah |
| users | nama, nomor HP, peran |
| house\_members | rumah, user, pemilik/penyewa, masa sewa, aktif |
| committee\_roles | jabatan pengurus dan hak aksesnya |
| fee\_components | iuran rutin dan tambahan: nominal, mulai, jumlah bulan, status rumah yang ditagih |
| bills | tagihan per rumah, per bulan, per komponen, status |
| payments | rumah, nominal, bulan yang dibayar, bukti, hasil OCR, status, disetujui oleh |
| guards | profil satpam, gaji pokok, mode HP, perangkat terdaftar |
| shifts / shift\_assignments | jam shift, jadwal per tanggal, satpam |
| shift\_swaps | pengaju, pengganti, status, disetujui oleh |
| checkpoints | gang, koordinat, radius |
| patrol\_rounds / patrol\_photos | ronde, foto, GPS, waktu server, waktu offline, tanda mencurigakan |
| extra\_activities | jenis, foto before/after, poin, disetujui oleh |
| point\_ledger / payslips | catatan poin dan potongan, slip bulanan |
| transactions | pemasukan dan pengeluaran, kategori, bukti, input oleh, disetujui oleh |
| complaints / complaint\_history | keluhan, foto before/after, riwayat status |
| links / announcements | pusat informasi dan pengumuman |
| audit\_logs | catatan semua aktivitas penting |

Tabel tambahan dari keputusan terbaru: **bank\_accounts** (rekening tujuan transfer, minimal satu, aktif/nonaktif), **fee\_rates** (tarif berversi per komponen dengan tanggal berlaku), **house\_fee\_rules** (pengecualian per rumah, misalnya rumah kosong bebas), **opening\_balances** (saldo awal per rekening, terkunci), **account\_transfers** (transfer antar rekening saat serah terima), **committee\_terms** (periode jabatan pengurus), **committee\_handovers** dan **committee\_handover\_accounts** (serah terima jabatan, laporan, dan selisih saldo per rekening; tabel lama **handovers** usang sejak `0078`), **devices** (HP terdaftar per satpam), dan **sync\_queue\_receipts** (ID unik kiriman dari HP untuk mencegah data dobel). Untuk alur Mulai pakai: **complex\_invites** (link undangan pengurus, 10 menit, nomor WA opsional sejak `0123`; link satpam HP pribadi, 24 jam; keduanya sekali pakai), **registration\_requests** (pendaftaran warga dengan blok dan nomor yang diketik sendiri), **user\_active\_complex** (komplek yang sedang dibuka bila satu akun Google tergabung di beberapa komplek), dan kolom **complexes.join\_code** (kode link warga dan poster QR). Dari perbaikan keamanan dan pemantapan (`0079`–`0125`): **committee\_join\_requests** (permintaan bergabung dari undangan pengurus, kedaluwarsa 24 jam sejak `0118`), **bank\_account\_changes** (pengajuan ganti rekening), **committee\_removal\_approvals** (persetujuan pemberhentian pengurus), rahasia QR `qr_secret` di **checkpoints** (kode cadangan 8 huruf diturunkan dari rahasia itu), kolom `ratings.is_counted`, `announcements.has_sensitive_content`, `announcements.is_held`, serta tabel internal di skema `app` yang tidak dibaca aplikasi langsung: `finance_approvals` (kartu Perlu persetujuan pengurus), `storage_quota_settings`, `guard_pin_failures`, `pin_session_throttle`, `guard_pin_confirmations`, `guard_link_requests`, `complaint_reporters`, `upload_scans`, dan `deleted_officer_records`.

Tabel untuk kehadiran dan gaji: **attendance** (kehadiran per shift), **leave\_requests** (izin dan sakit), **shift\_offers** (penawaran shift ke calon pengganti), **guard\_rates** (gaji pokok satpam tetap dan tarif per shift cadangan, berversi), **cash\_advances** (kasbon dan cicilannya), **ratings** (rating satpam dan skor keaktifan dan pemenang bulanan). Kolom tambahan di **guards**: jenis (tetap atau cadangan) dan tanggal mulai kerja untuk menghitung THR.

#### Tahapan pengerjaan

1. **Tahap 1 (inti):** alur Mulai pakai dari HP (wizard Buat komplek 4 langkah, Persiapan komplek: undang pengurus, shift satpam, satpam aktif, lalu undang warga) dan kartu Kesiapan komplek, data rumah dan warga, iuran rutin, upload bukti dan verifikasi, kalender bayar, status semua rumah, web admin dasar, peran pengurus, pengingat tagihan lewat WhatsApp, riwayat aktivitas, ekspor dan pulihkan data komplek.
2. **Tahap 2 (satpam):** shift, satpam bertugas, patroli dengan foto dan GPS, reminder, offline, tukar shift, buku tamu, data kendaraan, buku mutasi jaga, paket dan kurir.
3. **Tahap 3 (uang dan poin):** iuran tambahan, keuangan dan laporan warga, poin, aktivitas tambahan, slip gaji.
4. **Tahap 4 (pelengkap):** keluhan warga (termasuk anonim), pusat informasi, pengumuman dengan tanda sudah dibaca, export PDF, tombol darurat, kegiatan warga dan voting, lalu fitur kerukunan warga (lomba antar gang, titip rumah, kabar warga, sapa warga baru, papan tolong-menolong, pinjam barang, usaha warga).

Tiap tahap diuji coba dulu dengan beberapa warga dan satu satpam sebelum dibuka untuk seluruh komplek.

#### Data komplek dan keputusan

| Hal | Keputusan |
| --- | --- |
| Ukuran komplek | 40 rumah, 3 gang (3 titik patroli), 3 satpam (satu per shift) |
| Iuran rumah dihuni | Rp200.000 per bulan: keamanan Rp100.000 + kebersihan Rp100.000 |
| Iuran rumah kosong | Diatur per rumah: keamanan Rp100.000 atau dibebaskan |
| Poin dan potongan (asumsi awal) | 1 poin = Rp2.000; ronde lengkap +1 poin; aktivitas tambahan +5 poin; ronde terlewat dipotong Rp10.000. Satpam yang rajin mendapat sekitar Rp180.000 bonus patroli per bulan |
| Rekening | Cukup satu rekening: rekening bendahara atau rekening atas nama komplek. Rekening tambahan boleh (misalnya satu per pengurus pemegang kas), tidak wajib. Bila lebih dari satu, warga memilih rekening tujuan, pemilik rekening yang memverifikasi, dan laporan menampilkan saldo per rekening dan total |
| CCTV | Cukup tombol yang membuka link atau aplikasi CCTV yang sudah ada |
| Platform | Flutter, satu kode: aplikasi Android lewat Play Store (akun Play Console milik Bams) untuk warga Android dan satpam; PWA lewat link untuk warga iPhone dan web admin. Tanpa App Store atau akun berbayar baru. HP satpam wajib Android |

Catatan: 3 satpam tetap ditambah 1–2 satpam cadangan. Cadangan mengisi libur mingguan, izin, sakit, dan Lebaran, sehingga satpam tetap jarang perlu jaga dua shift berturut-turut. Jika terpaksa, maksimal 16 jam dan wajib istirahat 8 jam sesudahnya.

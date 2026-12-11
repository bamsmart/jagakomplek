# Tasklist Bams: langkah demi langkah sampai go-live

Semua langkah di bawah memakai **akun Bams**, jadi harus dikerjakan Bams sendiri.
Kerjakan **berurutan**, karena beberapa langkah bergantung pada langkah sebelumnya.
Tanda ⏱ adalah perkiraan waktu.

Semua layanan memakai paket gratis (Rp0). Pengecualian: **Google Play Console**
ada biaya daftar sekali bayar **USD 25**.

**Aturan emas:**
- Kunci rahasia **jangan pernah** dikirim lewat chat atau email. Ini termasuk
  *database password*, *secret key* / *service_role*, file `.json` berisi
  `"private_key"`, keystore, dan password keystore.
- Kunci rahasia langsung ditempel ke **GitHub Secrets** atau **Supabase Secrets**.
- Simpan semua password di pengelola password (Bitwarden, 1Password, atau
  Google Password Manager) yang dipegang minimal 2 orang.

---

## Tahap A. Akun dan kepemilikan (hari 1, ⏱ 20 menit)

- [ ] **A1. Buat akun Google khusus layanan**
  1. Buka https://accounts.google.com/signup.
  2. Buat akun, misalnya `layanan.jagakomplek@gmail.com`.
- [ ] **A2. Aktifkan verifikasi 2 langkah**
  1. Buka https://myaccount.google.com/security.
  2. Klik **Verifikasi 2 Langkah** dan aktifkan.
  3. Unduh **kode cadangan**, lalu simpan di pengelola password.
- [ ] **A3. Buat dokumen "Kepemilikan Akun"**
  - Isinya: daftar layanan, email pemilik, dan 2 nama pemegang akun.
  - Contoh pemegang: Bams + 1 pengurus yang dipercaya.
- [ ] **A4. Konfirmasi final ke pengurus pilot (0.1)**
  - Hubungi ketua, koordinator keamanan, bendahara, dan sekretaris.
  - Sepakati tanggal pilot dan 5–10 rumah + 1 satpam pertama.

Mulai A5 dan seterusnya, **semua login memakai akun layanan dari A1**.

---

## Tahap B. Supabase produksi + staging (⏱ 30 menit)

- [ ] **B1. Buat proyek produksi**
  1. Buka https://supabase.com → **Start your project** → masuk dengan Google layanan.
  2. Klik **New project** dan isi:
     - Name: `jaga-komplek`
     - Region: **Southeast Asia (Singapore)**
     - Plan: **Free**
  3. Di kolom Database password, klik **Generate**, lalu simpan passwordnya.
- [ ] **B2. Buat proyek staging (F1.9)**
  - Ulangi B1 dengan nama `jaga-komplek-staging`.
  - Simpan password database-nya **terpisah** dari password produksi.
- [ ] **B3. Aktifkan ekstensi pg_cron dan pg_net di KEDUA proyek** ⚠️ **sebelum ada migrasi yang dipasang**
  1. Buka **Database → Extensions**.
  2. Cari `pg_cron` → **Enable**. Lalu cari `pg_net` → **Enable**.
  - Kenapa harus sekarang: jadwal otomatis (tagihan tanggal 1, cek ronde
    5 menitan, backup foto) hanya didaftarkan kalau pg_cron sudah aktif saat
    migrasi dipasang.
  - Kalau terlanjur dipasang sebelum pg_cron aktif, kabari Claude. Nanti
    disiapkan SQL untuk mendaftarkan ulang jadwalnya.
- [ ] **B4. Catat nilai berikut untuk masing-masing proyek**
  - **Project ref**: bagian `abcd1234` dari URL `https://abcd1234.supabase.co`.
  - **Project URL**: di **Project Settings → API Keys**.
  - **Publishable key** (`sb_publishable_...`): di halaman yang sama.
  - **Secret key** (diawali `sb_secret`, dulu bernama *service_role*): di halaman
    yang sama. **Rahasia.**
  - **Session pooler connection string**:
    1. Klik **Connect** (di atas) → bagian **Session pooler**.
    2. Salin URI-nya, lalu ganti `[YOUR-PASSWORD]` dengan password database.
    - Wajib pakai *session pooler*: koneksi langsung hanya lewat IPv6 dan
      tidak bisa dipakai dari GitHub Actions.
- [ ] **B5. Buat token akses Supabase**
  1. Buka https://supabase.com/dashboard/account/tokens.
  2. Klik **Generate new token**, beri nama `github-deploy`.
  3. Salin tokennya. **Rahasia.**

---

## Tahap C. Firebase (F0.4–F0.5, ⏱ 25 menit)

- [ ] **C1. Buat proyek Firebase**
  1. Buka https://console.firebase.google.com → **Create a project** → nama `jaga-komplek`.
  2. **Matikan Google Analytics.**
- [ ] **C2. Aktifkan cara login**
  1. Buka **Build → Authentication → Get started → Sign-in method**.
  2. Aktifkan **Google**, isi email dukungan.
  3. Aktifkan **Anonymous** (dipakai HP pos).
  4. **Jangan** aktifkan Phone/SMS (berbayar).
- [ ] **C3. Daftarkan aplikasi Android**
  1. Buka **Project settings (ikon gerigi) → Your apps → Add app → Android**.
  2. Package name: `com.yubana.jagakomplek` (harus persis).
  3. Unduh `google-services.json`. **Jangan di-commit ke git.**
  4. Kolom SHA-1 boleh dikosongkan dulu; diisi di langkah F4.
- [ ] **C4. Daftarkan aplikasi Web**
  1. Di halaman yang sama, **Add app → Web**, nama `jaga-komplek-pwa`.
  2. Salin dari potongan `firebaseConfig`:
     - `apiKey`
     - `authDomain`
     - `projectId`
     - `storageBucket`
     - `messagingSenderId`
     - `appId`
     - `measurementId` (kalau ada)
- [ ] **C5. Buat kunci notifikasi web**
  1. Buka **Project settings → Cloud Messaging → Web Push certificates → Generate key pair**.
  2. Salin **VAPID key**.
- [ ] **C6. Buat service account untuk Supabase (F0.7)**
  1. Buka **Project settings → Service accounts → Generate new private key**.
  2. File JSON akan terunduh. Biarkan dulu; dipakai di D2, lalu langsung dihapus.

---

## Tahap D. Sambungkan Firebase ke Supabase (F0.6–F0.7, ⏱ 15 menit, di KEDUA proyek Supabase)

- [ ] **D1. Sambungkan login Firebase**
  1. Di Supabase, buka **Authentication → Sign In / Providers → Third-party Auth → Add provider → Firebase**.
  2. Isi **Firebase Project ID** (dari C4), lalu simpan.
- [ ] **D2. Isi Edge Function Secrets**
  - Buka **Edge Functions → Secrets → Add new secret**, lalu buat:
    - `FIREBASE_SERVICE_ACCOUNT` = **seluruh isi** file JSON dari C6.
    - `CRON_SECRET` = teks acak panjang. Cara membuatnya: di Terminal Mac
      ketik `openssl rand -hex 32`. Simpan juga hasilnya di pengelola password.
  - Setelah dua secret ini tersimpan di kedua proyek, **hapus file JSON C6
    dari laptop** dan kosongkan Trash.
- [ ] **D3. Simpan alamat proyek dan CRON_SECRET ke Vault** (agar pg_cron bisa memanggil Edge Functions)
  - Buka **SQL Editor → New query**, tempel, lalu ganti isinya:
    ```sql
    SELECT vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
    SELECT vault.create_secret('<CRON_SECRET yang sama dengan D2>', 'cron_secret');
    ```
  - Klik **Run**.

---

## Tahap E. Kunci upload Android (F0.9, ⏱ 15 menit)

- [ ] **E1. Buat keystore** di Terminal Mac:
  ```sh
  keytool -genkeypair -v -keystore ~/jagakomplek-upload.jks \
    -keyalg RSA -keysize 2048 -validity 10000 -alias upload
  ```
  - Isi password dan data nama/organisasi.
  - Simpan **file .jks + password + alias `upload`** di 2 tempat aman.
  - Keystore yang hilang tidak bisa diganti dengan mudah.
- [ ] **E2. Ambil teks base64 keystore**
  - Ketik `base64 -i ~/jagakomplek-upload.jks | pbcopy`. Hasilnya langsung
    tersalin dan siap ditempel di F2.
- [ ] **E3. Ambil teks base64 google-services.json**
  - Ketik `base64 -i ~/Downloads/google-services.json | pbcopy`.
- [ ] **E4. Ambil sidik keystore**
  - Ketik `keytool -list -v -keystore ~/jagakomplek-upload.jks -alias upload`.
  - Salin **SHA1** dan **SHA256**.
  - Lalu di Firebase, buka **Project settings → aplikasi Android → Add fingerprint**
    dan tempel keduanya.

---

## Tahap F. GitHub Secrets & Environments (F9.1, ⏱ 30 menit)

Buka https://github.com/bamsmart/jagakomplek → **Settings**.

- [ ] **F1. Buat 2 Environment**
  - Buka **Environments → New environment**, buat `staging` lalu `production`.
  - Di `production`, centang **Required reviewers** dan isi nama Bams, supaya
    rilis produksi harus disetujui dulu.
- [ ] **F2. Isi Environment `staging`** (nilai dari proyek **staging**)

  | Secret | Isi |
  |---|---|
  | `SUPABASE_PROJECT_REF` | ref staging (B4) |
  | `SUPABASE_DB_PASSWORD` | password DB staging (B2) |
  | `SUPABASE_ACCESS_TOKEN` | token B5 |
  | `SUPABASE_URL` | Project URL staging |
  | `SUPABASE_PUBLISHABLE_KEY` | publishable key staging |
  | `FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_STORAGE_BUCKET`, `FIREBASE_AUTH_DOMAIN`, `FIREBASE_MEASUREMENT_ID`, `FIREBASE_WEB_API_KEY`, `FIREBASE_WEB_APP_ID` | dari C4 |
  | `FIREBASE_WEB_VAPID_KEY` | dari C5 |
  | `FIREBASE_ANDROID_API_KEY` | `google-services.json` → `client[0].api_key[0].current_key` |
  | `FIREBASE_ANDROID_APP_ID` | `google-services.json` → `client[0].client_info.mobilesdk_app_id` |
  | `GOOGLE_SERVICES_JSON_BASE64` | hasil E3 |
  | `ANDROID_KEYSTORE_BASE64` | hasil E2 |
  | `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD` | password E1 |
  | `ANDROID_KEY_ALIAS` | `upload` |

- [ ] **F3. Isi Environment `production`**
  - Isinya sama dengan F2, tapi semua nilai Supabase diambil dari proyek **produksi**.
  - Tambahkan `CLOUDFLARE_API_TOKEN` dan `CLOUDFLARE_ACCOUNT_ID` (dibuat di H2).
  - Tambahkan `PLAY_SERVICE_ACCOUNT_JSON` (dibuat di G6).
- [ ] **F4. Isi Repository secrets** (tab **Secrets and variables → Actions → Repository secrets**)
  - Bagian ini untuk backup harian dan peringatan tugas gagal. Jalurnya tidak
    memakai Environment, jadi isi dengan nilai **produksi**.

  | Secret | Isi |
  |---|---|
  | `SUPABASE_URL` | Project URL produksi |
  | `SUPABASE_PUBLISHABLE_KEY` | publishable key produksi |
  | `SUPABASE_SERVICE_ROLE_KEY` | secret key produksi (B4) |
  | `SUPABASE_DB_URL` | session pooler URI produksi (B4) |
  | `BACKUP_ENCRYPTION_PASSPHRASE` | teks acak panjang. **Simpan baik-baik**: tanpa ini backup tidak bisa dibuka. |

- [ ] **F5. Merge [PR 13](https://github.com/bamsmart/jagakomplek/pull/13)**
  - Setelah merge, workflow **Deploy** otomatis berjalan ke **staging**:
    memasang migrasi 0001–0016, 4 Edge Functions, build PWA, dan AAB.
  - Cek di tab **Actions** bahwa semuanya hijau. Kalau ada yang merah,
    kirim tautan run-nya ke Claude.
- [ ] **F6. Pastikan pg_cron aktif di staging**
  - Di Supabase staging, buka **Integrations → Cron**.
  - Harus ada 8 jadwal berawalan `jk-`.

---

## Tahap G. Google Play Console (F0.10, ⏱ 45 menit + menunggu verifikasi)

- [ ] **G1. Daftar akun developer**
  1. Buka https://play.google.com/console/signup.
  2. Bayar USD 25 dan selesaikan verifikasi identitas (bisa makan waktu beberapa hari).
- [ ] **G2. Buat aplikasi**
  1. Klik **Create app**: nama "Jaga Komplek", bahasa Indonesia, App, Free.
  2. Centang semua pernyataan.
- [ ] **G3. Upload AAB pertama secara manual** (Play API tidak bisa membuat rilis pertama)
  1. Di GitHub **Actions → run Deploy terakhir → Artifacts**, unduh
     `jaga-komplek-aab-…` lalu ekstrak.
  2. Di Play Console, buka **Test and release → Testing → Internal testing → Create new release**.
  3. Upload file `.aab`. Saat ditawari, terima **Play App Signing**.
- [ ] **G4. Tambahkan sidik kunci Play ke Firebase**
  1. Buka **Test and release → Setup → App signing**.
  2. Salin **SHA-1** dan **SHA-256** dari *App signing key certificate*.
  3. Tambahkan ke Firebase (seperti E4).
  - Tanpa ini, login Google gagal di aplikasi yang dipasang dari Play.
- [ ] **G5. Isi halaman wajib Play**
  1. **Policy → App content**:
     - Privacy policy URL (lihat I1)
     - Ads: Tidak
     - App access: beri akun demo atau penjelasan
     - Target audience: 18+
     - Data safety: isi dari `docs/kebijakan-privasi-dan-hapus-akun.md`
  2. **Grow → Store listing**:
     - Ikon 512×512
     - Feature graphic 1024×500
     - Minimal 2 screenshot HP
     - Deskripsi singkat dan lengkap
- [ ] **G6. Buat akun robot untuk upload otomatis (F9.5)**
  1. Buka https://console.cloud.google.com, pilih proyek `jaga-komplek`.
  2. Buka **APIs & Services → Library**, aktifkan **Google Play Android Developer API**.
  3. Buka **IAM & Admin → Service Accounts → Create**, nama `play-upload`.
  4. Di service account itu, buka **Keys → Add key → JSON**. File JSON akan terunduh.
  5. Kembali ke Play Console, buka **Users and permissions → Invite new users**.
  6. Isi email service account. Di *App permissions* pilih Jaga Komplek, lalu
     centang **Release to testing tracks** (dan **Release to production** kalau
     mau rilis otomatis).
  7. Tempel isi JSON ke GitHub Environment `production` sebagai
     `PLAY_SERVICE_ACCOUNT_JSON`, lalu hapus file JSON-nya dari laptop.
- [ ] **G7. Siapkan 12+ penguji untuk uji tertutup**
  1. Kumpulkan minimal 12 akun Gmail warga atau pengurus.
  2. Buka **Testing → Closed testing → Create track → Testers**, buat daftar email.
  - Syarat Play: 12 penguji aktif selama **14 hari** sebelum boleh rilis produksi.

---

## Tahap H. PWA di Cloudflare Pages (F0.11, ⏱ 15 menit)

- [ ] **H1. Daftar Cloudflare**
  - Daftar di https://dash.cloudflare.com/sign-up dengan akun layanan.
  - Buka **Workers & Pages → Create → Pages → Direct Upload**, nama proyek
    `jaga-komplek-pwa` (harus persis).
  - Upload folder kosong apa saja untuk membuat proyeknya.
- [ ] **H2. Buat token API dan catat Account ID**
  1. Buka **My Profile → API Tokens → Create Token**.
  2. Pakai template **Edit Cloudflare Workers**, atau buat custom dengan izin
     *Account → Cloudflare Pages → Edit*.
  3. Salin token → masukkan sebagai `CLOUDFLARE_API_TOKEN` (F3).
  4. Salin **Account ID** dari sidebar dashboard → masukkan sebagai
     `CLOUDFLARE_ACCOUNT_ID` (F3).
- [ ] **H3. Izinkan domain PWA untuk login**
  - Di Firebase, buka **Authentication → Settings → Authorized domains → Add domain**.
  - Isi `jaga-komplek-pwa.pages.dev` (dan domain sendiri kalau nanti ada).

---

## Tahap I. Kebijakan privasi & arsip foto ke Drive (F9.7, F5.5, ⏱ 30 menit)

- [ ] **I1. Terbitkan kebijakan privasi**
  - Baca dan setujui draf `docs/kebijakan-privasi-dan-hapus-akun.md`.
  - Terbitkan di alamat publik, misalnya Google Sites gratis, atau minta Claude
    menambahkan halaman `/privasi` di PWA.
  - Pakai URL-nya untuk G5.
- [ ] **I2. Izinkan aplikasi memakai Google Drive** (untuk memindahkan foto > 30 hari)
  1. Buka Google Cloud Console proyek `jaga-komplek` → **APIs & Services → Library**,
     aktifkan **Google Drive API**.
  2. Buka **OAuth consent screen**: pilih External, nama "Jaga Komplek", lalu
     klik **Publish app**. Kalau masih mode Testing, token mati setiap 7 hari.
  3. Buka **Credentials → Create credentials → OAuth client ID → Web application**.
     Isi *Authorized redirect URI* dengan `https://developers.google.com/oauthplayground`.
     Salin Client ID dan Client secret.
  4. Buka https://developers.google.com/oauthplayground.
  5. Klik ikon gerigi, centang **Use your own OAuth credentials**, lalu tempel
     Client ID dan secret.
  6. Di kotak scope, ketik `https://www.googleapis.com/auth/drive.file`.
  7. Klik **Authorize APIs** dan login dengan akun layanan.
  8. Klik **Exchange authorization code for tokens**, lalu salin **Refresh token**.
  9. Di Supabase **produksi**, buka **Edge Functions → Secrets** dan isi:
     - `DRIVE_OAUTH_CLIENT_ID`
     - `DRIVE_OAUTH_CLIENT_SECRET`
     - `DRIVE_OAUTH_REFRESH_TOKEN`

---

## Tahap J. Rilis ke produksi & uji ujung-ke-ujung (F1.1, F2.3, ⏱ 1 jam)

- [ ] **J1. Jalankan deploy produksi**
  1. Buka GitHub **Actions → Deploy Jaga Komplek → Run workflow** dan pilih
     `production`.
  2. Setujui (karena Required reviewers).
  - Hasilnya: migrasi dan Edge Functions terpasang ke produksi, PWA tayang di
    Cloudflare, dan AAB terunggah ke Play internal testing.
- [ ] **J2. Cek pg_cron di produksi**
  - Ulangi F6 di proyek produksi.
- [ ] **J3. Uji sendiri di HP**
  - [ ] Login Google di APK (dari Play internal testing) dan di PWA.
  - [ ] **Buat komplek baru**, lalu jalankan 4 langkah *Mulai pakai*.
  - [ ] Pasang HP pos lewat QR. Satpam masuk shift (selfie + GPS + PIN).
  - [ ] Coba sidik jari di HP pribadi satpam.
  - [ ] Foto patroli dalam mode online, lalu mode pesawat (offline), lalu
        online lagi dan pastikan tersinkron.
  - [ ] Warga kirim bukti bayar. Pengurus verifikasi. Notifikasi masuk.
  - [ ] Tombol darurat → notifikasi muncul di HP satpam dan pengurus.
- [ ] **J4. Uji alarm tugas gagal (1.17)**
  1. Buka GitHub **Actions → Daily Backup & Keep-Alive → Run workflow**.
  2. Pastikan 3 job hijau dan **Summary** menampilkan laporan tugas.
  - Kalau ada issue `ops-alert` baru, baca isinya. Biasanya hanya karena
    tugas belum sempat jalan di hari pertama.

---

## Tahap K. Uji perangkat & backup (F10.3–F10.5, ⏱ 1 hari)

- [ ] **K1. HP Android murah (RAM 2–3 GB)**
  - Cek kecepatan buka aplikasi, kamera patroli, dan OCR bukti transfer.
- [ ] **K2. HP Android 15 atau 16**
  - Pastikan tidak ada tombol atau teks yang tertutup bilah navigasi
    (edge-to-edge).
- [ ] **K3. iPhone (iOS 16.4+)**
  1. Buka PWA di Safari → **Bagikan → Tambah ke Layar Utama**.
  2. Izinkan notifikasi, lalu uji notifikasi dan upload foto.
- [ ] **K4. Teks 14px untuk lansia**
  - Cek beranda warga, tagihan, dan layar satpam di HP layar kecil (360dp).
- [ ] **K5. Sinyal lemah**
  - Jalan keliling tiap gang. Pastikan antrean offline terkirim begitu sinyal kembali.
- [ ] **K6. Uji pulihkan backup ke staging (F10.5)**
  1. Unduh artifact `db-backup-encrypted` dari GitHub Actions.
  2. Buka dengan:
     `gpg --decrypt jaga_komplek_*.dump.gpg > db.dump`
     (isi passphrase F4).
  3. Pulihkan ke staging:
     `pg_restore --no-owner --clean -d "<session pooler URI staging>" db.dump`
  4. Pastikan data terlihat di staging.
  - Catat berapa lama prosesnya.

---

## Tahap L. Pilot 2 minggu (Tahap 8, ⏱ 2 minggu)

- [ ] **L1. Pendaftaran rumah pilot**
  - Pengurus membuat komplek. 5–10 rumah pilot mendaftar lewat QR undangan.
- [ ] **L2. Satpam pilot**
  - Satpam pertama dilatih: masuk shift, foto patroli, dan tombol darurat.
- [ ] **L3. Uji pakai (P2.2)**
  - Libatkan 3–5 warga (termasuk lansia) + 1 satpam.
  - Hitung jumlah ketukan untuk alur bayar iuran dan foto patroli.
  - Catat bagian yang membingungkan.
- [ ] **L4. Catatan masalah harian**
  - Simpan di satu grup WA atau dokumen.
  - Kirim ringkasannya ke Claude untuk diperbaiki.
- [ ] **L5. Perluas ke semua pengguna**
  - Minggu ke-2: perluas ke semua satpam dan warga.
- [ ] **L6. Evaluasi akhir pilot**
  - Bersama pengurus. Putuskan modul tambahan mana yang dinyalakan duluan
    (voting, lomba, pinjam barang).

---

## Tahap M. Rilis publik (Tahap 9)

- [ ] **M1. Uji tertutup**
  - Naikkan rilis ke **Closed testing**.
  - 12+ penguji harus aktif selama **14 hari** (G7).
- [ ] **M2. Rilis produksi**
  - Setelah syarat 14 hari terpenuhi, buka **Production → Create release**
    (atau *Promote release*).
- [ ] **M3. Cetak poster QR undangan warga (9.3)**
  - Tempel di pos satpam dan papan pengumuman.
- [ ] **M4. Hari pendaftaran warga**
  - Pelatihan singkat untuk satpam dan pengurus.
- [ ] **M5. Pantau bulan pertama**
  - Cek mingguan: issue `ops-alert` di GitHub, layar **Kesehatan sistem (P29)**,
    dan kuota Supabase (peringatan 80%).

---

### Ringkasan: apa yang boleh dikirim ke Claude/developer

| Boleh dikirim | Jangan dikirim (tempel langsung ke Secrets) |
|---|---|
| Project URL, publishable key, Firebase Project ID, VAPID key, tautan run GitHub Actions, screenshot error | Password DB, secret/service_role key, JSON service account, keystore & passwordnya, refresh token Drive, CRON_SECRET, passphrase backup |

# Panduan Secrets & Konfigurasi — Jaga Komplek

Dokumen ini menjadi **rujukan tunggal** untuk seluruh secret, token, kunci API, dan variabel konfigurasi di proyek `jaga_komplek`: **dapat nilainya dari mana** dan **ditaruh di mana**.

> **Aturan wajib:** Jangan pernah menulis atau meng-commit nilai rahasia ke dalam repositori Git (`.env`, `.env.reset`, file `.jks`, JSON service account, maupun token). Hanya nama variabelnya yang boleh ada di dokumentasi.

---

## Peta 6 Tempat Penyimpanan

| # | Tempat Penyimpanan | Dipakai Oleh | Cara Mengisi |
| --- | --- | --- | --- |
| 1 | **Supabase Edge Function Secrets** | Fungsi Deno di `supabase/functions/*` | `supabase secrets set ...` atau Dashboard → Edge Functions → Secrets |
| 2 | **Supabase Vault** | `pg_cron` + `pg_net` (`app.invoke_edge_function`) | SQL Editor (`SELECT vault.create_secret(...)`) |
| 3 | **GitHub Actions Secrets** | `deploy.yml`, `release.yml`, `backup-and-keepalive.yml` | GitHub → Settings → Secrets and variables → Actions → *Secrets* |
| 4 | **GitHub Actions Variables** | Pengaturan non-rahasia di `deploy.yml` & `release.yml` | GitHub → Settings → Secrets and variables → Actions → *Variables* |
| 5 | **File `.env` lokal** | `flutter run --dart-define-from-file=.env` | Salin dari `.env.example` (diabaikan `.gitignore`) |
| 6 | **File `.env.reset` lokal** | `tool/reset/reset_staging.sh` | Salin dari `.env.reset.example` (diabaikan `.gitignore`) |

---

## 1. Supabase Edge Function Secrets

Lokasi: **Supabase Dashboard → Edge Functions → Secrets** atau CLI `supabase secrets set ... --project-ref <project-ref>`.

### 1A. Otomatis dari Supabase (JANGAN diset manual)

| Nama Variabel | Sumber | Dipakai Oleh | Keterangan |
| --- | --- | --- | --- |
| `SUPABASE_URL` | Otomatis disuntikkan runtime Supabase | Semua Edge Functions | URL proyek `https://<project-ref>.supabase.co`. Supabase CLI menolak `secrets set` berawalan `SUPABASE_`. |
| `SUPABASE_SERVICE_ROLE_KEY` | Otomatis disuntikkan runtime Supabase | `firebase-set-claims`, `send-push`, `quota-check`, `archive-photos`, `cleanup-uploads` | Kunci admin server-side untuk bypass RLS dari dalam Edge Function. Jika perlu melihat nilainya untuk uji `curl` manual, ada di **Supabase Dashboard → Project Settings → API → `service_role` secret key**. |

### 1B. Wajib / Opsional diset manual

| Nama Secret | Wajib? | Dapat Nilainya Dari Mana | Dipakai Oleh |
| --- | --- | --- | --- |
| `FIREBASE_SERVICE_ACCOUNT` | **Wajib** | **Firebase Console → Project Settings → Service accounts → Generate new private key**. Tempel **seluruh isi JSON** (satu baris/utuh), lalu segera hapus file JSON dari laptop. | `_shared/firebase_admin.ts` (`firebase-set-claims`, `send-push`) |
| `CRON_SECRET` | **Wajib** | Buat string acak sendiri: `openssl rand -hex 32`. Nilainya **harus identik** dengan `cron_secret` di Supabase Vault. | `send-push`, `quota-check`, `archive-photos`, `cleanup-uploads` |
| `EMAIL_LOGIN_ALLOWED` | Opsional (untuk reviewer Play Store) | Tulis sendiri: email akun uji dari Firebase, dipisah koma. Kosong berarti semua akun email ditolak; login Google dan HP Pos tidak terpengaruh. Lihat `docs/panduan-akun-reviewer-play-store.md`. | `firebase-set-claims` |
| `DRIVE_OAUTH_CLIENT_ID` | Opsional (untuk arsip Drive) | **Google Cloud Console → APIs & Services → Credentials → OAuth 2.0 Client IDs (Web application)** → salin *Client ID*. | `archive-photos` |
| `DRIVE_OAUTH_CLIENT_SECRET` | Opsional (untuk arsip Drive) | Dari OAuth Client ID yang sama → salin *Client Secret*. | `archive-photos` |
| `DRIVE_OAUTH_REFRESH_TOKEN` | Opsional (untuk arsip Drive) | Dari **https://developers.google.com/oauthplayground** dengan scope `https://www.googleapis.com/auth/drive.file` memakai akun Gmail penyimpan arsip (lihat panduan langkah di bagian 7). | `archive-photos` |
| `CLEANUP_UPLOADS_DELETE` | Opsional | Isi `"true"` jika ingin `cleanup-uploads` benar-benar menghapus berkas yatim/mencurigakan di Storage. Jika kosong / selain `"true"`, fungsi hanya mencatat ke tabel `job_runs` (*dry-run*). | `cleanup-uploads` |

Contoh perintah pemasangan:

```bash
supabase secrets set \
  FIREBASE_SERVICE_ACCOUNT='<isi-json-service-account>' \
  CRON_SECRET='<hasil-openssl-rand-hex-32>' \
  DRIVE_OAUTH_CLIENT_ID='...' \
  DRIVE_OAUTH_CLIENT_SECRET='...' \
  DRIVE_OAUTH_REFRESH_TOKEN='...' \
  CLEANUP_UPLOADS_DELETE='false' \
  --project-ref <project-ref>
```

---

## 2. Supabase Vault (untuk `pg_cron` & `pg_net`)

Lokasi: **Supabase Dashboard → SQL Editor** (dibaca oleh fungsi SQL `app.invoke_edge_function` pada migrasi `0010`, `0097`, dan dicek pada `0122`).

| Nama di Vault | Wajib? | Dapat Nilainya Dari Mana | Fungsi |
| --- | --- | --- | --- |
| `project_url` | **Wajib** | **Supabase Dashboard → Project Settings → API → Project URL** (`https://<project-ref>.supabase.co`). | Alamat dasar untuk memanggil `/functions/v1/<nama>`. |
| `cron_secret` | **Wajib** | Nilai yang **sama persis** dengan `CRON_SECRET` di Edge Function Secrets. | Dikirim lewat header `x-cron-secret` oleh `pg_net`. |
| `edge_gateway_jwt` | **Wajib** (sejak AB-13, migrasi `0097`) | **Supabase Dashboard → Project Settings → API → `anon` / `publishable` key (JWT)**. *(Fallback: `service_role_key` jika `edge_gateway_jwt` belum dibuat, tetapi disarankan memakai anon JWT).* | Dikirim lewat header `Authorization: Bearer ...` agar lolos gateway `verify_jwt = true` pada `send-push`, `quota-check`, `archive-photos`, `cleanup-uploads`. |

Cara memasang di SQL Editor:

```sql
SELECT vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
SELECT vault.create_secret('<CRON_SECRET_YANG_SAMA>', 'cron_secret');
SELECT vault.create_secret('<SUPABASE_ANON_JWT>', 'edge_gateway_jwt');

-- Cek nama secret yang tersimpan (tanpa mencetak nilainya):
SELECT name, created_at FROM vault.decrypted_secrets ORDER BY name;

-- Pastikan 20 jadwal pg_cron terdaftar (migrasi 0122, 0133, 0141):
SELECT app.ensure_cron_schedules();
```

---

## 3. GitHub Actions Secrets

Lokasi: **GitHub → Settings → Secrets and variables → Actions → tab *Secrets***.

> **Tip Environment:** Proyek ini memakai satu project Supabase. Simpan secret bersama di **Repository secrets** agar terbaca oleh Environment `staging` (`deploy.yml`) maupun `production` (`release.yml`) sekaligus. Jika suatu nama juga diisi di level Environment, nilai Environment yang menang.

### 3A. Supabase (Deploy, Migrasi, Backup, & Keep-Alive)

| Nama Secret | Dapat Nilainya Dari Mana | Dipakai Workflow |
| --- | --- | --- |
| `SUPABASE_PROJECT_REF` | **Supabase Dashboard → Project Settings → General → Reference ID** (20 karakter). | `deploy.yml` |
| `SUPABASE_ACCESS_TOKEN` | **Supabase Account → Access Tokens → Generate new token** (`sbp_...`). | `deploy.yml` |
| `SUPABASE_DB_PASSWORD` | Password database Postgres yang dibuat saat awal membuat proyek Supabase (bisa direset di **Project Settings → Database**). | `deploy.yml` |
| `SUPABASE_DB_URL` | *(Opsional; bila kosong, backup mencari alamatnya sendiri dari tiga secret deploy.)* **Supabase Dashboard → Connect → Session pooler** (format `postgresql://postgres.<ref>:<password>@...`). | `backup-and-keepalive.yml` |
| `SUPABASE_URL` | **Supabase Dashboard → Project Settings → API → Project URL**. | `deploy.yml`, `release.yml`, `backup-and-keepalive.yml` |
| `SUPABASE_PUBLISHABLE_KEY` | **Supabase Dashboard → Project Settings → API → Publishable / `anon` public key**. | `deploy.yml`, `release.yml`, `backup-and-keepalive.yml` |
| `BACKUP_ENCRYPTION_PASSPHRASE` | **Wajib.** Kata sandi acak buatan sendiri, minimal 20 karakter; simpan juga di password manager. Hilang berarti backup tidak bisa dibuka. Lihat [panduan backup](panduan-backup-dan-pulihkan.md). | `backup-and-keepalive.yml`, `deploy.yml`, `restore-backup.yml` |
| `RESTORE_DB_URL` | *(Hanya saat memulihkan.)* Session pooler proyek Supabase **baru yang kosong**. | `restore-backup.yml` |

### 3B. Firebase Client, Web Push, & App Distribution

| Nama Secret | Dapat Nilainya Dari Mana | Dipakai Workflow |
| --- | --- | --- |
| `FIREBASE_PROJECT_ID` | **Firebase Console → Project Settings → General → Project ID**. | `deploy.yml`, `release.yml` |
| `FIREBASE_MESSAGING_SENDER_ID` | **Firebase Console → Project Settings → Cloud Messaging → Sender ID** (juga ada di tab *General*). | `deploy.yml`, `release.yml` |
| `FIREBASE_STORAGE_BUCKET` | **Firebase Console → Project Settings → General → Storage bucket** (`<project-id>.firebasestorage.app`). | `deploy.yml`, `release.yml` |
| `FIREBASE_AUTH_DOMAIN` | **Firebase Console → Project Settings → General → Your apps (Web)** → `authDomain` (`<project-id>.firebaseapp.com`). | `deploy.yml` (PWA) |
| `FIREBASE_MEASUREMENT_ID` | *(Opsional)* Dari konfigurasi Web App di Firebase (`G-...`). | `deploy.yml` (PWA) |
| `FIREBASE_WEB_API_KEY` | **Firebase Console → Project Settings → General → Your apps (Web)** → `apiKey`. | `deploy.yml` (PWA) |
| `FIREBASE_WEB_APP_ID` | **Firebase Console → Project Settings → General → Your apps (Web)** → `appId` (`1:...:web:...`). | `deploy.yml` (PWA) |
| `FIREBASE_WEB_VAPID_KEY` | **Firebase Console → Project Settings → Cloud Messaging → Web configuration → Web Push certificates → Key pair**. | `deploy.yml` (PWA — wajib agar Web Push aktif) |
| `FIREBASE_ANDROID_API_KEY` | **Firebase Console → Project Settings → General → Your apps (Android)** atau di file `google-services.json` (`current_key`). | `deploy.yml`, `release.yml` |
| `FIREBASE_ANDROID_APP_ID` | **Firebase Console → Project Settings → General → Your apps (Android)** (`1:...:android:...`). Dipakai juga sebagai App ID App Distribution. | `deploy.yml`, `release.yml` |
| `GOOGLE_WEB_CLIENT_ID` | **Firebase Console → Authentication → Sign-in method → Google → Web SDK configuration → Web client ID** (`...apps.googleusercontent.com`). Wajib agar login Google native Android bekerja. | `deploy.yml`, `release.yml` |
| `GOOGLE_SERVICES_JSON_BASE64` | *(Opsional)* Unduh `google-services.json` dari Firebase Android App lalu encode: `base64 -i google-services.json \| tr -d '\n'`. | `deploy.yml`, `release.yml` |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | **Google Cloud Console → IAM & Admin → Service Accounts** (akun dengan role *Firebase App Distribution Admin*) → buat key JSON, tempel isi lengkapnya. | `release.yml` (tag `-beta.N`) |

### 3C. Android Signing & Google Play

| Nama Secret | Dapat Nilainya Dari Mana | Dipakai Workflow |
| --- | --- | --- |
| `ANDROID_KEYSTORE_BASE64` | File `upload-keystore.jks` buatan `keytool` di-encode base64: `base64 -i upload-keystore.jks \| tr -d '\n'`. | `deploy.yml`, `release.yml` |
| `ANDROID_KEYSTORE_PASSWORD` | Password keystore yang dibuat saat menjalankan `keytool`. | `deploy.yml`, `release.yml` |
| `ANDROID_KEY_PASSWORD` | Password key alias (boleh kosong bila sama dengan `ANDROID_KEYSTORE_PASSWORD`). | `deploy.yml`, `release.yml` |
| `ANDROID_KEY_ALIAS` | Alias key di dalam keystore (mis. `upload` atau `jaga_komplek_key`). | `deploy.yml`, `release.yml` |
| `PLAY_SERVICE_ACCOUNT_JSON` | Service account Google Cloud yang diundang ke **Google Play Console → Users and permissions** dengan izin *Release apps to testing tracks* → tempel isi lengkap JSON key. | `release.yml` (tag final `vX.Y.Z`) |

### 3D. Cloudflare Workers (Hosting PWA) & Otomatis GitHub

| Nama Secret | Dapat Nilainya Dari Mana | Dipakai Workflow |
| --- | --- | --- |
| `CLOUDFLARE_API_TOKEN` | **Cloudflare Dashboard → My Profile → API Tokens → Create Token** (izin *Workers Scripts: Edit* / template *Edit Cloudflare Workers*). | `deploy.yml` |
| `CLOUDFLARE_ACCOUNT_ID` | **Cloudflare Dashboard → Workers & Pages → Overview → Account ID** (kolom kanan). | `deploy.yml` |
| `GITHUB_TOKEN` | **Otomatis dari GitHub Actions** — tidak perlu dibuat manual. | `ci.yml`, `deploy.yml` |

---

## 4. GitHub Actions Variables (Non-Rahasia)

Lokasi: **GitHub → Settings → Secrets and variables → Actions → tab *Variables***.

| Nama Variable | Default | Dapat Nilainya Dari Mana | Dipakai Workflow |
| --- | --- | --- | --- |
| `PUBLIC_WEB_URL` | *(kosong)* | URL PWA produksi (mis. `https://jaga-komplek.<subdomain>.workers.dev`), dipakai untuk menyusun link undangan `/gabung/...`. | `deploy.yml`, `release.yml` |
| `SUPABASE_CLI_VERSION` | `latest` | Versi Supabase CLI yang ingin dipatok (mis. `2.x.y`). | `deploy.yml` |
| `VERSION_CODE_OFFSET` | `10000` | Angka dasar untuk `versionCode = github.run_number + offset` agar tidak pernah mundur di Play Store. | `release.yml` |
| `FIREBASE_TESTER_GROUPS` | `internal-team` | Nama alias grup tester di **Firebase Console → App Distribution → Testers & Groups**. | `release.yml` |
| `PLAY_RELEASE_STATUS` | `completed` | Isi `draft` selama listing Play Console masih berstatus *Draft*, lalu ubah ke `completed` setelah siap. | `release.yml` |
| `ANDROID_APP_SIGNING_SHA256` | *(opsional)* | SHA-256 *App signing key certificate* dari **Google Play Console → Setup → App signing** (untuk `assetlinks.json` App Links). | `deploy.yml` |
| `ANDROID_INSTALL_URL` | *(opsional)* | Link instalasi Play Store / halaman unduh aplikasi Android untuk halaman web. | `deploy.yml` |

---

## 5. Pengembangan Lokal (`.env` → `--dart-define`)

Lokasi: salin [`.env.example`](../.env.example) menjadi `.env` di root proyek (otomatis diabaikan `.gitignore`), lalu jalankan:

```bash
flutter run --flavor prod --dart-define-from-file=.env
# atau Web/PWA:
flutter run -d chrome --dart-define-from-file=.env
```

Seluruh kunci yang dibaca aplikasi Flutter (`String.fromEnvironment` / `bool.fromEnvironment`):

| Kunci | Wajib (Mode Prod)? | Sumber |
| --- | --- | --- |
| `DEMO_MODE` | **Ya** (`false` untuk server sungguhan, default `true`) | Diisi manual (`false` di `.env`) |
| `SUPABASE_URL` | **Ya** | Supabase Dashboard → Project Settings → API → Project URL *(alias kompatibilitas: `PROJECT_URL`)* |
| `SUPABASE_PUBLISHABLE_KEY` | **Ya** | Supabase Dashboard → Project Settings → API → Publishable / `anon` key *(alias: `SUPABASE_KEY`, `SUPABASE_ANON_KEY`)* |
| `FIREBASE_PROJECT_ID` | **Ya** | Firebase Console → Project Settings → General |
| `FIREBASE_MESSAGING_SENDER_ID` | **Ya** | Firebase Console → Project Settings → Cloud Messaging |
| `FIREBASE_STORAGE_BUCKET` | **Ya** | Firebase Console → Project Settings → General |
| `FIREBASE_ANDROID_API_KEY` | **Ya** (Android) | Firebase Console → Android App / `google-services.json` |
| `FIREBASE_ANDROID_APP_ID` | **Ya** (Android) | Firebase Console → Android App |
| `GOOGLE_WEB_CLIENT_ID` | **Ya** (Android) | Firebase Console → Authentication → Google → Web SDK configuration → Web client ID |
| `FIREBASE_AUTH_DOMAIN` | **Ya** (Web/PWA) | Firebase Console → Web App config |
| `FIREBASE_WEB_API_KEY` | **Ya** (Web/PWA) | Firebase Console → Web App config |
| `FIREBASE_WEB_APP_ID` | **Ya** (Web/PWA) | Firebase Console → Web App config |
| `FIREBASE_WEB_VAPID_KEY` | Opsional (Web Push) | Firebase Console → Cloud Messaging → Web Push certificates |
| `FIREBASE_MEASUREMENT_ID` | Opsional | Firebase Console → Web App config |
| `PUBLIC_WEB_URL` | Opsional | URL publik PWA untuk link undangan |
| `APP_VERSION` | Opsional | Override label versi di footer aplikasi (otomatis diisi di `release.yml`) |

> **Catatan keamanan klien:** Semua nilai di `.env` akan masuk ke dalam bundle APK/PWA saat build, jadi **hanya boleh berisi kunci publik/client**. Jangan pernah menaruh `SUPABASE_SERVICE_ROLE_KEY`, `CRON_SECRET`, atau JSON service account di `.env`.

---

## 6. Reset Data Staging Lokal (`.env.reset`)

Lokasi: salin [`.env.reset.example`](../.env.reset.example) menjadi `.env.reset` di root proyek (diabaikan `.gitignore`), hanya dipakai oleh `tool/reset/reset_staging.sh` (lihat [panduan-reset-staging.md](panduan-reset-staging.md)).

| Kunci | Dapat Nilainya Dari Mana |
| --- | --- |
| `STAGING_PROJECT_REF` | Reference ID proyek **staging** (20 karakter) |
| `PROD_PROJECT_REF` | Reference ID proyek **produksi** (pengaman agar script menolak jalan ke produksi) |
| `SUPABASE_DB_URL` | Connection string **Session pooler** proyek staging |
| `SUPABASE_URL` | `https://<STAGING_PROJECT_REF>.supabase.co` |
| `SUPABASE_SECRET_KEY` | Secret key (berawalan `sb_` + `secret_...`) atau `service_role` key proyek **staging** (JANGAN pakai kunci produksi) |

---

## 7. Langkah Cepat untuk Secret Khusus

### A. Mendapatkan `DRIVE_OAUTH_CLIENT_ID`, `DRIVE_OAUTH_CLIENT_SECRET`, & `DRIVE_OAUTH_REFRESH_TOKEN`
1. Buka **Google Cloud Console → APIs & Services → Library**, aktifkan **Google Drive API**.
2. Buka **APIs & Services → OAuth consent screen**: pilih **External**, tambahkan akun Gmail arsip di **Test users**, lalu ubah status ke **In production** (*Publish App*) agar refresh token tidak kedaluwarsa tiap 7 hari.
3. Buka **Credentials → Create Credentials → OAuth client ID** (tipe **Web application**), tambahkan Authorized redirect URI: `https://developers.google.com/oauthplayground`. Salin **Client ID** dan **Client Secret**.
4. Buka https://developers.google.com/oauthplayground → ikon **gerigi (Settings)** → centang **Use your own OAuth credentials** → masukkan Client ID & Client Secret.
5. Pilih scope `https://www.googleapis.com/auth/drive.file` → **Authorize APIs** (login dengan akun Gmail arsip) → **Exchange authorization code for tokens** → salin **Refresh token**.
6. Pasang ketiganya dengan `supabase secrets set` (lihat bagian 1B).

### B. Membuat `ANDROID_KEYSTORE_BASE64`
```bash
# Encode file keystore ke satu baris base64 (macOS)
base64 -i upload-keystore.jks | tr -d '\n' | pbcopy
```
Lalu tempel ke GitHub Secret `ANDROID_KEYSTORE_BASE64`. Simpan file `.jks` asli dan password-nya di minimal 2 password manager terpisah (bukan di repo Git).

---

## 8. Checklist Verifikasi Setelah Mengisi Secrets

1. **Supabase Vault:** jalankan `SELECT name FROM vault.decrypted_secrets;` → pastikan ada `project_url`, `cron_secret`, dan `edge_gateway_jwt`.
2. **Supabase Edge Functions:** jalankan `supabase secrets list --project-ref <ref>` → pastikan ada `FIREBASE_SERVICE_ACCOUNT` dan `CRON_SECRET` (plus `DRIVE_OAUTH_*` jika arsip Drive aktif).
3. **Uji `send-push`:** kirim satu pengumuman uji dari aplikasi dan cek log Edge Function `send-push` berstatus **200** (jika **401**, periksa `edge_gateway_jwt` di Vault dan kesamaan `cron_secret` ↔ `CRON_SECRET`).
4. **GitHub Release:** saat push tag rilis, langkah *"Cek secrets rilis"* di `release.yml` otomatis melaporkan secret mana yang belum diisi tanpa mencetak nilainya.

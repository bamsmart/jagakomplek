# Panduan Tahap 0: Server Bersama (sekali saja)

Panduan ini untuk **Bams sebagai pengelola layanan**, dan hanya dikerjakan
**sekali untuk semua komplek**. Total sekitar 45–60 menit. Semua layanan di bawah
memakai **paket gratis** (Rp0, tanpa kartu kredit).

> **Pengurus komplek tidak perlu menyiapkan apa pun.** Mereka cukup memasang
> aplikasi lalu menjalankan 4 langkah *Mulai pakai* di HP: buat komplek, ajak
> pengurus, siapkan HP pos dan satpam, undang warga (lihat README, bagian
> "Mulai pakai: 4 langkah dari HP"). Tidak ada lagi proyek Supabase per komplek.

> **Yang aman dibagikan ke developer** (dirancang untuk disimpan di aplikasi):
> 1. Supabase **Project URL** (`https://<ref>.supabase.co`)
> 2. Supabase **Publishable key** (`sb_publishable_...`)
> 3. Firebase **Project ID** & **VAPID public key** (Web Push)
>
> **Jangan pernah kirim lewat chat/email**: password akun, *database password*,
> *secret key* / *service_role key*, atau file `.json` berisi `"private_key"`.
> Untuk akses developer, undang lewat fitur *Invite* / *Add member*, dan tempel
> kunci rahasia langsung ke **Supabase Edge Function Secrets** atau **GitHub Secrets**.

---

## Langkah 1. Akun Google khusus layanan (10 menit)

1. Buka https://accounts.google.com/signup dan buat akun baru khusus layanan,
   misalnya `layanan.jagakomplek@gmail.com`. Akun ini menjadi pemilik server
   bersama untuk semua komplek, bukan milik satu komplek.
2. Aktifkan verifikasi 2 langkah: https://myaccount.google.com/security
3. Catat siapa yang memegang akun ini di dokumen "kepemilikan akun" (minimal
   dua orang), lalu simpan kode cadangannya di tempat aman.

---

## Langkah 2. Supabase: database, Storage, & Edge Functions (15 menit)

1. Buka https://supabase.com, klik **Start your project**, lalu masuk dengan
   akun Google layanan.
2. Klik **New project**:
   - Organization: `Jaga Komplek`
   - Name: `jaga-komplek` (dan siapkan proyek gratis kedua `jaga-komplek-staging`
     untuk uji migrasi sebelum produksi).
   - Database password: klik **Generate**, lalu simpan di pengelola password.
   - Region: **Southeast Asia (Singapore)**
   - Plan: **Free**
3. Tunggu 1–2 menit sampai proyek siap.
4. Buka **Project Settings → API Keys**, lalu salin:
   - **Project URL**, contoh `https://abcd1234.supabase.co`
   - **Publishable key** (`sb_publishable_...`)
5. Undang developer: **Organization → Team → Invite**, pilih peran **Developer**.
6. Pasang semua migrasi `supabase/migrations/0001` sampai `0010`:
   - `0001`–`0003`: skema inti multi-komplek, RLS, audit log tak bisa diubah, RPC inti.
   - `0004`: placeholder (data contoh pilot sudah dipisah ke `supabase/seed.sql` agar
     tidak ikut masuk ke produksi).
   - `0005`: onboarding swalayan 4 langkah & multi-komplek per akun.
   - `0006`: identitas Firebase Auth (`auth_uid TEXT`, `app.current_sub()`).
   - `0007`–`0008`: token push, outbox notifikasi, pemasangan HP pos via QR,
     RPC idempoten, RLS penuh semua tabel & Storage bucket privat.
   - `0009`–`0010`: trigger outbox notifikasi, jadwal `pg_cron` + `pg_net`
     untuk Edge Functions (`send-push`, `archive-photos`, `quota-check`),
     penghapusan akun UU PDP, dan log error ringan.

---

## Langkah 3. Firebase: Login Google, Anonymous HP Pos, & FCM (15 menit)

> Arsitektur final memakai **Firebase Auth (Spark gratis)** sebagai identitas
> utama + **FCM** untuk notifikasi, dihubungkan ke Supabase lewat **Third-party Auth**.
> OAuth Google tidak perlu dipasang lagi di Supabase Auth.

1. Buka https://console.firebase.google.com, klik **Add project** (`jaga-komplek`).
2. Matikan **Google Analytics** (tidak dibutuhkan).
3. Buka **Build → Authentication → Get started → Sign-in method**, lalu aktifkan:
   - **Google** (untuk warga dan pengurus).
   - **Anonymous** (untuk HP pos satpam yang dipasangkan lewat kode QR).
   - Jangan aktifkan Phone/SMS (berbayar & sesuai prinsip tanpa SMS OTP).
4. Buka **Authentication → Settings → Authorized domains**: tambahkan domain
   PWA Cloudflare Pages (mis. `jaga-komplek.pages.dev`).
5. Undang developer: **Project settings → Users and permissions → Add member**,
   peran **Editor**, agar developer bisa menjalankan `flutterfire configure` dan
   mendaftarkan SHA-1/SHA-256 Android.

---

## Langkah 4. Hubungkan Firebase ke Supabase (Third-party Auth & Secrets) (10 menit)

1. Di dashboard **Supabase**: buka **Authentication → Third-party Auth → Add integration → Firebase**,
   lalu masukkan **Firebase Project ID** dan simpan.
2. Di dashboard **Firebase**: buka **Project settings → Service accounts → Generate new private key**.
   Unduh file JSON sementara.
3. Di dashboard **Supabase**: buka **Edge Functions → Secrets** (atau via CLI),
   buat secret bernama **`FIREBASE_SERVICE_ACCOUNT`** dan tempel **seluruh isi JSON**
   tersebut.
4. Segera **hapus** file JSON service account dari laptop Anda.
   Secret ini dipakai oleh Edge Function `firebase-set-claims` (memasang klaim
   `{"role":"authenticated"}` tanpa butuh paket Blaze) dan `send-push` (FCM HTTP v1).
5. Di dashboard **Firebase**: buka **Project settings → Cloud Messaging → Web configuration → Web Push certificates → Generate key pair**.
   Salin **VAPID public key** (kunci publik ini aman dikirim ke developer untuk PWA).
6. Buat **`CRON_SECRET`** acak (`openssl rand -hex 32`), simpan di **Supabase Edge Function Secrets** (`CRON_SECRET`), dan simpan juga di **Supabase Vault** (SQL Editor) agar `pg_cron` + `pg_net` bisa memicu Edge Functions:
   ```sql
   SELECT vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
   SELECT vault.create_secret('<CRON_SECRET_YANG_SAMA>', 'cron_secret');
   ```

---

## Langkah 5. Google Drive OAuth (Arsip Foto > 30 Hari), Play Console, & Cloudflare Pages

1. **Google Drive OAuth untuk `archive-photos` (F5.5)**:
   > Wajib memakai OAuth refresh token akun Gmail komplek/layanan, **bukan** service account (service account tidak memiliki kuota My Drive).
   - Buka **Google Cloud Console → APIs & Services → Library**, aktifkan **Google Drive API**.
   - Buka **OAuth consent screen**: pilih **External**, tambahkan akun Gmail layanan sebagai **Test user** (atau publikasikan agar refresh token tidak kedaluwarsa tiap 7 hari).
   - Buka **Credentials → Create Credentials → OAuth client ID** (tipe **Web application**), tambahkan Authorized redirect URI: `https://developers.google.com/oauthplayground`.
   - Salin **Client ID** dan **Client Secret**.
   - Buka https://developers.google.com/oauthplayground → klik ikon gerigi (kanan atas) → centang **Use your own OAuth credentials** → masukkan Client ID & Client Secret.
   - Di panel kiri pilih scope `https://www.googleapis.com/auth/drive.file` → klik **Authorize APIs** → login dengan akun Gmail layanan → klik **Exchange authorization code for tokens** → salin **Refresh token**.
   - Pasang ketiga nilai ke Supabase Secrets:
     ```bash
     supabase secrets set \
       DRIVE_OAUTH_CLIENT_ID="..." \
       DRIVE_OAUTH_CLIENT_SECRET="..." \
       DRIVE_OAUTH_REFRESH_TOKEN="..." \
       --project-ref <project-ref>
     ```
2. **Keystore upload Android**: buat bersama developer (`keytool`), simpan file
   `.jks` dan passwordnya di 2 pengelola password aman, lalu tempel base64 ke
   GitHub Secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_PASSWORD`).
3. **Play Console**: buat listing aplikasi dengan `applicationId` final
   (tidak bisa diganti setelah terbit), aktifkan Play App Signing, dan siapkan
   minimal 12 akun Google penguji untuk uji tertutup 14 hari.
4. **Cloudflare Pages**: buat proyek `jaga-komplek-pwa` dan simpan API token
   terbatas (Pages Edit) di GitHub Secrets.

---

## Setelah selesai

Kunci dimasukkan saat build (`--dart-define=SUPABASE_URL=...` dan
`--dart-define=SUPABASE_PUBLISHABLE_KEY=...`), tidak ditulis di kode sumber.
Batas paket gratis (500 MB DB, 1 GB Storage, 50K MAU) dipantau otomatis oleh
Edge Function `quota-check` dan tampil di layar **Kesehatan sistem (P29)**.

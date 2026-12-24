# Panduan Rilis Otomatis Android (Firebase App Distribution & Google Play)

Workflow: `.github/workflows/release.yml`. Rilis dipicu oleh **tag Git**, bukan
oleh push biasa.

| Tag | Hasil build | Tujuan |
|---|---|---|
| `v1.2.0-beta.1`, `v1.2.0-beta.2`, … | APK rilis (prod) | Firebase App Distribution, grup `internal-team` |
| `v1.2.0` | AAB rilis (prod) | Google Play, jalur **Internal testing** |

- **versionName** = tag tanpa `v` (mis. `1.2.0-beta.2` atau `1.2.0`).
- **versionCode** = nomor run workflow + `VERSION_CODE_OFFSET` (bawaan 10000).
  Selalu naik, jadi Play tidak pernah menolak karena kode versi dobel.
- Sebelum build, `flutter test` dijalankan. Bila tes gagal, tidak ada yang diunggah.
- File APK/AAB juga disimpan sebagai artifact di halaman run GitHub Actions (30 hari).
- Promosi dari Internal testing ke Closed/Production tetap kamu lakukan sendiri
  di Play Console.

> Unggah ke Play dari `deploy.yml` sudah dihapus. Sekarang satu-satunya jalan ke
> Play adalah tag rilis, supaya versionCode hanya punya satu sumber.

---

## Cara merilis

```bash
git checkout main && git pull

# Versi beta untuk pengurus/satpam (Firebase)
git tag v1.2.0-beta.1
git push origin v1.2.0-beta.1

# Versi final ke Play internal testing
git tag v1.2.0
git push origin v1.2.0
```

Pantau di tab **Actions → Rilis Android (tag)**. Tag dengan pola lain (mis.
`v1.2`, `1.2.0`, `v1.2.0-rc1`) akan langsung gagal dengan pesan jelas.

Tag yang salah bisa dihapus: `git push origin :refs/tags/v1.2.0` lalu
`git tag -d v1.2.0`. Build yang sudah terunggah ke Play tidak ikut terhapus.

---

## Setup sekali saja

Semua secret di bawah bisa disimpan di **Repository secrets** (Settings →
Secrets and variables → Actions), yang terbaca oleh semua Environment, atau di
**Environments → `production` → Environment secrets**. Proyek ini hanya punya
satu Supabase (production); `staging` dan `production` di GitHub hanya nama
tempat menyimpan secret. Kalau Environment `production` diberi *Required
reviewers*, setiap rilis menunggu persetujuanmu dulu. Itu opsional tapi
disarankan.

### Daftar secret

| Secret | Untuk | Keterangan |
|---|---|---|
| `ANDROID_KEYSTORE_BASE64` | keduanya | Keystore upload, di-encode base64 (langkah 1) |
| `ANDROID_KEYSTORE_PASSWORD` | keduanya | Password keystore |
| `ANDROID_KEY_PASSWORD` | keduanya | Password key. Boleh dikosongkan bila sama dengan password keystore |
| `ANDROID_KEY_ALIAS` | keduanya | Alias key, mis. `upload` |
| `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` | keduanya | Sudah dipakai `deploy.yml` |
| `FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_STORAGE_BUCKET`, `FIREBASE_ANDROID_API_KEY` | keduanya | Sudah dipakai `deploy.yml` |
| `FIREBASE_ANDROID_APP_ID` | keduanya | Format `1:xxxx:android:xxxx` (langkah 3). Dipakai juga sebagai App ID untuk App Distribution |
| `GOOGLE_WEB_CLIENT_ID`, `GOOGLE_SERVICES_JSON_BASE64` | keduanya | Opsional, sama dengan `deploy.yml` |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | beta → Firebase | Isi lengkap file JSON service account (langkah 2) |
| `PLAY_SERVICE_ACCOUNT_JSON` | final → Play | Isi lengkap file JSON service account (langkah 2). Boleh JSON yang sama |

Workflow memeriksa secret ini di awal dan menyebut mana yang belum diisi.

### Variabel (opsional)

Di **Settings → Secrets and variables → Actions → Variables**:

| Variabel | Bawaan | Fungsi |
|---|---|---|
| `VERSION_CODE_OFFSET` | `10000` | Ditambahkan ke nomor run. Naikkan bila Play pernah menerima versionCode lebih tinggi. Jangan pernah diturunkan |
| `FIREBASE_TESTER_GROUPS` | `internal-team` | Alias grup tester Firebase, pisahkan dengan koma |
| `PLAY_RELEASE_STATUS` | `completed` | Isi `draft` selama aplikasi masih berstatus draft di Play (lihat langkah 4) |
| `PUBLIC_WEB_URL` | – | Sudah dipakai `deploy.yml` |

---

### Langkah 1: Keystore upload

Kalau keystore upload sudah ada (dipakai di `deploy.yml`), lewati pembuatannya
dan pastikan secret-nya sudah terisi.

Membuat keystore baru (di Mac):

```bash
keytool -genkey -v -keystore ~/upload-keystore.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Encode ke base64 dan salin ke clipboard:

```bash
base64 -i ~/upload-keystore.jks | pbcopy
```

Tempel hasilnya ke secret `ANDROID_KEYSTORE_BASE64`. Isi juga
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD`, dan `ANDROID_KEY_ALIAS`
(`upload`).

> **Simpan file `.jks` dan password-nya di tempat aman (mis. password manager)
> di luar laptop.** Dengan Play App Signing, Google memegang kunci penanda
> tangan aplikasi, dan keystore ini hanya kunci *upload*. Kalau hilang masih
> bisa di-reset lewat dukungan Play, tapi prosesnya lama.

APK beta untuk Firebase App Distribution ditandatangani dengan keystore upload
ini, bukan oleh Play. Supaya login Google jalan di APK beta, ambil sidik jarinya:

```bash
keytool -list -v -keystore ~/upload-keystore.jks -alias upload
```

lalu tambahkan **SHA-1** dan **SHA-256** yang tampil ke Firebase Project
settings → aplikasi Android → *Add fingerprint*. Tanpa ini, login Google di APK
beta gagal walau build dan unggahnya berhasil.

### Langkah 2: Service account Google Cloud

Satu service account cukup untuk Firebase dan Play.

1. Buka [Google Cloud Console](https://console.cloud.google.com/) dan pilih
   project **jagakomplek** (project Google Cloud yang sama dengan Firebase).
2. **APIs & Services → Library**, aktifkan:
   - **Google Play Android Developer API**
   - **Firebase App Distribution API**
3. **IAM & Admin → Service Accounts → Create service account**.
   Nama: `github-release`.
4. Di langkah *Grant access*, beri role **Firebase App Distribution Admin**.
5. Buka service account itu → tab **Keys → Add key → Create new key → JSON**.
   File JSON akan terunduh.
6. Salin **seluruh isi** file JSON ke secret `FIREBASE_SERVICE_ACCOUNT_JSON`
   dan `PLAY_SERVICE_ACCOUNT_JSON`. Setelah itu hapus file JSON dari laptop.
7. Buka [Play Console](https://play.google.com/console) → **Users and
   permissions → Invite new users**:
   - Email: alamat service account (`github-release@jagakomplek.iam.gserviceaccount.com`
     atau yang tertera di Cloud Console).
   - Tab **App permissions → Add app → Jaga Komplek**, centang:
     - *View app information (read-only)*
     - *Release apps to testing tracks*
     - *Manage testing tracks and edit tester lists*
   - Klik **Invite user**. Service account tidak perlu menerima email undangan.

   Izin baru di Play Console kadang butuh sampai 24 jam sebelum aktif. Kalau
   upload pertama gagal dengan error izin (`403` / *caller does not have
   permission*), coba lagi besok.

### Langkah 3: Firebase App ID dan grup tester

1. Buka [Firebase Console](https://console.firebase.google.com/) → project
   **jagakomplek** → ikon gerigi → **Project settings → General**.
2. Di bagian **Your apps**, pilih aplikasi Android `com.yubana.jagakomplek`.
   Salin **App ID** (format `1:123456789:android:abcdef...`) ke secret
   `FIREBASE_ANDROID_APP_ID` (kalau belum terisi).
3. Buka menu **Release & Monitor → App Distribution**, klik **Get started**
   bila baru pertama kali.
4. Tab **Testers & Groups → Add group**, beri nama `internal-team`. Pastikan
   *alias* grupnya `internal-team` (alias inilah yang dipakai workflow).
   Tambahkan email pengurus/satpam yang mau ikut tes.
5. Tester akan menerima email undangan. Di HP mereka perlu memasang aplikasi
   **Firebase App Tester** (atau membuka link dari email) dan mengizinkan
   pemasangan dari sumber tidak dikenal.

### Langkah 4: Upload AAB pertama ke Play secara manual

API Google Play baru bisa dipakai setelah aplikasi punya rilis pertama yang
diunggah lewat Play Console.

1. Di Play Console, **Create app** (bila belum): nama *Jaga Komplek*, bahasa
   default Indonesia, tipe App, gratis. Package name akan terkunci ke
   `com.yubana.jagakomplek` saat AAB pertama diunggah.
2. Isi secret dari langkah 1–3, termasuk `PLAY_SERVICE_ACCOUNT_JSON` (tanpa itu
   workflow berhenti sebelum build dan AAB tidak terbentuk), lalu dorong tag
   versi pertama:
   ```bash
   git tag v1.0.0 && git push origin v1.0.0
   ```
   Langkah *Unggah ke Google Play* kemungkinan gagal karena aplikasi belum
   punya rilis. Itu wajar: AAB sudah tersimpan lebih dulu sebagai artifact.
3. Buka run tersebut di tab **Actions**, unduh artifact
   `jaga-komplek-v1.0.0`, ekstrak `app-prod-release.aab`.
4. Play Console → **Test and release → Testing → Internal testing → Create new
   release**. Saat diminta, pilih **Use Google-generated key** (Play App
   Signing). Unggah AAB tadi, isi catatan rilis, **Save → Review release →
   Start rollout to Internal testing**.
5. Di tab **Testers** pada Internal testing, buat daftar email tester dan
   bagikan link *opt-in* ke mereka.
6. Mulai rilis berikutnya (`v1.0.1`, `v1.1.0`, …) workflow akan mengunggah
   sendiri.
   Jangan jalankan ulang run pertama yang gagal: versionCode-nya sama dengan AAB
   yang sudah diunggah manual, jadi Play akan menolaknya.

**Error "Only releases with status draft may be created on draft app"**:
selama aplikasi belum lolos pengisian *App content* / belum pernah dipublikasikan,
Play hanya menerima rilis berstatus draft. Isi variabel
`PLAY_RELEASE_STATUS=draft`, rilis akan muncul sebagai draft di Internal testing
dan kamu klik *Start rollout* sendiri. Hapus variabel itu begitu aplikasi sudah
aktif.

### Langkah 5 (opsional): App Links setelah Play App Signing aktif

Karena Play menandatangani ulang aplikasi, salin **SHA-256 certificate
fingerprint** dari Play Console → **Setup → App signing → App signing key
certificate** ke variabel `ANDROID_APP_SIGNING_SHA256` (sudah dipakai
`deploy.yml` untuk `assetlinks.json`). Tambahkan juga **SHA-1** dan
**SHA-256** dari halaman yang sama di
Firebase Project settings → aplikasi Android → *Add fingerprint*, supaya login
Google tetap jalan di versi dari Play.

---

## Masalah umum

| Gejala | Penyebab & solusi |
|---|---|
| `Tag 'x' tidak dikenali` | Pakai `vX.Y.Z` atau `vX.Y.Z-beta.N` persis |
| `Secret belum diisi ...` | Isi secret yang disebut di Environment `production` |
| `Keystore was tampered with, or password was incorrect` | Password atau alias salah, atau base64 terpotong saat disalin |
| Firebase: `failed to authenticate` / `permission denied` | Role *Firebase App Distribution Admin* belum diberikan, atau API belum aktif |
| Firebase: grup tidak ditemukan | Alias grup di App Distribution bukan `internal-team` |
| Play: `Package not found` | AAB pertama belum diunggah manual (langkah 4) |
| Play: `The caller does not have permission` | Service account belum diundang di Play Console, atau izin belum aktif (tunggu hingga 24 jam) |
| Play: `Version code N has already been used` | Naikkan `VERSION_CODE_OFFSET` di atas versionCode tertinggi yang pernah diunggah |

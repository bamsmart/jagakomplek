# Panduan memasang versi web (PWA) Jaga Komplek di Cloudflare

Versi ini memakai **Cloudflare Workers** (alamat `*.workers.dev`), karena
dashboard Cloudflare sekarang membuat Worker, bukan Pages.

Hasil akhirnya (ganti `bamsmart-id` kalau subdomain akunmu berbeda):
- **Staging (uji coba):** https://jaga-komplek-pwa-staging.bamsmart-id.workers.dev,
  otomatis diperbarui setiap ada merge ke `main`.
- **Produksi:** https://jaga-komplek-pwa.bamsmart-id.workers.dev, hanya
  diperbarui kalau kamu menjalankan deploy `production` secara manual.

Halaman kosong yang kamu lihat sekarang itu normal: Worker-nya sudah ada, tapi
belum pernah ada file aplikasi yang dikirim ke sana.

**Syarat sebelum mulai:**
- [PR 15](https://github.com/bamsmart/jagakomplek/pull/15) sudah di-merge.
- Firebase sudah punya **aplikasi Web**. Kalau belum: Firebase → **Project
  settings → Your apps → Add app → Web (`</>`)**, nama `jaga-komplek-pwa`,
  lalu salin nilai `firebaseConfig`.

---

## Langkah 1. Putus sambungan Git di Worker (⏱ 2 menit)

Cloudflare mencoba mem-build aplikasi sendiri tiap ada commit, dan selalu gagal
karena servernya tidak punya Flutter. Build kita dikerjakan GitHub Actions.

1. Cloudflare → **Workers & Pages** → klik `jaga-komplek-pwa`.
2. Tab **Settings** → bagian **Build** (atau **Git repository**) →
   **Disconnect**.

## Langkah 2. Buat token API dan catat Account ID (⏱ 5 menit)

1. Klik ikon profil (kanan atas) → **My Profile → API Tokens → Create Token**.
2. Pilih template **Edit Cloudflare Workers** → **Use template**.
   - Account Resources: **Include → akun kamu**
   - Zone Resources: **All zones** (boleh dibiarkan)
3. **Continue to summary → Create Token**. Salin tokennya (hanya muncul sekali).
   **Rahasia**, langsung tempel ke GitHub di langkah 3.
4. **Account ID:** buka **Workers & Pages**, di sisi kanan ada **Account ID**.
   Klik ikon salin.

## Langkah 3. Isi GitHub Secrets (⏱ 10 menit)

Buka https://github.com/bamsmart/jagakomplek → **Settings → Environments**.
Kalau Environment `staging` dan `production` belum ada, buat dulu
(**New environment**).

Di **kedua** Environment, tambahkan (**Add environment secret**):

| Secret | Isi |
|---|---|
| `CLOUDFLARE_API_TOKEN` | token dari langkah 2.3 |
| `CLOUDFLARE_ACCOUNT_ID` | Account ID dari langkah 2.4 |
| `SUPABASE_URL` | Project URL Supabase |
| `SUPABASE_PUBLISHABLE_KEY` | Publishable key Supabase |
| `FIREBASE_PROJECT_ID` | `projectId` dari `firebaseConfig` |
| `FIREBASE_AUTH_DOMAIN` | `authDomain` |
| `FIREBASE_STORAGE_BUCKET` | `storageBucket` |
| `FIREBASE_MESSAGING_SENDER_ID` | `messagingSenderId` |
| `FIREBASE_WEB_API_KEY` | `apiKey` |
| `FIREBASE_WEB_APP_ID` | `appId` |
| `FIREBASE_MEASUREMENT_ID` | `measurementId` (boleh dilewati) |
| `FIREBASE_WEB_VAPID_KEY` | Firebase → Project settings → **Cloud Messaging → Web Push certificates → Generate key pair** |
| `GOOGLE_WEB_CLIENT_ID` | sama dengan nilai di `.env` (untuk build Android) |

Untuk uji coba, `staging` dan `production` boleh memakai Supabase yang sama
(proyek **ipl**).

## Langkah 4. Izinkan domain web untuk login Google (⏱ 2 menit)

Firebase → **Authentication → Settings → Authorized domains → Add domain**,
tambahkan satu per satu:
- `jaga-komplek-pwa-staging.bamsmart-id.workers.dev`
- `jaga-komplek-pwa.bamsmart-id.workers.dev`

Tanpa ini, login Google di web error `auth/unauthorized-domain`.

## Langkah 5. Jalankan deploy (⏱ 5–10 menit)

1. GitHub → **Actions → Deploy Jaga Komplek (Staging & Production) → Run
   workflow** → pilih `staging` → **Run workflow**.
2. Tunggu job **Build & Deploy Web PWA (Cloudflare Workers)** hijau.
   - Kalau muncul step **Cloudflare publish skipped**, berarti
     `CLOUDFLARE_API_TOKEN` atau `CLOUDFLARE_ACCOUNT_ID` belum diisi di
     Environment `staging`.
3. Untuk produksi, ulangi dengan pilihan `production`.

Setelah itu, setiap merge ke `main` otomatis memperbarui staging.

## Langkah 6. Cek hasilnya (⏱ 5 menit)

1. Buka alamat staging di Chrome HP.
2. Klik **Masuk dengan Google**, pilih akun.
3. Data yang dibuat di aplikasi Android (Supabase yang sama) harus terlihat.
4. Pasang sebagai aplikasi: Chrome → menu ⋮ → **Tambahkan ke layar utama**.
   Di iPhone: Safari → **Bagikan → Tambah ke Layar Utama**.

Worker `jaga-komplek-pwa` (yang sekarang kosong) terisi saat deploy
`production` pertama. Worker staging dibuat otomatis saat deploy staging
pertama.

---

## Jalan pintas: kirim langsung dari Mac (tanpa GitHub)

Syarat: nilai `FIREBASE_WEB_*` dan `FIREBASE_AUTH_DOMAIN` sudah ada di `.env`,
PR 15 sudah di-merge dan di-pull, dan Node.js terpasang (`brew install node`).

```sh
cd ~/StudioProjects/jaga_komplek
git pull
flutter build web --release --dart-define-from-file=.env
npx wrangler login
npx wrangler deploy --name=jaga-komplek-pwa-staging
```

## Kalau ada masalah

| Gejala | Perbaikan |
|---|---|
| Halaman masih kosong / "Hello World" | Deploy belum jalan atau dilewati. Cek langkah 5 |
| Web jalan dalam mode demo (data Melati Asri) | Secret `SUPABASE_URL` / `SUPABASE_PUBLISHABLE_KEY` kosong di Environment itu |
| "Server belum tersambung" saat masuk | Secret `FIREBASE_WEB_API_KEY`, `FIREBASE_WEB_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID`, atau `FIREBASE_PROJECT_ID` kosong |
| `auth/unauthorized-domain` | Ulangi langkah 4 |
| Error token Cloudflare "Authentication error" | Token tidak punya izin Workers. Buat ulang dengan template **Edit Cloudflare Workers** |
| Tampilan lama tidak berubah setelah deploy | Tutup semua tab situs, buka lagi |

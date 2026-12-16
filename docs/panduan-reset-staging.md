# Panduan Reset Data Staging (Database + Storage + Akun)

Script `tool/reset/reset_staging.sh` mengembalikan Supabase **staging** ke
kondisi kosong supaya pengujian bisa diulang dari nol. Sekali jalan, script ini:

1. menghapus **semua file** di **semua bucket Storage** (foto patroli, selfie,
   bukti bayar, nota pengeluaran, foto keluhan, avatar) lewat Storage API,
   sehingga file fisiknya ikut terhapus, bukan hanya catatannya;
2. mengosongkan **semua data aplikasi** di schema `public` (komplek, warga,
   tagihan, pembayaran, satpam, dll). Struktur tabel, fungsi, RLS, dan riwayat
   migrasi tetap ada, jadi migrasi tidak perlu dijalankan ulang;
3. menghapus **semua akun Supabase Auth** (`auth.users`);
4. kalau diminta (`--seed`), mengisi ulang data contoh Komplek Melati Asri dari
   `supabase/seed.sql`.

> **Data yang sudah dihapus tidak bisa dikembalikan.** Jalankan hanya di
> proyek staging.

## Pengaman

- Script **menolak berjalan** bila ref proyek di `SUPABASE_DB_URL` atau
  `SUPABASE_URL` sama dengan `PROD_PROJECT_REF`, atau tidak sama dengan
  `STAGING_PROJECT_REF`.
- Sebelum menghapus, script menampilkan isi data, lalu meminta Anda
  **mengetik ref proyek staging** dan **`HAPUS SEMUA`**. Salah ketik berarti batal.
- Storage dikosongkan lebih dulu. Kalau langkah ini gagal, database belum
  disentuh sama sekali.
- `--dry-run` hanya menampilkan isi tanpa menghapus apa pun.

## Persiapan (sekali saja)

1. Pasang `psql` dan `curl`:
   - macOS: `brew install libpq && brew link --force libpq` (curl sudah ada)
   - Ubuntu: `sudo apt install postgresql-client curl`
2. Salin contoh pengaturan: `cp .env.reset.example .env.reset`
3. Isi `.env.reset` (file ini tidak ikut git):

   | Isian | Ambil dari |
   |---|---|
   | `STAGING_PROJECT_REF` | Dashboard **staging** → Project Settings → General → Project ID |
   | `PROD_PROJECT_REF` | Dashboard **produksi** → Project Settings → General → Project ID |
   | `SUPABASE_DB_URL` | Dashboard staging → tombol **Connect** → Session pooler (ganti `[YOUR-PASSWORD]`) |
   | `SUPABASE_URL` | `https://<STAGING_PROJECT_REF>.supabase.co` |
   | `SUPABASE_SECRET_KEY` | Dashboard staging → Project Settings → API Keys → Secret key (berawalan `sb_secret`), atau `service_role` key lama |

## Cara pakai

Jalankan dari folder proyek:

```bash
# 1. Cek dulu isinya, tidak ada yang dihapus
bash tool/reset/reset_staging.sh --dry-run

# 2a. Hapus semua (untuk uji "Buat komplek baru" dari nol)
bash tool/reset/reset_staging.sh

# 2b. Hapus semua lalu isi data contoh Komplek Melati Asri
bash tool/reset/reset_staging.sh --seed
```

Untuk Supabase **lokal** (`supabase start` sudah berjalan), tidak perlu
`.env.reset`:

```bash
bash tool/reset/reset_staging.sh --local            # kosongkan Storage, db reset + seed
bash tool/reset/reset_staging.sh --local --no-seed  # kosongkan Storage, db reset tanpa seed
```

Mode lokal menjalankan `supabase db reset`, yang menghapus database lalu
menjalankan ulang semua migrasi (dan seed).

Perintah lama `bash tool/reset/reset_test_data.sh` dan
`./scripts/reset_testing.sh --remote` sekarang meneruskan ke script ini.

## Setelah reset

- **Android:** Pengaturan → Aplikasi → Jaga Komplek → Penyimpanan → **Hapus
  data** (atau uninstall lalu pasang lagi), supaya sesi dan cache lama hilang.
- **PWA/browser:** hapus data situs, atau buka di jendela penyamaran.
- **Akun Google (Firebase Auth) tidak ikut dihapus.** Aplikasi masuk lewat
  Firebase, dan karena data warga di database sudah kosong, akun itu dianggap
  pengguna baru saat masuk lagi. Hapus dari Firebase Console → Authentication
  → Users bila perlu.

## Kalau ada masalah

| Pesan | Artinya |
|---|---|
| `target adalah proyek PRODUKSI` | `.env.reset` menunjuk ke produksi. Periksa lagi URL dan kunci. |
| `target (...) bukan STAGING_PROJECT_REF` | URL database/API tidak cocok dengan ref staging. |
| `Storage API ... gagal (HTTP 401/403)` | `SUPABASE_SECRET_KEY` salah atau bukan secret key. Database belum disentuh. |
| `psql belum terpasang` | Pasang `psql` (lihat Persiapan). |

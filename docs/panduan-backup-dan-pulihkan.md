# Panduan Backup dan Pemulihan Data

Paket gratis Supabase tidak membuat backup, jadi aplikasi ini membuatnya sendiri
lewat GitHub Actions. Tidak ada biaya tambahan.

| Kapan | Apa yang terjadi |
| --- | --- |
| Setiap hari sekitar pukul 02.00 WIB (GitHub bisa terlambat beberapa jam) | Backup dibuat, dikunci dengan kata sandi, **dicoba dipulihkan** di database sekali pakai, lalu disimpan 30 hari. |
| Sebelum pembaruan database dipasang (`deploy.yml`) | Sama seperti di atas. Bila backup gagal, pembaruan tidak dipasang. |
| Kapan saja | Bisa dijalankan manual. |

## 1. Pengaturan (sekali saja)

1. Buat kata sandi acak minimal 20 karakter di password manager, dan **simpan di
   sana**. Kalau hilang, semua backup tidak bisa dibuka oleh siapa pun.
2. GitHub → repo → **Settings → Secrets and variables → Actions → New repository
   secret**. Nama: `BACKUP_ENCRYPTION_PASSPHRASE`, isi: kata sandi tadi.
3. Alamat database tidak perlu diisi bila `SUPABASE_ACCESS_TOKEN`,
   `SUPABASE_PROJECT_REF`, dan `SUPABASE_DB_PASSWORD` sudah ada (dipakai juga oleh
   deploy).

> **Repo ini publik**, jadi berkas backup bisa diunduh siapa pun yang punya akun
> GitHub. Isinya terkunci, dan kata sandi itulah satu-satunya pelindung data warga.
> Pakai kata sandi acak dan jangan pernah menuliskannya di chat, issue, atau kode.

## 2. Membuat backup sekarang

1. GitHub → **Actions → Daily Backup & Keep-Alive → Run workflow**.
2. Tunggu job **Encrypted pg_dump Backup** hijau.
3. Buka run itu. Di bagian bawah ada **Artifacts → `db-backup-encrypted-1`**.

Run terjadwal lain setiap 6 jam hanya memeriksa kesehatan jadwal otomatis. Di run
itu, job backup dan keep-alive memang tertulis *skipped*, dan itu normal.

Bila backup gagal, issue berlabel `ops-alert` terbuka otomatis di repo.

## 3. Memulihkan

Pemulihan selalu ke proyek Supabase **baru yang kosong**. Database yang sudah berisi
aplikasi ditolak, jadi data yang sedang dipakai tidak mungkin tertimpa.

1. Buat proyek baru di Supabase (paket gratis mengizinkan dua proyek aktif).
2. Di proyek baru: **Connect → Session pooler**, salin alamatnya, ganti
   `[YOUR-PASSWORD]`. Bila kata sandinya memuat simbol, pakai bentuk URL
   (misalnya `@` menjadi `%40`).
3. Simpan alamat itu di GitHub sebagai secret `RESTORE_DB_URL`.
4. Buka run backup yang diinginkan. Angka terakhir di alamat halamannya adalah nomor
   run, misalnya `.../actions/runs/51265146137`.
5. **Actions → Pulihkan Backup → Run workflow**, isi nomor run itu.
6. Bila hijau, semua tabel sudah masuk dan jumlah barisnya sudah dicocokkan.
7. Hapus secret `RESTORE_DB_URL`.

### Kasus A: ada data yang salah atau terhapus

Pulihkan ke proyek baru, lihat data lama di **Table Editor**, lalu perbaiki lewat
aplikasi. Jangan pindahkan seluruh aplikasi ke proyek itu, karena catatan setelah
backup akan hilang. Hapus proyek percobaan setelah selesai.

### Kasus B: proyek Supabase hilang atau rusak total

Setelah langkah di atas, arahkan aplikasi ke proyek baru. Rinciannya ada di
[panduan secrets](panduan-secrets-dan-konfigurasi.md):

1. Isi lagi **Edge Function Secrets** dan **Vault** (`project_url`, `cron_secret`,
   `edge_gateway_jwt`) di proyek baru.
2. Ganti secret GitHub yang menunjuk ke proyek lama: `SUPABASE_PROJECT_REF`,
   `SUPABASE_DB_PASSWORD`, `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`,
   `SUPABASE_SERVICE_ROLE_KEY`, dan `SUPABASE_DB_URL` bila diisi.
3. Jalankan **Deploy** untuk memasang Edge Functions dan web, lalu rilis ulang
   aplikasi Android, karena alamat server tertanam di dalamnya.

Catatan yang dibuat setelah backup terakhir tidak ikut kembali.

### Dari komputer sendiri

Butuh PostgreSQL 17 dan `gpg`. Unduh dan ekstrak artefaknya, lalu:

```bash
export BACKUP_ENCRYPTION_PASSPHRASE='...'
tool/backup/try_restore.sh jaga_komplek_*.dump.gpg       # hanya menguji
DB_URL='postgresql://...' tool/backup/restore.sh jaga_komplek_*.dump.gpg
```

## 4. Yang tidak ada di dalam backup

- **Foto** (bukti bayar, selfie absen, patroli, keluhan). Catatannya ada, tetapi
  berkas gambarnya hanya di Supabase Storage.
- Edge Function Secrets, Vault, dan pengaturan proyek Supabase.
- Akun login Google/Firebase. Akun ini tersimpan di Firebase dan tidak terpengaruh
  bila Supabase rusak.

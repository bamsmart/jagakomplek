# Panduan penerapan perbaikan keamanan (AB-01 sampai AB-31)

Panduan ini merangkum langkah di Supabase dan Firebase setelah PR perbaikan keamanan di-merge. Daftar celahnya ada di [tasklist-security-abuse.md](tasklist-security-abuse.md), dan ringkasan aturan untuk pengguna ada di bagian *Keamanan dan pembatasan penyalahgunaan* di [rancangan aplikasi](rancangan/Rancangan-Aplikasi-Komplek.md#keamanan-dan-pembatasan-penyalahgunaan).

Langkah di sini dikerjakan oleh pengelola proyek di konsol masing-masing. Jangan menyalin nilai rahasia, token, atau project ref ke repo ini; yang ditulis di sini hanya nama secret.

## Urutan PR dan migrasi

| PR | Isi | Migrasi | Bergantung pada | Status |
| --- | --- | --- | --- | --- |
| #45 | Serah terima jabatan v2 | `0078` | – | Merge 16 Des 2026 |
| #48 | AB-01 sampai AB-05 | `0079`–`0083` | – | Merge 16 Des 2026 |
| #49 | AB-30, AB-29, AB-10, AB-11, AB-31, AB-28, AB-14, AB-26 | `0084`–`0091` | #48 | Merge 16 Des 2026 |
| #50 | AB-06, AB-07, AB-08, AB-09, AB-12, AB-13 | `0092`–`0097` | #49 | Merge 16 Des 2026 |
| #51 | Pemindai QR patroli | `0098` | #50 | Merge 16 Des 2026 |
| #52 | AB-15, AB-16, AB-17, AB-18 | `0099`–`0102` | #51 | Merge 16 Des 2026 |
| #53 | AB-19, AB-20, AB-21, AB-27 | `0103`–`0106` | #52 | Merge 16 Des 2026 |
| #54 | Perbaikan tipe `cleanup-uploads` agar lolos `deno check` | – | #53 | Merge 16 Des 2026 |
| #55 | AB-22, AB-23, AB-24, AB-25 | `0107`–`0110` | #54 | Merge (`main`) |
| Lanjutan | Perapian kasbon, bayar tunai, tarif bertahap, aksi satpam, kontak WIB, delta sync penuh, onboarding pengurus 24 jam, audit log terbaca, peringatan rumah ganda, cron idempoten, FCM instan, kode unik penanda, & `rename_complex` | `0111`–`0125` | #55 | Merge (`main`) |

Migrasi harus terpasang berurutan. Push ke `main` yang lolos CI otomatis menjalankan `supabase db push` ke Environment `staging` lewat `deploy.yml`. Saat ini `staging` dan `production` di GitHub menunjuk ke project Supabase yang sama (lihat README), jadi merge ke `main` langsung memasang migrasi di server yang dipakai. Jadwalkan merge PR keamanan bersamaan dengan rilis aplikasi dan langkah konsol di bawah. Rilis aplikasi versi baru sesudah migrasinya terpasang, karena beberapa layar baru memanggil fungsi database yang baru ada di migrasi itu.

## Fungsi server (Edge Function)

`deploy.yml` hanya memasang `firebase-set-claims`, `send-push`, `quota-check`, dan `archive-photos`. Fungsi `cleanup-uploads` harus dipasang manual setiap berubah:

```bash
supabase functions deploy cleanup-uploads
```

| Setelah PR | Fungsi yang dipasang ulang | Catatan |
| --- | --- | --- |
| #48 | `firebase-set-claims`, `cleanup-uploads` | Batas per alamat IP dan pembersih berkas yatim |
| #50 | `send-push`, `quota-check`, `archive-photos`, `cleanup-uploads`, `firebase-set-claims` | Empat fungsi pertama kini `verify_jwt = true` (AB-13) |
| #52 | `cleanup-uploads`, `send-push` | Pemeriksaan isi file dan batas notifikasi |
| #53 | `quota-check` | Laporan kuota menyebut 5 tabel terbesar |
| #55 | `send-push` | Siaran semua warga hanya ke akun yang sudah disetujui |
| Hardening (20 Des 2026) | `send-push`, `quota-check`, `archive-photos`, `cleanup-uploads` | Tolak non-POST/OPTIONS (HTTP 405), `quota-check` terima `Authorization: Bearer <CRON_SECRET>`, `send-push` pakai `timingSafeEqualStrings` & HTTP 500 generik, `_shared/firebase_admin.ts` refresh JWKS bila `kid` berubah, proteksi `job_runs` saat DB galat |

## Secret dan Vault

Hanya nama yang ditulis di sini. Isinya diambil dari konsol dan tidak pernah masuk repo.

- **Vault** (SQL Editor): `project_url`, `cron_secret`, dan `edge_gateway_jwt`. `edge_gateway_jwt` berisi anon key (kunci publik) proyek dan wajib ada **sebelum** fungsi dipasang ulang dengan `verify_jwt = true` (PR #50). Cek dengan `SELECT name FROM vault.decrypted_secrets;`.
- **Secret fungsi**: `CRON_SECRET` (dipakai jadwal yang memanggil fungsi) dan `CLEANUP_UPLOADS_DELETE`. Selama `CLEANUP_UPLOADS_DELETE` belum `true`, `cleanup-uploads` hanya mencatat berkas yatim dan file mencurigakan di `job_runs` tanpa menghapus. Isi `true` setelah beberapa hari dan lognya terlihat wajar, lalu pasang ulang fungsinya.

## Jadwal pg_cron

Pastikan ekstensi `pg_cron` dan `pg_net` menyala (Database → Extensions). Sejak migrasi `0122`, seluruh jadwal (20 per `0141`) (termasuk `jk-invoke-send-push` tiap menit) dapat didaftarkan atau diperbaiki secara idempoten dengan `SELECT app.ensure_cron_schedules();`. Cek dengan `SELECT jobname, schedule FROM cron.job;`.

| Jadwal | Kapan (WIB) | Isi | Migrasi |
| --- | --- | --- | --- |
| `jk-invoke-send-push` | Tiap menit | Dispatch antrean notifikasi FCM (`send-push`) | `0010`, `0122` |
| `jk-invoke-cleanup-uploads` | Tiap hari 04.00 | Panggil `cleanup-uploads` | `0082`, `0122` |
| `ab26_weekly_finance_summary` | Senin 08.00 | Ringkasan keuangan mingguan ke semua pengurus | `0091`, `0122` |
| `jk-growing-tables-cleanup` | Tiap hari 03.30 | Hapus tanda terima sinkron lebih dari 30 hari dan catatan buka link lebih dari 7 hari | `0103`, `0122` |
| `jk-dormant-complexes` | Tiap hari 03.45 | Tandai komplek kosong supaya tidak dibuatkan tagihan | `0104`, `0122` |
| `jk-committee-removals` | Tiap 15 menit | Jalankan pemberhentian ketua yang masa tunggunya lewat | `0105`, `0122` |
| `jk-monthly-rating-reminder` | Tanggal 20, 08.00 (`0 1 20 * *`) | Pengingat penilaian satpam | `0107`, `0122` |
| `jk-committee-join-requests-expire` | Tiap jam | Tandai kedaluwarsa permintaan calon pengurus yang > 24 jam | `0118`, `0122` |
| `jk-pending-registrations` | Tiap hari 08.30 | Ingatkan pengurus inti soal pendaftaran warga yang belum diputuskan lebih dari sehari (paling sering tiap 3 hari) | `0141` |

## Pengaturan di konsol (tidak terlihat di kode)

**Supabase**

- Storage: bucket `payment-proofs`, `expense-receipts`, `complaints`, `avatars`, `patrol-photos`, dan `selfies` privat, dengan batas ukuran dan jenis file terisi.
- API → Exposed schemas: hapus `graphql_public` (aplikasi tidak memakai GraphQL).
- Realtime → Settings: matikan akses publik atau aktifkan channel privat bila pilihannya ada.
- Billing: biarkan spend cap menyala dan pasang usage alerts.

**Firebase dan Google Cloud**

- **App Check**: nyalakan untuk aplikasi Android (dan web bila dipakai) dalam mode monitor dulu. Catatan: per 16 Des 2026 kode aplikasi belum memakai paket App Check dan fungsi server belum memeriksa tokennya, jadi mode penegakan butuh perubahan kode terpisah.
- Authentication: batasi atau matikan pendaftaran anonim kalau tidak dipakai selain HP Pos. Server sudah menolak akun anonim untuk pendaftaran.
- Budget alert di Google Cloud untuk proyek Firebase, misalnya pada 50% dan 90%.

## Pemeriksaan setelah penerapan

1. Daftar dari aplikasi, lalu buka log `firebase-set-claims`: alamat IP pengguna harus terbaca. Kalau tidak, batas komplek baru per jaringan tidak aktif (fungsi tetap jalan).
2. Unggah satu bukti bayar dan cek `storage.objects.owner_id` berisi ID Firebase pengguna. Kuota unggahan bergantung pada kolom ini.
3. **Langsung setelah fungsi dipasang ulang dengan `verify_jwt = true`**: kirim pengumuman uji dan pastikan log `send-push` berstatus 200. Kalau 401, `edge_gateway_jwt` di Vault belum benar. Ini penting karena alarm darurat lewat jalur yang sama.
4. `SELECT has_column_privilege('authenticated', 'public.users', 'phone', 'SELECT');` harus `false`. Sebagai pengurus, daftar warga tetap menampilkan nomor WA di aplikasi versi baru; sebagai warga, kontak pengurus dan satpam tetap tampil.
5. `SELECT count(*) FROM checkpoints WHERE qr_secret IS NULL OR qr_secret = '';` harus `0`.
6. Undangan pengurus: kirim ke satu nomor WA, buka dari HP kedua dalam 10 menit, lalu HP kedua menampilkan "Menunggu persetujuan" dan pengurus pertama melihat kartu Setujui/Tolak.
7. Keluhan: kirim keluhan yang sama dua kali; yang kedua digabung.
8. HP Pos dengan aplikasi baru: ajukan kasbon untuk satpam yang sedang shift; aplikasi meminta PIN satpam itu.
9. Setelah PR #55: sebelum tanggal 20, layar penilaian satpam menampilkan kapan penilaian dibuka; pengumuman uji berisi nomor rekening dari komplek dengan lebih dari satu pengurus inti tertahan sampai disetujui pengurus inti lain.

## Dampak ke pengguna yang perlu diumumkan

- **Undangan pengurus**: link lama yang belum dipakai dibatalkan saat migrasi `0079`. Sejak `0123`, nomor WA bersifat opsional (pengurus cukup salin/bagikan link 10 menit), persetujuan ketua berlaku 24 jam (`0118`), dan rumah pengurus baru langsung aktif saat disetujui Ketua.
- **HP Pos**: HP Pos baru perlu disetujui pengurus; HP Pos yang 72 jam tidak dipakai perlu dipasang ulang. Setelah rilis, satpam perlu absen masuk lagi di HP Pos supaya daftar titip rumah muncul.
- **Link satpam** berlaku 24 jam dan dikonfirmasi pengurus dengan "Benar, ini HP-nya".
- **Keuangan**: aturan pengurus inti kedua (termasuk kenaikan tarif > 2x dibanding tarif bulan berjalan `0113`), gabung rumah tidak lagi otomatis menghapus tagihan lama, kenaikan tarif dan iuran tambahan diumumkan otomatis, batas kasbon & potong gaji otomatis (`0111`).
- **Bukti bayar**: foto wajib, paling banyak 24 bulan, bukti yang sama ditolak, 3 kali perbaikan per pengirim dengan tombol "Minta dibuka", catat tunai tidak membatalkan transfer multi-bulan (`0112`), dan kode unik hanya penanda mutasi (`0124`).
- **Kontak**: warga hanya melihat nomor pengurus dan satpam (tanggal titip rumah berbasis WIB, `0115`). Pengurus dengan aplikasi lama tidak melihat nomor warga sampai memperbarui aplikasi.
- **Pemindai QR**: pengurus mencetak QR dari **Pengaturan → Lihat QR pos untuk dicetak**, menempelnya di pos, lalu menyalakan **Wajib scan QR di pos patroli** setelah semua HP satpam memakai versi baru dan antrean foto offline kosong. Foto offline tanpa scan yang terkirim setelah toggle menyala akan ditolak.
- **Keluhan, foto, dan notifikasi**: 5 keluhan per hari, keluhan sama dalam 24 jam digabung, buka ulang 3 kali dalam 14 hari; keluhan tanpa nama dengan foto dari aplikasi lama ditolak; batas notifikasi dan ganti nomor WA.
- **HP Pos dan PIN (migrasi `0106`, `0114`)**: rilis aplikasi baru secepatnya, karena HP Pos dengan aplikasi lama tidak bisa mengajukan kasbon, izin, mengambil tawaran shift, atau mengakhiri shift sampai diperbarui. Selama itu pengurus inti tetap bisa mengakhiri shift satpam.
- **Pemberhentian pengurus**: komplek yang baru dibuat belum bisa memberhentikan pengurus selama 30 hari pertama.
- **Penilaian, pengumuman, & notifikasi (`0107`–`0110`, `0123`)**: penilaian satpam hanya bulan berjalan tanggal 20 sampai akhir bulan, dan poin keaktifan warga untuk rating ikut jendela itu (+5 bila dikirim tanggal 20 sebelum pukul 24.00 WIB); "Bukan saya" hanya untuk absen kurang dari 12 jam dan kunci PIN 24 jam; pengumuman berisi link atau nomor panjang diberi peringatan dan bisa ditahan; pendaftar yang ditolak tidak lagi menerima notifikasi komplek.

# Panduan Tahap 0: Server Bersama (sekali saja)

Panduan ini untuk **Bams sebagai pengelola layanan**, dan hanya dikerjakan
**sekali untuk semua komplek**. Total sekitar 45 menit. Semua layanan di bawah
memakai **paket gratis**. Tidak perlu kartu kredit.

> **Pengurus komplek tidak perlu menyiapkan apa pun.** Mereka cukup memasang
> aplikasi lalu menjalankan 4 langkah *Mulai pakai* di HP: buat komplek, ajak
> pengurus, siapkan HP pos dan satpam, undang warga (lihat README, bagian
> "Mulai pakai: 4 langkah dari HP"). Tidak ada lagi proyek Supabase per komplek.

> **Yang perlu dikirim ke developer hanya 2 hal** (lihat Langkah 2.4):
> 1. Supabase **Project URL**
> 2. Supabase **Publishable key** (di tampilan lama disebut **anon key**)
>
> **Jangan pernah kirim**: password akun, *database password*, *secret key* /
> *service_role key*, atau file `.json` berisi "private_key". Untuk akses
> developer, undang lewat email (fitur *Invite*), bukan berbagi password.

---

## Langkah 1. Akun Google khusus layanan (10 menit)

1. Buka https://accounts.google.com/signup dan buat akun baru khusus layanan,
   misalnya `layanan.jagakomplek@gmail.com`. Akun ini menjadi pemilik server
   bersama untuk semua komplek, bukan milik satu komplek.
2. Aktifkan verifikasi 2 langkah: https://myaccount.google.com/security
3. Catat siapa yang memegang akun ini di dokumen "kepemilikan akun" (minimal
   dua orang), lalu simpan kode cadangannya di tempat aman.

## Langkah 2. Supabase: database & login (15 menit)

1. Buka https://supabase.com, klik **Start your project**, lalu masuk dengan
   akun Google layanan.
2. Klik **New project**:
   - Organization: `Jaga Komplek`
   - Name: `jaga-komplek`
   - Database password: klik **Generate**, lalu simpan di pengelola password.
     Password ini **jangan dikirim** ke siapa pun.
   - Region: **Southeast Asia (Singapore)**
   - Plan: **Free**
3. Tunggu 1–2 menit sampai proyek siap.
4. Buka **Project Settings → API Keys** (atau **Settings → API**), lalu salin:
   - **Project URL**, contoh `https://abcd1234.supabase.co`
   - **Publishable key** (`sb_publishable_...`) atau **anon public** key

   Kirim keduanya ke developer. Keduanya memang dirancang untuk disimpan di
   aplikasi, jadi aman dibagikan.
5. Bila ada developer lain: **Organization → Team → Invite**, isi email
   developer, pilih peran **Developer**. Dengan begitu developer bisa memasang
   tabel (`supabase/migrations`) tanpa memegang password Anda.
6. Pasang semua migrasi `supabase/migrations/0001` sampai `0005` sekali saja.
   Migrasi `0005_self_serve_onboarding.sql` berisi fungsi swalayan
   (`create_complex`, undangan, HP pos, pendaftaran warga) dan membuat satu
   akun Google bisa tergabung di beberapa komplek.

## Langkah 3. Login Google untuk warga (15 menit)

Dikerjakan dengan akun Google layanan. Developer bisa mendampingi lewat
panggilan video.

1. Buka https://console.cloud.google.com, lalu buat proyek baru `jaga-komplek`.
2. **APIs & Services → OAuth consent screen**: pilih **External**, isi nama
   aplikasi "Jaga Komplek", email dukungan, dan logo (opsional), lalu simpan.
3. **APIs & Services → Credentials → Create credentials → OAuth client ID**:
   - Jenis **Web application**. Di *Authorized redirect URIs*, tempel alamat
     callback dari Supabase (**Authentication → Sign In / Providers → Google**,
     kolom *Callback URL*).
   - Salin **Client ID** dan **Client secret**, lalu tempel langsung di halaman
     Supabase yang sama (**Authentication → Providers → Google → Enable**).
     Client secret cukup ditempel di Supabase, tidak perlu dikirim ke developer.
4. Client OAuth untuk Android (butuh kode SHA-1 aplikasi) dibuat bersama
   developer saat rilis uji coba ke Play Store.

## Langkah 4. Firebase: notifikasi (5 menit, boleh menyusul)

1. Buka https://console.firebase.google.com, klik **Add project**, lalu pilih
   proyek Google Cloud `jaga-komplek` yang sudah dibuat.
2. Matikan Google Analytics (tidak dibutuhkan).
3. Undang developer: **Project settings → Users and permissions → Add member**,
   peran **Editor**. Developer akan mendaftarkan aplikasi Android/Web sendiri.

---

## Setelah selesai

**Project URL** dan **Publishable/anon key** Supabase dimasukkan ke aplikasi
saat build. Setelah itu:

1. tabel dan aturan keamanan dari `supabase/migrations` sudah terpasang untuk
   semua komplek,
2. aplikasi tersambung ke server sehingga data tersimpan permanen dan bisa
   dipakai bersama di banyak HP,
3. login Google sungguhan aktif, dan komplek mana pun bisa langsung mengetuk
   **Buat komplek baru** di aplikasi.

Batas paket gratis berlaku untuk semua komplek bersama-sama (500 MB database,
1 GB file). Pantau pemakaian; saat mendekati 80%, arsipkan foto lebih cepat
atau pindah ke paket berbayar yang dibiayai langganan.

Kunci dimasukkan saat build (`--dart-define=SUPABASE_URL=...`), tidak ditulis
di kode sumber.

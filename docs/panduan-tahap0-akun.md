# Panduan Tahap 0: Membuat Akun Layanan Gratis

Panduan ini untuk Bams (atau pengurus). Ikuti urutannya. Total sekitar 45 menit.
Semua layanan di bawah memakai **paket gratis**. Tidak perlu kartu kredit.

> **Yang perlu dikirim ke developer hanya 2 hal** (lihat Langkah 2.4):
> 1. Supabase **Project URL**
> 2. Supabase **Publishable key** (di tampilan lama disebut **anon key**)
>
> **Jangan pernah kirim**: password akun, *database password*, *secret key* /
> *service_role key*, atau file `.json` berisi "private_key". Untuk akses
> developer, undang lewat email (fitur *Invite*), bukan berbagi password.

---

## Langkah 1. Akun Google khusus komplek (10 menit)

1. Buka https://accounts.google.com/signup dan buat akun baru, misalnya
   `jagakomplek.melatiasri@gmail.com`. Akun ini menjadi pemilik semua layanan.
2. Aktifkan verifikasi 2 langkah: https://myaccount.google.com/security
3. Catat siapa yang memegang akun ini di dokumen "kepemilikan akun" (ketua
   dan bendahara), lalu simpan kode cadangannya di tempat aman.

## Langkah 2. Supabase: database & login (15 menit)

1. Buka https://supabase.com, klik **Start your project**, lalu masuk dengan
   akun Google komplek.
2. Klik **New project**:
   - Organization: nama komplek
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
5. Undang developer: **Organization → Team → Invite**, isi email developer,
   pilih peran **Developer**. Dengan begitu developer bisa memasang tabel
   (`supabase/migrations`) tanpa memegang password Anda.

## Langkah 3. Login Google untuk warga (15 menit)

Dikerjakan dengan akun Google komplek. Developer bisa mendampingi lewat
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

Kirim **Project URL** dan **Publishable/anon key** Supabase ke developer.
Developer lalu:

1. memasang tabel dan aturan keamanan dari `supabase/migrations` ke proyek Anda,
2. menyambungkan aplikasi ke Supabase sehingga data tersimpan permanen dan
   bisa dipakai bersama di banyak HP,
3. mengaktifkan login Google sungguhan.

Kunci dimasukkan saat build (`--dart-define=SUPABASE_URL=...`), tidak ditulis
di kode sumber.

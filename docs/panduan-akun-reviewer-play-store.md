# Akun reviewer Play Store

Reviewer Google tidak bisa membuat akun sendiri, dan login Google sering meminta verifikasi di HP baru. Karena itu layar masuk punya tautan **Masuk dengan email** untuk akun yang dibuat pengelola di Firebase Console. Tidak ada pendaftaran akun email di aplikasi.

**Jangan tulis email, kata sandi, atau PIN akun ini di repo.** Repo ini publik. Simpan di Play Console dan pengelola kata sandi.

## Menyiapkan server (sekali)

1. Firebase > Authentication > Sign-in method: nyalakan **Email/Password**. Biarkan **Email link** mati.
2. Firebase > Authentication > Users > Add user: buat dua akun, satu untuk pengurus dan satu untuk satpam.
3. Supabase > Edge Functions > Secrets: isi `EMAIL_LOGIN_ALLOWED` dengan kedua email itu, dipisah koma. Akun email yang tidak ada di daftar ini ditolak `firebase-set-claims`, jadi akun yang dibuat orang lain lewat API Firebase tidak mendapat akses data.

**Jangan** mematikan *Enable create (sign-up)* di Firebase. Pengaturan itu berlaku untuk semua cara masuk, jadi warga baru (Google) dan HP Pos (anonim) ikut tertolak.

## Menyiapkan komplek demo

1. Masuk dengan akun pengurus, buat komplek baru berisi data dan rekening fiktif.
2. Tambah satpam dengan mode HP pribadi. Buka link-nya dengan akun satpam, pilih PIN, lalu konfirmasi dari akun pengurus.
3. Terbitkan jadwal satpam itu dan perpanjang selama aplikasi masih direview. Tanpa jadwal aktif, server menolak masuk shift.
4. **Aturan absen satpam**: simpan satu titik, lalu matikan **Wajib di titik absen**, supaya lokasi reviewer tidak diperiksa.
5. Coba kedua akun di HP yang belum pernah memakainya, dengan versi aplikasi yang akan dikirim.

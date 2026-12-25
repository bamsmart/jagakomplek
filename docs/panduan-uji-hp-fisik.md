# Panduan uji HP fisik: onboarding

Dipakai setelah PR onboarding (Tahap 1 sampai 6) di-merge dan migrasi 0017 sampai 0022 sudah ada di server. Uji ini **hanya dijalankan setelah Bams setuju**.

## Yang perlu disiapkan

| Perangkat | Akun | Peran |
| --- | --- | --- |
| HP A | Google akun 1 | Ketua (pendiri) |
| HP B | Google akun 2 | Bendahara (dari undangan) |
| HP C | Tanpa akun Google | HP pos |
| HP D | Google akun 3 | Satpam HP pribadi |
| HP E | Google akun 4 | Warga |

Siapkan juga satu akun Google cadangan (akun 5) untuk kasus "akun sudah dipakai".

Catat untuk setiap skenario: lulus atau gagal, tangkapan layar bila gagal, dan jam kejadian.

## 1. Masuk dan buat komplek (HP A)

| No | Langkah | Hasil yang diharapkan |
| --- | --- | --- |
| 1.1 | Pasang aplikasi, buka pertama kali | Layar Masuk hanya berisi Masuk dengan Google dan Masuk sebagai Satpam |
| 1.2 | Masuk dengan Google akun 1 | Layar Memuat lalu "Baru pertama kali?": Buat komplek baru / Punya link undangan |
| 1.3 | Buat komplek 4 langkah: data komplek, rumah Anda (dihuni), rekening, item iuran (IPL) | Halaman "Komplek ... sudah siap" dengan ringkasan rumah, rekening, item iuran |
| 1.3a | Lanjutkan: undang minimal 1 pengurus | Tombol lanjut baru aktif setelah link pengurus dibuat |
| 1.3b | Jadwal shift: pilih 2 shift, Pagi mulai 06.00 | Malam otomatis 18.00 sampai 06.00; tersimpan |
| 1.3c | Satpam aktif: tambah 1 satpam HP pos, Terbitkan jadwal & selesai | Masuk beranda pengurus; info satpam muncul di beranda warga |
| 1.3d | Kasus tepi: lewati langkah satpam | Beranda warga tidak menampilkan kartu satpam bertugas dan menu Rating |
| 1.4 | Buka Tagihan rumah sendiri | Ada tagihan bulan berjalan, bukan bulan depan |
| 1.5 | Kasus tepi: matikan data tepat saat menekan Buat, lalu coba lagi | Hanya satu komplek terbentuk |
| 1.6 | Kasus tepi: tutup aplikasi lalu buka lagi | Langsung ke beranda pengurus, tanpa kedip ke layar Masuk |
| 1.7 | Kasus tepi: matikan internet lalu buka aplikasi | Layar Memuat menampilkan Coba lagi |

## 2. Undang pengurus (HP A ke HP B)

| No | Langkah | Hasil yang diharapkan |
| --- | --- | --- |
| 2.1 | HP A: Kesiapan komplek, Pengurus lain bergabung, Kirim link, pilih Bendahara | Link dan kode tampil, bisa dibagikan ke WhatsApp |
| 2.2 | HP B: buka link dari WhatsApp | Kartu "Anda membuka link undangan" dengan Terima dan Tolak; Terima membuka Google, lalu tampil nama komplek dan jabatan Bendahara |
| 2.3 | HP B: masuk Google akun 2, isi WA, blok dan nomor rumah | Menjadi bendahara; banner "Rumah Anda menunggu persetujuan pengurus lain" |
| 2.4 | HP B: buka daftar pendaftaran | Rumahnya sendiri tidak bisa disetujui olehnya |
| 2.5 | HP A: setujui rumah bendahara | HP B mendapat tagihan bulan berjalan; centang "Pengurus lain bergabung" di HP A |
| 2.6 | Kasus tepi: buka link yang sama dengan akun 5 | Pesan "link sudah dipakai", tanpa nama komplek |
| 2.7 | Kasus tepi: HP A batalkan link baru, lalu buka link itu | Pesan "link dibatalkan" |
| 2.8 | Kasus tepi: ketik kode salah 11 kali dalam satu jam | Diminta menunggu |
| 2.9 | Kasus tepi: coba mengundang Ketua kedua | Pilihan Ketua tidak ada |

## 3. HP pos dan satpam (HP A, HP C, HP D)

| No | Langkah | Hasil yang diharapkan |
| --- | --- | --- |
| 3.1 | HP A: Kesiapan komplek, Satpam terdaftar, tambah satpam HP pos "Slamet" | PIN 6 angka tampil sekali |
| 3.2 | HP C: pindai QR pemasangan dengan kamera bawaan | Aplikasi terbuka di Masuk shift dengan kode terisi, tanpa diminta akun Google |
| 3.3 | HP C: selesai pasang | Daftar satpam langsung berisi Slamet |
| 3.4 | HP A: tambah satpam HP pribadi "Budi", kirim link ke HP D | Link terkirim |
| 3.5 | HP D: buka link tanpa masuk Google | Diminta masuk Google dulu |
| 3.6 | HP D: masuk Google akun 3, buat PIN | Masuk sebagai satpam |
| 3.7 | Kasus tepi: buka link Budi dengan akun 1 (sudah warga/pengurus) | Ditolak: akun sudah dipakai |
| 3.8 | HP A: simpan titik patroli di dalam rumah (GPS buruk) | Ditolak, diminta pindah ke tempat terbuka |
| 3.9 | HP A: simpan titik patroli di gang | Tersimpan; nama yang sama ditolak |
| 3.10 | HP A: terbitkan jadwal sebelum ada satpam | Tombol menjelaskan yang kurang (titik patroli tidak wajib lebih dulu) |
| 3.11 | HP A: terbitkan jadwal | Shift bulan ini terisi; di 10 hari terakhir bulan, bulan depan ikut |
| 3.12 | HP C: Slamet masuk shift (PIN + selfie) | Berhasil; centang "Satpam masuk shift pertama" di HP A |

## 4. Kartu Kesiapan komplek (HP A, HP B)

| No | Langkah | Hasil yang diharapkan |
| --- | --- | --- |
| 4.1 | HP B (bendahara): isi saldo awal, centang Masih perkiraan | Centang Saldo awal kas di HP A dan HP B |
| 4.2 | Kasus tepi: saldo awal negatif | Ditolak |
| 4.3 | HP A: Info komplek, simpan link http:// | Ditolak, harus https:// |
| 4.4 | HP A: Lewati Tunggakan lama | Tampil Dilewati di HP A dan HP B |
| 4.5 | Kasus tepi: nonaktifkan satu-satunya rekening | Ditolak |
| 4.6 | Semua item wajib selesai | Kartu hilang dari beranda, tetap ada di Pengurus & pengaturan |

## 5. Warga (HP A, HP E)

| No | Langkah | Hasil yang diharapkan |
| --- | --- | --- |
| 5.1 | HP A: Undang warga, Bagikan ke grup WhatsApp | Centang Link warga dibagikan |
| 5.2 | HP E: buka link, masuk Google akun 4, isi form | Wajib: nama, WA, blok, nomor, "Anda di rumah ini sebagai", dan "Siapa yang menempati rumah ini?" (tidak muncul untuk penyewa). Kode komplek tidak tampil. Email terisi dari Google |
| 5.3 | HP E: kirim, izinkan notifikasi | Layar Menunggu persetujuan dan notifikasi pendaftaran sudah masuk; HP A dapat notifikasi; tidak ada pendaftaran dobel di HP A |
| 5.4 | Kasus tepi: kirim lagi untuk rumah lain | Ditolak, masih ada yang menunggu |
| 5.5 | HP A: tolak tanpa alasan | Tombol Tolak tidak aktif |
| 5.6 | HP A: tolak dengan alasan | HP E dapat notifikasi; buka aplikasi, layar Ditolak menampilkan alasan |
| 5.7 | HP E: Perbaiki dan ajukan ulang | Form terisi data lama, bisa dikirim lagi |
| 5.8 | HP A: setujui | HP E dapat notifikasi dan pindah sendiri (tanpa tutup aplikasi) ke Beranda dengan tagihan bulan berjalan |
| 5.9 | HP E: Profil, ganti nomor WA, simpan | Nomor baru menunggu persetujuan pengurus; nomor lama tetap dipakai |
| 5.10 | Kasus tepi: warga lain daftar sebagai pemilik rumah yang sama | HP A melihat peringatan pemilik ganda |
| 5.11 | Kasus tepi: HP E tutup aplikasi saat menunggu, lalu disetujui | Saat dibuka lagi, langsung ke Beranda tanpa menekan Cek status |
| 5.12 | HP E (sudah diterima): ketuk lagi link undangan lama, lalu link yang kodenya sudah diganti | Langsung ke Beranda, tidak ada formulir atau pesan yang menghalangi |
| 5.13 | HP A: detail rumah HP E, Keluarkan, tulis alasan | HP E dapat notifikasi, melihat "Anda dikeluarkan dari rumah" beserta alasannya, dan bisa mendaftar lagi; tagihan rumah tidak berubah |

## 6. Ganti kode komplek (HP A)

| No | Langkah | Hasil yang diharapkan |
| --- | --- | --- |
| 6.1 | Undang warga, Ganti kode komplek, konfirmasi | Kode dan QR baru tampil |
| 6.2 | Buka link lama di HP lain | Kode tidak ditemukan |
| 6.3 | Pendaftaran yang sudah masuk sebelum ganti kode | Tetap ada dan bisa disetujui |
| 6.4 | HP B (bukan ketua) | Tombol Ganti kode komplek tidak ada |

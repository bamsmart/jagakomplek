# Panduan Versi Wajib dan Ringkasan Error

## 1. Mewajibkan warga memperbarui aplikasi

HP Android dengan versi terlalu lama menampilkan layar **Perbarui aplikasi dulu**.
Awalnya tidak ada HP yang diwajibkan.

1. Pastikan versi barunya sudah bisa diunduh **semua warga** di Play Store, bukan
   hanya di Internal testing. Kalau belum, warga terkunci tanpa bisa memperbarui.
2. GitHub → **Actions → Atur Versi Wajib → Run workflow**.
3. Isi versi terendah yang masih boleh dipakai, misalnya `1.1.5`, lalu centang
   konfirmasinya. Isi `0` untuk mematikan.

Yang perlu diketahui:

- Layar ini hanya ada di aplikasi yang sudah memuat fitur ini. Versi yang lebih
  lama dari itu tidak bisa diminta memperbarui.
- HP memeriksa saat aplikasi dibuka, paling sering sekali per jam. Tanpa internet
  aplikasi tetap bisa dipakai.
- Tombol **Darurat? Buka aplikasi dulu** membuka aplikasi 15 menit, supaya SOS
  tetap bisa dipakai.
- Web (termasuk iPhone) tidak diperiksa; muat ulang halaman mengambil versi baru.

## 2. Ringkasan error harian

Setiap pagi sekitar pukul 07.10 WIB, workflow **Ringkasan Error Harian** merangkum
error kemarin di issue berlabel `ringkasan-error`, dan GitHub mengirim email bila
notifikasi repo aktif. Hari tanpa error tidak menghasilkan kiriman. Kalau
workflow-nya sendiri gagal, run-nya merah di tab Actions.

Repo ini publik, jadi isinya hanya jenis error, halaman, perangkat, versi, dan
jumlah. Teks lengkapnya ada di Supabase → **Table Editor → `client_errors`**,
disimpan 30 hari. Error sebelum login tidak tercatat.

# Kebijakan Privasi & Penghapusan Akun — Jaga Komplek

Terakhir diperbarui: Desember 2026

Dokumen ini disiapkan untuk persyaratan Google Play Console (**Data Safety**, **Privacy Policy URL**, dan **Account Deletion URL**) serta kepatuhan UU Pelindungan Data Pribadi (UU PDP) di Indonesia (`F9.7`, `F10.8`).

## 1. Data yang Dikumpulkan
- **Identitas akun**: Nama lengkap, alamat email Google, nomor telepon/WhatsApp, dan alamat rumah (blok & nomor).
- **Kamera & foto**: Foto bukti transfer iuran, foto nota pengeluaran pengurus, foto keluhan warga, serta foto selfie & patroli satpam. Selfie absen diperiksa **di HP** hanya untuk memastikan ada wajah; aplikasi tidak mengenali wajah siapa dan tidak menyimpan data biometrik.
- **Lokasi (hanya saat aplikasi digunakan / *foreground only*)**: Koordinat GPS diambil **hanya** saat satpam masuk shift atau mengambil foto titik patroli untuk memverifikasi lokasi di area komplek. Aplikasi **tidak** melacak lokasi latar belakang (*background location*). Kalau pengurus mengatur titik absen, yang disimpan dari absen masuk adalah **jarak** satpam ke titik itu (90 hari), bukan koordinatnya. Lokasi pengurus dibaca hanya saat ia menekan tombol simpan titik absen, titik patroli, atau cek jarak.
- **Token notifikasi perangkat (FCM)**: Digunakan semata-mata untuk mengirim alarm darurat, status verifikasi iuran, jadwal shift, dan pengumuman komplek.

## 2. Penggunaan & Keamanan Data
- Data hanya digunakan untuk operasional komplek tempat pengguna terdaftar dan diisolasi ketat per komplek (*Row-Level Security* di Supabase Postgres & bucket Storage privat).
- Aplikasi **tidak menjual** data pribadi pengguna ke pihak ketiga dan tidak menampilkan iklan.
- Foto patroli & selfie satpam yang berusia > 30 hari diarsipkan ke Google Drive resmi komplek dan dihapus otomatis setelah 90 hari.

## 3. Ringkasan Deklarasi Google Play Data Safety
- **Data dikumpulkan**: Nama, Email, Nomor HP, Foto, Lokasi presisi (*foreground* khusus absen dan patroli satpam, serta pengaturan titiknya oleh pengurus), Log error teknis ringan.
- **Dibagikan ke pihak ketiga**: Tidak ada (hanya diproses penyedia infrastruktur Firebase Auth/FCM & Supabase untuk menjalankan aplikasi).
- **Enkripsi saat transit**: Ya (HTTPS/TLS).
- **Cara pengguna meminta penghapusan data**: Tersedia langsung di dalam aplikasi maupun lewat halaman web.

## 4. Cara Menghapus Akun & Data Pribadi
Pengguna dapat menghapus akunnya kapan saja:
1. **Langsung di aplikasi**: Buka tab **Profil** → ketuk **"Hapus akun & data pribadi saya"** → konfirmasi.
2. **Melalui pengurus komplek / email pengelola**: Kirim permintaan dengan subjek `Hapus Akun Jaga Komplek` beserta email Google terdaftar ke alamat email layanan resmi komplek/pengelola.

### Data yang dihapus vs. dianonimkan
- **Dihapus segera**: Nama lengkap, email, nomor WhatsApp, foto profil, keterkaitan akun Google (`auth_uid`), dan token notifikasi FCM.
- **Dianonimkan (bukan dihapus)**: Riwayat transaksi kas, pembayaran iuran, dan *audit log* keuangan tetap dipertahankan tanpa identitas pribadi (label `"Mantan Warga"`) demi transparansi pembukuan warga komplek.

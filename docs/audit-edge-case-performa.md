# Audit edge case, performa, validasi input & kemudahan pakai

Tanggal: 8 Des 2026 · Cakupan: seluruh `lib/` (mode demo, belum Supabase) + `MainActivity.kt`.
Target perangkat: HP Android murah (RAM 2–3 GB, penyimpanan sempit).

Legenda: ✅ sudah diperbaiki di PR ini · ⏳ rekomendasi berikutnya

## P1 — Data bisa salah / aplikasi bisa crash

| # | Temuan | Status |
|---|--------|--------|
| 1 | Warga bisa **kirim bukti bayar dua kali** untuk bulan yang sama (tekan tombol dua kali / bulan sudah lunas) → pembayaran ganda menunggu verifikasi. | ✅ ditolak `ALREADY_SUBMITTED`; bulan kosong, nominal 0, rekening asing juga ditolak |
| 2 | Pendaftaran warga dengan rumah yang tidak dikenal **diam-diam dialihkan ke rumah pertama** (A-01). | ✅ ditolak `HOUSE_NOT_FOUND`; pendaftaran ganda (nomor & rumah sama) juga ditolak |
| 3 | Sanggahan pembayaran yang ID-nya tidak ada **menempel ke pembayaran pertama**; bisa menyanggah pembayaran yang tidak ditolak, berkali-kali. | ✅ hanya untuk pembayaran ditolak, sekali, alasan ≥10 karakter |
| 4 | **Poin satpam ganda**: aktivitas tambahan bisa disetujui berulang. Keputusan sanggahan patroli, persetujuan kasbon, pendaftaran, dan tawaran shift bisa diproses ulang/dibalik. | ✅ semua keputusan hanya sekali |
| 5 | **Transfer antar rekening boleh melebihi saldo** → saldo minus. | ✅ ditolak `INSUFFICIENT_BALANCE` |
| 6 | Banyak `firstWhere` tanpa cadangan (bayar tunai, rekonsiliasi, kasbon, sanggahan patroli, tugaskan keluhan, catat gaji, ambil shift) → **crash** bila data sudah dihapus/berubah. | ✅ diganti pesan "tidak ditemukan" |
| 7 | Impor mutasi BCA `1.250.000,00` terbaca **Rp125.000.000** (desimal ikut jadi digit). | ✅ `parseMutationAmount` membuang ,00/.00, "Rp", "CR" |
| 8 | Warga bisa **menilai satpam berkali-kali** per bulan dan nilai di luar 1–5; nilai koordinator tidak dicek rentang & bulan terkunci. | ✅ sekali per rumah per periode, 1–5, hormati kunci |
| 9 | Iuran tambahan tanpa batas durasi (mis. 1.000 bulan → ribuan tagihan, aplikasi berat). | ✅ maks 24 bulan |
| 10 | Impor CSV rumah menerima kolom kosong (`A,,Gang`) dan rumah ganda. | ✅ cek kolom, nomor rumah, duplikat, baris judul dilewati |
| 11 | Akhir sewa penyewa boleh tanggal yang sudah lewat; catatan buku patroli kertas boleh kosong; serah terima pengurus boleh dobel & nama kosong; satpam dengan nomor HP sama; plat kendaraan dobel. | ✅ |
| 12 | Catat gaji dibayar bisa diulang tanpa peringatan. | ✅ `ALREADY_PAID` |

## P2 — Performa & "ringan" di HP murah

| # | Temuan | Status |
|---|--------|--------|
| 13 | **OCR bukti transfer membaca foto resolusi penuh** (kamera 48 MP ≈ 190 MB bitmap) → risiko *out of memory* di HP 2 GB. | ✅ OCR membaca foto terkompres 1600 px |
| 14 | Foto patroli & selfie dikompres sama seperti bukti transfer (1600 px, ±250 KB). Rancangan menargetkan ±70 KB. | ✅ patroli/selfie 1024 px kualitas 70 (±70–120 KB) |
| 15 | Salinan foto di cache **tidak pernah dihapus** → memori HP satpam penuh dalam beberapa minggu. | ✅ file > 3 hari dihapus otomatis saat app dibuka |
| 16 | Pratinjau foto di-decode 1600 px (±7 MB RAM per gambar). | ✅ `cacheWidth: 720` (±0,5 MB) |
| 17 | Status iuran semua rumah dihitung ulang O(rumah × tagihan) tiap rebuild (W11, daftar rumah pengurus, dasbor). | ✅ indeks per bulan, dibangun sekali, otomatis diperbarui saat tagihan berubah |
| 18 | Setiap akses daftar (`repo.bills`, `repo.houses`, …) **menyalin seluruh list**. Dipanggil puluhan kali per frame. | ✅ `UnmodifiableListView` (tanpa salin) |
| 19 | Hash SHA-256 foto dihitung di thread UI (±10–30 ms per foto). | ⏳ pindah ke `ImageHasher.computeSignatures` (isolate) saat repository jadi async (Supabase) |
| 20 | Seluruh halaman ikut rebuild tiap `notifyListeners()` repository. | ⏳ saat migrasi Supabase, pecah repository per fitur / `Selector` agar rebuild lebih sempit |
| 21 | Ukuran APK: ML Kit OCR ±20 MB. | ⏳ rilis pakai `flutter build appbundle` (Play Store memecah per ABI) atau `flutter build apk --split-per-abi` |

## P3 — Validasi input

| # | Temuan | Status |
|---|--------|--------|
| 22 | Tidak ada batas panjang di 40+ kolom teks (bisa tempel ribuan karakter). | ✅ batas per jenis: nama 60, judul 80, catatan 300, teks panjang 1.000, CSV 60.000 |
| 23 | Kolom HP menerima huruf saat mengetik; email menerima spasi. | ✅ filter karakter saat mengetik |
| 24 | Nominal Rupiah tanpa batas (bisa meluap `int`). | ✅ maks 12 digit (Rp999 miliar), di formatter & validator |
| 25 | Nama boleh berisi angka/simbol (`Budi123`). | ✅ ditolak; titik, koma, petik tetap boleh (`Hj. Siti, S.Pd`) |
| 26 | Teks tidak dibersihkan: karakter tak terlihat, spasi & baris kosong berlebih tersimpan. | ✅ `sanitizeText` di repository |
| 27 | Batas minimal keluhan beda antara form (5) dan aturan (10). | ✅ disamakan 10 karakter |

## P4 — Kemudahan pakai (intuitif)

| # | Temuan | Status |
|---|--------|--------|
| 28 | Daftar rumah pengurus **hanya menampilkan 20 rumah pertama** tanpa cara melihat sisanya. | ✅ tombol "Tampilkan lebih banyak (N rumah lagi)" + pesan saat pencarian kosong |
| 29 | Label mentah bahasa Inggris tampil ke pengguna: `occupied`, `tenant`, `inProgress`, `missed`, `koordinatorKeamanan`, `LAMPUJALAN`. | ✅ label Indonesia (`Dihuni`, `Penyewa`, `Diproses`, `Terlewat`, `Koordinator Keamanan`, `Lampu jalan`) |
| 30 | Kirim rating satpam selalu bilang "berhasil" walau gagal. | ✅ tampilkan pesan sebenarnya |
| 31 | Semua pesan kesalahan baru ditulis dalam bahasa sehari-hari dan menyebut apa yang harus dilakukan. | ✅ |

## Belum bisa diverifikasi di sini

- Perubahan `MainActivity.kt` (kompresi per jenis foto, OCR dari file terkompres, pembersihan cache) belum dikompilasi di lingkungan ini (tanpa Android SDK). Mohon jalankan `flutter build apk` dan coba ambil foto patroli + bukti transfer di HP.

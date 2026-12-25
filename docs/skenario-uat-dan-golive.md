# Skenario Test, UAT, dan Checklist Go-Live — Jaga Komplek

Dokumen ini menjadi panduan **User Acceptance Testing (UAT)** end-to-end hingga **Go-Live** untuk aplikasi Jaga Komplek (Android & Web/PWA).

---

## 1. Persiapan & Reset Environment Uji

Sebelum memulai siklus UAT baru, reset database agar tidak ada sisa data uji sebelumnya:

```bash
# 1. Reset Supabase lokal + isi data contoh (Komplek Melati Asri)
./scripts/reset_testing.sh

# 2. Reset Supabase lokal TANPA seed (untuk uji onboarding Komplek Baru dari nol)
./scripts/reset_testing.sh --clean

# 3. (Opsional) Bersihkan cache build Flutter sekalian
./scripts/reset_testing.sh --with-flutter

# 4. Reset TOTAL staging (database + Storage + akun Auth), hanya staging
bash tool/reset/reset_staging.sh --dry-run   # cek isi dulu
bash tool/reset/reset_staging.sh --seed      # hapus semua lalu isi data contoh
```

> **Peringatan:** Script staging menolak proyek produksi dan meminta konfirmasi dua kali. Panduan lengkap: [panduan-reset-staging.md](panduan-reset-staging.md).

---

## 2. Skenario UAT End-to-End

### A. Alur Pengurus (Ketua, Bendahara, Koordinator Keamanan)

| ID | Skenario | Langkah Uji | Hasil yang Diharapkan | Status |
|---|---|---|---|---|
| UAT-P01 | Buat Komplek Baru (Dari Nol) | Buka app -> Pilih **Buat Komplek Baru** -> Isi nama komplek, alamat, blok/nomor rumah, rekening kas, dan tarif iuran -> Simpan | Komplek terbentuk, kode gabung & QR aktif, `is_setup_locked` bisa dikunci saat siap | [ ] |
| UAT-P02 | Approval Warga Baru | Warga daftar -> Pengurus buka **Warga & Tagihan** -> Tab **Pendaftaran** -> Setujui / Tolak dengan alasan | Status warga berubah; jika ditolak, alasan tampil di layar warga | [ ] |
| UAT-P03 | Verifikasi Bukti Transfer | Warga kirim bukti -> Bendahara buka **Pusat Tindakan** -> **Terima** atau **Tolak** (dengan alasan) | Jika diterima: tagihan jadi **Lunas**, saldo kas bertambah. Jika ditolak: tagihan kembali **Belum bayar** | [ ] |
| UAT-P04 | Manajemen Kas & Tutup Buku | Catat pemasukan lain -> Catat pengeluaran (uji approval bendahara/ketua) -> Transfer antar rekening -> Tutup buku bulanan | Saldo kas akurat, mutasi tercatat di server, log audit terisi | [ ] |
| UAT-P05 | Manajemen Satpam & Jadwal | Tambah satpam -> Atur gaji & mode HP (Pribadi / HP Pos) -> Generate PIN baru -> Atur jadwal shift | PIN baru tampil di dialog, jadwal shift tersinkron ke layar satpam | [ ] |
| UAT-P06 | Analitik Satpam & Keputusan Sanggah | Buka **Analitik Satpam** -> Filter per satpam (`FilterChip`) -> Ubah mode `Plan / Real / Bandingkan` -> Buka rincian harian -> Putuskan sanggahan ronde & aktivitas tambahan | `FilterChip` terpilih teksnya putih/kontras, rincian harian tidak terpotong, keputusan tersimpan | [ ] |
| UAT-P07 | Bendahara berganti dengan selisih Rp50.000 | Bendahara lama: **Pengaturan** -> **Serah terima jabatan** -> **Serahkan Bendahara** -> pilih warga -> Kirim. Penerus: Beranda -> **Terima** -> **Daftarkan rekening penerima**. Bendahara lama: **Catat pemindahan** tiap rekening dengan foto bukti. Penerus: **Konfirmasi diterima** dengan jumlah kurang Rp50.000. Bendahara lama: **Jelaskan selisih**. Penerus: **Selesaikan serah terima** | Status bergerak sampai **Selesai**; rekening lama nonaktif dan warga melihat rekening baru di layar Bayar; selisih tercatat sebagai pengeluaran "Selisih Serah Terima"; warga menerima pengumuman | [ ] |
| UAT-P08 | Koordinator keamanan berganti tanpa uang | Koordinator: **Serahkan Koordinator Keamanan** -> pilih warga. Penerus: **Terima** | Jabatan langsung berpindah saat diterima; penerus masuk mode pengurus setelah data dimuat ulang; koordinator lama kembali jadi warga | [ ] |
| UAT-P09 | Ketua berganti | Ketua: **Serahkan Ketua** -> pilih warga -> penerus menerima -> selesaikan | Komplek tetap punya ketua di setiap langkah; ketua lama tidak bisa **Mundur** sebelum serah terima (pesan "Komplek tidak boleh tanpa ketua") | [ ] |
| UAT-P10 | Penerus menolak, lalu kedaluwarsa | Kirim tawaran -> penerus **Tolak** dengan alasan. Kirim tawaran baru dan biarkan 7 hari | Pengurus lama melihat **Ditolak** beserta alasan; tawaran kedua menjadi **Kedaluwarsa**; jabatan tidak berpindah | [ ] |
| UAT-P11 | Batal setelah saldo berpindah | Setelah penerus mengonfirmasi saldo bank, pengurus lama mencoba **Batalkan** | Tombol batal hilang; bila dipanggil, server menolak (`BALANCE_MOVED`) | [ ] |
| UAT-P12 | Mode pengurus dulu — catat transfer WA + cek tampilan warga & pembatalan 24 jam | Pengurus buka **Keuangan** -> **Catat Transfer / Tunai Warga** (atau **Detail Rumah** `P04` -> **Catat pembayaran**) -> pilih rumah warga (uji juga rumah belum punya akun & rumah sendiri `SELF_HOUSE`), pilih **Transfer Bank (via WA)**, rekening tujuan, 1–2 bulan tagihan, unggah foto bukti WA atau isi nomor referensi (`KP-1`), simpan lalu pakai **Simpan & Catat Berikutnya** untuk rumah ke-2. Login sebagai warga terkait -> cek **Beranda (W01)**, **Tagihan (W02)**, **Riwayat (W08)**, & **Status Semua Rumah (W11)**. Uji pula **Batalkan pencatatan** (`<24 jam`) vs **Ajukan Pembatalan (`>24 jam`, AB-26)** | Rumah sendiri terkunci `SELF_HOUSE` (+ pintasan undang pengurus kedua bila baru 1 pengurus); tanpa foto & ref tombol simpan nonaktif (`KP-1`); saldo rekening bank tujuan bertambah tepat; di layar warga langsung tampil **Lunas** / **Bayar sebagian**, badge *"Dicatat oleh [Pengurus] · Transfer via WhatsApp"*, nomor kuitansi `TRF-MNL-...`, & tombol **Lihat bukti transfer**; pembatalan `<24 jam` langsung membalikkan saldo & status tagihan, sedangkan `>24 jam` masuk antrean Persetujuan Keuangan `AB-26` | [ ] |
| UAT-P13 | Migrasi komplek lama dari rekap WA (ala "All of Warga GU") | **Persiapan** -> **Tunggakan lama** -> **Atur bulan mulai** (mis. Jan 2027, nominal Rp150.000, batas sanggah) -> **Tempel daftar dari WhatsApp** (`A3 ❌ Des`, `C4 ❌ Agu Sep Okt Nov Des`, `A12 ❌ Nov`) -> pilih rumah untuk baris kuning -> **Masukkan ke grid** -> ketuk/ tekan lama sel untuk nominal beda -> **Simpan tunggakan**. Ulangi lewat **Impor Excel** dengan kolom *Bulan Menunggak*/*Total Gelondongan*/*Bulan Lunas Di Muka* | Baris ambigu/tidak dikenal berwarna kuning dan tidak tersimpan sebelum dipilih; bulan ≥ bulan mulai ditolak (`LEGACY_MONTH_NOT_PAST`); ringkasan rumah·bulan·nominal sesuai; Kartu Kesiapan *Tunggakan lama* tercentang; **Salin Rekap WA** di `P04` tab *Belum bayar* tanpa nominal Rupiah | [ ] |
| UAT-P14 | Sanggahan warga, kunci data awal, & koreksi pasca-kunci | Warga menyanggah satu bulan lama -> pengurus melihat **Sanggahan data awal** di Keuangan/Verifikasi -> coba **Kunci data awal** (ditolak `PENDING_LEGACY_DISPUTES`) -> **Setujui (bebaskan)** -> kunci -> di `P04` **Riwayat & tunggakan lama** pilih **Bebaskan/Ubah nominal** | Sanggahan rumah sendiri tidak bisa diputuskan; setelah kunci bulan mulai tidak bisa diubah dan koreksi masuk **Persetujuan Keuangan** (lencana *Koreksi tunggakan lama*) bila ada pengurus inti kedua, atau ditolak `SECOND_OFFICER_REQUIRED` | [ ] |
| UAT-P15 | Keadilan jadwal satpam | **Pengurus** -> **Satpam** -> **Terbitkan Jadwal** -> atur urutan giliran -> **Buat & terbitkan jadwal** untuk bulan ini, lalu untuk bulan depan. Hitung shift, malam, dan akhir pekan tiap satpam | Selisih antar satpam paling banyak 2 shift per bulan; satpam yang bulan lalu lebih banyak malam mendapat lebih sedikit; tidak ada yang jaga dua shift beruntun, juga di pergantian bulan; tertulis **Jadwal sekarang terbit sampai ...** | [ ] |
| UAT-P16 | Peringatan jadwal habis | Terbitkan jadwal yang berakhir 3 hari lagi, tunggu jam 09.00 WIB | Ketua dan koordinator keamanan mendapat notifikasi **Jadwal satpam hampir habis**; ketuk membuka halaman Terbitkan Jadwal | [ ] |
| UAT-P17 | Perbaiki data yang salah | **Kesiapan komplek** -> **Info komplek**: ubah satu nomor, hapus satu link. **Titik patroli**: hapus satu titik. **Rekening**: nonaktifkan rekening bersaldo 0 | Perubahan langsung terlihat di HP warga dan satpam; rekening bersaldo atau rekening terakhir ditolak dengan alasan | [ ] |
| UAT-P18 | Cocokkan mutasi bank | **Verifikasi** -> tempel `150123;IPL A12` untuk rekening yang dipakai warga -> impor dua kali | Hanya bukti rumah A-12 yang bertanda cocok; impor kedua ditolak karena barisnya sudah pernah diimpor | [ ] |
| UAT-P19 | Pengeluaran salah catat yang menunggu persetujuan | Bendahara catat pengeluaran di atas batas dua persetujuan -> ketuk **Batalkan** dan isi alasan. Catat lagi, lalu ketua ketuk **Tolak** dan isi alasan -> tutup buku bulan itu | Pengeluaran hilang dari daftar kedua HP, saldo kas tidak berkurang, alasan ada di Riwayat perubahan, tutup buku tidak lagi tertahan | [ ] |
| UAT-P20 | Iuran rumah kosong | **Rumah & warga** -> buka satu rumah -> **Kosong** -> pilih **Bebas iuran**, **Keamanan saja**, atau **Penuh** -> Simpan -> disetujui pengurus lain. Ulangi dengan status **Dihuni** | Tanpa persetujuan pengurus lain status belum berubah; tagihan bulan depan mengikuti pilihan, tagihan sampai bulan ini tetap ada; saat dihuni lagi tagihan kembali penuh | [ ] |
| UAT-P21 | Penyewa didaftarkan pemilik | Pemilik rumah mendaftarkan penyewa -> pengurus **Setujui** -> penyewa mendaftar sendiri dengan kode komplek dan nomor HP yang sama | Persetujuan berhasil walau penyewa belum punya akun; pemilik mendapat kabar berisi kode komplek; tanggal akhir sewa ikut terbawa | [ ] |
| UAT-P22 | Keluarkan warga yang pindah | **Rumah & warga** -> buka satu rumah -> **Keluarkan** di samping nama penghuni -> isi alasan. Coba juga untuk diri sendiri | Warga mendapat notifikasi dan melihat alasannya, lalu bisa mendaftar lagi; tagihan dan riwayat bayar rumah tidak berubah; mengeluarkan diri sendiri ditolak | [ ] |

### B. Alur Warga

| ID | Skenario | Langkah Uji | Hasil yang Diharapkan | Status |
|---|---|---|---|---|
| UAT-W01 | Gabung Komplek & Onboarding | Masukkan kode komplek / scan QR -> Isi nomor rumah & data diri -> Tunggu persetujuan pengurus | Notifikasi pendaftaran masuk diterima dan status menunggu tampil jelas; setelah disetujui langsung masuk Beranda Warga, juga saat link undangan lama dibuka lagi | [ ] |
| UAT-W02 | Bayar Iuran Pertama Kali | Buka **Tagihan** -> Pilih bulan **Belum bayar** -> Tap **Bayar sekarang** -> Unggah bukti transfer -> Tap **Kirim bukti** | Tagihan berubah menjadi **Menunggu** (`pendingVerification`) | [ ] |
| UAT-W03 | Cegah Kirim Ulang Saat "Menunggu" | Buka bulan yang berstatus **Menunggu** di **Tagihan** -> Cek tombol aksi bawah | Tombol **Bayar sekarang** tidak muncul; tidak bisa mengirim ulang untuk bulan yang sama | [ ] |
| UAT-W04 | Batas Maksimal 3x Perbaikan & Dialog Konfirmasi | Bendahara menolak bukti (ke-1, ke-2, ke-3) -> Warga kirim ulang perbaikan | Muncul **dialog konfirmasi** (`Konfirmasi Perbaikan Bukti (ke-X/3)`); setelah 3x ditolak, pengiriman ke-4 diblokir UI & server (`REVISION_LIMIT_REACHED`) dengan pesan hubungi pengurus | [ ] |
| UAT-W05 | Sanggah Penolakan | Pada riwayat pembayaran berstatus **Ditolak**, tap **Sanggah** -> Isi alasan -> Kirim | Sanggahan tercatat dan muncul di antrean pengurus | [ ] |
| UAT-W06 | Kendaraan, Keluhan, Tamu & Rumah Kosong | Tambah/hapus kendaraan -> Kirim keluhan berfoto -> Lapor tamu/rumah kosong -> Cek setelah refresh/login ulang | Semua data tersinkron ke server Supabase dan tetap ada setelah reload | [ ] |
| UAT-W08 | Tunggakan lintas tahun & sanggah | Rumah dengan tunggakan 2026 yang sudah melunasi Jan 2027 buka **Beranda** -> **Tagihan** (tab 2026 berlencana angka) -> bulan *Pra-aplikasi* -> **Sudah bayar? Sanggah** -> isi keterangan -> **Bayar** -> chip **Lunasi tunggakan lama (N bln)** | Beranda tidak hijau dan tetap ada tombol **Bayar sekarang** ("… lunas · Masih ada N bln tunggakan sebelumnya"); banner *Periksa catatan* selama masa sanggah; status *Sanggahan sedang diperiksa*; memilih bulan baru sambil melompati bulan lama memunculkan peringatan; >24 bulan terpecah otomatis dengan info sisa bulan | [ ] |
| UAT-W09 | Matriks Tahunan read-only | **Status Semua Rumah** -> **Matriks Tahunan** -> ganti tahun, filter blok, cari nomor rumah di HP 360 dp | 12 bulan muat satu layar tanpa geser samping, rumah sendiri berbingkai, legenda ikon lengkap, **tidak ada nominal Rupiah** | [ ] |
| UAT-W07 | Ganti Tema & Bahasa | Buka **Profil** -> Ganti tema (*Kawung*, *Hijau*, *Buku Kas*, *Papan Pos*, *Ceria*) dan bahasa (*Indonesia*, *Jawa*, *Sunda*, *Betawi*, *English*) | Semua teks tombol, chip, dan ikon tetap kontras dan terbaca | [ ] |
| UAT-W10 | Pengaturan notifikasi | Buka **Profil** -> **Notifikasi** -> matikan **Pengingat iuran bulanan** dan **Pengumuman pengurus komplek** -> pengurus mengirim pengumuman | HP warga itu tidak berbunyi, pengumuman tetap terbaca di aplikasi; alarm darurat dan hasil verifikasi pembayaran tetap masuk | [ ] |
| UAT-W14 | SOS berdering | Pasang rilis Android terbaru dan izinkan notifikasi di HP Pos, HP satpam, HP pengurus, dan HP warga lain. Kunci semua layar. Dari HP warga, tekan tombol SOS | HP Pos, satpam, dan pengurus berdering dengan nada alarm sampai notifikasinya diketuk, digeser, alarmnya ditutup, atau lewat 5 menit. HP warga lain berbunyi sekali dengan "SOS dari rumah …". HP penekan tidak berbunyi | [ ] |
| UAT-W11 | Info komplek | Buka **Info komplek** -> ketuk CCTV, grup warga, dan nomor penting | Link terbuka dan aplikasi telepon terbuka; bila tidak bisa, alamat atau nomornya disalin dan ada pesannya | [ ] |
| UAT-W12 | Pengumuman di beranda | Pengurus: **Keluhan & pengumuman** -> **Pengumuman** -> isi judul dan isi -> **Tambah waktu acara** -> pilih satu blok -> **Terbitkan pengumuman**. Pakai akun warga lain di HP lain, karena pembuatnya sendiri tidak dikirimi notifikasi | HP warga blok itu berbunyi dan notifikasinya memuat hari serta jam; warga blok lain tidak menerima dan tidak melihatnya. Pengumuman tampil di Beranda dengan tanda **Baru**; setelah dibuka bertanda **Dibaca** dan tetap begitu setelah aplikasi dibuka ulang; hilang dari Beranda setelah jamnya lewat | [ ] |
| UAT-W13 | Ubah dan hapus pengumuman | Pengurus: **Keluhan & pengumuman** -> **Pengumuman** -> **Ubah** di pengumuman yang sudah terbit -> perbaiki isi -> **Simpan perubahan**. Ulangi dengan **Beri tahu warga lagi** menyala, lalu coba tambah nomor rekening. Terakhir **Hapus** | Perbaikan biasa tampil di warga tanpa notifikasi. Dengan **Beri tahu warga lagi**, HP warga berbunyi dan pengumuman kembali bertanda Baru. Teks dengan nomor rekening baru tampil setelah pengurus lain menyetujui. Yang dihapus hilang dari beranda warga. | [ ] |

### C. Alur Satpam

| ID | Skenario | Langkah Uji | Hasil yang Diharapkan | Status |
|---|---|---|---|---|
| UAT-S01 | Masuk Shift (HP Pos & HP Pribadi) | Pilih satpam -> Masukkan PIN 6 digit -> Ambil selfie -> Validasi GPS pos | Shift aktif, check-in tercatat di server | [ ] |
| UAT-S04 | Titik absen satpam | Pengurus: **Pengurus** -> **Satpam** -> **Aturan absen satpam** -> simpan lokasi di pos. Satpam: coba Mulai shift dari rumah, lalu di pos. Hapus titik, coba lagi | Dari rumah ditolak dengan jarak yang jelas, di pos diterima, setelah titik dihapus tidak wajib lagi | [ ] |
| UAT-S05 | Izin absen saat GPS gagal | Titik sudah diatur, matikan GPS HP satpam -> Mulai shift -> **Minta izin pengurus** -> pengurus menekan **Izinkan sekali** -> Mulai shift | Izin muncul di beranda pengurus, absen diterima sekali, tercatat di Riwayat lokasi absen | [ ] |
| UAT-S06 | Lokasi palsu | Nyalakan aplikasi Fake GPS (Android) tepat di titik pos -> Mulai shift | Ditolak, pengurus mendapat kabar, tidak ada tombol minta izin | [ ] |
| UAT-S07 | Selfie asli | Foto tembok saat selfie; lalu selfie, tunggu 11 menit, tekan Mulai shift; lalu selfie, ganti nama satpam | Wajah diminta terlihat; selfie lama diminta ulang; ganti nama menghapus selfie | [ ] |
| UAT-S08 | Jam HP diubah | Majukan jam HP 3 jam, lalu masuk shift dan kirim foto patroli | Catatan jam HP salah muncul, jam masuk di pengurus sama dengan jam sebenarnya; foto patroli diterima | [ ] |
| UAT-S09 | Tombol nyala/mati aturan absen | Pengurus mematikan **Wajib di titik absen**, satpam absen dari luar titik; nyalakan lagi, coba lagi. Ulangi untuk **Periksa keaslian selfie** | Saat mati absen diterima, saat menyala ditolak lagi, titik tidak hilang, pengurus lain mendapat kabar | [ ] |
| UAT-S02 | Patroli & Mode Offline | Matikan internet -> Ambil foto titik patroli -> Nyalakan internet -> Tunggu/tap sinkron | Antrean offline (`SyncQueue`) naik saat offline dan otomatis tersinkron ke server saat online | [ ] |
| UAT-S03 | Sanggah Ronde & Aktivitas Tambahan | Ajukan sanggah ronde terlewat -> Ajukan aktivitas tambahan -> Akhiri shift dengan dialog konfirmasi | Data masuk ke antrean koordinator untuk persetujuan | [ ] |

---

## 3. Skenario Uji Tampilan, Orientasi & PWA

| ID | Aspek Uji | Cara Uji | Kriteria Lulus | Status |
|---|---|---|---|---|
| UAT-UI01 | Mode Portrait & Landscape (HP) | Putar layar HP (portrait `390x844` & landscape `844x390`) pada halaman Tagihan, Bayar, Profil, Analitik Satpam, serta saat membuka `AlertDialog` & `BottomSheet` dengan keyboard aktif | Tidak ada `RenderFlex overflow`, teks tidak terpotong, dialog bisa di-scroll | [ ] |
| UAT-UI02 | PWA Offline-Font (`--no-web-resources-cdn`) | Build web dengan `flutter build web --release --no-web-resources-cdn` dan buka di Chrome/Safari mobile | Semua teks tombol (`OutlinedButton`, `TextButton`, `FilledButton`, `FilterChip`, `ChoiceChip`, `SegmentedButton`) tampil jelas tanpa teks kosong | [ ] |
| UAT-UI03 | Kontras State Terpilih | Cek seluruh chip terpilih, tab aktif, tombol navigasi bawah, dan kartu KPI di 3 tema | Teks terpilih selalu kontras (`onPrimary` di latar `primary`) | [ ] |

---

## 4. Checklist Go-Live

1. **Kualitas Kode & Pengujian Otomatis**
   - [ ] `dart format --output=none --set-exit-if-changed .` lulus (0 perubahan).
   - [ ] `flutter analyze` lulus (`No issues found!`).
   - [ ] `flutter test` seluruh unit & widget test lulus.
   - [ ] CI GitHub Actions (`Secret Scan`, `Verify Supabase Migrations`, `pgTAP Tests` `01`–`12`, `Type-check Edge Functions`, `Format, Analyze, Test & Build`) hijau semua.
2. **Database & Backend (Supabase)**
   - [ ] Seluruh migrasi `0001`–`0144` sudah ter-apply di project Supabase produksi (`supabase db push`).
   - [ ] Edge Functions (`firebase-exchange`, `send-push`, `delete-account`, dll.) ter-deploy dan secret terkonfigurasi.
   - [ ] Realtime publication (`0030`) aktif dan RLS sudah diverifikasi.
3. **Aplikasi Client (Android & PWA)**
   - [ ] Release Android App Bundle (`flutter build appbundle --flavor prod`) bebas flag demo/trial dan diuji di HP fisik.
   - [ ] Release PWA ter-deploy ke Cloudflare Pages tanpa error konsol dan lulus smoke test login + bayar + patroli.
   - [ ] Backup database sebelum rilis tersedia (Actions → **Daily Backup & Keep-Alive** hijau dan berkasnya ada di Artifacts) dan pemulihan pernah dicoba ke proyek kosong. Lihat [panduan backup](panduan-backup-dan-pulihkan.md).

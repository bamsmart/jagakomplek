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

---

## Lapis 2 & Lapis 3 — Sanitasi Mendalam & Kesiapan Pra-Backend

Tanggal: 8 Des 2026 · Fokus: edge case lintas komplek, performa HP RAM 2–3 GB, validasi form, UX intuitif, dan fondasi sebelum integrasi Database (Supabase/Firebase), Google Auth, Google Drive Backup, & Cloud Storage.

### A. Edge Case & Integritas Data (Lapis 2–3)

| # | Temuan | Status |
|---|--------|--------|
| 32 | `RupiahFormatter.formatCompact(10000000)` menampilkan `'1 jt'` karena regex memangkas nol angka bulat. | ✅ diperbaiki (`10 jt`, `100 jt`, `7,2 jt`) |
| 33 | `BillingMonth.fromDateTime(repo.nowWib)` menggeser +7 jam dua kali → periode lompat ke bulan depan jam 17.00–23.59 WIB di akhir bulan. | ✅ diganti `BillingMonth.fromWib` di seluruh `lib/` + validasi bulan 1–12 di `fromIso` |
| 34 | Pembayaran tunai pengurus (`recordCashPaymentByCommittee`) tidak mengurangi `creditBalanceIdr` → saldo titipan tak habis-habis. | ✅ diperbaiki |
| 35 | Foto bukti nyata tanpa teks OCR mendaur ulang nomor referensi demo `'4482910'` & status OCR `'Gagal'` tidak ditandai mencurigakan. | ✅ diperbaiki di `submitPayment` & `BillingEngine` |
| 36 | Penolakan pembayaran mengembalikan semua tagihan bulan tsb termasuk yang sudah `paid`/`exempt`; indeks status rumah menganggap `exempt` sebagai `unpaid`. | ✅ diperbaiki |
| 37 | Data demo hardcoded bocor ke komplek baru (`prepaidFutureDuesIdr: 400000`, laporan tahunan `2026` & `Rp86.400.000`, judul `Rating satpam November`, kalender `2026/2027`, `Pak Darto`, `0812-0000-1111`, jadwal `Desember`). | ✅ seluruhnya dihitung dinamis dari state repository & jam WIB |
| 38 | Warga non-pengurus di Web/PWA bisa mengetik URL `/pengurus` atau `/satpam` langsung; akun demo muncul di luar mode demo. | ✅ ditambah `AppRouteGuard` (aktif saat produksi `!isDemoMode`) + gate akun demo di `LoginView` |
| 39 | `submitGuardRatings` gagal menyimpan rating di komplek baru tanpa seed rating; CSV rumah tidak mendeteksi duplikat ternormalisasi (`A-1` vs `A-01`). | ✅ diperbaiki |
| 40 | `ScheduleAndPatrolEngine` menerima shift bertumpuk (`gap < 0`); `GeoMath` bisa `NaN` di koordinat antipodal; `ImageHasher` lempar `FormatException` pada string non-hex. | ✅ diperbaiki |

### B. Performa HP Murah, Memory Safety, & Native Android (Lapis 2–3)

| # | Temuan | Status |
|---|--------|--------|
| 41 | `AppSurfaceCard` memakai `AnimatedContainer` di setiap kartu (alokasi `State` + `AnimationController` per kartu di list). | ✅ diganti `DecoratedBox` tanpa overhead animasi implisit |
| 42 | `AppFadeSlideIn` menahan `FadeTransition` + `RepaintBoundary` permanen setelah animasi selesai. | ✅ dilepas otomatis saat animasi selesai (`_settled`) |
| 43 | `showAppModalBottomSheet` memakai `MediaQuery.of(...)` penuh; `ImageCache` default Flutter (100 MB) terlalu boros untuk HP RAM 2 GB. | ✅ ganti `viewInsetsOf`/`sizeOf` + batas `ImageCache` 80 item / 32 MB di `main.dart` |
| 44 | Kebocoran `TextEditingController` pada 15+ dialog, `AppNavigationController` internal saat pindah sesi, serta `textRecognizer` di `MainActivity.kt` yang terinisialisasi saat `onDestroy()`. | ✅ semua controller di-dispose via `.whenComplete(...)`, `MainActivity.kt` pakai `@Volatile` + `finally` cleanup & EXIF penuh |

### C. Validasi Form & UX Intuitif (Lapis 2–3)

| # | Temuan | Status |
|---|--------|--------|
| 45 | Tombol **Tolak** pembayaran di Panel Pengurus langsung menolak dalam 1 ketukan tanpa konfirmasi & selalu memakai 1 alasan baku. | ✅ dialog konfirmasi penolakan dengan chip alasan cepat + catatan opsional |
| 46 | Keyboard virtual tidak otomatis tertutup saat tap area kosong / drag scroll; skala font lansia (150–200%) berisiko membuat chip/kartu overflow. | ✅ global tap-to-unfocus, `keyboardDismissBehavior: onDrag`, & `MediaQuery.withClampedTextScaling(0.9..1.35)` |
| 47 | Form `JoinWithCodeView`, `LeaveSwapView`, & `GateOperationsView` masih `TextField` mentah tanpa validasi inline / umpan balik kosong; layar kosong (keluhan, tugas satpam, riwayat bayar, rating) tampil polos. | ✅ validasi inline `Form` + `AppEmptyState` konsisten |
| 48 | Double-tap pada tombol kamera patroli & OCR bukti transfer, serta multi-touch pada tombol darurat 2 detik (`HoldEmergencyButton`). | ✅ guard `_isCapturing`/`_isScanning` & pelacakan `_activePointerId` |

### D. Celah Wajib Ditutup Saat Menyambung Backend (Database / Firebase / Google Auth / Drive / Storage)

1. **Idempotensi & Anti-Duplikasi Offline**: Gunakan [`IdempotencyKeyGenerator`](../lib/core/utils/idempotency_key.dart) sebagai `client_idempotency_key` (`UNIQUE` di DB) untuk setiap `submitPayment`, `capturePatrolPhoto`, `recordExpense`, dan `submitComplaint` agar retry jaringan lemah tidak pernah menggandakan transaksi.
2. **Isolasi Multi-Tenant (`complex_id`) & Server-Side Authority**:
   - Semua query & RLS/Security Rules wajib memfilter `complex_id` dari klaim JWT/membership server, **bukan** percaya payload klien.
   - Timestamp resmi (`submitted_at`, `captured_at_server`, `verified_at`), nomor kuitansi, dan saldo kas wajib dihitung/divalidasi di sisi server (RPC/Cloud Function/trigger) untuk mencegah manipulasi jam HP.
3. **Auth & Keamanan PIN Satpam**:
   - Migrasi `PinAuthService` dari SHA-256 + memori lokal ke **Argon2id/bcrypt/PBKDF2 + per-guard salt** di server dengan rate-limiting & lockout persisten di DB (bukan hilang saat reinstall/clear storage).
   - Aktifkan **Firebase App Check** (Play Integrity di Android, reCAPTCHA Enterprise di Web) + binding token Google Sign-In ke `auth.uid`.
4. **Media Storage & Retensi Foto (Cloud Storage + Google Drive Backup)**:
   - Jangan pernah simpan `Uint8List` foto mentah di dokumen DB/Firestore atau `SharedPreferences`: antrean offline wajib menyimpan **path file lokal** (di `ApplicationSupportDirectory`, bukan `cacheDir` yang bisa dihapus OS sewaktu-waktu!) lalu upload via **signed URL** ke bucket privat (`complexes/{complexId}/patrol/...` dan `payments/...`) dengan lifecycle rule otomatis (mis. kompres/arsip ke Google Drive bulanan & hapus raw > 90 hari agar tetap di free tier).
   - Validasi MIME type + batas ukuran file (`<= 500 KB` bukti transfer, `<= 200 KB` foto patroli) di Storage Rules.
5. **Dekoupling Repository & Rebuilds**:
   - Pecah `KomplekRepository` (5.000+ baris) menjadi 4 repository asinkron (`BillingRepository`, `PatrolScheduleRepository`, `FinanceRepository`, `CommunityRepository`) dengan `Stream`/pagination (cursor limit 30 baris per halaman untuk riwayat transaksi, log audit, dan daftar rumah > 200 unit).
   - Pindahkan `ImageHasher.computeSignatures` ke `compute()` (isolate) begitu metode repository berubah menjadi `Future<AppResult<T>>`.
6. **Upload Foto Web/PWA (iPhone/Safari)** & **Backup Otomatis**:
   - Implementasikan fallback `file_picker` / `<input type="file" accept="image/*" capture="environment">` pada `DeviceMediaOcrService` untuk Web/PWA.
   - Jadwalkan backup CSV/JSON + PDF laporan bulanan ke Google Drive melalui Service Account / OAuth refresh token di sisi server (Cloud Scheduler / Supabase Edge Function), bukan kredensial di aplikasi klien.


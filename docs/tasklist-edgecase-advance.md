# Tasklist Edge Case Lanjutan — Jaga Komplek

Baseline audit: branch `main` commit `fb5ddb4` (14 Des 2026, 19:44 WIB), migrasi terakhir `0057`.
Dokumen ini melanjutkan `tasklist-next.md` (ID K-, T-, S-, R-). Item di sini memakai ID baru supaya tidak tabrakan:

| Awalan | Arti |
|---|---|
| `KA-` | Kritis lanjutan (bug yang mengunci pengguna, celah data, salah uang) |
| `TA-` | Tinggi lanjutan (keandalan, performa, operasi produksi) |
| `SA-` | Sedang lanjutan (kualitas, i18n, aksesibilitas) |
| `D-01`…`D-08` | Poin desain 1–8 dari permintaan Bams |
| `F-09`…`F-11` | Fitur baru 9–11 dari permintaan Bams |

Catatan cara audit: semua temuan berasal dari membaca kode dan migrasi. Tidak ada test, build, atau migrasi yang dijalankan. Nomor baris mengacu ke commit `fb5ddb4`; kalau kode sudah bergeser, cari dengan nama fungsi yang disebut.

---

## 0. Aturan main untuk Gemini (baca dulu)

1. Kerjakan satu task per commit. Judul commit memakai ID task, contoh `KA-01: pulihkan alur warga menunggu persetujuan`.
2. Migrasi baru mulai dari `0058_...sql`. Jangan pernah mengubah migrasi lama yang sudah ter-deploy.
3. Setiap fungsi `SECURITY DEFINER` baru wajib:
   - `SET search_path = public, app, pg_temp`,
   - cek identitas dan peran di baris pertama,
   - `REVOKE ALL ... FROM PUBLIC, anon, authenticated;` lalu `GRANT EXECUTE` hanya ke peran yang memang perlu,
   - satu file pgTAP di `supabase/tests/` yang menguji jalur sukses, jalur ditolak, dan kasus batas.
4. Setiap policy RLS baru memakai pola initPlan: `complex_id = (SELECT app.current_user_complex_id())`, bukan memanggil fungsi langsung per baris (lihat TA-01).
5. Setiap teks UI baru masuk ke `lib/l10n/app_*.arb` (id, en, jv, su, bew). Tidak boleh `Text('...')` literal baru.
6. Setiap input nominal memakai `RupiahInputFormatter` dan `RupiahFormatter.parse` (lihat D-01).
7. Setiap dialog atau sheet baru memakai helper standar dengan ikon X (lihat D-04).
8. Definition of Done tiap task: `flutter analyze` bersih, `flutter test` hijau, pgTAP hijau, kriteria penerimaan di task terpenuhi, dan tidak ada string demo yang muncul di mode cloud.
9. Urutan kerja yang disarankan: KA-01 → KA-02 → KA-03 → KA-04 → TA-01 → TA-02 → F-11 (karena mengubah gerbang peran yang dipakai F-09 dan F-10) → F-09 → F-10 → D-06/D-07/D-08 → D-05 → D-01…D-04 → sisanya.

### 0.1 Status `tasklist-next.md` di `main`

Migrasi `0048`–`0057` menunjukkan sebagian besar item K-, T-, S- dan R-01 sudah dikerjakan:

| Migrasi | Isi |
|---|---|
| 0048 | batas pengajuan ulang bukti bayar |
| 0049 | K-02, K-03, K-04 |
| 0050 | K-01, K-07, K-08 |
| 0051 | T-01, T-02, T-03 |
| 0052 | T-12, T-21, T-13, T-04 |
| 0053 | T-11 |
| 0054 | S-01, S-04, S-07 |
| 0055 | S-02, S-03, S-05 |
| 0056 | T-22, S-06, R-01 (`rpc_rate_limits`, `app.check_rate_limit`) |
| 0057 | perbaikan `create_complex` (kolom `complex_id` ambigu) |

Perbaikan K-01 di `0050` justru menimbulkan regresi baru yang mengunci warga yang masih menunggu persetujuan. Itu jadi KA-01, task pertama yang harus dikerjakan.

---

## 1. Ringkasan prioritas

| ID | Judul singkat | Prioritas | Area |
|---|---|---|---|
| KA-01 | Warga yang menunggu persetujuan terkunci setelah K-01 | Kritis | Auth, onboarding |
| KA-02 | Fungsi internal hanya dilindungi REVOKE lama, default privilege membuka fungsi baru | Kritis | Keamanan DB |
| KA-03 | `verify_payment_atomic`: tagihan Rp0 dan kelebihan bayar tidak tercatat benar | Kritis | Uang |
| KA-04 | Bukti bayar: URL dan hasil cek dari klien dipercaya begitu saja | Kritis | Keamanan, uang |
| KA-05 | "Catat bayar tunai" satu ketukan tanpa nominal dan tanpa konfirmasi | Kritis | Uang, UX |
| TA-01 | RLS memanggil fungsi per baris, indeks kurang | Tinggi | Performa |
| TA-02 | Setiap perubahan realtime memicu hidrasi penuh ±25 query | Tinggi | Performa, kuota |
| TA-03 | Tambah satpam + atur gaji tidak atomik | Tinggi | Integritas data |
| TA-04 | Rate limit: tabel tidak pernah dibersihkan, IP bisa dipalsukan | Tinggi | Keamanan |
| TA-05 | Form nyata terisi data demo | Tinggi | UX, data |
| TA-06 | Tidak ada pelaporan crash dan error | Tinggi | Observabilitas |
| TA-07 | Pipeline deploy: CLI tidak dipatok, push otomatis | Tinggi | Operasi |
| TA-08 | Terbitkan ulang jadwal menghapus pengganti yang sudah ditunjuk | Tinggi | Data jadwal |
| SA-01 | 199 teks UI masih literal, belum lewat l10n | Sedang | i18n |
| SA-02 | Belum ada dukungan ukuran huruf besar | Sedang | Aksesibilitas |
| SA-03 | Dependensi `intl: any` tidak dipatok | Sedang | Build |
| SA-04 | Sapaan "Pak" di pesan undangan satpam | Sedang | UX |
| SA-05 | Formatter rupiah: hapus di titik pemisah tidak berefek | Sedang | UX |
| SA-06 | Tes regresi hak akses fungsi | Sedang | Keamanan |
| D-01 … D-08 | Poin desain 1–8 | Tinggi/Sedang | UI |
| F-09 | PIN satpam bisa diatur pengurus | Tinggi | Fitur |
| F-10 | Titip rumah lengkap | Tinggi | Fitur |
| F-11 | Semua pengurus bisa mengatur semua fitur pengurus | Tinggi | Fitur, hak akses |

---

## 2. Kritis lanjutan

### KA-01 — Warga yang menunggu persetujuan terkunci (regresi K-01)

**Prioritas:** Kritis. Kerjakan pertama.

**Bukti:**
- `0050` mengubah `app.current_user_complex_id()` dan `app.current_app_user_id()` agar mensyaratkan `users.is_approved = TRUE`, dan menambah `app.current_pending_user_id()`.
- Fungsi yang dipakai warga saat masih menunggu tetap memakai fungsi lama:
  - `get_my_onboarding_state` (`0021:274`) memakai `current_app_user_id()` → mengembalikan kosong.
  - `resubmit_registration` (`0021:142`) memakai `current_user_complex_id()` → `COMPLEX_NOT_FOUND`.
  - `get_my_session_profile` (`0033:9`) → `has_active_complex = false`.
  - `upsert_push_token` (`0008:904`) → `NOT_SIGNED_IN`, jadi warga tidak pernah dapat notifikasi "pendaftaran disetujui".
  - Kalau warga mencoba daftar ulang, `submit_registration_v2` (`0021:35`) menolak dengan `REGISTRATION_PENDING`. Jalan buntu.
- Dart: `lib/.../app_session.dart:635` mengarahkan `!hasActiveComplex` ke `startChoice`, sehingga layar `wargaMenunggu` (`:821`) tidak pernah tercapai.
- Penolakan di `approve_registration` (`0050`) mengatur `users.is_active = FALSE` dan menghapus `user_active_complex`, sehingga warga yang ditolak juga tidak bisa membaca alasan penolakan dan tidak bisa mengajukan ulang.

**Perbaikan:**
1. Migrasi `0058_pending_registrant_flow.sql`:
   - Tambah `app.current_identity_user_id()` yang mengembalikan `users.id` dari `current_sub()` tanpa syarat persetujuan, hanya `is_active` (atau tanpa syarat apa pun untuk akun yang ditolak, lihat poin 3).
   - Tambah `app.current_registration_complex_id()` yang mengambil kompleks dari pendaftaran terbaru milik identitas itu (`pending`, `rejected`, atau `approved`).
   - Ganti `get_my_onboarding_state`, `resubmit_registration`, `upsert_push_token` agar memakai dua fungsi baru itu. Jangan melonggarkan fungsi lain yang membaca data kompleks.
   - `get_my_session_profile` mengembalikan field baru `registration_status` (`none|pending|rejected|approved`) dan `registration_complex_name`, tetap `has_active_complex=false` untuk yang belum disetujui.
   - `submit_registration_v2`: kalau ada pendaftaran `pending` milik identitas yang sama di kompleks yang sama, kembalikan pendaftaran itu (idempoten), bukan error. Kalau di kompleks lain, beri pilihan batalkan yang lama lewat RPC baru `cancel_my_registration(p_registration_id)`.
2. Penolakan: jangan set `users.is_active = FALSE`. Set status pendaftaran `rejected` dengan `rejection_note`, biarkan akun aktif tapi tanpa kompleks.
3. Dart `app_session.dart`: sebelum `!hasActiveComplex → startChoice`, cek `registration_status`. `pending → wargaMenunggu`, `rejected → layar alasan penolakan + tombol "Perbaiki dan kirim ulang"`.

**Kasus batas:**
- Warga menunggu, lalu pengurus menghapus rumahnya.
- Warga punya pendaftaran `pending` di dua kompleks.
- Token push didaftarkan saat `pending`, lalu disetujui: notifikasi harus sampai.
- Warga ditolak tiga kali: batas pengajuan ulang dari `0048` tetap berlaku.
- Warga yang ditolak tidak boleh bisa membaca data kompleks apa pun (pastikan fungsi lama tetap ketat).

**Kriteria penerimaan / tes:**
- pgTAP `pending_registrant_flow.test.sql`: identitas `pending` bisa memanggil `get_my_onboarding_state`, `resubmit_registration`, `upsert_push_token`; tidak bisa `SELECT` dari `bills`, `payments`, `houses` kompleks itu.
- pgTAP: setelah ditolak, `get_my_session_profile.registration_status = 'rejected'` dan alasan terbaca.
- Widget test: profil `pending` diarahkan ke `wargaMenunggu`, `rejected` ke layar penolakan.

---

### KA-02 — Fungsi internal bergantung pada REVOKE lama

**Bukti:**
- `verify_payment_atomic` (`0049:147`) tidak memeriksa peran sama sekali dan menerima `p_verifier_user_id` dari pemanggil. Saat ini aman hanya karena `0015` (daftar REVOKE sekitar baris 43–70) mencabut EXECUTE dari `authenticated`, dan `CREATE OR REPLACE` mempertahankan hak itu.
- Hal yang sama untuk `execute_atomic_shift_swap`, `claim_shift_offer`, `generate_monthly_bills`, dan semua `job_*`.
- `0015` juga mengatur default privilege yang memberi EXECUTE ke `authenticated` untuk fungsi baru. Artinya, kalau suatu hari fungsi ini di-`DROP` lalu dibuat ulang (misalnya karena ganti tanda tangan parameter), fungsi itu otomatis terbuka untuk semua pengguna yang login. Satu kesalahan migrasi cukup untuk membuat siapa pun bisa memverifikasi pembayaran.

**Perbaikan:**
1. Pindahkan fungsi internal ke schema `app` (tidak diekspos PostgREST) dan buat pembungkus `public.*` tipis yang memeriksa peran lalu memanggil versi `app.*`.
2. Tambahkan pengecekan peran di dalam `verify_payment_atomic` sendiri (pertahanan berlapis), dan ambil `verifier_user_id` dari `app.current_app_user_id()`, bukan parameter.
3. Ubah default privilege: `ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM authenticated, anon, PUBLIC;` lalu setiap RPC publik diberi `GRANT` eksplisit.
4. Lihat SA-06 untuk tes yang mengunci ini.

**Kasus batas:** fungsi dipanggil oleh `pg_cron` (peran `postgres`) tetap jalan; Edge Function dengan service role tetap jalan.

**Kriteria penerimaan:** daftar fungsi `public` yang bisa dieksekusi `authenticated` sama persis dengan allowlist di tes (SA-06).

---

### KA-03 — Verifikasi pembayaran: tagihan Rp0, kelebihan bayar, kurang bayar

**Bukti:** `verify_payment_atomic` (`0049:147`) dan `verify_payment_idempotent` (`0052:207`).
- Kalau `v_expected_total = 0` (semua tagihan terkait sudah lunas atau dibatalkan saat bukti diverifikasi), cabang setuju tetap mencatat pemasukan, sehingga uang tercatat dua kali atau tercatat tanpa tagihan.
- Kelebihan bayar tidak disimpan sebagai saldo kredit rumah, jadi uang lebih hilang dari pembukuan warga.
- Cabang kurang bayar perlu dicek: tagihan harus tetap `partial`, bukan `paid`.

**Perbaikan:**
1. Tabel `house_credits(id, complex_id, house_id, amount, source_payment_id, used_by_bill_id, created_at)` atau kolom saldo dengan buku besar.
2. Saat verifikasi:
   - `expected_total = 0` → tolak dengan `NOTHING_TO_PAY` dan tawarkan "simpan sebagai saldo" (butuh keputusan pengurus).
   - bayar > tagihan → selisih masuk `house_credits`.
   - bayar < tagihan → alokasi ke tagihan terlama, sisanya tetap `partial`.
3. `generate_monthly_bills` memakai saldo kredit lebih dulu saat membuat tagihan baru.
4. Semua angka dalam `BIGINT` rupiah, tanpa desimal.

**Kriteria penerimaan / tes pgTAP:** empat skenario (pas, lebih, kurang, nol) dengan saldo kas, tagihan, dan `house_credits` yang benar; verifikasi dua kali tidak menggandakan transaksi.

---

### KA-04 — Bukti bayar: data dari klien dipercaya

**Bukti:** `submit_payment_idempotent` (`0048`):
- `p_proof_check_verdict` dan skor dari klien disimpan begitu saja. Warga yang memodifikasi klien bisa mengirim verdict "cocok" untuk bukti palsu, dan pengurus melihat lencana hijau.
- `p_proof_url` hanya di-`trim`, tanpa cek awalan path. Warga bisa menunjuk ke file rumah lain atau URL luar.

**Perbaikan:**
1. Simpan verdict klien sebagai `client_hint` saja, tampilkan di UI sebagai "perkiraan aplikasi", bukan status terverifikasi.
2. Validasi `p_proof_url`: wajib path storage dengan awalan `{complex_id}/{house_id}/`, bucket yang benar, tanpa `..`, dan objeknya ada di `storage.objects` dengan `owner` = pemanggil.
3. Policy storage: unggah hanya ke folder rumah sendiri; baca hanya rumah sendiri dan pengurus.

**Kasus batas:** URL bertanda tangan kedaluwarsa, file dihapus setelah submit, unggah ulang dengan nama sama.

**Tes:** pgTAP menolak path rumah lain, URL `https://...` luar, dan path dengan `..`.

---

### KA-05 — "Catat bayar tunai" tanpa nominal dan konfirmasi

**Bukti:** `admin_residents_billing_views.dart:286`, tombol "Catat bayar tunai" langsung menandai lunas dalam satu ketukan, bersebelahan dengan tombol "Simpan". Salah pencet = uang tercatat masuk.

**Perbaikan:** buka dialog standar (D-04) berisi nominal (default sisa tagihan, `RupiahInputFormatter`), tanggal terima, penerima uang, catatan, dan tombol "Catat Rp 150.000 dari Rumah A-12". Sediakan "Batalkan pencatatan" dalam 24 jam dengan jejak audit.

**Tes:** widget test memastikan tidak ada RPC sebelum konfirmasi; pgTAP pencatatan tunai idempoten dengan `client_operation_id`.

---

## 3. Tinggi lanjutan

### TA-01 — RLS memanggil fungsi per baris, indeks kurang

**Bukti:** tidak ada satu pun policy yang membungkus fungsi dengan `(SELECT ...)`. Sekitar 104 baris policy memanggil `current_user_complex_id()` atau `has_committee_role(...)` langsung, sehingga dievaluasi per baris. `committee_terms` tidak punya indeks `(user_id, complex_id)`; `house_members` hanya punya `UNIQUE(house_id, user_id)` sehingga pencarian per `user_id` memindai tabel. Total hanya ±25 indeks.

**Perbaikan:** migrasi `0059_rls_initplan.sql`:
```sql
-- pola untuk setiap policy
ALTER POLICY bills_select ON bills
  USING (complex_id = (SELECT app.current_user_complex_id()));

CREATE INDEX IF NOT EXISTS committee_terms_user_complex_active_idx
  ON committee_terms (user_id, complex_id) WHERE is_active;
CREATE INDEX IF NOT EXISTS house_members_user_idx ON house_members (user_id);
-- tambah indeks complex_id (+ kolom tanggal/status yang sering difilter)
-- untuk bills, payments, transactions, attendance, patrol_logs, complaints,
-- notifications, house_watch_checks
```
Tandai fungsi helper `STABLE`.

**Kriteria penerimaan:** `EXPLAIN ANALYZE` `SELECT` 1.000 tagihan memperlihatkan `InitPlan` satu kali; waktu turun nyata (catat sebelum/sesudah di PR). Tes pgTAP isolasi antar kompleks tetap hijau.

---

### TA-02 — Hidrasi penuh pada setiap perubahan realtime

**Bukti:** `supabase_data_gateway.dart` `fetchComplexSnapshot` menjalankan ±25 query paralel (limit 30–1000). Realtime mendengarkan satu channel untuk `attendance`, `emergency_alerts`, `payments` ditambah `liveDataTables` (±19 tabel termasuk `bills`, `transactions`, `houses`). Setiap perubahan baris memicu hidrasi ulang semuanya (`app_session.dart:40` debounce 600 ms, `:866` jeda minimal 3 detik). Di komplek 300 rumah, satu satpam check-in membuat ratusan perangkat menarik ±25 query sekaligus. Ini membebani kuota Supabase dan baterai.

**Perbaikan bertahap:**
1. Peta tabel → bagian snapshot. Perubahan di `attendance` hanya menyegarkan bagian absensi.
2. Pakai payload realtime (`new`/`old`) untuk patch lokal kalau RLS mengizinkan; fetch ulang hanya baris itu.
3. Tambah kolom `updated_at` + RPC `get_changes_since(p_since)` untuk sinkron delta saat kembali online.
4. Batasi channel per peran: warga tidak perlu mendengar `attendance` semua satpam.
5. Jitter acak 0–2 detik sebelum fetch agar tidak serentak.

**Kriteria penerimaan:** satu check-in satpam menghasilkan paling banyak 1–2 query per klien, diukur dengan log jaringan di mode debug.

---

### TA-03 — Tambah satpam dan atur gaji tidak atomik

**Bukti:** `GuardSetupPanel._add` (`admin_onboarding_views.dart:1057`) memanggil `add_guard_quick` lalu `set_guard_rate` terpisah. Kalau panggilan kedua gagal (sinyal putus), satpam ada tanpa gaji, dan menekan "Tambah" lagi membuat satpam ganda.

**Perbaikan:** RPC `add_guard(p_name, p_phone, p_rate, p_pin_mode, p_pin, p_client_operation_id)` dalam satu transaksi, idempoten lewat `sync_queue_receipts`. Tolak nama + nomor HP yang sama di kompleks yang sama (`GUARD_EXISTS`) dengan tawaran membuka data yang sudah ada.

**Tes:** pgTAP panggil dua kali dengan `client_operation_id` sama → satu baris.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): selesai.** `0072_ta03_add_guard_atomic.sql` menambah `add_guard()`: satpam dan gajinya dalam satu transaksi (gaji ditolak = satpam batal), kunci operasi di kolom `guards.creation_op_id` (kirim ulang mengembalikan satpam yang sama tanpa PIN), nama + nomor HP yang sama dengan satpam aktif ditolak `GUARD_EXISTS`. Halaman Tambah satpam memakai RPC ini dan menyimpan kuncinya sampai berhasil. Tes: pgTAP `34_ta03_add_guard_test.sql` (8 cek). Belum: tawaran membuka data satpam yang sudah ada saat `GUARD_EXISTS` (sekarang hanya pesan).

---

### TA-04 — Rate limit: pembersihan dan IP palsu

**Bukti:** `0056`:
- `rpc_rate_limits` tidak pernah dibersihkan, tabel akan terus tumbuh.
- `lookup_complex_server` (`0056:85`) memakai bagian pertama `x-forwarded-for` untuk pemanggil tanpa login. Bagian paling kiri header ini bisa diisi sendiri oleh klien, jadi batas 20 per 5 menit bisa dilewati dengan mengganti header. Perlu dicek di gateway Supabase mana yang tepercaya.
- Akun Firebase anonim baru = `sub` baru = kuota baru.

**Perbaikan:**
1. Job `pg_cron` harian: `DELETE FROM rpc_rate_limits WHERE window_start < now() - interval '1 day'`.
2. Pakai IP paling kanan yang ditambahkan proxy tepercaya (atau `cf-connecting-ip` bila lewat Cloudflare), bukan yang paling kiri.
3. Tambah batas global per kode undangan (misalnya 200 per jam per `join_code` yang tidak ditemukan) untuk menahan enumerasi.
4. Panjang `join_code` minimal 8 karakter tanpa huruf mirip (0/O, 1/I).

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): sebagian besar selesai.** `0073_ta04_rate_limit_cleanup_and_ip.sql`: `app.client_ip()` memakai `cf-connecting-ip` atau entri paling kanan `x-forwarded-for`; `lookup_complex_server` dibatasi per akun dan per IP sekaligus (akun anonim baru tidak lagi berarti kuota baru), kode salah dibatasi 10 per jam per pemanggil; `app.job_cleanup_rate_limits()` menghapus baris lebih dari 1 hari, dijadwalkan 03.00 WIB bila pg_cron ada. Tes: pgTAP `35_ta04_rate_limit_test.sql` (7 cek), tes 20 disesuaikan. Catatan: perlu dicek di gateway Supabase produksi bahwa entri paling kanan memang IP klien. Belum: kode komplek 8 karakter (huruf mirip memang sudah tidak dipakai; mengganti panjang kode lama butuh keputusan Bams).

---

### TA-05 — Form nyata terisi data demo

**Bukti:** dialog iuran tambahan diisi `'Perbaikan Jalan Gang'` dan `50000` (`admin_residents_billing_views.dart:691-693`); teks CSV mutasi bank berisi contoh demo (sekitar `:680`).

**Perbaikan:** dalam mode cloud, semua field kosong dengan `hintText` contoh. Data contoh hanya di mode demo (`isDemoMode`). Tambah tes yang memindai `lib/ui` untuk literal angka/nama demo di `TextEditingController(text: ...)`.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): selesai.** Form iuran tambahan, mutasi bank, impor rumah, serah terima jabatan, dan kasbon satpam hanya terisi contoh di mode demo; di komplek nyata kosong dengan `hintText` contoh. Tes pemindai `test/ui/ta05_no_demo_prefill_test.dart` menolak `TextEditingController(text: ...)` berisi literal tanpa penjaga `isDemoMode` (kecuali default wajar yang didaftar).

---

### TA-06 — Tidak ada pelaporan crash dan error

**Bukti:** `pubspec.yaml` tidak memuat Crashlytics atau Sentry. Error RPC hanya muncul sebagai snackbar.

**Perbaikan:**
1. Android: Firebase Crashlytics (bagian dari Firebase, tanpa biaya per pemakaian). Pasang `FlutterError.onError` dan `PlatformDispatcher.instance.onError`.
2. Web/PWA: RPC `log_client_error(p_code, p_message, p_context jsonb)` ke tabel `client_errors` dengan rate limit, tanpa data pribadi (tanpa nomor HP, nama, PIN, URL bukti).
3. Kode error RPC (`FORBIDDEN`, `RATE_LIMITED`, dll.) dipetakan ke pesan ramah di satu tempat.
4. Halaman pengurus "Kesehatan aplikasi" sederhana: jumlah error 24 jam, antrean offline yang macet.

**Catatan biaya:** Sentry versi gratis ada batasnya; jangan aktifkan paket berbayar tanpa izin Bams.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): sebagian.** Ternyata sudah ada sebelumnya: tabel `client_errors` (`0007`), RPC `log_client_error` dengan batas 20 per jam (`0009`), `ClientErrorReporter` yang memasang `FlutterError.onError` dan `PlatformDispatcher.onError` dengan `SensitiveRedactor`, dan pemetaan kode error di `SupabaseErrorMapper`. Ditambah: `0074_ta06_client_errors_cleanup.sql` menghapus log lebih dari 30 hari (03.15 WIB bila pg_cron ada); tes pgTAP `36` (3 cek). Belum: Crashlytics Android (butuh konfigurasi native dan paket baru) dan halaman "Kesehatan aplikasi".

---

### TA-07 — Pipeline deploy

**Bukti:** `.github/workflows/deploy.yml` berjalan otomatis setelah CI sukses ke environment `staging`, menjalankan `supabase db push --remote --dry-run` lalu `--remote --yes`. Versi Supabase CLI `latest` (tidak dipatok).

**Perbaikan:** patok versi CLI; tambah langkah lint migrasi (`supabase db lint`) dan pgTAP sebelum push; production hanya lewat `workflow_dispatch` dengan reviewer wajib; simpan hasil dry-run sebagai artefak; cadangan (`pg_dump` skema+data) sebelum push ke production.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): sebagian.** `deploy.yml`: versi CLI dibaca dari variabel repo `SUPABASE_CLI_VERSION` (masih `latest` sampai variabel diisi); jalan manual menjalankan pgTAP dulu; hasil dry-run dan versi CLI disimpan sebagai artefak 14 hari; production menyimpan dump skema sebelum push. Production memang hanya lewat `workflow_dispatch`. Perlu Bams di pengaturan GitHub: isi `SUPABASE_CLI_VERSION` dan pasang reviewer wajib di environment `production`. Belum: `supabase db lint` dan dump data (data mengandalkan backup harian Supabase, tidak diunggah ke GitHub karena berisi data warga).

---

### TA-08 — Terbitkan ulang jadwal menghapus pengganti

**Bukti:** di kartu jadwal ada teks "pengganti yang pernah ditunjuk ikut diatur ulang". Pengurus yang hanya ingin menambah satu satpam tidak sadar semua tukar shift yang sudah disepakati hilang.

**Perbaikan:** saat terbit ulang, pertahankan tukar shift dan pengganti untuk tanggal yang slotnya tidak berubah. Tampilkan ringkasan sebelum menerbitkan: "3 tukar shift tetap, 1 batal karena slotnya dihapus". Kirim notifikasi ke satpam yang terdampak.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): sebagian besar selesai.** `0075_ta08_keep_swaps_on_republish.sql`: kolom `shift_assignments.planned_guard_id` diisi trigger setiap kali satpam slot diganti di luar penerbitan (tukar shift, ambil tawaran, tunjuk pengganti). `publish_shift_schedule` kini mempertahankan pengganti bila rencana slot tidak berubah dan penggantinya masih aktif; bila rencana berubah, pengganti batal dan dihitung. Hasil RPC menambah `kept_overrides` dan `cancelled_overrides` (juga di log audit). Tes: pgTAP `37_ta08_keep_swaps_test.sql` (9 cek). Belum: ringkasan sebelum menerbitkan di layar dan notifikasi khusus ke satpam yang penggantinya batal (saat ini satpam melihat jadwal berubah lewat tanda belum dikonfirmasi).

---

## 4. Sedang lanjutan

### SA-01 — Teks UI literal
199 pemakaian `Text('...')` di `lib/ui` belum lewat l10n (dibanding 444 yang sudah). Pindahkan ke `.arb`, tambah lint kustom atau tes pemindai yang gagal jika ada `Text('` literal baru di `lib/ui`.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): sebagian.** Tes `test/ui/sa01_text_literal_ratchet_test.dart` gagal bila jumlah `Text('...')` di `lib/ui` melewati 199, dan `multi_language_test` kini lolos penuh (label kas dan batal bayar sudah lewat l10n). Belum: memindahkan 199 teks lama ke `.arb`.

### SA-02 — Ukuran huruf besar
Tidak ada penanganan `textScaler`. Uji semua layar utama di skala 1,3 dan 2,0; hilangkan tinggi tetap pada tombol dan kartu; batasi skala maksimum di area padat (`MediaQuery.withClampedTextScaling(maxScaleFactor: 1.6)`). Pengguna utama banyak yang lansia.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): sebagian.** Ternyata sudah ada: `clampAppTextScaler` di `main.dart` membatasi skala huruf 0,9 sampai 1,35 untuk seluruh aplikasi. Belum: uji tiap layar utama di skala besar dan menghapus tinggi tetap.

### SA-03 — `intl: any`
Patok versi `intl` sesuai Flutter 3.38 agar build tidak berubah sendiri.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): selesai.** `intl: ^0.20.2`, sama dengan versi yang dipatok `flutter_localizations`; `pubspec.lock` tidak berubah.

### SA-04 — Sapaan "Pak"
`_linkMessage` di panel satpam menulis "Pak". Ganti netral: "Halo {nama}, ini tautan masuk Jaga Komplek untuk Anda."

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): selesai.** Pesan tautan satpam dan judul buat PIN tidak lagi memakai "Pak".

### SA-05 — Formatter rupiah dan backspace
Menghapus tepat di belakang titik pemisah ribuan tidak terlihat berefek. Perbaiki `RupiahInputFormatter`: kalau karakter yang dihapus adalah pemisah, hapus juga digit di depannya, dan jaga posisi kursor. Tambah unit test.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): selesai.** Backspace tepat di belakang titik menghapus digit di depannya, Delete tepat di depan titik menghapus digit di belakangnya, kursor tetap di tempat. 3 tes baru di `edge_case_guards_test.dart`.

### SA-06 — Tes regresi hak akses fungsi
pgTAP `function_privileges.test.sql`: ambil semua fungsi di schema `public` yang bisa dieksekusi `authenticated` dan `anon` (`has_function_privilege`), bandingkan dengan allowlist tertulis. Fungsi baru tanpa entri allowlist = tes gagal. Kunci KA-02.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): selesai.** Sudah ada sebagai `supabase/tests/24_function_privileges_test.sql`; setiap RPC baru di branch ini (F-09 sampai TA-08) ditambahkan ke allowlist.

---

## 5. Poin desain 1–8

### D-01 — Semua input nominal pakai formatter rupiah

**Hasil audit:**
Sudah memakai `RupiahInputFormatter`: `bills_and_payment_views.dart:2062`, `:2464`; `admin_onboarding_views.dart:876`, `:890`, `:1413`; `admin_residents_billing_views.dart:723`; `admin_finance_views.dart:131`, `:320`, `:442`, `:564`; `dues_rate_dialogs.dart:235`; `onboarding_views.dart:1425` (`_FeeField`); `satpam_secondary_views.dart:1473`.

Belum: saldo awal kas di `admin_onboarding_views.dart:2599` memakai `FilteringTextInputFormatter.digitsOnly` dan `LengthLimitingTextInputFormatter(13)`, dan di-parse dengan `int.tryParse` (`:2513`).

**Perbaikan:**
1. Buat satu widget `RupiahField` (label, prefix `Rp `, `keyboardType: number`, `RupiahInputFormatter`, validator min/max, `RupiahFormatter.parse`). Ganti semua field di atas dengan widget ini, termasuk saldo awal.
2. Prefix konsisten `Rp ` lewat `prefixText` (field pembayaran sekarang memakai `prefixIcon`, samakan).
3. Batas atas wajar (misalnya Rp 999.999.999) dengan pesan jelas.
4. Tes pemindai: setiap `TextField`/`TextFormField` yang label atau key-nya memuat `nominal|jumlah|amount|iuran|gaji|saldo|biaya` wajib `RupiahField`.

**Kasus batas:** tempel teks "Rp 1.500.000,00", angka nol di depan, nilai kosong, nilai melebihi batas.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): selesai.** Semua isian nominal memakai `RupiahInputFormatter`, termasuk saldo awal kas (`opening_amount_field`, dijaga `test/ui/design_requirements_test.dart`). `digitsOnly` yang tersisa hanya untuk PIN 6 angka. Belum: satu widget `RupiahField` bersama dan tes pemindai per label.

### D-02 — Pilihan bahasa pakai dropdown

**Bukti:** `LanguagePickerCard` (`lib/ui/core/widgets/language_picker.dart`) menampilkan 5 kotak besar. Dipakai di `info_rating_profile_views.dart:822`, `admin_governance_setup_views.dart:654`, `satpam_views.dart:704`.

**Perbaikan:** ganti dengan satu baris `ListTile` "Bahasa: Indonesia ▾" yang membuka `DropdownMenu` atau menu pop-up berisi 5 bahasa dengan nama asli tiap bahasa (Bahasa Indonesia, English, Basa Jawa, Basa Sunda, Bahasa Betawi). `CompactLanguageChipBar` di layar login (`login_and_pin_views.dart:637`) dan splash (`intro_splash_view.dart:190`) juga diganti dropdown kecil di pojok kanan atas.

**Kriteria:** tinggi kontrol maksimal satu baris (56 dp); bisa dipakai dengan pembaca layar.

> **Status (14 Des 2026): selesai.** Kartu pengaturan memakai `DropdownButtonFormField`. Pemilih bahasa di layar masuk dan splash kini satu tombol kecil "ID ▾" yang membuka menu (bukan lima chip).

### D-03 — Pilihan tampilan pakai dropdown

**Bukti:** `ThemePickerCard` (`theme_picker.dart`, 3 kotak) di `info_rating_profile_views.dart:824`, `admin_governance_setup_views.dart:656`, `satpam_views.dart:706`. Disimpan di SharedPreferences (`app_theme_controller.dart:41`).

**Perbaikan:** satu baris "Tampilan: Kawung ▾" dengan dropdown berisi nama tema + titik warna kecil sebagai pratinjau. Letakkan bersebelahan dengan dropdown bahasa dalam satu kartu "Tampilan & bahasa".

> **Status (14 Des 2026): selesai.** `ThemePickerCard` sudah dropdown (dijaga `design_requirements_test.dart`).

### D-04 — Semua dialog punya ikon X untuk menutup

**Bukti:** ada 38 pemanggilan `showDialog`/`showModalBottomSheet` (28 `AlertDialog`), tersebar di `main.dart`, `app_cards.dart` (helper `showAppSheet` sekitar `:368`), `payment_proof_viewer`, `admin_finance_views` (4), `admin_governance_setup_views` (2), `admin_guards_patrol_views` (2), `admin_onboarding_views` (3, plus `_showSheet` `:446` yang hanya punya pegangan seret), `admin_residents_billing_views` (2), `admin_views`, `dues_rate_dialogs` (2), `guard_analytics_view`, `satpam_secondary_views` (4), `satpam_views` (2), `bills_and_payment_views` (2), `info_rating_profile_views` (3), `warga_onboarding_views` (2), `warga_secondary_views`, `guard_portrait`, `photo_widgets`. Ikon X hanya ada di beberapa tempat.

**Perbaikan:**
1. Buat `showAppDialog` dan perbarui `showAppSheet` di `lib/ui/core/widgets/`: judul di kiri, `IconButton(Icons.close, tooltip: 'Tutup')` di kanan atas, ukuran sentuh minimal 48 dp.
2. Dialog yang sengaja tidak bisa ditutup (`barrierDismissible: false` di `payment_proof_viewer.dart:57` dan `warga_onboarding_views.dart:573`): tetap tampilkan X, tetapi X meminta konfirmasi kalau ada data yang belum disimpan.
3. Ganti semua pemanggilan langsung ke helper ini.
4. Tes pemindai: `showDialog(` atau `showModalBottomSheet(` di luar file helper = gagal.

> **Status (14 Des 2026): selesai untuk dialog.** Semua `AlertDialog` memakai `AppDialogTitle` dengan ikon X, dijaga tes pemindai di `design_requirements_test.dart`. Tidak ada lagi `showModalBottomSheet` di luar helper. Belum: X yang meminta konfirmasi saat ada isian belum tersimpan.

### D-05 — Setup wizard yang paling mudah

**Kondisi sekarang:** `CreateComplexView` (`onboarding_views.dart:32`, 4 langkah: data komplek, rumah Anda, rekening, item iuran) lalu `ComplexSetupView` (`complex_setup_view.dart`, tahap ready → pengurus → shift → satpam, tombol "Terbitkan jadwal & selesai") lalu kartu kesiapan (`onboarding_models.dart:175`). Isian tidak disimpan sebagai draf; kalau aplikasi tertutup, semua mengulang.

**Rancangan ulang:**
1. Satu pertanyaan per layar, bahasa sehari-hari, tombol besar "Lanjut", tombol "Kembali" selalu ada, bilah kemajuan "Langkah 2 dari 6".
2. Urutan minimum agar komplek bisa jalan:
   1. Nama komplek (contoh di hint, bukan isi).
   2. Rumah Anda (blok + nomor).
   3. Iuran bulanan (`RupiahField`, saran nilai umum).
   4. Rekening penerima (boleh "Nanti saja").
   5. Satpam pertama (nama + HP saja, boleh "Nanti saja").
   6. Selesai: tampilkan kode undangan warga + tombol bagikan WhatsApp.
3. Pengurus lain, shift, POS, dan jadwal dipindah ke daftar "Lengkapi nanti" di dasbor dengan centang hijau saat selesai.
4. Draf disimpan lokal tiap langkah (`flutter_secure_storage`/SharedPreferences, kunci per akun). Saat dibuka lagi: "Lanjutkan pengisian yang tadi?".
5. Default pintar: shift 2×12 jam (06–18, 18–06), jatuh tempo tanggal 10, zona waktu WIB.
6. Validasi di tempat dengan kalimat jelas ("Isi nomor rumah, contoh 12"), bukan kode error.
7. `create_complex` sudah idempoten lewat `creation_op_id`; simpan `creation_op_id` di draf agar ketuk dua kali atau sinyal putus tidak membuat komplek ganda.

**Kasus batas:** keluar di tengah lalu masuk dengan akun lain (draf tidak boleh bocor); mode offline; layar kecil 320 dp; huruf besar.

**Kriteria penerimaan:** uji dengan 3 orang awam: komplek jadi dalam ≤ 3 menit tanpa bantuan; widget test seluruh alur dengan draf dipulihkan.

> **Status (14 Des 2026): sebagian.** Wizard 4 langkah dengan bilah kemajuan, tombol Kembali, validasi di tempat, dan kunci idempoten sudah ada. Ditambah: isian disimpan sebagai draf di HP per akun (`CreateComplexDraftStore`, kedaluwarsa 14 hari), dipulihkan saat dibuka lagi dengan pilihan "Mulai dari awal", kunci idempoten ikut tersimpan supaya komplek tidak dibuat dua kali, draf dihapus setelah komplek jadi. Tes: `test/onboarding/d05_create_complex_draft_test.dart`. Belum: satu pertanyaan per layar, satpam pertama dan kode undangan di wizard, dan uji dengan 3 orang awam.

### D-06 — "Tambah satpam" hanya berisi tambah satpam

**Bukti:** `GuardSetupPanel` (`admin_onboarding_views.dart:988`, build `:1282`) memuat sekaligus kartu QR POS (atau saklar demo), `GuardScheduleCard`, form tambah, tampilan PIN, kartu jadwal usang, dan daftar satpam dengan tombol Gaji/PIN baru. Mode `addGuardOnly` dari `showGuardSetupSheet` (`:806`) masih menampilkan daftar dan kartu jadwal usang. Dipanggil dari kartu kesiapan `:216`, `admin_guards_patrol_views.dart:612`, dan tahap satpam `complex_setup_view.dart:518`.

**Perbaikan:**
1. Pecah jadi tiga widget: `AddGuardForm`, `GuardList`, `PosPairingPage` (D-07), `SchedulePublishPage` (D-08).
2. Sheet "Tambah satpam" hanya berisi: nama, nomor HP, gaji per shift (`RupiahField`), pilihan PIN (acak atau atur sendiri, F-09), tombol "Simpan". Memakai RPC atomik TA-03.
3. Setelah simpan: layar hasil dengan PIN (sekali tampil, bisa salin/bagikan) dan tombol "Tambah satpam lain" atau "Selesai".

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): sebagian besar selesai.** Halaman "Tambah satpam" (`AdminAddGuardView`) sudah terpisah dari QR HP Pos dan jadwal. Daftar satpam dengan tombol Gaji/Atur PIN kini disembunyikan di halaman ini (`GuardSetupPanel(showGuardList: false)`); daftar itu tetap ada di tab Satpam. PIN bisa acak atau diatur sendiri (F-09). Belum: RPC atomik TA-03, layar hasil "Tambah satpam lain / Selesai", dan sheet lama `showGuardSetupSheet` masih menampilkan daftar.

### D-07 — Halaman QR HP Pos terpisah

**Bukti:** tabel `pos_devices` (`0007:46`: id, complex_id, device_id, firebase_anon_sub UNIQUE, label, paired_by, paired_at, is_active, last_seen_at) dan RPC `revoke_pos_device` beserta metode gateway `revokePosDevice` (`supabase_rpc_gateway.dart:1637`) sudah ada, tapi tidak ada UI daftar perangkat maupun tombol cabut. `last_seen_at` hanya diperbarui saat pairing (`0008:534`, `0057:381`). Kalau HP Pos hilang, pengurus tidak bisa mencabutnya dari aplikasi.

**Perbaikan:**
1. Route baru `/pengurus/hp-pos` (tambah di `app_router.dart`).
2. Halaman berisi: tombol "Pasang HP Pos baru" (QR dengan masa berlaku dan hitung mundur), daftar perangkat (label, dipasang oleh, terakhir aktif, status), aksi "Ganti nama" dan "Cabut".
3. RPC baru `list_pos_devices()` dan `rename_pos_device(p_id, p_label)`; heartbeat `touch_pos_device()` dipanggil saat aplikasi Pos dibuka dan tiap 15 menit, dengan pembatas agar tidak menulis lebih dari sekali per 10 menit.
4. Batas jumlah HP Pos aktif per komplek (misalnya 5) dan QR sekali pakai.
5. Cabut = sesi Pos langsung keluar di pemanggilan RPC berikutnya.

**Kasus batas:** QR discan dua perangkat bersamaan; HP Pos dipasang ulang setelah dicabut; pengurus mencabut perangkat yang sedang dipakai check-in (antrean offline harus ditolak dengan pesan jelas, bukan hilang diam-diam).

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): selesai untuk inti.** Halaman QR HP Pos sudah terpisah (route `pengurusPosQr`, dibuat sebelumnya). `0071_d07_pos_device_management.sql` menambah `list_pos_devices()` (semua pengurus), `rename_pos_device()` (pengurus inti, 2 sampai 40 huruf, dicatat di audit log), `touch_pos_device()` (tulis paling sering sekali per 10 menit, menolak HP yang dicabut dengan `POS_REVOKED`), batas 5 HP Pos aktif (`POS_LIMIT`, dengan kunci per komplek supaya dua scan bersamaan tidak lolos), dan pemasangan ulang membersihkan `revoked_at`. QR memang sudah sekali pakai dengan masa berlaku 10 menit. Aplikasi: kartu `PosDeviceListCard` di halaman QR (status, dipasang oleh, terakhir aktif, Ganti nama, Cabut), heartbeat dari HP Pos setiap kali layar dibuka (maks sekali per 10 menit), dan HP yang dicabut langsung keluar. Tes: pgTAP `33_d07_pos_devices_test.sql` (13 cek), `test/ui/d07_pos_device_list_test.dart`. Belum: pengatur waktu 15 menit saat aplikasi diam terbuka, dan pesan khusus untuk antrean offline yang ditolak setelah dicabut (sekarang memakai pesan `POS_REVOKED` umum).

### D-08 — Terbitkan jadwal di halaman terpisah

**Bukti:** `GuardScheduleCard` (`admin_onboarding_views.dart:1760`) menempel di panel satpam; penerbitan lewat `publishGuardSchedule` (`guard_readiness_actions.dart:41`). Sub-tab jadwal (`admin_guards_patrol_views.dart:508`) dipilih lewat string.

**Perbaikan:**
1. Route `/pengurus/jadwal/terbitkan` dengan alur: pilih periode → pratinjau kalender (siapa jaga kapan) → peringatan (slot kosong, satpam tanpa PIN, satpam jaga dua shift berturut) → ringkasan dampak TA-08 → tombol "Terbitkan".
2. Sub-tab memakai enum, bukan string.
3. Setelah terbit: notifikasi ke satpam, kartu jadwal usang hilang.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): sebagian.** Halaman terpisah `AdminPublishScheduleView` (route `pengurusTerbitkanJadwal`) sudah ada, dan sub-tab Satpam & Patroli kini memakai enum `_GuardSubTab`. Belum: pratinjau kalender, peringatan slot kosong/satpam tanpa PIN/jaga dua shift berturut, dan ringkasan dampak TA-08.

---

## 6. Fitur baru

### F-09 — PIN satpam bisa diatur pengurus

> **Status (14 Des 2026): selesai.** `0058` sudah memungkinkan pengurus mengatur PIN sendiri saat tambah satpam dan di "Atur PIN".
> `0069` melengkapi: `app.is_weak_pin` (angka kembar, urut naik/turun, pola berulang, 6 angka terakhir HP satpam),
> PIN tidak boleh sama dengan satpam aktif lain (`PIN_IN_USE`), batas 10 kali atur/reset per jam, PIN tidak masuk log.
> Aturan yang sama di Dart (`KomplekOnboarding.isWeakPin`) supaya pesan muncul sebelum kirim.
> Tes: pgTAP `31_f09_guard_pin_rules_test.sql` (16 asersi), `test/domain/f09_guard_pin_rules_test.dart`.
> Belum: kolom PIN bertopeng + ulangi (form sekarang satu kolom terbuka, karena pengurus memang harus memberi tahu PIN ke satpam),
> `change_my_guard_pin` untuk satpam (opsional di rancangan).

**Kondisi sekarang:** `reset_guard_pin` (`0008:723`) hanya membuat PIN acak (`app.generate_safe_pin`, `0006:42`, sudah ada daftar PIN lemah), hanya untuk ketua dan koordinator keamanan, bcrypt biaya default, tercatat di log audit. Check-in memakai `app._guard_check_in_impl` (`0052:13`) dengan penguncian bertahap.

**Rancangan:**
1. Ekstrak cek PIN lemah dari `generate_safe_pin` menjadi `app.is_weak_pin(p_pin TEXT) RETURNS BOOLEAN` (berurutan 123456/654321, semua sama, pola berulang 121212, tahun lahir umum 19xx/20xx, dan 4 digit terakhir nomor HP satpam itu sendiri).
2. RPC baru:
```sql
CREATE FUNCTION public.set_guard_pin(
  p_guard_id UUID,
  p_new_pin TEXT,
  p_client_operation_id UUID
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, app, pg_temp AS $$
-- 1. app.can_manage(complex, 'guards') (F-11), satpam milik kompleks pemanggil
-- 2. app.check_rate_limit('set_guard_pin:' || caller, 10, '1 hour')
-- 3. p_new_pin ~ '^[0-9]{6}$' (panjang sama dengan PIN sekarang), else INVALID_PIN
-- 4. NOT app.is_weak_pin(p_new_pin), else WEAK_PIN
-- 5. tidak boleh sama dengan PIN satpam lain di kompleks yang sama
--    (cek crypt per baris; jumlah satpam kecil jadi aman), else PIN_IN_USE
-- 6. UPDATE guards SET pin_hash = crypt(p_new_pin, gen_salt('bf', 10)),
--    pin_failed_attempts = 0, pin_locked_until = NULL, pin_changed_at = now()
-- 7. audit_logs: siapa, satpam mana, kapan, TANPA PIN
-- 8. notifikasi ke satpam: "PIN Anda diganti oleh {pengurus}"
-- 9. idempoten lewat sync_queue_receipts
$$;
```
3. `reset_guard_pin` tetap ada untuk mode acak dan juga membuka kunci.
4. UI (di daftar satpam, aksi "Atur PIN"): dua pilihan, "Buat PIN acak" (default, disarankan) atau "Atur sendiri" dengan dua kolom bertopeng (PIN + ulangi), tombol mata untuk menampilkan, indikator "PIN terlalu mudah ditebak". Setelah simpan, PIN ditampilkan sekali dengan tombol salin dan bagikan, lalu tidak bisa dilihat lagi.
5. Opsional: satpam bisa mengganti PIN sendiri setelah check-in pertama (`change_my_guard_pin(p_old, p_new)`).

**Kasus batas:** satpam sedang terkunci; dua pengurus mengubah PIN bersamaan (yang terakhir menang, keduanya tercatat); satpam offline dengan antrean check-in memakai PIN lama (antrean yang dibuat sebelum `pin_changed_at` tetap diterima, sesudahnya ditolak); PIN berawalan 0 (simpan sebagai teks).

**Tes pgTAP:** format salah, PIN lemah, PIN dipakai satpam lain, bukan pengurus, satpam kompleks lain, kunci terbuka setelah set, audit tanpa PIN.

### F-10 — Titip rumah (rumah yang sedang ditinggal)

**Kondisi sekarang:** `0046` membuat `house_watch_checks` (id, complex_id, house_id, guard_id, note, photo_url, checked_at) + RLS. `mark_entrusted_checked` (`0051:368`) tidak mengisi `guard_id` dan tidak idempoten. Daftar rumah titipan hanya data demo (`komplek_repository.dart:1224`) dan tidak pernah diambil dari server. Layar satpam `EntrustedHousesView` (`satpam_secondary_views.dart:340`, route `/satpam/rumah-titipan` di `main.dart:1248`), modul warga "Lapor Titip Rumah Kosong" masih placeholder (`warga_secondary_views.dart:1101`, `:1127`), flag `flagEntrustedHouses` di `admin_governance_setup_views.dart:881`, model `EntrustedHouseEntry` (`guard_models.dart:562`).

**Skema (migrasi `0060_house_watch.sql`):**
```sql
CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE house_watch_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id),
  house_id UUID NOT NULL REFERENCES houses(id),
  requested_by UUID NOT NULL REFERENCES users(id),
  period DATERANGE NOT NULL,            -- tanggal WIB, [mulai, selesai]
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('scheduled','active','ended','cancelled')),
  emergency_contact_name TEXT,
  emergency_contact_phone TEXT,
  notes_for_guard TEXT CHECK (length(notes_for_guard) <= 500),
  -- contoh: "lampu teras nyala otomatis", "ada kucing di dalam"
  checks_per_night SMALLINT NOT NULL DEFAULT 2 CHECK (checks_per_night BETWEEN 1 AND 6),
  client_operation_id UUID UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at TIMESTAMPTZ,
  EXCLUDE USING gist (house_id WITH =, period WITH &&)
    WHERE (status IN ('scheduled','active'))
);
CREATE INDEX ON house_watch_requests (complex_id, status);

ALTER TABLE house_watch_checks
  ADD COLUMN request_id UUID REFERENCES house_watch_requests(id),
  ADD COLUMN result TEXT NOT NULL DEFAULT 'aman'
    CHECK (result IN ('aman','kejanggalan')),
  ADD COLUMN client_operation_id UUID UNIQUE;
```

**RPC:**
- `create_house_watch(p_house_id, p_start, p_end, p_contact_name, p_contact_phone, p_notes, p_checks_per_night, p_client_operation_id)`: hanya anggota rumah itu atau pengurus; periode maks 60 hari, mulai tidak di masa lalu; idempoten.
- `update_house_watch(...)`, `end_house_watch(p_id)` (pulang lebih cepat), `cancel_house_watch(p_id)`.
- `list_active_house_watches()`: untuk satpam yang sedang bertugas dan pengurus. Satpam hanya melihat blok/nomor, catatan, dan jumlah cek malam ini; nomor kontak darurat hanya terlihat saat satpam menandai "kejanggalan".
- `mark_entrusted_checked(p_request_id, p_result, p_note, p_photo_url, p_client_operation_id)`: isi `guard_id` dari sesi satpam, tolak kalau tidak ada request aktif, idempoten, batas 1 cek per rumah per 30 menit.

**RLS:** `house_watch_requests` terbaca oleh anggota rumah itu, pengurus, dan satpam yang sedang punya shift aktif. Tidak ada `INSERT/UPDATE` langsung, semua lewat RPC.

**Alur:**
1. Warga: menu "Titip rumah" → pilih tanggal pergi dan pulang → kontak darurat (default diri sendiri) → catatan untuk satpam → "Kirim". Status terlihat di beranda: "Rumah dijaga sampai 24 Des. 3 kali dicek tadi malam."
2. Satpam: daftar "Rumah titipan malam ini" diurutkan menurut rute patroli, tombol "Aman" (satu ketukan) atau "Ada kejanggalan" (wajib catatan, foto opsional). Bisa offline dan masuk antrean sinkron.
3. Notifikasi warga: ringkasan pagi ("Semalam dicek 2 kali, semua aman"); langsung saat kejanggalan.
4. Pengurus: laporan rumah titipan dan rumah yang belum dicek sesuai target. `pg_cron` jam 03.00 WIB memberi peringatan ke koordinator kalau ada rumah belum dicek sama sekali malam itu.
5. `pg_cron` harian: ubah `scheduled → active` di tanggal mulai, `active → ended` sehari setelah tanggal selesai, kirim "Selamat datang kembali".

**Privasi:** daftar rumah kosong adalah data sensitif (target pencurian). Tidak ditampilkan ke warga lain, tidak muncul di notifikasi grup, tidak disimpan di cache lokal HP warga lain. Foto cek dihapus otomatis 30 hari setelah periode selesai. Semua akses satpam tercatat.

**Feature flag:** tetap pakai `flagEntrustedHouses`; matikan = menu warga dan satpam hilang, data tetap.

**Kasus batas:** periode tumpang tindih (ditolak oleh `EXCLUDE`); warga pulang lebih cepat; rumah punya dua anggota yang sama-sama membuat permintaan; satpam cek dua kali karena antrean offline terkirim ulang (idempoten); pergantian tahun dan zona waktu WIB; rumah dihapus saat titipan aktif.

**Tes:** pgTAP isolasi (warga rumah lain tidak bisa baca), tumpang tindih ditolak, satpam tanpa shift aktif ditolak, idempotensi cek, transisi status oleh job. Widget test alur warga dan satpam.

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): sebagian besar selesai.** `0058` sudah membuat tabel `house_watches`, kirim/batal titipan, layar warga dan satpam. `0070_f10_house_watch_hardening.sql` melengkapi:
> - Satpam tidak lagi membaca tabel `house_watches`. Daftar titipan hari ini datang dari `list_active_house_watches()`, hanya untuk HP Pos aktif atau satpam yang sedang absen masuk, tanpa kontak darurat.
> - `get_house_watch_contact()` membuka kontak untuk satpam hanya setelah satpam menandai "ada kejanggalan" dalam 12 jam terakhir, dan dicatat di audit log.
> - `mark_entrusted_checked` menerima hasil `aman`/`kejanggalan` (kejanggalan wajib catatan), menolak rumah tanpa titipan aktif (`NO_ACTIVE_WATCH`) dan satpam yang tidak bertugas (`NOT_ON_DUTY`), idempoten lewat `p_client_operation_id`, cek aman ulang dalam 30 menit tidak menambah baris, kejanggalan langsung dikabarkan ke penghuni dan pengurus.
> - `submit_house_watch`: maks 60 hari, berangkat paling awal kemarin (layar memang membolehkan kemarin), kunci per rumah supaya dua anggota rumah tidak lolos bersamaan (pengganti `EXCLUDE`, tanpa butuh `btree_gist`).
> - `app.job_house_watch_daily()` jam 06.00 WIB: ringkasan cek semalam ke penghuni, peringatan ke koordinator untuk rumah yang belum dicek, titipan lewat tanggal pulang diselesaikan dan penghuni disapa "selamat datang kembali".
> - Aplikasi: dialog satpam punya pilihan Aman / Ada kejanggalan, foto boleh dilewati, kontak darurat muncul setelah kejanggalan.
> - Tes: pgTAP `32_f10_house_watch_test.sql` (26 cek), `test/domain/f10_house_watch_test.dart`.
>
> Belum dikerjakan: status `scheduled` terpisah (titipan yang belum mulai tetap `active`, tapi satpam hanya melihat yang berlaku hari ini), `checks_per_night`, ubah titipan (`update_house_watch`), hapus foto otomatis 30 hari, urutan menurut rute patroli, dan antrean offline untuk cek satpam.

### F-11 — Semua pengurus bisa mengatur semua fitur pengurus

> **Status (14 Des 2026, branch `feat/f11-akses-pengurus`): selesai dengan mode `full` saja.**
> `0058` sudah menyamakan hak ketua, bendahara, koordinator keamanan, dan sekretaris. `0068` melengkapi:
> daftar jabatan pengelola dipusatkan di `app.executive_role_codes`; sakelar "Pemeriksa kas ikut mengatur"
> (`set_auditor_can_manage`, kunci `auditor_can_manage` tidak bisa diubah lewat `update_complex_config`);
> `register_post_device` dan fungsi lain yang masih memakai daftar jabatan sempit kini lewat helper pusat;
> usulan memberhentikan pengurus lain butuh persetujuan pengurus kedua dalam 7 hari; mundur ditolak bila
> tidak ada pengurus pengelola lain; serah terima tidak bisa dikonfirmasi sendiri bila ada pengurus lain.
> Aplikasi: kartu "Akses pengurus" menggantikan kartu "Struktur pengurus & Pemeriksa Kas (P23)".
> Tes: pgTAP `30_f11_committee_access_test.sql` (30 asersi), `test/ui/f11_committee_access_card_test.dart`.
> Belum dibuat: mode `by_position` (butir 1, 2, 4, 6). Tidak dibutuhkan selama semua pengurus memang boleh
> mengatur semua fitur; buat bila ada komplek besar yang minta pembagian tugas.

**Kondisi sekarang:** `has_committee_role` (`0055:12`) dengan daftar jabatan dipakai di 83 fungsi terbaru. Kombinasi yang paling sering: `['ketua','bendahara']` (22 fungsi), `['ketua','koordinator_keamanan']` (21). Di Dart ada 65 rujukan gerbang peran, misalnya `canVerifyPayments` dan `canManageGuards` (`lib/domain/models/user_role.dart:134`, `:138`), tersebar di `app_router`, `warga_onboarding_views`, `complex_setup_view`, `admin_onboarding_views`, `admin_guards_patrol_views`, `admin_finance_views`, `komplek_repository(_onboarding)`, `billing_engine`. Jabatan: ketua, bendahara, koordinatorKeamanan, sekretaris, pemeriksaKas.

**Rancangan:**
1. Kolom pengaturan `complexes.committee_access_mode TEXT NOT NULL DEFAULT 'full' CHECK (... IN ('full','by_position'))`. `full` = semua pengurus aktif bisa semua fitur pengurus (permintaan Bams). `by_position` = perilaku lama, untuk komplek besar yang mau membagi tugas.
2. Satu fungsi pusat:
```sql
CREATE FUNCTION app.can_manage(p_complex_id UUID, p_capability TEXT)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, app, pg_temp AS $$
  SELECT EXISTS (
    SELECT 1 FROM committee_terms ct
    JOIN complexes c ON c.id = ct.complex_id
    WHERE ct.complex_id = p_complex_id
      AND ct.user_id = app.current_app_user_id()
      AND ct.is_active
      AND (c.committee_access_mode = 'full'
           OR ct.position = ANY (app.capability_positions(p_capability)))
  );
$$;
```
   `app.capability_positions` memetakan kapabilitas (`finance`, `guards`, `residents`, `schedule`, `settings`, `announcements`, `complaints`) ke jabatan lama, supaya mode `by_position` sama persis dengan perilaku sekarang.
3. Ganti 83 pemanggilan `has_committee_role(ARRAY[...])` dengan `app.can_manage(v_complex, '<kapabilitas>')`, termasuk policy RLS (dengan pola `(SELECT ...)` dari TA-01).
4. Dart: ganti `canVerifyPayments`, `canManageGuards`, dll. dengan `session.can(Capability.finance)` yang membaca daftar kapabilitas dari `get_my_session_profile` (server yang memutuskan, bukan klien).
5. Pengaman yang tetap berlaku di mode `full`:
   - Maker-checker: `approve_second_expense` tetap menolak pengurus yang sama yang membuat pengeluaran.
   - Pengurus tidak boleh menyetujui pendaftaran atau pembayaran rumahnya sendiri (`SELF_APPROVAL`).
   - Menghapus atau menonaktifkan pengurus lain butuh persetujuan pengurus kedua; ketua tidak bisa dihapus kalau dia satu-satunya pengurus.
   - Pemeriksa kas default hanya baca; ada sakelar "Pemeriksa kas ikut mengatur" (default mati) supaya fungsi pengawasan tidak hilang.
   - Semua aksi pengurus tetap masuk `audit_logs` dengan nama pelaku; tampilkan di halaman audit.
6. UI pengaturan: "Hak akses pengurus: Semua pengurus bisa mengatur semua fitur (disarankan untuk komplek kecil) / Dibagi menurut jabatan".

**Kasus batas:** komplek dengan satu pengurus saja (maker-checker butuh dua orang: tampilkan pesan "Tambah satu pengurus lagi untuk menyetujui pengeluaran besar"); masa jabatan berakhir di tengah sesi; pengurus yang juga satpam; mode diganti saat ada persetujuan yang menunggu.

**Tes pgTAP:** matriks jabatan × kapabilitas untuk kedua mode; maker-checker tetap menolak di mode `full`; pengurus kompleks lain selalu ditolak.

---

## 7. Saran solusi menyeluruh (arah jangka menengah)

1. **Satu sumber hak akses:** setelah F-11, semua gerbang (RLS, RPC, Dart) memakai kapabilitas yang sama dari server. Tidak ada lagi daftar jabatan yang tersebar.
2. **Semua tulis lewat RPC idempoten:** setiap aksi yang mengubah data membawa `client_operation_id`, dicatat di `sync_queue_receipts`, sehingga antrean offline aman dikirim ulang.
3. **Sinkron delta, bukan snapshot penuh** (TA-02), ditambah cache lokal per akun yang dibersihkan saat ganti akun.
4. **Uang selalu lewat buku besar:** saldo dihitung dari transaksi, bukan disimpan; kelebihan bayar menjadi kredit (KA-03); setiap koreksi menjadi transaksi pembalik, bukan edit.
5. **Pagar keamanan otomatis:** tes hak akses fungsi (SA-06), tes isolasi antar kompleks, dan lint migrasi di CI sebelum deploy (TA-07).
6. **Observabilitas dasar:** crash dan error terkirim (TA-06), log audit terbaca pengurus, job `pg_cron` mencatat hasil dan durasi.
7. **UX untuk orang awam:** satu tugas per layar, kalimat sehari-hari, tombol besar, X di setiap dialog, tidak ada isian demo, dukungan huruf besar, dan semua teks lewat l10n.

---

## 8. Yang belum bisa dicek

- Tidak ada test, build, migrasi, atau aplikasi yang dijalankan. Semua temuan dari membaca kode di `fb5ddb4`. Jalankan pgTAP dan `flutter test` di awal tiap task untuk memastikan baseline.
- Performa RLS dan realtime (TA-01, TA-02) belum diukur di database sungguhan; angka "per baris" berasal dari bentuk policy.
- Header `x-forwarded-for` di gateway Supabase (TA-04): perlu dicek di proyek nyata apakah bagian paling kiri bisa diisi klien.
- Isi environment GitHub `staging`/production dan secret deploy tidak terlihat dari repo.
- Uji kemudahan wizard (D-05) butuh orang sungguhan.

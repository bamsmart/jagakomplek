# Tasklist Keamanan Anti-Penyalahgunaan — Jaga Komplek (audit 16 Des 2026, versi 2 setelah 7 putaran)

Dokumen ini berisi daftar perbaikan untuk celah **penyalahgunaan (abuse)** di repo
`bamsmart/jagakomplek`, dilihat dari dua sisi: pengguna sendiri (warga, satpam, pengurus, HP Pos)
dan orang di luar komplek. Fokusnya hal yang bisa membuat sistem tidak berfungsi, membanjiri
pengurus, menghabiskan kuota/biaya, atau membuka data.

- **Commit yang diaudit:** `78fc99c` (main, 16 Des 2026), sudah berisi F-11 akses pengurus,
  serah terima pengurus v2 (migrasi `0078`, PR #45) dan perbaikan workflow rilis (PR #46).
- **Cara audit:** hanya membaca kode (migrasi `0001..0078`, 238 fungsi versi terakhir, policy RLS
  dan storage, 4 Edge Function, `supabase/config.toml`, sebagian kode Dart). **Tidak ada yang
  dijalankan** ke Supabase/Firebase sungguhan, tidak ada tes yang dijalankan, kode tidak diubah.
- **Versi 2:** analisis diulang 7 putaran dengan sudut berbeda sampai satu putaran penuh tidak
  menemukan celah baru. Hasilnya 6 task baru (AB-26 s.d. AB-31) dan 11 tambahan ke task lama.
  Catatan per putaran ada di bagian 9.
- **Dokumen terkait:** `tasklist-next.md` (T-xx, K-xx, S-xx) dan `tasklist-edgecase-advance.md`
  (KA/TA/SA/D/F). Temuan di sini tidak mengulang yang sudah beres. Bila perbaikan lama ternyata
  masih bolong, ditandai **[LANJUTAN dari X]**.

---

## 0. Cara memakai dokumen ini

### 0.1 Aturan kerja (untuk Gemini / siapa pun yang mengerjakan)

1. Kerjakan berurutan dari bagian 2 (Kritis). Satu task = satu migrasi baru + satu file tes pgTAP
   baru (`supabase/tests/4x_...sql`) + perubahan aplikasi bila ada.
2. **Server dulu, aplikasi belakangan.** Semua batasan harus ada di database/Edge Function.
   Batasan di aplikasi hanya untuk kenyamanan, karena penyerang memanggil RPC langsung dengan
   anon key yang ada di APK/PWA.
3. Jangan pakai `CREATE OR REPLACE` di atas fungsi tanpa membaca versi terakhirnya. Fungsi di repo
   ini didefinisikan ulang berkali-kali (mis. `submit_payment_idempotent` 9 kali). Cari definisi
   terakhir dengan `grep -n "FUNCTION public.<nama>" supabase/migrations/*.sql | tail -1`.
4. Untuk pembatasan laju (rate limit) pakai helper yang sudah ada: `app.check_rate_limit(kunci,
   maks, jendela)` (`0056:24`) dan `app.client_ip()` (`0073:13`). Kunci minimal per `auth_sub`
   **dan** per komplek, karena akun Firebase baru gratis dibuat.
5. Pesan error ke pengguna tetap Bahasa Indonesia sederhana (pola `RAISE EXCEPTION 'KODE' USING
   HINT = '...'`). Tambahkan kode error baru ke pemetaan error di aplikasi.
6. Uji: `tool/sql_test/run.sh` (pgTAP), `flutter analyze`, `flutter test`. Lihat `tasklist-next.md`
   bagian 0.2 untuk cara menjalankan.

### 0.2 Siapa penyerangnya (dipakai di kolom "Pelaku")

| Kode | Pelaku | Yang dia punya |
|---|---|---|
| L1 | Orang luar tanpa akun | anon key Supabase dan API key Firebase (ada di APK/PWA, publik) |
| L2 | Orang luar dengan akun | akun Firebase **anonim** (bisa dibuat tanpa batas lewat REST) atau akun Google baru |
| L3 | Orang luar yang memegang kode/link | kode komplek, link undangan pengurus/satpam, atau QR HP Pos yang tersebar lewat grup WA/foto |
| W | Warga nakal / iseng | akun warga yang sudah disetujui |
| S | Satpam curang | akun satpam pribadi atau akses HP Pos |
| P | Pengurus nakal atau akun pengurus yang dibajak | hak pengurus penuh (F-11 mode `full`) |
| H | HP Pos hilang / sesinya disalin | sesi Firebase anonim yang sudah dipasangkan sebagai HP Pos |

### 0.3 Catatan penting soal arsitektur

- **Satu project Supabase dipakai semua komplek.** Kuota storage (1 GB free tier), ukuran DB,
  koneksi realtime, dan jumlah pemanggilan Edge Function adalah milik bersama. Satu orang nakal
  di satu komplek bisa membuat **semua komplek** tidak bisa unggah atau tidak menerima notifikasi.
- **Identitas berasal dari Firebase.** `firebase-set-claims` memberi klaim `role: authenticated`
  ke token Firebase **apa pun** yang valid, termasuk akun anonim (`firebase-set-claims/index.ts:49-104`).
  Hampir semua RPC hanya mengecek `app.current_sub() IS NOT NULL`. Pengecekan "bukan anonim" baru
  ada di `create_complex` (`0057:55`).
- Login anonim Firebase memang dibutuhkan untuk HP Pos (`lib/data/services/firebase_supabase_bootstrap.dart:351`),
  jadi tidak bisa dimatikan begitu saja. Solusinya membedakan jenis akun di server (lihat AB-03).

---

## 1. Ringkasan

> **Status 20 Des 2026.** Seluruh AB-01 sampai AB-31 sudah di-merge ke `main` (PR #48 sampai #55, migrasi `0079`–`0110`), ditambah pemindai QR patroli (`0098`) dan perapian lanjutan di `0111`–`0125` (AB-26 tarif bertahap `0113`, AB-27 `claim_shift_offer_v2` `0114`, AB-12 tanggal WIB `0115`, AB-01 kedaluwarsa 24 jam & satu rumah satu pengurus `0118`/`0123`, AB-25 cleanup token calon pengurus `0123`, serta hardening Edge Functions `send-push`/`quota-check`/`archive-photos`/`cleanup-uploads`). Langkah penerapan di server ada di [panduan-penerapan-keamanan.md](panduan-penerapan-keamanan.md). Beberapa pengaman hanya bisa dicek di konsol (App Check, pendaftaran anonim Firebase, bucket Storage, Realtime, `graphql_public`, peringatan biaya); App Check belum dipasang di kode.

| ID | Tingkat | Judul singkat | Pelaku | Status (20 Des 2026) |
|---|---|---|---|---|
| AB-01 | Kritis | Link undangan pengurus = kunci masuk; satu link bocor bisa mengambil alih seluruh pengurus | L3, P | Di `main`, migrasi `0079`, PR #48 |
| AB-02 | Kritis | Rekening tujuan iuran bisa diganti diam-diam oleh satu pengurus | P | Di `main`, migrasi `0080`, PR #48 |
| AB-03 | Kritis | Akun Firebase anonim tanpa batas diperlakukan seperti pengguna biasa; pendaftaran jadi celah tebak kode komplek | L2, L3 | Di `main`, migrasi `0081`, PR #48 |
| AB-04 | Kritis | Storage bersama bisa dipenuhi satu warga; semua komplek gagal unggah | W, S, P | Di `main`, migrasi `0082`, PR #48 |
| AB-05 | Kritis | Tombol darurat bisa ditekan tanpa batas; HP Pos dan semua pengurus dibanjiri alarm | W | Di `main`, migrasi `0083`, PR #48 |
| AB-06 | Tinggi | Kirim bukti bayar tanpa batas lewat bulan fiktif; bendahara dibanjiri | W | Di `main`, migrasi `0092`, PR #50 |
| AB-07 | Tinggi | Bukti bayar sama bisa dipakai ulang; hash dari aplikasi, tidak dicek saat disetujui | W | Di `main`, migrasi `0093`, PR #50 |
| AB-08 | Tinggi | Kuota 3x revisi bukti per rumah bisa dihabiskan orang lain; kelebihan bayar besar jadi kredit | W | Di `main`, migrasi `0094`, PR #50 |
| AB-09 | Tinggi | Pendaftaran warga palsu / massal dan spam notifikasi ketua; RPC lama tanpa validasi masih aktif | L2, L3 | Di `main`, migrasi `0095`, PR #50 |
| AB-10 | Tinggi | Semua satpam bisa dikunci PIN-nya terus-menerus dari satu HP Pos | H, L3 | Di `main`, migrasi `0086`, PR #49 |
| AB-11 | Tinggi | HP Pos: QR bisa difoto, sesi tidak pernah kedaluwarsa, akses daftar rumah kosong 24 jam | L3, H | Di `main`, migrasi `0087`, PR #49 |
| AB-12 | Tinggi | Nomor HP, email dan kontak darurat seluruh warga bisa disedot satu akun | W, S, H | Di `main`, migrasi `0096`, PR #50 |
| AB-13 | Tinggi | Biaya/kuota layanan bisa dihabiskan orang luar (Edge Function publik, realtime, set-claims) | L1, L2 | Di `main`, migrasi `0097`, PR #50 (+ dashboard) |
| AB-14 | Tinggi | Link undangan satpam = kunci masuk akun satpam | L3 | Di `main`, migrasi `0090`, PR #49 |
| AB-26 | Tinggi | Satu pengurus bisa menghapus atau mengurangi tagihan rumahnya sendiri dan mencatat lunas tanpa uang | P | Di `main`, migrasi `0091`, PR #49 |
| AB-28 | Tinggi | Patroli bisa diselesaikan tanpa memindai QR titik dan tanpa shift aktif | S, H | Di `main`, migrasi `0089 + 0098`, PR #49 dan #51 |
| AB-29 | Tinggi | Hapus akun melewati aturan berhenti jadi pengurus; komplek bisa tanpa ketua/bendahara | P, H | Di `main`, migrasi `0085`, PR #49 |
| AB-30 | Tinggi | Pengaturan komplek tanpa daftar kunci: batas selisih serah terima bisa dinaikkan untuk menutupi kas yang hilang | P | Di `main`, migrasi `0084`, PR #49 |
| AB-31 | Tinggi | Alarm darurat dan keluhan bisa ditutup oleh satpam mana pun atau HP Pos mana pun | S, H, L3 | Di `main`, migrasi `0088`, PR #49 |
| AB-15 | Sedang | Laporan/keluhan spam, buka ulang tanpa batas, pelapor anonim terlihat semua pengurus | W, P | Di `main`, migrasi `0099`, PR #52 |
| AB-16 | Sedang | Foto keluhan dan avatar orang lain bisa ditimpa; tipe file hanya dari header | W | Di `main`, migrasi `0100`, PR #52 |
| AB-17 | Sedang | Foto patroli dan selfie absen bisa dipalsukan (hash, GPS, foto lama) | S | Di `main`, migrasi `0101`, PR #52 |
| AB-18 | Sedang | Spam notifikasi lain: ganti nomor WA, pengumuman, token push tanpa batas | W, P | Di `main`, migrasi `0102`, PR #52 |
| AB-19 | Sedang | Tabel yang tumbuh tanpa batas (tanda terima sinkron, sanggahan, umpan balik) | W, L2 | Di `main`, migrasi `0103`, PR #53 |
| AB-20 | Sedang | Komplek palsu massal dengan akun Google baru | L2 | Di `main`, migrasi `0104`, PR #53 |
| AB-21 | Sedang | Satu pengurus bisa memberhentikan pengurus lain lewat akun boneka | P | Di `main`, migrasi `0105`, PR #53 |
| AB-27 | Sedang | Satpam atau HP Pos bisa bertindak atas nama satpam lain (kasbon, izin, akhiri shift, foto, aktivitas tambahan) | S, H | Di `main`, migrasi `0106` (+`0114`), PR #53 |
| AB-22 | Rendah | Penilaian satpam untuk bulan mana pun, termasuk bulan depan | W | Di `main`, migrasi `0107`, PR #55 |
| AB-23 | Rendah | "Bukan saya" bisa dipakai pada absen lama dan mengunci PIN 365 hari | S | Di `main`, migrasi `0108`, PR #55 |
| AB-24 | Rendah | Pengumuman bisa berisi link atau nomor rekening palsu | P | Di `main`, migrasi `0109`, PR #55 |
| AB-25 | Rendah | Token push pendaftar ditolak tidak dibersihkan; token bisa dipindah ke akun lain | L2 | Di `main`, migrasi `0110` (+`0123`), PR #55 |

Jumlah: **31 task** — 5 kritis, 14 tinggi, 8 sedang, 4 rendah.

---

## 2. Kritis

### AB-01 — Link undangan pengurus = kunci masuk; satu link bocor bisa mengambil alih seluruh pengurus

- **Tingkat:** Kritis · **Pelaku:** L3 (orang yang menerima link terusan), P
- **Skenario serangan:**
  1. Ketua membuat link undangan bendahara dan mengirimnya ke grup WA, atau orang yang dituju
     meneruskannya. Link berlaku 7 hari.
  2. Siapa pun yang membuka link duluan, **termasuk akun Firebase anonim**, langsung menjadi
     pengurus yang sudah disetujui. Tidak ada konfirmasi dari ketua setelah link dipakai.
  3. Karena F-11 mode `full`, pengurus baru itu langsung bisa: membuat link undangan pengurus lain
     (`create_committee_invite`, cukup `is_executive_committee`), menerima link itu dengan akun
     anonim kedua (akun boneka), lalu mengusulkan dan menyetujui pemberhentian ketua asli
     (lihat AB-21), mengganti rekening (AB-02), menyetujui pendaftaran palsu, dan memverifikasi
     pembayaran.
- **Bukti di kode:**
  - `supabase/migrations/0018_onboarding_invites_v2.sql:272` `accept_committee_invite_v2`: hanya
    cek `v_sub IS NOT NULL`, kode, kedaluwarsa, dipakai/dibatalkan. Baris `:342` membuat user
    dengan `is_approved = TRUE`. Tidak ada cek akun anonim, tidak ada batas percobaan, tidak ada
    persetujuan ulang dari ketua.
  - `preview_invite` (`0018:45`) punya batas 10 salah per jam per `auth_sub`, tetapi
    `accept_committee_invite_v2` tidak punya batas sama sekali, dan akun baru = kuota baru.
  - `create_committee_invite` (`0058:1047`): semua pengurus pengelola boleh membuat undangan.
  - Masa berlaku default 7 hari (`0005_self_serve_onboarding.sql:155`).
  - RPC lama `accept_committee_invite` (v1, `0006:295`) masih bisa dipanggil (`0005:636` GRANT)
    dan melewati cek v2 (`ALREADY_MEMBER`, `AUDITOR_CONFLICT`, validasi nama/HP/rumah).
- **Dampak:** pengambilalihan komplek oleh orang luar; pengalihan uang iuran; warga asli
  kehilangan kendali. Sulit dipulihkan kalau ketua asli ikut diberhentikan.
- **Perbaikan yang disarankan (server):**
  1. Undangan pengurus terikat ke orang: saat membuat link, pengurus wajib memilih warga yang
     sudah terdaftar (`target_user_id`) atau mengisi email Google tujuan. `accept_committee_invite_v2`
     menolak bila `app.current_email()` / `current_app_user_id()` tidak cocok (`INVITE_NOT_FOR_YOU`).
  2. Tolak akun anonim dan akun HP Pos: tambahkan helper `app.is_anonymous_identity()` yang membaca
     `auth.jwt() -> 'firebase' ->> 'sign_in_provider' = 'anonymous'` atau `jwt_kind() = 'pos'`
     (pola sudah ada di `_create_complex_impl`, `0057:55`). Pakai di semua RPC penerimaan undangan.
  3. Status baru `menunggu_konfirmasi`: setelah link diterima, jabatan belum aktif sampai pengurus
     yang membuat undangan (atau ketua) menekan "Konfirmasi". Notifikasi ke semua pengurus.
  4. Masa berlaku default turun ke 24 jam; maksimal 3 undangan pengurus aktif per komplek;
     batas `create_committee_invite` 5 per hari per komplek.
  5. Batas percobaan di `accept_committee_invite_v2` dan `accept_guard_invite`:
     `check_rate_limit('accept_invite:'||sub, 10, '1 hour')` dan per IP.
  6. Pengurus yang belum 7 hari menjabat tidak boleh membuat undangan pengurus, mengusulkan
     pemberhentian, atau mengubah rekening (masa tunggu).
  7. Cabut `accept_committee_invite` v1 (`REVOKE ... FROM authenticated` lalu `DROP FUNCTION`)
     setelah memastikan aplikasi tidak memanggilnya.
- **Perbaikan (aplikasi):** layar "Undang pengurus" wajib memilih warga dari daftar; tampilkan
  peringatan "Jangan kirim link ini ke grup"; kartu "Menunggu konfirmasi" di beranda pengurus.
- **Cara menguji (pgTAP):**
  - Akun dengan klaim `sign_in_provider = anonymous` memanggil `accept_committee_invite_v2` →
    `ANONYMOUS_NOT_ALLOWED`.
  - Undangan untuk user A diterima user B → `INVITE_NOT_FOR_YOU`.
  - Setelah diterima, `app.is_executive_committee` untuk penerima masih FALSE sampai dikonfirmasi.
  - Pengurus berumur < 7 hari memanggil `create_committee_invite` → `TOO_NEW`.
  - `accept_committee_invite` (v1) tidak bisa dipanggil `authenticated`.

### AB-02 — Rekening tujuan iuran bisa diganti diam-diam oleh satu pengurus

- **Tingkat:** Kritis · **Pelaku:** P (atau penyerang AB-01)
- **Skenario serangan:** satu pengurus mengubah nomor rekening "Bendahara" menjadi rekening
  pribadinya. Perubahan berlaku seketika untuk semua warga, tanpa pemberitahuan ke pengurus lain
  atau warga. Warga mentransfer iuran ke rekening baru. Karena perubahan dilakukan di baris yang
  sama (`UPDATE`), riwayat pembayaran lama ikut tampil dengan nomor rekening baru.
- **Bukti di kode:** `0058_guard_pin_house_watch_and_committee_access.sql:1582` `upsert_bank_account`:
  cukup `is_executive_committee`; cabang `UPDATE bank_accounts SET bank_name, account_number_masked,
  holder_name ...` langsung (sekitar baris `1617-1625`); hanya tulis `audit_logs`, tanpa notifikasi,
  tanpa persetujuan kedua, tanpa masa tunggu.
- **Dampak:** uang iuran dialihkan. Jenis penipuan yang paling merugikan dan paling sulit ditarik
  kembali.
- **Perbaikan (server):**
  1. Nomor rekening yang sudah dipakai **tidak boleh diubah di tempat**. Perubahan = rekening baru
     berstatus `menunggu_persetujuan`, rekening lama tetap aktif.
  2. Rekening baru aktif hanya setelah disetujui pengurus lain (bukan pengusul), dan baru tampil ke
     warga setelah masa tunggu 24 jam. Pola persetujuan kedua sudah ada di `approve_second_expense`.
  3. Notifikasi wajib ke semua pengurus dan pengumuman otomatis ke semua warga saat rekening
     tujuan berubah ("Rekening iuran berubah dari BCA ...1234 ke BRI ...5678, disetujui oleh X dan Y").
  4. Komplek dengan satu pengurus: tetap masa tunggu 24 jam + pengumuman otomatis.
  5. `submit_payment_idempotent` menolak `p_bank_account_id` yang masih `menunggu_persetujuan`.
- **Perbaikan (aplikasi):** di layar bayar, tampilkan label "Rekening baru sejak <tanggal>" selama
  14 hari setelah perubahan; tombol salin nomor rekening menampilkan nama pemilik dengan jelas.
- **Cara menguji:** pgTAP: pengurus A mengubah rekening → rekening lama tetap dipakai, rekening baru
  `menunggu_persetujuan`; pengurus A menyetujui sendiri → `SAME_OFFICER`; pengurus B menyetujui →
  aktif setelah 24 jam (uji dengan `now()` tiruan atau kolom `active_from`); ada baris
  `notification_outbox` untuk semua pengurus dan pengumuman.

### AB-03 — Akun Firebase anonim tanpa batas diperlakukan seperti pengguna biasa; pendaftaran jadi celah tebak kode komplek **[LANJUTAN dari T-22 dan TA-04]**

- **Tingkat:** Kritis · **Pelaku:** L2, L3
- **Skenario serangan:**
  1. Orang luar memakai API key Firebase dari APK untuk membuat akun anonim lewat REST
     (`accounts:signUp`), lalu memanggil `firebase-set-claims` untuk mendapat `role: authenticated`.
     Ulangi sebanyak yang dia mau: setiap akun = kuota rate limit baru.
  2. Dengan akun itu dia memanggil `submit_registration_v2` atau `submit_registration_by_address`
     dengan kode komplek acak. Error `COMPLEX_NOT_FOUND` vs error lain memberi tahu kode mana yang
     benar. Dua RPC ini **tidak punya rate limit**, jadi batas di `lookup_complex_server` (TA-04)
     bisa dilewati sepenuhnya.
  3. Kode 6 karakter dari 31 huruf ≈ 887 juta kombinasi. Dengan banyak komplek terdaftar, peluang
     kena naik sebanding jumlah komplek. Setelah kode ketemu, lanjut ke AB-09 (pendaftaran palsu).
- **Bukti di kode:**
  - `supabase/functions/firebase-set-claims/index.ts:49-104`: setiap token Firebase valid
    (termasuk anonim) diberi `role: authenticated`; tidak ada rate limit, tidak ada App Check.
  - `0060_ka01_pending_registrant_flow.sql:154` `submit_registration_v2`: hanya `v_sub IS NULL`;
    `:192` membedakan `COMPLEX_NOT_FOUND`. Tidak ada pengecekan anonim.
  - `0006_firebase_identity.sql:398` `submit_registration_by_address` (RPC lama, masih dipanggil
    aplikasi di `lib/data/services/supabase_rpc_gateway.dart:1029`): sama, tanpa batas.
  - `0060:316` `resubmit_registration` juga membedakan `COMPLEX_NOT_FOUND` tanpa batas (ditemukan di putaran 1).
  - `0073_ta04_rate_limit_cleanup_and_ip.sql:43-110`: batas hanya di `lookup_complex_server`.
  - `generate_join_code(6)` (`0005:119`).
  - Tidak ada `firebase_app_check` di `pubspec.yaml`.
- **Dampak:** kode komplek bisa ditemukan orang luar; pintu masuk untuk AB-09, AB-13, AB-19.
  Perbaikan TA-04 tidak efektif selama dua RPC ini terbuka.
- **Perbaikan (server):**
  1. Helper `app.is_anonymous_identity()` (lihat AB-01). Semua RPC milik warga/pengurus
     (`submit_registration_*`, `accept_*_invite`, `submit_*`, `trigger_emergency_alert`, dll.)
     menolak akun anonim yang **bukan** HP Pos terpasang. Akun anonim hanya boleh memanggil
     `pair_pos_device`, RPC satpam lewat HP Pos, `log_client_error`, `lookup_complex_server`.
  2. Satukan pencarian kode: `submit_registration_v2` dan `submit_registration_by_address` memanggil
     helper yang sama dengan `lookup_complex_server` (termasuk batas `lookup_miss`). Kode salah
     selalu dibalas pesan umum yang sama dengan error validasi lain bila sudah melewati batas.
  3. Batas global per kode yang tidak ditemukan dan per IP (sudah disarankan di TA-04 butir 3,
     belum dikerjakan).
  4. Kode komplek baru 8 karakter (TA-04 butir 4 menunggu keputusan Bams). Kode lama tetap berlaku
     sampai ketua menekan "Ganti kode" (`rotate_join_code` sudah ada).
  5. `firebase-set-claims`: rate limit per IP dan per UID (simpan hitungan di tabel lewat service
     role), dan berikan `kind: 'anon'` untuk akun anonim yang belum dipasangkan, supaya server
     bisa membedakan.
  6. Aktifkan **Firebase App Check** (Play Integrity untuk Android, reCAPTCHA Enterprise untuk web)
     dan verifikasi token App Check di `firebase-set-claims`. Batasi pembuatan akun anonim di
     konsol Firebase (kuota per IP).
- **Perbaikan (aplikasi):** pasang `firebase_app_check`; kirim header App Check ke
  `firebase-set-claims`. Alur warga wajib Google; alur anonim hanya untuk HP Pos.
- **Cara menguji:** pgTAP: JWT tiruan dengan `firebase.sign_in_provider = anonymous` memanggil
  `submit_registration_v2` → `ANONYMOUS_NOT_ALLOWED`; 11 kode salah dari satu sub lewat
  `submit_registration_v2` → `RATE_LIMITED`; `lookup_miss` terhitung juga dari RPC pendaftaran.
  Deno test untuk `firebase-set-claims`: token tanpa App Check → 401.

### AB-04 — Storage bersama bisa dipenuhi satu warga; semua komplek gagal unggah

- **Tingkat:** Kritis · **Pelaku:** W, S, P (satu akun di komplek mana pun)
- **Skenario serangan:** warga mengunggah ribuan file 1 MB ke folder `payment-proofs/<komplek>/<userId>/`,
  `complaints/<komplek>/...` atau `avatars/<komplek>/...` langsung lewat Storage API (tidak perlu
  mengirim pembayaran/keluhan). Tidak ada batas jumlah file, tidak ada kaitan wajib ke baris data.
  Free tier 1 GB habis kira-kira setelah 1.000 file. Setelah itu unggah bukti bayar, foto patroli
  dan selfie absen **di semua komplek** gagal.
- **Bukti di kode:**
  - `0065_ta01_rls_initplan_and_indexes.sql:672` policy `rls_storage_complex_insert`: syaratnya
    hanya folder komplek dan folder akun/rumah; tidak ada batas jumlah atau ukuran total.
  - `0008_rls_hardening_rpcs_and_indexes.sql:996-1004`: batas ukuran per file (512 KB/1 MB) dan
    MIME dipasang dengan `ON CONFLICT (id) DO NOTHING`. Kalau bucket sudah dibuat lewat dashboard
    sebelumnya, batas ini **tidak pernah terpasang**. `supabase/config.toml:33` memakai 5 MiB.
  - `supabase/functions/archive-photos/index.ts:160-176`: saat storage 85–95%, yang dipindahkan
    hanya `patrol-photos`. Bukti bayar, keluhan dan avatar tidak pernah dibersihkan, jadi file
    sampah tetap tinggal dan foto patroli asli yang dikorbankan.
  - Tidak ada policy DELETE dan tidak ada job pembersih file yatim.
  - Sifat `public = FALSE` bucket juga dipasang dengan `ON CONFLICT DO NOTHING` (`0008:996-1004`). Kalau
    bucket produksi dibuat publik lewat dashboard, bukti bayar dan selfie bisa dibuka siapa pun yang
    tahu alamatnya (putaran 6). Migrasi perbaikan juga harus memaksa `public = FALSE`.
- **Dampak:** layanan berhenti untuk semua komplek (bukan hanya komplek penyerang). Proyek free
  tier yang melewati kuota juga bisa dibatasi oleh Supabase.
- **Perbaikan (server):**
  1. Kuota per akun dan per komplek di policy INSERT: fungsi `app.storage_quota_ok(bucket, sub)`
     yang menghitung `storage.objects` milik `owner_id = current_sub()` dalam 24 jam (mis. maks
     30 file/hari untuk warga, 300 untuk HP Pos) dan total byte per komplek (mis. 100 MB).
  2. Migrasi yang **memaksa** batas bucket: `UPDATE storage.buckets SET file_size_limit = ...,
     allowed_mime_types = ...` (bukan hanya `ON CONFLICT DO NOTHING`).
  3. Job harian `app.job_cleanup_orphan_uploads()`: hapus objek > 48 jam yang tidak dirujuk oleh
     `payments.proof_url`, `complaints.before_photo_url/after_photo_url`, `users.avatar_url`,
     `attendance.selfie_url`, `patrol_photos.photo_url`, `transactions` (bukti pengeluaran).
  4. Alarm kuota per komplek di `quota-check`: kirim notifikasi ke pengurus komplek yang
     pemakaiannya melonjak, bukan hanya angka global.
  5. Jangka menengah: Edge Function `upload-sign` yang mengeluarkan signed upload URL satu kali
     pakai setelah cek kuota, lalu cabut INSERT langsung dari `authenticated`.
- **Perbaikan (aplikasi):** kompres gambar sebelum unggah (sudah ±70 KB untuk patroli; samakan
  untuk bukti bayar dan keluhan); tampilkan pesan jelas saat `STORAGE_QUOTA`.
- **Cara menguji:** pgTAP dengan skema `storage` tiruan (pola sudah ada di tes KA-04): unggahan ke-31
  dalam sehari ditolak; objek yatim > 48 jam terhapus oleh job; objek yang dirujuk tidak terhapus.

### AB-05 — Tombol darurat bisa ditekan tanpa batas; HP Pos dan semua pengurus dibanjiri alarm

- **Tingkat:** Kritis · **Pelaku:** W (termasuk anak yang memegang HP orang tua)
- **Skenario serangan:** warga memanggil `trigger_emergency_alert` berulang dengan
  `p_client_operation_id` baru setiap kali. Setiap panggilan membuat alarm baru, 1 baris outbox
  untuk HP Pos + 1 baris per pengurus, dan **setiap baris memicu satu panggilan Edge Function
  `send-push` seketika** lewat `pg_net`. 100 tekanan = ratusan alarm berbunyi keras di pos dan HP
  pengurus. Setelah beberapa kali, satpam dan pengurus mulai mengabaikan alarm, padahal itu fitur
  keselamatan utama.
- **Bukti di kode:**
  - `0068_f11_committee_access_guardrails.sql:388` `trigger_emergency_alert`: tidak ada batas,
    tidak ada cek alarm aktif untuk rumah yang sama; status langsung `guard_responding` bila ada
    satpam yang absen (masalah K-06 lama).
  - `0047_fcm_dedup_and_pos_alerts.sql:76` `trg_outbox_on_emergency_alert`: 1 baris `pos` + 1 baris
    per pengurus.
  - `0010_edge_function_cron_schedules.sql:131-155` `trg_dispatch_urgent_outbox`: setiap baris
    `darurat` memanggil Edge Function sendiri.
- **Dampak:** alarm palsu massal, kelelahan alarm, kuota Edge Function dan FCM terkuras (lihat AB-13).
- **Perbaikan (server):**
  1. Satu alarm aktif per rumah: kalau sudah ada alarm `sent/guard_responding` untuk rumah itu
     dalam 10 menit terakhir, kembalikan alarm yang sama (tidak membuat baru, tidak kirim ulang).
  2. Batas per akun: maks 3 alarm per jam dan 5 per hari; lebih dari itu tetap dicatat tetapi
     ditandai `perlu_konfirmasi` dan tidak memicu push urgent; pengurus mendapat satu ringkasan.
  3. Kolom `is_false_alarm` + RPC `mark_false_alarm` untuk satpam/pengurus; akun dengan ≥ 3 alarm
     palsu dalam 30 hari harus mengonfirmasi ulang (tekan dan tahan dua kali) dan pengurus diberi tahu.
  4. Kirim push urgent per alarm, bukan per baris outbox: trigger dispatch cukup sekali per
     `alert_id` (Edge Function mengambil semua baris alarm itu sekaligus).
- **Perbaikan (aplikasi):** setelah alarm terkirim, tombol berubah jadi "Alarm sudah terkirim —
  Batalkan alarm" (bukan kirim lagi); tahan 3 detik; tampilkan riwayat alarm sendiri.
- **Cara menguji:** pgTAP: dua panggilan dengan op id berbeda untuk rumah yang sama dalam 10 menit →
  `alert_id` sama, hanya satu set baris outbox; panggilan ke-4 dalam satu jam → status
  `perlu_konfirmasi`, tidak ada outbox `darurat` baru.

---

## 3. Tinggi

### AB-06 — Kirim bukti bayar tanpa batas lewat bulan fiktif; bendahara dibanjiri

- **Tingkat:** Tinggi · **Pelaku:** W
- **Skenario serangan:** warga mengirim `submit_payment_idempotent` dengan `p_billing_months`
  berisi bulan yang **tidak punya tagihan** (mis. `2031-01-01`). Hitungan `unpaid = 0` dan
  `blocked = 0`, jadi cek `ALREADY_SUBMITTED` tidak terpicu. Pembayaran `pending` tetap dibuat dan
  bendahara mendapat push "Bukti pembayaran iuran baru". Ulangi dengan op id baru tanpa batas.
  Bukti foto juga **tidak wajib** (`p_proof_url` boleh kosong). Nominal di pesan push bebas diisi
  (mis. Rp999.999.999).
- **Bukti di kode:** `0067_fix_proof_owner_and_onboarding_order.sql:11` versi terakhir
  `submit_payment_idempotent`:
  - `:97` bukti hanya divalidasi **kalau** ada; tidak wajib.
  - `:140-148` `ALREADY_SUBMITTED` hanya bila `v_unpaid_count = 0 AND v_blocked_count > 0`.
  - `:150-160` batas revisi hanya untuk bulan yang punya tagihan `unpaid`.
  - `:222-229` notifikasi ke bendahara setiap kali.
  - Panjang array bulan dan nominal tidak dibatasi.
  - Saat disetujui, `verify_payment_atomic` menolak dengan `NOTHING_TO_PAY` (`0068:689`), jadi uang
    tidak salah catat, tetapi antrean dan notifikasi sudah terlanjur penuh.
- **Dampak:** daftar verifikasi bendahara berisi ratusan entri sampah; bukti asli tenggelam;
  notifikasi diabaikan.
- **Perbaikan (server):**
  1. Tolak bila **ada satu pun** bulan di `p_billing_months` yang tidak punya tagihan `unpaid`
     milik rumah itu (`MONTH_NOT_BILLED`). Untuk bayar di muka, buat jalur resmi terpisah.
  2. `p_proof_url` wajib untuk pembayaran transfer.
  3. `array_length(p_billing_months) <= 24`; `p_total_transfer_idr` maksimal mis. 50× total tagihan
     yang dipilih (`AMOUNT_OUT_OF_RANGE`).
  4. Maksimal 3 pembayaran `pending` per rumah sekaligus, dan rate limit 10 kiriman per jam per akun.
  5. Notifikasi ke bendahara digabung: satu push per rumah per 30 menit (cek outbox `payment_submitted`
     terakhir untuk rumah itu).
- **Perbaikan (aplikasi):** pemilih bulan hanya menampilkan bulan bertagihan; tombol kirim terkunci
  sampai foto bukti ada.
- **Cara menguji:** pgTAP: bulan tanpa tagihan → `MONTH_NOT_BILLED`; tanpa bukti → `PROOF_REQUIRED`;
  pending ke-4 → `TOO_MANY_PENDING`; dua kiriman dalam 30 menit hanya menghasilkan satu baris outbox.

### AB-07 — Bukti bayar sama bisa dipakai ulang; hash dari aplikasi, tidak dicek saat disetujui **[LANJUTAN dari KA-04]**

- **Tingkat:** Tinggi · **Pelaku:** W
- **Skenario serangan:**
  1. Warga mengirim screenshot transfer yang sama untuk bulan berikutnya, tetapi memotong 1 piksel
     atau mengompres ulang, atau cukup mengirim `p_proof_sha256` palsu. Hash dihitung di aplikasi
     dan dipercaya server.
  2. Kalaupun hash sama, server hanya memberi tanda "mencurigakan", tetap masuk antrean, dan
     `verify_payment_atomic` **tidak memeriksa duplikat lagi** saat disetujui.
  3. Bukti dari komplek lain (penghuni di dua komplek) tidak terdeteksi karena cek per komplek.
  4. `proof_dhash` (tanda perseptual) dan `bank_reference` (nomor referensi bank) disimpan tetapi
     tidak pernah dibandingkan di server.
- **Bukti di kode:** `0067:163-169` (hash hanya dicek kalau dikirim, hanya `status <> 'rejected'`,
  hanya komplek sama, hasilnya `v_reasons`, bukan tolak); tidak ada pembandingan `proof_dhash`
  atau `bank_reference` di fungsi mana pun (`grep bank_reference` hanya muncul di insert).
  `app.verify_payment_atomic_impl` (`0068:580`) tidak menyentuh hash.
- **Dampak:** iuran tercatat lunas tanpa uang masuk; kas tidak cocok dengan mutasi bank.
- **Perbaikan (server):**
  1. Pakai hash yang dihitung server: Supabase Storage menyimpan `metadata->>'eTag'` (MD5 isi file)
     dan `metadata->>'size'` di `storage.objects`. Simpan keduanya ke `payments.proof_etag` saat
     `submit_payment_idempotent` membaca objek (`:116-131` sudah membaca baris objek), dan
     abaikan `p_proof_sha256` dari klien untuk keputusan.
  2. Indeks unik parsial: satu `proof_etag` hanya boleh dipakai oleh satu pembayaran
     `approved/underpaid` di **seluruh** project (bukan per komplek). Kiriman kedua → `DUPLICATE_PROOF`
     (tolak), kecuali pembayaran pertama ditolak.
  3. `bank_reference` dinormalisasi (huruf besar, tanpa spasi) dan unik per rekening tujuan untuk
     status `pending/approved/underpaid`.
  4. Edge Function `proof-fingerprint` (dipanggil trigger saat objek bukti masuk) menghitung dHash
     di server dan membandingkan jarak Hamming ≤ 6 dengan 500 bukti terakhir komplek → tanda
     "mirip bukti lama" yang wajib dikonfirmasi pemverifikasi.
  5. `verify_payment_atomic` menolak menyetujui bila ada tanda duplikat dan pemverifikasi tidak
     mengisi alasan (`p_override_reason`).
- **Perbaikan (aplikasi):** di layar verifikasi, tampilkan bukti lama yang mirip berdampingan.
- **Cara menguji:** pgTAP: dua pembayaran dengan `proof_etag` sama → kedua ditolak `DUPLICATE_PROOF`;
  `bank_reference` sama ke rekening sama → ditolak; menyetujui pembayaran bertanda duplikat tanpa
  alasan → gagal.

### AB-08 — Kuota 3x revisi bukti per rumah bisa dihabiskan orang lain; kelebihan bayar besar jadi kredit

- **Tingkat:** Tinggi · **Pelaku:** W (anggota rumah lain, penyewa yang sudah keluar, atau anggota palsu dari AB-09)
- **Skenario serangan:**
  1. Batas "maksimal 3x revisi per bulan" dihitung per **rumah**, bukan per pengirim. Penyewa
     atau anggota keluarga yang iseng mengirim 3 bukti sampah, pengurus menolak semuanya, lalu
     pemilik rumah yang jujur terkena `REVISION_LIMIT_REACHED` dan tidak bisa bayar lewat aplikasi.
  2. Warga mengisi nominal transfer jauh di atas tagihan (mis. Rp10 juta untuk iuran Rp150 ribu)
     dengan bukti palsu yang meyakinkan. Kalau pemverifikasi lengah, selisihnya otomatis menjadi
     `house_credits` dan dipakai untuk tagihan bulan-bulan berikutnya.
- **Bukti di kode:** `0067:150-160` (hitung `payments.status = 'rejected'` per `house_id`);
  `0068:742-775` (surplus otomatis menjadi `house_credits` tanpa batas dan tanpa persetujuan kedua).
- **Dampak:** warga jujur terkunci dari pembayaran; kredit fiktif besar.
- **Perbaikan (server):**
  1. Hitung batas revisi per `(house_id, submitted_by, bulan)`, dan tambahkan batas rumah yang
     lebih longgar (mis. 6).
  2. Pengurus bisa mereset batas lewat RPC `reset_payment_revision_limit(house, month)` (tercatat
     di audit).
  3. Surplus di atas mis. 3× tagihan atau di atas Rp1 juta tidak otomatis menjadi kredit: status
     `menunggu_persetujuan_kedua` dan harus disetujui pengurus lain.
- **Perbaikan (aplikasi):** saat warga terkena batas, tampilkan siapa yang mengirim 3 bukti
  sebelumnya dan tombol "Minta bendahara buka batas".
- **Cara menguji:** pgTAP: penyewa ditolak 3x → pemilik masih bisa kirim; surplus Rp5 juta →
  tidak ada baris `house_credits` sampai persetujuan kedua.

### AB-09 — Pendaftaran warga palsu / massal dan spam notifikasi ketua; RPC lama tanpa validasi masih aktif

- **Tingkat:** Tinggi · **Pelaku:** L2, L3 (memegang kode komplek dari grup WA atau AB-03)
- **Skenario serangan:**
  1. Dengan kode komplek, orang luar mendaftar sebagai pemilik rumah orang lain. Pemilik asli tidak
     diberi tahu; yang muncul hanya bendera `owner_conflict` di layar pengurus.
  2. Satu akun bisa membatalkan lalu mendaftar ulang berkali-kali (`cancel_my_registration` →
     `submit_registration_v2`); setiap daftar mengirim push "Pendaftaran warga baru" ke ketua.
     Dengan banyak akun anonim (AB-03), antrean pendaftaran berisi ratusan nama palsu.
  3. RPC lama `submit_registration_by_address` masih aktif dan **tidak punya validasi apa pun**:
     nama/HP bebas, `member_type` bebas, tidak ada cek pendaftaran ganda, tidak idempoten. Satu
     akun bisa membuat ribuan baris `registration_requests`.
  4. Kalau pengurus menyetujui pendaftar palsu untuk rumah orang lain, pendaftar itu bisa melihat
     tagihan rumah tersebut, nomor kontak seluruh warga (AB-12), dan bisa menekan alarm darurat
     atas nama rumah itu.
- **Bukti di kode:**
  - `0060:154-301` `submit_registration_v2`: tidak ada rate limit; notifikasi ketua setiap kiriman
    (sekitar `:290-296`).
  - `0060:351` `cancel_my_registration`; tidak ada pembatas siklus batal–daftar.
  - `0006_firebase_identity.sql:398` `submit_registration_by_address` (tanpa validasi), GRANT di
    `0005:638`, dipanggil aplikasi di `supabase_rpc_gateway.dart:1029`.
- **Dampak:** antrean pengurus penuh sampah; peluang pengurus salah menyetujui; orang luar masuk
  ke data komplek.
- **Perbaikan (server):**
  1. Alihkan `submit_registration_by_address` ke logika `submit_registration_v2` (atau cabut
     setelah aplikasi berhenti memakainya).
  2. Rate limit: 3 pendaftaran per akun per hari, 20 pendaftaran baru per komplek per jam
     (lebih dari itu masuk antrean tanpa notifikasi dan pengurus diberi satu ringkasan).
  3. Notifikasi ketua digabung: maksimal satu push per 15 menit per komplek ("5 pendaftaran baru").
  4. Pendaftaran sebagai **pemilik** untuk rumah yang sudah punya pemilik aktif: kirim notifikasi
     ke pemilik aktif ("Ada yang mendaftar sebagai pemilik rumah Anda") dan wajibkan persetujuan
     pemilik atau dua pengurus.
  5. Wajib akun non-anonim (AB-03).
- **Perbaikan (aplikasi):** layar persetujuan menampilkan email Google pendaftar, berapa kali akun
  itu mendaftar/batal, dan peringatan merah untuk konflik pemilik.
- **Cara menguji:** pgTAP: daftar–batal–daftar 4x dalam sehari → `RATE_LIMITED`; dua pendaftaran dalam
  15 menit → satu baris outbox; pendaftar pemilik untuk rumah yang punya pemilik → outbox ke pemilik;
  `submit_registration_by_address` dengan nomor HP salah → `INVALID_PHONE`.

### AB-10 — Semua satpam bisa dikunci PIN-nya terus-menerus dari satu HP Pos **[LANJUTAN dari T-21]**

- **Tingkat:** Tinggi · **Pelaku:** H, L3 (HP Pos yang dipasangkan orang luar, lihat AB-11), S
- **Skenario serangan:** dari HP Pos (atau sesi HP Pos yang dicuri), panggil `guard_check_in` dengan
  PIN salah untuk setiap satpam. Setelah 5 salah terkunci 5 menit, 6 salah 15 menit, mulai 7 salah
  **setiap** salah berikutnya mengunci 1 jam lagi. Cukup satu tebakan salah per jam per satpam untuk
  membuat semua satpam tidak bisa masuk shift. Penghitung salah hanya di-reset saat PIN benar.
- **Bukti di kode:** `0052_tinggi_idempotency_storage_cron_pin.sql:55-90` (`_guard_check_in_impl`,
  kunci di tabel `guards`, berlaku untuk semua perangkat). T-21 menyarankan kunci per pasangan
  perangkat+satpam; yang dikerjakan hanya kunci bertahap.
- **Dampak:** absen dan patroli berhenti; jadwal kacau; gaji dihitung salah.
- **Perbaikan (server):**
  1. Kunci per `(guard_id, pos_device_id/auth_sub)`: tabel `guard_pin_failures`. Salah dari HP Pos X
     tidak mengunci satpam saat memakai HP pribadinya atau HP Pos lain.
  2. Batas global per perangkat: HP Pos yang membuat > 10 PIN salah per jam (untuk satpam mana pun)
     dikunci sementara dan pengurus diberi notifikasi "HP Pos <label> mencoba banyak PIN salah".
  3. Penghitung salah turun kembali setelah 24 jam tanpa salah (bukan hanya saat PIN benar).
  4. Satpam yang terkunci tetap bisa masuk lewat akun pribadinya (Google) + PIN, sebagai jalan keluar.
- **Perbaikan (aplikasi):** tampilkan "PIN dikunci karena salah dari HP Pos <label>" kepada
  koordinator, dengan tombol "Buka kunci" dan "Cabut HP Pos".
- **Cara menguji:** pgTAP: 7 PIN salah dari pos A → satpam masih bisa masuk dari pos B dengan PIN benar;
  11 salah dari pos A dalam satu jam → pos A `POS_THROTTLED` dan ada outbox ke pengurus.

### AB-11 — HP Pos: QR bisa difoto, sesi tidak pernah kedaluwarsa, akses daftar rumah kosong 24 jam **[LANJUTAN dari F-10]**

- **Tingkat:** Tinggi · **Pelaku:** L3 (tamu/kurir yang memotret QR), H (HP Pos hilang), S
- **Skenario serangan:**
  1. Saat pengurus menampilkan QR pemasangan HP Pos di pos jaga, siapa pun yang memotretnya dalam
     10 menit bisa memasangkan HP-nya sendiri sebagai HP Pos (sampai 5 perangkat).
  2. Sesi HP Pos tidak pernah kedaluwarsa. HP Pos yang hilang atau sesinya disalin tetap aktif
     sampai pengurus sadar dan mencabutnya.
  3. HP Pos dianggap "satpam sedang bertugas" **24 jam sehari**, walau tidak ada satpam yang absen.
     Artinya HP Pos selalu bisa membaca daftar rumah yang sedang ditinggal (titip rumah) — informasi
     paling berharga untuk maling. HP Pos juga bisa membaca data semua warga (AB-12).
  4. `pair_pos_device` dengan `p_device_fingerprint` milik perangkat lain menimpa baris `devices`
     milik perangkat itu (`user_id` dikosongkan). RPC lama `register_post_device` (`0068:228`) melakukan
     hal yang sama tanpa QR dan tanpa batas 5 perangkat (putaran 1).
  5. Dengan akses HP Pos, orang luar juga bisa menutup alarm darurat (AB-31), mengajukan kasbon dan
     mengakhiri shift satpam mana pun (AB-27), dan mengirim patroli palsu (AB-28).
- **Bukti di kode:**
  - `0071_d07_pos_device_management.sql:140-215` `_pair_pos_device_impl` (masa berlaku 10 menit,
    batas 5 perangkat, `ON CONFLICT (complex_id, device_fingerprint) DO UPDATE SET ... user_id = NULL`
    di `:187-189`).
  - `0070_f10_house_watch_hardening.sql:51-66` `app.is_guard_on_duty`: `is_pos_device(...) OR ...`
    tanpa syarat absen.
  - `0008:10` `app.is_pos_device`: hanya `is_active`, tidak ada `last_seen_at`/kedaluwarsa.
- **Dampak:** orang luar mendapat daftar rumah kosong dan data kontak warga; satpam palsu bisa
  mengunci PIN (AB-10).
- **Perbaikan (server):**
  1. Pemasangan dua langkah: setelah QR dipindai, HP Pos baru berstatus `menunggu` dan pengurus
     harus menekan "Setujui HP ini" (menampilkan merek/model dan jam pindai). QR berlaku 3 menit.
  2. Akses data titip rumah dari HP Pos hanya saat ada satpam yang absen aktif **di HP Pos itu**
     (`attendance` dengan `device_id`/`auth_sub` HP Pos tersebut), bukan selamanya.
  3. HP Pos yang tidak aktif 72 jam otomatis nonaktif (`last_seen_at` sudah ada di `touch_pos_device`).
  4. `pair_pos_device` tidak boleh menimpa baris `devices` yang punya `user_id`; buat baris baru.
  5. Log akses: setiap pembacaan `list_active_house_watches` dari HP Pos dicatat ke audit; pengurus
     mendapat peringatan bila dibaca di luar jam shift.
- **Perbaikan (aplikasi):** layar QR memperingatkan "Jangan tampilkan QR di depan orang lain";
  daftar HP Pos menampilkan "terakhir aktif" dan tombol cabut yang mudah dijangkau.
- **Cara menguji:** pgTAP: HP Pos tanpa satpam absen memanggil `list_active_house_watches` →
  `FORBIDDEN`; HP Pos dengan `last_seen_at` 4 hari lalu → `is_pos_device` FALSE; pasang ulang dengan
  fingerprint perangkat pribadi → baris pribadi tidak berubah.

### AB-12 — Nomor HP, email dan kontak darurat seluruh warga bisa disedot satu akun

- **Tingkat:** Tinggi · **Pelaku:** W, S, H (termasuk pendaftar palsu yang lolos AB-09)
- **Skenario serangan:** satu akun warga/satpam/HP Pos memanggil REST
  `GET /rest/v1/users?select=full_name,phone,email,emergency_contact_name,emergency_contact_phone,pending_phone`
  dan mendapat data **semua** penghuni komplek. Data dipakai untuk spam WA, penipuan mengatasnamakan
  bendahara ("transfer iuran ke rekening ini"), atau dijual.
- **Bukti di kode:** `0065_ta01_rls_initplan_and_indexes.sql:95-97` `rls_users_read`:
  `complex_id = current_user_complex_id()` tanpa batas kolom/peran. Kolom yang disembunyikan hanya
  `auth_uid` (`0015_multi_tenant_hardening.sql:164`).
- **Dampak:** kebocoran data pribadi (UU PDP); bahan penipuan.
- **Perbaikan (server):**
  1. Sembunyikan kolom pribadi di REST: `REVOKE SELECT` lalu `GRANT SELECT (id, complex_id,
     full_name, primary_role, avatar_url, is_active, ...)` tanpa `phone`, `email`,
     `emergency_contact_*`, `pending_phone`.
  2. RPC `get_contact(p_user_id)` untuk yang memang butuh: pengurus (semua), satpam bertugas
     (hanya kontak rumah yang ada alarm/titip rumah aktif), warga (hanya pengurus). Batas 30
     pembacaan per jam per akun dan dicatat di audit.
  3. Periksa juga tabel lain yang membawa nomor HP (`tenants`, `guards`, `house_watches`,
     `registration_requests`) dengan pola sama. Putaran 1 memastikan `guards` (nomor HP satpam) dan
     `emergency_alerts` (rumah mana yang pernah membunyikan alarm, beserta catatannya) bisa dibaca semua
     anggota komplek (`0065:274`, `0065:418`).
- **Perbaikan (aplikasi):** ubah semua `select` ke tabel `users` yang memakai kolom kontak menjadi
  panggilan `get_contact`; nomor WA ditampilkan sebagai tombol "Hubungi" tanpa membuka nomor penuh
  untuk warga biasa.
- **Cara menguji:** pgTAP: warga biasa `SELECT phone FROM users` → error `42501`; `get_contact` untuk
  warga lain oleh warga biasa → `FORBIDDEN`; oleh pengurus → berhasil dan tercatat di audit.

### AB-13 — Biaya/kuota layanan bisa dihabiskan orang luar (Edge Function publik, realtime, set-claims)

- **Tingkat:** Tinggi · **Pelaku:** L1, L2
- **Skenario serangan:**
  1. Semua Edge Function dipasang `verify_jwt = false`. Orang luar memukul URL
     `/functions/v1/send-push`, `/quota-check`, `/archive-photos`, `/firebase-set-claims` ribuan kali.
     Walau dijawab 401, setiap panggilan tetap dihitung sebagai invocation. Kuota free tier
     (500 ribu/bulan) bisa habis, dan setelah itu **push alarm darurat ikut berhenti**.
  2. `firebase-set-claims` dengan token anonim valid membaca tabel `pos_devices` dan memanggil
     Identity Toolkit setiap kali klaim belum sesuai — mahal per panggilan.
  3. Anon key bisa dipakai membuka banyak koneksi websocket Realtime (batas free tier ±200 koneksi
     serentak). Setelah penuh, warga asli tidak mendapat pembaruan langsung.
  4. Skema `graphql_public` ikut terbuka di API (`config.toml:9`), menambah permukaan serangan dan
     introspeksi skema.
  5. Spam yang memicu realtime (keluhan, alarm, pembayaran) membuat setiap HP di komplek
     menarik data ulang, sehingga kuota egress ikut naik (cek apakah delta sync TA-02 sudah
     mencakup semua tabel realtime).
- **Bukti di kode:** `supabase/config.toml:54-64` (`verify_jwt = false` untuk keempat fungsi);
  `firebase-set-claims/index.ts:14-29,49-90`; `config.toml:9,11`.
- **Dampak:** layanan berhenti atau tagihan naik bila sudah pindah ke paket berbayar.
- **Perbaikan (server/infra):**
  1. `send-push`, `quota-check`, `archive-photos` hanya dipanggil dari pg_cron/pg_net. Pasang
     `verify_jwt = true` dan panggil dengan service role JWT, sehingga permintaan tanpa JWT ditolak
     di gateway sebelum fungsi berjalan (tidak memakan waktu eksekusi).
  2. `firebase-set-claims`: App Check (AB-03), rate limit per IP/UID, dan cache hasil per UID
     (jangan panggil Identity Toolkit bila klaim sudah benar — sudah ada, pastikan pemeriksaan
     `pos_devices` juga di-cache 5 menit).
  3. Realtime: aktifkan "private channels only" / matikan akses publik Realtime di dashboard;
     klien hanya berlangganan setelah login. Batasi satu koneksi per sesi aplikasi.
  4. Hapus `graphql_public` dari `schemas` bila tidak dipakai, atau `DROP EXTENSION pg_graphql`.
  5. Pasang Spend Cap / alarm penggunaan di dashboard Supabase dan Firebase (Budget alert).
- **Perbaikan (aplikasi):** gabungkan langganan realtime ke satu channel per komplek; tunda
  hidrasi saat aplikasi di latar belakang.
- **Cara menguji:** Deno test: permintaan tanpa header ke `send-push` ditolak tanpa menjalankan
  logika; uji manual di staging: `curl` tanpa JWT ke fungsi → 401 dari gateway. Cek dashboard
  Realtime setelah perubahan.

### AB-14 — Link undangan satpam = kunci masuk akun satpam

- **Tingkat:** Tinggi · **Pelaku:** L3
- **Skenario serangan:** link undangan satpam yang diteruskan (atau difoto) bisa dipakai siapa pun,
  termasuk akun anonim, untuk menautkan diri ke data satpam dan memasang PIN baru. Setelah itu dia
  bisa absen atas nama satpam itu, membaca data komplek sebagai satpam, dan mengunci satpam asli.
- **Bukti di kode:** `0018_onboarding_invites_v2.sql:475` `accept_guard_invite`: cek kode,
  kedaluwarsa, PIN lemah; tidak ada cek anonim, tidak ada batas percobaan, tidak ada konfirmasi pengurus.
- **Dampak:** identitas satpam dibajak; absen dan gaji palsu.
- **Perbaikan (server):** sama dengan AB-01: tolak akun anonim, batas percobaan, masa berlaku 24 jam,
  dan status `menunggu_konfirmasi` sampai koordinator menekan "Benar, ini HP <nama satpam>".
  Notifikasi ke koordinator saat link dipakai.
- **Perbaikan (aplikasi):** layar undangan satpam menyarankan "Pindai langsung di HP satpam, jangan
  kirim lewat grup".
- **Cara menguji:** pgTAP: akun anonim menerima undangan satpam → `ANONYMOUS_NOT_ALLOWED`; sebelum
  dikonfirmasi, `guard_check_in` dari akun itu → `FORBIDDEN`.


### AB-26 — Satu pengurus bisa menghapus atau mengurangi tagihan rumahnya sendiri dan mencatat lunas tanpa uang

- **Tingkat:** Tinggi · **Pelaku:** P
- **Skenario serangan:** verifikasi transfer sudah melarang pengurus menyetujui pembayaran rumahnya
  sendiri. Tetapi ada jalan lain yang tidak dijaga, semuanya cukup satu pengurus dan tanpa
  pemberitahuan ke pengurus lain:
  1. Mencatat **bayar tunai** untuk rumahnya sendiri atau rumah teman tanpa ada uang masuk.
  2. **Menggabungkan** rumahnya ke rumah lain: semua tagihan `unpaid` rumah itu langsung berubah
     `exempt` (dihapuskan).
  3. Mengubah status rumahnya menjadi **kosong**: tagihan bulan berikutnya hanya iuran keamanan atau
     nol, tergantung pengaturan.
  4. Membuat iuran tambahan atau menaikkan tarif dengan nominal sangat besar untuk semua rumah.
  5. Menyetujui **kasbon** satpam tanpa batas nominal, termasuk yang diajukan atas nama satpam lewat
     HP Pos (AB-27).
  6. Mengubah saldo awal rekening kapan saja sebelum dikunci.
- **Bukti di kode:**
  - `0064_ka05_cash_payment_idempotent_and_reversal.sql:48` `record_cash_payment`: hanya
    `is_executive_committee`; tidak ada cek rumah sendiri (bandingkan `verify_payment_atomic`,
    `0068:640-690`, yang menolak `SELF_APPROVAL`).
  - `0058:4087` `merge_houses`: baris ke-34 fungsi `UPDATE public.bills SET status = 'exempt'`.
  - `0058:4044` `update_house_status` + `app.generate_monthly_bills_impl` (`0062:685`, cabang
    `vacant_mode`).
  - `0058:2208` `create_ad_hoc_fee`, `0058:2126` `set_fee_rate` (tidak ada batas atas atau persetujuan kedua).
  - `0058:2955` `request_cash_advance` (tanpa batas nominal) dan `0058:3017` `approve_cash_advance`
    (cukup satu pengurus).
  - `0058:1670` `set_opening_balance` (bisa diubah berulang sampai `is_locked`).
- **Dampak:** iuran tidak masuk tetapi tercatat lunas atau dihapus; kas tidak cocok; sulit dibuktikan
  karena hanya ada di audit log yang jarang dibaca.
- **Perbaikan (server):**
  1. `record_cash_payment`, `merge_houses`, `update_house_status` dan `reverse_cash_payment` menolak
     bila rumah sasaran adalah rumah pengurus itu (`SELF_HOUSE`), sama seperti verifikasi transfer.
  2. Menggabungkan rumah dan mengubah status ke `vacant` butuh persetujuan pengurus kedua
     (pola `approve_second_expense`), dan tagihan lama tidak dihapus otomatis: pengurus kedua yang
     memutuskan.
  3. Iuran tambahan dan kenaikan tarif di atas mis. 2× tarif sekarang butuh persetujuan kedua dan
     pengumuman otomatis ke warga.
  4. Kasbon: batas maksimal mis. 50% gaji bulanan satpam, maksimal 1 kasbon aktif per satpam,
     dan penyetuju bukan orang yang mengajukan.
  5. Ringkasan mingguan otomatis ke semua pengurus: daftar bayar tunai, penggabungan rumah,
     perubahan status rumah, kasbon dan perubahan saldo awal minggu itu.
- **Perbaikan (aplikasi):** tampilkan tanda "perlu persetujuan pengurus lain" dan daftar persetujuan
  yang menunggu di beranda pengurus.
- **Cara menguji:** pgTAP: bendahara mencatat bayar tunai untuk rumahnya sendiri → `SELF_HOUSE`;
  `merge_houses` tanpa persetujuan kedua → tagihan masih `unpaid`; kasbon di atas batas → `AMOUNT_TOO_HIGH`.

### AB-28 — Patroli bisa diselesaikan tanpa memindai QR titik dan tanpa shift aktif **[LANJUTAN dari AB-17]**

- **Tingkat:** Tinggi · **Pelaku:** S, H (termasuk HP Pos dari AB-11)
- **Skenario serangan:** setiap titik patroli punya `qr_secret`, tetapi server **tidak pernah memeriksanya**.
  `submit_patrol_photo_idempotent` hanya menerima `p_checkpoint_id` (boleh NULL) dan foto. Satpam bisa
  duduk di pos dan mengirim foto untuk semua titik, cukup tahu id titik dari aplikasi. Dari HP Pos,
  patroli bisa dikirim atas nama satpam mana pun, dan tidak dicek apakah satpam itu sedang shift.
- **Bukti di kode:** `0015_multi_tenant_hardening.sql:261-300` (`submit_patrol_photo_idempotent`, versi
  terakhir): tidak ada parameter atau pengecekan QR; `p_checkpoint_id IS NOT NULL AND NOT EXISTS ...`
  berarti NULL lolos; satpam dicek `is_pos_device OR user_id = current_app_user_id()` tanpa cek shift.
  `qr_secret` hanya disembunyikan dari REST (`0015:160-178`) dan tidak dipakai di fungsi mana pun.
- **Dampak:** laporan patroli palsu; warga dan pengurus merasa aman padahal titik tidak dikunjungi;
  penilaian dan gaji satpam tidak adil.
- **Perbaikan (server):**
  1. Tambah parameter `p_qr_token`: QR titik berisi token yang ditandatangani (`HMAC(qr_secret, checkpoint_id)`),
     dan server memeriksa tokennya. Lebih baik lagi: QR berganti tiap hari (token = HMAC dengan tanggal).
  2. `p_checkpoint_id` wajib.
  3. Satpam yang dikirimi patroli harus punya absen aktif (`attendance.logout_at IS NULL`) di komplek itu.
  4. Gabungkan dengan AB-17 (jarak GPS ke titik, foto tidak boleh dipakai ulang).
- **Perbaikan (aplikasi):** alur patroli: pindai QR dulu, baru kamera terbuka; tanpa QR tidak bisa kirim.
- **Cara menguji:** pgTAP: kirim patroli tanpa token QR → `QR_REQUIRED`; token salah → `QR_INVALID`;
  satpam tanpa absen aktif → `NO_ACTIVE_SHIFT`.

### AB-29 — Hapus akun melewati aturan berhenti jadi pengurus; komplek bisa tanpa ketua/bendahara

- **Tingkat:** Tinggi · **Pelaku:** P (pengurus yang ingin kabur), H (sesi HP yang dicuri)
- **Skenario serangan:** `resign_from_committee` menolak bila dia pengurus terakhir, ketua terakhir,
  atau sedang serah terima. Tetapi `request_account_deletion` langsung mengakhiri semua jabatan,
  menghapus nama, nomor HP dan email, dan memutus akun, **tanpa** pengecekan itu dan tanpa konfirmasi.
  Bendahara yang kasnya kurang bisa menghapus akun di tengah serah terima. Siapa pun yang memegang HP
  ketua sebentar bisa menghapus akunnya dan komplek tidak punya pengurus lagi.
- **Bukti di kode:** `0009_notifications_cron_and_pdp.sql:420-460` `request_account_deletion`
  (UPDATE `committee_terms` end_date, anonimkan `users`, tidak ada cek); bandingkan
  `0078:1809` `resign_from_committee` (`LAST_COMMITTEE`, `LAST_KETUA`, `HANDOVER_IN_PROGRESS`).
- **Dampak:** komplek terkunci tanpa pengurus (tidak bisa menyetujui warga, membayar gaji, mengubah
  rekening); jejak siapa yang memegang kas hilang dari tampilan.
- **Perbaikan (server):**
  1. `request_account_deletion` memanggil cek yang sama dengan `resign_from_committee` untuk setiap
     jabatan aktif; tolak dengan pesan "Serahkan jabatan dulu sebelum menghapus akun".
  2. Penghapusan berjalan setelah masa tunggu 7 hari (status `deletion_requested`), bisa dibatalkan,
     dan pengurus lain diberi tahu bila yang dihapus adalah pengurus.
  3. Tetap simpan nama asli di `committee_terms`/serah terima dalam bentuk tersegel untuk audit kas
     (dasar hukum: kewajiban pembukuan), dan jelaskan di kebijakan privasi.
- **Perbaikan (aplikasi):** konfirmasi dua langkah (ketik "HAPUS") dan pemeriksaan ulang login Google
  sebelum menghapus akun.
- **Cara menguji:** pgTAP: ketua satu-satunya memanggil `request_account_deletion` → `LAST_KETUA`;
  bendahara dengan serah terima berjalan → `HANDOVER_IN_PROGRESS`.

### AB-30 — Pengaturan komplek tanpa daftar kunci: batas selisih serah terima bisa dinaikkan untuk menutupi kas yang hilang

- **Tingkat:** Tinggi · **Pelaku:** P
- **Skenario serangan:** `update_complex_config` menerima kunci dan nilai apa pun (hanya
  `auditor_can_manage` yang dilarang). Bendahara yang akan menyerahkan jabatan dengan kas kurang
  Rp5 juta cukup mengatur `handover_variance_tolerance_idr` menjadi 100.000.000. Saat serah terima,
  selisih dianggap wajar dan tidak perlu dijelaskan. Kunci lain yang sama berbahayanya:
  `locked_rating_months` (membuka lagi penilaian satpam yang sudah dikunci) dan
  `max_extra_activities_per_day` (poin bonus satpam tanpa batas). Nilai JSON juga tidak dibatasi
  ukurannya, jadi bisa dipakai menggembungkan database.
- **Bukti di kode:** `0068:536` `update_complex_config` (cek `RESERVED_CONFIG_KEY` hanya untuk
  `auditor_can_manage`, lalu `INSERT ... ON CONFLICT DO UPDATE` untuk semua kunci);
  `0078:319` `app.handover_variance_tolerance` (default 10.000, dibaca dari `configurations`), dipakai di
  `confirm_handover_balance` dan `app.complete_committee_handover_impl`.
- **Dampak:** kas hilang lolos dari serah terima, padahal itu tujuan utama fitur serah terima v2.
- **Perbaikan (server):**
  1. Daftar kunci yang boleh diubah (allowlist) dengan tipe dan batas nilai per kunci; kunci lain
     ditolak `UNKNOWN_CONFIG_KEY`. Ukuran nilai maks 2 KB.
  2. `handover_variance_tolerance_idr` maks mis. Rp100.000, tidak bisa diubah selama ada serah terima
     berjalan, dan perubahannya butuh persetujuan pengurus kedua.
  3. `locked_rating_months` hanya bisa bertambah (tidak bisa membuka bulan yang sudah dikunci).
  4. Setiap perubahan pengaturan memberi tahu semua pengurus.
- **Cara menguji:** pgTAP: `update_complex_config('{"handover_variance_tolerance_idr": 100000000}')` →
  `CONFIG_OUT_OF_RANGE`; kunci tak dikenal → `UNKNOWN_CONFIG_KEY`; menghapus bulan dari
  `locked_rating_months` → ditolak.

### AB-31 — Alarm darurat dan keluhan bisa ditutup oleh satpam mana pun atau HP Pos mana pun

- **Tingkat:** Tinggi · **Pelaku:** S, H, L3 (HP Pos yang dipasangkan orang luar, AB-11)
- **Skenario serangan:**
  1. Warga menekan tombol darurat karena ada maling. Siapa pun yang memegang sesi HP Pos (termasuk
     HP Pos yang dipasangkan orang luar) atau akun satpam mana pun bisa langsung menutup alarm itu
     dengan status selesai. Satpam lain dan pengurus berhenti merespons.
  2. Satpam yang dikeluhkan warga (mis. tidur saat jaga) bisa menutup keluhan itu sendiri dengan foto
     apa saja, karena penutupan keluhan terbuka untuk semua sesi satpam, bukan hanya yang ditugaskan.
- **Bukti di kode:** `0058:3739` `resolve_emergency_alert` (`app.is_guard_session(...) OR
  is_executive_committee OR pelapor`); `0058:3655` `resolve_complaint` (`is_executive_committee OR
  is_guard_session OR assigned_to = user`). `is_guard_session` = HP Pos mana pun atau akun satpam mana pun
  (`0008:25`).
- **Dampak:** alarm darurat asli bisa dibungkam; keluhan tentang satpam hilang dari daftar.
- **Perbaikan (server):**
  1. Alarm: satpam/HP Pos hanya boleh mengubah status ke `guard_responding` atau `guard_arrived`;
     status selesai/palsu hanya oleh pelapor atau pengurus, atau oleh satpam dengan konfirmasi pelapor.
     Setiap penutupan memberi tahu pelapor dan pengurus ("Alarm ditutup oleh <nama> dari <perangkat>").
  2. Keluhan: satpam hanya bisa menutup keluhan yang ditugaskan kepadanya, dan keluhan berkategori
     satpam/keamanan hanya bisa ditutup pengurus. Pelapor selalu diberi tahu dan bisa membuka ulang
     (dengan batas AB-15).
- **Cara menguji:** pgTAP: HP Pos menutup alarm dengan status `resolved` → `FORBIDDEN`; satpam B
  menutup keluhan yang ditugaskan ke satpam A → `FORBIDDEN`; penutupan oleh pengurus membuat baris
  outbox untuk pelapor.

---

## 4. Sedang

### AB-15 — Laporan/keluhan spam, buka ulang tanpa batas, pelapor anonim terlihat semua pengurus **[LANJUTAN dari T-02]**

- **Tingkat:** Sedang · **Pelaku:** W, P
- **Skenario serangan:**
  1. Keluhan bernama tidak dibatasi jumlahnya. Satu warga bisa mengirim ratusan keluhan sehari
     (cukup 10 huruf per keluhan); setiap keluhan masuk realtime ke semua HP pengurus.
  2. Pelapor bisa membuka ulang keluhan yang sudah selesai tanpa batas (`reopen_complaint`).
  3. `before_photo_url` diterima apa adanya (bisa alamat situs luar atau file milik orang lain).
  4. Keluhan anonim tetap menyimpan `reporter_user_id`, dan **semua pengurus** bisa membacanya
     lewat REST. Keluhan anonim tentang pengurus bisa dibalas dengan intimidasi ke pelapornya.
  5. Foto keluhan disimpan di `complaints/<komplek>/<userId>/...`, dan bucket ini bisa dibaca serta
     didaftar isinya oleh semua anggota komplek (`0065:732-760`). Nama folder foto keluhan anonim
     langsung menunjukkan siapa pelapornya (putaran 6). Simpan foto keluhan anonim di folder acak.
- **Bukti di kode:** `0068:278` `submit_complaint` (batas hanya untuk anonim, `:340-352`);
  `0058:3708` `reopen_complaint` (tanpa batas); `0065:396-404` `rls_complaints_read`
  (`is_any_committee` melihat semua kolom termasuk `reporter_user_id`).
- **Perbaikan (server):**
  1. Batas: 5 keluhan per akun per hari, 3 buka ulang per keluhan, buka ulang hanya dalam 14 hari
     setelah selesai.
  2. Deteksi duplikat: keluhan dengan kategori dan teks hampir sama dari akun yang sama dalam 24 jam
     digabung (kembalikan id lama).
  3. `before_photo_url` wajib path `complaints/<komplek>/<userId>/...` yang ada di `storage.objects`
     dan dimiliki pemanggil (pola sama dengan bukti bayar di `0067:97-131`).
  4. Keluhan anonim: pindahkan `reporter_user_id` ke tabel terpisah `complaint_reporters` yang tidak
     bisa dibaca siapa pun lewat REST (hanya dipakai fungsi kuota). Kolom di `complaints` diisi NULL.
- **Perbaikan (aplikasi):** tombol kirim keluhan terkunci beberapa detik setelah kirim; keluhan
  serupa menyarankan "Tambahkan ke laporan yang sudah ada".
- **Cara menguji:** pgTAP: keluhan ke-6 dalam sehari → `RATE_LIMITED`; pengurus
  `SELECT reporter_user_id FROM complaints WHERE is_anonymous` → NULL; foto dari folder orang lain →
  `INVALID_PHOTO_PATH`.

### AB-16 — Foto keluhan dan avatar orang lain bisa ditimpa; tipe file hanya dari header

- **Tingkat:** Sedang · **Pelaku:** W
- **Skenario serangan:** policy UPDATE bucket `complaints` dan `avatars` hanya mengecek folder
  komplek, bukan pemilik file. Warga mana pun bisa menimpa foto keluhan tetangga (menghilangkan
  bukti) atau mengganti avatar orang lain dengan gambar tidak pantas. Bucket `expense-receipts`
  (bukti pengeluaran) juga bisa ditimpa oleh pengurus mana pun setelah pengeluaran dicatat.
  Tipe file hanya dicek dari header `Content-Type`, bukan isi file.
- **Bukti di kode:** `0065:702-740` `rls_storage_complex_update` (tanpa `owner_id = current_sub()`).
- **Perbaikan (server):**
  1. UPDATE `complaints`/`avatars` hanya bila `owner_id = app.current_sub()`; bukti pengeluaran
     dijadikan tulis-sekali seperti bukti bayar (keluarkan dari policy UPDATE).
  2. Path avatar wajib `avatars/<komplek>/<userId>/...` dan `split_part(name,'/',2) = current_app_user_id()`.
  3. Validasi isi file di Edge Function `upload-sign` (AB-04 butir 5) atau job yang membaca beberapa
     byte awal (magic bytes JPEG/PNG/WebP) dan menghapus yang bukan gambar.
- **Cara menguji:** pgTAP dengan `storage.objects` tiruan: warga B `UPDATE` objek milik warga A →
  0 baris; pengurus mengganti bukti pengeluaran lama → ditolak.

### AB-17 — Foto patroli dan selfie absen bisa dipalsukan (hash, GPS, foto lama)

- **Tingkat:** Sedang · **Pelaku:** S
- **Skenario serangan:**
  1. Cek foto patroli duplikat hanya dalam **ronde yang sama**. Satpam bisa memakai foto yang sama
     setiap malam di ronde berbeda, atau mengirim hash palsu.
  2. `p_is_mock_location`, koordinat GPS dan `p_client_captured_at` berasal dari aplikasi. Tidak ada
     batas bawah waktu ambil foto (foto kemarin boleh) dan tidak ada cek jarak ke titik patroli
     di server.
  3. `p_selfie_url` saat absen cukup string tidak kosong; tidak dicek ada di storage, milik siapa,
     atau baru diambil.
- **Bukti di kode:** `0012_patrol_round_upsert_and_offline_sync.sql:48,138-146`;
  `0058` `submit_patrol_photo_idempotent` (`p_client_captured_at > NOW() + 10 menit` saja);
  `0052:162-163` (`INSERT INTO attendance (..., selfie_url) VALUES (..., p_selfie_url)` tanpa validasi).
- **Dampak:** patroli dan absen palsu; gaji dan penilaian tidak adil; rasa aman palsu bagi warga.
- **Perbaikan (server):**
  1. Duplikat foto dicek per satpam untuk 30 hari terakhir memakai `eTag` server (AB-07 butir 1),
     bukan hash dari aplikasi.
  2. `client_captured_at` harus dalam jendela ronde (mis. tidak lebih tua dari 2 jam saat online;
     antrean offline boleh lebih tua tetapi ditandai `is_flagged`).
  3. Bandingkan GPS dengan koordinat `checkpoints` di server; jarak > 75 m atau akurasi > 100 m →
     `is_flagged` dengan alasan.
  4. `selfie_url` wajib path `selfies/<komplek>/<guardId>/...` yang ada di storage, dibuat < 10 menit
     sebelum absen.
- **Perbaikan (aplikasi):** kamera wajib dari aplikasi (tanpa pilih dari galeri) untuk patroli dan
  selfie; tampilkan tanda "foto ditandai" ke koordinator.
- **Cara menguji:** pgTAP: foto dengan eTag sama di ronde berikutnya → `DUPLICATE_PATROL_PHOTO`;
  GPS 500 m dari titik → `is_flagged = TRUE`; absen dengan selfie path tidak ada → `SELFIE_REQUIRED`.

### AB-18 — Spam notifikasi lain: ganti nomor WA, pengumuman, token push tanpa batas

- **Tingkat:** Sedang · **Pelaku:** W, P
- **Skenario serangan:**
  1. Warga memanggil `update_my_profile` berulang dengan nomor berbeda; setiap kali sekretaris
     mendapat push "Permintaan ganti nomor WA".
  2. Pengurus (atau akun dari AB-01) menerbitkan pengumuman berulang; setiap pengumuman membuat satu
     push per warga.
  3. Satu akun bisa menyimpan token push tanpa batas lewat REST (`push_tokens` FOR ALL untuk diri
     sendiri). Setiap kiriman ke akun itu di-fan-out ke semua token, memperbanyak panggilan FCM dan
     waktu Edge Function. Token yang ditolak FCM selain `UNREGISTERED` tidak dihapus.
- **Bukti di kode:** `0021_onboarding_resident_flow.sql:385-396`; `0068:181`
  `publish_announcement` (tanpa batas); `0065:546` `rls_push_tokens_self`;
  `send-push/index.ts:300-320` (hapus token hanya untuk `UNREGISTERED`).
- **Perbaikan (server):**
  1. Permintaan ganti nomor: maksimal 1 yang menunggu per akun; permintaan baru menggantikan yang
     lama tanpa push baru; maksimal 3 per minggu.
  2. Pengumuman: maks 5 per hari per komplek dengan push; lebih dari itu terbit tanpa push.
     Pengumuman "penting" maks 1 per hari.
  3. `push_tokens`: maks 3 token per `auth_sub` (hapus yang paling lama); tulis hanya lewat
     `upsert_push_token` (cabut INSERT/UPDATE langsung dari REST); validasi panjang token ≤ 4096.
  4. `send-push`: hapus juga token dengan error `INVALID_ARGUMENT`/`SENDER_ID_MISMATCH`.
- **Cara menguji:** pgTAP: 4 token untuk satu akun → tersisa 3; ganti nomor 2x berturut → satu baris
  outbox; pengumuman ke-6 hari itu → tidak ada baris outbox.

### AB-19 — Tabel yang tumbuh tanpa batas (tanda terima sinkron, sanggahan, umpan balik)

- **Tingkat:** Sedang · **Pelaku:** W, L2
- **Skenario serangan:** banyak RPC menulis baris baru setiap dipanggil dengan op id baru dan tidak
  pernah dibersihkan: `sync_queue_receipts` (setiap aksi), `invite_preview_attempts`, `app_feedback`
  (tanpa batas, `p_rating` tidak divalidasi), `payment_disputes` (sanggahan berkali-kali untuk satu
  pembayaran yang sama), `client_errors` (20/jam per akun, tetapi akun anonim baru = kuota baru dan
  `complex_id` boleh NULL). Database free tier 500 MB dipakai semua komplek.
- **Bukti di kode:** `0045:265` `submit_app_feedback`; `0044:423` `submit_payment_dispute` (tidak ada
  cek sanggahan yang sudah ada); `0009:471` `log_client_error`; job pembersih hanya untuk
  `notification_outbox`, `rpc_rate_limits` (`0073:126`) dan `client_errors` (`0074:14`).
- **Perbaikan (server):**
  1. Job harian: hapus `sync_queue_receipts` > 30 hari, `invite_preview_attempts` > 7 hari.
  2. `submit_payment_dispute`: satu sanggahan terbuka per pembayaran; `submit_app_feedback`:
     3 per hari per akun, `p_rating BETWEEN 1 AND 5`.
  3. `log_client_error`: tolak bila `current_user_complex_id()` NULL dan akun anonim belum dipasangkan;
     batas global 1.000 baris per jam.
  4. Pantau ukuran tabel di `quota-check` (laporkan 5 tabel terbesar).
- **Cara menguji:** pgTAP: sanggahan kedua untuk pembayaran sama → `DISPUTE_EXISTS`; umpan balik ke-4 →
  `RATE_LIMITED`; job pembersih menghapus baris tua dan menyisakan yang baru.

### AB-20 — Komplek palsu massal dengan akun Google baru

- **Tingkat:** Sedang · **Pelaku:** L2
- **Skenario serangan:** batas `create_complex` hanya per akun per hari. Dengan banyak akun Google,
  orang bisa membuat ratusan komplek palsu. Setiap komplek menambah baris konfigurasi, tagihan
  bulanan dari cron, dan mengisi direktori kode komplek (memperbesar peluang tebak kode di AB-03).
- **Bukti di kode:** `0057_fix_create_complex_ambiguous_complex_id.sql:55-70` (tolak anonim, batas
  per `created_by_auth_uid` per hari).
- **Perbaikan (server):** batas per IP (`app.client_ip()`) dan batas global (mis. 50 komplek baru per
  hari untuk seluruh project, sisanya masuk antrean persetujuan admin); komplek tanpa aktivitas
  (tidak ada rumah/warga) 30 hari otomatis dinonaktifkan dan dikecualikan dari cron tagihan.
- **Cara menguji:** pgTAP: 4 komplek dari IP sama dalam sehari → `RATE_LIMITED`; job menonaktifkan
  komplek kosong berumur 31 hari.

### AB-21 — Satu pengurus bisa memberhentikan pengurus lain lewat akun boneka

- **Tingkat:** Sedang (menjadi Kritis bila AB-01 belum diperbaiki) · **Pelaku:** P
- **Skenario serangan:** pemberhentian pengurus butuh pengusul dan penyetuju yang berbeda. Tetapi
  satu pengurus bisa membuat undangan pengurus, menerimanya dengan akun kedua miliknya, lalu
  memakai akun kedua untuk menyetujui pemberhentian ketua atau bendahara. Ketua juga bisa
  diberhentikan dengan cara ini.
- **Bukti di kode:** `0068:1035` `request_committee_removal` dan `0068:1106`
  `approve_committee_removal` (cukup `is_executive_committee` dan beda orang; tidak ada syarat umur
  jabatan atau jumlah penyetuju); `0058:1047` `create_committee_invite`.
- **Perbaikan (server):**
  1. Penyetuju pemberhentian harus sudah menjabat ≥ 30 hari dan bukan orang yang diundang oleh
     pengusul dalam 30 hari terakhir.
  2. Memberhentikan ketua butuh 2 penyetuju (atau semua pengurus lain bila hanya 2), plus
     pemberitahuan ke semua warga dan masa tunggu 48 jam di mana ketua bisa membatalkan dengan
     alasan.
  3. Notifikasi ke pengurus yang diusulkan saat usulan dibuat (sekarang hanya setelah disetujui).
- **Cara menguji:** pgTAP: pengurus yang baru diterima memanggil `approve_committee_removal` →
  `TOO_NEW`; pemberhentian ketua dengan satu penyetuju → status tetap `pending`.


### AB-27 — Satpam atau HP Pos bisa bertindak atas nama satpam lain

- **Tingkat:** Sedang · **Pelaku:** S, H
- **Skenario serangan:** banyak RPC satpam mengizinkan `is_guard_session` atau `is_pos_device`
  (berarti **satpam mana pun** atau **HP Pos mana pun**) untuk bertindak atas `p_guard_id` siapa saja:
  1. Mengajukan kasbon dan izin/tukar shift atas nama satpam lain (`request_cash_advance`,
     `request_leave_or_swap`), dan mengonfirmasi perubahan jadwal satpam lain
     (`acknowledge_schedule_change`).
  2. Mengakhiri shift satpam lain kapan saja (`guard_end_shift`) sehingga jam kerja dan gajinya terpotong.
  3. Mengganti foto profil satpam lain (`set_guard_photo`).
  4. Mengirim aktivitas tambahan (poin bonus) atas nama satpam lain, dan memilih tanggal aktivitas
     sendiri lewat `p_client_captured_at` sehingga batas harian bisa dilewati dengan mengisi tanggal mundur.
- **Bukti di kode:** `0058:2955` `request_cash_advance` dan `0058:3049` `request_leave_or_swap`
  (`p_guard_id = current_guard_id OR is_pos_device OR is_executive`); `0058:3583`
  `acknowledge_schedule_change`; `0058:1550` `guard_end_shift` (`is_pos_device OR ...`);
  `0058:990` `set_guard_photo` (`is_guard_session`); `0058:3184` `submit_extra_activity_idempotent`
  (`is_guard_session`, dan `v_today_wib` dihitung dari `p_client_captured_at`).
- **Dampak:** gaji dan kasbon satpam bisa dimainkan; pertengkaran antar satpam; poin bonus palsu.
- **Perbaikan (server):**
  1. Aturan umum: dari akun pribadi, satpam hanya boleh bertindak untuk dirinya sendiri. Dari HP Pos,
     hanya untuk satpam yang **sedang absen aktif di HP Pos itu**.
  2. Kasbon dan izin dari HP Pos wajib PIN satpam bersangkutan.
  3. `guard_end_shift` dari HP Pos wajib PIN satpam bersangkutan, atau hanya pengurus.
  4. `submit_extra_activity_idempotent`: tanggal aktivitas dari jam server; `p_client_captured_at` hanya
     boleh mundur maks 24 jam untuk antrean offline.
- **Cara menguji:** pgTAP: satpam A mengajukan kasbon untuk satpam B → `FORBIDDEN`; HP Pos mengakhiri
  shift satpam tanpa PIN → `PIN_REQUIRED`; aktivitas dengan tanggal 3 hari lalu → `INVALID_DATE`.

---

## 5. Rendah

### AB-22 — Penilaian satpam untuk bulan mana pun, termasuk bulan depan

- **Pelaku:** W · **Bukti:** `0043_guard_ops_payroll_rating_rpcs.sql:435` `submit_guard_ratings`
  menerima `p_month` bebas; hanya dicek dikunci atau sudah dinilai.
- **Dampak:** penilaian bulan depan diisi lebih awal (mungkin sebagai balas dendam), memengaruhi bonus.
- **Perbaikan:** `p_month` hanya bulan berjalan atau bulan lalu sampai tanggal kunci; penilaian dari
  rumah yang baru disetujui < 14 hari diabaikan.
- **Uji:** `p_month` bulan depan → `INVALID_MONTH`.

### AB-23 — "Bukan saya" bisa dipakai pada absen lama dan mengunci PIN 365 hari

- **Pelaku:** S · **Bukti:** `0011_hijack_protection_cloud_sync_and_directory.sql:123-185`
  `report_unauthorized_shift_checkin` menerima `p_attendance_id` lama mana pun dan mengunci PIN
  365 hari (`:180`).
- **Dampak:** satpam bisa menandai absen lama sebagai "dibajak" untuk menghindari tanggung jawab
  atau memicu sengketa gaji; kunci 365 hari butuh pengurus.
- **Perbaikan:** hanya untuk absen yang masih aktif atau berakhir < 12 jam; satu kali per absen;
  kunci PIN 24 jam (bukan 365 hari) sampai koordinator memeriksa.
- **Uji:** absen 3 hari lalu → `TOO_OLD`.

### AB-24 — Pengumuman bisa berisi link atau nomor rekening palsu

- **Pelaku:** P (atau akun dari AB-01) · **Bukti:** `0068:181` `publish_announcement` menerima isi
  bebas 2.000 huruf. Menu Info Komplek (`upsert_complex_link`, `0068:482`) juga menerima link `https://`
  apa pun dan nomor telepon apa pun dari satu pengurus, lalu tampil ke semua warga (putaran 1).
- **Dampak:** penipuan "rekening iuran pindah ke ...", link phishing.
- **Perbaikan (server):** tandai pengumuman yang berisi pola nomor rekening (8–20 digit) atau URL
  (`has_sensitive_content`); pengumuman bertanda butuh persetujuan pengurus kedua sebelum push.
- **Perbaikan (aplikasi):** tampilkan peringatan di bawah pengumuman bertanda: "Rekening resmi
  komplek hanya yang ada di menu Bayar Iuran"; link tidak bisa diklik langsung.
- **Uji:** pengumuman dengan "BCA 1234567890" → `has_sensitive_content = TRUE`, tanpa outbox sampai
  disetujui.

### AB-25 — Token push pendaftar ditolak tidak dibersihkan; token bisa dipindah ke akun lain

- **Pelaku:** L2 · **Bukti:** `0060:624-648` `upsert_push_token` (memakai komplek pendaftaran untuk
  akun yang belum disetujui; `ON CONFLICT (token) DO UPDATE SET user_id/auth_sub` memindahkan token
  ke pemanggil).
- **Dampak:** kecil sekarang (tidak ada kiriman ke peran `all_warga`), tetapi bila nanti ada siaran
  ke semua token komplek, pendaftar ditolak/palsu ikut menerima.
- **Perbaikan:** hapus token saat pendaftaran ditolak/dibatalkan; `ON CONFLICT` hanya memperbarui
  bila `auth_sub` sama (token milik akun lain → hapus dulu baris lama dengan alasan "pindah akun");
  `send-push` selalu menyaring `users.is_approved = TRUE` untuk siaran.
- **Uji:** tolak pendaftaran → tidak ada baris `push_tokens` untuk akun itu.

---

## 6. Yang sudah diperiksa dan aman (jangan diubah tanpa alasan)

- Kolom rahasia `guards.pin_hash` dan `checkpoints.qr_secret` tidak bisa dibaca lewat REST
  (`0015:160-178`, dites di `supabase/tests/02_multi_tenant_hardening_test.sql:105`).
- Semua policy RLS yang aktif dibatasi ke komplek pemanggil; tidak ditemukan policy `USING (true)`.
  Hampir semua penulisan lewat RPC; tulis langsung dari REST hanya `push_tokens` (diri sendiri) dan
  storage.
- Fungsi `job_*`, `claim_pending_notifications`, `generate_monthly_bills`, dll. tidak bisa dipanggil
  `anon`/`authenticated` (sapu bersih di `0061:580-650`, default privilege dicabut).
- `anon` tidak punya akses tabel (`0015:128`); RPC yang boleh `anon` hanya `lookup_complex_server`
  dan tiga helper RLS.
- Bukti bayar sudah tulis-sekali (tidak bisa ditimpa), path dan pemilik objek dicek (`0067:97-131`).
- `verify_payment_atomic` menolak memverifikasi pembayaran sendiri/rumah sendiri dan menolak
  `NOTHING_TO_PAY` (`0068:640-690`).
- Titip rumah: kontak darurat hanya untuk pengurus/anggota rumah; satpam lewat RPC dengan kunci
  (`get_house_watch_contact`), kecuali celah HP Pos 24 jam di AB-11.
- Serah terima pengurus v2: penerus wajib warga yang sudah disetujui, hanya penerus yang bisa
  menerima, saldo wajib dikonfirmasi (`0078`). Dua jalan pintas di luarnya ada di AB-29 dan AB-30.
- Edge Function `send-push`, `quota-check`, `archive-photos` memeriksa secret dengan perbandingan
  waktu-konstan (selain soal `verify_jwt` di AB-13).
- Web PWA punya Content-Security-Policy ketat (`web/_headers:11`).

## 7. Yang belum bisa dicek dari kode (perlu dicek di dashboard)

1. Batas ukuran dan tipe file **sebenarnya** di setiap bucket produksi (AB-04 butir 2).
2. Apakah login anonim Firebase aktif dan berapa kuota pembuatan akun per IP; apakah App Check aktif.
3. Pengaturan Realtime (akses publik, batas koneksi) dan Spend Cap Supabase.
4. Bahwa `cf-connecting-ip` / entri paling kanan `x-forwarded-for` memang IP klien di gateway
   Supabase produksi (catatan dari TA-04).
5. Jumlah komplek aktif di produksi (menentukan seberapa cepat tebak kode di AB-03 berhasil).
6. Apakah bucket storage produksi memang `public = FALSE` (lihat AB-04).

## 8. Urutan pengerjaan yang disarankan

1. **Minggu ini:** AB-01, AB-02, AB-03 (butir 1–2), AB-05 (butir 1), AB-06 (butir 1–2),
   AB-31 (butir 1) dan AB-30 (butir 1–2).
   Semuanya perubahan RPC kecil dengan dampak besar.
2. **Berikutnya:** AB-04, AB-12, AB-11, AB-10, AB-28, AB-26, AB-29, AB-09, AB-07, AB-13 (pengaturan
   dashboard).
3. **Setelah itu:** AB-14 sampai AB-21 dan AB-27.
4. **Sisanya:** AB-22 sampai AB-25.

Saran umum yang mengikat banyak task: buat satu helper `app.guard_abuse(p_action, p_max_per_hour,
p_max_per_day)` yang menggabungkan cek akun anonim, rate limit per akun, per komplek dan per IP,
lalu panggil di baris pertama setiap RPC yang menulis data atau mengirim notifikasi. Tambahkan tes
pgTAP yang memastikan setiap RPC penulisan (selain daftar pengecualian) memanggil helper itu, mirip
tes hak akses SA-06.


## 9. Catatan analisis berulang (versi 2)

Bams meminta analisis diulang sampai tidak ada temuan baru. Setiap putaran memakai sudut berbeda dan
membaca kode langsung (commit `78fc99c`). Tidak ada yang dijalankan.

| Putaran | Sudut | Task baru | Tambahan ke task lama |
|---|---|---|---|
| 1 | Cek ulang bukti 25 temuan, lalu sisir RPC yang belum dibaca dan hak akses setelah sapu bersih `0061` | 2 (AB-26, AB-27) | 4 (AB-03, AB-11, AB-12, AB-24) |
| 2 | Per alur: pendaftaran, iuran, patroli, keluhan, titip rumah, serah terima, hapus akun | 2 (AB-28, AB-29) | 1 (AB-26: iuran tambahan dan tarif) |
| 3 | Biaya, kuota, notifikasi, realtime, panjang teks | 0 | 1 (AB-27: akhiri shift dari HP Pos) |
| 4 | Pengaturan komplek dan RPC pengurus yang tersisa | 1 (AB-30) | 0 |
| 5 | Penutupan alarm, keluhan, tutup buku, rekonsiliasi | 1 (AB-31) | 0 |
| 6 | Storage (baca, daftar isi, sifat publik bucket), signed URL | 0 | 2 (AB-04, AB-15) |
| 7 | Kode aplikasi (pembukaan link, deep link), RPC daftar kontak, sisa RPC kecil | 0 | 0 |

Putaran 7 tidak menemukan celah baru, jadi analisis dihentikan. Total akhir: **31 task**
(5 kritis, 14 tinggi, 8 sedang, 4 rendah). Semua 25 temuan versi 1 dicek ulang di kode dan tetap benar.

### Rantai serangan yang paling berbahaya (gabungan beberapa celah)

1. **Orang luar menguasai pos jaga:** foto QR HP Pos (AB-11) → sesi HP Pos → kunci PIN semua satpam
   (AB-10) → baca daftar rumah kosong dan kontak warga (AB-11, AB-12) → tutup alarm darurat yang masuk
   (AB-31). Putus rantai ini dengan AB-11 butir 1–2 dan AB-31 butir 1.
2. **Pengambilalihan uang iuran:** link undangan pengurus bocor (AB-01) → akun boneka (AB-21) →
   ketua diberhentikan → rekening diganti (AB-02) → pengumuman "rekening baru" (AB-24). Putus dengan
   AB-01 dan AB-02.
3. **Bendahara menutupi kas kurang:** naikkan batas selisih serah terima (AB-30), catat bayar tunai
   fiktif untuk rumah sendiri (AB-26), lalu hapus akun di tengah serah terima (AB-29). Putus dengan
   AB-30 butir 2 dan AB-29 butir 1.
4. **Melumpuhkan semua komplek dari luar:** akun anonim tanpa batas (AB-03) → tebak kode → daftar
   massal (AB-09) → setelah lolos, isi storage bersama (AB-04) dan pukul Edge Function (AB-13).

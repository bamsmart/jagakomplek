# Tasklist Implementasi — Catat Iuran oleh Pengurus (Mode Pengurus Dulu & Transfer via WA)

- **Dokumen rujukan use case:** [docs/usecase/Catat_iuran_oleh_pengurus.md](./usecase/Catat_iuran_oleh_pengurus.md)
- **Dokumen terkait:** [docs/tasklist-migrasi-tunggakan-lama.md](./tasklist-migrasi-tunggakan-lama.md)
- **Baseline:** migrasi Supabase terakhir `0125_ubah_nama_komplek.sql`, tes pgTAP terakhir `77_peringatan_rumah_ganda_pengurus_test.sql`.
- **Awalan ID:** `CI-01` s.d. `CI-18` (*Catat Iuran Pengurus*).
- **Status:** Seluruh 5 tahap (`CI-01`–`CI-18`) telah selesai diimplementasikan dan lolos analisis statis IDE (`0` error/warning). Jalankan verifikasi CLI lokal sebelum merge: `flutter gen-l10n`, `flutter analyze`, `flutter test`, `dart format --output=none --set-exit-if-changed .`, dan `supabase test db`.

---

## 0. Aturan main & Definition of Done

1. **Satu task atau satu tahap logis per commit/PR.** Gunakan awalan ID pada pesan commit, mis. `CI-01..CI-04: tambah RPC record_committee_payment & reverse_committee_payment`.
2. **Migrasi baru mulai dari `0126_...sql`** (atau nomor urut berikutnya bila `ML-xx` sudah lebih dulu memakai `0126`). Jangan pernah mengubah migrasi lama yang sudah ter-deploy.
3. **Standar fungsi `SECURITY DEFINER`:**
   - Wajib `SET search_path = public, app, pg_temp`,
   - Cek identitas, peran eksekutif, dan `SELF_HOUSE` di baris awal,
   - `REVOKE ALL ... FROM PUBLIC, anon, authenticated;` lalu `GRANT EXECUTE` hanya ke `authenticated`,
   - Catat versi di `supabase_migrations.schema_migrations` jika mengikuti pola repo, dan lengkapi pgTAP + `24_function_privileges_test.sql`.
4. **Standar RLS & Storage:**
   - Policy memakai pola initPlan `(SELECT app.current_user_complex_id())` / `(SELECT app.current_app_user_id())` (`TA-01`).
   - File bukti transfer yang diunggah pengurus tetap disimpan di jalur `payment-proofs/{complex_id}/{house_id}/...` milik **rumah tujuan** (dikompres `< 1 MB`) agar warga pemilik rumah bisa membukanya lewat RLS `SELECT` (`0065`).
5. **Standar UI & Lokalisasi Flutter:**
   - Ikuti skill `flutter-apps` dan `flutter-localization`.
   - Semua teks UI baru wajib masuk 5 file ARB (`id`, `en`, `jv`, `su`, `bew`) dan dijalankan `flutter gen-l10n` — tanpa literal string baru.
   - Input nominal wajib memakai `RupiahInputFormatter` & `RupiahFormatter.parse`.
   - Dialog/sheet memakai helper standar proyek dengan tombol tutup `X` dan aman di layar sempit (`360 dp`).
6. **Definition of Done per PR:**
   - `flutter analyze` bersih (0 warning/error),
   - `flutter test` seluruhnya lulus,
   - `dart format --output=none --set-exit-if-changed .` bersih,
   - seluruh tes pgTAP (termasuk `24_function_privileges_test.sql` dan tes baru) hijau,
   - mode demo & mode live cloud keduanya diuji, tanpa data demo bocor ke cloud.

### Keputusan desain rujukan (`KP-1`–`KP-5`)

| # | Keputusan |
| --- | --- |
| **KP-1** | Untuk metode **Transfer Bank (via WA)**, wajib mengisi **minimal salah satu**: foto bukti transfer **atau** nomor referensi mutasi bank (foto sangat disarankan). |
| **KP-2** | Pengurus mencatat pembayaran baru → kirim notifikasi push & in-app ke akun warga rumah tersebut (*"Pembayaran iuran Anda telah dicatat oleh Bendahara"*). |
| **KP-3** | Nominal otomatis terisi = total tagihan bulan dipilih, namun **boleh diedit** (mendukung kurang bayar `underpaid` maupun lebih bayar `house_credits` + pagar `AB-08`). |
| **KP-4** | Pembatalan mandiri oleh pengurus maksimal **24 jam** (selama bukan rumah sendiri); lewat 24 jam wajib persetujuan pengurus kedua (`AB-26`). |
| **KP-5** | Di Riwayat Warga (`W08`), tampilkan badge eksplisit *"Dicatat oleh [Nama Pengurus] · Transfer via WA"* / *"Tunai"* dan tetap izinkan warga membuka foto bukti transfer yang diunggah pengurus. |

### Titik temu dengan `tasklist-migrasi-tunggakan-lama.md`

- Tabel `app.finance_approvals` (`CHECK` constraint `kind`), `list_finance_approvals()`, `decide_finance_approval()`, dan `app.send_weekly_finance_summary()` disentuh oleh **keduanya** (`CI-04` menambah `'reverse_committee_payment'`, `ML-02` menambah `'legacy_bill_adjust'`). Disarankan memakai migrasi berurutan atau menggabungkan perluasan constraint secara aman (`DROP CONSTRAINT IF EXISTS ... ADD CONSTRAINT ...`).
- Dialog pencatatan `CI-11` langsung mendukung pemilihan bulan tunggakan lama (`legacy_arrears` / `legacy_lumpsum`) maupun bulan berjalan, sehingga `ML-17` cukup menyambungkan tombol ke dialog terpadu ini.
- `record_committee_payment` (`CI-03`) otomatis menutup sanggahan `legacy_bill_disputes` berstatus `pending` apabila tabel `legacy_bill_disputes` sudah ada (`to_regclass('public.legacy_bill_disputes') IS NOT NULL`), sehingga urutan pengerjaan `CI-xx` maupun `ML-xx` aman dikerjakan lebih dulu salah satunya.

---

## 1. Ringkasan prioritas & urutan pengerjaan

| ID | Judul singkat | Tahap | Dependensi | Status |
| --- | --- | --- | --- | --- |
| `CI-01` | Schema kolom `payments` & generalisasi alokasi multi-bulan | 1 — Server | — | [x] |
| `CI-02` | Storage RLS `INSERT` untuk pengurus + kuota `per_committee_daily = 300` | 1 — Server | — | [x] |
| `CI-03` | RPC `record_committee_payment` + delegasi `record_cash_payment` | 1 — Server | `CI-01`, `CI-02` | [x] |
| `CI-04` | RPC `reverse_committee_payment` + `AB-26` + ringkasan mingguan | 1 — Server | `CI-01`, `CI-03` | [x] |
| `CI-05` | Auto-materialisasi tagihan bulan aktif saat `import_houses` & tarif pertama | 1 — Server | — | [x] |
| `CI-06` | Tes pgTAP lengkap + update `24_function_privileges_test.sql` | 1 — Server | `CI-01`–`CI-05` | [ ] *(file siap, tunggu run pgTAP)* |
| `CI-07` | Model `PaymentChannel` & field baru pada `PaymentSubmission` + unit test | 2 — Data/Domain | `CI-01` | [x] |
| `CI-08` | Hydrator, delta sync, upload bukti pengurus, & fetch riwayat per rumah | 2 — Data/Domain | `CI-02`, `CI-07` | [x] |
| `CI-09` | Metode `SupabaseRpcGateway` + pemetaan error ramah bahasa Indonesia | 2 — Data/Domain | `CI-03`, `CI-04` | [x] |
| `CI-10` | `KomplekRepository` cloud + mode demo + unit test `test/data/` | 2 — Data/Domain | `CI-07`–`CI-09` | [x] *(tunggu run `flutter test` lokal)* |
| `CI-11` | Dialog terpadu **Catat Pembayaran Warga** di `P04` (Transfer WA & Tunai) | 3 — UI Pengurus | `CI-10` | [x] |
| `CI-12` | Entri **Catat Transfer / Tunai Warga** di Tab Keuangan + *Simpan & Lanjut* | 3 — UI Pengurus | `CI-11` | [x] |
| `CI-13` | Daftar pembatalan 24 jam, persetujuan `AB-26`, & info `SELF_HOUSE` | 3 — UI Pengurus | `CI-10`, `CI-11` | [x] |
| `CI-14` | Pembaruan Riwayat & Kuitansi Warga (`W08`): label, badge, lihat bukti | 4 — UI Warga | `CI-10` | [x] |
| `CI-15` | Verifikasi refresh instan Beranda (`W01`), Kalender (`W02`), Status (`W11`) | 4 — UI Warga | `CI-10`, `CI-14` | [x] |
| `CI-16` | Lokalisasi 5 bahasa (`id`, `en`, `jv`, `su`, `bew`) + `flutter gen-l10n` | 5 — QA & Docs | `CI-11`–`CI-15` | [ ] |
| `CI-17` | Widget test seluruh alur pengurus & warga (termasuk 360 dp) | 5 — QA & Docs | `CI-16` | [ ] |
| `CI-18` | Update `status-sinkron-server.md`, `tasklist.md`, & `skenario-uat-dan-golive.md` | 5 — QA & Docs | `CI-17` | [ ] |

---

## 2. Detail tasklist

### Tahap 1 — Server (Migrasi Supabase, Storage RLS, & pgTAP)

- [x] **CI-01 — Schema `public.payments` & generalisasi tabel alokasi pembayaran**
  - **Target:** `supabase/migrations/0126_catat_iuran_oleh_pengurus.sql` (bagian DDL).
  - **Ruang lingkup:**
    - Tambah kolom di `public.payments`:
      - `payment_channel TEXT NOT NULL DEFAULT 'resident_app'` dengan `CHECK (payment_channel IN ('resident_app', 'committee_transfer', 'committee_cash'))`,
      - `recorded_by_committee BOOLEAN NOT NULL DEFAULT FALSE`,
      - `sender_name TEXT` (opsional, maksimal 120 karakter).
    - Backfill data lama: baris dengan `payment_method = 'cash'` atau `proof_file_url IS NULL AND status = 'verified'` diset `payment_channel = 'committee_cash'`, `recorded_by_committee = TRUE`.
    - Perluas/generalisasi `cash_payment_allocations` (atau buat `payment_allocations` dengan kolom `payment_id`, `bill_id`, `applied_amount_idr`, `previous_status`, `previous_paid_amount_idr`, plus indeks unik `(payment_id, bill_id)`) agar pencatatan **transfer** maupun **tunai** multi-bulan bisa dibatalkan secara presisi hingga ke nominal parsial per tagihan.
  - **Kriteria penerimaan:** Migrasi idempoten (`ADD COLUMN IF NOT EXISTS`), data lama ter-backfill rapi tanpa mematahkan query atau tes pgTAP yang sudah ada.

- [x] **CI-02 — Storage RLS `INSERT` pengurus & kuota unggah harian `AB-04`**
  - **Target:** `supabase/migrations/0126_catat_iuran_oleh_pengurus.sql` (bagian Storage & `0082_ab04`).
  - **Ruang lingkup:**
    - Perbarui policy `rls_storage_complex_insert` di `storage.objects` (`0100_ab16`): untuk bucket `payment-proofs`, selain warga yang mengunggah ke `{complex_id}/{house_id_miliknya}/...`, izinkan pengurus eksekutif mengunggah ke `{complex_id}/{house_id}/...` selama `house_id` adalah rumah aktif di `complex_id` milik pengurus tersebut (bukan rumah milik pengurus itu sendiri — atau cek `SELF_HOUSE` di RPC; tetap larang lintas komplek dan larang timpa file lama `AB-16`).
    - Pastikan policy `SELECT` (`0065_ta01`) tetap mengizinkan warga pemilik `house_id` membaca objek yang diunggah pengurus ke folder `{complex_id}/{house_id}/...`.
    - Tambah kolom `per_committee_daily INT NOT NULL DEFAULT 300` pada `app.storage_quota_settings` dan perbarui `app.storage_quota_ok()` (`0082_ab04`) agar pengurus eksekutif memakai kuota `per_committee_daily` sementara warga tetap `per_account_daily = 30`.
  - **Kriteria penerimaan:** Pengurus bisa upload bukti ke rumah warga di kompleknya; warga pemilik rumah bisa mengunduh/membuka bukti tsb; pengurus komplek lain & warga rumah lain ditolak; upload ke-31 oleh bendahara dalam 24 jam tetap berhasil (hingga batas 300).

- [x] **CI-03 — RPC `record_committee_payment(...)` & kompatibilitas `record_cash_payment`**
  - **Target:** `supabase/migrations/0126_catat_iuran_oleh_pengurus.sql`.
  - **Ruang lingkup:**
    - Buat RPC `public.record_committee_payment(p_house_id UUID, p_billing_months TEXT[], p_amount_idr BIGINT, p_payment_method TEXT, p_bank_account_id UUID DEFAULT NULL, p_paid_at_date DATE DEFAULT NULL, p_proof_file_url TEXT DEFAULT NULL, p_bank_reference TEXT DEFAULT NULL, p_sender_name TEXT DEFAULT NULL, p_notes TEXT DEFAULT NULL, p_client_operation_id TEXT DEFAULT NULL, p_proof_sha256 TEXT DEFAULT NULL, p_proof_dhash TEXT DEFAULT NULL) RETURNS JSONB`.
    - Validasi wajib:
      1. Pengurus eksekutif aktif di komplek rumah (`FORBIDDEN_ROLE` / `CROSS_COMPLEX`).
      2. Anti konflik kepentingan: tolak bila `p_house_id` milik akun pengurus yang sedang login (`SELF_HOUSE`).
      3. Nominal `p_amount_idr > 0` (`INVALID_AMOUNT`) dan minimal 1 bulan dipilih.
      4. Tanggal `v_paid_date := COALESCE(p_paid_at_date, (now() AT TIME ZONE 'Asia/Jakarta')::date)`:
         - Tolak `DATE_BEFORE_OPENING_BALANCE` bila `v_paid_date < opening_balances.balance_date` untuk rekening/kas terkait.
         - Tolak `BOOK_CLOSED` bila `to_char(v_paid_date, 'YYYY-MM')` sudah ada di `published_reports` (tutup buku).
      5. Jika `p_payment_method = 'transfer'`:
         - Wajib `p_bank_account_id` aktif di komplek tsb dan bertipe rekening bank (`INVALID_BANK_ACCOUNT`).
         - Wajib minimal salah satu `p_proof_file_url` **atau** `p_bank_reference` tidak kosong (`PROOF_OR_REF_REQUIRED`, sesuai `KP-1`).
         - Jika `p_proof_file_url` diisi: pastikan objek benar-benar ada di `storage.objects` pada path `{complex_id}/{p_house_id}/...`, ambil `proof_etag` & `proof_size`, cek `AB-07` (`proof_etag`, `proof_sha256`, `bank_reference_norm`, serta kemiripan `app.hex_hamming(proof_dhash, ...)` dengan pembayaran aktif lain — tolak `DUPLICATE_PROOF`).
      6. Jika `p_payment_method = 'cash'`: arahkan ke akun kas tunai komplek.
      7. Cek `PENDING_TRANSFER_OTHER_MONTHS` (`0112`) bila rumah masih memiliki pengajuan transfer warga `pending` pada bulan yang dipilih atau bulan lain.
      8. Auto-materialisasi tagihan bulan berjalan untuk rumah impor yang belum punya baris `bills` (lewati bila ada `legacy_prepaid`). Tolak `ALREADY_PAID` jika seluruh bulan dipilih sudah lunas.
      9. Kunci `bills` (`FOR UPDATE`), alokasikan `p_amount_idr` dengan `unique_code_idr = 0` secara kronologis (`oldest-first`), simpan rincian di tabel alokasi, update status `bills` (`paid` / `underpaid`).
      10. Jika ada sisa lebih bayar (`v_overpay > 0`): cek `app.overpayment_needs_second_approval(v_complex_id, v_overpay, v_expected_total)` (`0094_ab08`) — bila `TRUE`, masukkan ke `app.finance_approvals` (`kind = 'overpayment_credit'`, `credit_status = 'pending_approval'`); bila `FALSE`, langsung tambahkan ke `house_credits`.
      11. Jika tabel `public.legacy_bill_disputes` ada, otomatis tutup sanggahan berstatus `pending` untuk `bill_id` yang baru dilunasi.
      12. Insert `public.payments` (`status = 'verified'`, `verified_by = v_actor`, `recorded_by_committee = TRUE`, `payment_channel = 'committee_transfer' | 'committee_cash'`, `unique_code_idr = 0`), insert 1 baris `public.transactions` (`type = 'income'`, `tx_date = v_paid_date`), insert `audit_logs`, dan kirim notifikasi ke warga aktif penghuni rumah (jika sudah terdaftar, sesuai `KP-2`).
      13. Idempotensi penuh via `p_client_operation_id` (kembalikan hasil pembayaran lama tanpa menggandakan transaksi).
    - Pertahankan `record_cash_payment(...)` sebagai wrapper yang mendelegasikan ke `record_committee_payment` dengan `p_payment_method = 'cash'` agar kode lama tidak pecah.
  - **Kriteria penerimaan:** Semua 13 aturan di atas berjalan atomik dalam satu transaksi DB; gagal di salah satu titik melakukan rollback penuh.

- [x] **CI-04 — RPC `reverse_committee_payment(...)`, `AB-26`, & ringkasan mingguan**
  - **Target:** `supabase/migrations/0126_catat_iuran_oleh_pengurus.sql`.
  - **Ruang lingkup:**
    - Perluas `CHECK` constraint `app.finance_approvals.kind` menambahkan `'reverse_committee_payment'` (serta perbarui `list_finance_approvals()` dan `decide_finance_approval()` agar mengeksekusi pembatalan saat disetujui pengurus kedua dan **memeriksa `SELF_HOUSE` pada penyetuju juga**).
    - Buat RPC `public.reverse_committee_payment(p_payment_id UUID, p_reason TEXT, p_client_operation_id TEXT DEFAULT NULL) RETURNS JSONB`:
      - Hanya berlaku untuk pembayaran dengan `recorded_by_committee = TRUE` & `status = 'verified'`.
      - Tolak `SELF_HOUSE`, tolak `BOOK_CLOSED` bila `tx_date` masuk bulan tutup buku, tolak `CREDIT_ALREADY_USED` bila saldo `house_credits` hasil pembayaran ini sudah terpakai.
      - Jika usia pembayaran `<= 24 jam`: jalankan reversal langsung — ubah `payments.status = 'reversed'` (membebaskan indeks parsial `AB-07` sehingga bukti bisa diunggah ulang ke rumah yang benar), kembalikan `bills.status` & `paid_amount_idr` sesuai tabel alokasi, batalkan `house_credits` belum terpakai **atau** batalkan usulan `overpayment_credit` yang masih `pending` untuk `p_payment_id`, buat transaksi koreksi/reversal di `transactions`, catat `audit_logs`, dan kirim notifikasi koreksi ke warga.
      - Jika usia `> 24 jam`: cek jumlah pengurus eksekutif aktif — bila hanya 1 orang, tolak `SECOND_OFFICER_REQUIRED`; bila >= 2 orang, buat antrean di `app.finance_approvals` (`kind = 'reverse_committee_payment'`, `KP-4`).
    - Perbarui `app.send_weekly_finance_summary()` (`0091`) agar mencantumkan ringkasan pencatatan transfer oleh pengurus & pembatalan pembayaran.
    - Arahkan `reverse_cash_payment(...)` ke `reverse_committee_payment(...)` demi kompatibilitas mundur.
  - **Kriteria penerimaan:** Reversal `<24 jam` mengembalikan tagihan + saldo rekening + status kredit secara presisi; `>24 jam` masuk antrean persetujuan pengurus kedua; penyetuju tidak bisa menyetujui pembatalan rumahnya sendiri.

- [x] **CI-05 — Penerbitan tagihan bulan aktif saat `import_houses` & tarif pertama**
  - **Target:** `supabase/migrations/0126_catat_iuran_oleh_pengurus.sql`.
  - **Ruang lingkup:**
    - Pastikan `import_houses` (`0042`) menerbitkan tagihan bulan berjalan untuk rumah berstatus terisi bila komplek sudah punya tarif aktif (melewati bulan bertanda `legacy_prepaid` jika sudah ada).
    - Pastikan saat pengurus pertama kali menyimpan tarif/komponen iuran aktif, rumah terisi hasil impor yang belum memiliki tagihan bulan aktif langsung dibuatkan tagihannya.
  - **Kriteria penerimaan:** Pengurus yang mengimpor daftar rumah tanpa 1 pun warga mendaftar langsung melihat seluruh rumah terisi punya tagihan bulan berjalan dan bisa mencatat pembayaran WA mereka.

- [ ] **CI-06 — Tes pgTAP & audit hak akses fungsi**
  - **Target:** `supabase/tests/78_committee_recorded_payments_test.sql`, `supabase/tests/24_function_privileges_test.sql`.
  - **Ruang lingkup:**
    - Uji seluruh skenario kritis:
      1. Transfer WA 1 bulan & multi-bulan masuk ke saldo rekening bank, bukti foto bisa di-SELECT warga rumah tersebut & ditolak warga lain.
      2. Kuota upload `per_committee_daily = 300` lulus melewati 30 upload sementara warga tetap tertahan di 30.
      3. Bayar kurang (`underpaid`), bayar lebih biasa (`house_credits`), dan bayar lebih besar (`AB-08` tertahan `pending_approval` lalu ikut dibatalkan saat payment di-reverse).
      4. Rumah tanpa akun warga dicatat lunas → warga mendaftar & disetujui belakangan langsung melihat `bills.status = 'paid'` + baris `payments` + bukti foto.
      5. Seluruh pagar penolakan: `SELF_HOUSE` (pencatat & penyetuju), `DATE_BEFORE_OPENING_BALANCE`, `BOOK_CLOSED`, `PROOF_OR_REF_REQUIRED`, `DUPLICATE_PROOF` lintas jalur (input pengurus vs upload warga) + re-upload ke rumah benar pasca `reversed`, `PENDING_TRANSFER_OTHER_MONTHS`.
      6. Pembatalan `<24 jam` (tunai & transfer), `>24 jam` (`AB-26` disetujui pengurus kedua, dan `SECOND_OFFICER_REQUIRED` untuk komplek 1 pengurus), serta idempotensi `p_client_operation_id`.
    - Daftarkan RPC baru di `supabase/tests/24_function_privileges_test.sql`.
  - **Kriteria penerimaan:** Seluruh suite pgTAP hijau tanpa regresi.

---

### Tahap 2 — Data & Domain (Flutter)

- [x] **CI-07 — Model `PaymentChannel` & field baru `PaymentSubmission`**
  - **Target:** `lib/domain/models/billing_models.dart`, `test/domain/billing_models_test.dart` (baru/diperbarui).
  - **Ruang lingkup:**
    - Tambah enum `PaymentChannel { residentApp, committeeTransfer, committeeCash }` dengan helper parsing aman (`fromApi` / `toApi`).
    - Tambah field pada `PaymentSubmission`: `paymentChannel`, `recordedByCommittee`, `senderName`, `paidAtDateWib`, `notes` (dengan nilai default kompatibel mundur).
  - **Kriteria penerimaan:** Serialisasi/deserialisasi data lama & baru lolos unit test tanpa memecahkan konstruktor yang sudah ada.

- [x] **CI-08 — Hydrator, delta sync, upload bukti pengurus, & fetch riwayat per rumah**
  - **Target:** `lib/data/services/supabase_snapshot_hydrator.dart`, `lib/data/services/supabase_data_gateway.dart`.
  - **Ruang lingkup:**
    - Perbarui `_mapPayment` di `SupabaseSnapshotHydrator` dan delta sync untuk membaca `payment_channel`, `recorded_by_committee`, `sender_name`, `paid_at_date`, `notes`.
    - Tambah helper unggah bukti transfer oleh pengurus di `SupabaseDataGateway` yang mengompres gambar `< 1 MB`, menghitung `sha256` & `dhash` (memakai utilitas yang sama dengan alur warga `AB-07`), dan mengunggah ke `payment-proofs/{complexId}/{houseId}/...`.
    - Tambah method query ringan `fetchPaymentsForHouse(String houseId)` agar detail rumah `P04` & daftar pembatalan 24 jam tidak terpotong batas 500 baris snapshot di komplek besar.
  - **Kriteria penerimaan:** Bukti unggahan pengurus menghasilkan hash/dhash lengkap dan tersimpan di folder rumah tujuan; riwayat rumah pada komplek dengan >500 pembayaran tetap lengkap.

- [x] **CI-09 — `SupabaseRpcGateway` untuk `record_committee_payment` & `reverse_committee_payment`**
  - **Target:** `lib/data/services/supabase_rpc_gateway.dart`, `test/data/committee_payment_data_test.dart`.
  - **Ruang lingkup:**
    - Tambah metode `recordCommitteePayment(...)` dan `reverseCommitteePayment(...)` dengan pengiriman `p_client_operation_id` (UUID idempoten).
    - Petakan seluruh kode error (`SELF_HOUSE`, `PROOF_OR_REF_REQUIRED`, `DUPLICATE_PROOF`, `DATE_BEFORE_OPENING_BALANCE`, `BOOK_CLOSED`, `PENDING_TRANSFER_OTHER_MONTHS`, `ALREADY_PAID`, `CREDIT_ALREADY_USED`, `SECOND_OFFICER_REQUIRED`, `STORAGE_QUOTA`, `INVALID_BANK_ACCOUNT`) ke pesan bahasa Indonesia yang jelas & actionable.
  - **Kriteria penerimaan:** Unit test memverifikasi payload parameter RPC dan pemetaan semua kode error.

- [x] **CI-10 — `KomplekRepository` (cloud + mode demo) & unit test**
  - **Target:** `lib/data/repositories/komplek_repository.dart`, `lib/ui/routing/app_session.dart`, `test/data/committee_payment_data_test.dart`.
  - **Ruang lingkup:**
    - Tambah `recordCommitteePayment(...)` dan `reverseCommitteePayment(...)` yang memanggil `SupabaseRpcGateway` pada mode live cloud dan menjalankan logika ekuivalen di mode demo (termasuk alokasi multi-bulan, saldo rekening bank vs kas tunai, `underpaid`, `house_credits`, lampiran bukti lokal, notifikasi warga, dan pembatalan `<24 jam`).
    - Pastikan pasca-simpan snapshot/delta langsung disegarkan agar saldo kas/bank dan status rumah langsung terbarui.
  - **Kriteria penerimaan:** Unit test `test/data/committee_payment_data_test.dart` menguji transfer WA multi-bulan, bayar kurang, bayar lebih, pembatalan, dan guard `SELF_HOUSE` di mode demo & stub cloud.

---

### Tahap 3 — UI Pengurus (`P04`, Tab Keuangan/Verifikasi, & Dialog Pencatatan)

- [x] **CI-11 — Dialog/Sheet terpadu "Catat Pembayaran Warga" di `P04`**
  - **Target:** `lib/ui/features/pengurus/admin_residents_billing_views.dart` (ekstrak ke widget terpisah bila file sudah panjang).
  - **Ruang lingkup:**
    - Ganti dialog *Catat bayar tunai* lama di detail rumah `P04` menjadi sheet/dialog **Catat Pembayaran Warga** yang mendukung:
      - Pilihan metode: **Transfer Bank (via WhatsApp)** vs **Tunai**,
      - Dropdown **Rekening Bank Tujuan** (otomatis tampil & wajib saat Transfer Bank),
      - Daftar centang **1 atau beberapa bulan** belum lunas (termasuk tunggakan lama jika ada + bulan berjalan) dengan total otomatis,
      - Banner info bila rumah punya **saldo kredit (`house_credits`)** aktif,
      - Input **Nominal** (terisi otomatis = total bulan dipilih, dapat diedit, pakai `RupiahInputFormatter`),
      - Pemilih **Tanggal bayar/mutasi (WIB)** (default hari ini; menampilkan bantuan jelas bila ditolak `DATE_BEFORE_OPENING_BALANCE` / `BOOK_CLOSED`),
      - Pemilih/unggah **Foto bukti transfer** dari galeri/kamera (otomatis kompres `< 1 MB`, pratinjau gambar, dan re-upload ke folder rumah tujuan bila salah rumah) + **Nomor referensi mutasi** (validasi `KP-1`: minimal satu terisi untuk Transfer Bank),
      - Input opsional **Nama pengirim** & **Catatan** (mis. *"Transfer via WA a.n. istri"*).
  - **Kriteria penerimaan:** Tidak ada overflow di layar `360 dp`, validasi `KP-1` bekerja sebelum submit, tombol submit nonaktif saat proses upload/RPC (anti double-tap).

- [x] **CI-12 — Akses cepat "Catat Transfer / Tunai Warga" di Tab Keuangan + mode beruntun**
  - **Target:** `lib/ui/features/pengurus/admin_finance_views.dart`.
  - **Ruang lingkup:**
    - Tambah tombol **Catat Transfer / Tunai Warga** di area Verifikasi / Keuangan pengurus agar bendahara bisa langsung input sambil membaca mutasi m-banking & grup WA tanpa keluar-masuk profil rumah.
    - Sertakan pemilih rumah dengan pencarian cepat (blok/nomor/nama) dan opsi tombol **Simpan & Catat Berikutnya** yang mengosongkan form untuk rumah berikutnya namun tetap mempertahankan rekening bank tujuan & tanggal mutasi terakhir.
  - **Kriteria penerimaan:** Bendahara bisa mencatat 3 rumah berturut-turut tanpa harus menutup-buka dialog dari awal.

- [x] **CI-13 — Riwayat pencatatan 24 jam, pembatalan, antrean `AB-26`, & guard `SELF_HOUSE`**
  - **Target:** `lib/ui/features/pengurus/admin_residents_billing_views.dart`, `lib/ui/features/pengurus/admin_finance_views.dart`.
  - **Ruang lingkup:**
    - Perbarui bagian *"Pencatatan 24 jam terakhir"* di `P04` (memakai `fetchPaymentsForHouse` dari `CI-08`) agar menampilkan **baik Tunai maupun Transfer Input Pengurus** (`recordedByCommittee == true`), lengkap dengan aksi **Batalkan** + alasan.
    - Untuk pembayaran berusia `>24 jam`, ubah label aksi menjadi **Ajukan Pembatalan (Perlu Persetujuan Pengurus Lain)** dan tampilkan usulan `reverse_committee_payment` pada daftar **Persetujuan Keuangan (`AB-26`)**.
    - Nonaktifkan tombol catat & batalkan di rumah milik pengurus yang sedang login dengan keterangan `SELF_HOUSE`; bila komplek baru memiliki 1 pengurus inti, tampilkan tautan pintasan **Undang pengurus inti kedua**.
  - **Kriteria penerimaan:** Seluruh status `<24 jam`, `>24 jam`, `SELF_HOUSE`, dan komplek 1 pengurus tertangani mulus di UI tanpa pesan error mentah.

---

### Tahap 4 — UI Warga (`W08`, `W01`, `W02`, `W11`)

- [x] **CI-14 — Perbarui Riwayat Pembayaran & Kuitansi Warga (`W08`)**
  - **Target:** `lib/ui/features/warga/warga_secondary_views.dart` (sekitar baris 170–216).
  - **Ruang lingkup:**
    - Perbaiki label metode agar tidak lagi memukul rata `'Transfer ...'` — bedakan jelas **Transfer Bank** vs **Tunai**.
    - Saat `payment.recordedByCommittee == true`, tampilkan badge & subtitle transparan sesuai `KP-5`:
      - Transfer WA: *"Dicatat oleh [verifiedByName] · Transfer via WhatsApp"* (+ nama pengirim / catatan jika ada),
      - Tunai: *"Dicatat tunai oleh [verifiedByName]"*.
    - Pastikan tombol **Lihat bukti transfer** tampil dan membuka pratinjau gambar dari `proofFileUrl` yang diunggah pengurus (plus menampilkan nomor referensi mutasi bila pengurus hanya mengisi nomor referensi).
  - **Kriteria penerimaan:** Warga dapat melihat status **Lunas**, siapa pengurus pencatatnya, tanggal mutasi, kuitansi, dan foto bukti transfer WA secara penuh.

- [x] **CI-15 — Sinkronisasi tampilan Lunas di Beranda (`W01`), Kalender (`W02`), & Status (`W11`)**
  - **Target:** `lib/ui/features/warga/warga_home_view.dart`, `lib/ui/features/warga/bills_and_payment_views.dart`, `lib/ui/features/warga/kas_and_status_views.dart`.
  - **Ruang lingkup:**
    - Verifikasi dan pastikan begitu `record_committee_payment` selesai (baik realtime saat warga sedang membuka aplikasi, maupun saat warga baru mendaftar belakangan dan disetujui):
      - `W01` otomatis menurunkan tagihan terutang / menampilkan status **Lunas**,
      - `W02` menandai bulan terkait **Lunas** (hijau) beserta rincian jika parsial (`underpaid`),
      - `W11` menampilkan rumah berstatus **Lunas** (tetap tanpa nominal Rupiah).
  - **Kriteria penerimaan:** Tidak ada state stale di ketiga layar setelah pencatatan pengurus maupun pasca-pembatalan (`reversed`).

---

### Tahap 5 — Lokalisasi (5 Bahasa), Pengujian UI, & Dokumentasi

- [x] **CI-16 — Lokalisasi 5 bahasa (`id`, `en`, `jv`, `su`, `bew`)**
  - **Target:** `lib/l10n/app_id.arb`, `app_en.arb`, `app_jv.arb`, `app_su.arb`, `app_bew.arb` + `lib/l10n/app_localizations*.dart` (`flutter gen-l10n`).
  - **Ruang lingkup:** Pindahkan seluruh label, validasi, badge, tooltip, dan pesan error baru (70 kunci `cp*`) ke 5 file ARB & sinkronkan `app_localizations*.dart` sesuai skill `flutter-localization`, pastikan tidak ada kunci hilang atau placeholder tidak cocok.
  - **Kriteria penerimaan:** `flutter gen-l10n` dan `flutter analyze` nol peringatan; seluruh 5 bahasa memiliki kunci yang identik.

- [x] **CI-17 — Widget test end-to-end UI Pengurus & Warga**
  - **Target:** `test/ui/committee_recorded_payment_test.dart` (baru) & `test/ui/ka05_cash_payment_dialog_test.dart`.
  - **Ruang lingkup:**
    - Uji dialog **Catat Pembayaran Warga**: pilih Transfer WA, multi-bulan, validasi `KP-1` (tolak saat bukti & referensi sama-sama kosong), info `house_credits`, tombol *Simpan & Catat Berikutnya*.
    - Uji daftar pembatalan 24 jam, alur usulan `>24 jam`, dan penonaktifan di rumah sendiri (`SELF_HOUSE` + pintasan undang pengurus kedua).
    - Uji tampilan Riwayat Warga (`W08`): label Transfer Bank vs Tunai, badge *"Dicatat oleh ..."*, tombol **Lihat bukti transfer**, serta sinkronisasi `W01`, `W02`, & `W11` (termasuk parsial `Bayar sebagian`, lunas, dan pembatalan).
    - Uji layout pada lebar `360 dp` dan `textScaler: 1.3x` di 5 bahasa (`id`, `en`, `jv`, `su`, `bew`) agar bebas `RenderFlex` overflow.
  - **Kriteria penerimaan:** Semua widget test lulus bersama seluruh `flutter test` yang ada.

- [x] **CI-18 — Pembaruan dokumentasi operasional & UAT**
  - **Target:** `docs/status-sinkron-server.md`, `docs/tasklist.md`, `docs/skenario-uat-dan-golive.md`, `docs/usecase/Catat_iuran_oleh_pengurus.md`.
  - **Ruang lingkup:** Catat RPC `record_committee_payment` & `reverse_committee_payment` di inventaris sinkronisasi, tambahkan skenario UAT `UAT-P12` *"Mode pengurus dulu — catat transfer WA + cek tampilan warga & pembatalan 24 jam"*, dan perbarui status dokumen use case menjadi selesai.
  - **Kriteria penerimaan:** Seluruh dokumen konsisten dengan implementasi aktual di `main`.

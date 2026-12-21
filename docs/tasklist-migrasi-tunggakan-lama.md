# Tasklist Implementasi — Migrasi Komplek Lama & Tunggakan Periode Sebelumnya

- **Dokumen rujukan use case:** [docs/usecase/Migrasi_komplek_dan_tunggakan_lama.md](./usecase/Migrasi_komplek_dan_tunggakan_lama.md)
- **Dokumen terkait:** [docs/tasklist-catat-iuran-pengurus.md](./tasklist-catat-iuran-pengurus.md)
- **Baseline:** migrasi Supabase terakhir `0125_ubah_nama_komplek.sql`, tes pgTAP terakhir `77_peringatan_rumah_ganda_pengurus_test.sql`.
- **Awalan ID:** `ML-01` s.d. `ML-26` (*Migrasi Lama*).
- **Status:** Selesai 21 Des 2026 (ML-01..ML-26). Catatan: lampiran foto bukti lama pada sanggahan warga belum ada di aplikasi (server sudah menerima `p_proof_path`); warga cukup menulis keterangan.

---

## 0. Aturan main & Definition of Done

1. **Satu task atau satu tahap logis per commit/PR.** Gunakan awalan ID pada pesan commit, mis. `ML-01..ML-04: skema tunggakan lama, sanggahan, & RPC migrasi`.
2. **Migrasi baru mulai dari nomor urut terakhir** (`0126_...sql` atau `0127_...sql` jika `CI-xx` dikerjakan lebih dulu). Jangan pernah mengubah migrasi lama yang sudah ter-deploy.
3. **Standar fungsi `SECURITY DEFINER`:**
   - Wajib `SET search_path = public, app, pg_temp`,
   - Cek identitas, peran eksekutif, dan `SELF_HOUSE` di baris pertama,
   - `REVOKE ALL ... FROM PUBLIC, anon, authenticated;` lalu `GRANT EXECUTE` hanya ke `authenticated`,
   - Lengkapi tes pgTAP di `supabase/tests/` dan perbarui `supabase/tests/24_function_privileges_test.sql`.
4. **Standar RLS & Realtime:**
   - Semua policy baru memakai pola initPlan `(SELECT app.current_user_complex_id())` (`TA-01`).
   - Tabel baru (`legacy_bill_disputes`) wajib memiliki `updated_at` + trigger, terdaftar di `supabase_realtime` (`0030`), `get_changes_since()` (`0116`), dan `liveDataTables` di Flutter.
5. **Integritas Keuangan & Privasi:**
   - Pembuatan tagihan historis (`legacy_arrears`, `legacy_lumpsum`, `legacy_prepaid`) **TIDAK BOLEH** membuat baris `transactions` baru maupun auto-memotong `house_credits` (karena saldo awal uang sudah dicatat di `opening_balances`).
   - Matriks Tahunan Read-Only (`W11`) dan teks **Salin Rekap WA** hanya menampilkan ikon/status per bulan — **TIDAK PERNAH** menampilkan nominal Rupiah rumah warga lain.
6. **Standar UI & Lokalisasi Flutter:**
   - Ikuti skill `flutter-apps` dan `flutter-localization`.
   - Semua teks UI baru masuk 5 file ARB (`id`, `en`, `jv`, `su`, `bew`) + `flutter gen-l10n`.
   - Input nominal memakai `RupiahInputFormatter` & `RupiahFormatter.parse`; dialog memakai helper standar dengan tombol `X`; layout aman di `360 dp`.
7. **Definition of Done per PR:**
   - `flutter analyze` bersih, `flutter test` hijau, `dart format --output=none --set-exit-if-changed .` bersih, seluruh tes pgTAP hijau, dan mode demo + live cloud keduanya terverifikasi.

### Keputusan desain rujukan (`K1`–`K7`)

| # | Keputusan |
| --- | --- |
| **K1** | Tunggakan lama disimpan **per bulan** (`legacy_arrears` per `billing_month`), dengan opsi fallback **gelondongan** (`legacy_lumpsum`) bila arsip lama tidak merinci per bulan. |
| **K2** | Urutan bayar default *oldest-first*, namun warga tetap boleh memilih bulan tertentu dengan **peringatan jelas di layar warga** & **lencana di verifikasi pengurus**. |
| **K3** | Masa review warga sebelum kunci data awal bersifat **opsional** (pengurus bisa langsung kunci atau pasang tanggal batas review, mis. 7–14 hari). |
| **K4** | Matriks Tahunan 12 Bulan (`W11`) read-only dapat dilihat semua warga & pengurus di komplek (hanya ikon status, **tanpa nominal Rupiah**). |
| **K5** | Ketiga jalur input disediakan: **Impor Excel diperluas**, **Grid Input Cepat (+ helper Tempel Teks WA)**, dan **Edit di Detail Rumah (`P04`)**. |
| **K6** | Beranda warga (`W01`) & filter *"Belum bayar"* `P04` menghitung kewajiban **lintas tahun** (bulan berjalan lunas namun masih menunggak 2026 tetap terlihat jelas & tombol *Bayar* tetap muncul). |
| **K7** | Tunggakan lama dicatat sebagai **1 item gabungan per bulan** (`component_id = NULL`, label *IPL pra-aplikasi*). |

### Titik temu dengan `tasklist-catat-iuran-pengurus.md`

- `ML-02` dan `CI-04` sama-sama memperluas `app.finance_approvals.kind`, `list_finance_approvals()`, `decide_finance_approval()`, serta `app.send_weekly_finance_summary()`. Pastikan keduanya mempertahankan semua `kind` yang sudah ada.
- `ML-17` menyambungkan tombol *Catat pembayaran* di `P04` ke dialog terpadu `CI-11` agar pencatatan pelunasan tunggakan lama via transfer WA maupun tunai memakai satu pintu yang sama.

---

## 1. Ringkasan prioritas & urutan pengerjaan

| ID | Judul singkat | Tahap | Dependensi | Status |
| --- | --- | --- | --- | --- |
| `ML-01` | Kolom `bill_origin`/`legacy_note` pada `bills` + tabel `legacy_bill_disputes` + realtime/delta | 1 — Server | — | [x] |
| `ML-02` | Kunci config `AB-30`, `finance_approvals` (`legacy_bill_adjust`), & ringkasan mingguan | 1 — Server | `ML-01` | [x] |
| `ML-03` | RPC cut-off, konfirmasi tanpa tunggakan, upsert per rumah, & batch tunggakan lama | 1 — Server | `ML-01`, `ML-02` | [x] |
| `ML-04` | RPC koreksi/bebaskan tunggakan (`AB-26`) & sanggahan warga (`submit`/`decide`) | 1 — Server | `ML-01`–`ML-03` | [x] |
| `ML-05` | Kesiapan komplek (`tunggakan_lama`) & penguncian data awal (`lock_initial_setup`) | 1 — Server | `ML-02`, `ML-04` | [x] |
| `ML-06` | Update 3 generator tagihan + `approve_registration` + `decide_committee_join_request` | 1 — Server | `ML-01`, `ML-03` | [x] |
| `ML-07` | RPC `get_yearly_house_status_matrix`, tutup sanggahan saat bayar, & snapshot serah terima | 1 — Server | `ML-01`, `ML-04` | [x] |
| `ML-08` | Tes pgTAP lengkap + update `24_function_privileges_test.sql` | 1 — Server | `ML-01`–`ML-07` | [x] |
| `ML-09` | Model `BillOrigin`, `LegacyBillDispute`, `YearlyHouseStatusRow`, `BillItem`, `ComplexConfig` | 2 — Data/Domain | `ML-01` | [x] |
| `ML-10` | `SupabaseDataGateway`, `SupabaseSnapshotHydrator`, & delta sync | 2 — Data/Domain | `ML-01`, `ML-09` | [x] |
| `ML-11` | Metode `SupabaseRpcGateway` + pemetaan kode error migrasi & sanggahan | 2 — Data/Domain | `ML-03`–`ML-07` | [x] |
| `ML-12` | `KomplekRepository` (agregasi lintas tahun, cloud + demo seed transisi 2026→2027) | 2 — Data/Domain | `ML-09`–`ML-11` | [x] |
| `ML-13` | Unit test domain/data (agregasi lintas tahun, Excel parser, & parser teks WA ambigu) | 2 — Data/Domain | `ML-12` | [x] |
| `ML-14` | Perluas `ExcelHouseImporter` & halaman Impor Excel (`P30`) | 3 — UI Pengurus | `ML-12`, `ML-13` | [x] |
| `ML-15` | Layar **Migrasi & Tunggakan Lama** (cut-off, Grid Cepat, Tempel WA, Kunci Data Awal) | 3 — UI Pengurus | `ML-12`, `ML-13` | [x] |
| `ML-16` | Antrean verifikasi **Sanggahan Data Awal** & persetujuan `legacy_bill_adjust` (`AB-26`) | 3 — UI Pengurus | `ML-12` | [x] |
| `ML-17` | Perbarui `P04` (filter lintas tahun, lencana tunggakan, riwayat lama, link dialog `CI-11`) | 3 — UI Pengurus | `ML-12` | [x] |
| `ML-18` | Indikator *"Masih ada tunggakan periode sebelumnya"* di antrean verifikasi transfer | 3 — UI Pengurus | `ML-12` | [x] |
| `ML-19` | Fitur **Salin Rekap WA** (rapi, bebas Rupiah, seperti format grup warga) | 3 — UI Pengurus | `ML-12` | [x] |
| `ML-20` | Perbarui Beranda Warga (`W01`): total lintas tahun, tombol Bayar, & banner masa review | 4 — UI Warga | `ML-12` | [x] |
| `ML-21` | Perbarui Kalender Tagihan (`W02`): tab tahun dinamis, hero lintas tahun, tombol Sanggah | 4 — UI Warga | `ML-12` | [x] |
| `ML-22` | Perbarui Layar Bayar (`W03`): `selectedMonths`, tombol cepat tunggakan, >24 bln, peringatan | 4 — UI Warga | `ML-12` | [x] |
| `ML-23` | Perbarui Status Rumah (`W11`): tab **Matriks Tahunan Read-Only** (`Rumah × Jan..Des`) | 4 — UI Warga | `ML-12` | [x] |
| `ML-24` | Lokalisasi 5 bahasa (`id`, `en`, `jv`, `su`, `bew`) + `flutter gen-l10n` | 5 — QA & Docs | `ML-14`–`ML-23` | [x] |
| `ML-25` | Widget test seluruh skenario pengurus & warga (termasuk 360 dp) | 5 — QA & Docs | `ML-24` | [x] |
| `ML-26` | Update `Onboarding.md`, `status-sinkron-server.md`, `tasklist.md`, & `skenario-uat-dan-golive.md` | 5 — QA & Docs | `ML-25` | [x] |

---

## 2. Detail tasklist

### Tahap 1 — Server (Migrasi Supabase & pgTAP)

- [x] **ML-01 — Skema `bills` historis, tabel `legacy_bill_disputes`, RLS, Realtime, & Delta Sync**
  - **Target:** `supabase/migrations/0127_migrasi_komplek_tunggakan_lama.sql` (atau `0126` bila dikerjakan duluan).
  - **Ruang lingkup:**
    - Tambah kolom pada `public.bills`:
      - `bill_origin TEXT NOT NULL DEFAULT 'routine'` dengan `CHECK (bill_origin IN ('routine', 'legacy_arrears', 'legacy_lumpsum', 'legacy_prepaid'))`,
      - `legacy_note TEXT`,
      - `created_by UUID REFERENCES public.users(id)`.
    - Tambah indeks unik parsial untuk mencegah duplikat tagihan lama pada `(house_id, billing_month)` ketika `component_id IS NULL`.
    - Buat tabel `public.legacy_bill_disputes` (`id`, `complex_id`, `house_id`, `bill_id`, `submitted_by`, `reason`, `proof_file_url`, `status IN ('pending','approved','rejected')`, `decided_by`, `decided_at`, `decision_note`, `created_at`, `updated_at`), trigger `updated_at`, serta policy RLS initPlan (`TA-01`): warga hanya lihat & ajukan untuk rumahnya sendiri; pengurus eksekutif lihat semua di kompleknya.
    - Daftarkan `public.legacy_bill_disputes` ke publikasi `supabase_realtime` (`0030`) dan fungsi delta sync `get_changes_since()` (`0116`).
  - **Kriteria penerimaan:** Migrasi idempoten, RLS lolos audit initPlan, dan perubahan baris `legacy_bill_disputes` terpancar lewat realtime & delta sync.

- [x] **ML-02 — Daftar kunci pengaturan `AB-30`, `finance_approvals`, & ringkasan mingguan**
  - **Target:** `supabase/migrations/0127_migrasi_komplek_tunggakan_lama.sql`.
  - **Ruang lingkup:**
    - Daftarkan kunci baru pada `app.config_key_rule()` (`0084_ab30`): `app_start_month` (`YYYY-MM`), `legacy_setup_locked` (`boolean`), `legacy_locked_at` (ISO timestamp), `legacy_dispute_deadline` (`YYYY-MM-DD`), `legacy_default_rate_idr` (integer > 0).
    - Perluas `CHECK` constraint `app.finance_approvals.kind` menambahkan `'legacy_bill_adjust'`.
    - Perbarui `list_finance_approvals()` dan `decide_finance_approval()` agar memproses persetujuan koreksi/pembebasan tagihan lama pasca-kunci sekaligus memeriksa `SELF_HOUSE` pada **penyetuju**.
    - Perbarui `app.send_weekly_finance_summary()` (`0091`) agar mencantumkan ringkasan koreksi tunggakan lama & sanggahan yang disetujui.
  - **Kriteria penerimaan:** `set_complex_config` menerima seluruh kunci baru sesuai tipe validasinya dan menolak nilai format salah.

- [x] **ML-03 — RPC konfigurasi cut-off & pencatatan tunggakan lama / bayar di muka**
  - **Target:** `supabase/migrations/0127_migrasi_komplek_tunggakan_lama.sql`.
  - **Ruang lingkup:**
    - `set_complex_cutoff_month(p_start_month TEXT, p_default_legacy_rate_idr BIGINT DEFAULT NULL, p_dispute_deadline DATE DEFAULT NULL)`: tolak bila `legacy_setup_locked = true` (`LEGACY_LOCKED`) atau format bulan tidak valid.
    - `confirm_no_legacy_arrears()`: tandai bahwa komplek sudah meninjau migrasi dan memang tidak ada tunggakan lama (untuk mencentang kartu kesiapan `tunggakan_lama`).
    - `upsert_house_legacy_bills(p_house_id UUID, p_items JSONB, p_client_operation_id TEXT DEFAULT NULL)` & `batch_save_legacy_arrears(p_entries JSONB, p_client_operation_id TEXT DEFAULT NULL)`:
      - Cek peran eksekutif & `SELF_HOUSE` (untuk rumah pengurus sendiri saat edit per rumah, atau tandai/tolak sesuai aturan).
      - Tolak bila `legacy_setup_locked = true` (`LEGACY_LOCKED`).
      - Validasi `billing_month < app_start_month` untuk `legacy_arrears`/`legacy_lumpsum` dan `billing_month >= app_start_month` untuk `legacy_prepaid` (batas wajar mis. maks 36 bulan ke belakang / 24 bulan ke depan).
      - **Jangan** membuat baris `transactions` baru dan **jangan** auto-memotong `house_credits` yang ada.
      - Idempoten saat diimpor ulang (tidak menggandakan bulan yang sama; tidak menimpa tagihan yang sudah `paid`/`pending`).
  - **Kriteria penerimaan:** Impor 50+ rumah sekaligus berjalan atomik dalam 1 transaksi, bebas duplikat, dan saldo kas/rekening `opening_balances` tidak bergeser 1 rupiah pun.

- [x] **ML-04 — RPC koreksi/pembebasan tunggakan lama & sanggahan data awal warga**
  - **Target:** `supabase/migrations/0127_migrasi_komplek_tunggakan_lama.sql`.
  - **Ruang lingkup:**
    - `exempt_or_adjust_legacy_bill(p_bill_id UUID, p_action TEXT, p_new_amount_idr BIGINT DEFAULT NULL, p_reason TEXT, p_client_operation_id TEXT DEFAULT NULL)`:
      - Hanya untuk tagihan `bill_origin IN ('legacy_arrears', 'legacy_lumpsum')` yang belum `paid`.
      - Cek `SELF_HOUSE`, wajib alasan non-kosong.
      - Pra-kunci (`legacy_setup_locked = false`): eksekusi langsung (`exempt` atau ubah nominal) + `audit_logs`.
      - Pasca-kunci (`legacy_setup_locked = true`): jika pengurus eksekutif aktif <= 1 orang, tolak `SECOND_OFFICER_REQUIRED`; jika >= 2 orang, buat usulan `app.finance_approvals` (`kind = 'legacy_bill_adjust'`).
    - `submit_legacy_dispute(p_bill_id UUID, p_reason TEXT, p_proof_file_url TEXT DEFAULT NULL)`:
      - Hanya warga aktif penghuni `house_id` terkait, `legacy_setup_locked = false` (atau `<= legacy_dispute_deadline`), tagihan `bill_origin IN ('legacy_arrears', 'legacy_lumpsum')`, dan `status = 'unpaid'` (`BILL_NOT_UNPAID`).
      - Validasi `assert_own_upload` bila melampirkan foto bukti lama.
      - Tolak bila sudah ada sanggahan `pending` untuk `bill_id` yang sama (`DISPUTE_ALREADY_PENDING`).
    - `decide_legacy_dispute(p_dispute_id UUID, p_decision TEXT, p_note TEXT DEFAULT NULL)`:
      - Kunci baris `bills FOR UPDATE`; tolak `BILL_ALREADY_PROCESSED` bila tagihan ternyata sudah dilunasi/dibebaskan sebelum sanggahan diputus.
      - Cek `SELF_HOUSE`.
      - Bila `'approved'`: ubah `bills.status = 'exempt'` (dan simpan catatan di `legacy_note`), **tanpa** membuat baris `transactions` baru; kirim notifikasi ke warga & tulis `audit_logs`.
      - Bila `'rejected'`: wajib alasan, kirim notifikasi ke warga.
  - **Kriteria penerimaan:** Bebas race condition antara warga membayar sambil menyanggah; tidak pernah menggandakan kas saat sanggahan disetujui.

- [x] **ML-05 — Kesiapan komplek (`tunggakan_lama`) & penguncian data awal (`lock_initial_setup`)**
  - **Target:** `supabase/migrations/0127_migrasi_komplek_tunggakan_lama.sql`.
  - **Ruang lingkup:**
    - Perbarui `get_complex_readiness()` (`0020`, `0123`) agar mengembalikan item `'tunggakan_lama'` (selesai bila sudah ada data `legacy_*`, sudah konfirmasi `confirm_no_legacy_arrears()`, atau sudah `legacy_setup_locked = true`).
    - Perbarui `lock_initial_setup()` agar menolak dengan `PENDING_LEGACY_DISPUTES` bila masih ada baris `legacy_bill_disputes` berstatus `pending`; saat lolos, kunci serentak `opening_balances.is_locked = TRUE` dan konfigurasi `legacy_setup_locked = true` + `legacy_locked_at = now()`.
  - **Kriteria penerimaan:** Kartu kesiapan onboarding menampilkan status `tunggakan_lama` akurat; kunci data awal tidak bisa dilakukan jika masih ada sanggahan warga menggantung.

- [x] **ML-06 — Pembaruan ketiga generator tagihan & pewarisan tunggakan saat pendaftaran**
  - **Target:** `supabase/migrations/0127_migrasi_komplek_tunggakan_lama.sql`.
  - **Ruang lingkup:**
    - Perbarui **ketiga** generator tagihan (`issue_house_bills_single_month`, `generate_monthly_bills`, `job_generate_monthly_bills`):
      1. Lewati penerbitan tagihan rutin pada `(house_id, billing_month)` yang sudah memiliki baris `bill_origin = 'legacy_prepaid'`.
      2. Hanya terbitkan tagihan rutin untuk bulan `>= GREATEST(COALESCE(app_start_month, v_this_month), v_this_month)`.
    - Perbarui `approve_registration()` dan `decide_committee_join_request()` agar saat warga/pengurus mengklaim rumah hasil impor, seluruh `bills` historis (`legacy_*`) tetap utuh dan tidak di-reset/duplikasi.
  - **Kriteria penerimaan:** Rumah yang sudah dicatat `legacy_prepaid` (mis. Jan–Jun 2027) tidak menerima tagihan rutin ganda dari generator mana pun, dan baru ditagih rutin mulai Jul 2027.

- [x] **ML-07 — RPC Matriks Tahunan Read-Only, tutup sanggahan saat bayar, & snapshot serah terima**
  - **Target:** `supabase/migrations/0127_migrasi_komplek_tunggakan_lama.sql`.
  - **Ruang lingkup:**
    - Buat RPC `get_yearly_house_status_matrix(p_year INT)` yang mengembalikan `(house_id, block, number, billing_month, aggregate_status)` untuk seluruh rumah aktif di komplek pemanggil dalam tahun `p_year` — **tanpa 1 pun kolom nominal Rupiah**, kebal batas 8.000 baris snapshot client.
    - Perbarui `verify_payment_atomic_impl()` agar otomatis menutup `legacy_bill_disputes` berstatus `pending` pada `bill_id` yang baru diverifikasi lunas.
    - Perbarui `app.handover_report_snapshot()` (`0078`) menambahkan ringkasan jumlah rumah & bulan tunggakan lama terbuka saat serah terima pengurus.
    - Lengkapi `REVOKE`/`GRANT` dan entri `schema_migrations`.
  - **Kriteria penerimaan:** RPC matriks hanya bisa dipanggil anggota komplek tersebut, merespons cepat untuk 300 rumah × 12 bulan, dan tidak pernah membocorkan nominal Rupiah.

- [x] **ML-08 — Tes pgTAP lengkap & audit hak akses fungsi**
  - **Target:** `supabase/tests/79_legacy_arrears_migration_test.sql` (atau `78` bila dikerjakan duluan), `supabase/tests/24_function_privileges_test.sql`.
  - **Ruang lingkup:**
    - Uji menyeluruh:
      1. Tunggakan bolong-bolong (pola GU: `Agu Sep Des` tanpa `Okt Nov`) & tarif historis berbeda dari tarif baru (Rp150rb vs Rp200rb).
      2. `legacy_prepaid` dilewati oleh **ketiga** generator tagihan tanpa double cashflow.
      3. Pelunasan tunggakan 2026 di Jan 2027 masuk `transactions` Jan 2027 dan menambah saldo rekening 2027.
      4. Warga daftar & disetujui belakangan langsung mewarisi seluruh tunggakan rumah.
      5. Sanggahan warga disetujui (jadi `exempt`, 0 `transactions` baru), ditolak, `BILL_NOT_UNPAID`, serta race-condition saat dilunasi di tengah sanggahan.
      6. `lock_initial_setup()` ditolak saat ada sanggahan `pending`, berhasil saat bersih, lalu koreksi pasca-kunci wajib `AB-26` (`SECOND_OFFICER_REQUIRED` pada komplek 1 pengurus) & `SELF_HOUSE` (pengusul & penyetuju).
      7. `get_yearly_house_status_matrix(2026)` bebas Rupiah & akurat lintas status (`paid`, `legacy_prepaid`, `unpaid`, `underpaid`, `exempt`, `pending`).
    - Daftarkan seluruh RPC baru di `supabase/tests/24_function_privileges_test.sql`.
  - **Kriteria penerimaan:** Seluruh suite pgTAP hijau tanpa regresi.

---

### Tahap 2 — Data & Domain (Flutter)

- [x] **ML-09 — Model `BillOrigin`, `LegacyBillDispute`, `YearlyHouseStatusRow`, & field migrasi**
  - **Target:** `lib/domain/models/billing_models.dart`, `lib/domain/models/complex_models.dart` (atau file model `ComplexConfig`).
  - **Ruang lingkup:**
    - Tambah enum `BillOrigin { routine, legacyArrears, legacyLumpsum, legacyPrepaid }`.
    - Tambah field `billOrigin`, `legacyNote`, `createdBy` pada `BillItem`.
    - Tambah model `LegacyBillDispute` dan `YearlyHouseStatusRow`.
    - Tambah field `appStartMonth`, `legacySetupLocked`, `legacyLockedAt`, `legacyDisputeDeadline`, `legacyDefaultRateIdr` pada `ComplexConfig`.
  - **Kriteria penerimaan:** Semua `fromJson` memakai Dart 3 pattern matching / parsing aman dan kompatibel mundur untuk payload tanpa field baru.

- [x] **ML-10 — `SupabaseDataGateway`, `SupabaseSnapshotHydrator`, & delta sync**
  - **Target:** `lib/data/services/supabase_data_gateway.dart`, `lib/data/services/supabase_snapshot_hydrator.dart`.
  - **Ruang lingkup:**
    - Tambah `legacy_bill_disputes` ke `liveDataTables`, snapshot loader, dan delta sync.
    - Perbarui hydrator `bills` dan `configurations` untuk memetakan `bill_origin`, `legacy_note`, serta kunci `app_start_month` & `legacy_setup_locked`.
  - **Kriteria penerimaan:** Perubahan `legacy_bill_disputes` dan status `legacy_setup_locked` masuk real-time ke state aplikasi tanpa perlu restart.

- [x] **ML-11 — `SupabaseRpcGateway` untuk seluruh RPC migrasi & sanggahan**
  - **Target:** `lib/data/services/supabase_rpc_gateway.dart`.
  - **Ruang lingkup:**
    - Tambah metode untuk `set_complex_cutoff_month`, `confirm_no_legacy_arrears`, `upsert_house_legacy_bills`, `batch_save_legacy_arrears`, `exempt_or_adjust_legacy_bill`, `submit_legacy_dispute`, `decide_legacy_dispute`, `get_yearly_house_status_matrix`.
    - Petakan kode error baru (`LEGACY_LOCKED`, `PENDING_LEGACY_DISPUTES`, `BILL_NOT_UNPAID`, `DISPUTE_ALREADY_PENDING`, `BILL_ALREADY_PROCESSED`, `SECOND_OFFICER_REQUIRED`, `SELF_HOUSE`) ke pesan bahasa Indonesia yang ramah.
  - **Kriteria penerimaan:** Semua metode teruji dengan unit test request/response & error mapping.

- [x] **ML-12 — `KomplekRepository`: agregasi lintas tahun, cloud bridge, & demo seed 2026→2027**
  - **Target:** `lib/data/repositories/komplek_repository.dart` (+ part/mixin terkait).
  - **Ruang lingkup:**
    - Tambah helper domain: `openArrearsForHouse(houseId)`, `priorUnpaidBillsForHouse(houseId, beforeMonth)`, `availableBillingYears(houseId)`, `houseHasAnyUnpaidBill(houseId)`.
    - Implementasi lokal (demo) + cloud bridge untuk seluruh aksi cut-off, batch legacy, edit per rumah, sanggahan, penguncian, dan matriks tahunan.
    - Tambahkan data skenario transisi 2026→2027 dengan tunggakan bolong-bolong ala studi kasus GU di seed mode demo.
  - **Kriteria penerimaan:** Seluruh alur dapat dijalankan end-to-end baik di mode demo maupun live cloud.

- [x] **ML-13 — Unit test domain & data (termasuk parser Excel & parser teks WA)**
  - **Target:** `test/domain/`, `test/data/`.
  - **Ruang lingkup:**
    - Uji `BillOrigin`, perhitungan total tunggakan lintas tahun, idempotensi parser Excel (kolom `Bulan Menunggak`, `Nominal per Bulan`, `Total Gelondongan`, `Bulan Lunas Di Muka`).
    - Buat & uji parser teks WA deterministik (mis. `B2 ❌ Agu Sep Okt Des`, `C1 ❌ Des`, format dengan titik/strip/emoji) dengan aturan wajib: hanya mencocokkan ke daftar rumah eksisting via `normalize(block)+normalize(number)`, menandai baris ambigu (`A12` vs `A1-2`) atau tak dikenal dengan status `ambiguous`/`unmatched`, dan **tidak pernah** membuat rumah baru otomatis.
  - **Kriteria penerimaan:** Seluruh kasus edge parser (spasi, typo bulan, rumah ambigu, format `Okt/Oct`, `Agu/Agt/Aug`) lulus unit test.

---

### Tahap 3 — UI Pengurus (`P02`, `P04`, `P30`, & Layar Migrasi Baru)

- [x] **ML-14 — Perluas `ExcelHouseImporter` & halaman Impor Excel (`P30`)**
  - **Target:** `lib/data/services/excel_house_importer.dart` (atau lokasi importer terkait), `lib/ui/features/pengurus/admin_import_views.dart` (lokasi `P30`).
  - **Ruang lingkup:**
    - Perbarui unduhan template Excel menambahkan kolom opsional: `Bulan Menunggak` (`2026-08; 2026-10` atau `Agu 2026`), `Nominal per Bulan`, `Total Gelondongan`, `Bulan Lunas Di Muka`, `Catatan Lama`.
    - Tampilkan pratinjau error/konflik/ringkasan per baris sebelum submit ke `batch_save_legacy_arrears`.
  - **Kriteria penerimaan:** Template lama tanpa kolom tambahan tetap berfungsi 100% mundur; template baru dapat mengimpor rumah + tunggakan + bayar di muka dalam 1 unggahan.

- [x] **ML-15 — Layar "Migrasi & Tunggakan Lama" (Cut-off, Grid Cepat, Tempel WA, Kunci Data Awal)**
  - **Target:** `lib/ui/features/pengurus/admin_onboarding_views.dart`, `lib/ui/features/pengurus/admin_legacy_migration_view.dart` (baru).
  - **Ruang lingkup:**
    - Sambungkan kartu kesiapan `ReadinessItem.tunggakanLama` dan pintasan di pengaturan iuran ke layar ini.
    - Bagian 1: Pengaturan `app_start_month`, tarif historis default, tanggal batas review warga (opsional `K3`), atau tombol *"Tidak ada tunggakan lama"*.
    - Bagian 2: **Grid Input Cepat** (`Rumah × Bulan historis`), centang bulan menunggak, edit nominal per sel jika tarif lama beda, plus tombol **Tempel Daftar dari WhatsApp** (menampilkan dialog hasil parsing dengan highlight kuning untuk baris ambigu/tidak cocok agar pengurus memilih manual).
    - Bagian 3: Ringkasan total rumah/bulan/nominal sebelum simpan dan tombol **Kunci Data Awal** (memanggil `lock_initial_setup`, menampilkan daftar sanggahan tertunda bila masih ada).
  - **Kriteria penerimaan:** Pengurus dapat memindahkan daftar WA 20 rumah dalam <2 menit; baris ambigu tidak pernah diam-diam masuk ke rumah yang salah.

- [x] **ML-16 — Antrean verifikasi Sanggahan Data Awal & persetujuan `legacy_bill_adjust`**
  - **Target:** `lib/ui/features/pengurus/admin_finance_views.dart` (tab verifikasi & persetujuan keuangan).
  - **Ruang lingkup:**
    - Tambah bagian/tab **Sanggahan Data Awal** menampilkan daftar `legacy_bill_disputes` `pending`, foto bukti lama warga, dan tombol **Setujui (Bebaskan)** / **Tolak (+ Alasan)** — nonaktifkan pada rumah pengurus sendiri (`SELF_HOUSE`).
    - Tampilkan usulan `legacy_bill_adjust` di daftar **Persetujuan Keuangan (`AB-26`)** dengan detail nominal lama vs baru dan alasan pengurus pengusul.
  - **Kriteria penerimaan:** Sanggahan yang diputus langsung memperbarui tagihan warga secara real-time tanpa menambah kas.

- [x] **ML-17 — Pembaruan Daftar & Detail Rumah (`P04`)**
  - **Target:** `lib/ui/features/pengurus/admin_residents_billing_views.dart`.
  - **Ruang lingkup:**
    - Perbarui filter *"Belum bayar"* agar ikut menangkap rumah dengan tunggakan bulan/tahun sebelumnya (`houseHasAnyUnpaidBill`), lengkap dengan lencana mis. *"Menunggak 4 bln lalu"*.
    - Sambungkan tombol **Catat pembayaran** ke dialog terpadu `CI-11` agar pelunasan tunggakan lama via transfer WA/tunai berjalan mulus.
    - Tambah bagian **"Riwayat & Tunggakan Lama"** di detail rumah untuk tambah/edit/bebaskan tunggakan lama atau catat `legacy_prepaid` (otomatis berubah ke alur usulan `AB-26` bila sudah dikunci).
  - **Kriteria penerimaan:** Rumah yang lunas Jan 2027 namun masih menunggak Okt–Des 2026 tetap muncul di filter *"Belum bayar"* dengan keterangan jelas.

- [x] **ML-18 — Lencana peringatan di antrean verifikasi transfer**
  - **Target:** `lib/ui/features/pengurus/admin_finance_views.dart`.
  - **Ruang lingkup:** Saat warga mengirim bukti transfer untuk bulan baru padahal masih ada tunggakan periode sebelumnya yang belum lunas (`K2`), tampilkan lencana peringatan *"Masih ada tunggakan N bulan sebelumnya"* pada kartu verifikasi pengurus.
  - **Kriteria penerimaan:** Pengurus langsung melihat konteks tunggakan lama sebelum menyetujui transfer bulan berjalan.

- [x] **ML-19 — Fitur "Salin Rekap WA" untuk pengurus**
  - **Target:** `lib/ui/features/pengurus/admin_residents_billing_views.dart` / `admin_finance_views.dart`.
  - **Ruang lingkup:** Tambah tombol **Salin Rekap WA** yang membentuk teks siap tempel ke grup WhatsApp (daftar rumah + bulan yang belum bayar, terurut per blok/nomor, **tanpa nominal Rupiah**), menyalin ke clipboard, dan menampilkan snackbar konfirmasi.
  - **Kriteria penerimaan:** Output teks rapi dan terverifikasi tidak mengandung angka Rupiah apa pun.

---

### Tahap 4 — UI Warga (`W01`, `W02`, `W03`, `W11`, Sanggahan)

- [x] **ML-20 — Pembaruan Beranda Warga (`W01`)**
  - **Target:** `lib/ui/features/warga/warga_home_view.dart`.
  - **Ruang lingkup:**
    - Hitung total tagihan terutang mencakup seluruh tahun (`openArrearsForHouse`).
    - Jika bulan berjalan sudah lunas tetapi masih ada tunggakan periode sebelumnya, tampilkan pesan yang tegas (mis. *"Jan 2027 Lunas · Masih ada 3 bln tunggakan 2026"*) dan **pertahankan tombol Bayar sekarang**.
    - Jika masih dalam masa review data awal (`!legacySetupLocked` dan rumah memiliki `legacy_*`), tampilkan banner ajakan memeriksa catatan awal.
  - **Kriteria penerimaan:** Warga tidak pernah terkecoh melihat status hijau "Lunas" padahal masih memiliki tunggakan tahun lalu.

- [x] **ML-21 — Pembaruan Kalender Tagihan (`W02`) & tombol Sanggah**
  - **Target:** `lib/ui/features/warga/bills_and_payment_views.dart`.
  - **Ruang lingkup:**
    - Ubah tab tahun dari statis menjadi dinamis (`availableBillingYears`, mis. `2026`, `2027`, `2028`) dengan badge jumlah bulan belum lunas pada tab tahun sebelumnya.
    - Hitung hero total tagihan lintas seluruh tahun.
    - Tampilkan lencana *"Pra-aplikasi"* pada `legacy_arrears`/`legacy_lumpsum` dan *"Lunas pra-aplikasi"* pada `legacy_prepaid`.
    - Selama masa review terbuka dan tagihan `legacy_*` masih `unpaid`, tampilkan tombol **"Sudah bayar? Sanggah"** yang membuka dialog alasan + upload foto bukti lama.
  - **Kriteria penerimaan:** Warga dapat berpindah ke tab `2026`, melihat bulan yang bolong, dan mengajukan sanggahan langsung dari bulan tersebut.

- [x] **ML-22 — Pembaruan Layar Bayar Iuran (`W03`)**
  - **Target:** `lib/ui/features/warga/bills_and_payment_views.dart`.
  - **Ruang lingkup:**
    - Hormati `widget.draft.selectedMonths` jika warga datang dari pemilihan bulan di kalender `W02`.
    - Tambah chip aksi cepat: **"Lunasi tunggakan lama (N bln)"** dan **"Semua sampai bulan ini"**.
    - Tampilkan peringatan ramah bila warga memilih bulan baru sambil melompati tunggakan lebih lama (`K2`).
    - Jika total bulan belum lunas `> 24` bulan, pecah otomatis dengan memilih 24 bulan tertua lebih dulu dan tampilkan info sisa bulan untuk transaksi berikutnya.
  - **Kriteria penerimaan:** Warga dapat melunasi tunggakan 2026 sekaligus Jan 2027 dalam 1 transfer (atau terpecah rapi bila >24 bulan) tanpa crash/overflow.

- [x] **ML-23 — Tab "Matriks Tahunan (Spreadsheet Read-Only)" di Status Rumah (`W11`)**
  - **Target:** `lib/ui/features/warga/kas_and_status_views.dart`.
  - **Ruang lingkup:**
    - Tambah tab **Matriks Tahunan** (`Rumah × Jan..Des`) yang memanggil `get_yearly_house_status_matrix(selectedYear)` (dan fallback lokal di mode demo).
    - Sediakan pemilih tahun (`2026`, `2027`, ...), filter blok, pencarian nomor rumah, kolom nama/nomor rumah sticky saat scroll horizontal, dan legenda ikon status (Lunas, Lunas pra-aplikasi, Belum bayar, Kurang bayar, Menunggu, Bebas) — **nol nominal Rupiah**.
  - **Kriteria penerimaan:** Ringan di-scroll pada daftar 100+ rumah di HP `360 dp`, dan secara visual menjawab langsung kebutuhan warga melihat seluruh 12 bulan dalam 1 layar.

---

### Tahap 5 — Lokalisasi (5 Bahasa), Pengujian UI, & Dokumentasi

- [x] **ML-24 — Lokalisasi 5 bahasa (`id`, `en`, `jv`, `su`, `bew`)**
  - **Target:** `lib/l10n/app_id.arb`, `app_en.arb`, `app_jv.arb`, `app_su.arb`, `app_bew.arb` + `flutter gen-l10n`.
  - **Ruang lingkup:** Tambah seluruh string UI baru untuk migrasi, grid cepat, tempel WA, sanggahan, matriks tahunan, dan pesan error sesuai skill `flutter-localization`.
  - **Kriteria penerimaan:** `flutter gen-l10n` dan `flutter analyze` nol error/warning.

- [x] **ML-25 — Widget test skenario Migrasi, Tunggakan Lintas Tahun, & Matriks**
  - **Target:** `test/ui/legacy_arrears_migration_test.dart` (baru).
  - **Ruang lingkup:**
    - Uji `W01` saat Jan 2027 lunas tetapi masih ada tunggakan 2026 (tombol Bayar tetap tampil).
    - Uji `W02` tab tahun dinamis 2026/2027 + form sanggahan warga.
    - Uji `W03` menerima `selectedMonths`, tombol cepat tunggakan, peringatan melompati bulan lama, dan batas >24 bulan.
    - Uji `W11` Matriks Tahunan read-only memastikan **tidak ada string `Rp`** di pohon widget.
    - Uji layar Grid Input Cepat + Tempel WA (highlight baris ambigu) dan `P04` koreksi pasca-kunci (`AB-26`).
    - Uji lebar `360 dp` dan `textScaler: 1.3x`.
  - **Kriteria penerimaan:** Semua widget test & seluruh `flutter test` lulus.

- [x] **ML-26 — Pembaruan dokumentasi operasional & UAT**
  - **Target:** `docs/usecase/Onboarding.md`, `docs/status-sinkron-server.md`, `docs/tasklist.md`, `docs/skenario-uat-dan-golive.md`, `docs/usecase/Migrasi_komplek_dan_tunggakan_lama.md`.
  - **Ruang lingkup:** Selaraskan alur kesiapan onboarding (`tunggakan_lama`), inventaris RPC baru, skenario UAT migrasi komplek lama ala GU, dan perbarui status dokumen use case menjadi selesai.
  - **Kriteria penerimaan:** Seluruh dokumentasi sinkron dengan implementasi di `main`.

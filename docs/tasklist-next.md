# Tasklist Next — Jaga Komplek (hasil audit 14 Des 2026)

Dokumen ini adalah daftar pekerjaan perbaikan bug, edge case dan celah keamanan untuk repo
`bamsmart/jagakomplek` (commit yang diaudit: `b2f79e6`, branch `main`). Ditulis supaya bisa
dikerjakan langsung oleh LLM (Gemini) yang punya akses ke repo, tanpa konteks tambahan.

---

## 0. Cara memakai dokumen ini (WAJIB dibaca dulu)

### 0.1 Gambaran proyek

- **Aplikasi:** Jaga Komplek, aplikasi keamanan dan iuran perumahan. Peran: `warga` (penghuni),
  `satpam` (petugas jaga, termasuk HP pos bersama / `pos_devices`), `pengurus` (ketua, bendahara,
  sekretaris, pemeriksa kas).
- **Klien:** Flutter 3.38.x (Dart SDK ^3.10.7), Android + Web PWA. Kode utama:
  - `lib/domain/engines/*` — logika murni (tagihan, gaji, jadwal, OCR bukti).
  - `lib/data/repositories/komplek_repository.dart` (±8.000 baris) — state lokal + optimistic update.
  - `lib/data/services/*` — gateway Supabase (RPC/REST/Storage), antrean offline, cache, push.
  - `lib/ui/features/{warga,satpam,pengurus,onboarding,auth}` — layar.
  - `lib/ui/routing/app_session.dart` — siklus login/logout, hidrasi data, sinkron offline.
- **Server:** Supabase (Postgres + RLS + RPC `SECURITY DEFINER`), identitas dari Firebase Auth
  (fungsi `app.current_sub()`, bukan `auth.uid()`). Migrasi: `supabase/migrations/0001..0047`.
  Edge Functions Deno: `supabase/functions/{firebase-set-claims,send-push,quota-check,archive-photos}`.
- **Zona waktu bisnis:** Asia/Jakarta (WIB, UTC+7). Di Dart ada `lib/core/utils/wib_date_time.dart`.
  PENTING: `WibDateTime.nowWib` mengembalikan DateTime **bertanda UTC (`isUtc == true`) tetapi
  berisi jam dinding WIB** ("fake-UTC"). Jangan pernah memanggil `.toUtc()` pada nilai ini.

### 0.2 Cara menjalankan dan menguji

```bash
# Flutter
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
flutter test --dart-define=DEMO_MODE=false test/onboarding/release_mode_guard_test.dart

# SQL (pgTAP, tanpa Docker) — butuh postgresql-16 dan postgresql-16-pgtap
sudo apt-get install -y postgresql-16 postgresql-16-pgtap
tool/sql_test/run.sh          # menerapkan semua migrasi lalu menjalankan supabase/tests/*.sql

# Edge Functions
deno check supabase/functions/send-push/index.ts   # dst., lihat .github/workflows/ci.yml
```

### 0.3 Hasil saat audit (baseline)

| Pemeriksaan | Hasil di `b2f79e6` |
|---|---|
| `dart format` | Lolos (184 file, 0 berubah) |
| `flutter analyze` | Lolos (No issues found) |
| `flutter test` | Lolos (381 tes) |
| `tool/sql_test/run.sh` (pgTAP) | **GAGAL**: `04_double_payment_submission_test.sql` dan `05_tasklist_rpcs_test.sql` (error `relation "payment_allocations" does not exist`) |
| Workflow Deploy | Gagal di commit `b2f79e6` (log tidak bisa dibaca saat audit; penyebab paling mungkin ada di CI-01) |

Catatan: kegagalan CI lama (job "Format, Analyze, Test & Build" di `090264e`, dan job
"Verify Supabase Migrations & Firebase Identity Guard" di `feeecdc`) **tidak lagi terjadi** di
`b2f79e6` saat dijalankan lokal. Kegagalan yang tersisa ada di job pgTAP dan deploy.

### 0.4 Aturan kerja untuk Gemini

1. Kerjakan **berurutan sesuai prioritas** (CI → Kritis → Tinggi → Sedang → Rendah). Satu task = satu
   commit/PR kecil, pesan commit menyebut ID task (mis. `fix(K-03): ...`).
2. **Jangan mengubah migrasi yang sudah terpasang di server.** Perbaikan SQL dibuat sebagai
   migrasi baru bernomor unik berikutnya (`0049_...`, `0050_...`, dst. — nomor `0048` dipakai
   CI-01). Selalu salin definisi fungsi **terbaru** (cari `CREATE OR REPLACE FUNCTION <nama>` di
   file bernomor paling besar) lalu ubah. Akhiri setiap migrasi dengan baris
   `INSERT INTO schema_migrations ... ON CONFLICT DO NOTHING` seperti migrasi lain.
3. Setiap perbaikan SQL **wajib** disertai tes pgTAP baru di `supabase/tests/NN_*.sql` yang
   menguji **perilaku** (panggil RPC, cek baris), bukan sekadar mencocokkan teks
   `pg_get_functiondef`.
4. Setiap perbaikan Dart wajib disertai unit/widget test di `test/` dan harus lolos
   `dart format`, `flutter analyze`, `flutter test`.
5. Jangan pernah menaruh rahasia (API key, service key, password, keystore) di kode, tes, atau
   dokumen. Audit tidak menemukan rahasia yang ter-commit; pertahankan begitu.
6. Teks yang tampil ke pengguna ditulis dalam Bahasa Indonesia lewat sistem l10n yang ada
   (`lib/l10n/*.arb`), jangan hard-code.
7. Jangan menjalankan `supabase db push` ke server sungguhan. Deploy dilakukan pemilik repo.

### 0.5 Legenda status temuan

- **[TERVERIFIKASI-TES]** — sudah direproduksi dengan menjalankan tes/probe terhadap database
  hasil migrasi atau `flutter test`.
- **[TERVERIFIKASI-KODE]** — jalur kodenya sudah ditelusuri baris per baris, belum dijalankan.
- **[DUGAAN]** — kemungkinan besar benar, perlu dipastikan dulu sebelum diperbaiki. Bila
  ternyata tidak terjadi, tulis catatan di PR dan tutup task-nya.

Nomor baris mengacu ke commit `b2f79e6` dan bisa bergeser sedikit; cari dengan nama fungsi.

### 0.6 Ringkasan jumlah

| Prioritas | Jumlah task |
|---|---|
| CI/Deploy | 3 |
| Kritis | 8 |
| Tinggi | 22 |
| Sedang | 30 |
| Rendah | 16 |

---

## 1. CI / Deploy (kerjakan paling awal)

### CI-01 — Migrasi `0047_payment_resubmission_limit.sql` rusak dan nomor versi 0047 dobel
- **Status:** [TERVERIFIKASI-TES] untuk SQL rusak; [DUGAAN] bahwa ini penyebab deploy gagal.
- **File:** `supabase/migrations/0047_payment_resubmission_limit.sql` (seluruh file),
  `supabase/migrations/0047_fcm_dedup_and_pos_alerts.sql`, `supabase/tests/12_payment_resubmission_limit_test.sql`,
  definisi acuan terakhir `submit_payment_idempotent` di `supabase/migrations/0040_fix_rpc_nulls_and_analytics.sql`.
- **Masalah:**
  1. Dua file berawalan `0047_`. Supabase CLI memakai awalan angka sebagai versi migrasi,
     sehingga `supabase db push` di workflow deploy kemungkinan gagal (versi duplikat di
     `supabase_migrations.schema_migrations`).
  2. Fungsi `submit_payment_idempotent` versi 0047 memakai tabel yang tidak ada
     (`payment_allocations`), kolom yang tidak ada (`submitted_by_user_id`, `client_operation_id`
     dan `submitted_at` di sekitar baris 170–189, `bills.updated_at` sekitar baris 227), status
     yang tidak ada (`'verified'`, sekitar baris 156), tidak mengisi kolom NOT NULL
     `billing_months` dan `submitted_by`, dan target `ON CONFLICT` (sekitar baris 255) tidak cocok
     dengan index ekspresi dari 0037. Fungsi ini juga menghilangkan notifikasi ke bendahara yang
     ditambahkan di 0040.
  3. Akibatnya: **setiap warga gagal mengirim bukti bayar** bila migrasi ini terpasang
     (pgTAP 04 dan 05 gagal dengan `relation "payment_allocations" does not exist`).
  4. Tes `12_payment_resubmission_limit_test.sql` hanya mencocokkan teks fungsi (`LIKE '%>= 3%'`),
     sehingga lolos walau fungsinya rusak.
- **Reproduksi:** `tool/sql_test/run.sh` → `FAIL 04_double_payment_submission_test.sql`,
  `FAIL 05_tasklist_rpcs_test.sql`.
- **Perilaku yang diharapkan:** batas maksimal 3 kali kirim ulang (setelah ditolak) per rumah per
  bulan tagihan tetap berlaku, tanpa merusak alur kirim bukti biasa.
- **Cara perbaikan:**
  1. **Sebelum mengubah nama file**, minta pemilik repo (Bams) menjalankan
     `supabase migration list --linked` dan melaporkan apakah versi `0047` sudah tercatat di server
     dan untuk file yang mana. Bila sudah tercatat untuk `0047_fcm_dedup_and_pos_alerts`, biarkan
     file itu tetap 0047. Bila tercatat setengah jalan, pemilik repo memakai
     `supabase migration repair` (jangan dijalankan oleh Gemini).
  2. Ganti nama `0047_payment_resubmission_limit.sql` menjadi `0048_payment_resubmission_limit.sql`.
  3. Tulis ulang isinya dari salinan **utuh** `submit_payment_idempotent` versi 0040, lalu tambahkan
     hanya pengecekan batas revisi. Hitung penolakan per bulan dengan kolom yang benar-benar ada:
     ```sql
     SELECT count(*) FROM payments p
     WHERE p.complex_id = v_complex_id AND p.house_id = p_house_id
       AND p.status = 'rejected' AND m = ANY (p.billing_months)
     ```
     dan `RAISE EXCEPTION 'REVISION_LIMIT_REACHED'` bila `>= 3`. Pertahankan notifikasi bendahara
     dari 0040 dan pengecekan `ALREADY_SUBMITTED`.
  4. Catatan: batas ini baru bisa bekerja setelah K-04 diperbaiki (saat ini tagihan yang ditolak
     tetap `pending_verification`, jadi kiriman ulang selalu kena `ALREADY_SUBMITTED`).
  5. Tambahkan langkah CI di job `verify-supabase-sql` (`.github/workflows/ci.yml`) yang gagal bila
     ada awalan versi migrasi dobel:
     ```bash
     dups=$(ls supabase/migrations/*.sql | xargs -n1 basename | cut -d_ -f1 | sort | uniq -d)
     [ -z "$dups" ] || { echo "Versi migrasi dobel: $dups"; exit 1; }
     ```
- **Kriteria terima / tes:**
  - `tool/sql_test/run.sh` lolos semua (termasuk 04 dan 05).
  - Ganti tes 12 menjadi tes perilaku: tolak 3 pembayaran untuk bulan yang sama → kiriman ke-4
    kena `REVISION_LIMIT_REACHED`; kiriman pertama yang normal tetap berhasil dan membuat baris
    `notification_outbox` untuk bendahara.
  - Langkah CI cek versi dobel lolos.

### CI-02 — Pipeline deploy menulis ke database yang dipakai pengguna di setiap push ke `main`
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `.github/workflows/deploy.yml` baris 1–45 (job `deploy-supabase`).
- **Masalah:**
  - Setiap push ke `main` menjalankan `supabase db push --remote --yes` ke environment
    `staging`. Komentar di job Cloudflare menyebut hanya ada satu Worker dan satu proyek Supabase
    ("a separate staging Worker would still talk to the production database"), jadi "staging"
    praktis adalah database pengguna sungguhan. Migrasi rusak seperti CI-01 langsung mengenai data
    nyata.
  - `supabase/setup-cli@v1` memakai `version: latest`, jadi perilaku CLI bisa berubah tanpa
    perubahan kode.
  - Deploy tidak menunggu workflow CI (pgTAP) lolos.
- **Cara perbaikan:**
  1. Ubah pemicu deploy menjadi `workflow_run` dari "Jaga Komplek CI" dengan syarat
     `conclusion == 'success'`, atau jadikan job CI sebagai prasyarat (`needs`) bila digabung.
  2. Sematkan versi CLI (mis. `version: 2.x.y` yang sudah dicoba), jangan `latest`.
  3. Tambahkan langkah `supabase db push --dry-run` sebelum push sungguhan dan tampilkan daftar
     migrasi yang akan dipasang di log.
  4. Tulis di `docs/` cara rollback singkat.
- **Kriteria terima:** push yang membuat pgTAP gagal tidak memicu `supabase db push`; versi CLI
  tetap; log deploy menampilkan daftar migrasi sebelum dipasang.

### CI-03 — `supabase/reset_remote_testing.sql` tidak bisa dijalankan
- **Status:** [TERVERIFIKASI-TES]
- **File:** `supabase/reset_remote_testing.sql` (sekitar baris 30–60, daftar `TRUNCATE`).
- **Masalah:** `TRUNCATE` menyebut ±22 tabel yang tidak ada (mis. `notifications`,
  `guard_payslips`, `cash_transactions`, `payment_allocations`, `complex_configs`), sehingga
  seluruh pernyataan error. Tabel yang benar-benar ada seperti `transactions`,
  `notification_outbox`, `pos_devices`, `user_active_complex`, `device_pairing_codes` tidak ikut.
- **Cara perbaikan:** susun ulang daftar dari `SELECT tablename FROM pg_tables WHERE schemaname='public'`
  pada DB hasil migrasi; pakai `TRUNCATE ... CASCADE` hanya untuk tabel yang ada.
- **Kriteria terima:** tambahkan langkah di `tool/sql_test/run.sh` (atau tes terpisah) yang
  menjalankan skrip ini setelah semua migrasi + `supabase/seed.sql` tanpa error, lalu memastikan
  tabel data kosong.

---

## 2. Prioritas KRITIS

### K-01 — Pendaftar yang belum disetujui (atau ditolak) bisa membaca seluruh data kompleks
- **Status:** [TERVERIFIKASI-TES]
- **File:**
  - `supabase/migrations/0021_onboarding_resident_flow.sql:102` dan `:128` (`submit_registration_v2`
    membuat `users` dengan `is_active=TRUE, is_approved=FALSE` lalu mengisi `user_active_complex`).
  - `supabase/migrations/0006_firebase_identity.sql:97` dan `:122` (`current_user_complex_id`,
    `current_app_user_id`; versi terakhir `current_user_complex_id` ada di `0007_devices_push_pin.sql:122`).
  - Policy baca yang hanya mengecek `complex_id = current_user_complex_id()`: `users`
    (`0008...sql:115`), `transactions` (`0008:178`), `bills` (`0002:116`), juga `houses`, `guards`,
    dan policy baca storage di 0008.
  - Penolakan pendaftaran `0018_onboarding_invites_v2.sql:433` tidak menonaktifkan user.
- **Masalah:** fungsi konteks tidak pernah mengecek `is_approved`. Siapa pun yang tahu kode gabung
  6 karakter (bisa ditebak karena `lookup_complex_server` boleh dipanggil anon tanpa pembatasan,
  dan `firebase-set-claims` memberi role `authenticated` ke pengguna Firebase anonim) langsung
  bisa membaca nama, telepon, email semua warga, data rumah, tagihan, transaksi kas, serta foto
  patroli/selfie/bukti di storage. Juga bisa memanggil RPC yang hanya mengecek "sudah login"
  (mis. `mark_entrusted_checked`, `submit_complaint`).
- **Reproduksi:** akun baru → `submit_registration_v2('<kode gabung>', ...)` → `SELECT * FROM users`
  mengembalikan semua warga kompleks itu.
- **Perilaku yang diharapkan:** pengguna berstatus menunggu hanya bisa melihat dan membatalkan
  `registration_requests` miliknya sendiri. Pendaftar yang ditolak tidak punya akses sama sekali.
- **Cara perbaikan (migrasi baru):**
  1. Ubah `current_app_user_id()` dan `current_user_complex_id()` agar hanya mengembalikan nilai
     bila user `is_active AND is_approved` **atau** punya keanggotaan rumah / masa jabatan pengurus /
     sesi satpam / perangkat pos yang aktif di kompleks itu.
  2. Tambahkan fungsi `current_pending_user_id()` untuk alur pendaftaran, dan ubah policy
     `registration_requests` + RPC pendaftaran agar memakai fungsi itu.
  3. Saat menolak pendaftaran, set `users.is_active = FALSE` dan hapus `user_active_complex`.
  4. Pastikan RPC onboarding (approve/cek status) tetap jalan; telusuri semua pemakai dua fungsi
     konteks dengan `grep -n "current_user_complex_id\|current_app_user_id" supabase/migrations/*.sql`.
- **Kriteria terima / tes pgTAP:** pendaftar menunggu: `SELECT count(*) FROM users` = 0 (selain
  dirinya bila perlu), `bills`/`transactions`/`storage.objects` = 0, `mark_entrusted_checked` dan
  `submit_complaint` ditolak; setelah disetujui, akses normal; setelah ditolak, semua ditolak.
  Jalankan ulang tes 01 dan 02 (multi-tenant) agar tetap lolos.

### K-02 — `record_expense_idempotent` selalu gagal (kolom `balance_idr` tidak ada)
- **Status:** [TERVERIFIKASI-TES]
- **File:** `supabase/migrations/0013_pos_revocation_and_core_cloud_writes.sql:677-790` (baris 719,
  758–760); pemanggil di Dart: `lib/data/services/supabase_rpc_gateway.dart:1734-1765`.
- **Masalah:** fungsi membaca dan mengubah `bank_accounts.balance_idr`, kolom yang tidak pernah
  dibuat. Setiap pencatatan pengeluaran dari aplikasi gagal dengan `42703 column "balance_idr" does not exist`.
- **Perilaku yang diharapkan:** pengeluaran tercatat sebagai baris `transactions` (saldo dihitung
  dari transaksi, sesuai desain tabel lain).
- **Cara perbaikan:** migrasi baru yang mendefinisikan ulang fungsi tanpa logika saldo tersimpan.
  Bila pengecekan saldo cukup diinginkan, hitung saldo dari `opening_balances` + `SUM(transactions)`
  dengan `FOR UPDATE` pada baris `bank_accounts` untuk serialisasi. Validasi juga
  `p_amount_idr > 0`, akun milik `v_complex_id` dan `is_active`.
- **Kriteria terima:** tes pgTAP: bendahara memanggil `record_expense_idempotent` → satu baris
  `transactions` bertipe pengeluaran; panggilan ulang dengan `client_operation_id` sama tidak
  menambah baris; akun kompleks lain ditolak; nominal 0/negatif ditolak.

### K-03 — Menolak pembayaran membuat tagihan terkunci `pending_verification` selamanya
- **Status:** [TERVERIFIKASI-TES]
- **File:** `supabase/migrations/0003_rpcs.sql:225-233` (cabang tolak `verify_payment_atomic`,
  satu-satunya definisi), pengecekan `ALREADY_SUBMITTED` di `0040_fix_rpc_nulls_and_analytics.sql:104-118`.
- **Masalah:** saat ditolak, status `payments` menjadi `rejected` tetapi `bills` bulan itu tetap
  `pending_verification`. Kiriman ulang warga selalu ditolak `ALREADY_SUBMITTED`; warga tidak bisa
  membayar bulan itu lagi.
- **Reproduksi:** warga kirim bukti → ketua menolak → warga kirim lagi → `ALREADY_SUBMITTED`.
- **Cara perbaikan:** di cabang tolak (migrasi baru, `CREATE OR REPLACE` fungsi utuh), dalam
  transaksi yang sama:
  ```sql
  UPDATE bills SET status = 'unpaid'
  WHERE complex_id = v_payment.complex_id AND house_id = v_payment.house_id
    AND billing_month = ANY (v_payment.billing_months)
    AND status = 'pending_verification'
    AND NOT EXISTS (SELECT 1 FROM payments p2 WHERE p2.id <> v_payment.id
                    AND p2.house_id = v_payment.house_id AND p2.status = 'pending'
                    AND billing_month = ANY (p2.billing_months));
  ```
- **Kriteria terima:** tes pgTAP: kirim → tolak → status tagihan `unpaid` → kirim ulang berhasil.
  Kombinasikan dengan tes CI-01 (batas 3 kali).

### K-04 — Menyetujui pembayaran menandai tagihan lunas berapa pun nominalnya
- **Status:** [TERVERIFIKASI-TES] (kasus Rp1 dan tagihan `exempt`), [TERVERIFIKASI-KODE] (sisanya)
- **File:** `supabase/migrations/0003_rpcs.sql:195-220` (`verify_payment_atomic` cabang setuju),
  `0040_fix_rpc_nulls_and_analytics.sql` (`submit_payment_idempotent`, pengecekan bukti sekitar
  baris 127 dan 173), `0031_dues_period_and_rate_change.sql:192-296` (`set_fee_rate`).
- **Masalah:**
  1. Transfer Rp1 disetujui → tagihan Rp100.000 menjadi `paid` dengan `paid_amount_idr = 100000`,
     sementara pemasukan tercatat Rp1.
  2. Tagihan `exempt` di bulan yang sama ikut diubah menjadi `paid` (memperbesar angka koleksi).
  3. Tagihan selisih kenaikan tarif yang dibuat saat pembayaran masih menunggu ikut ditandai lunas.
  4. `submit_payment_idempotent` menerima bulan tanpa tagihan atau tanggal bukan tanggal 1.
  5. Hash bukti (`p_proof_sha256`) dipercaya dari klien dan `proof_url` tidak dicek berada di path
     milik pengirim, jadi bukti warga lain bisa dipakai ulang.
  6. Ketua/bendahara bisa mengirim pembayaran untuk rumah lain lalu menyetujuinya sendiri (yang
     diblokir hanya rumah si verifikator).
- **Cara perbaikan (migrasi baru):**
  - Di `submit_payment_idempotent`: normalisasi `billing_months` ke `date_trunc('month', m)::date`,
    tolak bila ada bulan tanpa tagihan `unpaid`, tolak `proof_url` yang tidak berawalan
    `<complex_id>/<user_id>/`.
  - Di cabang setuju: hanya ubah tagihan berstatus `pending_verification` milik bulan itu (jangan
    `exempt`, jangan tagihan yang dibuat setelah `payments.created_at`); bandingkan
    `total_transfer_idr - unique_code_idr` dengan jumlah tagihan; bila kurang, set
    `payments.status = 'underpaid'` dan jangan tandai lunas semua; isi `paid_amount_idr` sesuai
    alokasi sebenarnya.
  - Tolak bila `verifier_user_id = submitted_by` (`SELF_APPROVAL_FORBIDDEN`).
- **Kriteria terima / tes pgTAP:** transfer Rp1 → `underpaid`, tagihan tetap belum lunas; tagihan
  `exempt` tidak berubah; tagihan selisih tarif tetap `unpaid`; self-approve ditolak; dua kiriman
  identik untuk bulan tanpa tagihan ditolak.
- **Terkait klien:** S-20 (repo Dart juga selalu menandai "Lunas").

### K-05 — Semua cap waktu antrean offline terkirim 7 jam ke depan (foto patroli ditolak)
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/data/services/supabase_data_gateway.dart` baris 660, 692, 723, 760, 785, 803, 845, 888
  (`item.clientCapturedAtWib.toUtc()`); `lib/core/utils/wib_date_time.dart:112-115`;
  server: `supabase/migrations/0015_multi_tenant_hardening.sql` (wrapper `submit_patrol_photo_idempotent`
  sekitar baris 64, cek `p_client_captured_at > NOW() + 10 min`), `0012_patrol_round_upsert_and_offline_sync.sql:234`.
- **Masalah:** `clientCapturedAtWib` adalah DateTime fake-UTC berisi jam WIB. `.toUtc()` pada nilai
  yang sudah `isUtc` tidak mengubah apa pun, sehingga server menerima jam WIB berakhiran `Z`
  (lebih 7 jam). Server menolak foto patroli dengan `INVALID_CAPTURE_TIME`; karena kode ini tidak
  ada di `permanentErrorCodes`, item diulang 8 kali lalu masuk dead-letter. Efek yang sama terjadi
  pada `p_client_recorded_at` pembayaran, event gerbang, tanggal aktivitas tambahan (setelah 17:00
  WIB tercatat besok), dan path tahun/bulan di storage.
- **Reproduksi:** foto patroli pukul 10:00 WIB offline → flush → server menerima
  `...T10:00:00Z` (=17:00 WIB) → ditolak.
- **Cara perbaikan:**
  1. Tambahkan `static DateTime wibToUtc(DateTime wib) => DateTime.utc(wib.year, wib.month, wib.day, wib.hour, wib.minute, wib.second, wib.millisecond).subtract(wibOffset);`
     di `WibDateTime`.
  2. Ganti semua `clientCapturedAtWib.toUtc()` dengan `WibDateTime.wibToUtc(...)`. Cari juga
     pemakaian lain: `grep -rn "Wib.*\.toUtc()" lib/`.
  3. Tambahkan `INVALID_CAPTURE_TIME` ke daftar error permanen supaya tidak berputar 8 kali.
- **Kriteria terima:** unit test `flushOfflineItem` dengan gateway palsu: foto diambil
  `WibDateTime.wib(2026,12,14,10,0)` menghasilkan `p_client_captured_at == '2026-12-14T03:00:00.000Z'`.
  Uji yang sama untuk pembayaran dan event gerbang.

### K-06 — Layar darurat menyatakan "satpam sedang menuju" padahal belum ada yang terkirim
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/ui/features/warga/warga_home_view.dart:354-359`,
  `lib/ui/features/warga/complaints_and_emergency_views.dart:447-461`,
  `lib/data/repositories/komplek_repository.dart:6164-6203` (`triggerEmergency`).
- **Masalah:** `triggerEmergency()` langsung mengisi `status: guardResponding` dan
  `respondedAtWib: now` secara lokal. Layar menampilkan "<nama satpam> sedang menuju Rumah X" dan
  "Lokasi sudah dikirim otomatis" walaupun panggilan cloud gagal, HP offline, atau tidak ada satpam
  bertugas. Alarm tidak dimasukkan ke antrean offline sehingga tidak pernah dicoba ulang. Menahan
  tombol lagi menimpa `activeEmergencyAlert` tanpa dedupe.
- **Reproduksi:** mode pesawat → tahan tombol darurat 2 detik → layar menyatakan satpam menuju.
- **Perilaku yang diharapkan:** status awal "Mengirim…", lalu "Terkirim" setelah server
  mengonfirmasi, lalu "Satpam merespons" hanya dari data server. Bila gagal: banner merah dengan
  tombol telepon dan WhatsApp satpam/pengurus di posisi teratas.
- **Cara perbaikan:** tambah status `sending/sent/failed` di model alarm; panggil RPC dengan
  `client_operation_id`; bila gagal jaringan masukkan ke antrean offline prioritas tinggi dan
  coba ulang; blokir pemicu baru selama ada alarm aktif.
- **Kriteria terima:** widget test dengan cloudTrigger yang mengembalikan kegagalan → tidak ada teks
  "sedang menuju", banner gagal tampil, tombol telepon terlihat. Unit test: dua kali tahan →
  hanya satu alarm.

### K-07 — Saldo kas/bank dihitung dari daftar transaksi yang dipotong 500 baris
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/data/services/supabase_data_gateway.dart:296-302` (`transactions` `limit: 500`,
  urut `tx_date` menurun); `lib/data/services/supabase_snapshot_hydrator.dart:196-214` dan `254-257`
  (`balanceIdr = opening + Σ(transaksi yang terambil)`).
- **Masalah:** begitu kompleks punya lebih dari 500 transaksi (100 rumah × 12 bulan < 6 bulan),
  saldo semua akun salah diam-diam. Pola pemotongan yang sama ada di `payments` (500), `attendance`
  (1000), `patrol_photos` (1000), `point_ledger` (500), `complaints` (200); semua agregat dari
  daftar ini (gaji, rating, foto ronde) ikut salah.
- **Cara perbaikan:** buat RPC server `get_account_balances()` (RLS-aware, `SECURITY DEFINER` dengan
  cek kompleks) yang mengembalikan saldo per akun dari `opening_balances + SUM(transactions)`, dan
  pakai di hydrator. Untuk daftar lain, ambil agregat dari server atau paginasi penuh seperti
  `_selectAllBillsOptional`. Jangan pernah menghitung total dari daftar yang dibatasi.
- **Kriteria terima:** unit test hydrator: saldo awal 0, 600 transaksi pemasukan @1.000, gateway
  palsu yang hanya mengembalikan 500 → saldo tetap 600.000 (karena memakai RPC saldo). Tes pgTAP
  untuk `get_account_balances`.

### K-08 — Satpam bisa bertindak atas nama satpam lain dan membaca slip gajinya
- **Status:** [TERVERIFIKASI-TES]
- **File:** `supabase/migrations/0008_rls_hardening_rpcs_and_indexes.sql:25-40` (`is_guard_session`),
  policy `payslips` di `0043_guard_ops_payroll_rating_rpcs.sql:6`, `request_cash_advance`
  (`0043:107-171`), `request_leave_or_swap` (`0043:226-307`), `claim_shift_offer_v2` (`0043:312-373`).
- **Masalah:** `is_guard_session()` bernilai benar untuk **semua** akun pribadi dengan
  `primary_role='satpam'`, bukan hanya HP pos bersama. Pengecekan `is_guard_session OR own guard`
  jadi lolos untuk satpam mana pun. Satpam 1 bisa membaca slip gaji satpam 2 dan membuat kasbon
  Rp2.000.000 atas nama satpam 2. HP pos bisa membaca slip semua satpam dan telepon/email semua warga.
- **Cara perbaikan (migrasi baru):** pisahkan `is_pos_device()` (perangkat pos terpasang) dan
  `current_guard_id()` (satpam pribadi). Untuk aksi atas nama satpam: wajib
  `p_guard_id = current_guard_id()`, atau `is_pos_device()` **plus** verifikasi PIN satpam yang
  dimaksud. Hapus cabang `is_guard_session` dari policy `payslips`. Batasi kolom telepon/email
  `users` untuk HP pos (view atau RPC khusus).
- **Kriteria terima / tes pgTAP:** satpam 1 membaca slip satpam 2 → 0 baris; satpam 1 membuat kasbon
  untuk satpam 2 → error; satpam membaca slipnya sendiri → berhasil; HP pos tanpa PIN tidak bisa
  membuat kasbon.

---

## 3. Prioritas TINGGI

### T-01 — Bayar tunai saat transfer masih menunggu verifikasi tercatat dua kali
- **Status:** [TERVERIFIKASI-TES]
- **File:** `supabase/migrations/0044_finance_and_disputes_rpcs.sql:88-165` (`record_cash_payment`,
  baris 119, 142, 152).
- **Masalah:** fungsi ikut memproses tagihan `pending_verification`, tanpa kunci, dan transfer yang
  menunggu tetap bisa disetujui. Hasil: dua baris pemasukan (100.000 "Iuran Tunai" dan 100.007
  "Iuran warga"). Nomor kuitansi `'TUNAI-'||to_char(NOW(),'YYYYMMDDHH24MISS')` (UTC) unik global,
  jadi dua pencatatan tunai pada detik yang sama (di kompleks mana pun) gagal.
- **Cara perbaikan:** `SELECT ... FOR UPDATE` pada tagihan; tolak atau tandai `superseded`
  pembayaran transfer `pending` untuk bulan yang sama (beri tahu warga); nomor kuitansi dari
  sequence per kompleks dengan waktu WIB.
- **Kriteria terima:** tes pgTAP skenario di atas → hanya satu pemasukan; dua pencatatan tunai
  beruntun di detik yang sama berhasil dengan nomor berbeda.

### T-02 — Pengaduan anonim bisa dibongkar identitasnya dan kuota anonim bisa dihabiskan orang lain
- **Status:** [TERVERIFIKASI-TES]
- **File:** `supabase/migrations/0013_pos_revocation_and_core_cloud_writes.sql:591-671`
  (`submit_complaint`, kuota baris 629–634, `complaint_history.changed_by` baris 663), policy baca
  `complaint_history` di `0008:304`.
- **Masalah:** (1) `complaint_history.changed_by` berisi pelapor dan bisa dibaca seluruh kompleks,
  jadi join ke `users` membuka nama pelapor "rahasia". (2) Tidak ada cek keanggotaan rumah, dan
  kuota "2 aduan anonim per bulan" dihitung per rumah, sehingga warga B bisa menghabiskan kuota
  rumah A.
- **Cara perbaikan:** isi `changed_by = NULL` untuk aduan anonim (simpan pelapor hanya di kolom
  yang dilindungi); samakan policy `complaint_history` dengan policy `complaints`; wajib anggota
  `p_house_id` (atau jadikan rumah sekadar lokasi); hitung kuota per `reporter_user_id`.
- **Kriteria terima:** tes pgTAP: tetangga tidak bisa mendapatkan pelapor anonim lewat join apa
  pun; dua aduan anonim warga B terhadap rumah A tidak memengaruhi kuota warga rumah A.

### T-03 — Banyak RPC gerbang/satpam hanya mengecek "sudah login"
- **Status:** [TERVERIFIKASI-TES] (`mark_entrusted_checked`), [TERVERIFIKASI-KODE] (lainnya)
- **File:** `0046_gate_ops_and_house_watch_rpcs.sql:36-52` (`allow_guest_visit`), `:56-77`
  (`mark_package_picked_up`), `:81-109` (`create_logbook_entry`), `:153-181` (`mark_entrusted_checked`);
  `0044:464-498` (`submit_patrol_dispute`); `0045:244-261` (`acknowledge_schedule_change`).
- **Masalah:** satu-satunya cek adalah `v_complex_id IS NOT NULL`. Tidak ada cek peran, status, atau
  bahwa `p_house_id`/`p_guard_id`/`p_round_id` milik kompleks yang sama. Warga mana pun bisa
  menandai paket tetangga sudah diambil, mengizinkan tamu untuk rumah lain, atau menulis logbook
  dan sanggahan patroli atas nama satpam.
- **Cara perbaikan:** per fungsi: `allow_guest_visit`/`mark_package_picked_up` → anggota rumah atau
  satpam/pos; `create_logbook_entry`/`mark_entrusted_checked` → sesi satpam/pos; `submit_patrol_dispute`
  → satpam pemilik ronde; `acknowledge_schedule_change` → satpam yang dijadwalkan. Validasi semua
  ID terhadap `v_complex_id` dan transisi status (mis. paket yang sudah diambil tidak bisa diambil lagi).
- **Kriteria terima:** tes pgTAP negatif untuk setiap fungsi (warga lain, kompleks lain, status salah).

### T-04 — Jadwal `pg_cron` (tagihan bulanan, pengingat, send-push, arsip) bisa tidak pernah terpasang
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `0009_notifications_cron_and_pdp.sql:386-412`, `0010_edge_function_cron_schedules.sql:162-188`,
  `0014_daily_noon_reminder_and_storage_shedding.sql:135-147`.
- **Masalah:** jadwal hanya didaftarkan bila ekstensi `pg_cron` sudah aktif; migrasi tidak pernah
  membuatnya, dan kegagalan ditelan (`EXCEPTION WHEN OTHERS → NOTICE`). Di proyek baru, tagihan
  bulanan dan push diam-diam tidak pernah berjalan, dan mengaktifkan `pg_cron` belakangan tidak
  memperbaikinya.
- **Cara perbaikan:** migrasi baru dengan `CREATE EXTENSION IF NOT EXISTS pg_cron` (dan `pg_net`
  bila dipakai), fungsi `app.ensure_cron_schedules()` yang idempoten (unschedule lalu schedule),
  dan pemeriksaan di `quota-check`/job health yang memberi peringatan bila jadwal hilang.
- **Kriteria terima:** setelah migrasi, `SELECT jobname FROM cron.job` berisi semua job yang
  diharapkan (di lingkungan uji yang punya pg_cron; di harness lokal tanpa pg_cron, fungsi harus
  memberi `WARNING` yang jelas, bukan diam).

### T-05 — Cache snapshot offline tidak terikat ke pengguna (user B bisa melihat data user A)
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/ui/routing/app_session.dart:396-437` (`_onFirebaseAuthChanged` membersihkan antrean
  tetapi tidak `_snapshotCache`), `:525-546` (`_restoreCachedSnapshotIfAvailable`, dipanggil dari
  `:498-499` dan `:507-509` saat error jaringan); `lib/data/services/local_snapshot_cache.dart:30-98`
  (satu kunci global, teks polos di SharedPreferences/localStorage).
- **Masalah:** bila sesi A berakhir sendiri (token dicabut/kedaluwarsa), cache tetap ada. User B
  login di HP yang sama, `ensureSupabaseClaims` atau `my_complexes` timeout → B ditampilkan data
  kompleks A lengkap (telepon, email, pembayaran, rekening).
- **Cara perbaikan:** simpan UID Firebase (dan `complexId`) di cache; tolak memuat bila UID berbeda;
  hapus cache di cabang `user == null`; pertimbangkan penyimpanan terenkripsi atau buang kolom PII.
- **Kriteria terima:** unit test: simpan cache sebagai uid A, auth palsu uid B, klaim gagal
  `NETWORK_OFFLINE` → repository tetap placeholder (tidak memuat cache A).

### T-06 — Data offline yang belum tersinkron hilang diam-diam saat logout/sesi habis
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/ui/routing/app_session.dart:417` (`syncQueue.clear()` saat auth null) dan `:1405`
  (`signOutCloud`); `lib/ui/features/warga/info_rating_profile_views.dart:838-845` (tombol ganti akun
  tanpa peringatan); `lib/data/services/offline_sync_queue.dart:146-154` (`clear()` tidak menghapus file foto).
- **Masalah:** bukti bayar atau foto patroli yang belum terkirim dibuang saat "Ganti akun" atau saat
  token dicabut (termasuk pencabutan HP pos, `app_session.dart:267`). File JPEG yatim tetap di
  `jaga_komplek_offline_photos/` dan menghabiskan batas 150 file.
- **Cara perbaikan:** blokir/konfirmasi logout bila `pendingCount + deadLetterCount > 0` dengan
  opsi "Kirim sekarang"; untuk sesi habis tanpa sengaja, simpan antrean per UID sampai user yang
  sama login lagi; `clear()` juga menghapus blob.
- **Kriteria terima:** widget test: antre 2 item → ketuk ganti akun → muncul dialog konfirmasi;
  setelah dikonfirmasi, blob store kosong. Unit test: sesi habis lalu login ulang UID sama → antrean
  masih ada.

### T-07 — Penyimpanan foto offline menghapus foto yang masih menunggu unggah; unggahan lanjut tanpa foto
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/data/services/offline_photo_store_io.dart:62-84` (`_pruneIfOverCap`, maks 150, yang
  tertua dulu) dan `:120-139` (ENOSPC menghapus 10 tertua; rethrow di 139);
  `lib/data/services/supabase_data_gateway.dart:652-667`, `:714-730`, `:750` (bila `readBytes` null,
  RPC tetap dipanggil dengan `photoUrl = ''` atau `proofUrl: null`);
  `lib/data/repositories/komplek_repository.dart:7953-7958` (`_pendingBlobWrites.clear()` sebelum
  `await Future.wait(writes)`); `app_session.dart:351,376,715` (dipanggil `unawaited` tanpa try/catch).
- **Masalah:** satpam offline satu shift panjang (>150 foto) → foto terawal (yang justru akan
  diunggah berikutnya) dihapus → RPC patroli/pembayaran dikirim dengan URL kosong; bukti bayar
  bisa diterima tanpa gambar. Bila penulisan blob gagal, exception tidak tertangkap dan foto hilang.
- **Cara perbaikan:** prune hanya blob yang ID operasinya tidak ada di antrean pending/failed; bila
  `photoBlobRef` ada tetapi byte hilang, kembalikan error permanen `PHOTO_MISSING` (dead-letter,
  jangan kirim RPC); tangkap error penulisan per item (`PHOTO_WRITE_FAILED`); pindahkan pelacakan
  penulisan tertunda ke blob store/antrean agar selamat saat repository diganti.
- **Kriteria terima:** unit test dengan `maxStoredFiles: 3`, antre 5 foto, flush → tidak ada RPC
  dengan `photoUrl` kosong; blob store palsu yang `writeBytes`-nya melempar → `flushOfflineSync`
  mengembalikan `AppFailure`, tidak melempar.

### T-08 — Tidak ada timeout jaringan; satu request macet membekukan hidrasi dan antrean
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/data/services/firebase_supabase_bootstrap.dart:22-61` dan `:165-207`;
  `lib/ui/routing/app_session.dart:582-728` (`_hydratingSnapshot` tetap true, `:595-597`);
  `lib/data/services/offline_sync_queue.dart:337-339` (`_isSyncing` tetap true).
- **Masalah:** tidak ada `.timeout()` di gateway RPC/data/storage maupun `ensureSupabaseClaims`.
  Perpindahan Wi-Fi ke seluler saat request berjalan bisa meninggalkan koneksi setengah terbuka;
  aplikasi tertahan di "Memuat" atau data basi, dan antrean tidak pernah terkuras sampai aplikasi
  ditutup.
- **Cara perbaikan:** bungkus panggilan transport dengan timeout (mis. RPC 20 dtk, unggah 60 dtk,
  snapshot 45 dtk) dipetakan ke kode `TIMEOUT` (transient); pastikan blok `finally` mereset flag.
- **Kriteria terima:** transport palsu yang tidak pernah selesai → `hydrateActiveCloudComplex`
  gagal `TIMEOUT` dan panggilan kedua benar-benar berjalan; antrean juga.

### T-09 — Item antrean tidak menyimpan `complexId`/UID; diputar ulang di kompleks yang salah
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/data/services/offline_sync_queue.dart:18-54` (model item);
  `lib/ui/routing/app_session.dart:1372-1392` (`switchCloudComplex` tidak memisahkan antrean),
  `:697` (`existingSyncQueue`), `:902`, `:919-921` (flusher memakai `complexId` baru).
- **Masalah:** pengurus yang tergabung di dua kompleks mengantre pengeluaran/bukti di kompleks A
  lalu pindah ke B → foto diunggah ke prefix B dan RPC berjalan dalam konteks B.
- **Cara perbaikan:** cap `complexId` dan `uid` pada setiap item saat diantre (dengan migrasi format
  penyimpanan yang toleran terhadap item lama); flusher memakai `complexId` milik item dan menahan
  item yang UID/kompleksnya tidak cocok dengan sesi.
- **Kriteria terima:** unit test: antre di A, pindah ke B, flush → item tidak dikirim ke B; kembali
  ke A → item terkirim.

### T-10 — Token push tidak dicabut dengan andal; notifikasi user lama tetap masuk di HP bersama
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/data/services/push_notification_service.dart:593-605` (`unregisterCurrentToken`
  menghapus token lokal sebelum hapus di server, tanpa retry); `firebase_supabase_bootstrap.dart:375-383`
  (timeout 3 dtk, error ditelan); `app_session.dart:400-437` (cabang auth null tanpa pembersihan
  push); `lib/main.dart:142-157` (`initialize()` sekali per proses).
- **Masalah:** `FirebaseMessaging.deleteToken()` tidak pernah dipanggil. Bila A logout offline atau
  sesinya habis lalu B login, server masih memetakan token ke A: HP B menerima notifikasi pembayaran
  dan darurat milik A, termasuk aksi "Bukan saya" yang bisa mengunci PIN satpam.
- **Cara perbaikan:** panggil `deleteToken()` saat logout; simpan penanda "hapus token tertunda" dan
  coba lagi di sesi online berikutnya; jalankan registrasi senyap ulang di setiap login.
- **Kriteria terima:** unit test: logout dengan `deletePushToken` gagal → penanda tersimpan; login
  berikutnya memanggil delete lalu upsert.

### T-11 — Penulisan uang tanpa kunci idempotensi bisa tercatat ganda setelah timeout
- **Status:** [TERVERIFIKASI-KODE] (klien); dedupe server belum dicek
- **File:** `lib/data/services/supabase_rpc_gateway.dart:2165-2183` (`recordOtherIncome`),
  `:2185-2196` (`createAccountTransfer`), juga `requestCashAdvance`, `submitComplaint` (`:1703`),
  `triggerEmergencyAlert` (`:1639`); `komplek_repository.dart:4452-4468` dan sekitar `:4542`.
- **Masalah:** optimistic insert di-rollback pada kegagalan apa pun, termasuk `TIMEOUT` dan
  `NETWORK_OFFLINE` di mana server mungkin sudah commit. Bendahara memasukkan ulang → dua entri.
- **Cara perbaikan:** tambah parameter `p_client_operation_id` di RPC server (pola
  `record_expense_idempotent` + `sync_queue_receipts`), kirim dari klien; pada error jaringan jangan
  rollback, tandai "menunggu" dan rekonsiliasi saat hidrasi berikutnya.
- **Kriteria terima:** RPC palsu yang commit lalu melempar timeout; retry dengan op ID sama
  menghasilkan satu transaksi (tes Dart + tes pgTAP untuk RPC server).

### T-12 — Lookup idempotensi tidak dibatasi; replay ID operasi melewati cek PIN
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `verify_payment_idempotent` (`0008:841-901`), `_guard_check_in_impl` (0013, diganti nama di
  `0015:188`), `_submit_patrol_photo_impl` (0015).
- **Masalah:** `sync_queue_receipts` dicari hanya dengan `client_operation_id`, tanpa filter kompleks,
  user, atau jenis operasi. Karena cek receipt dilakukan sebelum cek PIN, ID operasi yang diputar
  ulang melewati cek PIN dan mengembalikan payload operasi lain (bisa milik kompleks lain).
- **Cara perbaikan:** filter `complex_id`, `user_id` (atau `auth_sub`), dan `operation_type` di semua
  lookup; lakukan cek PIN sebelum mengembalikan hasil tersimpan untuk operasi yang butuh PIN.
- **Kriteria terima:** tes pgTAP: ID operasi dari kompleks A dipakai di kompleks B → tidak
  mengembalikan payload A; replay check-in tanpa PIN benar → ditolak.

### T-13 — Bukti bayar dan foto patroli bisa ditimpa setelah dikirim; foto sensitif terlihat semua anggota
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `supabase/migrations/0039_storage_update_policy.sql:9` (policy UPDATE), policy INSERT di
  0008 dan `0038_fix_tasklist_rpcs.sql:35`, policy baca storage di 0008.
- **Masalah:** path `payment-proofs` milik warga dan `patrol-photos`/`selfies` sesi satpam bisa
  di-UPDATE, jadi bukti bisa diganti setelah dikirim atau disetujui; `proof_sha256`/`photo_sha256`
  tidak dicek ulang. Selfie satpam, foto patroli, foto aduan terbaca semua anggota (termasuk
  pendaftar menunggu, lihat K-01).
- **Cara perbaikan:** hapus UPDATE untuk bucket bukti (tulis-sekali; nama file berisi op ID);
  batasi baca selfie/patroli ke pengurus dan satpam; bukti bayar ke pengirim + bendahara/ketua.
- **Kriteria terima:** tes pgTAP pada `storage.objects` (stub di `tool/sql_test/bootstrap.sql`):
  update ditolak; warga biasa tidak bisa membaca selfie satpam.

### T-14 — `DEMO_MODE` default `true` (gagal-terbuka)
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/data/services/supabase_rest_client.dart:25`, `:44-47`
  (`bool.fromEnvironment('DEMO_MODE', defaultValue: true)`); `lib/main.dart:81-92`
  (`createPilotDemo`), `komplek_repository.dart:203-207` (PIN contoh `123456`).
- **Masalah:** build rilis manual tanpa `--dart-define=DEMO_MODE=false` mengirim mode demo (data
  contoh, pengalih akun, PIN contoh) walau kunci Supabase tersedia. Hanya CI yang menyetelnya.
- **Cara perbaikan:** default `false`; atau lempar error saat `kReleaseMode && isDemoBuild && isConfigured`.
  `lib/main_demo.dart` menyetel demo secara eksplisit.
- **Kriteria terima:** perluas `test/onboarding/release_mode_guard_test.dart` untuk kasus define tidak ada.

### T-15 — Tagihan selisih kenaikan tarif salah
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/domain/engines/billing_engine.dart:137-157` (nominal selisih baris 149),
  `komplek_repository.dart:4166-4189`.
- **Masalah:** (a) bulan yang sudah punya selisih dari kenaikan sebelumnya dilewati
  (`alreadyHasDiff`), jadi kenaikan kedua tidak tertagih (contoh: prabayar Jan–Des 100rb, naik
  120rb mulai Mar, naik lagi 150rb mulai Jun → Jun–Des tidak ditagih 30rb tambahan); (b) selisih
  memakai `newRateIdr` untuk semua bulan setelah tanggal berlaku, mengabaikan tarif terjadwal
  berikutnya; (c) tagihan `pendingVerification` atau terbayar sebagian tidak ditarif ulang dan
  tidak diberi selisih.
- **Cara perbaikan:** selisih bulan m = `component.rateForMonth(m)` − (terbayar + jumlah selisih yang
  sudah ada); ID selisih unik per tarif, mis. `diff_<house>_<month>_<comp>_<rateId>`; tarif ulang
  sisa tagihan pending/terbayar sebagian.
- **Kriteria terima:** unit test: dua kenaikan berturut-turut → total selisih = tarif akhir − tarif
  awal; tarif terjadwal masa depan dihormati; tagihan pending ditarif ulang.

### T-16 — Deteksi kode unik memakai `received % 1000 == uniqueCode`
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/domain/engines/billing_engine.dart:229-235` (cek), `:176-187` (nominal), `:360-363`
  (tanda "Tanpa kode unik").
- **Masalah:** hanya benar bila tagihan bersih kelipatan 1.000. Contoh: kredit 20.500, tagihan
  150.000, kode 7 → transfer tepat 129.507; 507 ≠ 7, kode tidak dikenali dan 7 menjadi kredit;
  bulan berikutnya 150.000 ditandai "Tanpa kode unik". Iuran tidak bulat (75.500) atau cicilan THR
  bernasib sama.
- **Cara perbaikan:** bandingkan `received == netDue + uniqueCode` (nilai dari
  `computeUniqueTransferAmount`); tanda "Tanpa kode unik" bila `received != nominal tepat`.
- **Kriteria terima:** `allocateMultiMonthPayment` kredit 20.500, subtotal 150.000, kode 7, diterima
  129.507 → `uniqueCodeIncomeIdr == 7`, kredit tersisa 0.

### T-17 — Pencocokan mutasi bank mengabaikan tanggal dan tidak "memakai" mutasi
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `billing_engine.dart:353-358`, `komplek_repository.dart:4027-4039`.
- **Masalah:** `bankMutations.any(akun && nominal)` saja. Rumah yang tiap bulan mentransfer nominal
  sama → mutasi bulan lalu "cocok" dengan bukti palsu bulan ini; satu mutasi bisa cocok dengan
  banyak kiriman.
- **Cara perbaikan:** syaratkan tanggal mutasi di antara (submittedAt − N hari) dan
  (submittedAt + 1 hari); simpan `matchedPaymentId` pada mutasi dan kecualikan mutasi yang sudah dipakai.
- **Kriteria terima:** mutasi Desember 150.007 tidak cocok untuk kiriman Januari 150.007; satu mutasi
  maksimal cocok dengan satu pembayaran.

### T-18 — Batas kasbon (50% gaji, satu aktif) bisa dilewati
- **Status:** [TERVERIFIKASI-KODE] (klien); lihat juga K-08 untuk server
- **File:** `lib/domain/engines/finance_and_payroll_engine.dart:277-299`;
  `komplek_repository.dart:5376-5408`, `:5438-5459`, `:7597-7600`;
  `lib/ui/features/pengurus/admin_guards_patrol_views.dart:563-577`; server `0043:107-171`.
- **Masalah:** permintaan baru `isActive: false`, validasi hanya memblokir yang aktif → N permintaan
  masing-masing 50%; `approveCashAdvance` tidak cek ulang; pengurus mana pun bisa menyetujui (bukan
  hanya bendahara/ketua), tanpa cek menyetujui diri sendiri; slip gaji hanya memotong satu kasbon
  aktif; UI menampilkan kasbon yang sudah lunas dengan tombol "Setujui kasbon" yang hasilnya diabaikan.
- **Cara perbaikan:** status `pending/approved/rejected/repaid`; pending ikut memblokir; validasi
  ulang saat menyetujui (klien dan server); wajib `canVerifyPayments`; jumlahkan semua kasbon aktif
  di slip; tampilkan snackbar bila gagal.
- **Kriteria terima:** dua permintaan pending 50% → yang kedua ditolak; menyetujui keduanya ditolak
  (Dart + pgTAP).

### T-19 — Menempel "1.500.000,00" atau "Rp 150.000,00" di kolom Rupiah menjadi 100 kali lipat
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/ui/core/formatters/rupiah_input_formatter.dart:17-33`,
  `lib/core/utils/input_validators.dart:221-255`, `lib/core/utils/rupiah_formatter.dart:47-52`
  (`tryParseDigits`).
- **Masalah:** semua non-digit dibuang sehingga ",00" ikut jadi digit (150.000,00 → 15.000.000).
  Juga "-50.000" diterima sebagai 50.000 dan "Rp 1,5 jt" menjadi 15. Berlaku untuk tarif iuran,
  pengeluaran, nominal pembayaran; form pengurus tidak punya pengaman sama sekali.
- **Cara perbaikan:** buang akhiran desimal `[.,]\d{1,2}$` dulu (seperti `parseBankAmount`), tolak
  tanda minus dan huruf liar.
- **Kriteria terima:** tes tabel: `"150.000,00" → 150000`, `"Rp 150.000,00"` pada `formatEditUpdate`
  → `"150.000"`, `"-1" → error`, `"1,5jt" → error`.

### T-20 — Impor Excel rumah kehilangan data
- **Status:** [TERVERIFIKASI-KODE] (angka "12.0" [DUGAAN])
- **File:** `lib/ui/features/pengurus/excel_house_importer.dart:89-115`,
  `lib/ui/features/pengurus/admin_governance_setup_views.dart:1286-1290`,
  `komplek_repository.dart:6665-6691`.
- **Masalah:** kolom Status, Pemilik, Telepon diparse lalu dibuang (hanya `block,number,gang` digabung
  jadi CSV); repo memaksa `HouseStatus.occupied` sehingga rumah "Kosong" ditagih penuh; nama gang
  berkoma ("Gang Melati, RT 03") menggeser kolom; sel angka bisa terbaca "12.0" dan gagal regex
  `^[0-9]{1,4}[A-Za-z]?$`; sel blok yang di-merge menjadi null sehingga baris dilewati; header
  diasumsikan di baris 1; dekode file besar di UI thread.
- **Cara perbaikan:** kirim baris terstruktur ke repo (bukan teks CSV); petakan Status ke
  `HouseStatus`; normalisasi sel angka bulat ke string bilangan bulat; bawa blok terakhir untuk sel
  merge; deteksi baris header dari nama kolom; batasi ukuran file; dekode dengan `compute`.
- **Kriteria terima:** baris "Kosong" → rumah kosong; gang berkoma utuh; `12.0` → `"12"`; sel blok
  merge terisi.

### T-21 — Satu HP pos bisa mengunci satpam mana pun 24 jam; check-in baru mengeluarkan satpam lain
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `0013_pos_revocation_and_core_cloud_writes.sql:281` (lockout), `:340-342` (auto-logout).
- **Masalah:** lima PIN salah dari HP pos mana pun mengunci satpam itu 24 jam (bisa disalahgunakan
  untuk mengunci semua satpam). Check-in baru otomatis mengeluarkan semua satpam lain yang bertugas,
  merusak shift berdua.
- **Cara perbaikan:** lockout bertahap (mis. 5 menit, 15 menit, 1 jam) per pasangan perangkat+satpam,
  pengurus bisa membuka kunci; auto-logout hanya untuk satpam di slot shift yang sama bila aturan
  kompleks satu satpam per shift.
- **Kriteria terima:** tes pgTAP: 5 PIN salah → terkunci sementara, bukan 24 jam; dua satpam di shift
  berdua tetap tercatat.

### T-22 — Kode gabung dan login anonim mudah disalahgunakan
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `0011_hijack_protection_cloud_sync_and_directory.sql:420-475` (`lookup_complex_server`,
  bisa dipanggil anon tanpa pembatasan), `generate_join_code` (bias modulo kecil), `create_complex`
  (bisa dipanggil pengguna anonim tanpa batas), `supabase/functions/firebase-set-claims/index.ts`
  (mengembalikan body error Identity Toolkit mentah ke klien); perbandingan secret tidak
  constant-time di `quota-check` dan `archive-photos`.
- **Masalah:** kode 6 karakter bisa ditebak dengan brute force (memperparah K-01); kompleks palsu
  bisa dibuat massal sehingga menghabiskan kuota free tier.
- **Cara perbaikan:** tabel `rate_limits` (per `auth_sub`/IP dari header) untuk lookup dan
  create_complex; wajib akun non-anonim untuk `create_complex`; perpanjang kode atau tambahkan
  persetujuan pengurus (sudah ada) + kedaluwarsa; samarkan error di firebase-set-claims; pakai
  perbandingan constant-time (`crypto.subtle.timingSafeEqual` atau bandingkan HMAC).
- **Kriteria terima:** tes pgTAP: lebih dari N lookup per menit dari sub yang sama ditolak; anon
  tidak bisa `create_complex`.

---

## 4. Prioritas SEDANG

### S-01 — Gaji "dibayar" tidak pernah masuk buku kas
- **Status:** [TERVERIFIKASI-KODE] — **File:** `0043_guard_ops_payroll_rating_rpcs.sql:19-102` (`record_payroll_paid`).
- **Masalah:** `paid_transaction_id = gen_random_uuid()` tanpa baris `transactions`; saldo kas tidak
  berkurang; `net_pay` tidak divalidasi (bisa negatif); `cash_advances.remaining_idr` tidak dikurangi.
- **Perbaikan:** sisipkan transaksi pengeluaran dan tautkan ID-nya; validasi komponen; kurangi kasbon.
- **Tes:** pgTAP: setelah `record_payroll_paid`, ada satu transaksi pengeluaran = net pay, kasbon berkurang.

### S-02 — Waktu UTC dipakai untuk tanggal bisnis (kuitansi, tanggal transaksi, masa jabatan, maintenance)
- **Status:** [TERVERIFIKASI-KODE] (maintenance: [TERVERIFIKASI-TES])
- **File:** `0003_rpcs.sql:195` dan `:217` (`to_char(NOW())`, `tx_date CURRENT_DATE`);
  `has_committee_role` (`CURRENT_DATE`); `job_daily_maintenance` `0009:290`.
- **Masalah:** persetujuan pukul 00:00–07:00 WIB tercatat di hari sebelumnya (tanggal 1 → bulan
  sebelumnya). Nomor kuitansi `KWT-YYYYMM-<6 hex UUID>` unik global sehingga tabrakan acak
  menggagalkan persetujuan. Maintenance membandingkan timestamptz dengan timestamp lokal, batas
  jadi 07:00 WIB, dan tamu menginap (`guest_visits.is_overnight`) ikut di-checkout otomatis.
- **Perbaikan:** pakai `(NOW() AT TIME ZONE 'Asia/Jakarta')` untuk tanggal bisnis; nomor kuitansi
  dari sequence per kompleks; hormati `is_overnight`.
- **Tes:** pgTAP dengan `SET LOCAL timezone` dan fungsi waktu yang bisa di-mock (atau parameter waktu
  opsional) untuk 2026-12-31 23:30 UTC (= 1 Jan WIB).

### S-03 — Job tagihan bulanan berbeda dari penerbit per rumah dan rapuh
- **Status:** [TERVERIFIKASI-KODE] — **File:** `0009:150` (`job_generate_monthly_bills`), `0044:547-609` (`create_ad_hoc_fee`).
- **Masalah:** tidak mengecualikan rumah yang digabung (`merged_into_house_id`); tanpa `ON CONFLICT`;
  dua komponen rutin bernama sama memicu unique violation yang membatalkan job untuk **semua**
  kompleks, tanpa catatan di `job_runs`. `create_ad_hoc_fee` diam-diam tidak membuat tagihan bila
  namanya sama dengan iuran rutin, bulan mulai bisa mundur, nominal tidak divalidasi.
- **Perbaikan:** pakai `issue_house_bills_single_month` per rumah; bungkus per kompleks dengan
  `BEGIN ... EXCEPTION` dan catat ke `job_runs`; unique index `fee_components(complex_id, lower(name))`.
- **Tes:** pgTAP: satu kompleks bermasalah tidak menghentikan kompleks lain; rumah merged tidak ditagih.

### S-04 — `quota-check` gagal setiap hari
- **Status:** [TERVERIFIKASI-TES] — **File:** `supabase/functions/quota-check/index.ts:42-49`, `0015:519-555`.
- **Masalah:** memanggil `get_system_capacity_metrics` dengan service key; fungsi melempar
  `NOT_SIGNED_IN` karena tidak ada sub → `job_runs` mencatat gagal setiap hari.
- **Perbaikan:** varian khusus service role tanpa konteks kompleks (`GRANT` hanya ke `service_role`).
- **Tes:** pgTAP sebagai `service_role` mengembalikan metrik.

### S-05 — `send-push` bisa mengirim notifikasi yang sama berulang-ulang
- **Status:** [DUGAAN] (timeout), [TERVERIFIKASI-KODE] (sisanya)
- **File:** `supabase/functions/send-push/index.ts:86`, `:172-186`, `:244-353`; `0047_fcm_dedup_and_pos_alerts.sql:54`, `:125`, `:166-200`.
- **Masalah:** `claim_pending_notifications` tidak menaikkan `attempts`; FCM dikirim satu per satu;
  siaran `all_warga` besar bisa melewati batas waktu fungsi sehingga baris diklaim ulang tiap 3 menit
  selamanya (penerima awal dapat duplikat). Satu token berhasil menandai seluruh baris `sent`.
  `all_warga` juga terkirim ke satpam, HP pos, dan pendaftar menunggu, dan terpotong `max_rows=1000`.
  Penerima pengurus difilter `end_date IS NULL`, beda dengan `has_committee_role`.
- **Perbaikan:** naikkan `attempts` saat klaim; status per token; paginasi; samakan logika `end_date`;
  filter penerima berdasar peran dan `is_approved`.
- **Tes:** pgTAP untuk klaim (attempts naik, maks 3); unit test Deno untuk paginasi.

### S-06 — `archive-photos` bisa macet dan tidak pernah mengarsip selfie
- **Status:** [DUGAAN] — **File:** `supabase/functions/archive-photos/index.ts:180-200`.
- **Masalah:** baris yang gagal diunduh dilewati tanpa ditandai, `.limit()` tanpa ORDER → ±300 baris
  rusak bisa memblokir antrean tiap malam; selfie tidak diarsip walau disebut di header; folder bulan
  pakai UTC; kompleks bernama sama berbagi folder Drive; 300 unduh/unggah berurutan bisa melewati
  batas waktu tanpa baris `job_runs`.
- **Perbaikan:** kolom retry/backoff, ORDER BY `server_received_at`, batch lebih kecil, folder per
  `complex_id`, arsip selfie, catat `job_runs` di awal.

### S-07 — Entri buku kas bisa menunjuk rekening kompleks lain
- **Status:** [TERVERIFIKASI-KODE] — **File:** `0044:170-209` (`record_other_income`), `:214-251` (`create_account_transfer`), `:295-327` (`submit_reconciliation`).
- **Masalah:** `p_bank_account_id` tidak dicek kompleks dan `is_active`; FK sederhana mengizinkan ID
  kompleks lain; transfer bisa membuat saldo minus.
- **Perbaikan:** validasi atau FK komposit `(complex_id, bank_account_id)`; cek saldo cukup.
- **Tes:** pgTAP negatif untuk akun kompleks lain dan akun nonaktif.

### S-08 — Badai retry dan dead-letter palsu di antrean offline
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `komplek_repository.dart:2943-2944`, `:3245-3246`, `:4982-4983`; `offline_sync_queue.dart:355`;
  `app_session.dart:383-389`; `lib/data/services/connectivity_probe_io.dart`.
- **Masalah:** setiap enqueue langsung memanggil `flushOfflineSync` tanpa mematuhi backoff; error
  jaringan ikut dihitung ke `maxRetries = 8`; probe DNS bisa "online" dari cache OS/captive portal.
  Item valid masuk dead-letter setelah 8 kali jaringan putus-sambung.
- **Perbaikan:** error jaringan tidak menambah hitungan retry; satu penjadwal flush yang mematuhi
  `nextBackoffDelay`; probe HTTP HEAD ke backend dengan timeout.
- **Tes:** 10 kali gagal jaringan → item tetap pending.

### S-09 — `clear()` saat flush berjalan memicu RangeError; dua instance antrean saling timpa
- **Status:** [TERVERIFIKASI-KODE] — **File:** `offline_sync_queue.dart:348-368`.
- **Masalah:** setelah `await sendFn`, kode memakai `_pending.removeAt(0)`/`_pending[0]`; bila logout
  memanggil `clear()` di tengah, daftar kosong. `_persist()` di `finally` antrean lama (kunci sama
  `jk_offline_queue_v1`) bisa menimpa simpanan antrean baru.
- **Perbaikan:** lacak item berdasar ID (`indexWhere`); hentikan flush bila nomor generasi berubah;
  kunci penyimpanan per UID.
- **Tes:** `clear()` di dalam `sendFn` → flush selesai tanpa exception.

### S-10 — Hidrasi menghapus state optimistis untuk item yang masih di antrean
- **Status:** [TERVERIFIKASI-KODE] — **File:** `komplek_repository.dart:2022-2116` (`applyRemoteHydration`), `app_session.dart:732`.
- **Masalah:** `_patrolRounds`, `_payments`, `_bills`, `_transactions` diganti total. Satpam ambil 5
  foto offline; saat online, hidrasi tiba sebelum flush → ronde tampil 0 foto; satpam memotret ulang
  → duplikat atau dead-letter `DUPLICATE_PATROL_PHOTO`.
- **Perbaikan:** setelah hidrasi, terapkan ulang item antrean pending sebagai overlay (gabung
  berdasar `clientOperationId`), atau tunda hidrasi in-place selama `pendingCount > 0`.
- **Tes:** satu `patrolPhoto` pending, snapshot tanpa foto itu → ronde tetap menampilkan foto.

### S-11 — Rollback optimistis memulihkan seluruh daftar dan menimpa operasi lain
- **Status:** [TERVERIFIKASI-KODE] — **File:** `komplek_repository.dart:3443-3466` (`verifyPayment`), pola sama di tempat lain.
- **Masalah:** verifikasi P1 lalu P2 dalam satu detik; RPC P1 gagal → rollback ikut membatalkan efek
  lokal P2 yang sukses di server sampai hidrasi berikutnya.
- **Perbaikan:** rollback per entitas (tagihan dan akun yang disentuh pembayaran itu saja).
- **Tes:** dua verifikasi bersamaan, yang pertama gagal → tagihan P2 tetap lunas.

### S-12 — `activeGuardId` diisi satpam bertugas di semua HP (warga dan pengurus juga)
- **Status:** [TERVERIFIKASI-KODE] (klien; server memblokir penulisan)
- **File:** `supabase_snapshot_hydrator.dart:546-556`, `:906-910`; `komplek_repository.dart:7007`
  (`currentGuard`); `lib/ui/routing/app_router.dart:424`.
- **Masalah:** warga bisa membuka `/satpam/*` lewat `hasActiveGuard`; di HP pribadi satpam X,
  "satpam saat ini" menjadi Y.
- **Perbaikan:** isi dari attendance terbuka hanya bila `profile.isPosDevice` atau guard attendance
  = `profile.guardId`.
- **Tes:** hidrasi sebagai warga dengan attendance terbuka satpam Y → `currentGuard == null`, rute
  `/satpam/patroli` ditolak.

### S-13 — Unggah storage menganggap sebagian kegagalan jaringan sebagai sukses
- **Status:** [TERVERIFIKASI-KODE] (frekuensi [DUGAAN]) — **File:** `lib/data/services/supabase_storage_service.dart:98-104`.
- **Masalah:** `raw.contains('409') || 'duplicate' || 'already exists'` dicek pada seluruh teks error;
  `ClientException` memuat URI yang berisi UUID (bisa mengandung "409") → URL disimpan untuk objek
  yang tidak ada.
- **Perbaikan:** cek `StorageException.statusCode == '409'` saja.
- **Tes:** `ClientException` dengan `.../409a...` → `NETWORK_OFFLINE`.

### S-14 — Deteksi manipulasi jam tidak berfungsi
- **Status:** [TERVERIFIKASI-KODE]
- **File:** `lib/core/utils/clock_integrity.dart`; `komplek_repository.dart:6092`, `:7746`;
  `lib/ui/features/satpam/satpam_views.dart:1016`.
- **Masalah:** `clockDriftSuspected` tidak pernah dikirim; `deviceUptimeMs` diisi
  `DateTime.now().millisecondsSinceEpoch` (pembayaran mengirim 0); hanya mendeteksi perubahan setelah
  aplikasi start; Stopwatch tidak berjalan saat perangkat tidur (akan positif palsu bila disambungkan).
- **Perbaikan:** kirim flag + elapsed-realtime platform + offset waktu server dari respons; server
  menandai foto.
- **Tes:** monitor dengan jam dinding yang lompat +1 jam → flag terset dan ikut di payload antrean.

### S-15 — "Tanda tangan perseptual" duplikat bukti tidak perseptual
- **Status:** [TERVERIFIKASI-KODE] — **File:** `lib/core/utils/image_hasher.dart:160-183`.
- **Masalah:** merata-ratakan byte JPEG terkompresi; encode ulang, screenshot, atau crop menghasilkan
  tanda tangan berbeda total; klaim anti-fraud tidak efektif.
- **Perbaikan:** dHash sungguhan (decode, skala 9×8 abu-abu) di isolate (`package:image`) atau di server.
- **Tes:** gambar sama di-encode kualitas 90 vs 70 → jarak Hamming ≤ 5.

### S-16 — Pemetaan error "NETWORK" terlalu luas
- **Status:** [TERVERIFIKASI-KODE] — **File:** `supabase_rpc_gateway.dart:164-173`; `app_session.dart:275`.
- **Masalah:** teks error apa pun yang mengandung `NETWORK` (termasuk pesan bisnis) jadi
  `NETWORK_OFFLINE` (transient) → monitor dibuat offline, antrean retry tanpa akhir.
- **Perbaikan:** cek tipe exception (`SocketException`, `TimeoutException`, `ClientException`) dulu.
- **Tes:** `PostgrestException(message: 'NETWORK_CONFIG_INVALID')` bukan `NETWORK_OFFLINE`.

### S-17 — Gaji: bruto negatif hilang dan batas potongan tidak diprorata
- **Status:** [TERVERIFIKASI-KODE] — **File:** `finance_and_payroll_engine.dart:225-229`, `:343-367`.
- **Masalah:** batas potongan 20% dihitung dari gaji pokok penuh; satpam yang hadir 2 dari 26 shift
  bisa kena potongan melebihi gajinya; `max(0, …)` membuang sisa negatif termasuk
  `carryOverAdjustmentIdr` negatif.
- **Perbaikan:** batas = `min(20% × pokok, pokokProrata)`; kembalikan `carryOverDeficitIdr`.
- **Tes:** pokok prorata 300rb, potongan 600rb → net 0, carry-over 300rb.

### S-18 — Nomor kuitansi bertabrakan
- **Status:** [TERVERIFIKASI-KODE] — **File:** `billing_engine.dart:409-416`.
- **Masalah:** ID `pay_<micros>`/`pay_batch_<micros>` → `substring(0,4)` selalu "PAY_"; dua persetujuan
  rumah yang sama di bulan yang sama mendapat `KWT-YYYYMM-A07-PAY_` yang sama; label rumah berspasi
  atau "/" dipakai mentah.
- **Perbaikan:** pakai 6 karakter terakhir ID atau nomor dari server; sanitasi label.
- **Tes:** dua pembayaran rumah dan bulan sama → nomor berbeda.

### S-19 — Pembayaran kurang disetujui sebagai "Lunas" (klien)
- **Status:** [TERVERIFIKASI-KODE] — **File:** `billing_engine.dart:276-289`, `komplek_repository.dart:3385-3440`.
- **Masalah:** `isUnderpaid` hanya true bila tidak ada satu bulan pun lunas; bayar 2,5 dari 3 bulan →
  `isUnderpaid=false`, `shortfall=0`; repo tidak membaca `isUnderpaid` dan selalu set disetujui.
- **Perbaikan:** `isUnderpaid` = tidak semua bulan terpilih lunas; set `PaymentStatus.underpaid` dan
  tampilkan kekurangannya. Selaraskan dengan K-04 (server).
- **Tes:** 3 tagihan @100rb, diterima 250rb → `isUnderpaid` true, kekurangan 50rb.

### S-20 — OCR membaca transfer gagal sebagai berhasil
- **Status:** [TERVERIFIKASI-KODE] — **File:** `rupiah_formatter.dart:150-171`.
- **Masalah:** "berhasil" dicek lebih dulu sehingga "Transaksi tidak berhasil" terbaca berhasil.
- **Perbaikan:** cek frasa gagal/negasi ("tidak berhasil", "gagal", "dibatalkan") lebih dulu.
- **Tes:** `parse('Transaksi tidak berhasil')` → `failed`.

### S-21 — `ReceiptLikenessChecker` tidak pernah menilai tanggal dan terlalu longgar mencocokkan nominal
- **Status:** [TERVERIFIKASI-KODE] — **File:** `lib/domain/engines/receipt_likeness_checker.dart:159-182`.
- **Masalah:** `parseReceiptDate(raw)` memakai regex berjangkar `^…$` pada seluruh teks OCR sehingga
  +10 poin tanggal tidak pernah didapat; `digitsNormalized.contains(expectedStr)` adalah substring
  (50007 cocok dengan 1500070 atau nomor rekening).
- **Perbaikan:** pakai `BankOcrNormalizer.parse(raw).dateText`; bandingkan dengan nominal hasil parse
  atau regex berbatas digit.
- **Tes:** teks "12 Des 2026" dapat poin tanggal; 50.000 tidak cocok dengan "Rp 150.000".

### S-22 — Jadwal "adil" dengan satu satpam aktif memberi 24 jam sehari
- **Status:** [TERVERIFIKASI-KODE] — **File:** `schedule_and_patrol_engine.dart:170-336` (baris 271).
- **Masalah:** `validateAssignmentLimits` (maks 16 jam, istirahat 8 jam) tidak pernah dipanggil
  generator.
- **Perbaikan:** cek batas tiap pilihan; biarkan slot kosong atau gagal `INSUFFICIENT_GUARDS` bila
  n × 16 jam < 24 jam.
- **Tes:** 1 satpam, 3 shift → gagal atau ada slot kosong, tidak pernah rantai 24 jam.

### S-23 — Satpam bisa mengambil tawaran shift yang sudah lewat atau bentrok
- **Status:** [TERVERIFIKASI-KODE] — **File:** `schedule_and_patrol_engine.dart:458-477`, `satpam_secondary_views.dart:1039-1041`, `komplek_repository.dart:5265-5290` (server `claim_shift_offer_v2` di `0043:312-373`).
- **Masalah:** klaim mengabaikan `nowWib` terhadap jam shift, tidak cek batas jam kerja pengklaim,
  tidak mengecualikan satpam asal; UI menampilkan semua tawaran tanpa filter tanggal.
- **Perbaikan:** tolak bila `now >= shift.endWib` (`OFFER_EXPIRED`), jalankan cek batas, filter daftar;
  lakukan hal sama di server.
- **Tes:** klaim tawaran yang shift-nya berakhir kemarin → `OFFER_EXPIRED`.

### S-24 — Slip gaji memakai rating bulan yang salah
- **Status:** [TERVERIFIKASI-KODE] — **File:** `komplek_repository.dart:7583-7596`, `finance_and_payroll_engine.dart:242-268`; default di `supabase_snapshot_hydrator.dart`.
- **Masalah:** bila bulan itu tanpa rating, memakai rating bulan lain; `coordinatorStars` tidak dicek
  rentangnya (0 → pengali 0,5×); default lokal 4.0 vs hydrator 4.5.
- **Perbaikan:** fallback netral 1,0×; bintang 0/null = pakai rata-rata warga saja; satu konstanta default.
- **Tes:** tanpa rating bulan itu → pengali 1,0.

### S-25 — Pengeluaran yang menunggu persetujuan kedua sudah mengurangi saldo
- **Status:** [TERVERIFIKASI-KODE] — **File:** `finance_and_payroll_engine.dart:74-110`, `:156-196`; `cashflow_analytics_engine.dart:92-101`; `komplek_repository.dart:4314-4362`.
- **Masalah:** didebit dan dihitung di total sebelum disetujui; tidak ada cek nominal, akun aktif,
  atau saldo cukup; dropdown menampilkan akun nonaktif.
- **Perbaikan:** status pending yang belum diposting; validasi `amount > 0`, akun aktif, saldo cukup
  (atau peringatan).
- **Tes:** pengeluaran di atas ambang → saldo tidak berubah sampai persetujuan kedua.

### S-26 — Loop tak berujung di jendela patroli bila interval ≤ 0
- **Status:** [TERVERIFIKASI-KODE] — **File:** `schedule_and_patrol_engine.dart:557-597` (baris 567), `lib/core/config/complex_config.dart:141`.
- **Masalah:** `patrolIntervalHours` ≤ 0 dari JSON konfigurasi → kursor tidak maju, aplikasi hang. UI
  hanya menjaga di satu tempat (`admin_governance_setup_views.dart:1021`).
- **Perbaikan:** clamp 1–24 di engine dan `fromJson`; tambahkan CHECK di server bila disimpan di DB.
- **Tes:** interval 0 → satu jendela atau kegagalan, tidak hang (pakai timeout tes).

### S-27 — Jadwal satpam menyembunyikan shift malam yang sedang berjalan setelah tengah malam
- **Status:** [TERVERIFIKASI-KODE] — **File:** `satpam_secondary_views.dart:1028-1037`.
- **Masalah:** filter `!shiftDateWib.isBefore(today)`; pukul 01:00 shift malam bertanggal kemarin hilang.
- **Perbaikan:** filter `a.endWib.isAfter(now)`.
- **Tes:** pada 2026-12-15 02:00, shift 14 Des 22–06 masih tampil.

### S-28 — Regex nomor referensi OCR bisa menangkap kata biasa
- **Status:** [DUGAAN] — **File:** `rupiah_formatter.dart:208-211`, `billing_engine.dart:303-315`.
- **Masalah:** case-insensitive `[A-Z0-9-]{5,28}` setelah "Referensi"/"ref", bisa lintas baris:
  "Referensi: -\nTransfer Berhasil" menangkap "Transfer" → rumah berbeda kena "Nomor referensi pernah dipakai".
- **Perbaikan:** wajib minimal 5 digit dalam token; berhenti di newline.
- **Tes:** teks tersebut → `referenceNumber == null`.

### S-29 — `HoldEmergencyButton` tanpa jalur aksesibilitas dan bisa terpicu ulang
- **Status:** [DUGAAN] — **File:** `lib/ui/core/widgets/hold_emergency_button.dart:62-83`, `:113-118`.
- **Masalah:** `Listener` mentah tanpa `Semantics(button, onLongPress)` → pengguna TalkBack mungkin
  tidak bisa memicu; jari kedua bisa memulai tahan baru setelah terpicu; tahan yang berjalan saat
  aplikasi ke background tetap terpicu.
- **Perbaikan:** bungkus `Semantics` dengan `onLongPress`; abaikan pointer baru sampai semua lepas;
  batalkan pada `AppLifecycleState.paused`.
- **Tes:** `tester.semantics.longPress` memanggil `onTriggered` sekali.

### S-30 — Kode unik rumah dibatasi di bawah 999 dan kode kosong diisi 1
- **Status:** [TERVERIFIKASI-KODE] — **File:** `komplek_repository_onboarding.dart:1441-1445`, `supabase_snapshot_hydrator.dart:162`.
- **Masalah:** kode unik dibatasi `< 999` dan kode null diisi 1, sehingga kompleks >999 rumah atau
  baris tanpa kode mendapat kode kembar; memperparah T-16 dan T-17.
- **Perbaikan:** validasi kode unik di server (unique per kompleks), tampilkan peringatan bila
  kompleks mendekati batas, jangan default ke 1 (anggap "tanpa kode").
- **Tes:** hydrator dengan kode null → tidak menghasilkan kode 1.

---

## 5. Prioritas RENDAH

| ID | Judul | File | Status | Perbaikan singkat dan tes |
|---|---|---|---|---|
| R-01 | Race kode rumah saat persetujuan pendaftaran | `approve_registration`, `set_my_house` (0021/0028) | [DUGAAN] | Kunci `FOR UPDATE` / advisory lock per kompleks; normalisasi alamat ("A-01" = "A-1"). Tes: dua persetujuan bersamaan tidak bentrok. |
| R-02 | PIN biometrik tidak terikat sesi | `lib/data/services/biometric_unlock_service.dart:76-102` | [TERVERIFIKASI-KODE] | Hapus semua kunci `guard_pin_bio_*` di `signOutCloud`; pakai kunci Keystore `setInvalidatedByBiometricEnrollment`. Tes: logout → kunci hilang. |
| R-03 | Lockout PIN lokal hanya di memori, hash SHA-256 tanpa salt | `lib/data/services/pin_auth_service.dart:39-120` | [TERVERIFIKASI-KODE] | Simpan percobaan dan waktu kunci; salt per perangkat. Tes: restart tidak mereset hitungan. |
| R-04 | Simpan cache snapshot bisa "menghidupkan" cache setelah logout | `app_session.dart:686-692`, `:1421` | [DUGAAN] | Cek `_sessionEpoch` sebelum `setString`. Tes: logout saat save tertunda → cache tetap kosong. |
| R-05 | Restore antrean tidak di-await, urutan FIFO rusak | `lib/main.dart:94`, `offline_sync_queue.dart:200-224` | [TERVERIFIKASI-KODE] | Await `restore()` sebelum `runApp` atau urutkan berdasar `capturedAt`. |
| R-06 | `sanitizeText` bisa memotong emoji | `lib/core/utils/input_validators.dart:69-71` | [TERVERIFIKASI-KODE] | Pakai `characters.take(maxLength)`. Tes: string emoji panjang tetap valid UTF-16. |
| R-07 | `SensitiveRedactor` tidak menyamarkan PIN dan nomor rekening; pelapor error tanpa batas | `sensitive_redactor.dart:22-27`, `client_error_reporter.dart:27-38` | [TERVERIFIKASI-KODE] | Tambah pola `p_pin`/`pin`/`new_pin` dan 10–20 digit; batas global per menit. |
| R-08 | Revisi sah dari rumah yang sama ditandai duplikat | `billing_engine.dart:306-335` | [TERVERIFIKASI-KODE] | Label "revisi" untuk kecocokan rumah sama yang ditolak. |
| R-09 | `formatCompact(999500)` menghasilkan "1000 rb" | `rupiah_formatter.dart:69-72` | [TERVERIFIKASI-KODE] | Bila hasil bulat ≥ 1000 pakai cabang "jt". Tes: → "1 jt". |
| R-10 | Formatter telepon mengubah "+62 0812…" jadi "00812…" | `lib/ui/core/formatters/phone_input_formatter.dart:44-48` | [TERVERIFIKASI-KODE] | Tangani awalan "620" seperti `normalizeIndonesianPhone`. |
| R-11 | Analitik harian dan bulanan menghitung kehadiran berbeda | `guard_analytics_engine.dart:41-48` vs `:132-135` | [TERVERIFIKASI-KODE] | Satu definisi hadir (telat = hadir, pengganti = hadir untuk pengganti). |
| R-12 | Kirim bukti ganda lewat dialog bertumpuk | `bills_and_payment_views.dart:1092-1180` | [DUGAAN] | Set flag `_isSubmitting` sebelum `await` pertama. Tes: dua tap cepat → satu kiriman. |
| R-13 | Perhitungan THR (belum dipakai) | `finance_and_payroll_engine.dart:407-422` | [TERVERIFIKASI-KODE] | `monthsWorked` memperhitungkan hari; pembulatan cicilan tidak menagih lebih. |
| R-14 | Guard rute pengurus hanya cek "punya peran pengurus apa pun" | `lib/ui/routing/app_router.dart:418-428` | [DUGAAN] | Batasi layar gaji/kasbon ke ketua/bendahara; pastikan RLS server juga. |
| R-15 | Maintenance harian memakai batas 07:00 WIB | lihat S-02 | — | Dikerjakan bersama S-02. |
| R-16 | Tes pgTAP berbasis teks fungsi | `supabase/tests/12_*.sql` | [TERVERIFIKASI-TES] | Dikerjakan bersama CI-01; audit tes lain yang memakai `pg_get_functiondef ... LIKE`. |

---

## 6. Yang sudah diperiksa dan aman (jangan diubah tanpa alasan)

- RLS aktif di 68 tabel `public`; tidak ada view yang melewati RLS.
- Semua fungsi `SECURITY DEFINER` sudah punya `SET search_path`.
- Hanya `lookup_complex_server` dan fungsi helper RLS yang bisa dipanggil `anon`.
- Persetujuan ganda satu pembayaran aman (`FOR UPDATE` + cek ulang status).
- `guard_check_in` memvalidasi PIN sebelum `ALREADY_CHECKED_IN`.
- `supabase/seed.sql` terpasang tanpa error.
- Tidak ditemukan rahasia (API key, service key, private key) yang ter-commit. Konfigurasi Firebase
  dan Supabase memakai `--dart-define`; `.env.example` kosong; placeholder `sb_publishable_…` di tes
  jelas palsu.
- UI umumnya sudah konsisten memakai cek `mounted` setelah `await`.

## 7. Urutan pengerjaan yang disarankan

1. CI-01 → CI-02 (CI hijau, deploy aman).
2. K-03, K-04, CI-01 bagian batas revisi (alur pembayaran utuh), lalu K-02 (pengeluaran).
3. K-01, K-08, T-03, T-12, T-13 (celah akses data).
4. K-05, K-07, T-07, T-08 (sinkron offline dan saldo).
5. K-06 (darurat), lalu sisa Tinggi, Sedang, Rendah.

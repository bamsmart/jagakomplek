# Tasklist Perbaikan Jaga Komplek — Desember 2026

Tanggal evaluasi: 14 Desember 2026
Basis kode: `main` @ `feeecdc` (migrasi `0001`–`0040`, termasuk T01, T08, T10–T14, T21, dan perbaikan RPC 0034–0040)

Dokumen ini adalah **daftar tugas teknis tunggal** (menggantikan `tasklist.txt`, `tasklist-prioritas.txt`, dan `audit-edge-case-performa.md` yang sudah diarsipkan/dihapus) agar setiap agen/developer mendapat gambaran nyata kondisi kode saat ini.
Untuk provisioning akun, Firebase/Supabase console, dan rilis Play Store, lihat [`docs/tasklist-golive-supabase-firebase.md`](tasklist-golive-supabase-firebase.md).
Untuk status detail sinkronisasi setiap aksi ke server, lihat [`docs/status-sinkron-server.md`](status-sinkron-server.md).

Tanda status: `[ ]` belum, `[~]` sebagian, `[x]` selesai.

---

## 0. Aturan kerja untuk agen (WAJIB dibaca dulu)

1. Ikuti `AGENTS.md` dan `GEMINI.md` di root repo (skill `flutter-apps`, arsitektur UI → Domain → Data).
2. **Satu task = satu branch = satu PR.** Nama branch: `fix/T01-foto-satpam`, `feat/T11-analitik-jadwal`, dst. Jangan gabung banyak task dalam satu PR.
3. Sebelum PR, wajib lulus:
   - `dart format --output=none --set-exit-if-changed .`
   - `flutter analyze` (0 issue)
   - `flutter test`
   - Bila ada migrasi SQL: tambahkan tes pgTAP di `supabase/tests/` (lihat contoh `04_double_payment_submission_test.sql`). CI menjalankan semua migrasi 0001+ di PostgreSQL 16.
4. **Migrasi baru** pakai nomor berikutnya: `0041_...sql`, `0042_...sql`, dst. Jangan ubah migrasi lama. Akhiri tiap migrasi dengan `INSERT INTO schema_migrations (version, description) VALUES (...)` seperti migrasi lain. Fungsi RPC: `SECURITY DEFINER`, `SET search_path = public`, cek `current_user_complex_id()` dan peran (`has_committee_role(...)` / `app.is_guard_session(...)`), lalu `REVOKE ALL ... FROM PUBLIC, anon` dan `GRANT EXECUTE ... TO authenticated`.
5. Foto bukti selalu: upload ke bucket privat lewat `SupabaseStorageService.uploadJpeg(...)` (`lib/data/services/supabase_storage_service.dart`), simpan **path**-nya (bukan bytes) di kolom `*_url`, tampilkan lewat `downloadBytes(...)`/`getSignedUrl(...)`. Path selalu diawali `{complex_id}/` karena RLS storage memeriksa segmen pertama.
6. Teks UI baru masuk ke file `.arb` di `lib/l10n/` (id, en, jv, su, bew) lalu `flutter gen-l10n`. Jangan hardcode teks di widget baru.
7. Gaya teks: pakai `AppTypography.*` / `Theme.of(context).textTheme`, jangan `fontFamily: '...'` literal (lihat T17).
8. Mode demo (`repository.isDemoMode`) harus tetap jalan tanpa server. Tulis jalur cloud dan jalur demo.
9. Jangan menulis rahasia (kunci API, token) ke repo.
10. Bahasa pesan commit & PR: Indonesia, singkat, jelaskan dampak ke pengguna.

---

## 1. Ringkasan temuan

| # | Temuan | Dampak | Prioritas |
|---|--------|--------|-----------|
| A | Foto satpam tidak tampil di beranda warga: selfie masuk shift sudah terupload ke server, tapi HP warga tidak pernah mengunduhnya; foto profil satpam hanya disimpan di memori HP pengurus. | Warga tidak tahu wajah satpam bertugas | P0 |
| B | Bukti/evidence laporan **tidak tersimpan di server**: foto *before* keluhan warga, penugasan keluhan ke satpam, penyelesaian + foto *after*, laporan aktivitas tambahan satpam (before/after). Semuanya hanya di memori HP lalu hilang saat data dimuat ulang. | Status & foto laporan tidak pernah sampai ke warga/pengurus lain | P0 |
| C | Lebih dari 30 aksi lain juga hanya lokal (izin/tukar shift, kasbon, gaji dibayar, rating, dsb.). | Data hilang saat buka ulang aplikasi | P0/P1 |
| D | Batas jumlah baris saat memuat data (attendance 120, patrol_rounds 120, patrol_photos 360, payments 100, transactions 100, complaints 30) memotong data satu bulan. | Rekap kehadiran, ronde terlewat, dan **slip gaji bisa salah hitung** | P0 |
| E | Bukti bayar yang bukan struk (selfie, foto rumah, gambar acak) tetap bisa dikirim; cek OCR hanya peringatan, dan di web/PWA OCR tidak jalan sama sekali. | Bendahara menerima bukti sampah | P1 |
| F | Belum ada halaman analitik jadwal satpam (siang/malam, plan vs realita, bolos, telat, tidak foto gang, export Excel). | Pengurus tidak bisa menilai keadilan jadwal & kinerja | P1 |
| G | Font belum seragam: 119 pemakaian `FontWeight.w800/w900` padahal font yang dibundel hanya sampai 700 (Instrument Sans, IBM Plex Sans, Barlow) → tebal palsu; `fontFamily: 'monospace'` hardcode; splash web pakai `system-ui`; 463 `fontSize` literal. | Tampilan tidak konsisten antar layar/HP | P2 |
| H | Setup membingungkan: ada 2 alur paralel (halaman *Persiapan komplek* 3 langkah + kartu *Kesiapan komplek* 13 item), impor rumah berupa tempel teks CSV, desain P30/P31 (wizard 11 langkah + ringkasan) belum dibuat. | Pengurus baru bingung harus mulai dari mana | P2 |
| I | Branch `bugfix/satpam-page` memperbaiki sebagian A, tapi ada regresi dan 2 masalah yang ditandai sendiri "unresolved" oleh Bams. | Jangan di-merge apa adanya | P0 |

---

## 2. P0 — Foto satpam & evidence yang belum tersimpan di server

### [x] T01 — Foto satpam tampil di beranda warga (selfie masuk shift + foto profil)

> **Status:** Selesai (`0034`/`0038`, `GuardPortrait` pakai `didChangeDependencies` & cache, `set_guard_photo` + `avatars` bucket).

**Masalah.** Kartu "Satpam bertugas sekarang" di beranda warga selalu menampilkan inisial.

**Bukti di `main`.**
- Selfie diupload ke bucket `selfies` saat masuk shift: `lib/ui/features/auth/login_and_pin_views.dart` ±baris 1025 (`uploadJpeg(bucket: StorageBuckets.selfies, ...)`), path disimpan ke `attendance.selfie_url` lewat RPC `guard_check_in`.
- Tapi hydrator hanya mengubahnya jadi boolean: `lib/data/services/supabase_snapshot_hydrator.dart` ±baris 563 `selfieCaptured: (row['selfie_url'] ...).isNotEmpty` — path & bytes dibuang.
- `ScheduleAndPatrolEngine.resolveCurrentGuardCard` (`lib/domain/engines/schedule_and_patrol_engine.dart` ±baris 520–600) hanya memakai `activeAttendance.selfieBytes ?? activeGuard.photoBytes`. Keduanya selalu `null` di HP warga.
- Foto profil satpam: `KomplekRepository.setGuardPhoto` (`lib/data/repositories/komplek_repository.dart` ±baris 4689) hanya mengubah list di memori. Tabel `guards` tidak punya kolom foto; tidak ada RPC/upload ke bucket `avatars`. Snackbar "Foto ... tampil di beranda warga saat bertugas" menyesatkan.

**Status branch `bugfix/satpam-page`.** Sudah menambah `ShiftAttendance.selfieUrl`, `GuardCurrentDisplayState.guardPhotoUrl`, dan `GuardPortrait` yang mengunduh dari storage. Ini arah yang benar, tapi lihat T21 untuk masalah yang harus diperbaiki dulu. **Ambil (cherry-pick/salin) bagian yang benar dari branch itu ke task ini**, jangan merge branch-nya utuh.

**Langkah.**
1. Model: tambah `String? selfieUrl` di `ShiftAttendance` (+ `copyWith` yang mempertahankan nilai lama) dan `String? photoUrl` di `GuardProfile` (+ `withPhoto`/`copyWith`).
2. Hydrator: isi `selfieUrl` dari `attendance.selfie_url`; isi `GuardProfile.photoUrl` dari kolom baru (langkah 4).
3. Engine: `resolveCurrentGuardCard` mengembalikan `guardPhotoBytes` **atau** `guardPhotoUrl` (prioritas: selfie bytes lokal → selfie url → foto profil bytes → foto profil url). Lakukan juga untuk state `previousGuardHolding`.
4. Migrasi `0034_guard_photo_and_evidence.sql` (boleh digabung dengan T02–T04 bila satu PR terlalu besar dipecah):
   - `ALTER TABLE guards ADD COLUMN IF NOT EXISTS photo_url TEXT;`
   - RPC `set_guard_photo(p_guard_id UUID, p_photo_url TEXT)` — boleh oleh pengurus `ketua`/`koordinator_keamanan` atau oleh satpam itu sendiri (sesi satpam). `NULL` = hapus. Tulis `audit_logs`.
5. Repository: `setGuardPhoto` → upload ke bucket `avatars` (`objectName: 'guard_<id>_<timestamp>.jpg'`), lalu panggil RPC; rollback state lokal bila gagal (pola sama seperti `submitComplaint`). Di mode demo tetap lokal.
6. Widget `GuardPortrait` (`lib/ui/core/widgets/guard_portrait.dart`): terima `photoUrl`, unduh bytes lewat `storageService.downloadBytes(bucket, path)` dengan **cache per path** (simpan di `SupabaseStorageService` atau `Map` statis) supaya tidak unduh ulang tiap rebuild. Ambil `AppSessionScope` di `didChangeDependencies`, **bukan** `initState` (lihat T21).
7. Path selfie disimpan tanpa nama bucket (`{complex}/{yyyy}/{mm}/{op}.jpg`), jadi bucket harus ditentukan oleh sumbernya (selfie → `selfies`, profil → `avatars`), jangan ditebak dari prefiks string.
8. Snackbar di `admin_guards_patrol_views.dart` ±baris 47 hanya muncul "tampil di beranda warga" setelah RPC sukses.

**Kriteria selesai.**
- Satpam A masuk shift di HP pos → dalam ≤ 5 detik (realtime `attendance`) HP warga lain menampilkan selfie A dengan caption "Foto masuk shift HH.MM".
- Pengurus mengganti foto profil satpam → setelah aplikasi warga dibuka ulang, foto profil tampil saat satpam itu bertugas tanpa selfie.
- Tes unit engine: 4 kombinasi (selfie bytes / selfie url / profil url / kosong). Tes widget `GuardPortrait` dengan storage palsu.
- Tes pgTAP: warga tidak bisa memanggil `set_guard_photo`; koordinator bisa.

---

### [~] T02 — Keluhan warga: foto *before* diupload, status & penugasan dimuat dari server

> **Status:** Sebagian besar selesai (`beforePhotoUrl` diupload ke `complaints`, `beforePhotoPath`/`afterPhotoPath` & `StorageImage` sudah ada, `assigned_to` sudah dipetakan di hydrator). **Tersisa:** `complaint_history` belum di-fetch di `SupabaseDataGateway` dan belum di-hydrate di `SupabaseSnapshotHydrator` (dilanjutkan di **T27**).

**Masalah.** Foto "before" keluhan tidak pernah sampai server, dan HP lain tidak tahu keluhan sudah ditugaskan ke siapa.

**Bukti.**
- `KomplekRepository.submitComplaint` (±baris 4822) menyimpan `beforePhotoBytes` di memori; callback cloud di `lib/ui/routing/app_session.dart` ±baris 933 memanggil `rpc.submitComplaint(...)` **tanpa** `beforePhotoUrl`, padahal `SupabaseRpcGateway.submitComplaint` sudah punya parameter `beforePhotoUrl`.
- Hydrator keluhan (±baris 596–617) tidak memetakan `assigned_to`, `complaint_history`, maupun path foto; hanya `hasBeforePhoto`/`hasAfterPhoto`.
- Hanya 30 keluhan terakhir yang dimuat (`supabase_data_gateway.dart` ±baris 201).

**Langkah.**
1. Model `Complaint`: tambah `beforePhotoPath`, `afterPhotoPath` (String?).
2. Di callback cloud submit: upload `beforePhotoBytes` ke bucket `complaints` (path `{complex}/{user}/...`), lalu kirim `beforePhotoUrl`. Bila upload gagal, keluhan tetap terkirim tanpa foto tapi beri tahu pengguna.
3. Hydrator: petakan `before_photo_url`/`after_photo_url` ke path, `assigned_to` → `assignedGuardId` + nama (cari `guards.user_id`), dan muat `complaint_history` (tambah select di `SupabaseDataGateway.fetchSnapshot`, filter 90 hari terakhir).
4. Tampilan foto (`warga_secondary_views.dart` ±baris 545, `admin_governance_setup_views.dart` ±baris 319): bila bytes null tapi path ada, unduh lewat storage (buat widget kecil `StorageImage(bucket, path)` yang bisa dipakai ulang, mirip `payment_proof_viewer.dart`).

**Kriteria selesai.** Warga kirim keluhan dengan foto dari HP 1 → pengurus di HP 2 melihat foto before. Tes unit hydrator untuk pemetaan baru.

---

### [~] T03 — Penugasan keluhan ke satpam & penyelesaian dengan foto *after* tersimpan di server

> **Status:** Sebagian selesai (`assign_complaint` & `resolve_complaint` sudah ada di `0034`/`0038` dan tersambung dari `KomplekRepository`). **Tersisa:**
> 1. `reopenComplaint` sudah punya RPC `reopen_complaint` (`0034`/`0038`) & method di `SupabaseRpcGateway`, tetapi **belum disambungkan** di `KomplekRepository`/`AppSession` (lihat **T27**).
> 2. Antrean offline `SyncOperationType.complaintResolve` belum ada di `OfflineSyncQueue` (lihat **T35**).

**Masalah (dicatat juga di commit branch `bugfix/satpam-page`: "satpam resolve laporan, sudah tambahkan photo tapi status dan photo belum terupdate").**

**Bukti.**
- `assignComplaintToGuard` (±baris 4917) dan `completeComplaintTask` (±baris 4970) di `komplek_repository.dart` hanya mengubah list lokal. Tidak ada RPC di server untuk keduanya (cek `supabase/migrations/*`: hanya ada `submit_complaint`).
- Dialog satpam `lib/ui/features/satpam/satpam_secondary_views.dart` ±baris 612 menampilkan snackbar "Tugas selesai & foto after dikirim ke warga." padahal tidak ada yang dikirim.

**Langkah.**
1. Migrasi (0034/0035): 
   - `assign_complaint(p_complaint_id UUID, p_guard_id UUID, p_note TEXT)` — hanya pengurus (`ketua`, `koordinator_keamanan`); set `status='in_progress'`, `assigned_to = guards.user_id`, insert `complaint_history`, insert `notification_outbox` ke satpam.
   - `resolve_complaint(p_complaint_id UUID, p_after_photo_url TEXT, p_note TEXT)` — oleh satpam yang ditugaskan (sesi satpam) atau pengurus; **wajib** `p_after_photo_url` tidak kosong; set `status='resolved'`, `after_photo_url`, history, notifikasi ke pelapor.
   - `reopen_complaint(p_complaint_id UUID, p_reason TEXT)` — oleh pelapor/pengurus.
   - Pastikan bucket `complaints` boleh diinsert oleh sesi satpam (cek policy `rls_storage_complex_insert` di 0008: saat ini syaratnya `current_app_user_id() IS NOT NULL`; pastikan sesi HP pos punya user id, kalau tidak tambahkan `app.is_guard_session(...)`).
2. Gateway: tambah 3 method di `SupabaseRpcGateway`.
3. Repository: pola optimistik + rollback seperti `submitComplaint`; upload foto after ke bucket `complaints` sebelum RPC. Saat offline: masukkan ke `OfflineSyncQueue` dengan tipe baru `complaintResolve` (blob foto di `photoBlobStore`), flush di `SupabaseDataGateway.flushOfflineItem`.
4. Snackbar baru: "Tugas selesai. Foto sedang dikirim…" lalu "Terkirim" setelah sukses; error bila gagal.
5. Pengurus (`admin_governance_setup_views.dart` ±baris 116 dan 193) memakai jalur yang sama.

**Kriteria selesai.** Pengurus tugaskan keluhan → muncul di daftar tugas satpam di HP pos (setelah refresh/realtime). Satpam selesaikan dengan foto → warga pelapor melihat status "Selesai" + foto after di HP-nya. Tes pgTAP: satpam lain tidak bisa resolve; tanpa foto ditolak.

---

### [~] T04 — Lapor aktivitas tambahan satpam (foto before/after) tersimpan di server

> **Status:** Sebagian selesai (`submit_extra_activity_idempotent` sudah ada di `0034`/`0038`/`0040` dan tersambung saat submit). **Tersisa:**
> 1. `decideExtraActivity` sudah punya RPC `decide_extra_activity`, tetapi **belum disambungkan** di `KomplekRepository`/`AppSession` (lihat **T27**).
> 2. `extra_activities` dan `point_ledger` **belum di-fetch** di `SupabaseDataGateway` dan masih diisi `const []` di `SupabaseSnapshotHydrator` (data hilang saat refresh — lihat **T27**).
> 3. Antrean offline `SyncOperationType.extraActivity` dengan foto belum diimplementasikan (lihat **T35**).

**Bukti.** `submitExtraActivity` (`komplek_repository.dart` ±baris 6346) hanya lokal, termasuk poin `+5`. Tabel `extra_activities` (kolom `before_photo_url`, `after_photo_url` NOT NULL) dan `point_ledger` sudah ada tapi tidak pernah diisi dan tidak dimuat hydrator. `decideExtraActivity` juga lokal.

**Langkah.**
1. RPC `submit_extra_activity_idempotent(p_client_operation_id, p_guard_id, p_activity_type, p_notes, p_before_photo_url, p_after_photo_url, p_client_captured_at)` — sesi satpam; validasi batas per hari (`configurations.max_extra_activities_per_day`); insert `extra_activities` + `point_ledger` di server (jangan percaya poin dari klien).
2. RPC `decide_extra_activity(p_id, p_approve BOOLEAN, p_note)` — koordinator; bila ditolak, hapus/negasikan poin.
3. Upload kedua foto ke bucket `patrol-photos` (subfolder `activity/`) sebelum RPC; dukung antrean offline (tipe `extraActivity` sudah ada di `SyncOperationType` tapi saat ini payload tanpa foto dan tidak pernah dienqueue).
4. Hydrator: muat `extra_activities` dan `point_ledger` bulan berjalan + bulan lalu.

**Kriteria selesai.** Satpam lapor aktivitas → koordinator melihat foto before/after di HP lain; poin tampil di S14 setelah aplikasi dibuka ulang.

---

### [x] T05 — Cek titip rumah (S06) & foto bukti lain

> **Status:** Selesai (`0046_gate_ops_and_house_watch_rpcs.sql` tabel `house_watch_checks` & RPC `mark_entrusted_checked`, upload foto ke `patrol-photos`, tersambung di `KomplekRepository` & `AppSession`).

---

### [x] T06 — Inventaris aksi yang masih lokal saja (tidak ke server)

> **Status:** Selesai — seluruh aksi Prioritas 1 & 2 di [`docs/status-sinkron-server.md`](status-sinkron-server.md) sudah memiliki migrasi RPC (`0041`–`0046`), method `SupabaseRpcGateway`, serta callback optimistik + rollback di `KomplekRepository` & `AppSession`.

**Bukti.** Hasil penelusuran: method publik `KomplekRepository` berikut tidak memanggil RPC/antrean apa pun dan tidak ada RPC pengganti yang dipanggil dari UI:

`submitPaymentDispute`, `updateHouseStatus`, `mergeHouses`, `recordCashPaymentByCommittee`, `applyRateChangeProposal`, `createAdHocFee`, `recordOtherIncome`, `createAccountTransfer`, `approveSecondExpense`, `submitReconciliation`, `markReconciliationAudited`, `closeMonthlyBookAndPublish`, `markReportAudited`, `submitPatrolDispute`, `decidePatrolDispute`, `recordPaperLogbookFallback`, `claimShiftOffer`, `approveShiftOffer`, `requestLeaveOrSwap`, `requestCashAdvance`, `approveCashAdvance`, `decideExtraActivity`, `updateCoordinatorRating`, `lockMonthlyGuardRatings`, `recordPayrollPaid`, `submitGuardRatings`, `assignComplaintToGuard`, `completeComplaintTask`, `setGuardPhoto`, `submitExtraActivity`, `submitAppFeedback`, `updateComplexConfig`, `updateFeatureFlags`, `initiateCommitteeHandover`, `completeCommitteeHandover`, `registerTenantByOwner`, `addVehicle`.

(Beberapa seperti `generateAndPublishMonthlySchedule`, `assignShiftGuard`, `setGuardRates`, `setDuesPeriod`, `setMyHouse`, `updateHouseAddress`, `addGuardProfile`, `startGuardShift`, `endGuardShift` **sudah** punya jalur RPC yang dipanggil dari UI — jangan diubah.)

**Langkah.**
1. Buat tabel di `docs/status-sinkron-server.md`: nama aksi, layar, tabel server, RPC yang dibutuhkan, prioritas.
2. Prioritas 1 (menyangkut uang/gaji/jadwal): `requestLeaveOrSwap`, `claimShiftOffer`, `approveShiftOffer`, `requestCashAdvance`, `approveCashAdvance`, `recordPayrollPaid`, `submitGuardRatings`, `lockMonthlyGuardRatings`, `recordCashPaymentByCommittee`, `recordOtherIncome`, `createAccountTransfer`, `submitPaymentDispute`, `submitPatrolDispute`, `decidePatrolDispute`. Kerjakan sebagai task lanjutan masing-masing (T06a, T06b, …) dengan pola T03.
3. Sampai sebuah aksi punya RPC: di mode cloud tampilkan label "Belum tersimpan ke server" atau nonaktifkan tombolnya, supaya pengguna tidak tertipu.

**Kriteria selesai.** Dokumen inventaris ada; tidak ada tombol di mode cloud yang diam-diam hanya menyimpan lokal.

---

### [~] T07 — Batas jumlah baris memotong data bulanan (rekap & gaji salah)

> **Status:** Sebagian selesai — batas jumlah baris di `SupabaseDataGateway.fetchComplexSnapshot` sudah dinaikkan (`shift_assignments` 1000, `attendance` 1000, `patrol_rounds` 1000, `patrol_photos` 1000, `payments` 500, `transactions` 500, `complaints` 200, `audit_logs` 300) dan rekap analitik sudah pindah ke RPC server (`guard_schedule_analytics`). **Tersisa:** ganti limit statis dengan filter tanggal + paging "Muat lebih banyak" untuk riwayat dan RPC ringkas `patrol_round_photo_counts`.

**Bukti.** `SupabaseDataGateway.fetchSnapshot` (`lib/data/services/supabase_data_gateway.dart` ±baris 190–290): `attendance` limit 120, `patrol_rounds` 120, `patrol_photos` 360, `shift_assignments` 240, `payments` 100, `transactions` 100, `complaints` 30, `audit_logs` 60. Contoh: 3 shift × 4 ronde × 30 hari = 360 ronde/bulan, tapi hanya 120 dimuat (±10 hari). `attendanceRecapFor` (`komplek_repository.dart` ±baris 6181) dan slip gaji dihitung dari data terpotong ini → ronde terlewat & potongan bisa salah.

**Langkah.**
1. Ganti limit jumlah baris dengan **filter tanggal**: muat `shift_assignments`, `attendance`, `patrol_rounds` sejak tanggal 1 bulan lalu (WIB) dengan paging seperti `_selectAllBillsOptional`.
2. `patrol_photos`: jangan muat semua foto untuk rekap; cukup jumlah per ronde. Tambah kolom/RPC ringkas (`patrol_round_photo_counts(p_from, p_to)`), muat detail foto hanya saat membuka detail ronde.
3. Rekap & slip gaji pindah ke server (lihat RPC T11) supaya tidak bergantung pada data yang dimuat ke HP.
4. `payments`, `transactions`, `complaints`: paging "Muat lebih banyak" di layar riwayat.

**Kriteria selesai.** Tes unit: snapshot dengan 400 ronde dalam satu bulan menghasilkan rekap yang sama dengan perhitungan penuh. Waktu muat awal tidak naik > 20% (ukur dengan log durasi).

---

## 3. P1 — Tolak bukti bayar yang bukan struk

### [x] T08 — Pemeriksa "ini struk atau bukan" di HP (Android, OCR ML Kit)

> **Status:** Selesai (`lib/domain/engines/receipt_likeness_checker.dart` + `bills_and_payment_views.dart` + `test/domain/receipt_likeness_checker_test.dart`).

**Bukti.** Alur upload bukti `lib/ui/features/warga/bills_and_payment_views.dart` (±baris 840–1330) sudah menjalankan OCR (`capturePhoto(runOcr: true)`, `BankOcrNormalizer.parse`) tapi hanya memberi **peringatan** (`PaymentProofChecks`, `lib/domain/engines/payment_proof_checks.dart`: "They only warn ... never block"). Foto apa pun tetap bisa dikirim.

**Langkah.**
1. Buat `lib/domain/engines/receipt_likeness_checker.dart` (fungsi murni, mudah dites):
   - Input: teks OCR, nominal tagihan, daftar rekening komplek.
   - Skor 0–100 dari sinyal: kata kunci transfer (`transfer`, `berhasil`, `sukses`, `successful`, `rekening`, `tujuan`, `penerima`, `no. ref`, `referensi`, `ID transaksi`, `m-banking`, `BI-FAST`, `QRIS`, nama bank Indonesia dari `lib/core/utils/indonesian_banks.dart`), ada nominal format Rupiah, ada tanggal (pakai `PaymentProofChecks.parseReceiptDate`), ada nomor rekening/nama pemilik rekening komplek (`receiptMentionsAccount`), panjang teks minimal (mis. ≥ 40 karakter).
   - Output: `ReceiptVerdict { likelyReceipt, notReceipt, unknown }` + alasan.
2. Aturan di UI:
   - `notReceipt` (teks OCR < 15 karakter **atau** skor < 25): **tolak**. Tampilkan "Foto ini sepertinya bukan bukti transfer. Unggah tangkapan layar/struk dari m-banking atau ATM." Tombol kirim nonaktif untuk foto itu.
   - `unknown` (25–49): boleh kirim tapi wajib centang "Saya yakin ini bukti transfer", dan pembayaran ditandai curiga.
   - `likelyReceipt` (≥ 50): lanjut normal.
   - Untuk bayar batch (beberapa foto), cek per foto.
3. Ambang skor taruh di `configurations` (`receipt_min_score`, default 25/50) supaya bisa disetel pengurus.
4. Tes unit dengan ≥ 10 contoh teks OCR (struk BCA, Mandiri, BRI, BNI, BSI, DANA/OVO/GoPay, QRIS, ATM; dan bukan struk: teks kosong, selfie, menu makanan, chat WhatsApp).

**Kriteria selesai.** Selfie / foto rumah ditolak sebelum dikirim; tangkapan layar m-banking asli lolos. Semua tes lulus.

### [ ] T09 — Web/PWA: pemeriksaan bukti tanpa ML Kit

**Bukti.** `PlatformMediaOcrService` di web (`device_media_ocr_service.dart` cabang `kIsWeb`) hanya mengambil gambar, `ocrRawText` selalu null → semua cek di T08 tidak jalan di PWA.

**Langkah (pilih satu, utamakan gratis).**
1. **Disarankan:** Tesseract.js dimuat malas (lazy) hanya saat halaman upload bukti dibuka, bahasa `ind+eng`, lewat `dart:js_interop` di `web_media_capture_web.dart`. Hasil teks dimasukkan ke `CapturedMediaResult.ocrRawText` sehingga T08 berlaku sama.
2. Cadangan bila OCR gagal/lambat (> 8 detik): heuristik gambar sederhana (rasio portrait, dominasi latar terang, kontras teks) → hanya `unknown`, tidak pernah `likelyReceipt`.
3. Catat ukuran tambahan bundel di PR.

**Kriteria selesai.** Di Chrome desktop & Android Chrome (PWA), selfie ditolak dan tangkapan layar m-banking lolos.

### [x] T10 — Tanda curiga di server & antrean bendahara

> **Status:** Selesai (`0035_suspicious_payment_proof.sql`, `0037_review_fixes.sql`, `0040_fix_rpc_nulls_and_analytics.sql`, `admin_views.dart`).

**Langkah.**
1. Migrasi: tambah `payments.proof_check_score SMALLINT`, `payments.proof_check_verdict TEXT CHECK (IN ('likely','unknown','not_receipt'))`, `payments.proof_check_reasons TEXT[]`. Ubah `submit_payment_idempotent` (versi terbaru di `0026_reject_double_payment_submission.sql`) menerima parameter baru (default NULL agar kompatibel) dan **menolak** `not_receipt` dengan kode `PROOF_NOT_RECEIPT`.
2. Hydrator & model `PaymentSubmission`: petakan kolom baru.
3. Layar verifikasi bendahara (`lib/ui/features/pengurus/admin_views.dart` ±baris 400): label "Diduga bukan struk" + alasan, urutkan yang curiga di atas, tombol tolak cepat dengan alasan "Bukti bukan struk transfer".

**Kriteria selesai.** Tes pgTAP: kiriman `not_receipt` ditolak server. Bendahara melihat label curiga.

---

## 4. P1 — Halaman analitik jadwal & kehadiran satpam

Tujuan (kata Bams): dalam satu bulan, satpam A berapa kali shift siang, shift malam, berapa kali jaga → ketahuan **adil atau tidak**; ada **plan vs realita**; berapa kali tugas, bolos, tidak foto gang, telat; **grafik per tanggal** dalam sebulan, bisa per satpam, dan **saat grafik diklik muncul rincian** (masuk, telat, tidak dilakukan); bisa **export ke Excel**.

### Definisi (pakai persis ini supaya angka konsisten)

| Istilah | Definisi |
|---|---|
| Plan | Baris `shift_assignments` yang `is_published = true`, `guard_id` = satpam, `is_weekly_off_slot = false`. |
| Realita / masuk | Ada `attendance` untuk assignment itu (milik satpam tsb) dan tidak `hijack_reported_at`. Dihitung pecahan `shift_fraction`. |
| Pengganti / ekstra | `attendance` satpam pada assignment milik satpam lain (`is_substitute = true`). |
| Telat | `attendance.login_at` > mulai shift + toleransi. Mulai shift = `shift_date` + `shifts.start_hour` (WIB). Toleransi = `configurations.late_tolerance_minutes` (baru, default 15). Simpan juga menit telat. |
| Bolos | Assignment plan yang sudah selesai (`akhir shift + 30 menit` < sekarang), tanpa attendance, dan tanpa `leave_requests` berstatus `approved`. |
| Izin/sakit | Assignment plan dengan `leave_requests.status = 'approved'`. |
| Tidak foto gang | Untuk tiap shift yang dihadiri: jumlah (ronde terjadwal × titik patroli) dikurangi pasangan (ronde, checkpoint) yang punya foto ≥ `patrol_min_photos_per_checkpoint`. Ronde terjadwal dihitung dari jendela patroli (lihat `ScheduleAndPatrolEngine.generatePatrolWindows`), karena ronde yang tidak dikerjakan sama sekali tidak punya baris `patrol_rounds`. |
| Ronde terlewat | Ronde terjadwal yang jendela toleransinya sudah lewat tanpa status `valid`/`excused*`. |
| Tugas | Keluhan yang ditugaskan (`complaints.assigned_to`) + aktivitas tambahan (`extra_activities`). Pisahkan selesai vs belum. (Butuh T03/T04.) |
| Kategori shift | Kode `shifts.code`: `pagi`, `siang`, `malam`. Hitung per kode. |
| Indeks keadilan | Per kode shift: selisih jumlah shift satpam tetap dengan rata-rata; tandai merah bila > 20% dari rata-rata. Total jam jaga per satpam juga ditampilkan. |

### [x] T11 — RPC agregat di server

> **Status:** Selesai (`0036_guard_schedule_analytics.sql`, `0037`, `0038`, `0040`).

**Langkah.**
1. Migrasi `0036_guard_schedule_analytics.sql`:
   - Tambah konfigurasi default `late_tolerance_minutes = 15` untuk tiap komplek (pola seperti 0006).
   - Fungsi `guard_schedule_analytics(p_month DATE) RETURNS TABLE (...)` satu baris **per satpam per tanggal per shift**: `guard_id, guard_name, guard_type, shift_date, shift_code, shift_label, planned BOOLEAN, attended_fraction NUMERIC, is_substitute BOOLEAN, login_at TIMESTAMPTZ, logout_at TIMESTAMPTZ, late_minutes INT, status TEXT ('hadir','telat','bolos','izin','pengganti','akan_datang'), rounds_expected INT, rounds_valid INT, rounds_missed INT, checkpoint_photos_expected INT, checkpoint_photos_done INT, tasks_assigned INT, tasks_done INT`.
   - Hak akses: pengurus (`ketua`, `koordinator_keamanan`, `bendahara`, `pemeriksa_kas`). Satpam boleh memanggil tapi hanya mendapat barisnya sendiri.
   - Hitung di zona `Asia/Jakarta`.
2. Index pendukung bila perlu (`attendance(complex_id, assignment_id)`, `patrol_photos(round_id, checkpoint_id)`).
3. Tes pgTAP dengan data contoh: 1 hadir tepat waktu, 1 telat 25 menit, 1 bolos, 1 izin disetujui, 1 pengganti, 1 shift tanpa foto di satu gang.

**Kriteria selesai.** Tes pgTAP lulus; satu panggilan untuk 1 bulan, 6 satpam, 3 shift berjalan < 500 ms di data uji.

### [x] T12 — Model, gateway, dan agregasi di Dart

> **Status:** Selesai (`guard_analytics_models.dart`, `guard_analytics_engine.dart`, `SupabaseRpcGateway.guardScheduleAnalytics`, `test/domain/guard_analytics_engine_test.dart`).

**Langkah.**
1. `lib/domain/models/guard_analytics_models.dart`: `GuardShiftAnalyticsRow` (pemetaan baris RPC), `GuardMonthlySummary` (per satpam: jumlah pagi/siang/malam plan & realita, total jam, hadir, telat, bolos, izin, pengganti, ronde terlewat, tidak foto gang, tugas), `DailyAnalyticsPoint` (per tanggal: jumlah hadir/telat/bolos/izin/tidak foto).
2. `lib/domain/engines/guard_analytics_engine.dart`: fungsi murni yang mengubah list baris → ringkasan per satpam, titik harian, dan indeks keadilan. Mode demo: buat baris dari data lokal (`_shiftAssignments`, `_attendances`) supaya halaman tetap jalan tanpa server.
3. `SupabaseRpcGateway.guardScheduleAnalytics(month)`.
4. Tes unit engine (≥ 8 kasus, termasuk shift malam yang melewati tengah malam dan bulan dengan 31 hari).

### [x] T13 — Halaman "Analitik jadwal" (pengurus)

> **Status:** Selesai (`lib/ui/features/pengurus/guard_analytics_view.dart` terpasang di tab Analitik `admin_guards_patrol_views.dart`).

**Lokasi.** Tambah sub-tab baru **"Analitik"** di `AdminGuardsAndPatrolSection` (`lib/ui/features/pengurus/admin_guards_patrol_views.dart`, daftar sub-tab ±baris 284: `Patroli`, `Jadwal`, `Satpam & Slip gaji`). Buat file baru `lib/ui/features/pengurus/guard_analytics_view.dart` (jangan menambah file lama yang sudah > 800 baris).

**Isi layar (atas ke bawah).**
1. Pemilih bulan (◀ Desember 2026 ▶) + filter satpam (chip: Semua, nama-nama satpam) + tombol **Export Excel**.
2. Kartu ringkasan: total shift plan, realita, % kehadiran, telat, bolos, tidak foto gang.
3. **Tabel keadilan per satpam** (bisa geser horizontal di HP): Nama | Pagi (plan/real) | Siang | Malam | Total jaga | Jam | Hadir | Telat | Bolos | Izin | Pengganti | Ronde terlewat | Tidak foto gang | Tugas (selesai/total). Sel yang menyimpang dari rata-rata > 20% diberi warna peringatan + ikon (jangan hanya warna).
4. **Grafik per tanggal** (1–31): batang bertumpuk per hari — hadir tepat waktu, telat, bolos, izin; garis/titik untuk "tidak foto gang". Saat filter satu satpam: tampilkan per shift di hari itu.
   - Buat dengan `CustomPainter` atau widget batang sederhana (tanpa paket chart berbayar). Bila memakai paket, pilih yang gratis & aktif dipelihara (mis. `fl_chart`) dan catat alasannya di PR.
   - Warna ikuti token tema (`AppColors.successText`, `warningText`, `dangerText`, dsb.) dan baca skill `dataviz` / `beautiful-ui-craft.md` bila tersedia.
5. **Klik batang/tanggal** → bottom sheet rincian tanggal itu: daftar per shift — nama satpam plan, siapa yang benar-benar masuk, jam masuk/keluar, telat berapa menit, ronde valid/terlewat, gang yang tidak difoto (nama checkpoint), tugas hari itu, tombol ke detail patroli (P11) bila ada.
6. **Plan vs realita**: toggle di atas grafik "Rencana | Realita | Bandingkan". Mode bandingkan menampilkan dua batang per hari.
7. Kosong/loading/error state yang jelas; aksesibilitas (Semantics label per batang: "12 Des: 3 hadir, 1 telat, 0 bolos").
8. Responsif: HP (360 dp) — tabel jadi daftar kartu per satpam; tablet/web — tabel penuh.

**Kriteria selesai.** Tes widget: halaman tampil dengan data palsu, klik batang membuka rincian, filter satpam mengubah grafik. Screenshot HP & web dilampirkan di PR.

### [x] T14 — Export ke Excel

> **Status:** Selesai (`lib/data/services/analytics_export_service.dart` + paket `excel` + `share_service`).

**Langkah.**
1. Tambah paket `excel` (pure Dart, gratis) di `pubspec.yaml`.
2. `lib/data/services/analytics_export_service.dart` membuat `.xlsx` dengan 3 sheet:
   - `Ringkasan` — satu baris per satpam (kolom sama seperti tabel T13).
   - `Harian` — satu baris per satpam per tanggal per shift (semua kolom RPC T11, tanggal & jam format WIB).
   - `Definisi` — penjelasan istilah (tabel definisi di atas) supaya pembaca Excel paham.
   Header tebal, freeze baris pertama, lebar kolom otomatis, angka sebagai number (bukan teks).
3. Simpan/bagikan:
   - Web: unduh lewat `Blob` + `<a download>` (`package:web`), nama `analitik-satpam-2026-12.xlsx`.
   - Android: tulis ke direktori sementara lalu bagikan lewat method channel yang sudah ada (`com.yubana.jagakomplek/media_ocr`, tambah method `shareFile` di native `MainActivity`), atau paket `share_plus`.
4. Catat di `audit_logs` siapa yang mengekspor (data pribadi satpam).

**Kriteria selesai.** File terbuka di Excel & Google Sheets tanpa peringatan; jumlah baris sama dengan data layar. Tes unit memeriksa isi sheet.

### [ ] T15 — Satpam melihat rekapnya sendiri (opsional, setelah T11)

Di S14 (Poin & rating) tambahkan ringkasan bulan ini dari RPC yang sama (hanya baris miliknya): hadir, telat, ronde terlewat, tidak foto gang. Supaya satpam tahu dasar potongan.

---

## 5. P2 — Standarisasi font

### [~] T16 — Ketebalan font yang tidak dibundel

> **Status:** Sebagian selesai — `FontWeight.w900` sudah dihapus dan dijaga oleh `test/ui/font_consistency_test.dart`. **Tersisa:** ~40+ pemakaian `FontWeight.w800` pada font body (`Instrument Sans` / `IBM Plex Sans` / `Barlow` hanya membundel sampai 700).

**Bukti.** `pubspec.yaml` membundel: Instrument Sans 400–700, Red Hat Display 500–800, IBM Plex Sans 400–700, IBM Plex Mono 400/600, Newsreader 400/600, Barlow 400–700, Barlow Condensed 700/800, Source Code Pro 400–600. Di `lib/` ada **116× `FontWeight.w800` dan 3× `w900`**, kebanyakan pada teks yang memakai font body (Instrument Sans/IBM Plex Sans/Barlow) → mesin teks membuat tebal palsu atau jatuh ke Roboto (`fontFamilyFallback`).

**Langkah (pilih satu, a disarankan).**
- a) Petakan ketebalan ke token: `AppTypography.weightRegular (400)`, `weightMedium (500)`, `weightSemibold (600)`, `weightBold (700)`; ganti semua `w800/w900` pada font body menjadi `w700`. Judul yang memang perlu 800 pakai `AppTypography.title(...)` (font display yang punya 800).
- b) Atau bundel file 800 untuk Instrument Sans, IBM Plex Sans, Barlow (cek lisensi OFL, tambah ke `assets/fonts/OFL.txt`).

**Kriteria selesai.** Tes baru `test/ui/font_consistency_test.dart` yang memindai `lib/**/*.dart` dan gagal bila menemukan `FontWeight.w900` atau `FontWeight.w800` di luar `lib/core/theme/`.

### [~] T17 — Hilangkan font hardcode & seragamkan gaya teks

> **Status:** Sebagian selesai — literal `fontFamily: '...'` di luar `lib/core/theme/` sudah dibersihkan (dijaga oleh `test/ui/font_consistency_test.dart`), dan `web/index.html` sudah memakai `@font-face` `Instrument Sans`. **Tersisa:** seragamkan ratusan `fontSize` literal ke token `AppTypography` / `TextTheme`.

**Bukti.**
- `lib/ui/features/pengurus/admin_governance_setup_views.dart` ±baris 1327: `fontFamily: 'monospace'` → ganti `AppTypography.mono()`.
- `web/index.html` baris 36 & 63: splash/halaman "pasang aplikasi" memakai `system-ui, -apple-system, "Segoe UI", Roboto`. Tambah `@font-face` untuk Instrument Sans (file sudah ada di `assets/fonts/`, akses lewat `assets/assets/fonts/...` setelah build) dan pakai sebagai font utama.
- 463 `fontSize:` literal di 537 `TextStyle(...)` → teks mewarisi family dari tema, tapi ukuran/ketebalan tidak konsisten antar layar.
- Branch `bugfix/satpam-page` menghapus `fontFamily: AppTypography.labelFont` dari inisial `GuardPortrait` (regresi; lihat T21).

**Langkah.**
1. Definisikan skala teks di `AppTheme`/`AppTypography`: `display`, `headline`, `title`, `body`, `bodySmall`, `label`, `caption`, `mono` (ukuran 12/14/16/18/22/28). Ukuran minimum teks isi 14 (sudah dipakai mayoritas).
2. Ganti `TextStyle(fontSize: X, fontWeight: Y)` bertahap per fitur (warga → satpam → pengurus) menjadi `Theme.of(context).textTheme.*` / `AppTypography.*` dengan `copyWith(color: ...)`. Satu PR per folder fitur supaya mudah direview.
3. Pastikan `RichText`/`TextSpan`, `TextPainter`, dan teks di `CustomPainter` (grafik T13) mengambil family dari tema, karena tidak otomatis mewarisi `DefaultTextStyle`.
4. Tambah aturan di tes T16: gagal bila ada `fontFamily: '` (string literal) di luar `lib/core/theme/`.

**Kriteria selesai.** Tes konsistensi lulus; screenshot 5 layar utama (beranda warga, tagihan, beranda satpam, dashboard pengurus, setup) di 3 tema tidak menunjukkan font sistem.

---

## 6. P2 — Tampilan setup supaya tidak membingungkan

### [ ] T18 — Satu alur setup bertahap (wizard) sesuai desain P30/P31

**Bukti.**
- Ada dua pintu: halaman *Persiapan komplek* `lib/ui/features/pengurus/complex_setup_view.dart` (tahap `ready → pengurus → shift → satpam`) dan kartu *Kesiapan komplek* `ComplexReadinessCard` (`admin_onboarding_views.dart` ±baris 35) dengan 13 item (`ReadinessItem` di `lib/domain/models/onboarding_models.dart` ±baris 175) yang membuka bottom sheet berbeda-beda, sebagian pindah ke tab admin lain (`selectAdminSection('Sistem & setup')`, dsb.).
- Tombol "Lanjutkan persiapan: pengurus, shift, satpam" hanya mencakup 3 dari 13 item.
- Desain rujukan: `docs/desain/screens/P30-Setup-rumah.dc.html` dan `P31-Setup-ringkasan.dc.html` ("Langkah 3 dari 11 · kemajuan tersimpan otomatis", urutan 1 Profil komplek, 2 Pengurus, 3 Rumah dan warga, 4 Iuran, 5 Rekening dan saldo awal, 6 Status bayar lama, 7 Satpam, 8 Titik patroli, 9 Aturan, 10 Info komplek, 11 Ringkasan).

**Langkah.**
1. Jadikan `ComplexSetupView` satu wizard dengan langkah mengikuti P30/P31, dikelompokkan jadi 4 bagian agar tidak menakutkan: **Tim** (pengurus), **Rumah & iuran** (rumah, iuran, rekening & saldo awal, status bayar lama), **Keamanan** (satpam, shift, titik patroli, HP pos), **Warga** (bagikan link, info komplek) + **Ringkasan**.
2. Header tetap: "Langkah X dari N · tersimpan otomatis", progress bar, nama bagian. Di HP tampilkan stepper ringkas (bukan 11 label).
3. Tiap langkah: satu judul pertanyaan dalam bahasa awam, satu tombol utama ("Simpan & lanjut"), tombol sekunder "Lewati dulu" untuk item opsional (memakai `setSetupItemDismissed` yang sudah ada), dan tombol "Kembali". Tampilkan siapa yang boleh mengisi (mis. "Hanya ketua/bendahara") bila pengguna tidak berhak, beserta tombol "Minta ke bendahara" (bagikan link).
4. Pakai ulang isi bottom sheet yang sudah ada (`showBankAccountSheet`, `showOpeningBalanceSheet`, `showGuardSetupSheet`, `showCheckpointSheet`, `showComplexInfoSheet`, `showInviteCommitteeSheet`) dengan memindahkan isinya menjadi widget yang bisa ditaruh di halaman wizard maupun sheet.
5. `ComplexReadinessCard` di dashboard jadi ringkas: "Persiapan 7 dari 11 · Lanjutkan" → membuka wizard di langkah pertama yang belum selesai. Hapus daftar 13 baris dari dashboard (pindah ke halaman Ringkasan).
6. Langkah Ringkasan (P31): kartu per bagian dengan status & tombol "Ubah", lalu tombol "Buka aplikasi untuk warga" (`lockInitialSetupAndOpen`).

**Kriteria selesai.** Pengguna baru (uji dengan 1 orang non-teknis) bisa menyelesaikan setup wajib tanpa bertanya. Tes widget: wizard lanjut/kembali, lewati opsional, kembali ke langkah yang belum selesai.

### [x] T19 — Impor rumah dari Excel (ganti tempel teks CSV)

> **Status:** Selesai (`ExcelHouseImporter` + `import_houses` RPC di `0042_house_tenant_import_rpcs.sql`).

**Bukti.** `admin_governance_setup_views.dart` ±baris 1194–1240: judul "Impor data rumah dari Excel" tapi isinya `TextField` untuk menempel teks CSV (`Blok,Nomor,Gang`).

**Langkah.**
1. Tombol "Unduh template Excel" (buat `.xlsx` dengan paket `excel` dari T14; kolom: Blok, Nomor, Gang, Status, Nama pemilik, Nomor HP).
2. Tombol "Pilih file Excel/CSV" (web: `<input type=file>`; Android: pemilih file) → parse → tabel pratinjau dengan kolom "Cek" (OK / alasan salah) seperti P30. Baris salah bisa diedit langsung.
3. "Simpan N rumah" memanggil RPC impor (buat `import_houses(p_rows JSONB)` bila belum ada; `importHousesFromCsvSetup` saat ini lokal saja — masuk inventaris T06).
4. Tetap sediakan "Tempel dari Excel" sebagai cadangan, tapi di bawah, bukan utama.

**Kriteria selesai.** File template yang diisi 40 rumah terimpor dan muncul di HP pengurus lain.

### [ ] T20 — Teks & istilah setup

Ganti istilah teknis di layar setup: "HP pos", "QR pairing", "PIN awal", "checkpoint" → jelaskan dengan kalimat pendek + ilustrasi (aset di `assets/illustrations/`). Tambah tautan "Butuh bantuan?" ke panduan singkat (`docs/panduan-uji-hp-fisik.md` sebagai dasar). Semua teks lewat l10n.

---

## 7. Evaluasi branch `bugfix/satpam-page`

### [x] T21 — Perbaiki lalu pindahkan isi branch `bugfix/satpam-page` ke PR yang benar

> **Status:** Selesai — perbaikan sudah masuk ke `main` (termasuk `didChangeDependencies` di `GuardPortrait`, bucket eksplisit, dan stabilitas sesi di `feeecdc`). Branch lama `bugfix/satpam-page` tidak lagi menghambat `main`.

Branch berisi 1 commit (`12b205a`, 14 file, +570/−145), belum ada PR, CI belum dijalankan. Commit itu sendiri mencatat 2 masalah belum selesai: (1) selfie satpam belum tampil di beranda, (2) satpam menyelesaikan laporan dengan foto tapi status & foto tidak terupdate. Masalah (2) diselesaikan oleh **T03**, masalah (1) oleh **T01**.

**Yang sudah benar dan layak dipakai ulang.**
- `ShiftAttendance.selfieUrl` + hydrator mengisi `selfie_url`; `copyWith` kini mempertahankan `selfieBytes` lama.
- `GuardCurrentDisplayState.guardPhotoUrl` dan badge status per kondisi ("Aktif di pos", "Tetap berjaga", "Pos kosong") dengan warna sesuai (`warga_home_view.dart`).
- Resume masuk shift menyimpan selfie bila sebelumnya kosong; `ALREADY_CHECKED_IN` mengarahkan ke beranda satpam alih-alih error.
- Kuitansi menampilkan nama & waktu verifikator dari data nyata (sebelumnya "Rina Wulandari" hardcode) — `bills_and_payment_views.dart`, `warga_secondary_views.dart`.
- 3 tes baru (`satpam_phone_resolution_test.dart`, `satpam_already_checked_in_test.dart`, `satpam_login_routing_test.dart`).

**Yang harus diperbaiki sebelum dipakai.**
1. **Kemungkinan penyebab foto tetap tidak tampil:** `_GuardPortraitState._resolveUrl()` dipanggil dari `initState` dan memakai `AppSessionScope.maybeOf(context)` yang memanggil `dependOnInheritedWidgetOfExactType` — ini dilarang di `initState` (assert di debug). Pindahkan ke `didChangeDependencies` (dengan penanda agar hanya sekali per URL). Juga bila `session?.cloudAuth?.storageService` null, fungsi diam saja tanpa log; tambahkan log/`ClientErrorReporter`.
2. Bucket ditebak dari prefiks path (`selfies/`, `avatars/`), padahal `uploadJpeg` mengembalikan path tanpa nama bucket → selalu jatuh ke `selfies`. Foto profil (bucket `avatars`) akan gagal. Kirim bucket secara eksplisit (lihat T01 langkah 7).
3. Tidak ada cache: setiap rebuild/ganti tema memicu unduhan baru. Tambah cache per path.
4. Regresi l10n & tes: `pickGuardFacePhoto` dipindah ke `photo_widgets.dart` dengan teks hardcode, kehilangan `ctx.l10n.takeFacePhotoTitle`/`pickFromGalleryTitle`, `Key('guard_photo_camera')`, `Key('guard_photo_remove')`, dan `showDragHandle`. Kembalikan teks l10n dan key.
5. Regresi font: inisial di `GuardPortrait` kehilangan `fontFamily: AppTypography.labelFont`, warna plat ikon tema berubah. Kembalikan gaya semula.
6. `isDecodableImageBytes` dilonggarkan (minimum 4 byte, semua file `RIFF` dianggap gambar, termasuk WAV/AVI). Kembalikan pemeriksaan `WEBP` di byte 8–11 dan minimum 12 byte.
7. `_needsSignIn` (`lib/main.dart`): rute `/satpam*` dibebaskan bila `cloudAuth?.currentFirebaseUser != null`. Pastikan `AppRouteGuard` (cek peran) tetap mencegah warga yang login membuka rute satpam; tambahkan tes.
8. `_resolvePostPhone`: kondisi `coordPhone != _currentUser.phone || hasCommitteeRole` sulit dipahami dan bisa mengembalikan `112` sebagai "nomor pos". Tulis ulang dengan urutan jelas: HP pos terdaftar → HP koordinator → nomor darurat, dan beri label yang berbeda di UI ("Telepon pos" vs "Telepon darurat 112").
9. `ALREADY_CHECKED_IN` di layar masuk shift: selfie baru sudah terupload sebelum RPC menolak → file yatim di storage, dan `cloudAttendanceId` tetap null sehingga akhir shift bisa gagal. Ambil `attendance_id` yang sudah ada dari respons error/RPC `get_my_session_profile`, dan hapus/abaikan upload ganda.
10. Jalankan `dart format`, `flutter analyze`, `flutter test` (belum ada bukti CI hijau untuk branch ini).

**Langkah.** Buat branch baru dari `main` terbaru, salin bagian yang benar, terapkan perbaikan 1–10, buka PR "Foto satpam & sesi satpam" yang menutup T01. Setelah merge, hapus branch `bugfix/satpam-page` (minta izin Bams dulu).

**Kriteria selesai.** Semua butir di atas dicentang; CI hijau; uji di HP fisik sesuai `docs/panduan-uji-hp-fisik.md` (satpam masuk shift → foto muncul di HP warga).

---

## 8. P3 — Bug & perbaikan kecil lain

- [~] **T22** Snackbar menyesatkan: pesan palsu di foto satpam & tugas keluhan selesai sudah diperbaiki. **Tersisa:** pastikan tombol aksi lokal lainnya di mode cloud tidak menampilkan pesan seolah sudah tersimpan ke server (lihat **T34**).
- [ ] **T23** Rekap kehadiran menganggap shift "dihadiri" hanya bila ada ≥ 1 ronde selesai (`ShiftAttendance.countsAsAttended`). Satpam yang masuk tapi belum sempat patroli karena menangani darurat dihitung bolos. Tambah pengecualian bila ada `emergency_alerts` yang ditangani satpam itu pada shift tersebut, dan tampilkan alasannya di analitik (T13).
- [ ] **T24** `audit_logs` hanya 60 baris dimuat — layar Audit log (P26) perlu paging/filter tanggal (bersama T07).
- [ ] **T25** Toleransi telat, batas aktivitas per hari, dan ambang skor struk dipindah ke layar Pengaturan (P25) agar bisa diubah pengurus tanpa rilis aplikasi.
- [ ] **T26** Tambah tes integrasi ringan (mock `SupabaseRpcGateway`) untuk memastikan setiap aksi di inventaris T06 yang sudah punya RPC benar-benar memanggil RPC-nya — mencegah regresi "hanya lokal" di masa depan.

---

## 8B. Temuan Baru, Edge Case, & Use Case Menggantung (Audit 14 Des 2026)

### [x] T27 — Sambungkan RPC yang sudah ada tapi menggantung + muat tabel hilang di Hydrator (`P0`)

> **Status:** Selesai (`reopenComplaint` & `decideExtraActivity` tersambung di `KomplekRepository`/`AppSession`; `extra_activities`, `point_ledger`, `complaint_history` dimuat di `SupabaseDataGateway` & `SupabaseSnapshotHydrator`).

**Masalah.** Beberapa fitur sudah punya RPC di server dan method di `SupabaseRpcGateway`, tetapi belum disambungkan ke `KomplekRepository`/`AppSession` atau datanya tidak pernah dimuat saat refresh sehingga hilang setelah tutup aplikasi.

**Bukti di kode.**
- `reopenComplaint` (`lib/data/repositories/komplek_repository.dart` ±5154): hanya mengubah status lokal; `SupabaseRpcGateway.reopenComplaint` & SQL `reopen_complaint` (`0034`/`0038`) sudah ada tetapi belum ada callback `_onCloudReopenComplaint` di `AppSession`.
- `decideExtraActivity` (`lib/data/repositories/komplek_repository.dart` ±4640): hanya lokal; `SupabaseRpcGateway.decideExtraActivity` & SQL `decide_extra_activity` (`0034`/`0038`) sudah ada.
- `SupabaseDataGateway.fetchComplexSnapshot` (`lib/data/services/supabase_data_gateway.dart` ±195) tidak mengambil `extra_activities`, `point_ledger`, dan `complaint_history`.
- `SupabaseSnapshotHydrator` (`lib/data/services/supabase_snapshot_hydrator.dart` ±86, 740) masih mengisi `extraActivities: const []` dan `pointLedger: const []`.

**Langkah.**
1. Tambah callback `onCloudReopenComplaint` dan `onCloudDecideExtraActivity` di `KomplekRepository.attachCloudSync` & `AppSession`.
2. Tambah query `extra_activities`, `point_ledger`, dan `complaint_history` (filter 90 hari terakhir) di `SupabaseDataGateway.fetchComplexSnapshot` dan petakan di `SupabaseSnapshotHydrator`.
3. Pastikan rollback state lokal bila RPC gagal.

**Kriteria selesai.** Aktivitas tambahan + poin satpam dan riwayat keluhan tetap tampil setelah aplikasi ditutup/dibuka ulang di HP lain.

---

### [x] T28 — Sinkronisasi kendaraan warga ke server (`addVehicle`, hapus, & muat tabel `vehicles`) (`P1`)

> **Status:** Selesai (`0041_vehicles_rpcs.sql`, `06_vehicles_test.sql`, `SupabaseDataGateway`, `SupabaseSnapshotHydrator`, `SupabaseRpcGateway`, `KomplekRepository`, `AppSession`).

**Masalah.** Warga menambahkan kendaraan di Profil Rumah (W04/W38), aplikasi menampilkan kendaraan baru di layar, tetapi data tidak pernah dikirim ke server dan hilang saat memuat ulang/ganti HP.

**Bukti di kode.**
- `KomplekRepository.addVehicle` (`lib/data/repositories/komplek_repository.dart` ±2178) hanya memvalidasi plat ganda lalu `_vehicles.insert(0, vehicle)` di memori lokal.
- Tabel `vehicles` sudah ada di `0001_initial_schema.sql` (±623) dan RLS read di `0008_rls_hardening_rpcs_and_indexes.sql` (±346), tetapi tidak ada RPC `add_vehicle`/`remove_vehicle`, tidak di-fetch di `SupabaseDataGateway`, dan tidak di-hydrate di `SupabaseSnapshotHydrator`.

**Langkah.**
1. Migrasi `0041_vehicles_and_resident_house_rpcs.sql` (atau khusus kendaraan):
   - RPC `add_vehicle(p_house_id UUID, p_plate_number TEXT, p_vehicle_type TEXT, p_brand_model TEXT)` — validasi pemilik/penghuni rumah tersebut atau pengurus; normalisasi plat & tolak plat ganda dalam komplek; tulis `audit_logs`.
   - RPC `remove_vehicle(p_vehicle_id UUID)` — oleh pemilik/penghuni rumah atau pengurus.
2. Tambah `vehicles` ke `SupabaseDataGateway._selectColumns` & `fetchComplexSnapshot` + `SupabaseSnapshotHydrator`.
3. Tambah `addVehicle` & `removeVehicle` di `SupabaseRpcGateway`, sambungkan lewat `KomplekRepository` & `AppSession` (pola optimistik + rollback).
4. Tambah tes pgTAP + unit test hydrator & repository.

**Kriteria selesai.** Warga tambah/hapus kendaraan di HP 1 → muncul di HP pengurus & tetap ada setelah refresh.

---

### [x] T29 — Sinkronisasi penyewa, status rumah, gabung rumah, & impor rumah Excel (`P1`)

> **Status:** Selesai (`0042_house_tenant_import_rpcs.sql`, `07_house_tenant_import_test.sql`, `SupabaseRpcGateway`, `SupabaseSnapshotHydrator`, `KomplekRepository`, `AppSession`).

**Masalah.** `registerTenantByOwner` (W05), `updateHouseStatus` (P04), `mergeHouses` (P04), dan `importHousesFromCsvSetup` (`ExcelHouseImporter` di P30) semuanya hanya menyimpan ke memori lokal.

**Langkah.**
1. Buat RPC `register_tenant`, `update_house_status`, `merge_houses`, dan `import_houses(p_rows JSONB)`.
2. Sambungkan `KomplekRepository` & `AppSession` untuk keempat aksi tersebut dengan rollback bila RPC gagal.
3. Tes pgTAP untuk isolasi `complex_id`, otorisasi peran (hanya pemilik rumah untuk penyewa, hanya pengurus untuk gabung/impor rumah), dan deteksi duplikat ternormalisasi (`A-1` vs `A-01`).

**Kriteria selesai.** Penyewa yang didaftarkan pemilik, perubahan status/gabung rumah, dan hasil impor Excel tersimpan permanen di server.

---

### [x] T30 — Sinkronisasi alur gaji, kasbon, izin/tukar shift, & rating satpam (`T06a`) (`P1`)

> **Status:** Selesai (`0043_guard_ops_payroll_rating_rpcs.sql`, `08_guard_ops_payroll_rating_test.sql`, `SupabaseDataGateway`, `SupabaseSnapshotHydrator`, `SupabaseRpcGateway`, `KomplekRepository`, `AppSession`).

**Cakupan aksi.** `recordPayrollPaid` (P12/S16), `requestCashAdvance` (S17), `approveCashAdvance` (P12), `requestLeaveOrSwap` (S12), `claimShiftOffer` (S13 — SQL lama ada di `0003_rpcs.sql`, perlu diperiksa kompatibilitas multi-tenant & disambungkan), `approveShiftOffer` (P09), `submitGuardRatings` (W23), `updateCoordinatorRating` (P27), `lockMonthlyGuardRatings` (P27).

**Langkah.**
1. Buat migrasi RPC untuk gaji, kasbon, izin/tukar shift, tawaran shift, dan rating satpam dengan validasi batas & status sekali-proses (`ALREADY_PAID`, `LOCKED`, `ALREADY_CLAIMED` atomik).
2. Muat tabel `cash_advances`, `leave_requests`, `shift_offers`, `guard_ratings`, `payroll_records` di `SupabaseDataGateway` & `SupabaseSnapshotHydrator`.
3. Sambungkan di `SupabaseRpcGateway`, `KomplekRepository`, dan `AppSession`.

**Kriteria selesai.** Slip gaji dibayar, kasbon, izin/tukar shift, dan rating bulanan tersinkron antar HP pengurus, satpam, dan warga.

---

### [x] T31 — Sinkronisasi transaksi keuangan lanjutan & sanggahan (`T06b`) (`P1`)

> **Status:** Selesai (`0044_finance_and_disputes_rpcs.sql`, `09_finance_and_disputes_test.sql`, `SupabaseRpcGateway`, `KomplekRepository`, `AppSession`). *(Catatan: `applyRateChangeProposal` tetap memakai `set_fee_rate` di UI).*

**Cakupan aksi.** `recordCashPaymentByCommittee` (P06), `recordOtherIncome` (P15), `createAccountTransfer` (P15 — cek saldo cukup), `approveSecondExpense` (P16), `submitReconciliation` & `markReconciliationAudited` (P17), `closeMonthlyBookAndPublish` & `markReportAudited` (P18), `submitPaymentDispute` (W12), `submitPatrolDispute` & `decidePatrolDispute` (S15/P11), `createAdHocFee` (P08), `applyRateChangeProposal` (P07).

**Langkah.**
1. Buat migrasi RPC keuangan & sanggahan dengan pengecekan peran (`bendahara`, `ketua`, `pemeriksa_kas` read-only untuk audit, `koordinator_keamanan` untuk patroli) dan validasi atomik (mis. saldo rekening cukup saat transfer, tidak ada pembukuan ganda setelah tutup buku).
2. Tambah ke `SupabaseDataGateway`, `SupabaseSnapshotHydrator`, `SupabaseRpcGateway`, `KomplekRepository`, dan `AppSession`.

**Kriteria selesai.** Seluruh pembukuan kas tunai, transfer antar rekening, rekonsiliasi, tutup buku, iuran ad-hoc, dan sanggahan persisten di server.

---

### [x] T32 — Sinkronisasi pengaturan komplek, feature flags, serah terima, & preferensi (`P2`)

> **Status:** Selesai (`0045_config_preferences_and_handover_rpcs.sql`, `10_config_handover_test.sql`, `SupabaseRpcGateway`, `KomplekRepository`, `AppSession`).

**Cakupan aksi.** `updateComplexConfig` & `updateFeatureFlags` (P25), `lockInitialSetupAndOpen`, `initiateCommitteeHandover` & `completeCommitteeHandover` (P24), `toggleWhatsappReminder` & `updateNotificationPreferences` (W06/Profil), `markAnnouncementRead` (W22), `acknowledgeScheduleChange` (S11), `submitAppFeedback` (W40).

**Langkah.**
1. Buat RPC untuk menyimpan `configurations` (`update_complex_config`, termasuk `featureFlags` dan parameter T25), status baca pengumuman/jadwal, preferensi notifikasi user, serah terima pengurus, dan `app_feedback`.
2. Pastikan saat pengurus menyalakan/mematikan modul di P25, perubahan langsung terlihat oleh seluruh warga & satpam lewat Realtime/refresh.

**Kriteria selesai.** Pengaturan komplek dan modul aktif/nonaktif tersimpan di server, tidak kembali ke bawaan saat aplikasi dibuka ulang.

---

### [x] T33 — Sinkronisasi operasional gerbang & modul opsional (`P2`)

> **Status:** Selesai (`0046_gate_ops_and_house_watch_rpcs.sql`, `11_gate_ops_test.sql`, `SupabaseRpcGateway`, `KomplekRepository`, `AppSession`).

**Cakupan aksi.** `allowGuestVisit` (W01/S10), `markPackagePickedUp` (S10), `createLogbookEntry` (S10), `recordPaperLogbookFallback` (P10/P11), dan melengkapi **T05** (`markEntrustedHouseChecked`).

**Langkah.**
1. Buat tabel/kolom yang belum ada (`guest_visits`, `packages`, `guard_logbook`, `house_watch_checks`) beserta RLS multi-tenant per `complex_id` dan RPC-nya.
2. Sambungkan ke `SupabaseDataGateway`, `SupabaseSnapshotHydrator`, `SupabaseRpcGateway`, dan `KomplekRepository`.

**Kriteria selesai.** Bila `FeatureFlags.bukuTamu` diaktifkan di P25, tamu, paket kurir, mutasi jaga, dan cek rumah titipan tersinkron antar HP pos dan HP warga.

---

### [ ] T34 — Penanda UI "Hanya lokal" + audit aksesibilitas & operasional (`P2`)

**Masalah.** Selama T28–T33 belum selesai, tombol aksi lokal di mode cloud (`!isDemoMode`) berisiko menipu pengguna seolah data tersimpan ke server. Selain itu, beberapa item kualitas non-kode dari evaluasi sebelumnya belum selesai.

**Langkah.**
1. Untuk setiap aksi di [`docs/status-sinkron-server.md`](status-sinkron-server.md) bagian 3 yang belum punya RPC: di mode cloud tampilkan badge/pesan jelas *"Belum tersimpan ke server (segera hadir)"* atau nonaktifkan sementara sampai RPC-nya siap.
2. Uji kegunaan dengan 3–5 warga (termasuk lansia) + 1 satpam: ukur jumlah ketukan alur bayar iuran & foto patroli, serta audit ukuran huruf minimal 14px dan kontras layar malam satpam.
3. Rencana upgrade Flutter 3.50+ (ikuti [`docs/upgrade-flutter.md`](upgrade-flutter.md) setelah pilot stabil).

**Kriteria selesai.** Tidak ada tombol di mode cloud yang diam-diam hanya mengubah memori lokal; hasil uji kegunaan terdokumentasi.

---

### [x] T35 — Antrean offline untuk keluhan selesai & aktivitas tambahan dengan foto (`P1`)

> **Status:** Selesai (`SyncOperationType.complaintResolve` ditambahkan ke `OfflineSyncQueue`, handler flush di `SupabaseDataGateway`, dan antrean offline + `OfflinePhotoBlobStore` di `KomplekRepository.completeComplaintTask` & `submitExtraActivity`).

**Masalah.** `OfflineSyncQueue` (`lib/data/services/offline_sync_queue.dart`) saat ini hanya mendukung `patrolPhoto` dan `paymentProof` secara penuh. `completeComplaintTask` (S07) dan `submitExtraActivity` (S10) gagal bila satpam sedang offline di area sinyal lemah karena mencoba upload foto langsung tanpa masuk antrean offline.

**Langkah.**
1. Tambah `SyncOperationType.complaintResolve` di `OfflineSyncQueue`.
2. Simpan foto after keluhan dan foto before/after aktivitas tambahan ke `OfflinePhotoBlobStore` (`opblob://...`) saat offline/gagal jaringan.
3. Implementasikan handler `complaintResolve` dan `extraActivity` di `SupabaseDataGateway.flushOfflineItem`.

**Kriteria selesai.** Satpam dapat menyelesaikan tugas keluhan dan lapor aktivitas tambahan saat mode pesawat aktif; foto & status terkirim otomatis saat online kembali.

---

## 9. Matriks Cakupan Use Case (Audit 14 Des 2026)

Acuan: [`docs/rancangan/Rancangan-Aplikasi-Komplek.md`](rancangan/Rancangan-Aplikasi-Komplek.md)

| Domain Use Case | Status | Celah / Task Terkait |
|---|---|---|
| **Buat komplek, undangan pengurus/warga, approval pendaftaran, ubah profil/no HP** | ✅ Cloud | Lengkap (0005–0028) |
| **Rumah, penyewa, kendaraan, status rumah, impor Excel** | ⚠️ Sebagian | `set_my_house` & `update_house_details` Cloud; `addVehicle` (**T28**), `registerTenantByOwner`, `updateHouseStatus`, `mergeHouses`, `import_houses` (**T29**) masih lokal |
| **Iuran, tarif berversi, masa berlaku, bayar, OCR struk, verifikasi, & catat iuran pengurus (Transfer WA / Tunai)** | ✅ / ⚠️ | Alur utama + Android OCR + `proof_check_verdict` + **Catat Iuran Pengurus** (`record_committee_payment` / `reverse_committee_payment`, `0126`, [`tasklist-catat-iuran-pengurus.md`](tasklist-catat-iuran-pengurus.md) `CI-01`–`CI-18`) + `createAdHocFee` + `submitPaymentDispute` sudah Cloud; Web OCR (**T09**) tersisa |
| **Migrasi komplek lama & tunggakan sebelum aplikasi** | ✅ Cloud | Bulan mulai aplikasi, grid & tempel WA, impor Excel kolom tunggakan, sanggahan warga, kunci data awal + koreksi `AB-26`, tagihan warga lintas tahun, Matriks Tahunan (`0127`, [`tasklist-migrasi-tunggakan-lama.md`](tasklist-migrasi-tunggakan-lama.md) `ML-01`–`ML-26`) |
| **Keuangan, pengeluaran, kas, rekonsiliasi, tutup buku, pemeriksa kas** | ⚠️ Sebagian | `record_expense_idempotent` + nota Storage Cloud; `recordOtherIncome`, `createAccountTransfer`, `approveSecondExpense`, rekonsiliasi, tutup buku (**T31**) masih lokal |
| **Satpam: HP pos, PIN, selfie, patroli offline, GPS, jadwal, analitik & Excel** | ⚠️ Sebagian | Inti + foto profil + analitik + Excel Cloud; `countsAsAttended` darurat (**T23**), rekap di S14 (**T15**), izin/tukar/kasbon/gaji/rating/sanggah (**T30**–**T31**) masih lokal |
| **Keluhan warga & aktivitas tambahan satpam** | ⚠️ Menggantung | Submit/assign/resolve Cloud; `reopenComplaint`, `decideExtraActivity`, dan muat `extra_activities`/`point_ledger`/`complaint_history` (**T27**) serta antrean offline foto (**T35**) belum tersambung |
| **Darurat & pengumuman** | ✅ / ⚠️ | Darurat & publish pengumuman Cloud; `markAnnouncementRead` (**T32**) masih lokal |
| **Buku tamu, paket kurir, mutasi jaga, titip rumah (S06/S10)** | ❌ Lokal | UI & engine ada, belum ada RPC/tabel server (**T05**, **T33**) |
| **Pengaturan komplek, feature flags, serah terima, umpan balik** | ❌ Lokal | UI ada, belum tersimpan ke `configurations`/server (**T25**, **T32**) |
| **Setup Wizard P30/P31 & konsistensi font/UI** | ⚠️ Sebagian | `font_consistency_test.dart` & Excel UI ada; wizard P30/P31 (**T18**, **T20**) & sisa `w800`/`fontSize` (**T16**, **T17**) belum selesai |

---

## 10. Urutan kerja yang disarankan

1. **T27** (tutup RPC menggantung: `reopenComplaint`, `decideExtraActivity`, & muat `extra_activities`/`point_ledger`/`complaint_history`)
2. **T28** (sinkronisasi kendaraan warga `addVehicle` — keluhan pengguna nyata)
3. **T35** (antrean offline `complaintResolve` & `extraActivity` dengan foto)
4. **T29 → T30 → T31** (penyewa/rumah/impor Excel → gaji/kasbon/izin/rating → keuangan lanjutan & sanggahan)
5. **T07 + T24** (paging berbasis tanggal untuk riwayat & `audit_logs`, `patrol_round_photo_counts`)
6. **T09** (Web/PWA OCR untuk bukti transfer)
7. **T15 + T23 + T25** (rekap satpam di S14, pengecualian darurat, pengaturan di P25)
8. **T32 + T33 + T05** (config/feature flags, buku tamu/paket/mutasi, rumah titipan)
9. **T18 + T20 + T16 + T17** (wizard setup P30/P31 & standarisasi font)
10. **T26 + T34** (tes kontrak RPC, label "belum tersimpan ke server", uji kegunaan lansia, upgrade Flutter)

Setiap PR: tulis di deskripsi nomor task yang ditutup (mis. "Menutup T28"), centang `[x]` di file ini dan perbarui [`docs/status-sinkron-server.md`](status-sinkron-server.md) pada PR yang sama.

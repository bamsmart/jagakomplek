# Inventaris Status Sinkronisasi Server (Cloud vs Lokal)

Dokumen ini mencatat daftar aksi di `KomplekRepository` dan status keterhubungannya ke server Supabase (RPC / PostgREST / Storage).

Tanggal diperbarui: 11 Desember 2026 (Setelah T01–T05)

---

## 1. Aksi Yang Sudah Tersimpan di Server (Cloud & Storage)

| Nama Aksi | Layar / Fitur | Tabel / Bucket Server | RPC / Gateway | Status |
|---|---|---|---|---|
| `setGuardPhoto` | Admin Satpam (P12) & Pos | Bucket `avatars`, `guards.photo_url` | `set_guard_photo` | **Cloud & Storage** |
| `submitComplaint` | Lapor Keluhan (W17/W19) | Bucket `complaints`, `complaints` | `submit_complaint` | **Cloud & Storage** |
| `assignComplaintToGuard` | Keluhan Admin (P19) | `complaints`, `complaint_history` | `assign_complaint` | **Cloud** |
| `completeComplaintTask` | Tugas Satpam (S07) | Bucket `complaints`, `complaints` | `resolve_complaint` | **Cloud & Storage** |
| `reopenComplaint` | Detail Keluhan (W19) | `complaints`, `complaint_history` | `reopen_complaint` | **Cloud** |
| `submitExtraActivity` | Aktivitas Satpam (S10) | Bucket `patrol-photos`, `extra_activities` | `submit_extra_activity_idempotent` | **Cloud & Storage** |
| `decideExtraActivity` | Penilaian Satpam (P14) | `extra_activities`, `point_ledger` | `decide_extra_activity` | **Cloud** |
| `submitPayment` | Bayar Iuran (W07) | Bucket `payment-proofs`, `payments` | `submit_payment_idempotent` | **Cloud & Storage** |
| `verifyPayment` | Verifikasi Bendahara (P06) | `payments`, `bills` | `verify_payment` | **Cloud** |
| `recordExpense` | Input Pengeluaran (P16) | Bucket `expense-receipts`, `transactions` | `record_expense_idempotent` | **Cloud & Storage** |
| `triggerEmergencyAlert` | Alarm Darurat (W20) | `emergency_alerts` | `trigger_emergency_alert` | **Cloud** |
| `resolveEmergencyAlert` | Penanganan Darurat (S09) | `emergency_alerts` | `resolve_emergency_alert` | **Cloud** |
| `startGuardShift` / `endGuardShift` | Masuk Shift (S01) | Bucket `selfies`, `attendance` | `guard_check_in` / `guard_check_out` | **Cloud & Storage** |
| `recordPatrolPhoto` | Kamera Patroli (S02) | Bucket `patrol-photos`, `patrol_photos` | `record_patrol_photo_idempotent` | **Cloud & Storage** |

---

## 2. Inventaris Aksi Yang Masih Lokal (Membutuhkan RPC Server)

### Prioritas 1 — Keuangan, Gaji & Jadwal (Butuh Sinkron Cloud Segera)

| Nama Aksi | Layar / Fitur | Tabel Server Terkait | RPC Ditargetkan | Status Saat Ini |
|---|---|---|---|---|
| `recordPayrollPaid` | Gaji Satpam (P12/S16) | `payroll_records`, `audit_logs` | `record_payroll_paid` | Memori lokal |
| `requestCashAdvance` | Kasbon Satpam (S17) | `cash_advances` | `request_cash_advance` | Memori lokal |
| `approveCashAdvance` | Kelola Kasbon (P12) | `cash_advances` | `approve_cash_advance` | Memori lokal |
| `requestLeaveOrSwap` | Izin & Tukar Shift (S12) | `leave_requests`, `shift_swaps` | `request_leave_or_swap` | Memori lokal |
| `claimShiftOffer` | Tawaran Shift (S13) | `shift_offers` | `claim_shift_offer` | Memori lokal |
| `approveShiftOffer` | Persetujuan Shift (P09) | `shift_offers` | `approve_shift_offer` | Memori lokal |
| `submitGuardRatings` | Rating Satpam (W23) | `guard_ratings` | `submit_guard_ratings` | Memori lokal |
| `lockMonthlyGuardRatings` | Penilaian Satpam (P27) | `guard_ratings` | `lock_monthly_guard_ratings` | Memori lokal |
| `recordCashPaymentByCommittee` | Pembayaran Tunai (P06) | `payments`, `bills` | `record_cash_payment` | Memori lokal |
| `recordOtherIncome` | Pemasukan Lain (P15) | `transactions` | `record_other_income` | Memori lokal |
| `createAccountTransfer` | Transfer Rekening (P15) | `transactions` | `create_account_transfer` | Memori lokal |
| `submitPaymentDispute` | Sanggah Penolakan (W12) | `payment_disputes` | `submit_payment_dispute` | Memori lokal |
| `submitPatrolDispute` | Sanggah Potongan (S15) | `patrol_disputes` | `submit_patrol_dispute` | Memori lokal |
| `decidePatrolDispute` | Keputusan Sanggah (P11) | `patrol_disputes` | `decide_patrol_dispute` | Memori lokal |

### Prioritas 2 — Setup & Administrasi

| Nama Aksi | Layar / Fitur | Tabel Server Terkait | RPC Ditargetkan | Status Saat Ini |
|---|---|---|---|---|
| `importHousesFromCsvSetup` | Setup Rumah (P30) | `houses` | `import_houses` | Memori lokal |
| `createAdHocFee` | Iuran Tambahan (P08) | `ad_hoc_fees`, `bills` | `create_ad_hoc_fee` | Memori lokal |
| `updateHouseStatus` / `mergeHouses` | Detail Rumah (P04) | `houses` | `update_house_status` | Memori lokal |
| `initiateCommitteeHandover` / `completeCommitteeHandover` | Serah Terima (P24) | `committee_handovers` | `committee_handover` | Memori lokal |
| `registerTenantByOwner` | Daftarkan Penyewa (W05) | `house_members` | `register_tenant` | Memori lokal |
| `addVehicle` | Profil Rumah (W04/W38) | `vehicles` | `add_vehicle` | Memori lokal |
| `markEntrustedHouseChecked` | Rumah Titipan (S06) | `house_watch_checks` | `mark_entrusted_checked` | Memori lokal |

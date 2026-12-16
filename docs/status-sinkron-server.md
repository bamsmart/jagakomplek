# Inventaris Status Sinkronisasi Server (Cloud vs Lokal)

Dokumen ini mencatat daftar aksi di `KomplekRepository` dan UI (`SupabaseRpcGateway`) serta status keterhubungannya ke server Supabase (RPC / PostgREST / Storage).

Tanggal diperbarui: 16 Desember 2026 (tabel 1A dan 1B dari evaluasi 14 Des 2026, migrasi `0001`–`0046`; tabel 1C menambah RPC dari serah terima jabatan dan perbaikan keamanan, migrasi `0078`–`0106` di `main`)

---

## 1. Aksi Yang Sudah Tersimpan di Server (Cloud & Storage)

### 1A. Lewat `KomplekRepository` → `AppSession` → `SupabaseRpcGateway`

| Nama Aksi | Layar / Fitur | Tabel / Bucket Server | RPC / Gateway | Status |
|---|---|---|---|---|
| `setGuardPhoto` | Admin Satpam (P12) & Pos | Bucket `avatars`, `guards.photo_url` | `set_guard_photo` | **Cloud & Storage** |
| `submitComplaint` | Lapor Keluhan (W17/W19) | Bucket `complaints`, `complaints` | `submit_complaint` | **Cloud & Storage** |
| `assignComplaintToGuard` | Keluhan Admin (P19) | `complaints`, `complaint_history` | `assign_complaint` | **Cloud** |
| `completeComplaintTask` | Tugas Satpam (S07) | Bucket `complaints`, `complaints` | `resolve_complaint` | **Cloud & Storage + Offline** |
| `reopenComplaint` | Detail Keluhan (W19) | `complaints`, `complaint_history` | `reopen_complaint` | **Cloud** |
| `submitExtraActivity` | Aktivitas Satpam (S10) | Bucket `patrol-photos`, `extra_activities`, `point_ledger` | `submit_extra_activity_idempotent` | **Cloud & Storage + Offline** |
| `decideExtraActivity` | Penilaian Aktivitas (P14) | `extra_activities`, `point_ledger` | `decide_extra_activity` | **Cloud** |
| `addVehicle` / `removeVehicle` | Profil Rumah (W04/W38) | `vehicles` | `add_vehicle` / `remove_vehicle` | **Cloud** (`0041`) |
| `registerTenantByOwner` | Daftarkan Penyewa (W05) | `registration_requests` | `register_tenant` | **Cloud** (`0042`) |
| `updateHouseStatus` / `mergeHouses` | Detail Rumah (P04) | `houses`, `bills` | `update_house_status`, `merge_houses` | **Cloud** (`0042`) |
| `importHousesFromCsvSetup` | Setup Rumah Excel (P30) | `houses` | `import_houses` | **Cloud** (`0042`) |
| `submitPayment` / `submitBatchPayment` | Bayar Iuran (W07) | Bucket `payment-proofs`, `payments` | `submit_payment_idempotent` | **Cloud & Storage + Offline** |
| `verifyPayment` | Verifikasi Bendahara (P06) | `payments`, `bills` | `verify_payment_atomic` | **Cloud** |
| `recordExpense` | Input Pengeluaran (P16) | Bucket `expense-receipts`, `transactions` | `record_expense_idempotent` | **Cloud & Storage** |
| `triggerEmergency` | Alarm Darurat (W20) | `emergency_alerts` | `trigger_emergency_alert` | **Cloud** |
| `resolveEmergencyIncident` | Penanganan Darurat (S09) | `emergency_alerts` | `resolve_emergency_alert` | **Cloud** |
| `publishAnnouncement` | Pengumuman (P21) | `announcements` | `publish_announcement` | **Cloud** |
| `reviewResidentRegistration` | Pendaftaran Warga (P03) | `registration_requests`, `houses`, `house_members` | `approve_registration` | **Cloud** |
| `capturePatrolPhoto` | Kamera Patroli (S02) | Bucket `patrol-photos`, `patrol_photos` | `submit_patrol_photo_idempotent` | **Cloud & Storage + Offline** |
| `startGuardShift` / `endGuardShift` | Masuk/Keluar Shift (S01) | Bucket `selfies`, `attendance` | `guard_check_in` / `guard_check_out` | **Cloud & Storage** |
| `reportUnauthorizedShiftCheckIn` | Laporan Shift Tidak Sah | `attendance` | `report_unauthorized_shift_check_in` | **Cloud** |
| `recordPayrollPaid` | Gaji Satpam (P12/S16) | `payslips`, `audit_logs` | `record_payroll_paid` | **Cloud** (`0043`) |
| `requestCashAdvance` / `approveCashAdvance` | Kasbon Satpam (S17/P12) | `cash_advances` | `request_cash_advance`, `approve_cash_advance` | **Cloud** (`0043`) |
| `requestLeaveOrSwap` / `claimShiftOffer` / `approveShiftOffer` | Izin & Tawaran Shift (S12/S13/P09) | `leave_requests`, `shift_offers`, `shift_assignments` | `request_leave_or_swap`, `claim_shift_offer_v2`, `approve_shift_offer` | **Cloud** (`0043`) |
| `submitGuardRatings` / `updateCoordinatorRating` / `lockMonthlyGuardRatings` | Rating Satpam (W23/P27) | `ratings`, `configurations` | `submit_guard_ratings`, `update_coordinator_rating`, `lock_monthly_guard_ratings` | **Cloud** (`0043`) |
| `recordCashPaymentByCommittee` | Pembayaran Tunai (P06) | `payments`, `bills`, `transactions` | `record_cash_payment` | **Cloud** (`0044`) |
| `recordOtherIncome` / `createAccountTransfer` / `approveSecondExpense` | Keuangan Lanjutan (P15/P16) | `transactions` | `record_other_income`, `create_account_transfer`, `approve_second_expense` | **Cloud** (`0044`) |
| `submitReconciliation` / `markReconciliationAudited` | Rekonsiliasi Bank (P17) | `reconciliations` | `submit_reconciliation`, `mark_reconciliation_audited` | **Cloud** (`0044`) |
| `closeMonthlyBookAndPublish` / `markReportAudited` | Tutup Buku & Audit (P18) | `published_reports` | `close_monthly_book`, `mark_report_audited` | **Cloud** (`0044`) |
| `submitPaymentDispute` / `submitPatrolDispute` / `decidePatrolDispute` | Sanggahan (W12/S15/P11) | `payment_disputes`, `patrol_disputes` | `submit_payment_dispute`, `submit_patrol_dispute`, `decide_patrol_dispute` | **Cloud** (`0044`) |
| `createAdHocFee` | Iuran Tambahan (P08) | `fee_components`, `fee_rates`, `bills` | `create_ad_hoc_fee` | **Cloud** (`0044`) |
| `updateComplexConfig` / `updateFeatureFlags` / `lockInitialSetupAndOpen` | Pengaturan & Setup (P25) | `configurations` | `update_complex_config`, `lock_initial_setup` | **Cloud** (`0045`) |
| Kartu **Serah terima jabatan** (`CommitteeHandoverBackend`) | Serah Terima (P24) + tawaran di Beranda warga | `committee_handovers`, `committee_handover_accounts` | `list_my_handovers`, `list_handover_candidates`, `initiate_committee_handover_v2`, `respond_committee_handover`, `add_handover_successor_account`, `record_handover_balance_transfer`, `confirm_handover_balance`, `explain_handover_variance`, `complete_committee_handover`, `cancel_committee_handover` | **Cloud** (`0078`). Mode demo hanya contoh: mulai dan batal di HP, langkah lain perlu server. Data diambil saat kartu dibuka, bukan lewat snapshot |
| `toggleWhatsappReminder` / `markAnnouncementRead` / `acknowledgeScheduleChange` / `submitAppFeedback` | Preferensi, Baca, & Feedback | `users`, `announcement_reads`, `shift_assignments`, `app_feedback` | `update_notification_preferences`, `mark_announcement_read`, `acknowledge_schedule_change`, `submit_app_feedback` | **Cloud** (`0045`) |
| `allowGuestVisit` / `markPackagePickedUp` / `createLogbookEntry` | Gerbang, Paket & Mutasi (S10/W01) | `guest_visits`, `packages`, `guard_logbook` | `allow_guest_visit`, `mark_package_picked_up`, `create_logbook_entry` | **Cloud** (`0046`) |
| `recordPaperLogbookFallback` / `markEntrustedHouseChecked` | Buku Kertas & Titip Rumah (P10/S06) | `patrol_rounds`, `house_watch_checks` | `record_paper_logbook_fallback`, `mark_entrusted_checked` | **Cloud & Storage** (`0046`) |

### 1B. Dipanggil Langsung dari UI ke `SupabaseRpcGateway`

| Fitur / Layar | RPC | Catatan |
|---|---|---|
| Onboarding & Undangan (`onboarding_views.dart`, `admin_onboarding_views.dart`, `warga_onboarding_views.dart`) | `create_complex`, `create_complex_with_house`, `create_committee_invite`, `accept_committee_invite_v2`, `preview_invite`, `list_invites`, `revoke_invite`, `rotate_join_code`, `submit_registration_v2`, `resubmit_registration`, `get_my_onboarding_state`, `update_my_profile`, `list_phone_change_requests`, `review_phone_change`, `get_complex_readiness`, `set_setup_item_dismissed`, `mark_resident_link_shared` | **Cloud** |
| Rumah, Iuran & Rekening (`my_house_card.dart`, `admin_residents_billing_views.dart`, `dues_rate_dialogs.dart`, `admin_onboarding_views.dart`) | `set_my_house`, `update_house_details`, `set_fee_rate`, `set_dues_period`, `upsert_bank_account`, `deactivate_bank_account`, `set_opening_balance`, `upsert_complex_link`, `delete_complex_link` | **Cloud** |
| Satpam, Shift & Analitik (`complex_setup_view.dart`, `guard_readiness_actions.dart`, `guard_analytics_view.dart`, `admin_onboarding_views.dart`) | `set_shift_configs`, `publish_shift_schedule`, `add_guard_quick`, `accept_guard_invite`, `reset_guard_pin`, `set_guard_rate`, `assign_shift_guard`, `guard_end_shift`, `upsert_checkpoint`, `deactivate_checkpoint`, `guard_schedule_analytics`, `create_pos_pairing_code`, `pair_pos_device`, `revoke_pos_device` | **Cloud** |
| Sistem & Akun (`admin_governance_setup_views.dart`, `app_session.dart`) | `get_system_capacity_metrics`, `request_account_deletion`, `my_complexes`, `switch_active_complex`, `get_my_session_profile`, `upsert_push_token`, `delete_push_token`, `log_client_error` | **Cloud** |

### 1C. RPC baru untuk serah terima jabatan dan perbaikan keamanan (16 Des 2026)

Semua dipanggil lewat `SupabaseRpcGateway`, kecuali `list_contacts` yang lewat `supabase_data_gateway.dart`.

| Fitur | RPC | Migrasi |
|---|---|---|
| Serah terima jabatan (PR #45) | `initiate_committee_handover_v2`, `respond_committee_handover`, `cancel_committee_handover`, `complete_committee_handover`, `list_my_handovers`, `list_handover_candidates`, `add_handover_successor_account`, `confirm_handover_balance`, `record_handover_balance_transfer`, `explain_handover_variance`, `resign_from_committee` | `0078` |
| Undangan pengurus perlu persetujuan (AB-01) | `list_committee_join_requests`, `decide_committee_join_request` | `0079` |
| Ganti rekening tujuan iuran (AB-02) | `request_bank_account_change`, `decide_bank_account_change`, `cancel_bank_account_change`, `list_bank_account_changes` | `0080` |
| HP Pos perlu persetujuan (AB-11) | `approve_pos_device`, `my_pos_pairing_status`, `pos_pairing_code_status` | `0087` |
| Link satpam dikonfirmasi (AB-14) | `list_guard_link_requests`, `decide_guard_link`, `renew_guard_invite` | `0090` |
| Persetujuan keuangan pengurus inti kedua (AB-26, AB-09) | `list_finance_approvals`, `decide_finance_approval` | `0091`, `0095` |
| Buka batas revisi bukti bayar (AB-08) | `request_payment_revision_reset`, `reset_payment_revision_limit` | `0094` |
| Kontak terbatas (AB-12) | `list_contacts` | `0096` |
| QR pos patroli | `list_checkpoint_qr_codes` | `0098` |
| Pemberhentian pengurus (AB-21) | `request_committee_removal`, `approve_committee_removal`, `cancel_committee_removal`, `list_committee_removal_requests` | `0105` |
| PIN satpam per aksi di HP Pos (AB-27) | `confirm_guard_pin` | `0106` |

PR #55 (belum di-merge) tidak menambah RPC baru yang dipanggil aplikasi. Perubahannya ada di fungsi yang sudah ada: `submit_guard_ratings`, `report_unauthorized_shift_checkin`, `publish_announcement`, `upsert_complex_link`, `upsert_push_token`, dan `decide_finance_approval` (dipakai juga untuk menyetujui pengumuman yang ditahan).

---

## 2. Catatan Cakupan

Seluruh aksi operasional utama pada `KomplekRepository` dan UI kini sudah memiliki jalur RPC ke Supabase (`0001`–`0046`). *(Catatan: `applyRateChangeProposal` memakai `set_fee_rate` yang dipanggil langsung dari dialog UI).*

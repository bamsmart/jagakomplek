# Inventaris Status Sinkronisasi Server (Cloud vs Lokal)

Dokumen ini mencatat daftar aksi di `KomplekRepository` dan UI (`SupabaseRpcGateway`) serta status keterhubungannya ke server Supabase (RPC / PostgREST / Storage).

Tanggal diperbarui: 25 Desember 2026 (tabel 1A dan 1B mencakup migrasi `0001`–`0046`; tabel 1C mencakup serah terima jabatan, seluruh perbaikan keamanan AB-01..AB-31, perapian sinkron/onboarding/FCM, kode unik, ubah nama perumahan, pendaftaran warga, sampai wajah satpam bertugas pada migrasi `0078`–`0143`)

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
| `updateAnnouncement`, `deleteAnnouncement` | Pengumuman (P21) | `announcements` | `update_announcement`, `delete_announcement` (`0139`) | **Cloud** |
| `markAnnouncementRead` | Beranda & Pengumuman warga (W22) | `announcement_reads` | `mark_announcement_read`, `list_announcement_reads` (`0138`) | **Cloud** |
| `reviewResidentRegistration` | Pendaftaran Warga (P03) | `registration_requests`, `houses`, `house_members` | `approve_registration` | **Cloud** |
| `capturePatrolPhoto` | Kamera Patroli (S02) | Bucket `patrol-photos`, `patrol_photos` | `submit_patrol_photo_idempotent` | **Cloud & Storage + Offline** |
| `startGuardShift` / `endGuardShift` | Masuk/Keluar Shift (S01) | Bucket `selfies`, `attendance` | `guard_check_in` / `guard_check_out` | **Cloud & Storage** |
| `reportUnauthorizedShiftCheckIn` | Laporan Shift Tidak Sah | `attendance` | `report_unauthorized_shift_check_in` | **Cloud** |
| `recordPayrollPaid` | Gaji Satpam (P12/S16) | `payslips`, `audit_logs` | `record_payroll_paid` | **Cloud** (`0043`) |
| `requestCashAdvance` / `approveCashAdvance` | Kasbon Satpam (S17/P12) | `cash_advances` | `request_cash_advance`, `approve_cash_advance` | **Cloud** (`0043`) |
| `requestLeaveOrSwap` / `claimShiftOffer` / `approveShiftOffer` | Izin & Tawaran Shift (S12/S13/P09) | `leave_requests`, `shift_offers`, `shift_assignments` | `request_leave_or_swap`, `claim_shift_offer_v2`, `approve_shift_offer` | **Cloud** (`0043`) |
| `submitGuardRatings` / `updateCoordinatorRating` / `lockMonthlyGuardRatings` | Rating Satpam (W23/P27) | `ratings`, `configurations` | `submit_guard_ratings`, `update_coordinator_rating`, `lock_monthly_guard_ratings` | **Cloud** (`0043`) |
| `recordCommitteePayment` / `reverseCommitteePayment` (dan wrapper tunai `recordCashPaymentByCommittee` / `reverseCashPaymentByCommittee`) + `fetchPaymentsForHouse` | Catat Pembayaran Warga — Transfer WA & Tunai (P04 / Keuangan / Verifikasi / W08) | Bucket `payment-proofs`, `payments`, `bills`, `transactions`, `house_credits`, `finance_approvals` | `record_committee_payment`, `reverse_committee_payment`, `record_cash_payment`, `reverse_cash_payment` | **Cloud & Storage** (`0044`, `0064`, `0112`, `0126`) |
| `recordOtherIncome` / `createAccountTransfer` / `approveSecondExpense` | Keuangan Lanjutan (P15/P16) | `transactions` | `record_other_income`, `create_account_transfer`, `approve_second_expense` | **Cloud** (`0044`) |
| `submitReconciliation` / `markReconciliationAudited` | Rekonsiliasi Bank (P17) | `reconciliations` | `submit_reconciliation`, `mark_reconciliation_audited` | **Cloud** (`0044`) |
| `closeMonthlyBookAndPublish` / `markReportAudited` | Tutup Buku & Audit (P18) | `published_reports` | `close_monthly_book`, `mark_report_audited` | **Cloud** (`0044`) |
| `submitPaymentDispute` / `submitPatrolDispute` / `decidePatrolDispute` | Sanggahan (W12/S15/P11) | `payment_disputes`, `patrol_disputes` | `submit_payment_dispute`, `submit_patrol_dispute`, `decide_patrol_dispute` | **Cloud** (`0044`) |
| `createAdHocFee` | Iuran Tambahan (P08) | `fee_components`, `fee_rates`, `bills` | `create_ad_hoc_fee` | **Cloud** (`0044`) |
| `updateComplexConfig` / `updateFeatureFlags` / `lockInitialSetupAndOpen` | Pengaturan & Setup (P25) | `configurations` | `update_complex_config`, `lock_initial_setup` | **Cloud** (`0045`) |
| Kartu **Serah terima jabatan** (`CommitteeHandoverBackend`) | Serah Terima (P24) + tawaran di Beranda warga | `committee_handovers`, `committee_handover_accounts` | `list_my_handovers`, `list_handover_candidates`, `initiate_committee_handover_v2`, `respond_committee_handover`, `add_handover_successor_account`, `record_handover_balance_transfer`, `confirm_handover_balance`, `explain_handover_variance`, `complete_committee_handover`, `cancel_committee_handover` | **Cloud** (`0078`). Mode demo hanya contoh: mulai dan batal di HP, langkah lain perlu server. Data diambil saat kartu dibuka, bukan lewat snapshot |
| `toggleWhatsappReminder` / `markAnnouncementRead` / `acknowledgeScheduleChange` / `submitAppFeedback` | Preferensi, Baca, & Feedback | `users`, `announcement_reads`, `shift_assignments`, `app_feedback` | `update_notification_preferences`, `mark_announcement_read`, `acknowledge_schedule_change`, `submit_app_feedback` | **Cloud** (`0045`) |
| Ubah / Nonaktifkan / Aktifkan lagi / Hapus satpam (`saveGuardProfileEverywhere`, `setGuardActiveEverywhere`, `deleteGuardEverywhere`) | Daftar Satpam (P12) | `users`, `guards`, `complex_invites`, `shift_assignments`, `guard_rates` | `update_guard_profile`, `set_guard_active`, `delete_guard` | **Cloud** (`0128`). Sebelumnya hanya di HP. Nonaktifkan mengosongkan jadwal mulai besok |
| `allowGuestVisit` / `markPackagePickedUp` / `createLogbookEntry` | Gerbang, Paket & Mutasi (S10/W01) | `guest_visits`, `packages`, `guard_logbook` | `allow_guest_visit`, `mark_package_picked_up`, `create_logbook_entry` | **Cloud** (`0046`) |
| `recordPaperLogbookFallback` / `markEntrustedHouseChecked` | Buku Kertas & Titip Rumah (P10/S06) | `patrol_rounds`, `house_watch_checks` | `record_paper_logbook_fallback`, `mark_entrusted_checked` | **Cloud & Storage** (`0046`) |

### 1B. Dipanggil Langsung dari UI ke `SupabaseRpcGateway`

| Fitur / Layar | RPC | Catatan |
|---|---|---|
| Onboarding & Undangan (`onboarding_views.dart`, `admin_onboarding_views.dart`, `warga_onboarding_views.dart`) | `create_complex`, `create_complex_with_house`, `create_committee_invite`, `accept_committee_invite_v2`, `preview_invite`, `list_invites`, `revoke_invite`, `rotate_join_code`, `submit_registration_v2`, `resubmit_registration`, `get_my_onboarding_state`, `update_my_profile`, `list_phone_change_requests`, `review_phone_change`, `get_complex_readiness`, `set_setup_item_dismissed`, `mark_resident_link_shared` | **Cloud** |
| Rumah, Iuran & Rekening (`my_house_card.dart`, `admin_residents_billing_views.dart`, `dues_rate_dialogs.dart`, `admin_onboarding_views.dart`) | `set_my_house`, `update_house_details`, `set_fee_rate`, `set_dues_period`, `upsert_bank_account`, `deactivate_bank_account`, `set_opening_balance`, `upsert_complex_link`, `delete_complex_link` | **Cloud** |
| Satpam, Shift & Analitik (`complex_setup_view.dart`, `guard_readiness_actions.dart`, `guard_analytics_view.dart`, `admin_onboarding_views.dart`) | `set_shift_configs`, `publish_shift_schedule`, `add_guard_quick`, `accept_guard_invite`, `reset_guard_pin`, `set_guard_rate`, `assign_shift_guard`, `guard_end_shift`, `upsert_checkpoint`, `deactivate_checkpoint`, `guard_schedule_analytics`, `create_pos_pairing_code`, `pair_pos_device`, `revoke_pos_device` | **Cloud** |
| Sistem & Akun (`admin_governance_setup_views.dart`, `app_session.dart`) | `get_system_capacity_metrics`, `request_account_deletion`, `my_complexes`, `switch_active_complex`, `get_my_session_profile`, `upsert_push_token`, `delete_push_token`, `log_client_error` | **Cloud** |

### 1C. RPC serah terima jabatan, keamanan, onboarding, & pemantapan (`0078`–`0144`)

Semua dipanggil lewat `SupabaseRpcGateway`, kecuali `list_contacts` dan `list_shared_committee_houses` yang lewat `supabase_data_gateway.dart`.

| Fitur | RPC | Migrasi |
|---|---|---|
| Serah terima jabatan (PR #45) | `initiate_committee_handover_v2`, `respond_committee_handover`, `cancel_committee_handover`, `complete_committee_handover`, `list_my_handovers`, `list_handover_candidates`, `add_handover_successor_account`, `confirm_handover_balance`, `record_handover_balance_transfer`, `explain_handover_variance`, `resign_from_committee` | `0078` |
| Undangan pengurus perlu persetujuan, batal sendiri, & tanpa wajib WA (AB-01) | `list_committee_join_requests`, `decide_committee_join_request`, `cancel_my_committee_join_request` | `0079`, `0118`, `0121`, `0123` |
| Ganti rekening tujuan iuran (AB-02) | `request_bank_account_change`, `decide_bank_account_change`, `cancel_bank_account_change`, `list_bank_account_changes` | `0080` |
| HP Pos perlu persetujuan (AB-11) | `approve_pos_device`, `my_pos_pairing_status`, `pos_pairing_code_status` | `0087` |
| Link satpam dikonfirmasi (AB-14) | `list_guard_link_requests`, `decide_guard_link`, `renew_guard_invite` | `0090` |
| Persetujuan keuangan pengurus inti kedua (AB-26, AB-09, AB-24) | `list_finance_approvals`, `decide_finance_approval` | `0091`, `0095`, `0109`, `0113` |
| Buka batas revisi bukti bayar (AB-08) | `request_payment_revision_reset`, `reset_payment_revision_limit` | `0094` |
| Kontak terbatas berbasis WIB (AB-12) | `list_contacts` | `0096`, `0115` |
| QR pos patroli | `list_checkpoint_qr_codes` | `0098` |
| Pemberhentian pengurus (AB-21) | `request_committee_removal`, `approve_committee_removal`, `cancel_committee_removal`, `list_committee_removal_requests` | `0105` |
| PIN satpam per aksi di HP Pos (AB-27) | `confirm_guard_pin` | `0106`, `0114` |
| Penilaian satpam jendela tgl 20–akhir bulan, "Bukan saya" < 12 jam, pengumuman sensitif, cleanup token push (AB-22..AB-25) | Pembaruan fungsi `submit_guard_ratings`, `report_unauthorized_shift_checkin`, `publish_announcement`, `upsert_complex_link`, `upsert_push_token`, `decide_finance_approval` | `0107`–`0110` |
| Delta sync penuh semua tabel & perbaikan `get_my_onboarding_state` | `get_changes_since`, `get_my_onboarding_state` | `0116`, `0117` |
| Peringatan rumah ganda pengurus | `list_shared_committee_houses` | `0120` |
| Jadwal cron & dispatch FCM idempoten | `app.ensure_cron_schedules` (20 jadwal), trigger `notification_outbox` interaktif | `0122`, `0123`, `0133`, `0141` |
| Kode unik penanda mutasi | `verify_payment_atomic` (`app.verify_payment_atomic_impl`) | `0124` |
| Ubah nama perumahan | `rename_complex` | `0125` |
| Catat iuran oleh pengurus (Transfer WA multi-bulan, Tunai, bukti `payment-proofs`, pembatalan `<24j` & `>24j` AB-26) | `record_committee_payment`, `reverse_committee_payment` (terintegrasi `decide_finance_approval` & kuota pengurus `200/hari`) | `0126` |
| Migrasi komplek lama & tunggakan sebelum aplikasi (ML-01..ML-08) | `set_complex_cutoff_month`, `confirm_no_legacy_arrears`, `upsert_house_legacy_bills`, `batch_save_legacy_arrears`, `exempt_or_adjust_legacy_bill` (setelah kunci masuk `decide_finance_approval` jenis `legacy_bill_adjust`), `submit_legacy_dispute`, `decide_legacy_dispute`, `get_yearly_house_status_matrix`; tabel `legacy_bill_disputes` ikut realtime & delta sync; `lock_initial_setup` menolak bila masih ada sanggahan | `0127` |
| Titik lokasi absen satpam ([use case](usecase/Absen_satpam.md)) | `list_check_in_points`, `save_check_in_point`, `delete_check_in_point`, `check_in_point_status`, `request_check_in_permit`, `list_check_in_permits`, `decide_check_in_permit`, `list_check_in_locations`, `set_check_in_rule` (tombol nyala/mati titik dan selfie); `guard_check_in` menerima `p_accuracy_meters`, `p_is_mock`, `p_location_error` | `0131` |
| Selfie absen bertiket & jam server ([use case](usecase/Absen_satpam.md)) | `begin_check_in_selfie`, `flag_check_in_selfie`; `app.selfie_problem` dan trigger `attendance_consume_selfie` | `0132` |
| Peringatan jadwal satpam habis (3 hari sebelum sampai 2 hari sesudah) | `app.job_remind_schedule_ending` (cron `jk-schedule-ending`, 09.00 WIB) | `0133` |
| Nilai koordinator dan tutup buku aman ditekan bersamaan | `update_coordinator_rating`, `lock_monthly_guard_ratings`, `close_monthly_book`, `app.trg_transactions_book_closed` | `0133` |
| Foto keluhan warga ditutup sampai pengurus menampilkannya | `moderate_complaint_photo`, policy `rls_storage_complaint_photo_*` | `0134` |
| Lapor keluhan, pengirim, atau pengumuman, lalu keputusan pengurus | `submit_content_report`, `list_content_reports`, `decide_content_report`, `restore_complaint` | `0134` |
| Blokir pengirim dan persetujuan syarat penggunaan | `block_complaint_author`, `unblock_user`, `accept_terms`, `get_my_content_safety` | `0134` |
| Tolak atau batalkan pengeluaran yang menunggu persetujuan kedua | `reject_second_expense`; `approve_second_expense` dan `close_monthly_book` mengabaikan yang ditolak | `0137` |
| Pilihan iuran rumah kosong (`exempt`, `security_only`, `full`) | `update_house_details`, `update_house_status` (perlu pengurus kedua), `app.sync_house_future_bills` | `0137` |
| Penyewa yang didaftarkan pemilik sebelum punya akun | `register_tenant`, `approve_registration` | `0137`, `0141` |
| Pendaftaran warga tanpa buntu: status sendiri di undangan, tanda terima, pengingat pengurus inti ([use case](usecase/Onboarding.md)) | `preview_invite` (`my_status`), `get_my_onboarding_state`, `submit_registration_v2`, `set_my_house`, `app.job_remind_pending_registrations` (cron `jk-pending-registrations`, 08.30 WIB) | `0140`, `0141` |
| Pengurus inti mengeluarkan warga dari rumah | `remove_house_member` | `0142` |
| Warga melihat selfie satpam yang sedang bertugas | Policy `rls_storage_on_duty_selfie_read` pada bucket `selfies` | `0143` |
| SOS memanggil petugas dan mengabari warga lain | Trigger `trg_outbox_on_emergency_alert`, tipe push `emergency_neighbor` | `0144` |

---

## 2. Catatan Cakupan & Ketahanan Sinkronisasi

- Seluruh aksi operasional utama pada `KomplekRepository` dan UI kini sudah memiliki jalur RPC ke Supabase (`0001`–`0144`). *(Catatan: `applyRateChangeProposal` memakai `set_fee_rate` yang dipanggil langsung dari dialog UI).*
- **Audit putaran 2 (21 Des 2026):** aksi satpam di atas pindah ke server (`0128`); di mode produksi tanpa koneksi server, layar satpam, jadwal, migrasi tunggakan lama, dan masuk shift menolak dengan `SERVER_NOT_READY` alih-alih menyimpan di HP saja; bukti bayar yang masih antre tetap "menunggu verifikasi" setelah sinkron; foto yang masih antre tidak pernah dibuang saat penyimpanan foto penuh (Android & Web); patch realtime/delta membatalkan pengembalian data optimistik yang lebih lama, dan kegagalan tulis memicu muat ulang penuh.
- **Audit putaran 3 (21 Des 2026):** sisa jalur "simpan di HP saja" di mode produksi tanpa koneksi server ditutup: ubah alamat/status rumah, pengaturan shift (setup awal dan Pengurus), cabut undangan pengurus, ganti kode gabung warga, serta terima undangan pengurus dan satpam kini menolak dengan `SERVER_NOT_READY`. Saat membuat komplek, kegagalan `set_dues_period` (masa iuran < 12 bulan) tidak lagi diabaikan. Tes penjaga `test/data/repository_write_paths_test.dart` (A6) memeriksa setiap fungsi publik `KomplekRepository` yang memanggil `notifyListeners`: harus lewat hook cloud, antrean offline, batas mode demo, atau tercatat sebagai cermin lokal beserta layar yang memanggil RPC-nya.
- **Audit putaran 4 pra-rilis (23 Des 2026, migrasi `0129`):**
  - RPC baru: `decide_payment_dispute`, `reject_cash_advance`, `attach_payment_proofs`, `list_my_guard_ratings`. `submit_reconciliation` menerima `p_photo_path`.
  - Bukti: nota pengeluaran dan foto saldo rekonsiliasi diunggah ke `expense-receipts`; struk ke-2 dan seterusnya masuk antrean (`extraPhotoBlobRefs`) lalu ditempel lewat `attach_payment_proofs`; foto ronde dan foto cek rumah titipan dibaca dari Storage. Server menolak path foto yang tidak pernah diunggah (`INVALID_PHOTO_PATH`).
  - Aktivitas tambahan dan penyelesaian keluhan yang gagal karena sinyal putus otomatis masuk antrean offline, bukan hilang.
  - Izin/tukar jaga, kasbon, penilaian koordinator, catat gaji dibayar, buku ronde kertas, dan sanggahan ronde/pembayaran kini tampil di mode produksi, bukan hanya demo.
  - Tutup buku hanya untuk bulan yang sudah berakhir; kasbon yang disetujui tercatat sebagai uang keluar.
  - Keluhan baru, penugasan, dan pembukaan ulang mengirim notifikasi; keluhan kategori keamanan hanya ditutup pengurus; satpam hanya melihat keluhan yang ditugaskan kepadanya di layar Tugas Keluhan.
  - `job_generate_monthly_bills`: kegagalan satu komplek dicatat `failed` di `job_runs` dan tidak lagi membatalkan tagihan komplek lain.
- **Ketahanan offline & rollback lokal (20 Des 2026):** `LocalSnapshotCache` (`local_snapshot_cache.dart`) kini menyimpan dan memulihkan seluruh slice `RemoteComplexSnapshot` (termasuk komponen/tarif iuran, saldo awal, rekonsiliasi, laporan diterbitkan, tarif/kasbon satpam, aktivitas tambahan, dan buku poin), `OfflineSyncQueue.restore()` terlindung dari race dengan `clear()`, dan seluruh mutasi optimistik cloud pada `KomplekRepository` melakukan rollback berbasis `id` (bukan indeks list) saat RPC gagal.
- **Audit uang (23 Des 2026, migrasi `0130`):**
  - Pemasukan, transfer, pengeluaran, dan iuran yang dicatat pengurus mengunci nomor operasi (`app.lock_operation`), jadi kiriman ulang yang tiba bersamaan tidak tercatat dua kali.
  - Aplikasi mengirim ulang catatan uang dengan nomor operasi yang sama saat sinyal putus, dan meminta konfirmasi bila catatan dengan rekening dan nominal sama baru saja dibuat.
  - Saldo awal berarti saldo hari pengisian: transaksi yang sudah tercatat tidak ditambahkan lagi.
  - Saldo rumah otomatis memotong tagihan yang belum lunas (trigger di `house_credits` dan `bills`), dan ditarik lagi bila pembayarannya dibatalkan.
  - Bukti yang menunggu tetap melunasi tagihan yang sempat kembali `unpaid`; rumah lunas pra-aplikasi tidak ditagih lagi; kasbon butuh rekening dan potongannya dibatasi sisa kasbon.
- **Titik lokasi absen satpam (23 Des 2026, migrasi `0131`):**
  - Opsional. Selama pengurus belum mengatur titik, absen masuk berjalan seperti sebelumnya. Begitu ada satu titik, `guard_check_in` hanya menerima absen di dalam jarak titik itu atau dengan izin sekali pakai dari pengurus.
  - Tabel `app.check_in_points`, `app.check_in_location_checks`, dan `app.check_in_permits` tidak terbuka lewat API tabel dan tidak ikut delta sync; aplikasi membacanya hanya lewat RPC di atas.
  - Aplikasi baru yang tersambung ke server lama jatuh kembali ke `guard_check_in` versi lama, jadi absen tidak berhenti saat migrasi belum dipasang.

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Indonesian (`id`).
class AppLocalizationsId extends AppLocalizations {
  AppLocalizationsId([String locale = 'id']) : super(locale);

  @override
  String get appTitle => 'Jaga Komplek';

  @override
  String get greetingMorning => 'Selamat pagi,';

  @override
  String get greetingAfternoon => 'Selamat siang,';

  @override
  String get greetingEvening => 'Selamat sore,';

  @override
  String get greetingNight => 'Selamat malam,';

  @override
  String get back => 'Kembali';

  @override
  String get cancel => 'Batal';

  @override
  String get close => 'Tutup';

  @override
  String get retry => 'Coba Ulang';

  @override
  String get skip => 'Lewati';

  @override
  String get next => 'Lanjut';

  @override
  String get startNow => 'Mulai Sekarang';

  @override
  String get seeAll => 'Lihat semua';

  @override
  String get exitAppTitle => 'Keluar dari aplikasi?';

  @override
  String get exitAppMessage => 'Yakin mau keluar dari aplikasi Jaga Komplek?';

  @override
  String get exitAppConfirm => 'Ya, keluar';

  @override
  String get offlineModeBanner =>
      'Mode offline · Menampilkan data terakhir tersimpan';

  @override
  String failedQueueBanner(int count) {
    return '$count kiriman offline gagal permanen.';
  }

  @override
  String get updateRequiredTitle => 'Perbarui aplikasi dulu';

  @override
  String get updateRequiredMessage =>
      'Versi di HP ini sudah terlalu lama. Perbarui sekarang supaya data iuran, patroli, dan SOS tetap benar. Data Anda aman.';

  @override
  String get updateRequiredAction => 'Perbarui di Play Store';

  @override
  String get updateRequiredEmergency => 'Darurat? Buka aplikasi dulu';

  @override
  String get updateRequiredStoreFailed =>
      'Play Store tidak bisa dibuka. Alamatnya sudah disalin.';

  @override
  String get languageSectionTitle => 'Bahasa aplikasi';

  @override
  String get languageSectionSubtitle =>
      'Pilih bahasa paling seru & nyaman dibaca (ID, EN, Jawa, Sunda, Betawi).';

  @override
  String get languageChangedId => 'Bahasa diubah ke Bahasa Indonesia';

  @override
  String get languageChangedEn => 'Language switched to English';

  @override
  String get languageChangedJv => 'Basa diganti dadi Basa Jawa — sugeng rawuh!';

  @override
  String get languageChangedSu =>
      'Basa digentos jadi Basa Sunda — wilujeng sumping!';

  @override
  String get languageChangedBew =>
      'Bahase diganti jadi Betawi Jakarte — monggo, Bang/Mpok!';

  @override
  String get themeSectionTitle => 'Tampilan aplikasi';

  @override
  String get themeSectionSubtitle =>
      'Pilih gaya yang paling nyaman dibaca. Hanya di HP ini.';

  @override
  String get introSlide1Badge => '1 · KEAMANAN POS';

  @override
  String get introSlide1Title => 'Patroli Satpam Terpantau Real-Time';

  @override
  String get introSlide1Subtitle =>
      'Foto patroli bertanda GPS & jam asli anti-titip absen, lengkap dengan log tamu dan gerbang.';

  @override
  String get introSlide1Highlight1 =>
      'Selfie masuk shift & proteksi PIN \"Bukan saya\"';

  @override
  String get introSlide1Highlight2 =>
      'Tetap jalan walau sinyal pos hilang (offline-first)';

  @override
  String get introSlide2Badge => '2 · IURAN & KAS';

  @override
  String get introSlide2Title => 'Iuran Tercatat, Arus Kas Transparan';

  @override
  String get introSlide2Subtitle =>
      'Upload banyak struk sekaligus dengan baca otomatis OCR, lengkap dengan grafik deteksi kejanggalan kas.';

  @override
  String get introSlide2Highlight1 =>
      'Bukti bayar & kuitansi digital langsung di HP warga';

  @override
  String get introSlide2Highlight2 =>
      'Pengingat iuran otomatis tiap 12:30 WIB sampai lunas';

  @override
  String get introSlide3Badge => '3 · WARGA TENANG';

  @override
  String get introSlide3Title => 'Tanggap Darurat 1 Ketukan & Info Komplek';

  @override
  String get introSlide3Subtitle =>
      'Panggil satpam jaga seketika saat darurat, pantau pengumuman penting, dan lapor keluhan dengan mudah.';

  @override
  String get introSlide3Highlight1 =>
      'Alarm darurat langsung bunyi di HP Pos & Pengurus';

  @override
  String get introSlide3Highlight2 =>
      'Dirancang super mudah, nyaman dibaca segala usia';

  @override
  String get loginTagline =>
      'Patroli satpam terpantau, iuran tercatat, warga tenang.';

  @override
  String get signInCardTitle => 'Masuk sebagai Warga / Pengurus';

  @override
  String get signInCardSubtitle =>
      'Gunakan akun Google Anda untuk akses cepat tanpa kata sandi tambahan.';

  @override
  String get signInGoogle => 'Lanjutkan dengan Google';

  @override
  String get signingInGoogle => 'Menghubungkan akun Google...';

  @override
  String get emailSignInLink => 'Masuk dengan email';

  @override
  String get emailSignInTitle => 'Masuk dengan email';

  @override
  String get emailSignInBody =>
      'Hanya untuk akun yang dibuatkan pengelola aplikasi. Warga dan pengurus masuk dengan Google.';

  @override
  String get emailSignInEmailLabel => 'Email';

  @override
  String get emailSignInPasswordLabel => 'Kata sandi';

  @override
  String get emailSignInSubmit => 'Masuk';

  @override
  String get emailSignInBusy => 'Menghubungkan akun...';

  @override
  String get emailSignInWrong => 'Email atau kata sandi salah.';

  @override
  String get emailSignInTooMany =>
      'Terlalu banyak percobaan. Tunggu beberapa menit lalu coba lagi.';

  @override
  String get emailSignInDisabled =>
      'Masuk dengan email belum aktif di server. Gunakan akun Google.';

  @override
  String get orGuardDivider => 'atau masuk petugas';

  @override
  String get guardShiftMode => 'Masuk sebagai Satpam (PIN 6 digit)';

  @override
  String get registerHousePill => 'Daftarkan rumah';

  @override
  String get installAppPill => 'Pasang aplikasi';

  @override
  String get firstTimeTitle => 'Baru pertama kali?';

  @override
  String get firstTimeSubtitle =>
      'Pengurus membuat komplek dalam 2 menit. Pengurus lain, satpam, dan warga cukup membuka link undangan.';

  @override
  String get createComplex => 'Buat komplek baru';

  @override
  String get joinComplex => 'Punya link undangan? Gabung';

  @override
  String get demoRoleWarga => 'Warga';

  @override
  String get demoRoleSatpam => 'Satpam';

  @override
  String get demoRolePengurus => 'Pengurus';

  @override
  String get navHome => 'Beranda';

  @override
  String get navBills => 'Tagihan';

  @override
  String get navReport => 'Lapor';

  @override
  String get navMore => 'Lainnya';

  @override
  String get switchToAdmin => 'Panel Pengurus';

  @override
  String get switchToResident => 'Mode Warga';

  @override
  String duesForMonth(String monthLabel) {
    return 'Iuran $monthLabel';
  }

  @override
  String get statusPaid => 'Lunas';

  @override
  String get statusPendingShort => 'Menunggu';

  @override
  String get statusUnpaidShort => 'Belum bayar';

  @override
  String get statusUnpaidTiny => 'Belum';

  @override
  String get heroPaidSubtitle =>
      'Terima kasih sudah menjaga komplek tetap aman & bersih.';

  @override
  String get heroPendingSubtitle =>
      'Bukti transfer Anda sedang dicocokkan dengan mutasi rekening.';

  @override
  String heroUnpaidSubtitle(int unpaidCount) {
    return 'Rumah Anda termasuk $unpaidCount rumah yang belum bayar bulan ini.';
  }

  @override
  String housesPaidProgress(int paidCount, int activeHouseCount) {
    return '$paidCount dari $activeHouseCount rumah lunas';
  }

  @override
  String get payNow => 'Bayar sekarang';

  @override
  String get payShort => 'Bayar';

  @override
  String get viewBillDetails => 'Lihat rincian tagihan';

  @override
  String get quickTileBills => 'Tagihan';

  @override
  String get quickTileReport => 'Lapor';

  @override
  String get quickTileCash => 'Kas';

  @override
  String get quickTileRating => 'Rating';

  @override
  String get quickTileInfo => 'Info';

  @override
  String get scheduleToday => 'Hari ini';

  @override
  String get scheduleTomorrow => 'Besok';

  @override
  String get menuGroupHome => 'Rumah saya';

  @override
  String get menuGroupDues => 'Iuran & kas';

  @override
  String get menuGroupComplex => 'Komplek & satpam';

  @override
  String get guardPointsThisMonth => 'Poin bulan ini';

  @override
  String get guardResidentRating => 'Rating warga';

  @override
  String get guardGroupDuty => 'Tugas jaga';

  @override
  String get guardGroupSchedule => 'Jadwal & izin';

  @override
  String get guardGroupPay => 'Gaji & poin';

  @override
  String get securityCoordinator => 'Koordinator keamanan';

  @override
  String get menuGroupApp => 'Pengaturan & lainnya';

  @override
  String get announcementRead => 'Dibaca';

  @override
  String get announcementNew => 'Baru';

  @override
  String get announcementSensitiveWarning =>
      'Hati-hati: pengumuman ini berisi link atau nomor. Bayar iuran hanya ke rekening yang tertera di halaman pembayaran aplikasi.';

  @override
  String get announcementHeldLabel => 'Menunggu persetujuan pengurus lain';

  @override
  String emergencyIdleLabel(int totalSeconds) {
    return 'DARURAT · tahan $totalSeconds detik';
  }

  @override
  String emergencyTapHint(int totalSeconds) {
    return 'Tahan $totalSeconds detik tanpa dilepas';
  }

  @override
  String emergencyHoldingLabel(int remainingSeconds) {
    return 'Menahan darurat... ($remainingSeconds dtk)';
  }

  @override
  String get kasTitle => 'Kas komplek';

  @override
  String get totalCashNow => 'Total kas komplek saat ini';

  @override
  String get cashInLabel => 'Penerimaan';

  @override
  String get cashOutLabel => 'Pengeluaran';

  @override
  String get cashInShort => 'Masuk';

  @override
  String get cashOutShort => 'Keluar';

  @override
  String get cashBalanceLabel => 'Saldo Kas';

  @override
  String get cashflowChartTitle => 'Grafik Arus Kas & Deteksi Kejanggalan';

  @override
  String get cashflowHealthyBadge => 'Arus Kas Sehat';

  @override
  String cashflowAlertBadge(int count) {
    return '$count Perlu Cek';
  }

  @override
  String get cashflowTapMonthHint =>
      'Ketuk bulan di bawah untuk melihat detail penerimaan, pengeluaran, dan saldo akhir kas.';

  @override
  String cashflowSummaryMonth(String fullMonthName) {
    return 'Ringkasan $fullMonthName';
  }

  @override
  String get adminPanelTitle => 'Panel Pengurus';

  @override
  String get adminVerifyTitle => 'Verifikasi bukti transfer';

  @override
  String get adminVerifySubtitle =>
      'Cocokkan transfer warga dengan mutasi rekening';

  @override
  String get acceptMatchedBtn => 'Terima yang cocok';

  @override
  String get adminSectionActionCenter => 'Perlu tindakan';

  @override
  String get adminSectionHousesResidents => 'Rumah & warga';

  @override
  String get adminSectionDuesMutations => 'Iuran & mutasi';

  @override
  String get adminSectionSchedulePatrol => 'Jadwal & patroli';

  @override
  String get adminSectionFinanceReports => 'Keuangan & laporan';

  @override
  String get adminSectionComplaintsNotices => 'Keluhan & pengumuman';

  @override
  String get adminSectionCommitteeSettings => 'Pengurus & pengaturan';

  @override
  String get adminSectionSystemSetup => 'Sistem & setup';

  @override
  String get billsHouseTitle => 'Tagihan rumah';

  @override
  String get historyBtn => 'Riwayat';

  @override
  String get payDuesTitle => 'Bayar iuran';

  @override
  String get uploadProofTitle => 'Kirim bukti transfer';

  @override
  String get alreadyTransferredBtn => 'Saya sudah transfer, kirim bukti';

  @override
  String get viewDigitalReceiptBtn => 'Lihat kuitansi digital';

  @override
  String get officialReceiptBadge => 'Kuitansi Resmi · Terverifikasi';

  @override
  String get sendProofBtn => 'Kirim bukti';

  @override
  String sendBatchReceiptsBtn(int count) {
    return 'Kirim Paket $count Struk';
  }

  @override
  String get reportComplaintTitle => 'Lapor keluhan';

  @override
  String get complaintsListTitle => 'Keluhan warga';

  @override
  String get reportNewBtn => 'Lapor baru';

  @override
  String get noComplaintsTitle => 'Belum ada keluhan warga';

  @override
  String get createFirstReportBtn => 'Buat laporan pertama';

  @override
  String get submitReportBtn => 'Kirim laporan';

  @override
  String get beforePhotoTitle => 'Foto kondisi sebelum (before)';

  @override
  String get beforePhotoSubtitle =>
      'Foto membantu satpam & pengurus langsung cek lokasi.';

  @override
  String get afterPhotoTitle => 'Foto sesudah (after)';

  @override
  String get afterPhotoSubtitle =>
      'Wajib ambil bukti foto setelah masalah ditangani.';

  @override
  String get sirenActiveBadge => 'SIRINE POS & KOORDINATOR AKTIF';

  @override
  String callGuardPost(String phoneSuffix) {
    return 'Telepon Pos Satpam$phoneSuffix';
  }

  @override
  String get callEmergency112 => 'Telepon 112 (Ambulans / Damkar / Polisi)';

  @override
  String get cancelFalseAlarmBtn => 'Batalkan (salah tekan)';

  @override
  String get infoCctvTitle => 'Info & CCTV komplek';

  @override
  String guardRatingTitle(String period) {
    return 'Rating satpam $period';
  }

  @override
  String noGuardsOnDutyTitle(String period) {
    return 'Belum ada satpam bertugas di $period';
  }

  @override
  String get alreadyRatedNotice =>
      'Rumah Anda sudah mengirim penilaian periode ini';

  @override
  String guardRatingClosedNotice(String startDay, String endDay, String month) {
    return 'Penilaian dibuka tanggal $startDay–$endDay $month';
  }

  @override
  String guardRatingOpenUntil(String endDay, String month) {
    return 'Penilaian dibuka sampai $endDay $month';
  }

  @override
  String guardRatingOpensButton(String startDay, String month) {
    return 'Dibuka tanggal $startDay $month';
  }

  @override
  String get profileMoreTitle => 'Profil & menu lainnya';

  @override
  String get switchToAdminMode => 'Beralih ke Mode Pengurus';

  @override
  String get menuCashAndReports => 'Kas & laporan keuangan komplek';

  @override
  String get menuPaymentHistory => 'Riwayat bayar & kuitansi';

  @override
  String get menuAllHousesStatus => 'Status iuran semua rumah';

  @override
  String menuAllHousesCount(int count) {
    return 'Status iuran $count rumah';
  }

  @override
  String get menuAllAnnouncements => 'Semua pengumuman komplek';

  @override
  String get menuCctvAndContacts => 'CCTV, grup WA & nomor penting';

  @override
  String get menuMonthlyGuardRating => 'Rating satpam bulanan';

  @override
  String get menuRegisterTenant => 'Daftarkan penyewa rumah';

  @override
  String get menuNotificationSettings => 'Pengaturan notifikasi';

  @override
  String get menuReportIssue => 'Laporkan masalah & saran';

  @override
  String get menuInstallGuide => 'Panduan pasang aplikasi ke layar utama';

  @override
  String get menuPrivacyPolicy => 'Kebijakan privasi';

  @override
  String get privacyPolicyCopied =>
      'Alamat kebijakan privasi disalin. Tempel di browser.';

  @override
  String get menuSwitchAccount => 'Ganti akun / keluar';

  @override
  String get allHousesStatusTitle => 'Status iuran semua rumah';

  @override
  String get myHouseTitle => 'Rumah Anda';

  @override
  String get aboutThisPageTitle => 'Tentang halaman ini';

  @override
  String allHousesPrivacyInfo(String house) {
    return 'Hanya menampilkan nomor rumah dan status demi privasi warga. Rumah Anda ($house) ditandai bingkai tebal.';
  }

  @override
  String get registerTenantTitle => 'Daftarkan penyewa';

  @override
  String get notificationSettingsTitle => 'Pengaturan notifikasi';

  @override
  String get installGuideTitle => 'Pasang aplikasi ke layar utama';

  @override
  String get waitingAdminApprovalBadge => 'Menunggu persetujuan pengurus';

  @override
  String get backToLoginDemoBtn => 'Kembali ke Masuk / Uji coba demo';

  @override
  String get paymentHistoryTitle => 'Riwayat pembayaran';

  @override
  String get financeAndSpecialDuesTitle => 'Laporan keuangan & iuran tambahan';

  @override
  String get noMonthlyReportsTitle => 'Belum ada laporan bulanan';

  @override
  String get noSpecialDuesTitle => 'Belum ada iuran tambahan';

  @override
  String get complaintDetailTitle => 'Detail keluhan';

  @override
  String get reopenComplaintBtn => 'Masalah belum tuntas? Buka ulang';

  @override
  String get announcementsTitle => 'Pengumuman komplek';

  @override
  String get activeResidentScoreTitle => 'Skor Warga Aktif';

  @override
  String get feedbackTitle => 'Laporkan masalah & saran';

  @override
  String get sendToDevAndAdminBtn => 'Kirim ke developer & pengurus';

  @override
  String get communityModulesTitle => 'Modul komunitas warga';

  @override
  String get guardPostTitle => 'Pos Satpam';

  @override
  String get noRoundYet => 'Belum ada ronde';

  @override
  String patrolRoundLabel(int roundNumber) {
    return 'Patroli Ronde $roundNumber';
  }

  @override
  String get notCheckedInShift => 'Belum masuk shift';

  @override
  String get notOnDuty => 'Tidak bertugas';

  @override
  String get noCheckpointsYet => 'Belum ada pos patroli';

  @override
  String get askAdminAddCheckpoint =>
      'Minta pengurus menambahkan titik pos terlebih dahulu';

  @override
  String photoCheckpointBtn(String checkpointName) {
    return 'Foto $checkpointName';
  }

  @override
  String roundCompleteLabel(String roundLabel) {
    return '$roundLabel lengkap';
  }

  @override
  String get guardMenuShiftSchedule => 'Jadwal shift & tawaran ganti';

  @override
  String get guardMenuPatrolHistory => 'Riwayat patroli & sanggahan';

  @override
  String get guardMenuEntrustedHouses => 'Rumah titipan (rahasia pos)';

  @override
  String get guardMenuComplaints => 'Tugas keluhan warga';

  @override
  String get guardMenuExtraActivity => 'Lapor aktivitas tambahan (+5 poin)';

  @override
  String get guardMenuShiftSwap => 'Tukar shift / Ajukan izin';

  @override
  String get guardMenuPayslip => 'Slip gaji bulanan';

  @override
  String get guardMenuCashAdvance => 'Ajukan kasbon';

  @override
  String get guardMenuEmergency => 'Penanganan darurat pos';

  @override
  String get guardMenuRules => 'Aturan tugas & poin satpam';

  @override
  String get guardSwitchAccountBtn => 'Ganti akun / keluar pos';

  @override
  String get guardEndShiftConfirmTitle => 'Akhiri shift?';

  @override
  String get fieldGuardMonthlySalary => 'Gaji pokok per bulan';

  @override
  String patrolCameraTitle(String checkpointName) {
    return 'Kamera Patroli · $checkpointName';
  }

  @override
  String get extraActivityTitle => 'Lapor aktivitas tambahan';

  @override
  String get shiftSwapTitle => 'Tukar shift / Ajukan izin';

  @override
  String get payslipTitle => 'Slip gaji bulanan';

  @override
  String get gateAndLogbookTitle => 'Pos gerbang & buku mutasi';

  @override
  String get pointsAndRatingTitle => 'Poin & rating bulan ini';

  @override
  String get cashAdvanceTitle => 'Ajukan kasbon';

  @override
  String get guardRulesTitle => 'Aturan tugas & poin satpam';

  @override
  String get submitRequestBtn => 'Kirim pengajuan';

  @override
  String get submitCashAdvanceBtn => 'Kirim pengajuan kasbon';

  @override
  String get saveToLogbookBtn => 'Simpan ke buku mutasi';

  @override
  String get notMeLockPinBtn => 'Bukan saya (Kunci PIN)';

  @override
  String get takeThisShiftBtn => 'Ambil shift ini';

  @override
  String get markHandledAndLogBtn => 'Tandai selesai ditangani & catat mutasi';

  @override
  String get activeEmergencyAlarmBadge => 'ALARM DARURAT AKTIF';

  @override
  String get noActiveEmergencyLabel =>
      'Tidak ada panggilan darurat aktif saat ini';

  @override
  String get noActiveComplaintsTask => 'Tidak ada tugas keluhan aktif';

  @override
  String get proportionalBaseSalary => 'Gaji pokok proporsional';

  @override
  String get patrolDeduction => 'Potongan patroli';

  @override
  String get netTakeHomePay => 'Total diterima bersih';

  @override
  String get adminShiftPatrolApprovalTitle =>
      'Persetujuan pengganti shift & patroli ditandai';

  @override
  String get adminDualApprovalExpenseTitle =>
      'Pengeluaran butuh persetujuan pengurus kedua (>Rp1 jt)';

  @override
  String get adminTotalCash => 'Total kas';

  @override
  String adminPendingTransfers(int count) {
    return '$count bukti transfer';
  }

  @override
  String adminUnpaidCount(int count) {
    return '$count belum bayar';
  }

  @override
  String get createComplexTitle => 'Buat komplek baru';

  @override
  String get joinByInviteTitle => 'Gabung lewat undangan';

  @override
  String get securityCategory => 'Keamanan';

  @override
  String get cleaningCategory => 'Kebersihan';

  @override
  String get committeeInviteBadge => 'Undangan pengurus';

  @override
  String get guardPersonalPhoneBadge => 'HP pribadi satpam';

  @override
  String get pinLabel => 'PIN';

  @override
  String get repeatPinLabel => 'Ulangi PIN';

  @override
  String get savePinBtn => 'Simpan PIN';

  @override
  String onboardingStepProgress(int current, int total) {
    return 'Langkah $current dari $total';
  }

  @override
  String valRequired(String fieldName) {
    return '$fieldName wajib diisi.';
  }

  @override
  String get valTextUnclear =>
      'Laporan belum bisa dipahami. Tulis masalah dan tempatnya, misalnya: Lampu jalan mati di depan blok B.';

  @override
  String valMinChars(String fieldName, int minLength) {
    return '$fieldName minimal $minLength karakter.';
  }

  @override
  String valMaxChars(String fieldName, int maxLength) {
    return '$fieldName maksimal $maxLength karakter.';
  }

  @override
  String valPhoneChars(String fieldName) {
    return '$fieldName hanya boleh berisi angka, spasi, +, atau tanda hubung.';
  }

  @override
  String valPhoneInvalid(String fieldName) {
    return 'Format $fieldName tidak valid (gunakan 08... atau +628..., 10–14 digit).';
  }

  @override
  String valEmailInvalid(String fieldName) {
    return 'Format $fieldName tidak valid (contoh: nama@email.com).';
  }

  @override
  String valNameNeedLetter(String fieldName) {
    return '$fieldName harus mengandung huruf.';
  }

  @override
  String valNameChars(String fieldName) {
    return '$fieldName hanya boleh berisi huruf, spasi, titik, koma, atau tanda petik.';
  }

  @override
  String get valPlateRequired => 'Nomor polisi wajib diisi.';

  @override
  String get valPlateInvalid =>
      'Format nomor polisi tidak valid (contoh: B 1234 ABC).';

  @override
  String get valPinRequired => 'PIN 6 digit wajib diisi.';

  @override
  String get valPinSixDigits => 'PIN harus 6 digit angka.';

  @override
  String valAmountTooBig(String fieldName, String maxFormatted) {
    return '$fieldName terlalu besar (maksimal $maxFormatted).';
  }

  @override
  String valAmountInvalid(String fieldName) {
    return '$fieldName harus berupa angka yang valid.';
  }

  @override
  String valAmountPositive(String fieldName) {
    return '$fieldName harus lebih dari Rp0.';
  }

  @override
  String valAmountMin(String fieldName, String minFormatted) {
    return '$fieldName minimal $minFormatted.';
  }

  @override
  String valAmountMax(String fieldName, String maxFormatted) {
    return '$fieldName maksimal $maxFormatted.';
  }

  @override
  String get valComplexNameMin => 'Nama komplek minimal 3 huruf.';

  @override
  String get valFillBlock => 'Isi blok';

  @override
  String get valHouseNumberHint => 'Contoh 12 atau 12A';

  @override
  String get valEnterDigits => 'Isi angka';

  @override
  String get valAtLeastOneFee => 'Isi minimal satu iuran bulanan.';

  @override
  String get valPinMismatch => 'PIN dan ulangi PIN belum sama.';

  @override
  String get pickFromContactsTooltip => 'Pilih dari Kontak HP';

  @override
  String get photoZoomViewLabel => 'Lihat';

  @override
  String get createComplexHeadline => 'Cukup isi ini, sisanya bisa nanti';

  @override
  String get createComplexSubtitle =>
      'Anda menjadi Ketua. Isi rumah Anda dan rekening tujuan transfer. Titik patroli, jadwal satpam, dan aturan lain bisa dilengkapi nanti.';

  @override
  String get fieldComplexName => 'Nama komplek';

  @override
  String get hintComplexName => 'Contoh: Perumahan Griya Asri';

  @override
  String get fieldYourName => 'Nama Anda';

  @override
  String get hintGoogleAccountName => 'Sesuai akun Google';

  @override
  String get helperFounderHouse =>
      'Rumah Anda sendiri. Pengurus juga warga dan ikut bayar iuran.';

  @override
  String get sectionMonthlyDuesPerHouse => 'Iuran per rumah per bulan';

  @override
  String get helperFirstBillNextMonth =>
      'Tagihan pertama terbit bulan ini (bulan berjalan). Isi 0 kalau tidak ada.';

  @override
  String get btnCreatingComplex => 'Membuat komplek...';

  @override
  String get btnCreateComplex => 'Buat komplek';

  @override
  String get fieldBlock => 'Blok';

  @override
  String get hintBlock => 'A';

  @override
  String get fieldHouseNumber => 'Nomor rumah';

  @override
  String get hintHouseNumber => '12';

  @override
  String get joinCodeHeadline => 'Tempel link atau ketik kode';

  @override
  String get joinCodeSubtitle =>
      'Link dikirim pengurus lewat WhatsApp. Warga juga bisa memindai poster QR di pos.';

  @override
  String get fieldInviteLinkOrCode => 'Link atau kode undangan';

  @override
  String get hintInviteCode => 'Contoh: K7MP4QRA';

  @override
  String get fieldWhatsappOptional => 'Nomor WhatsApp (opsional)';

  @override
  String btnJoinAsPosition(String position) {
    return 'Gabung sebagai $position';
  }

  @override
  String get fieldPosQrCode => 'Kode QR HP pos (8 karakter)';

  @override
  String get hintEnterSixDigitPin => 'Masukkan 6 digit PIN';

  @override
  String get fieldComplexCode => 'Kode komplek';

  @override
  String get hintComplexCode => 'Contoh: MELATI';

  @override
  String get fieldFullNameKtp => 'Nama lengkap sesuai KTP';

  @override
  String get hintPersonNameExample => 'Contoh: Hendro Kusuma';

  @override
  String get fieldActiveWhatsapp => 'Nomor WhatsApp aktif';

  @override
  String get hintPhoneExample => 'Contoh: 0812-8899-8737';

  @override
  String get fieldActiveEmailOptional => 'Email aktif (opsional)';

  @override
  String get hintEmailExample => 'nama@email.com';

  @override
  String get fieldTenantName => 'Nama penyewa';

  @override
  String get hintTenantName => 'Contoh: Mas Rizky';

  @override
  String get fieldTenantPhone => 'Nomor HP / WhatsApp penyewa';

  @override
  String get fieldTenantEmailOptional => 'Email penyewa (opsional)';

  @override
  String get hintTenantEmail => 'penyewa@email.com';

  @override
  String get fieldReceiptAmount => 'Nominal struk ini';

  @override
  String get fieldNoteOptional => 'Catatan (opsional)';

  @override
  String get hintPayNextMonth => 'Misal: bayar sekalian bulan depan';

  @override
  String get fieldDescribeComplaint => 'Ceritakan keluhan';

  @override
  String get hintDescribeComplaint =>
      'Contoh: Lampu jalan dekat blok B mati sejak kemarin malam';

  @override
  String get fieldFeedbackOptional => 'Masukan atau apresiasi (opsional)';

  @override
  String guardCommentLabel(String name) {
    return 'Komentar untuk $name (opsional)';
  }

  @override
  String get guardCommentHint => 'Contoh: ramah, sigap bantu buka portal';

  @override
  String get fieldLicensePlate => 'Nomor polisi';

  @override
  String get hintLicensePlate => 'Contoh: B 1026 EZP';

  @override
  String get fieldVehicleTypeNote => 'Jenis / warna kendaraan (opsional)';

  @override
  String hintSearchHouse(String exampleHouse) {
    return 'Cari nomor rumah (mis. $exampleHouse)…';
  }

  @override
  String get fieldExplainProof => 'Jelaskan bukti Anda';

  @override
  String get hintExplainProof =>
      'Contoh: Sudah transfer dari BCA a.n. Budi tanggal 5';

  @override
  String get fieldDescribeIssueOrFeedback => 'Ceritakan kendala atau masukan';

  @override
  String get hintAppFeedbackExample =>
      'Contoh: Tombol bayar sudah mudah digunakan';

  @override
  String get fieldShortNotes => 'Keterangan singkat';

  @override
  String get hintGateBulbExample => 'Contoh: Ganti bohlam gerbang sisi selatan';

  @override
  String get fieldRequestReason => 'Alasan pengajuan';

  @override
  String get hintFamilyEventExample => 'Contoh: Acara keluarga di luar kota';

  @override
  String get fieldAddLogbookNote => 'Tambah catatan jaga';

  @override
  String get hintLogbookExample =>
      'Contoh: Portal gerbang lancar, HT & senter lengkap';

  @override
  String get fieldCoordinatorExplanation =>
      'Penjelasan singkat untuk koordinator';

  @override
  String get hintRainHelpExample =>
      'Contoh: Hujan deras dan membantu warga kunci gerbang';

  @override
  String get fieldConditionNote => 'Catatan kondisi';

  @override
  String get hintHouseConditionExample =>
      'Contoh: Pagar terkunci rapat, lampu teras menyala';

  @override
  String get fieldResolutionNote => 'Catatan penyelesaian';

  @override
  String get hintLampFixedExample =>
      'Contoh: Lampu sudah diganti dan menyala normal';

  @override
  String get fieldFieldHandlingNote => 'Catatan penanganan di lapangan';

  @override
  String get hintAmbulanceCoordExample =>
      'Contoh: Sudah koordinasi ambulans & keluarga';

  @override
  String get fieldCashAdvanceAmount => 'Jumlah kasbon';

  @override
  String get hintCashAdvanceAmount => 'Contoh: 500.000';

  @override
  String get fieldCashAdvancePurpose => 'Keperluan';

  @override
  String get hintCashAdvancePurpose => 'Contoh: Biaya sekolah anak';

  @override
  String get fieldFromAccount => 'Dari rekening';

  @override
  String get fieldToAccount => 'Ke rekening';

  @override
  String get fieldDestinationAccount => 'Rekening tujuan';

  @override
  String get fieldSelectAccount => 'Pilih rekening';

  @override
  String get fieldCategory => 'Kategori';

  @override
  String get fieldAmount => 'Nominal';

  @override
  String get hintAmountLarge => 'Contoh: 1.250.000';

  @override
  String get hintAmountMedium => 'Contoh: 250.000';

  @override
  String get hintAmountMillion => 'Contoh: 1.000.000';

  @override
  String get fieldDescription => 'Keterangan';

  @override
  String get hintPortalRepair => 'Contoh: Perbaikan palang portal gerbang';

  @override
  String get fieldNote => 'Catatan';

  @override
  String get fieldBankOrCashBalance => 'Saldo mutasi bank / hitung fisik';

  @override
  String get fieldDiscrepancyNote => 'Catatan selisih (bila ada)';

  @override
  String get fieldSelectGuard => 'Pilih satpam';

  @override
  String get fieldInstructionForGuard => 'Arahan untuk satpam';

  @override
  String get hintFixedNormal => 'Contoh: Sudah diperbaiki dan berfungsi normal';

  @override
  String get fieldAnnouncementTitle => 'Judul pengumuman';

  @override
  String get fieldAnnouncementBody => 'Isi pengumuman';

  @override
  String get fieldPosition => 'Jabatan';

  @override
  String get fieldSuccessorAdminName => 'Nama pengurus penerus';

  @override
  String get fieldBalanceVerificationNote =>
      'Catatan verifikasi saldo / selisih';

  @override
  String get hintCsvHouses => 'A,15,Gang Melati';

  @override
  String get fieldFullName => 'Nama lengkap';

  @override
  String get hintGuardName => 'Contoh: Pak Agus';

  @override
  String get fieldPhoneNumber => 'Nomor HP';

  @override
  String get fieldGuardName => 'Nama satpam';

  @override
  String get fieldGuardWhatsappOptional => 'Nomor WA satpam (opsional)';

  @override
  String get fieldCheckpointName => 'Nama titik';

  @override
  String get hintCheckpointName => 'Contoh: Gang Mawar';

  @override
  String get fieldBankName => 'Nama bank';

  @override
  String get hintBankName => 'Contoh: BCA';

  @override
  String get fieldAccountNumber => 'Nomor rekening';

  @override
  String get fieldAccountHolder => 'Atas nama';

  @override
  String get fieldMergePrimaryHouse => 'Gabung ke rumah utama (2 kavling = 1)';

  @override
  String get fieldSearchHouseOrResident => 'Cari nomor rumah atau nama warga';

  @override
  String get fieldNewMonthlyRate => 'Tarif baru per bulan';

  @override
  String get hintNewMonthlyRate => 'Contoh: 120.000';

  @override
  String get fieldDuesName => 'Nama iuran';

  @override
  String get fieldMonthlyAmountPerHouse => 'Nominal per rumah per bulan';

  @override
  String get hintSpecialDuesAmount => 'Contoh: 50.000';

  @override
  String get fieldPasteBankCsv => 'Tempel CSV / mutasi rekening BCA';

  @override
  String get fieldAdditionalNoteOptional => 'Catatan tambahan (opsional)';

  @override
  String get hintUniqueCodeShortfall => 'Contoh: Kurang kode unik Rp12';

  @override
  String get takeFacePhotoTitle => 'Ambil foto wajah';

  @override
  String get takeFacePhotoSubtitle =>
      'Wajah menghadap kamera, tanpa topi/masker';

  @override
  String get pickFromGalleryTitle => 'Pilih dari galeri';

  @override
  String get guardCheckInTitle => 'Masuk shift satpam';

  @override
  String get dialogRecordExpenseTitle => 'Catat pengeluaran';

  @override
  String get dialogRecordOtherIncomeTitle => 'Catat pemasukan lain';

  @override
  String get dialogAccountTransferTitle => 'Transfer antar rekening';

  @override
  String get dialogReconcileBalanceTitle => 'Rekonsiliasi saldo';

  @override
  String get dialogAssignToGuardTitle => 'Tugaskan ke satpam';

  @override
  String get markImportantAnnouncement => 'Tandai pengumuman penting';

  @override
  String get flagCommunityVoting => 'Kegiatan & Voting warga';

  @override
  String get flagGateGuestbook => 'Buku tamu di pos gerbang';

  @override
  String get flagEntrustedHouses => 'Titip Rumah';

  @override
  String get flagNeighborHelp => 'Tolong-menolong & Pinjam Barang';

  @override
  String get flagResidentDirectory => 'Usaha Warga (Direktori)';

  @override
  String get flagGangCompetition => 'Lomba Gang & Hadiah Warga Teraktif';

  @override
  String get flagNightWatchNews => 'Ronda Warga & Kabar Warga';

  @override
  String get flagCommitteeAppreciation =>
      'Apresiasi Pengurus (Warga ke Pengurus)';

  @override
  String get dialogAddGuardTitle => 'Tambah satpam';

  @override
  String get dialogCreateSpecialDuesTitle => 'Buat iuran tambahan';

  @override
  String get dialogDuesPeriodTitle => 'Perpanjang masa berlaku iuran';

  @override
  String get dialogRegistrationRejectedTitle => 'Pendaftaran ditolak';

  @override
  String get adminAuditLogTitle => 'Log Audit Pengurus';

  @override
  String get dialogNotYouCheckInTitle => 'Bukan Anda yang masuk shift?';

  @override
  String get cashAdvanceShortTitle => 'Kasbon';

  @override
  String get dialogAddVehicleTitle => 'Tambah kendaraan rumah';

  @override
  String get dialogDeleteAccountTitle => 'Hapus akun & data pribadi?';

  @override
  String get registerHouseTitle => 'Daftarkan rumah Anda';

  @override
  String get waitingApprovalTitle => 'Menunggu persetujuan';

  @override
  String get fieldOpeningAccount => 'Rekening';

  @override
  String get fieldOpeningAmount => 'Saldo (Rp)';

  @override
  String get hintOpeningAmount => 'Contoh: 2500000';

  @override
  String get openingEstimatedTitle => 'Masih perkiraan';

  @override
  String get fieldLinkTitle => 'Judul';

  @override
  String get fieldEmergencyContactName => 'Nama kontak darurat';

  @override
  String get fieldEmergencyContactPhone => 'Nomor kontak darurat';

  @override
  String get profileWaReminderTitle => 'Pengingat iuran lewat WhatsApp';

  @override
  String get profileWaReminderSubtitle => 'Dikirim menjelang jatuh tempo.';

  @override
  String get profileCompletionTitle => 'Lengkapi data diri';

  @override
  String get removeReasonLabel => 'Alasan';

  @override
  String get rejectReasonLabel => 'Alasan penolakan';

  @override
  String get rotateCodeDialogTitle => 'Ganti kode komplek?';

  @override
  String get complexSetupTitle => 'Persiapan komplek';

  @override
  String get payMonthsLabel => 'Pilih jumlah bulan';

  @override
  String payMonthsChip(int count) {
    return '$count bln';
  }

  @override
  String payMonthsNotIssued(int count) {
    return 'Baru $count bulan tagihan yang terbit; bulan berikutnya belum bisa dibayar di muka.';
  }

  @override
  String payMonthsPending(String months) {
    return '$months sedang diverifikasi bendahara.';
  }

  @override
  String get payBankLabel => 'Rekening tujuan komplek';

  @override
  String get payExactNominalLabel => 'Transfer persis nominal ini';

  @override
  String get payCopyBtn => 'Salin';

  @override
  String payAccountCopied(String bank) {
    return 'Nomor rekening $bank disalin.';
  }

  @override
  String get payCopyAccountTooltip => 'Salin nomor rekening';

  @override
  String payCopied(String amount) {
    return 'Nominal $amount disalin.';
  }

  @override
  String payDestination(String bank, String holder) {
    return 'Tujuan: $bank a.n. $holder';
  }

  @override
  String payUniqueCode(String code) {
    return 'Kode unik +Rp$code';
  }

  @override
  String payCreditApplied(String amount) {
    return 'Sudah dipotong saldo titipan $amount';
  }

  @override
  String get payProofTitle => 'Bukti transfer & nominal';

  @override
  String get payNeedsAction => 'Perlu aksi Anda';

  @override
  String get payGalleryBtn => 'Galeri';

  @override
  String get payCameraBtn => 'Kamera';

  @override
  String get payManyBtn => 'Banyak';

  @override
  String payManyCount(int count) {
    return '+ ($count/10)';
  }

  @override
  String get payScanning => 'Memindai teks bukti transfer...';

  @override
  String get payNoProofYet => 'Belum ada bukti transfer, ketuk Galeri/Kamera';

  @override
  String get payProofAttached => 'Bukti terlampir';

  @override
  String get payProofView => 'Lihat';

  @override
  String get payOcrUnread =>
      'Nominal belum terbaca otomatis, isi jumlah di bawah';

  @override
  String payOcrDetails(String amount, String date, String ref, String status) {
    return '$amount · $date · Ref $ref · $status';
  }

  @override
  String get payOcrStatusSucceeded => 'Berhasil';

  @override
  String get payOcrStatusInProgress => 'Dalam proses';

  @override
  String get payOcrStatusFailed => 'Gagal';

  @override
  String get payOcrStatusManual => 'Perlu cek manual';

  @override
  String get payDateUnread => 'Tanggal tidak terbaca';

  @override
  String get payRemoveProof => 'Hapus bukti';

  @override
  String get payRescanOcr => 'Pindai ulang';

  @override
  String payProofLabel(String house) {
    return 'Bukti transfer $house';
  }

  @override
  String payProofAmountSubtitle(String amount) {
    return 'Jumlah $amount';
  }

  @override
  String get payAmountLabel => 'Jumlah yang ditransfer *';

  @override
  String payMinAmount(String amount) {
    return 'Min. $amount';
  }

  @override
  String get payNoteHint =>
      'Catatan (opsional, mis. sudah termasuk kebersihan)';

  @override
  String get paySubmitBtn => 'Kirim bukti bayar';

  @override
  String payHintNoProofNoAmount(String amount) {
    return 'Lampirkan bukti transfer dan isi jumlah minimal $amount.';
  }

  @override
  String get payHintNoProof =>
      'Lampirkan bukti transfer (Galeri atau Kamera) terlebih dahulu.';

  @override
  String get payHintOcrFailed =>
      'Struk menunjukkan transfer GAGAL. Lampirkan bukti transfer yang berhasil.';

  @override
  String get payHintBatchMissing =>
      'Isi nominal di setiap struk terlebih dahulu.';

  @override
  String payHintBatchBelowMin(String amount) {
    return 'Total semua struk minimal $amount sesuai total tagihan.';
  }

  @override
  String payHintBelowMin(String amount) {
    return 'Jumlah transfer minimal $amount sesuai total tagihan. Transfer lebih dari sekali? Pakai \"Banyak\".';
  }

  @override
  String get payWarnReused =>
      'Foto bukti ini pernah dikirim sebelumnya. Pastikan bukan struk lama; bendahara akan memeriksanya.';

  @override
  String get payWarnInProgress =>
      'Struk berstatus \"Dalam proses\". Pastikan transfer sudah berhasil sebelum mengirim.';

  @override
  String payWarnOcrMismatch(String amount) {
    return 'Nominal di struk ($amount) berbeda dengan yang Anda isi. Bendahara akan mencocokkan manual.';
  }

  @override
  String payWarnNoUniqueCode(String code) {
    return 'Tanpa kode unik +Rp$code, bendahara mencocokkan transfer secara manual sehingga verifikasi bisa lebih lama.';
  }

  @override
  String payWarnDateFuture(String date) {
    return 'Tanggal struk ($date) ada di masa depan. Pastikan foto yang benar; bendahara akan memeriksanya.';
  }

  @override
  String payWarnDateOld(String date, String month) {
    return 'Tanggal struk ($date) jauh sebelum tagihan $month. Pastikan bukan struk lama; bendahara akan memeriksanya.';
  }

  @override
  String payWarnOtherAccount(String account) {
    return 'Struk sepertinya ke rekening $account, bukan rekening yang dipilih.';
  }

  @override
  String paySwitchAccountBtn(String account) {
    return 'Pilih $account';
  }

  @override
  String payOverpaid(String amount) {
    return 'Kelebihan $amount masuk saldo titipan rumah setelah diverifikasi.';
  }

  @override
  String get payOverpayTitle => 'Jumlah transfer jauh di atas tagihan';

  @override
  String payOverpayBody(String amount, String bill) {
    return 'Anda mengisi $amount, sedangkan tagihan $bill. Kalau benar, kelebihannya masuk saldo titipan rumah setelah diverifikasi bendahara.';
  }

  @override
  String get payOverpayFix => 'Perbaiki jumlah';

  @override
  String get payOverpayConfirm => 'Ya, benar';

  @override
  String get paySubmitted =>
      'Bukti terkirim! Status tagihan menunggu verifikasi.';

  @override
  String get paySubmittedOffline =>
      'Bukti tersimpan di HP dan akan dikirim otomatis saat online.';

  @override
  String get payNoAccount =>
      'Rekening tujuan transfer belum diisi pengurus. Sementara ini iuran dibayar tunai ke pengurus dan dicatat di aplikasi.';

  @override
  String get payNothingDue => 'Tidak ada tagihan yang perlu dibayar saat ini.';

  @override
  String payNothingDuePending(String note) {
    return 'Tidak ada tagihan lain yang perlu dibayar. $note';
  }

  @override
  String payCoveredByCredit(String months, String amount) {
    return 'Tagihan $months sudah tertutup saldo titipan rumah ($amount). Tidak perlu transfer.';
  }

  @override
  String payBatchTotal(int count) {
    return 'Jumlah yang ditransfer ($count struk)';
  }

  @override
  String payBatchMinMet(String amount) {
    return 'Min. $amount terpenuhi';
  }

  @override
  String payBatchShort(String amount) {
    return 'Kurang $amount dari tagihan';
  }

  @override
  String payBatchReceiptTitle(int index, String date, String status) {
    return 'Struk #$index · $date · $status';
  }

  @override
  String get payBatchDateAuto => 'Tanggal otomatis';

  @override
  String payBatchOcrAmount(String amount) {
    return 'OCR: $amount';
  }

  @override
  String get payBatchOcrUnread => 'Nominal tidak terbaca · isi manual';

  @override
  String get payBatchRemove => 'Hapus struk';

  @override
  String payDuplicatesSkipped(int count) {
    return '$count foto duplikat dilewati otomatis.';
  }

  @override
  String get unsyncedQueueLogoutTitle => 'Ada data belum terkirim';

  @override
  String unsyncedQueueLogoutBody(int count) {
    return 'Masih ada $count data offline yang belum terkirim ke server. Data itu tetap disimpan di HP ini dan terkirim otomatis saat Anda masuk lagi dengan akun yang sama. Akun lain tidak bisa melihat atau mengirimnya. Kalau tidak masuk lagi dalam 30 hari, data itu dihapus.';
  }

  @override
  String get unsyncedQueueLogoutConfirm => 'Tetap keluar';

  @override
  String get fieldHouseWatchSelectHouse => 'Pilih rumah';

  @override
  String get fieldHouseWatchEmergencyContactOptional =>
      'Kontak darurat (opsional)';

  @override
  String get hintHouseWatchEmergencyContact =>
      'Contoh: 0812xxxx atau keluarga di blok sebelah';

  @override
  String get fieldHouseWatchNotesOptional => 'Catatan untuk satpam (opsional)';

  @override
  String get hintHouseWatchNotes =>
      'Contoh: lampu teras otomatis nyala, kunci dititip kerabat';

  @override
  String get fieldGuardPinOptional =>
      'PIN 6 angka (opsional — kosongkan untuk acak otomatis)';

  @override
  String get hintGuardPinExample => 'Contoh: 739204';

  @override
  String get fieldGuardNewPinSixDigits => 'PIN baru 6 angka';

  @override
  String get adminAddGuardTitle => 'Tambah satpam';

  @override
  String get adminPosQrTitle => 'Buat QR HP Pos';

  @override
  String get adminPublishScheduleTitle => 'Terbitkan jadwal shift';

  @override
  String get cancelRegistrationBtn => 'Batalkan pendaftaran';

  @override
  String get cancelRegistrationConfirmTitle => 'Batalkan pendaftaran rumah?';

  @override
  String get cancelRegistrationConfirmBody =>
      'Pengajuan rumah Anda akan dibatalkan sehingga Anda dapat mendaftar di komplek lain atau memulai ulang.';

  @override
  String get cancelRegistrationConfirmAction => 'Ya, batalkan';

  @override
  String get cancellingRegistrationLabel => 'Membatalkan...';

  @override
  String get editShortLabel => 'Ubah';

  @override
  String get addShortLabel => 'Tambah';

  @override
  String registeredVehiclesCount(int count) {
    return 'Kendaraan terdaftar ($count)';
  }

  @override
  String get uniqueCodeLabel => 'Kode unik';

  @override
  String pointsOutOfMax(int points, int max) {
    return '$points / $max poin';
  }

  @override
  String get fieldVehicleType => 'Jenis kendaraan';

  @override
  String get vehicleTypeCar => 'Mobil';

  @override
  String get vehicleTypeMotorcycle => 'Motor';

  @override
  String get fieldVehicleBrandModel => 'Merek / model';

  @override
  String get hintVehicleBrandModel => 'Contoh: Avanza, Beat';

  @override
  String get dialogRemoveVehicleTitle => 'Hapus kendaraan?';

  @override
  String dialogRemoveVehicleBody(String plate, String model) {
    return 'Hapus $plate ($model) dari daftar kendaraan rumah Anda?';
  }

  @override
  String get vehicleRemovedSuccess => 'Kendaraan dihapus.';

  @override
  String get saveShortLabel => 'Simpan';

  @override
  String get deleteShortLabel => 'Hapus';

  @override
  String get caTitle => 'Akses pengurus';

  @override
  String get caInfo =>
      'Semua pengurus bisa mengatur semua fitur. Pengeluaran besar tetap perlu persetujuan pengurus kedua, dan tidak ada yang menyetujui pembayaran rumahnya sendiri.';

  @override
  String get caCanManage => 'Bisa mengatur semua fitur';

  @override
  String get caReadOnly => 'Baca saja';

  @override
  String get caYou => 'Anda';

  @override
  String get caAuditorToggle => 'Pemeriksa kas ikut mengatur';

  @override
  String get caAuditorToggleHelp =>
      'Kalau mati, pemeriksa kas hanya bisa melihat dan menandai pemeriksaan laporan.';

  @override
  String get caAuditorOn => 'Pemeriksa kas sekarang bisa mengatur semua fitur.';

  @override
  String get caAuditorOff => 'Pemeriksa kas kembali baca saja.';

  @override
  String get caRemoveAction => 'Berhentikan';

  @override
  String caRemoveTitle(String name) {
    return 'Berhentikan $name?';
  }

  @override
  String caRemoveBody(String name) {
    return 'Usulan ini perlu disetujui pengurus lain dalam 7 hari. Setelah disetujui, akses pengurus $name langsung berhenti.';
  }

  @override
  String get caReasonLabel => 'Alasan';

  @override
  String get caReasonHint => 'Contoh: tidak aktif tiga bulan';

  @override
  String get caReasonTooShort => 'Tulis alasan minimal 5 huruf.';

  @override
  String get caSendProposal => 'Kirim usulan';

  @override
  String get caProposalSent =>
      'Usulan dikirim. Menunggu persetujuan pengurus lain.';

  @override
  String get caResignAction => 'Mundur dari pengurus';

  @override
  String get caResignTitle => 'Mundur dari pengurus?';

  @override
  String get caResignBody =>
      'Akses pengurus Anda berhenti hari ini. Data yang sudah Anda catat tetap tersimpan.';

  @override
  String get caResignConfirm => 'Ya, mundur';

  @override
  String get caResignDone => 'Anda sudah mundur dari pengurus.';

  @override
  String get caPendingTitle => 'Usulan menunggu persetujuan';

  @override
  String caPendingItem(String requester, String target, String reason) {
    return '$requester mengusulkan memberhentikan $target: $reason';
  }

  @override
  String get caApprove => 'Setujui';

  @override
  String get caCancelProposal => 'Batalkan';

  @override
  String get caApproved => 'Pemberhentian disetujui.';

  @override
  String get caCancelled => 'Usulan dibatalkan.';

  @override
  String get caDemoOnly =>
      'Di mode demo, pemberhentian dan mundur tidak dijalankan.';

  @override
  String get caLoadFailed => 'Daftar pengurus belum bisa dimuat.';

  @override
  String get caRetry => 'Coba lagi';

  @override
  String caApprovalProgress(int count, int required) {
    return 'Sudah $count dari $required persetujuan.';
  }

  @override
  String caEffectiveAt(String time) {
    return 'Berlaku $time kecuali dibatalkan ketua.';
  }

  @override
  String get caApprovalRecorded => 'Persetujuan Anda dicatat.';

  @override
  String get caKeepRoleAction => 'Batalkan dengan alasan';

  @override
  String get caKeepRoleTitle => 'Batalkan pemberhentian Anda?';

  @override
  String get caKeepRoleBody =>
      'Tulis alasannya. Alasan ini dikirim ke semua warga.';

  @override
  String get caKeepRoleSend => 'Batalkan pemberhentian';

  @override
  String get hwResultSafe => 'Aman';

  @override
  String get hwResultIssue => 'Ada kejanggalan';

  @override
  String get hwIssueNoteLabel => 'Apa yang janggal?';

  @override
  String get hwIssueNoteHint => 'Contoh: pintu samping terbuka';

  @override
  String get hwIssueNoteTooShort => 'Tulis apa yang janggal, minimal 5 huruf.';

  @override
  String get hwPhotoOptional => 'Foto kondisi rumah (boleh dilewati)';

  @override
  String get hwSaveCheck => 'Simpan cek';

  @override
  String hwSavedSafe(String house) {
    return 'Rumah $house tercatat aman.';
  }

  @override
  String hwSavedIssue(String house) {
    return 'Kejanggalan di rumah $house tercatat. Penghuni dan pengurus sudah dikabari.';
  }

  @override
  String get hwContactTitle => 'Kontak darurat';

  @override
  String hwContactBody(String contact) {
    return 'Hubungi $contact kalau perlu bantuan penghuni.';
  }

  @override
  String get hwContactEmpty =>
      'Penghuni tidak meninggalkan kontak darurat. Hubungi pengurus.';

  @override
  String get hwContactFailed =>
      'Kontak darurat belum bisa dibuka. Hubungi pengurus.';

  @override
  String hwLastIssue(String note) {
    return 'Kejanggalan terakhir: $note';
  }

  @override
  String get pdTitle => 'HP Pos terpasang';

  @override
  String get pdLimitNote => 'Maksimal 5 HP Pos aktif per komplek.';

  @override
  String get pdEmpty => 'Belum ada HP Pos terpasang.';

  @override
  String get pdActive => 'Aktif';

  @override
  String get pdRevoked => 'Dicabut';

  @override
  String pdLastSeen(String when) {
    return 'Terakhir aktif $when';
  }

  @override
  String pdPairedBy(String name) {
    return 'Dipasang oleh $name';
  }

  @override
  String get pdRename => 'Ganti nama';

  @override
  String get pdRevoke => 'Cabut';

  @override
  String pdRevokeTitle(String label) {
    return 'Cabut $label?';
  }

  @override
  String get pdRevokeBody =>
      'HP ini langsung keluar dari mode Pos. Untuk memakainya lagi, pasang ulang dengan QR baru.';

  @override
  String get pdRenameLabel => 'Nama HP Pos';

  @override
  String get pdRenameHint => 'Contoh: Pos Gerbang Utara';

  @override
  String get pdLabelInvalid => 'Nama HP Pos 2 sampai 40 huruf.';

  @override
  String get pdSave => 'Simpan';

  @override
  String get pdRenamed => 'Nama HP Pos disimpan.';

  @override
  String get pdRevokedDone => 'HP Pos dicabut.';

  @override
  String get pdDemoOnly => 'Di mode demo, daftar HP Pos tidak tersedia.';

  @override
  String get pdLoadFailed => 'Daftar HP Pos belum bisa dimuat.';

  @override
  String get cwDraftRestored => 'Isian Anda yang tadi sudah dipulihkan.';

  @override
  String get cwStartOver => 'Mulai dari awal';

  @override
  String get cashAmountReceivedLabel => 'Nominal diterima';

  @override
  String get cashReceiverLabel => 'Penerima uang';

  @override
  String get cashNotesOptionalLabel => 'Catatan (opsional)';

  @override
  String get voidReasonLabel => 'Alasan pembatalan';

  @override
  String get hintBankCsvExample => 'Contoh: 200012;TRSF CR BUDI A12';

  @override
  String get hintSpecialDuesName => 'Contoh: Perbaikan jalan gang';

  @override
  String get hoTitle => 'Serah terima jabatan';

  @override
  String get hoInfo =>
      'Serahkan jabatan ke warga lain. Penerus menerima dulu, lalu saldo dipindah dan dicocokkan sebelum jabatan berpindah.';

  @override
  String get hoDemoNote =>
      'Mode demo: penerus menerima dan saldo dipindah hanya di aplikasi sungguhan.';

  @override
  String hoHandOverRole(String role) {
    return 'Serahkan $role';
  }

  @override
  String get hoEmpty => 'Belum ada serah terima.';

  @override
  String get hoLoadFailed => 'Serah terima belum bisa dimuat.';

  @override
  String get hoPickInfo =>
      'Pilih warga penerus. Ia perlu menerima dalam 7 hari.';

  @override
  String get hoSearchHint => 'Cari nama atau rumah';

  @override
  String get hoNoCandidates => 'Tidak ada warga yang bisa dipilih.';

  @override
  String get hoAuditorConflict =>
      'Pengurus pengelola tidak bisa jadi pemeriksa kas';

  @override
  String get hoWillEndAuditor =>
      'Jabatan pemeriksa kasnya berakhir bila menerima';

  @override
  String get hoNoteLabel => 'Catatan untuk penerus (boleh kosong)';

  @override
  String get hoSend => 'Kirim permintaan';

  @override
  String hoSent(String name) {
    return 'Permintaan dikirim ke $name. Berlaku 7 hari.';
  }

  @override
  String get hoOfferHeader => 'Tawaran jabatan pengurus';

  @override
  String hoOfferTitle(String from, String role) {
    return '$from ingin menyerahkan jabatan $role kepada Anda.';
  }

  @override
  String hoFromTo(String role, String from, String to) {
    return '$role: $from ke $to';
  }

  @override
  String hoNote(String note) {
    return 'Catatan: $note';
  }

  @override
  String hoReason(String reason) {
    return 'Alasan: $reason';
  }

  @override
  String hoExpires(String date) {
    return 'Berlaku sampai $date';
  }

  @override
  String get hoReportTitle => 'Laporan serah terima';

  @override
  String hoReportBalance(String amount) {
    return 'Saldo di aplikasi: $amount';
  }

  @override
  String hoReportPendingPayments(int count) {
    return '$count pembayaran warga belum diverifikasi';
  }

  @override
  String hoReportPendingExpenses(int count) {
    return '$count pengeluaran menunggu persetujuan';
  }

  @override
  String hoReportCashAdvances(int count) {
    return '$count kasbon belum selesai';
  }

  @override
  String hoReportComplaints(int count) {
    return '$count keluhan yang ditugaskan masih terbuka';
  }

  @override
  String hoReportArrears(int count) {
    return '$count rumah menunggak';
  }

  @override
  String get hoAccept => 'Terima';

  @override
  String get hoReject => 'Tolak';

  @override
  String get hoRejectTitle => 'Tolak tawaran jabatan?';

  @override
  String get hoReasonLabel => 'Alasan (boleh kosong)';

  @override
  String get hoAccepted =>
      'Anda menerima. Berikutnya saldo dipindah dan dicocokkan.';

  @override
  String get hoAcceptedDone => 'Jabatan sudah berpindah ke Anda.';

  @override
  String get hoRejected => 'Tawaran ditolak.';

  @override
  String get hoCancel => 'Batalkan';

  @override
  String get hoCancelTitle => 'Batalkan serah terima?';

  @override
  String get hoCancelled => 'Serah terima dibatalkan.';

  @override
  String get hoAddAccount => 'Daftarkan rekening penerima';

  @override
  String get hoBankName => 'Nama bank';

  @override
  String get hoAccountNumber => 'Nomor rekening';

  @override
  String get hoHolderName => 'Nama pemilik rekening';

  @override
  String get hoAccountAdded => 'Rekening penerima tercatat.';

  @override
  String get hoNeedsAccount =>
      'Penerus perlu mendaftarkan rekening penerima sebelum saldo bank dipindah.';

  @override
  String hoLineApp(String label, String amount) {
    return '$label: saldo aplikasi $amount';
  }

  @override
  String hoLineRecorded(String amount) {
    return 'Dicatat dipindah $amount';
  }

  @override
  String hoLineConfirmed(String amount) {
    return 'Diterima penerus $amount';
  }

  @override
  String hoLineVariance(String amount) {
    return 'Selisih $amount';
  }

  @override
  String get hoRecordTransfer => 'Catat pemindahan';

  @override
  String hoRecordTitle(String label) {
    return 'Pindahkan saldo $label';
  }

  @override
  String get hoCashInfo =>
      'Kas tunai diserahkan langsung. Foto berita acara hitung kas.';

  @override
  String get hoBankInfo =>
      'Transfer ke rekening penerus, lalu foto bukti transfernya.';

  @override
  String get hoToAccount => 'Ke rekening penerus';

  @override
  String get hoAmountLabel => 'Jumlah dipindah (Rp)';

  @override
  String hoAmountMax(String amount) {
    return 'Paling banyak $amount';
  }

  @override
  String get hoProofTitle => 'Foto bukti';

  @override
  String get hoRecorded => 'Pemindahan dicatat. Menunggu konfirmasi penerus.';

  @override
  String get hoConfirm => 'Konfirmasi diterima';

  @override
  String hoConfirmTitle(String label) {
    return 'Berapa yang Anda terima di $label?';
  }

  @override
  String get hoReceivedLabel => 'Jumlah diterima (Rp)';

  @override
  String get hoReceivedHelp =>
      'Isi sesuai mutasi rekening atau uang yang Anda hitung.';

  @override
  String get hoConfirmed => 'Saldo dikonfirmasi.';

  @override
  String get hoExplain => 'Jelaskan selisih';

  @override
  String get hoExplainTitle => 'Jelaskan selisih saldo';

  @override
  String get hoExplainLabel => 'Penjelasan';

  @override
  String get hoExplained => 'Penjelasan tersimpan.';

  @override
  String get hoMinFive => 'Minimal 5 huruf';

  @override
  String get hoSave => 'Simpan';

  @override
  String get hoComplete => 'Selesaikan serah terima';

  @override
  String hoCompleteBody(String role, String name) {
    return 'Jabatan $role dan rekeningnya berpindah ke $name. Akses pengurus lama untuk jabatan ini berakhir.';
  }

  @override
  String get hoCompleted => 'Serah terima selesai.';

  @override
  String get hoStatusWaitingSuccessor => 'Menunggu penerus';

  @override
  String get hoStatusRejected => 'Ditolak';

  @override
  String get hoStatusAccepted => 'Diterima';

  @override
  String get hoStatusWaitingBalance => 'Pindah saldo';

  @override
  String get hoStatusWaitingConfirm => 'Konfirmasi saldo';

  @override
  String get hoStatusWaitingExplanation => 'Selisih perlu dijelaskan';

  @override
  String get hoStatusReady => 'Siap diselesaikan';

  @override
  String get hoStatusDone => 'Selesai';

  @override
  String get hoStatusDoneForced => 'Selesai paksa';

  @override
  String get hoStatusCancelled => 'Dibatalkan';

  @override
  String get hoStatusExpired => 'Kedaluwarsa';

  @override
  String get invitePhoneLabel => 'Nomor WhatsApp calon pengurus';

  @override
  String get invitePhoneHint => '0812 3456 7890';

  @override
  String get inviteApprovalNote =>
      'Link berlaku 10 menit dan hanya bisa dipakai sekali. Setelah orangnya membuka link, Anda tinggal menekan Setujui.';

  @override
  String get invitePhoneRequired =>
      'Nomor WhatsApp belum benar. Contoh: 0812 3456 7890.';

  @override
  String get inviteSendWhatsApp => 'Kirim lewat WhatsApp';

  @override
  String inviteSentTo(String phone, String time) {
    return 'Link terkirim ke $phone. Berlaku sampai pukul $time.';
  }

  @override
  String get inviteExpiredResend =>
      'Link sudah lewat 10 menit. Kirim ulang kalau orangnya belum sempat membuka.';

  @override
  String get inviteResend => 'Kirim ulang';

  @override
  String get inviteOtherNumber => 'Undang nomor lain';

  @override
  String get joinRequestsTitle => 'Menunggu persetujuan Anda';

  @override
  String get joinRequestsHint =>
      'Setujui hanya kalau Anda kenal orang ini. Sebelum disetujui, dia belum punya akses pengurus.';

  @override
  String joinRequestWants(String name, String role) {
    return '$name ingin jadi $role';
  }

  @override
  String get joinRequestApprove => 'Setujui';

  @override
  String get joinRequestReject => 'Tolak';

  @override
  String joinRequestApproved(String name) {
    return '$name sekarang pengurus.';
  }

  @override
  String joinRequestRejected(String name) {
    return 'Permintaan $name ditolak.';
  }

  @override
  String get joinWaitingTitle => 'Menunggu persetujuan';

  @override
  String get joinWaitingBody =>
      'Pengurus yang mengundang sudah diberi tahu. Setelah disetujui, Anda bisa langsung masuk sebagai pengurus.';

  @override
  String get joinWaitingCheck => 'Muat ulang & cek status';

  @override
  String get joinWaitingStill => 'Belum disetujui. Coba lagi sebentar lagi.';

  @override
  String get inviteCopiedPasteWa => 'Disalin. Tempel di WhatsApp.';

  @override
  String get bankChangeListTitle => 'Perubahan rekening';

  @override
  String bankChangeRequestedBy(String name) {
    return 'Diajukan $name';
  }

  @override
  String get bankChangeWaitingOther =>
      'Menunggu persetujuan pengurus inti lain.';

  @override
  String bankChangeEffectiveAt(String time) {
    return 'Berlaku mulai $time.';
  }

  @override
  String get bankChangeApprove => 'Setujui';

  @override
  String get bankChangeReject => 'Tolak';

  @override
  String get bankChangeCancel => 'Batalkan';

  @override
  String get bankChangeSavedPending =>
      'Perubahan rekening dikirim. Rekening lama tetap dipakai sampai pengurus inti lain menyetujui, lalu ada masa tunggu 24 jam.';

  @override
  String get bankChangeSavedApproved =>
      'Rekening baru berlaku 24 jam lagi. Semua warga sudah diberi tahu.';

  @override
  String get bankChangeApproved =>
      'Disetujui. Rekening baru berlaku 24 jam lagi dan semua warga diberi tahu.';

  @override
  String get bankChangeRejected => 'Perubahan rekening ditolak.';

  @override
  String get bankChangeCancelled => 'Perubahan rekening dibatalkan.';

  @override
  String get posWaitingApprovalTitle => 'Menunggu persetujuan pengurus';

  @override
  String get posWaitingApprovalBody =>
      'Minta pengurus menekan \"Setujui HP ini\" di layar QR-nya.';

  @override
  String get posPairingRejected =>
      'Pengurus menolak HP ini. Minta QR baru bila ini memang HP pos.';

  @override
  String get posPairingTimedOut =>
      'Waktu persetujuan habis. Pindai QR baru dari HP pengurus.';

  @override
  String get posQrPrivacyHint => 'Jangan tampilkan QR di depan orang lain.';

  @override
  String get posScannedTitle => 'Ada HP yang memindai QR ini';

  @override
  String posScannedBody(String label, String time) {
    return '$label, dipindai pukul $time. Setujui hanya bila HP itu ada di depan Anda.';
  }

  @override
  String get posApproveButton => 'Setujui HP ini';

  @override
  String get posRejectButton => 'Tolak';

  @override
  String get posApprovedMessage =>
      'HP pos aktif. Satpam sudah bisa masuk shift dari HP itu.';

  @override
  String get posRejectedMessage => 'HP itu ditolak dan tidak bisa dipakai.';

  @override
  String get posQrExpiredMessage => 'QR sudah tidak berlaku. Buat QR baru.';

  @override
  String get joinWaitingGuardBody =>
      'Pengurus sudah diberi tahu. Setelah mereka mengonfirmasi HP ini, Anda bisa langsung masuk shift.';

  @override
  String get guardLinkRequestsTitle => 'HP satpam menunggu konfirmasi';

  @override
  String get guardLinkRequestsHint =>
      'Konfirmasi hanya bila Anda yakin ini HP satpam tersebut.';

  @override
  String guardLinkRequestWho(String name) {
    return '$name membuka link satpam';
  }

  @override
  String get guardLinkConfirm => 'Benar, ini HP-nya';

  @override
  String get guardLinkReject => 'Bukan';

  @override
  String guardLinkConfirmed(String name) {
    return 'HP $name sudah dikonfirmasi.';
  }

  @override
  String guardLinkRejected(String name) {
    return 'Link $name dibatalkan. Buat link baru bila perlu.';
  }

  @override
  String get guardNewLinkButton => 'Link baru';

  @override
  String guardNewLinkTitle(String name) {
    return 'Link baru untuk $name';
  }

  @override
  String get guardLinkScanHint =>
      'Sebaiknya buka link ini langsung di HP satpam, jangan kirim lewat grup. Berlaku 24 jam, dan pengurus perlu mengonfirmasi HP-nya.';

  @override
  String guardShareLinkTo(String name) {
    return 'Kirim link ke WA $name';
  }

  @override
  String guardLinkMessage(String name, String link) {
    return 'Halo $name, ini tautan masuk Jaga Komplek untuk Anda. Pasang aplikasinya lalu buka tautan ini untuk membuat PIN sendiri: $link (berlaku 24 jam).';
  }

  @override
  String get guardLinkNeedsConnection =>
      'Perlu internet untuk membuat link baru. Coba lagi saat sinyal ada.';

  @override
  String get financeApprovalsTitle => 'Perlu persetujuan pengurus';

  @override
  String get financeApprovalsHint =>
      'Perubahan ini baru berlaku setelah disetujui pengurus lain.';

  @override
  String financeApprovalFrom(String name) {
    return 'Diajukan $name';
  }

  @override
  String get financeApprovalWaitingOther =>
      'Menunggu persetujuan pengurus lain';

  @override
  String financeApprovalWriteoff(String amount) {
    return 'Hapus juga tagihan lama rumah ini ($amount)';
  }

  @override
  String get financeApprovalApprove => 'Setujui';

  @override
  String get financeApprovalReject => 'Tolak';

  @override
  String get financeApprovalApproved => 'Disetujui. Perubahan sudah berlaku.';

  @override
  String get financeApprovalRejected => 'Permintaan ditolak.';

  @override
  String get duplicateProofTitle => 'Bukti mirip bukti lama';

  @override
  String get duplicateProofHint =>
      'Cocokkan dengan mutasi rekening. Kalau memang transfer berbeda, tulis alasannya lalu setujui.';

  @override
  String get duplicateProofViewOld => 'Lihat bukti lama';

  @override
  String duplicateProofOldTitle(String house) {
    return 'Bukti lama · Rumah $house';
  }

  @override
  String get duplicateProofReasonLabel => 'Alasan tetap disetujui';

  @override
  String get duplicateProofApprove => 'Tetap setujui';

  @override
  String get payRevisionLimitHint =>
      'Bukti untuk bulan ini sudah 3 kali ditolak. Minta pengurus membuka lagi supaya bisa kirim ulang.';

  @override
  String payRevisionSenders(String names) {
    return 'Bukti sebelumnya dikirim oleh $names.';
  }

  @override
  String get payRevisionAskReset => 'Minta dibuka';

  @override
  String get payRevisionAskSent =>
      'Permintaan terkirim. Pengurus akan memeriksa dulu.';

  @override
  String get payRevisionAskPending =>
      'Permintaan sudah terkirim sebelumnya. Tunggu pengurus ya.';

  @override
  String get payRevisionAskOffline =>
      'Hubungi bendahara atau ketua untuk membuka batas.';

  @override
  String regEmailLine(String email) {
    return 'Akun Google: $email';
  }

  @override
  String regAttemptCount(int count) {
    return 'Akun ini sudah mendaftar $count kali dalam 30 hari.';
  }

  @override
  String get regOwnerConflictWarning =>
      'Rumah ini sudah punya pemilik terdaftar, dan pemiliknya sudah diberi tahu. Pastikan dulu orangnya benar. Persetujuan perlu dua pengurus.';

  @override
  String get qrScanTitle => 'Scan QR pos';

  @override
  String get qrScanHint =>
      'Arahkan kamera ke stiker QR di pos. Kalau HP minta izin kamera, pilih Izinkan.';

  @override
  String get qrScanTypeCode => 'Ketik kode';

  @override
  String get qrScanCameraError =>
      'Kamera tidak bisa dibuka. Izinkan kamera di pengaturan HP, atau ketik kode di bawah QR.';

  @override
  String get qrManualTitle => 'Ketik kode di bawah QR';

  @override
  String get qrManualHint => 'Contoh: 3FA9-0C1B';

  @override
  String get qrManualInvalid =>
      'Kode berisi 8 huruf atau angka, sama seperti di stiker.';

  @override
  String get qrManualUse => 'Pakai kode';

  @override
  String patrolQrNeeded(String name) {
    return 'Scan stiker QR di $name dulu, lalu ambil foto.';
  }

  @override
  String get patrolQrScanButton => 'Scan QR pos';

  @override
  String patrolQrReady(String name) {
    return 'QR $name terbaca. Silakan ambil foto.';
  }

  @override
  String patrolQrCodeReady(String name) {
    return 'Kode $name dicatat. Silakan ambil foto.';
  }

  @override
  String get patrolQrUnknown =>
      'QR tidak dikenali. Coba scan lagi atau ketik kode di bawah QR.';

  @override
  String get patrolQrOtherComplex => 'QR ini bukan untuk pos di komplek ini.';

  @override
  String get patrolQrRescan => 'Scan ulang';

  @override
  String get flagQrCheckpoint => 'Wajib scan QR di pos patroli';

  @override
  String get flagQrCheckpointHint =>
      'Satpam scan stiker QR di tiap pos sebelum foto. Tempel stikernya dulu.';

  @override
  String get qrStickersButton => 'Lihat QR pos untuk dicetak';

  @override
  String get qrStickersTitle => 'QR pos patroli';

  @override
  String get qrStickersIntro =>
      'Cetak atau foto layar tiap QR, lalu tempel di posnya. Kode di bawah QR dipakai kalau kamera satpam tidak bisa membaca stiker.';

  @override
  String get qrStickersEmpty => 'Belum ada pos patroli. Tambahkan pos dulu.';

  @override
  String qrStickersBackupCode(String code) {
    return 'Kode cadangan: $code';
  }

  @override
  String get qrStickersLoadError =>
      'QR pos belum bisa dimuat. Cek internet lalu coba lagi.';

  @override
  String get qrStickersDemo =>
      'Ini contoh. QR asli muncul setelah komplek tersambung ke server.';

  @override
  String get qrTurnOnTitle => 'Wajibkan scan QR?';

  @override
  String get qrTurnOnBody =>
      'Setelah dinyalakan, satpam tidak bisa foto patroli di pos tanpa scan QR. Pastikan stiker QR sudah tertempel di semua pos.';

  @override
  String get qrTurnOnConfirm => 'Nyalakan';

  @override
  String get qrTurnOnSeeStickers => 'Lihat QR dulu';

  @override
  String guardPinConfirmTitle(String name) {
    return 'PIN $name';
  }

  @override
  String get guardPinConfirmBody =>
      'Ketik PIN satpam ini. Di HP Pos, PIN memastikan pengajuan dan akhir shift hanya dilakukan oleh satpam itu sendiri.';

  @override
  String get guardPinConfirmAction => 'Lanjut';

  @override
  String joinRequestsLoadFailed(String message) {
    return 'Ada orang yang menunggu persetujuan, tapi daftarnya belum bisa dimuat. $message';
  }

  @override
  String get joinRequestsRetry => 'Muat ulang';

  @override
  String joinRequestHouseConflict(String text) {
    return 'Peringatan: $text Satu rumah hanya boleh satu pengurus.';
  }

  @override
  String get houseHasCommitteeTitle => 'Rumah ini sudah punya pengurus';

  @override
  String get houseHasCommitteeOk => 'Mengerti';

  @override
  String inviteRowWaiting(String name) {
    return '$name membuka link. Menunggu persetujuan pengurus.';
  }

  @override
  String inviteRowJoined(String name) {
    return 'Sudah bergabung: $name';
  }

  @override
  String get inviteRowRejected => 'Ditolak';

  @override
  String get inviteRowExpired => 'Tidak diputuskan 24 jam, permintaan ditutup';

  @override
  String get inviteRowCancelled => 'Dibatalkan oleh orangnya';

  @override
  String get joinWaitingAuto => 'Layar ini memeriksa sendiri setiap 10 detik.';

  @override
  String get joinCancelRequest => 'Batalkan permintaan';

  @override
  String get joinCancelConfirmTitle => 'Batalkan permintaan?';

  @override
  String get joinCancelConfirmBody =>
      'Pengurus tidak bisa lagi menyetujui permintaan ini. Kalau ingin bergabung lagi, Anda perlu link baru.';

  @override
  String get joinCancelKeep => 'Tetap menunggu';

  @override
  String get joinCancelConfirm => 'Batalkan';

  @override
  String get joinCancelledMessage =>
      'Permintaan Anda sudah dibatalkan. Minta link baru ke pengurus kalau ingin bergabung lagi.';

  @override
  String auditModule(String module) {
    String _temp0 = intl.Intl.selectLogic(module, {
      'houses': 'Rumah',
      'payments': 'Pembayaran',
      'transactions': 'Kas',
      'finance': 'Keuangan',
      'billing': 'Tagihan',
      'committee': 'Pengurus',
      'pengurus': 'Pengurus',
      'approvals': 'Persetujuan',
      'privacy': 'Privasi',
      'privasi': 'Privasi',
      'satpam': 'Satpam',
      'guards': 'Satpam',
      'payroll': 'Gaji',
      'schedule': 'Jadwal',
      'schedules': 'Jadwal',
      'patrol': 'Patroli',
      'setup': 'Pengaturan',
      'config': 'Pengaturan',
      'vehicles': 'Kendaraan',
      'pos_devices': 'HP Pos',
      'complaints': 'Keluhan',
      'announcements': 'Pengumuman',
      'house_watch': 'Titip rumah',
      'house_watches': 'Titip rumah',
      'residents': 'Warga',
      'ratings': 'Penilaian',
      'emergency': 'Darurat',
      'links': 'Tautan',
      'other': 'Lainnya',
    });
    return '$_temp0';
  }

  @override
  String auditField(String field) {
    String _temp0 = intl.Intl.selectLogic(field, {
      'block': 'Blok',
      'number': 'Nomor',
      'status': 'Status',
      'gang': 'Gang',
      'amount_idr': 'Jumlah',
      'role': 'Jabatan',
      'target_phone': 'No. HP',
      'phone': 'No. HP',
      'full_name': 'Nama',
      'name': 'Nama',
      'note': 'Catatan',
      'reason': 'Alasan',
      'description': 'Keterangan',
      'category': 'Kategori',
      'tx_type': 'Jenis',
      'tx_date': 'Tanggal',
      'heir_process': 'Proses waris',
      'agreement_note': 'Catatan kesepakatan',
      'is_active': 'Aktif',
      'expires_at': 'Berlaku sampai',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String auditValue(String value) {
    String _temp0 = intl.Intl.selectLogic(value, {
      'occupied': 'Dihuni',
      'rented': 'Disewa',
      'vacant': 'Kosong',
      'pending': 'Menunggu',
      'approved': 'Disetujui',
      'rejected': 'Ditolak',
      'verified': 'Terverifikasi',
      'paid': 'Lunas',
      'cancelled': 'Dibatalkan',
      'income': 'Pemasukan',
      'expense': 'Pengeluaran',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String auditRawAction(String op) {
    String _temp0 = intl.Intl.selectLogic(op, {
      'INSERT': 'Tambah data',
      'UPDATE': 'Ubah data',
      'DELETE': 'Hapus data',
      'other': 'Ubah data',
    });
    return '$_temp0';
  }

  @override
  String auditHouseEdited(String address) {
    return 'Ubah data rumah $address';
  }

  @override
  String auditHouseMoved(String from, String to) {
    return 'Ubah data rumah $from → $to';
  }

  @override
  String get auditYes => 'Ya';

  @override
  String get auditNo => 'Tidak';

  @override
  String get auditEmpty => 'Belum ada catatan perubahan.';

  @override
  String get sharedHousesTitle => 'Satu rumah dipakai dua pengurus';

  @override
  String get sharedHousesHint =>
      'Satu rumah hanya boleh satu pengurus. Rumah di bawah ini tercatat sebelum aturan itu berlaku. Pilih siapa yang tetap, lalu ganti rumah atau akhiri jabatan pengurus yang lain. Tidak ada data yang dihapus otomatis.';

  @override
  String sharedHousesRow(String house, String names) {
    return 'Rumah $house: $names';
  }

  @override
  String get sharedHousesOpenCommittee => 'Buka daftar pengurus';

  @override
  String joinInvitedPhoneNote(String phone) {
    return 'Nomor WhatsApp dari undangan: $phone';
  }

  @override
  String get inviteSheetTitle => 'Ajak pengurus';

  @override
  String get inviteSheetSubtitle =>
      'Pilih jabatan, lalu buat link untuk dibagikan. Setelah orangnya membuka link, Anda tinggal menekan Setujui.';

  @override
  String get inviteHistoryTitle => 'Riwayat undangan';

  @override
  String inviteRowWaitingOpen(String time) {
    return 'Menunggu dibuka · berlaku s/d $time';
  }

  @override
  String get inviteRowRevoked => 'Dibatalkan pengurus';

  @override
  String get inviteRowLinkExpired => 'Kedaluwarsa (melewati batas 10 menit)';

  @override
  String get inviteRevokeAction => 'Batalkan';

  @override
  String inviteTimestampWib(String date, String time) {
    return 'Dibuat $date · $time';
  }

  @override
  String inviteRowBadge(String status) {
    String _temp0 = intl.Intl.selectLogic(status, {
      'active': 'Aktif',
      'pending': 'Perlu setuju',
      'joined': 'Bergabung',
      'rejected': 'Ditolak',
      'cancelled': 'Dibatalkan',
      'revoked': 'Dicabut',
      'expired': 'Kedaluwarsa',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String inviteWarnPositionHeld(String role, String holders) {
    return '$role sudah dipegang $holders. Buat link baru hanya kalau memang perlu orang kedua.';
  }

  @override
  String inviteWarnActiveLink(String role, String code) {
    return 'Masih ada link $role yang belum dibuka ($code). Kirim ulang link itu, atau batalkan dulu sebelum membuat yang baru.';
  }

  @override
  String inviteCreateLinkBtn(String role) {
    return 'Buat link $role';
  }

  @override
  String inviteLinkActiveUntil(String time) {
    return 'Link aktif sampai $time dan hanya bisa dipakai satu orang.';
  }

  @override
  String get inviteExpiredMakeNew =>
      'Link sudah lewat 10 menit. Buat link baru agar tetap bisa dibuka.';

  @override
  String get inviteCopyLinkBtn => 'Salin link';

  @override
  String get inviteShareLinkBtn => 'Bagikan';

  @override
  String get inviteLinkCopied => 'Link undangan disalin.';

  @override
  String get inviteMakeAnotherBtn => 'Pilih jabatan lain';

  @override
  String get inviteRenewLinkBtn => 'Buat link baru';

  @override
  String joinApprovedSuccess(String role) {
    return 'Selamat! Anda resmi bergabung sebagai $role.';
  }

  @override
  String get setupCommitteeGuide =>
      'Cara mudah:\n1. Pilih jabatan (misal Bendahara).\n2. Ketuk tombol Buat link.\n3. Salin atau bagikan link ke orangnya.';

  @override
  String get setupCommitteeHint =>
      'Ketuk \"Buat link\" di atas untuk lanjut ke langkah berikutnya.';

  @override
  String get joinApprovedReadyTitle => 'Permintaan Anda sudah disetujui';

  @override
  String get joinApprovedEnterBtn => 'Muat ulang & masuk';

  @override
  String appVersionLabel(String version) {
    return 'Versi $version';
  }

  @override
  String get cpRecordBtn => 'Catat pembayaran';

  @override
  String get cpQuickEntryBtn => 'Catat Transfer / Tunai Warga';

  @override
  String get cpSheetTitle => 'Catat Pembayaran Warga';

  @override
  String cpSheetTitleHouse(String house) {
    return 'Catat Pembayaran · Rumah $house';
  }

  @override
  String get cpMethodLabel => 'Metode pembayaran';

  @override
  String get cpMethodTransferWa => 'Transfer Bank (via WA)';

  @override
  String get cpMethodCash => 'Tunai';

  @override
  String get cpChannelTransferWa => 'Transfer via WA';

  @override
  String get cpChannelTransferBank => 'Transfer Bank';

  @override
  String get cpNoBankAccountWarning =>
      'Belum ada rekening bank aktif. Tambahkan rekening di menu Keuangan terlebih dahulu atau pilih metode Tunai.';

  @override
  String get cpCashRegisterMissing => 'Akun Kas Tunai tidak ditemukan.';

  @override
  String cpCashDestinationInfo(String account, String balance) {
    return 'Masuk ke $account (saldo $balance)';
  }

  @override
  String cpCreditBanner(String house, String amount) {
    return 'Rumah $house memiliki saldo kredit aktif $amount.';
  }

  @override
  String cpMonthsHeader(String count) {
    return 'Bulan tagihan ($count dipilih)';
  }

  @override
  String cpSelectAllMonths(String count) {
    return 'Pilih semua ($count)';
  }

  @override
  String get cpSelectOneMonth => 'Pilih 1 bulan';

  @override
  String cpNoUnpaidBillsHouse(String house) {
    return 'Semua tagihan terbit untuk Rumah $house sudah lunas atau bebas iuran.';
  }

  @override
  String cpSelectedMonthsTotal(String count) {
    return 'Total $count bulan dipilih';
  }

  @override
  String get cpArrearsBadge => 'Tunggakan';

  @override
  String get cpAutoMaterializeHint =>
      'Tagihan bulan ini akan diterbitkan otomatis';

  @override
  String get cpTransferAmountLabel => 'Nominal transfer diterima';

  @override
  String cpMutationDateBtn(String date) {
    return 'Tanggal mutasi / transfer: $date (WIB)';
  }

  @override
  String cpCashDateBtn(String date) {
    return 'Tanggal terima: $date (WIB)';
  }

  @override
  String get cpBookClosedHint =>
      'Buku kas bulan tersebut sudah ditutup. Pilih tanggal pada bulan yang masih terbuka dan tulis tanggal asli di catatan.';

  @override
  String get cpProofPhotoTitle => 'Foto bukti transfer (dari WhatsApp)';

  @override
  String cpProofPhotoSubtitle(String house) {
    return 'Disarankan. Otomatis dikompres < 1 MB dan tersimpan ke arsip Rumah $house.';
  }

  @override
  String get cpBankRefLabel => 'Nomor referensi mutasi bank';

  @override
  String get cpBankRefHint => 'Contoh: TRF-BCA-2026121401';

  @override
  String get cpBankRefOptionalHelper =>
      'Opsional jika foto bukti transfer sudah dilampirkan.';

  @override
  String get cpBankRefRequiredHelper =>
      'Wajib diisi (min. 3 karakter) bila tidak melampirkan foto bukti.';

  @override
  String get cpKp1Hint =>
      'Lampirkan foto bukti transfer atau isi nomor referensi mutasi bank (minimal salah satu).';

  @override
  String get cpSenderNameLabel => 'Nama pengirim di rekening / WA (opsional)';

  @override
  String get cpSenderNameHint => 'Contoh: Siti (istri Pak Budi)';

  @override
  String get cpNotesTransferHint => 'Contoh: Transfer via WA a.n. istri';

  @override
  String get cpNotesCashHint => 'Contoh: Titip di pos satpam';

  @override
  String cpSubmitWithHouse(String amount, String house) {
    return 'Catat $amount dari Rumah $house';
  }

  @override
  String get cpSubmitGeneric => 'Simpan Pembayaran';

  @override
  String get cpSaveAndNextBtn => 'Simpan & Catat Berikutnya';

  @override
  String get cpDoneBtn => 'Selesai';

  @override
  String get cpOfflineBanner =>
      'Butuh koneksi internet untuk mencatat pembayaran warga dan mengunggah bukti transfer.';

  @override
  String get cpOfflineShortHint =>
      'Butuh koneksi internet untuk mencatat atau membatalkan pembayaran.';

  @override
  String cpBatchRecordedBanner(String house, String amount, String count) {
    return 'Tercatat: Rumah $house ($amount) · Total sesi ini: $count rumah.';
  }

  @override
  String get cpCreditPendingSuffix =>
      ' (lebih bayar menunggu persetujuan pengurus kedua)';

  @override
  String get cpSelfHouseBanner =>
      'Ini rumah Anda sendiri (SELF_HOUSE). Pencatatan dan pembatalan pembayaran harus dilakukan oleh pengurus inti lain.';

  @override
  String get cpSelfHouseSingleOfficerHint =>
      'Komplek baru memiliki 1 pengurus inti aktif. Undang pengurus inti kedua agar pembayaran rumah Anda dapat dicatat atau diverifikasi.';

  @override
  String get cpInviteSecondOfficerBtn => 'Undang pengurus inti kedua';

  @override
  String get cpRecent24hTitle => 'Pencatatan pengurus 24 jam terakhir';

  @override
  String get cpOlderOver24hTitle => 'Pencatatan pengurus sebelumnya (>24 jam)';

  @override
  String get cpReverseAction => 'Batalkan pencatatan';

  @override
  String get cpRequestReverseOver24hAction =>
      'Ajukan Pembatalan (Perlu Persetujuan Pengurus Lain)';

  @override
  String cpReverseDialogTitle(String house) {
    return 'Batalkan pencatatan $house?';
  }

  @override
  String cpRequestReverseDialogTitle(String house) {
    return 'Ajukan pembatalan $house?';
  }

  @override
  String get cpOver24hApprovalBadge => 'Lewat 24 jam · Perlu pengurus lain';

  @override
  String get cpApprovalBadgeReverseOver24h => 'Pembatalan pembayaran >24 jam';

  @override
  String get cpApprovalBadgeOverpayment => 'Kelebihan bayar';

  @override
  String cpRecordedByWaBadge(String name) {
    return 'Dicatat oleh $name · Transfer via WhatsApp';
  }

  @override
  String cpRecordedByCashBadge(String name) {
    return 'Dicatat tunai oleh $name';
  }

  @override
  String get cpViewTransferProofBtn => 'Lihat bukti transfer';

  @override
  String cpBankRefPrefix(String ref) {
    return 'Ref. mutasi: $ref';
  }

  @override
  String cpSenderPrefix(String sender) {
    return 'Pengirim: $sender';
  }

  @override
  String cpNotePrefix(String note) {
    return 'Catatan: $note';
  }

  @override
  String cpReversalReasonPrefix(String reason) {
    return 'Alasan pembatalan: $reason';
  }

  @override
  String get cpPartialPaidBadge => 'Bayar sebagian';

  @override
  String get cpAlreadyPaidLabel => 'Sudah dibayar';

  @override
  String get cpRemainingDueLabel => 'Sisa tagihan';

  @override
  String cpPartialPaidSubtitle(String paid) {
    return 'Sudah dibayar $paid · Sisa tagihan belum lunas';
  }

  @override
  String cpPartialHouseNote(String remaining) {
    return 'Bayar sebagian · Sisa $remaining';
  }

  @override
  String get cpViewPaymentDetailBtn => 'Lihat rincian pembayaran';

  @override
  String cpRecordedByLabel(String name) {
    return 'Dicatat oleh: $name';
  }

  @override
  String cpVerifiedByLabel(String name) {
    return 'Diverifikasi oleh: $name';
  }

  @override
  String get logoutConfirmTitle => 'Yakin Anda keluar?';

  @override
  String get logoutConfirmBody =>
      'Semua sesi di HP ini akan dihapus: data offline, foto tersimpan, kunci sidik jari, dan draf. Anda perlu masuk lagi untuk memakai aplikasi.';

  @override
  String get logoutConfirmAction => 'Ya, keluar';

  @override
  String get caResignSignOutNote =>
      'Setelah mundur, Anda otomatis keluar dari aplikasi dan semua sesi di HP ini dihapus.';

  @override
  String get caResignAskTitle => 'Yakin mau berhenti jadi pengurus?';

  @override
  String get caResignCancel => 'Batal';

  @override
  String get fieldSearchHouseOrResidentHint =>
      'Cari blok, nomor rumah, atau nama warga';

  @override
  String get lmTitle => 'Migrasi & Tunggakan Lama';

  @override
  String get lmCutoffTitle => 'Bulan mulai aplikasi';

  @override
  String get lmCutoffSubtitle =>
      'Bulan sebelum ini dicatat sebagai tunggakan lama (pra-aplikasi).';

  @override
  String get lmCutoffExplain =>
      'Pilih bulan pertama iuran ditagih lewat aplikasi. Tagihan otomatis yang belum dibayar sebelum bulan ini dihapus supaya tidak tertagih ganda.';

  @override
  String get lmStartMonthLabel => 'Bulan mulai';

  @override
  String lmStartMonthValue(String month) {
    return 'Mulai ditagih aplikasi: $month';
  }

  @override
  String get lmStartMonthDefault =>
      'Belum dipilih: memakai bulan komplek dibuat.';

  @override
  String lmReviewDeadline(String date) {
    return 'Batas sanggah warga: $date';
  }

  @override
  String get lmReviewNoDeadline =>
      'Warga bisa menyanggah sampai data awal dikunci.';

  @override
  String lmSummary(int houses, int months, String amount) {
    return '$houses rumah · $months bulan · $amount';
  }

  @override
  String get lmNoArrearsYet => 'Belum ada tunggakan lama yang dicatat.';

  @override
  String get lmNoneConfirmed => 'Dikonfirmasi: tidak ada tunggakan lama.';

  @override
  String get lmEditCutoff => 'Atur bulan mulai';

  @override
  String get lmNoneButton => 'Tidak ada tunggakan lama';

  @override
  String get lmDefaultRateLabel => 'Iuran per bulan dulu (opsional)';

  @override
  String get lmPickDeadline => 'Pilih batas sanggah warga (opsional)';

  @override
  String get lmClearDeadline => 'Hapus batas sanggah';

  @override
  String lmCutoffSaved(String month) {
    return 'Bulan mulai aplikasi: $month.';
  }

  @override
  String get lmGridTitle => 'Isi cepat tunggakan';

  @override
  String get lmGridSubtitle =>
      'Ketuk kotak bulan yang belum dibayar. Tekan lama untuk nominal yang berbeda.';

  @override
  String get lmRateLabel => 'Nominal per bulan';

  @override
  String get lmSearchHouse => 'Cari rumah';

  @override
  String get lmPasteWa => 'Tempel daftar dari WhatsApp';

  @override
  String get lmShow12Months => 'Tampilkan 12 bulan';

  @override
  String get lmShow24Months => 'Tampilkan 24 bulan';

  @override
  String get lmNoHouses => 'Belum ada rumah. Impor rumah dari Excel dulu.';

  @override
  String get lmHouse => 'Rumah';

  @override
  String lmDraftSummary(int houses, int months, String amount) {
    return 'Belum disimpan: $houses rumah, $months bulan, $amount';
  }

  @override
  String get lmDiscard => 'Buang perubahan';

  @override
  String get lmSaveGrid => 'Simpan tunggakan';

  @override
  String get lmRateRequired => 'Isi nominal per bulan dulu.';

  @override
  String lmSaved(int count, int deleted) {
    return '$count bulan tersimpan, $deleted dihapus.';
  }

  @override
  String lmSavedWithConflicts(int count, int conflicts) {
    return '$count bulan tersimpan. $conflicts baris dilewati karena bentrok dengan tagihan yang ada.';
  }

  @override
  String lmCellAmountTitle(String month) {
    return 'Nominal $month';
  }

  @override
  String lmPasteHint(String month) {
    return 'Satu rumah per baris, mis. \"B2 ❌ Agu Sep Okt\". Bulan tanpa tahun dianggap sebelum $month. Rumah yang tidak dikenal tidak dibuat.';
  }

  @override
  String get lmPasteLabel => 'Rekap dari grup WhatsApp';

  @override
  String get lmPasteCheck => 'Periksa';

  @override
  String get lmPasteNothing => 'Tidak ada baris rumah yang terbaca.';

  @override
  String lmPasteApply(int count) {
    return 'Masukkan ke grid ($count)';
  }

  @override
  String lmPasteApplied(int count) {
    return '$count rumah dimasukkan ke grid. Periksa lalu simpan.';
  }

  @override
  String get lmPasteNoMonths => 'tanpa bulan menunggak';

  @override
  String lmLineMatched(String house) {
    return 'Cocok: $house';
  }

  @override
  String get lmLineAmbiguous => 'Ambigu, pilih rumahnya';

  @override
  String get lmLineUnmatched => 'Rumah tidak dikenal';

  @override
  String get lmLineNoMonths => 'Tidak ada bulan menunggak';

  @override
  String lmLineRejected(String months) {
    return 'Bukan tunggakan lama (sudah masuk aplikasi): $months';
  }

  @override
  String lmLineUnknown(String words) {
    return 'Kata tidak dikenal: $words';
  }

  @override
  String get lmChooseHouse => 'Pilih rumah';

  @override
  String get lmSkip => 'Lewati baris ini';

  @override
  String get lmLockSection => 'Kunci data awal';

  @override
  String get lmLockHint =>
      'Setelah dikunci, koreksi tunggakan lama butuh persetujuan pengurus kedua.';

  @override
  String get lmLockedHint =>
      'Data awal sudah dikunci. Koreksi lewat detail rumah.';

  @override
  String get lmLockedPill => 'Terkunci';

  @override
  String get lmLockAction => 'Kunci data awal';

  @override
  String get lmLockTitle => 'Kunci data awal sekarang?';

  @override
  String get lmLockBody =>
      'Bulan mulai tidak bisa diubah lagi, masa sanggah warga ditutup, dan koreksi berikutnya butuh pengurus kedua.';

  @override
  String get lmLocked => 'Data awal dikunci.';

  @override
  String lmLockBlocked(int count) {
    return 'Masih ada $count sanggahan warga yang belum dijawab.';
  }

  @override
  String get lmSaveFirst => 'Simpan atau buang perubahan grid dulu.';

  @override
  String get lmDisputeTitle => 'Sanggahan data awal';

  @override
  String get lmDisputeSubtitle =>
      'Setujui berarti bulan itu dianggap lunas sebelum aplikasi, tanpa menambah kas.';

  @override
  String get lmDisputeEmpty => 'Tidak ada sanggahan yang menunggu.';

  @override
  String lmDisputeLine(String house, String month, String amount) {
    return 'Rumah $house · $month · $amount';
  }

  @override
  String get lmDisputeOwnHouse =>
      'Rumah Anda sendiri: minta pengurus lain yang memutuskan.';

  @override
  String get lmApproveExempt => 'Setujui (bebaskan)';

  @override
  String get lmReject => 'Tolak';

  @override
  String get lmRejectTitle => 'Tolak sanggahan';

  @override
  String get lmRejectReason => 'Alasan penolakan';

  @override
  String get lmDisputeApproved =>
      'Sanggahan disetujui. Bulan itu tercatat lunas pra-aplikasi.';

  @override
  String get lmDisputeRejected =>
      'Sanggahan ditolak. Warga mendapat alasannya.';

  @override
  String get lmHistoryTitle => 'Riwayat & tunggakan lama';

  @override
  String get lmHistoryEmpty =>
      'Tidak ada data sebelum aplikasi untuk rumah ini.';

  @override
  String get lmOpenMigration => 'Atur tunggakan lama';

  @override
  String get lmExempt => 'Bebaskan';

  @override
  String get lmAdjust => 'Ubah nominal';

  @override
  String get lmDelete => 'Hapus';

  @override
  String lmExemptTitle(String month) {
    return 'Bebaskan $month?';
  }

  @override
  String lmAdjustTitle(String month) {
    return 'Ubah nominal $month';
  }

  @override
  String lmDeleteTitle(String month) {
    return 'Hapus catatan $month?';
  }

  @override
  String get lmReasonLabel => 'Alasan (wajib)';

  @override
  String get lmNeedsSecondOfficer =>
      'Data awal sudah dikunci: perubahan ini menunggu persetujuan pengurus kedua.';

  @override
  String get lmAdjustPending =>
      'Usulan terkirim. Menunggu persetujuan pengurus kedua.';

  @override
  String get lmAdjustDone => 'Catatan tunggakan lama diperbarui.';

  @override
  String get lmBadgePreApp => 'Pra-aplikasi';

  @override
  String get lmBadgePrepaid => 'Lunas pra-aplikasi';

  @override
  String get lmBadgeLumpsum => 'Tunggakan gelondongan';

  @override
  String get lmBadgeExempt => 'Dibebaskan';

  @override
  String lmExcelPreview(int houses, int months, int lumpsum, int prepaid) {
    return 'Data lama di file: $houses rumah, $months bulan menunggak, $lumpsum gelondongan, $prepaid bulan lunas di muka. Ikut disimpan saat impor.';
  }

  @override
  String lmExcelMoreIssues(int count) {
    return '…dan $count catatan lain.';
  }

  @override
  String lmPriorArrearsBadge(int count) {
    return 'Menunggak $count bln lalu';
  }

  @override
  String get lmRecapButton => 'Salin Rekap WA';

  @override
  String lmRecapTitle(String complex, String month) {
    return 'Rekap iuran $complex per $month';
  }

  @override
  String get lmRecapAllPaid => 'Semua rumah sudah lunas. Terima kasih 🙏';

  @override
  String get lmRecapCopied => 'Rekap disalin. Tempel di grup WhatsApp warga.';

  @override
  String lmPriorArrearsVerify(int count) {
    return 'Masih ada tunggakan $count bulan sebelumnya';
  }

  @override
  String get lmApprovalBadgeLegacy => 'Koreksi tunggakan lama';

  @override
  String lmAllYearsTotal(String amount, int count) {
    return 'Total semua tunggakan: $amount ($count bln)';
  }

  @override
  String lmPayArrears(int count) {
    return 'Bayar tunggakan ($count bln)';
  }

  @override
  String get lmDisputeBtn => 'Sudah bayar? Sanggah';

  @override
  String lmDisputeDialogTitle(String month) {
    return 'Sanggah tagihan $month';
  }

  @override
  String get lmDisputeDialogBody =>
      'Ceritakan kapan dan ke siapa Anda membayar dulu. Pengurus akan mencocokkan dengan catatan lama.';

  @override
  String get lmDisputeReasonLabel => 'Keterangan (wajib)';

  @override
  String get lmDisputeSend => 'Kirim sanggahan';

  @override
  String get lmDisputeSent => 'Sanggahan terkirim. Pengurus akan memeriksanya.';

  @override
  String get lmDisputePending => 'Sanggahan Anda sedang diperiksa pengurus';

  @override
  String lmDisputeRejectedNote(String note) {
    return 'Sanggahan sebelumnya ditolak: $note';
  }

  @override
  String homeArrearsTotalNote(int count) {
    return 'Total tunggakan $count bulan';
  }

  @override
  String lmHomePaidButPrior(String month, int count) {
    return '$month lunas · Masih ada $count bln tunggakan sebelumnya';
  }

  @override
  String get lmReviewBanner =>
      'Pengurus mencatat tunggakan lama untuk rumah Anda. Periksa, lalu sanggah bila sudah dibayar.';

  @override
  String lmReviewBannerDeadline(String date) {
    return 'Batas sanggah: $date';
  }

  @override
  String get lmReviewBannerAction => 'Periksa catatan';

  @override
  String lmQuickPayLegacy(int count) {
    return 'Lunasi tunggakan lama ($count bln)';
  }

  @override
  String lmQuickPayUntilNow(int count) {
    return 'Semua sampai bulan ini ($count bln)';
  }

  @override
  String lmSkipWarning(String months) {
    return 'Masih ada tunggakan lebih lama ($months). Sebaiknya dilunasi lebih dulu.';
  }

  @override
  String lmSplitInfo(int count) {
    return 'Maksimal 24 bulan per transfer. Sisa $count bulan bisa dibayar di transfer berikutnya.';
  }

  @override
  String get lmMatrixTab => 'Matriks Tahunan';

  @override
  String get lmMatrixAllBlocks => 'Semua blok';

  @override
  String get lmMatrixSearch => 'Cari nomor rumah';

  @override
  String get lmMatrixEmpty => 'Belum ada data untuk tahun ini.';

  @override
  String get lmMatrixLoadFailed => 'Gagal memuat matriks. Coba lagi.';

  @override
  String get lmLegendPaid => 'Lunas';

  @override
  String get lmLegendUnpaid => 'Belum bayar';

  @override
  String get lmLegendPartial => 'Kurang bayar';

  @override
  String get lmLegendPending => 'Menunggu';

  @override
  String get lmLegendExempt => 'Bebas';

  @override
  String get lmLegendNone => 'Belum ditagih';

  @override
  String get lmMatrixHint => 'Status iuran tiap rumah, tanpa nominal.';

  @override
  String get lmPasteExample => 'B2 ❌ Agu Sep Okt Des\nC1 ❌ Des';

  @override
  String get lmMatrixThisMonth => 'Bulan ini';

  @override
  String get reqReject => 'Tolak';

  @override
  String get reqApprove => 'Setujui';

  @override
  String reqApprovePoints(int points) {
    return 'Setujui +$points';
  }

  @override
  String reqViewPhotos(int count) {
    return 'Lihat foto ($count)';
  }

  @override
  String get reqViewProof => 'Lihat bukti';

  @override
  String get reqKeepDeduction => 'Tetap dipotong';

  @override
  String get reqAcceptDispute => 'Terima sanggahan';

  @override
  String get reqRecheckProof => 'Periksa ulang bukti';

  @override
  String get reqAssignStandIn => 'Tunjuk pengganti';

  @override
  String get reqApproveCashAdvance => 'Setujui kasbon';

  @override
  String reqCommitteeAnswer(String note) {
    return 'Jawaban pengurus: $note';
  }

  @override
  String get paymentDisputeBtn => 'Sanggah penolakan';

  @override
  String get paperLogbookBtn => 'Catat dari buku kertas';

  @override
  String get showOlderRoundsBtn => 'Tampilkan ronde sebelumnya';

  @override
  String get coordinatorRatingLabel => 'Nilai koordinator';

  @override
  String get closeBookMonthLabel => 'Bulan yang ditutup';

  @override
  String get markPaidBtn => 'Catat bayar';

  @override
  String get securityComplaintCommitteeOnly =>
      'Keluhan keamanan ditutup oleh pengurus. Sampaikan hasilnya ke pengurus.';

  @override
  String get moneyDuplicateTitle => 'Catatan yang sama sudah ada';

  @override
  String moneyDuplicateBody(
    String amount,
    String date,
    String description,
    String name,
  ) {
    return '$amount pada $date sudah dicatat oleh $name: $description.\n\nCatat lagi hanya kalau ini memang uang yang berbeda.';
  }

  @override
  String get moneyDuplicateConfirm => 'Tetap catat';

  @override
  String get apTitle => 'Titik absen satpam';

  @override
  String get apIntro =>
      'Satpam hanya bisa masuk shift kalau berada di titik ini. Boleh dikosongkan; begitu ada satu titik, aturannya langsung wajib.';

  @override
  String get apDemoOnly => 'Di mode demo, titik absen belum bisa diatur.';

  @override
  String get apOffline =>
      'Belum tersambung ke server. Buka lagi saat ada internet.';

  @override
  String get apDefaultName => 'Pos Satpam';

  @override
  String get apNameRequired =>
      'Isi nama titik dulu, misalnya Pos Satpam Depan.';

  @override
  String get apNameTaken => 'Nama titik ini sudah ada. Pakai nama lain.';

  @override
  String get apReadingLocation => 'Membaca lokasi...';

  @override
  String get apSaving => 'Menyimpan...';

  @override
  String apSaved(String name) {
    return 'Titik $name tersimpan. Berlaku untuk absen berikutnya.';
  }

  @override
  String get apStateOff => 'Belum diatur';

  @override
  String get apStateOn => 'Aktif dan wajib';

  @override
  String get apStateOffHint =>
      'Satpam bisa masuk shift tanpa cek titik lokasi.';

  @override
  String get apStateOnHint =>
      'Satpam cukup berada di salah satu titik ini saat menekan Mulai shift.';

  @override
  String apWithin(int meters) {
    return 'Absen dalam jarak $meters m';
  }

  @override
  String apSavedBy(String name, String time) {
    return 'Disimpan $name, $time';
  }

  @override
  String apYouInside(String distance) {
    return 'Anda $distance dari titik ini, di dalam jarak absen';
  }

  @override
  String apYouOutside(String distance) {
    return 'Anda $distance dari titik ini, di luar jarak absen';
  }

  @override
  String get apTestHere => 'Coba cek jarak dari tempat saya';

  @override
  String get apEdit => 'Ubah';

  @override
  String get apDelete => 'Hapus';

  @override
  String apDeleteTitle(String name) {
    return 'Hapus titik $name?';
  }

  @override
  String apDeleteBody(String name) {
    return 'Satpam tidak bisa lagi absen di $name. Titik lain tetap wajib.';
  }

  @override
  String apDeleted(String name) {
    return 'Titik $name dihapus.';
  }

  @override
  String get apTurnOffTitle => 'Matikan aturan titik absen?';

  @override
  String apTurnOffBody(String name) {
    return '$name adalah titik terakhir. Setelah dihapus, satpam bisa masuk shift tanpa cek lokasi. Pengurus lain diberi tahu.';
  }

  @override
  String get apTurnOff => 'Matikan';

  @override
  String get apTurnedOff => 'Aturan titik absen dimatikan.';

  @override
  String get apUseCheckpointTitle => 'Pakai lokasi titik patroli?';

  @override
  String apUseCheckpointBody(String checkpoint, String name) {
    return 'Lokasi titik patroli $checkpoint dipakai untuk titik absen $name.';
  }

  @override
  String get apUse => 'Pakai';

  @override
  String get apMaxPoints =>
      'Sudah 5 titik, jumlah paling banyak. Hapus salah satu untuk menambah.';

  @override
  String apEditHeading(String name) {
    return 'Ubah $name';
  }

  @override
  String get apAddFirstHeading => 'Atur titik absen';

  @override
  String get apAddMoreHeading => 'Tambah titik lain';

  @override
  String get apNameLabel => 'Nama titik';

  @override
  String get apNameHint => 'Misalnya Pos Satpam Depan';

  @override
  String get apRadiusLabel => 'Seberapa dekat satpam harus berada?';

  @override
  String apRadiusChip(int meters) {
    return '$meters m';
  }

  @override
  String apRadiusRecommended(int meters) {
    return '$meters m (disarankan)';
  }

  @override
  String get apRadiusHint =>
      'GPS HP bisa meleset 5 sampai 30 m. Pakai 100 m kalau pos beratap beton atau di antara bangunan tinggi.';

  @override
  String get apSaveHere => 'Simpan lokasi saya sebagai titik absen';

  @override
  String get apSaveHereHint =>
      'Berdiri di pos satpam lalu tekan tombol ini. Setelah tersimpan, satpam wajib absen di titik ini.';

  @override
  String get apSaveEdit => 'Simpan perubahan';

  @override
  String get apMoveHere => 'Pindahkan titik ke lokasi saya';

  @override
  String get apCancelEdit => 'Batal ubah';

  @override
  String get apFromCheckpoint =>
      'Sedang tidak di pos? Pakai lokasi titik patroli yang sudah tersimpan:';

  @override
  String get apHistory => 'Riwayat lokasi absen';

  @override
  String get apHistoryHint => '30 percobaan terakhir, termasuk yang ditolak.';

  @override
  String get apHistoryEmpty => 'Belum ada absen yang dicek lokasinya.';

  @override
  String get apLogOk => 'Di titik absen';

  @override
  String get apLogPermit => 'Dengan izin pengurus';

  @override
  String get apLogFake => 'Ditolak: lokasi palsu';

  @override
  String get apLogOutside => 'Ditolak: di luar titik';

  @override
  String get apLogInaccurate => 'Ditolak: GPS kurang tepat';

  @override
  String get apLogOldApp => 'Ditolak: aplikasi versi lama';

  @override
  String get apLogNoLocation => 'Lokasi tidak terbaca';

  @override
  String apLogDistance(String distance, String point) {
    return '$distance dari $point';
  }

  @override
  String apLogPermitBy(String name, String reason) {
    return 'Diizinkan $name. Alasan: $reason';
  }

  @override
  String get apPermitCardTitle => 'Satpam minta izin absen di luar titik';

  @override
  String get apPermitCardHint =>
      'Pastikan lewat telepon bahwa satpam memang di pos. Izin berlaku 30 menit dan hanya sekali.';

  @override
  String apPermitReason(String reason) {
    return 'Alasan: $reason';
  }

  @override
  String get apPermitAllow => 'Izinkan sekali';

  @override
  String get apPermitOwn =>
      'Ini permintaan Anda sendiri. Pengurus lain yang memutuskan.';

  @override
  String apPermitApproved(String name) {
    return '$name diizinkan absen sekali.';
  }

  @override
  String apPermitRejected(String name) {
    return 'Permintaan $name ditolak.';
  }

  @override
  String get apGuardTitle => 'Absen harus di titik ini';

  @override
  String apGuardPoint(String name, int meters) {
    return '$name, dalam jarak $meters m';
  }

  @override
  String apGuardInside(String distance, String name) {
    return '$distance dari $name, siap absen';
  }

  @override
  String get apGuardApproximate =>
      'Izin lokasi HP ini masih \"Perkiraan\". Buka pengaturan aplikasi, pilih Izin lalu Lokasi, dan nyalakan \"Gunakan lokasi akurat\".';

  @override
  String get apGuardPermitOk => 'Pengurus mengizinkan. Tekan Mulai shift';

  @override
  String apGuardPermitOkUntil(String time) {
    return 'Diizinkan sampai $time. Tekan Mulai shift';
  }

  @override
  String get apGuardPermitWaiting =>
      'Menunggu izin pengurus. Layar ini memuat ulang sendiri.';

  @override
  String get apGuardPermitRefresh => 'Cek izin';

  @override
  String get apGuardPermitRejected => 'Izin sebelumnya ditolak pengurus.';

  @override
  String get apGuardPermitExpired => 'Izin sebelumnya sudah lewat waktu.';

  @override
  String get apGuardCheck => 'Cek jarak saya';

  @override
  String get apGuardCheckAgain => 'Cek lokasi lagi';

  @override
  String get apGuardOpenSettings => 'Buka pengaturan HP';

  @override
  String get apGuardAskPermit => 'Minta izin pengurus';

  @override
  String get apGuardAskTitle => 'Minta izin absen';

  @override
  String get apGuardAskBody =>
      'Pengurus melihat alasan dan jarak Anda dari titik absen. Izin hanya untuk shift ini.';

  @override
  String get apGuardAskReason => 'Alasan, misalnya GPS HP rusak';

  @override
  String get apGuardAskSend => 'Kirim ke pengurus';

  @override
  String get apStartShift => 'Mulai shift';

  @override
  String get apStartingShift => 'Memeriksa lokasi dan absen...';

  @override
  String get apGuardPermitAfterTry =>
      'Kalau GPS tetap gagal di pos, tekan Mulai shift dulu. Setelah itu tombol Minta izin pengurus muncul di sini.';

  @override
  String get selfiePickNameFirst => 'Pilih nama Anda dulu, baru ambil selfie.';

  @override
  String get selfieNoFace =>
      'Wajah tidak terlihat di foto. Ambil lagi: hadap kamera, cari tempat terang, lepas masker.';

  @override
  String get selfieUseAnyway => 'Tetap pakai foto ini';

  @override
  String get selfieUseAnywayHint => 'Pengurus akan diminta memeriksa foto ini.';

  @override
  String get selfieFlaggedNote =>
      'Wajah tidak terbaca. Pengurus akan memeriksa foto ini.';

  @override
  String clockWrongNote(String time) {
    return 'Jam HP ini tidak tepat. Absen tetap memakai jam server: $time.';
  }

  @override
  String get selfieRecentTitle => 'Selfie absen terakhir';

  @override
  String get selfieRecentHint =>
      'Ketuk foto untuk memperbesar. Jam di bawahnya adalah jam server saat absen diterima.';

  @override
  String get apRulesTitle => 'Aturan absen satpam';

  @override
  String get apRulesHint =>
      'Kalau ada masalah, matikan salah satu supaya satpam tetap bisa absen. Titik dan riwayat tidak terhapus.';

  @override
  String get apRulePoint => 'Wajib di titik absen';

  @override
  String get apRulePointHint => 'Mati: lokasi tidak diperiksa sama sekali.';

  @override
  String get apRuleSelfie => 'Periksa keaslian selfie';

  @override
  String get apRuleSelfieHint =>
      'Mati: selfie tetap wajib, tetapi tanpa cek wajah dan foto lama.';

  @override
  String apRuleOffTitle(String rule) {
    return 'Matikan \"$rule\"?';
  }

  @override
  String get apRuleOffBody =>
      'Berlaku langsung untuk absen berikutnya. Pengurus lain diberi tahu. Nyalakan lagi setelah masalahnya selesai.';

  @override
  String apRuleTurnedOn(String rule) {
    return '\"$rule\" menyala.';
  }

  @override
  String apRuleTurnedOff(String rule) {
    return '\"$rule\" mati.';
  }

  @override
  String get apStatePaused => 'Dimatikan';

  @override
  String get apStatePausedHint =>
      'Titik tersimpan, tetapi satpam bisa masuk shift tanpa cek lokasi.';

  @override
  String get termsTitle => 'Syarat penggunaan';

  @override
  String get termsIntro =>
      'Sebelum mengirim, setujui aturan ini dulu. Kiriman Anda bisa dilihat warga lain di komplek.';

  @override
  String get termsRulePornography =>
      'Dilarang mengirim pornografi, ketelanjangan, atau kekerasan, termasuk dalam foto.';

  @override
  String get termsRuleHate =>
      'Dilarang menghina, mengancam, menipu, atau menyebar kebencian.';

  @override
  String get termsRulePrivacy =>
      'Dilarang menyebar data pribadi orang lain tanpa izin.';

  @override
  String get termsConsequence =>
      'Pengurus bisa menolak foto, menyembunyikan kiriman, dan membatasi pengirim yang melanggar.';

  @override
  String get termsReadFull => 'Baca syarat lengkap';

  @override
  String get termsAccept => 'Saya setuju';

  @override
  String get termsLinkCopied =>
      'Browser tidak terbuka. Alamat syarat penggunaan sudah disalin.';

  @override
  String get photoAwaitingReview => 'Foto menunggu moderasi pengurus';

  @override
  String get photoOwnPending =>
      'Foto Anda menunggu moderasi pengurus. Warga lain belum bisa melihatnya.';

  @override
  String get photoOwnRejected =>
      'Foto ditolak pengurus dan tidak ditampilkan. Keluhannya tetap diproses.';

  @override
  String get complaintHiddenNote =>
      'Keluhan ini tidak ditampilkan ke warga lain. Pengurus tetap bisa melihatnya.';

  @override
  String get complaintPhotoFormNote =>
      'Warga lain baru bisa melihat foto setelah diperiksa pengurus. Foto pornografi atau kekerasan dilarang.';

  @override
  String get photoReviewHint =>
      'Foto ini belum terlihat warga lain. Periksa dulu isinya.';

  @override
  String photoReviewFilter(int count) {
    return 'Foto perlu dicek ($count)';
  }

  @override
  String get photoApproveBtn => 'Tampilkan foto';

  @override
  String get photoRejectBtn => 'Tolak foto';

  @override
  String get photoRejectBody =>
      'Foto dilepas dari keluhan dan tidak bisa dikembalikan. Keluhannya tetap ada, dan pengirim diberi tahu.';

  @override
  String get photoShown => 'Foto sekarang terlihat warga.';

  @override
  String get photoRejected => 'Foto ditolak. Keluhannya tetap ada.';

  @override
  String get reportOrBlock => 'Laporkan atau blokir';

  @override
  String get reportComplaintContent => 'Laporkan keluhan ini';

  @override
  String get reportAuthor => 'Laporkan pengirim';

  @override
  String get reportAnnouncement => 'Laporkan pengumuman';

  @override
  String get reportDialogIntro =>
      'Pilih alasannya. Pengurus akan memeriksa, dan nama Anda tidak ditampilkan ke mereka.';

  @override
  String get reportReasonPornography => 'Pornografi';

  @override
  String get reportReasonViolence => 'Kekerasan';

  @override
  String get reportReasonHate => 'Hinaan atau kebencian';

  @override
  String get reportReasonScam => 'Penipuan';

  @override
  String get reportReasonPersonalData => 'Data pribadi';

  @override
  String get reportReasonOther => 'Lainnya';

  @override
  String get reportNoteLabel => 'Keterangan (opsional)';

  @override
  String get reportSend => 'Kirim laporan';

  @override
  String get reportSent => 'Laporan terkirim ke pengurus. Terima kasih.';

  @override
  String get blockAuthor => 'Blokir pengirim';

  @override
  String blockAuthorBody(String house) {
    return 'Keluhan dari $house tidak akan tampil lagi untuk Anda. Pengirim tidak diberi tahu, dan blokir bisa dibuka lagi di Profil.';
  }

  @override
  String get blockConfirm => 'Blokir';

  @override
  String get blockDone => 'Pengirim diblokir.';

  @override
  String get blockedUsersTitle => 'Warga yang diblokir';

  @override
  String get blockedUsersEmpty => 'Belum ada yang Anda blokir.';

  @override
  String get unblock => 'Buka blokir';

  @override
  String reportsPanelTitle(int count) {
    return 'Kiriman yang dilaporkan ($count)';
  }

  @override
  String get reportsLoadFailed => 'Daftar laporan belum bisa dimuat.';

  @override
  String get reportedComplaint => 'Keluhan';

  @override
  String get reportedAuthor => 'Pengirim keluhan';

  @override
  String get reportedAnnouncement => 'Pengumuman';

  @override
  String reportNoteFromResident(String note) {
    return 'Keterangan pelapor: $note';
  }

  @override
  String get reportHideComplaint => 'Sembunyikan keluhan';

  @override
  String get reportHideComplaintBody =>
      'Keluhan tidak tampil lagi ke warga lain. Pengurus, satpam, dan pengirim tetap bisa melihatnya, dan pengirim diberi tahu.';

  @override
  String get reportRestrictAuthor => 'Batasi pengirim';

  @override
  String get reportRestrictAuthorBody =>
      'Semua keluhan bernama dari pengirim ini disembunyikan dari warga lain, termasuk yang baru selama 30 hari. Pengurus tetap menerima keluhannya, dan pengirim diberi tahu.';

  @override
  String get reportDeleteAnnouncement => 'Hapus pengumuman';

  @override
  String get reportDeleteAnnouncementBody =>
      'Pengumuman dihapus untuk semua warga dan tidak bisa dikembalikan. Pembuatnya diberi tahu.';

  @override
  String get reportDismiss => 'Abaikan laporan';

  @override
  String get reportDecided => 'Laporan selesai diproses.';

  @override
  String get complaintRestoreBtn => 'Tampilkan lagi ke warga';

  @override
  String get complaintRestored =>
      'Keluhan tampil lagi ke warga. Batasan pengirimnya dicabut.';

  @override
  String get announcementHomeTitle => 'Pengumuman';

  @override
  String get announcementSeeAll => 'Lihat semua';

  @override
  String announcementMoreUnread(int count) {
    return '$count lainnya belum dibaca';
  }

  @override
  String get announcementImportant => 'Penting';

  @override
  String get announcementAudienceAll => 'Seluruh warga';

  @override
  String announcementAudienceBlocks(String blocks) {
    return 'Blok $blocks';
  }

  @override
  String get announcementRecipients => 'Penerima';

  @override
  String get announcementAddTime => 'Tambah waktu acara';

  @override
  String get announcementRemoveTime => 'Hapus waktu acara';

  @override
  String get announcementTimeHint =>
      'Isi hanya kalau ada acaranya. Setelah waktunya lewat, pengumuman tidak tampil lagi di beranda warga.';

  @override
  String get announcementEventPassed => 'Sudah lewat';

  @override
  String announcementPublishedTo(String audience) {
    return 'Pengumuman diterbitkan. Penerima: $audience.';
  }

  @override
  String get announcementEditTitle => 'Ubah pengumuman';

  @override
  String get announcementNotifyAgain => 'Beri tahu warga lagi';

  @override
  String get announcementNotifyAgainHint =>
      'Pengumuman kembali bertanda Baru dan notifikasi dikirim lagi ke HP warga. Biarkan mati untuk perbaikan kecil.';

  @override
  String get announcementEdited => 'Perubahan disimpan.';

  @override
  String get announcementEditedNotified =>
      'Perubahan disimpan dan notifikasi dikirim lagi ke warga.';

  @override
  String get announcementEditedNoPush =>
      'Perubahan disimpan, tetapi notifikasi tidak dikirim karena sudah 5 pengumuman hari ini atau acaranya sudah lewat.';

  @override
  String get announcementEditNeedsApproval =>
      'Isinya berisi link atau nomor. Perubahan ini tampil ke warga setelah pengurus lain menyetujuinya.';

  @override
  String announcementDeleteBody(String title) {
    return '\"$title\" hilang dari beranda semua warga dan tidak bisa dikembalikan.';
  }

  @override
  String get announcementDeleted => 'Pengumuman dihapus.';

  @override
  String get valFillHouseNumber => 'Isi nomor rumah';

  @override
  String get regMemberQuestion => 'Anda di rumah ini sebagai';

  @override
  String get regOccupantQuestion => 'Siapa yang menempati rumah ini?';

  @override
  String get regOccupantOwner => 'Pemilik/keluarga';

  @override
  String get regOccupantTenant => 'Penyewa';

  @override
  String get regPushPrompt =>
      'Aktifkan notifikasi supaya HP ini langsung mengabari begitu pengurus menerima atau menolak pendaftaran Anda.';

  @override
  String get regPushActive =>
      'Notifikasi aktif. HP ini dikabari begitu pengurus memutuskan.';

  @override
  String get cjSection => 'Perjalanan laporan';

  @override
  String get cjReported => 'Dilaporkan';

  @override
  String get cjHandled => 'Dikerjakan';

  @override
  String get cjUpdate => 'Kabar terbaru';

  @override
  String get cjDone => 'Selesai';

  @override
  String get cjRejected => 'Ditolak';

  @override
  String get cjReopened => 'Dibuka lagi';

  @override
  String get cjNextHandled => 'Menunggu pengurus menugaskan petugas.';

  @override
  String get cjNextDone => 'Foto hasilnya akan tampil di sini.';

  @override
  String get cjUnderMinute => 'kurang dari semenit';

  @override
  String cjBy(String name) {
    return 'oleh $name';
  }

  @override
  String cjGuard(String name) {
    return 'Petugas: $name';
  }

  @override
  String cjDoneIn(String duration) {
    return 'Tuntas dalam $duration';
  }

  @override
  String cjClosedAfter(String duration) {
    return 'Ditutup setelah $duration';
  }

  @override
  String cjRunningFor(String duration) {
    return 'Sudah berjalan $duration';
  }

  @override
  String cjLater(String duration) {
    return '$duration kemudian';
  }

  @override
  String cjMinutes(int count) {
    return '$count menit';
  }

  @override
  String cjHours(int count) {
    return '$count jam';
  }

  @override
  String cjDays(int count) {
    return '$count hari';
  }

  @override
  String gdExpected(String name) {
    return 'Seharusnya $name';
  }

  @override
  String get gdCallCoordinator => 'Telepon koordinator';

  @override
  String get gdPrevious => 'Sebelumnya';

  @override
  String get gdNext => 'Berikutnya';

  @override
  String hoursInZone(String zone) {
    return 'Jam dalam $zone';
  }

  @override
  String get sosHomeActiveTitle => 'Panggilan darurat masih aktif';

  @override
  String get sosHomeActiveHint => 'Lihat status atau batalkan';

  @override
  String get sosHomeFailedTitle => 'Panggilan darurat belum terkirim';

  @override
  String get sosHomeFailedHint => 'Buka untuk menelepon petugas';

  @override
  String get sosClosedBadge => 'Sudah ditutup';

  @override
  String get sosClosedHint =>
      'Masih butuh bantuan? Telepon di bawah, atau tahan tombol SOS di Beranda lagi.';

  @override
  String get duesNotIssuedShort => 'Belum terbit';

  @override
  String get duesNotIssuedNote =>
      'Tagihan bulan ini belum diterbitkan pengurus.';

  @override
  String get duesExemptShort => 'Bebas iuran';

  @override
  String get duesExemptNote => 'Rumah Anda tidak perlu bayar iuran bulan ini.';

  @override
  String get clWaiting => 'Menunggu';

  @override
  String clWaitingFor(String duration) {
    return 'Menunggu ditangani, sudah $duration';
  }

  @override
  String clWorkingFor(String duration) {
    return 'Sedang dikerjakan, sudah $duration';
  }

  @override
  String get clBefore => 'Sebelum';

  @override
  String get clAfter => 'Sesudah';

  @override
  String billsYearProgress(int paid, int total) {
    return '$paid dari $total bulan lunas';
  }

  @override
  String get billsYearNone => 'Belum ada tagihan terbit';

  @override
  String billsNoArrears(int count) {
    return 'Tidak ada tunggakan. $count bulan ke depan bisa dibayar di muka.';
  }

  @override
  String billsOpenOne(String month, String amount) {
    return 'Sisa tagihan $month: $amount';
  }

  @override
  String billsOpenMany(int count, String amount) {
    return 'Sisa tagihan $count bulan: $amount';
  }

  @override
  String get billsAdvance => 'Bisa bayar di muka';

  @override
  String get billsNoBill => 'Tidak ada tagihan';

  @override
  String get billsNoBillNote => 'Rumah Anda tidak punya tagihan di bulan ini.';

  @override
  String get billsTotal => 'Total tagihan';

  @override
  String get billsTotalPaid => 'Total dibayar';

  @override
  String billsCredit(String amount) {
    return 'Titipan $amount';
  }
}

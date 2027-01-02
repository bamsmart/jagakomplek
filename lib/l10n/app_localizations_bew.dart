// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Betawi (`bew`).
class AppLocalizationsBew extends AppLocalizations {
  AppLocalizationsBew([String locale = 'bew']) : super(locale);

  @override
  String get appTitle => 'Jaga Komplek';

  @override
  String get greetingMorning => 'Met pagi,';

  @override
  String get greetingAfternoon => 'Met siang,';

  @override
  String get greetingEvening => 'Met sore,';

  @override
  String get greetingNight => 'Met malem,';

  @override
  String get back => 'Balik';

  @override
  String get cancel => 'Batal aje';

  @override
  String get close => 'Tutup';

  @override
  String get retry => 'Cobe Lagi';

  @override
  String get skip => 'Lewatin';

  @override
  String get next => 'Lanjut nyok';

  @override
  String get startNow => 'Mulai nyok!';

  @override
  String get seeAll => 'Liat semue';

  @override
  String get exitAppTitle => 'Mau keluar dari aplikasi?';

  @override
  String get exitAppMessage =>
      'Beneran nih mau keluar dari aplikasi Jaga Komplek?';

  @override
  String get exitAppConfirm => 'Iye, keluar';

  @override
  String get offlineModeBanner =>
      'Mode offline · Nampilin data terakhir nyang kesimpen';

  @override
  String failedQueueBanner(int count) {
    return '$count kiriman offline gagal permanen.';
  }

  @override
  String get updateRequiredTitle => 'Perbaruin dulu aplikasinye';

  @override
  String get updateRequiredMessage =>
      'Versi di HP ini udeh kelamaan. Perbaruin sekarang biar data iuran, patroli, ame SOS tetep bener. Data Abang/Mpok aman.';

  @override
  String get updateRequiredAction => 'Perbaruin di Play Store';

  @override
  String get updateRequiredEmergency => 'Darurat? Buka aplikasi dulu';

  @override
  String get updateRequiredStoreFailed =>
      'Play Store kagak bisa dibuka. Alamatnye udeh disalin.';

  @override
  String get languageSectionTitle => 'Bahase aplikasi';

  @override
  String get languageSectionSubtitle =>
      'Pilih bahase nyang paling enak & asik dibace (ID, EN, Jawa, Sunda, Betawi).';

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
      'Pilih gaye nyang paling enak di mate. Cume di HP ini aje.';

  @override
  String get introSlide1Badge => '1 · KEAMANAN POS';

  @override
  String get introSlide1Title => 'Patroli Satpam Ketauan Langsung';

  @override
  String get introSlide1Subtitle =>
      'Poto patroli pake GPS ame jam asli anti-titip absen, komplit ame catetan tamu dan gerbang.';

  @override
  String get introSlide1Highlight1 =>
      'Selfie masuk shift & kunci PIN \"Bukan saye\"';

  @override
  String get introSlide1Highlight2 =>
      'Tetep jalan biar kate sinyal pos ilang (offline-first)';

  @override
  String get introSlide2Badge => '2 · IURAN & DUIT KAS';

  @override
  String get introSlide2Title => 'Iuran Kecatet, Duit Kas Jelas';

  @override
  String get introSlide2Subtitle =>
      'Upload banyak struk barengan tinggal bace otomatis OCR, komplit ame grafik pantauan kejanggalan kas.';

  @override
  String get introSlide2Highlight1 =>
      'Bukti bayar & kuitansi digital langsung di HP warge';

  @override
  String get introSlide2Highlight2 =>
      'Penginget iuran otomatis tiap 12:30 WIB sampe lunas';

  @override
  String get introSlide3Badge => '3 · WARGE TENANG';

  @override
  String get introSlide3Title => 'Darurat 1 Pencet & Info Komplek';

  @override
  String get introSlide3Subtitle =>
      'Panggil satpam jage cepet pas darurat, pantau pengumuman penting, ame lapor keluhan gampang banget.';

  @override
  String get introSlide3Highlight1 =>
      'Alarm darurat langsung bunyi di HP Pos & Pengurus';

  @override
  String get introSlide3Highlight2 =>
      'Dibikin gampang banget, enak dibace tua-mude';

  @override
  String get loginTagline =>
      'Patroli satpam ketauan, iuran kecatet, warge tenang.';

  @override
  String get signInCardTitle => 'Masuk jadi Warge / Pengurus';

  @override
  String get signInCardSubtitle =>
      'Pake akun Google ente biar cepet masuk kagak pake ribet sandi lagi.';

  @override
  String get signInGoogle => 'Lanjut pake Google';

  @override
  String get signingInGoogle => 'Lagi nyambungin akun Google...';

  @override
  String get emailSignInLink => 'Masuk pake email';

  @override
  String get emailSignInTitle => 'Masuk pake email';

  @override
  String get emailSignInBody =>
      'Cume buat akun nyang dibikinin pengelola aplikasi. Warge ame pengurus masuk pake Google.';

  @override
  String get emailSignInEmailLabel => 'Email';

  @override
  String get emailSignInPasswordLabel => 'Kate sandi';

  @override
  String get emailSignInSubmit => 'Masuk';

  @override
  String get emailSignInBusy => 'Lagi nyambungin akun...';

  @override
  String get emailSignInWrong => 'Email ape kate sandinye salah.';

  @override
  String get emailSignInTooMany =>
      'Kebanyakan nyoba. Tunggu berape menit, terus coba lagi.';

  @override
  String get emailSignInDisabled =>
      'Masuk pake email belon aktif di server. Pake akun Google aje.';

  @override
  String get orGuardDivider => 'atau masuk petugas';

  @override
  String get guardShiftMode => 'Masuk jadi Satpam (PIN 6 angka)';

  @override
  String get registerHousePill => 'Daftarin rumah';

  @override
  String get installAppPill => 'Pasang aplikasi';

  @override
  String get firstTimeTitle => 'Baru pertame kali nih?';

  @override
  String get firstTimeSubtitle =>
      'Pengurus bikin komplek cume 2 menit. Pengurus laen, satpam, ame warge tinggal buka link undangan.';

  @override
  String get createComplex => 'Bikin komplek baru';

  @override
  String get joinComplex => 'Punye link undangan? Gabung nyok';

  @override
  String get demoRoleWarga => 'Warge';

  @override
  String get demoRoleSatpam => 'Satpam';

  @override
  String get demoRolePengurus => 'Pengurus';

  @override
  String get navHome => 'Depan';

  @override
  String get navBills => 'Tagihan';

  @override
  String get navReport => 'Lapor';

  @override
  String get navMore => 'Laennye';

  @override
  String get switchToAdmin => 'Panel Pengurus';

  @override
  String get switchToResident => 'Mode Warge';

  @override
  String duesForMonth(String monthLabel) {
    return 'Iuran $monthLabel';
  }

  @override
  String get statusPaid => 'Lunas';

  @override
  String get statusPendingShort => 'Nunggu';

  @override
  String get statusUnpaidShort => 'Belon bayar';

  @override
  String get statusUnpaidTiny => 'Belon';

  @override
  String get heroPaidSubtitle =>
      'Makasih ye udeh ikut jage komplek biar aman ame bersih.';

  @override
  String get heroPendingSubtitle =>
      'Bukti transfer ente lagi dicocokin ame mutasi rekening.';

  @override
  String heroUnpaidSubtitle(int unpaidCount) {
    return 'Rumah ente masuk $unpaidCount rumah nyang belon bayar bulan ini.';
  }

  @override
  String housesPaidProgress(int paidCount, int activeHouseCount) {
    return '$paidCount dari $activeHouseCount rumah udeh lunas';
  }

  @override
  String get payNow => 'Bayar sekarang nyok';

  @override
  String get payShort => 'Bayar';

  @override
  String get viewBillDetails => 'Liat rincian tagihan';

  @override
  String get quickTileBills => 'Tagihan';

  @override
  String get quickTileReport => 'Lapor';

  @override
  String get quickTileCash => 'Duit Kas';

  @override
  String get quickTileRating => 'Rating';

  @override
  String get quickTileInfo => 'Info';

  @override
  String get scheduleToday => 'Ari ini';

  @override
  String get scheduleTomorrow => 'Besok';

  @override
  String get menuGroupHome => 'Rume aye';

  @override
  String get menuGroupDues => 'Iuran & duit kas';

  @override
  String get menuGroupComplex => 'Komplek & satpam';

  @override
  String get guardPointsThisMonth => 'Poin bulan ini';

  @override
  String get guardResidentRating => 'Rating warge';

  @override
  String get guardGroupDuty => 'Tugas jage';

  @override
  String get guardGroupSchedule => 'Jadwal & izin';

  @override
  String get guardGroupPay => 'Gaji & poin';

  @override
  String get securityCoordinator => 'Koordinator keamanan';

  @override
  String get menuGroupApp => 'Setelan & laennye';

  @override
  String get announcementRead => 'Udeh dibace';

  @override
  String get announcementNew => 'Baru nih';

  @override
  String get announcementSensitiveWarning =>
      'Ati-ati: pengumuman ini ade link atawa nomor. Bayar iuran cuman ke rekening nyang ada di halaman bayar aplikasi.';

  @override
  String get announcementHeldLabel => 'Nunggu disetujuin pengurus laen';

  @override
  String emergencyIdleLabel(int totalSeconds) {
    return 'DARURAT · tahan $totalSeconds detik';
  }

  @override
  String emergencyTapHint(int totalSeconds) {
    return 'Tahan $totalSeconds detik jangan dilepas';
  }

  @override
  String emergencyHoldingLabel(int remainingSeconds) {
    return 'Nahan darurat... ($remainingSeconds dtk)';
  }

  @override
  String get kasTitle => 'Duit kas komplek';

  @override
  String get totalCashNow => 'Total duit kas komplek sekarang';

  @override
  String get cashInLabel => 'Duit Masuk';

  @override
  String get cashOutLabel => 'Duit Keluar';

  @override
  String get cashInShort => 'Masuk';

  @override
  String get cashOutShort => 'Keluar';

  @override
  String get cashBalanceLabel => 'Saldo Kas';

  @override
  String get cashflowChartTitle => 'Grafik Duit Kas & Pantauan Kejanggalan';

  @override
  String get cashflowHealthyBadge => 'Duit Kas Aman';

  @override
  String cashflowAlertBadge(int count) {
    return '$count Mesti Dicek';
  }

  @override
  String get cashflowTapMonthHint =>
      'Pencet bulan di bawah buat liat detail duit masuk, keluar, ame saldo akhir kas.';

  @override
  String cashflowSummaryMonth(String fullMonthName) {
    return 'Ringkasan $fullMonthName';
  }

  @override
  String get adminPanelTitle => 'Panel Pengurus';

  @override
  String get adminVerifyTitle => 'Cek bukti transfer';

  @override
  String get adminVerifySubtitle =>
      'Cocokin transfer warge ame mutasi rekening';

  @override
  String get acceptMatchedBtn => 'Terime nyang cocok';

  @override
  String get adminSectionActionCenter => 'Mesti diurus';

  @override
  String get adminSectionHousesResidents => 'Rumah & warge';

  @override
  String get adminSectionDuesMutations => 'Iuran & mutasi';

  @override
  String get adminSectionSchedulePatrol => 'Jadwal & patroli';

  @override
  String get adminSectionFinanceReports => 'Keuangan & laporan';

  @override
  String get adminSectionComplaintsNotices => 'Keluhan & pengumuman';

  @override
  String get adminSectionCommitteeSettings => 'Pengurus & setelan';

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
  String get alreadyTransferredBtn => 'Saye udeh transfer, kirim bukti';

  @override
  String get viewDigitalReceiptBtn => 'Liat kuitansi digital';

  @override
  String get officialReceiptBadge => 'Kuitansi Resmi · Udeh Dicek';

  @override
  String get sendProofBtn => 'Kirim bukti';

  @override
  String sendBatchReceiptsBtn(int count) {
    return 'Kirim Paket $count Struk';
  }

  @override
  String get reportComplaintTitle => 'Lapor keluhan';

  @override
  String get complaintsListTitle => 'Keluhan warge';

  @override
  String get reportNewBtn => 'Lapor baru';

  @override
  String get noComplaintsTitle => 'Belon ade keluhan warge';

  @override
  String get createFirstReportBtn => 'Bikin laporan pertame';

  @override
  String get submitReportBtn => 'Kirim laporan';

  @override
  String get beforePhotoTitle => 'Poto kondisi sebelonnye (before)';

  @override
  String get beforePhotoSubtitle =>
      'Poto ngebantu satpam ame pengurus langsung cek ke lokasi.';

  @override
  String get afterPhotoTitle => 'Poto sesudahnye (after)';

  @override
  String get afterPhotoSubtitle =>
      'Wajib ambil poto bukti abis masalah beres ditanganin.';

  @override
  String get sirenActiveBadge => 'SIRINE POS & KOORDINATOR NYALE';

  @override
  String callGuardPost(String phoneSuffix) {
    return 'Telpon Pos Satpam$phoneSuffix';
  }

  @override
  String get callEmergency112 => 'Telpon 112 (Ambulans / Damkar / Polisi)';

  @override
  String get cancelFalseAlarmBtn => 'Batalin (salah pencet)';

  @override
  String get infoCctvTitle => 'Info & CCTV komplek';

  @override
  String guardRatingTitle(String period) {
    return 'Rating satpam $period';
  }

  @override
  String noGuardsOnDutyTitle(String period) {
    return 'Belon ade satpam nyang jage di $period';
  }

  @override
  String get alreadyRatedNotice =>
      'Rumah ente udeh ngirim penilaian periode ini';

  @override
  String guardRatingClosedNotice(String startDay, String endDay, String month) {
    return 'Penilaian dibuka tanggal $startDay–$endDay $month';
  }

  @override
  String guardRatingOpenUntil(String endDay, String month) {
    return 'Penilaian dibuka ampe $endDay $month';
  }

  @override
  String guardRatingOpensButton(String startDay, String month) {
    return 'Dibuka tanggal $startDay $month';
  }

  @override
  String get profileMoreTitle => 'Profil & menu laennye';

  @override
  String get switchToAdminMode => 'Pindah ke Mode Pengurus';

  @override
  String get menuCashAndReports => 'Duit kas & laporan keuangan komplek';

  @override
  String get menuPaymentHistory => 'Riwayat bayar & kuitansi';

  @override
  String get menuAllHousesStatus => 'Status iuran semue rumah';

  @override
  String menuAllHousesCount(int count) {
    return 'Status iuran $count rumah';
  }

  @override
  String get menuAllAnnouncements => 'Semue pengumuman komplek';

  @override
  String get menuCctvAndContacts => 'CCTV, grup WA & nomor penting';

  @override
  String get menuMonthlyGuardRating => 'Rating satpam bulanan';

  @override
  String get menuRegisterTenant => 'Daftarin nyang ngontrak';

  @override
  String get menuNotificationSettings => 'Setelan notifikasi';

  @override
  String get menuReportIssue => 'Laporin kendale & masukan';

  @override
  String get menuInstallGuide => 'Cara pasang aplikasi ke layar depan';

  @override
  String get menuPrivacyPolicy => 'Kebijakan privasi';

  @override
  String get privacyPolicyCopied =>
      'Alamat kebijakan privasi udah disalin. Tempel di browser.';

  @override
  String get menuSwitchAccount => 'Ganti akun / keluar';

  @override
  String get allHousesStatusTitle => 'Status iuran semue rumah';

  @override
  String get myHouseTitle => 'Rumah ente';

  @override
  String get aboutThisPageTitle => 'Soal halaman ini';

  @override
  String allHousesPrivacyInfo(String house) {
    return 'Cuman nampilin nomor rumah ame status biar privasi warga kejaga. Rumah ente ($house) ditandain bingkai tebel.';
  }

  @override
  String get registerTenantTitle => 'Daftarin nyang ngontrak';

  @override
  String get notificationSettingsTitle => 'Setelan notifikasi';

  @override
  String get installGuideTitle => 'Pasang aplikasi ke layar depan';

  @override
  String get waitingAdminApprovalBadge => 'Nunggu persetujuan pengurus';

  @override
  String get backToLoginDemoBtn => 'Balik ke Masuk / Cobe demo';

  @override
  String get paymentHistoryTitle => 'Riwayat pembayaran';

  @override
  String get financeAndSpecialDuesTitle => 'Laporan keuangan & iuran tambahan';

  @override
  String get noMonthlyReportsTitle => 'Belon ade laporan bulanan';

  @override
  String get noSpecialDuesTitle => 'Belon ade iuran tambahan';

  @override
  String get complaintDetailTitle => 'Detail keluhan';

  @override
  String get reopenComplaintBtn => 'Masalah belon beres? Buka lagi';

  @override
  String get announcementsTitle => 'Pengumuman komplek';

  @override
  String get activeResidentScoreTitle => 'Skor Warge Aktif';

  @override
  String get feedbackTitle => 'Laporin kendale & masukan';

  @override
  String get sendToDevAndAdminBtn => 'Kirim ke developer & pengurus';

  @override
  String get communityModulesTitle => 'Modul komunitas warge';

  @override
  String get guardPostTitle => 'Pos Satpam';

  @override
  String get noRoundYet => 'Belon ade ronde';

  @override
  String patrolRoundLabel(int roundNumber) {
    return 'Patroli Ronde $roundNumber';
  }

  @override
  String get notCheckedInShift => 'Belon masuk shift';

  @override
  String get notOnDuty => 'Lagi kagak jage';

  @override
  String get noCheckpointsYet => 'Belon ade pos patroli';

  @override
  String get askAdminAddCheckpoint =>
      'Minte pengurus tambahin titik pos dulu ye';

  @override
  String photoCheckpointBtn(String checkpointName) {
    return 'Poto $checkpointName';
  }

  @override
  String roundCompleteLabel(String roundLabel) {
    return '$roundLabel komplit';
  }

  @override
  String get guardMenuShiftSchedule => 'Jadwal shift & tawaran ganti';

  @override
  String get guardMenuPatrolHistory => 'Riwayat patroli & sanggahan';

  @override
  String get guardMenuEntrustedHouses => 'Rumah titipan (rahasie pos)';

  @override
  String get guardMenuComplaints => 'Tugas keluhan warge';

  @override
  String get guardMenuExtraActivity => 'Lapor kegiatan tambahan (+5 poin)';

  @override
  String get guardMenuShiftSwap => 'Tuker shift / Minte izin';

  @override
  String get guardMenuPayslip => 'Slip gaji bulanan';

  @override
  String get guardMenuCashAdvance => 'Ajukin kasbon';

  @override
  String get guardMenuEmergency => 'Penanganan darurat pos';

  @override
  String get guardMenuRules => 'Aturan tugas & poin satpam';

  @override
  String get guardSwitchAccountBtn => 'Ganti akun / keluar pos';

  @override
  String get guardEndShiftConfirmTitle => 'Udahan shift?';

  @override
  String get fieldGuardMonthlySalary => 'Gaji pokok sebulan';

  @override
  String patrolCameraTitle(String checkpointName) {
    return 'Kamera Patroli · $checkpointName';
  }

  @override
  String get extraActivityTitle => 'Lapor kegiatan tambahan';

  @override
  String get shiftSwapTitle => 'Tuker shift / Minte izin';

  @override
  String get payslipTitle => 'Slip gaji bulanan';

  @override
  String get gateAndLogbookTitle => 'Pos gerbang & buku mutasi';

  @override
  String get pointsAndRatingTitle => 'Poin & rating bulan ini';

  @override
  String get cashAdvanceTitle => 'Ajukin kasbon';

  @override
  String get guardRulesTitle => 'Aturan tugas & poin satpam';

  @override
  String get submitRequestBtn => 'Kirim pengajuan';

  @override
  String get submitCashAdvanceBtn => 'Kirim pengajuan kasbon';

  @override
  String get saveToLogbookBtn => 'Simpen ke buku mutasi';

  @override
  String get notMeLockPinBtn => 'Bukan saye (Kunci PIN)';

  @override
  String get takeThisShiftBtn => 'Ambil shift ini';

  @override
  String get markHandledAndLogBtn => 'Tandain beres ditanganin & catet mutasi';

  @override
  String get activeEmergencyAlarmBadge => 'ALARM DARURAT NYALE';

  @override
  String get noActiveEmergencyLabel => 'Kagak ade panggilan darurat sekarang';

  @override
  String get noActiveComplaintsTask => 'Kagak ade tugas keluhan aktif';

  @override
  String get proportionalBaseSalary => 'Gaji pokok proporsional';

  @override
  String get patrolDeduction => 'Potongan patroli';

  @override
  String get netTakeHomePay => 'Total diterime bersih';

  @override
  String get adminShiftPatrolApprovalTitle =>
      'Persetujuan pengganti shift & patroli ditandain';

  @override
  String get adminDualApprovalExpenseTitle =>
      'Pengeluaran butuh ACC pengurus kedue (>Rp1 jt)';

  @override
  String get adminTotalCash => 'Total kas';

  @override
  String adminPendingTransfers(int count) {
    return '$count bukti transfer';
  }

  @override
  String adminUnpaidCount(int count) {
    return '$count belon bayar';
  }

  @override
  String get createComplexTitle => 'Bikin komplek baru';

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
  String get repeatPinLabel => 'Ulangin PIN';

  @override
  String get savePinBtn => 'Simpen PIN';

  @override
  String onboardingStepProgress(int current, int total) {
    return 'Langkah $current dari $total';
  }

  @override
  String valRequired(String fieldName) {
    return '$fieldName mesti diisi ye.';
  }

  @override
  String get valTextUnclear =>
      'Laporannye belon bisa dimengerti. Tulis masalah ame tempatnye, misalnye: Lampu jalan mati di depan blok B.';

  @override
  String valMinChars(String fieldName, int minLength) {
    return '$fieldName paling kagak $minLength huruf.';
  }

  @override
  String valMaxChars(String fieldName, int maxLength) {
    return '$fieldName paling banyak $maxLength huruf.';
  }

  @override
  String valPhoneChars(String fieldName) {
    return '$fieldName cume boleh angka, spasi, +, atau tanda setrip.';
  }

  @override
  String valPhoneInvalid(String fieldName) {
    return 'Format $fieldName kagak bener nih (pake 08... atau +628..., 10–14 angka).';
  }

  @override
  String valEmailInvalid(String fieldName) {
    return 'Format $fieldName kagak bener nih (contoh: nama@email.com).';
  }

  @override
  String valNameNeedLetter(String fieldName) {
    return '$fieldName mesti ade hurufnye.';
  }

  @override
  String valNameChars(String fieldName) {
    return '$fieldName cume boleh huruf, spasi, titik, kome, atau tanda petik.';
  }

  @override
  String get valPlateRequired => 'Pelat nomor mesti diisi ye.';

  @override
  String get valPlateInvalid =>
      'Format pelat nomor kagak bener nih (contoh: B 1234 ABC).';

  @override
  String get valPinRequired => 'PIN 6 angka mesti diisi ye.';

  @override
  String get valPinSixDigits => 'PIN mesti 6 angka ye.';

  @override
  String valAmountTooBig(String fieldName, String maxFormatted) {
    return '$fieldName kegedean (paling gede $maxFormatted).';
  }

  @override
  String valAmountInvalid(String fieldName) {
    return '$fieldName mesti angka nyang bener ye.';
  }

  @override
  String valAmountPositive(String fieldName) {
    return '$fieldName mesti lebih dari Rp0 ye.';
  }

  @override
  String valAmountMin(String fieldName, String minFormatted) {
    return '$fieldName paling kecil $minFormatted.';
  }

  @override
  String valAmountMax(String fieldName, String maxFormatted) {
    return '$fieldName paling gede $maxFormatted.';
  }

  @override
  String get valComplexNameMin => 'Name komplek paling kagak 3 huruf.';

  @override
  String get valFillBlock => 'Isi bloknye';

  @override
  String get valHouseNumberHint => 'Contoh 12 atau 12A';

  @override
  String get valEnterDigits => 'Isi angkanye';

  @override
  String get valAtLeastOneFee => 'Isi paling kagak satu iuran bulanan ye.';

  @override
  String get valPinMismatch => 'PIN ame ulangin PIN belon same nih.';

  @override
  String get pickFromContactsTooltip => 'Pilih dari Kontak HP';

  @override
  String get photoZoomViewLabel => 'Liat';

  @override
  String get createComplexHeadline => 'Isi ini dulu aje, sisenye bisa entar';

  @override
  String get createComplexSubtitle =>
      'Ente jadi Ketue. Isi rume ente ame rekening tujuan transfer. Titik patroli, jadwal satpam, ame aturan laen bisa ditambahin ntar.';

  @override
  String get fieldComplexName => 'Name komplek';

  @override
  String get hintComplexName => 'Contoh: Perumahan Griya Asri';

  @override
  String get fieldYourName => 'Name ente';

  @override
  String get hintGoogleAccountName => 'Sesuai akun Google';

  @override
  String get helperFounderHouse =>
      'Rumah ente sendiri. Pengurus juge warge dan ikut bayar iuran.';

  @override
  String get sectionMonthlyDuesPerHouse => 'Iuran per rumah tiap bulan';

  @override
  String get helperFirstBillNextMonth =>
      'Tagihan pertame keluar buat bulan ini. Isi 0 kalo kagak ade.';

  @override
  String get btnCreatingComplex => 'Lagi bikin komplek...';

  @override
  String get btnCreateComplex => 'Bikin komplek';

  @override
  String get fieldBlock => 'Blok';

  @override
  String get hintBlock => 'A';

  @override
  String get fieldHouseNumber => 'Nomor rumah';

  @override
  String get hintHouseNumber => '12';

  @override
  String get joinCodeHeadline => 'Tempel link atau ketik kodenye';

  @override
  String get joinCodeSubtitle =>
      'Link dikirim pengurus lewat WhatsApp. Warge juge bisa scan poster QR di pos.';

  @override
  String get fieldInviteLinkOrCode => 'Link atau kode undangan';

  @override
  String get hintInviteCode => 'Contoh: K7MP4QRA';

  @override
  String get fieldWhatsappOptional => 'Nomor WhatsApp (kalo ade)';

  @override
  String btnJoinAsPosition(String position) {
    return 'Gabung jadi $position';
  }

  @override
  String get fieldPosQrCode => 'Kode QR HP pos (8 karakter)';

  @override
  String get hintEnterSixDigitPin => 'Masukin 6 angka PIN';

  @override
  String get fieldComplexCode => 'Kode komplek';

  @override
  String get hintComplexCode => 'Contoh: MELATI';

  @override
  String get fieldFullNameKtp => 'Name lengkap sesuai KTP';

  @override
  String get hintPersonNameExample => 'Contoh: Bang Hendro';

  @override
  String get fieldActiveWhatsapp => 'Nomor WhatsApp aktif';

  @override
  String get hintPhoneExample => 'Contoh: 0812-8899-8737';

  @override
  String get fieldActiveEmailOptional => 'Email aktif (kalo ade)';

  @override
  String get hintEmailExample => 'nama@email.com';

  @override
  String get fieldTenantName => 'Name nyang ngontrak';

  @override
  String get hintTenantName => 'Contoh: Bang Rizky';

  @override
  String get fieldTenantPhone => 'Nomor HP / WhatsApp nyang ngontrak';

  @override
  String get fieldTenantEmailOptional => 'Email nyang ngontrak (kalo ade)';

  @override
  String get hintTenantEmail => 'penyewa@email.com';

  @override
  String get fieldReceiptAmount => 'Nominal struk ini';

  @override
  String get fieldNoteOptional => 'Catetan (kalo ade)';

  @override
  String get hintPayNextMonth => 'Misal: bayar sekalian bulan depan';

  @override
  String get fieldDescribeComplaint => 'Ceritain keluhannye';

  @override
  String get hintDescribeComplaint =>
      'Contoh: Lampu jalan deket blok B mati dari kemaren malem';

  @override
  String get fieldFeedbackOptional => 'Masukan atau pujian (kalo ade)';

  @override
  String guardCommentLabel(String name) {
    return 'Komentar buat $name (kalo ade)';
  }

  @override
  String get guardCommentHint => 'Contoh: ramah, gesit bukain portal';

  @override
  String get fieldLicensePlate => 'Pelat nomor';

  @override
  String get hintLicensePlate => 'Contoh: B 1026 EZP';

  @override
  String get fieldVehicleTypeNote => 'Jenis / warne kendaraan (kalo ade)';

  @override
  String hintSearchHouse(String exampleHouse) {
    return 'Cari nomor rumah (mis. $exampleHouse)…';
  }

  @override
  String get fieldExplainProof => 'Jelasin bukti ente';

  @override
  String get hintExplainProof =>
      'Contoh: Udeh transfer dari BCA a.n. Budi tanggal 5';

  @override
  String get fieldDescribeIssueOrFeedback => 'Ceritain kendale atau masukan';

  @override
  String get hintAppFeedbackExample =>
      'Contoh: Tombol bayar udeh gampang banget dipake';

  @override
  String get fieldShortNotes => 'Keterangan singkat';

  @override
  String get hintGateBulbExample => 'Contoh: Ganti bohlam gerbang sisi selatan';

  @override
  String get fieldRequestReason => 'Alesan pengajuan';

  @override
  String get hintFamilyEventExample => 'Contoh: Acare keluarge di luar kote';

  @override
  String get fieldAddLogbookNote => 'Tambah catetan jage';

  @override
  String get hintLogbookExample =>
      'Contoh: Portal gerbang lancar, HT & senter komplit';

  @override
  String get fieldCoordinatorExplanation =>
      'Penjelasan singkat buat koordinator';

  @override
  String get hintRainHelpExample =>
      'Contoh: Ujan deres ame bantuin warge kunci gerbang';

  @override
  String get fieldConditionNote => 'Catetan kondisi';

  @override
  String get hintHouseConditionExample =>
      'Contoh: Pager kekunci rapet, lampu teras nyale';

  @override
  String get fieldResolutionNote => 'Catetan penyelesaian';

  @override
  String get hintLampFixedExample =>
      'Contoh: Lampu udeh diganti dan nyale normal';

  @override
  String get fieldFieldHandlingNote => 'Catetan penanganan di lapangan';

  @override
  String get hintAmbulanceCoordExample =>
      'Contoh: Udeh koordinasi ambulans & keluarge';

  @override
  String get fieldCashAdvanceAmount => 'Jumlah kasbon';

  @override
  String get hintCashAdvanceAmount => 'Contoh: 500.000';

  @override
  String get fieldCashAdvancePurpose => 'Keperluan';

  @override
  String get hintCashAdvancePurpose => 'Contoh: Biaye sekolah anak';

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
  String get hintPortalRepair => 'Contoh: Benerin palang portal gerbang';

  @override
  String get fieldNote => 'Catetan';

  @override
  String get fieldBankOrCashBalance => 'Saldo mutasi bank / itung fisik';

  @override
  String get fieldDiscrepancyNote => 'Catetan selisih (kalo ade)';

  @override
  String get fieldSelectGuard => 'Pilih satpam';

  @override
  String get fieldInstructionForGuard => 'Arahan buat satpam';

  @override
  String get hintFixedNormal => 'Contoh: Udeh dibenerin dan jalan normal';

  @override
  String get fieldAnnouncementTitle => 'Judul pengumuman';

  @override
  String get fieldAnnouncementBody => 'Isi pengumuman';

  @override
  String get fieldPosition => 'Jabatan';

  @override
  String get fieldSuccessorAdminName => 'Name pengurus penerus';

  @override
  String get fieldBalanceVerificationNote => 'Catetan cek saldo / selisih';

  @override
  String get hintCsvHouses => 'A,15,Gang Melati';

  @override
  String get fieldFullName => 'Name lengkap';

  @override
  String get hintGuardName => 'Contoh: Bang Agus';

  @override
  String get fieldPhoneNumber => 'Nomor HP';

  @override
  String get fieldGuardName => 'Name satpam';

  @override
  String get fieldGuardWhatsappOptional => 'Nomor WA satpam (kalo ade)';

  @override
  String get fieldCheckpointName => 'Name titik';

  @override
  String get hintCheckpointName => 'Contoh: Gang Mawar';

  @override
  String get fieldBankName => 'Name bank';

  @override
  String get hintBankName => 'Contoh: BCA';

  @override
  String get fieldAccountNumber => 'Nomor rekening';

  @override
  String get fieldAccountHolder => 'Atas name';

  @override
  String get fieldMergePrimaryHouse => 'Gabung ke rumah utame (2 kavling = 1)';

  @override
  String get fieldSearchHouseOrResident => 'Cari nomor rumah atau name warge';

  @override
  String get fieldNewMonthlyRate => 'Tarif baru tiap bulan';

  @override
  String get hintNewMonthlyRate => 'Contoh: 120.000';

  @override
  String get fieldDuesName => 'Name iuran';

  @override
  String get fieldMonthlyAmountPerHouse => 'Nominal per rumah tiap bulan';

  @override
  String get hintSpecialDuesAmount => 'Contoh: 50.000';

  @override
  String get fieldPasteBankCsv => 'Tempel CSV / mutasi rekening BCA';

  @override
  String get fieldAdditionalNoteOptional => 'Catetan tambahan (kalo ade)';

  @override
  String get hintUniqueCodeShortfall => 'Contoh: Kurang kode unik Rp12';

  @override
  String get takeFacePhotoTitle => 'Ambil poto muke';

  @override
  String get takeFacePhotoSubtitle =>
      'Muke ngadep kamera, kagak pake topi/masker';

  @override
  String get pickFromGalleryTitle => 'Pilih dari galeri';

  @override
  String get guardCheckInTitle => 'Masuk shift satpam';

  @override
  String get dialogRecordExpenseTitle => 'Catet duit keluar';

  @override
  String get dialogRecordOtherIncomeTitle => 'Catet duit masuk laen';

  @override
  String get dialogAccountTransferTitle => 'Transfer antar rekening';

  @override
  String get dialogReconcileBalanceTitle => 'Rekonsiliasi saldo';

  @override
  String get dialogAssignToGuardTitle => 'Tugassin ke satpam';

  @override
  String get markImportantAnnouncement => 'Tandain pengumuman penting';

  @override
  String get flagCommunityVoting => 'Kegiatan & Voting warge';

  @override
  String get flagGateGuestbook => 'Buku tamu di pos gerbang';

  @override
  String get flagEntrustedHouses => 'Titip Rumah';

  @override
  String get flagNeighborHelp => 'Tolong-menolong & Pinjem Barang';

  @override
  String get flagResidentDirectory => 'Usahe Warge (Direktori)';

  @override
  String get flagGangCompetition => 'Lombe Gang & Hadiah Warge Paling Aktif';

  @override
  String get flagNightWatchNews => 'Ronde Warge & Kabar Warge';

  @override
  String get flagCommitteeAppreciation =>
      'Apresiasi Pengurus (Warge ke Pengurus)';

  @override
  String get dialogAddGuardTitle => 'Tambah satpam';

  @override
  String get dialogCreateSpecialDuesTitle => 'Bikin iuran tambahan';

  @override
  String get dialogDuesPeriodTitle => 'Perpanjang masa berlaku iuran';

  @override
  String get dialogRegistrationRejectedTitle => 'Pendaftaran ditolak';

  @override
  String get adminAuditLogTitle => 'Log Audit Pengurus';

  @override
  String get dialogNotYouCheckInTitle => 'Bukan ente nyang masuk shift?';

  @override
  String get cashAdvanceShortTitle => 'Kasbon';

  @override
  String get dialogAddVehicleTitle => 'Tambah kendaraan rumah';

  @override
  String get dialogDeleteAccountTitle => 'Hapus akun & data pribadi?';

  @override
  String get registerHouseTitle => 'Daftarin rumah ente';

  @override
  String get waitingApprovalTitle => 'Nunggu persetujuan';

  @override
  String get fieldOpeningAccount => 'Rekening';

  @override
  String get fieldOpeningAmount => 'Saldo (Rp)';

  @override
  String get hintOpeningAmount => 'Contoh: 2500000';

  @override
  String get openingEstimatedTitle => 'Masih kira-kira';

  @override
  String get fieldLinkTitle => 'Judul';

  @override
  String get fieldEmergencyContactName => 'Nama kontak darurat';

  @override
  String get fieldEmergencyContactPhone => 'Nomer kontak darurat';

  @override
  String get profileWaReminderTitle => 'Pengingat iuran lewat WhatsApp';

  @override
  String get profileWaReminderSubtitle => 'Dikirim sebelon jatoh tempo.';

  @override
  String get profileCompletionTitle => 'Lengkapin data diri';

  @override
  String get removeReasonLabel => 'Alesan';

  @override
  String get rejectReasonLabel => 'Alesan ditolak';

  @override
  String get rotateCodeDialogTitle => 'Ganti kode komplek?';

  @override
  String get complexSetupTitle => 'Persiapan komplek';

  @override
  String get payMonthsLabel => 'Pilih berape bulan';

  @override
  String payMonthsChip(int count) {
    return '$count bln';
  }

  @override
  String payMonthsNotIssued(int count) {
    return 'Baru $count bulan tagihan yang keluar; bulan depannye belon bisa dibayar duluan.';
  }

  @override
  String payMonthsPending(String months) {
    return '$months lagi dicek bendahara.';
  }

  @override
  String get payBankLabel => 'Rekening tujuan komplek';

  @override
  String get payExactNominalLabel => 'Transfer pas nominal ini';

  @override
  String get payCopyBtn => 'Salin';

  @override
  String payAccountCopied(String bank) {
    return 'Nomor rekening $bank udah disalin.';
  }

  @override
  String get payCopyAccountTooltip => 'Salin nomor rekening';

  @override
  String payCopied(String amount) {
    return 'Nominal $amount udeh disalin.';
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
    return 'Udeh dipotong saldo titipan $amount';
  }

  @override
  String get payProofTitle => 'Bukti transfer & nominal';

  @override
  String get payNeedsAction => 'Perlu aksi elu';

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
  String get payScanning => 'Lagi mindai teks bukti transfer...';

  @override
  String get payNoProofYet => 'Belon ada bukti transfer, pencet Galeri/Kamera';

  @override
  String get payProofAttached => 'Bukti udeh dilampirin';

  @override
  String get payProofView => 'Liat';

  @override
  String get payOcrUnread =>
      'Nominal belon kebaca otomatis, isi jumlah di bawah';

  @override
  String payOcrDetails(String amount, String date, String ref, String status) {
    return '$amount · $date · Ref $ref · $status';
  }

  @override
  String get payOcrStatusSucceeded => 'Berhasil';

  @override
  String get payOcrStatusInProgress => 'Lagi diproses';

  @override
  String get payOcrStatusFailed => 'Gagal';

  @override
  String get payOcrStatusManual => 'Perlu dicek manual';

  @override
  String get payDateUnread => 'Tanggal kagak kebaca';

  @override
  String get payRemoveProof => 'Hapus bukti';

  @override
  String get payRescanOcr => 'Pindai lagi';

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
      'Catetan (opsional, misalnye udeh termasuk kebersihan)';

  @override
  String get paySubmitBtn => 'Kirim bukti bayar';

  @override
  String payHintNoProofNoAmount(String amount) {
    return 'Lampirin bukti transfer terus isi jumlah paling kagak $amount.';
  }

  @override
  String get payHintNoProof =>
      'Lampirin bukti transfer (Galeri atau Kamera) dulu.';

  @override
  String get payHintOcrFailed =>
      'Struk nunjukin transfer GAGAL. Lampirin bukti transfer yang berhasil.';

  @override
  String get payHintBatchMissing => 'Isi nominal di tiap struk dulu.';

  @override
  String payHintBatchBelowMin(String amount) {
    return 'Total semua struk paling kagak $amount sesuai total tagihan.';
  }

  @override
  String payHintBelowMin(String amount) {
    return 'Jumlah transfer paling kagak $amount sesuai total tagihan. Transfer lebih dari sekali? Pake \"Banyak\".';
  }

  @override
  String get payWarnReused =>
      'Foto bukti ini pernah dikirim. Pastiin bukan struk lama; bendahara bakal ngecek.';

  @override
  String get payWarnInProgress =>
      'Struk statusnye \"Lagi diproses\". Pastiin transfer udeh berhasil sebelon ngirim.';

  @override
  String payWarnOcrMismatch(String amount) {
    return 'Nominal di struk ($amount) beda ama yang elu isi. Bendahara bakal nyocokin manual.';
  }

  @override
  String payWarnNoUniqueCode(String code) {
    return 'Tanpa kode unik +Rp$code, bendahara nyocokin transfer manual jadi verifikasi bisa lebih lama.';
  }

  @override
  String payWarnDateFuture(String date) {
    return 'Tanggal struk ($date) ada di masa depan. Pastiin fotonye bener; bendahara bakal ngecek.';
  }

  @override
  String payWarnDateOld(String date, String month) {
    return 'Tanggal struk ($date) jauh sebelon tagihan $month. Pastiin bukan struk lama; bendahara bakal ngecek.';
  }

  @override
  String payWarnOtherAccount(String account) {
    return 'Struk kayaknye ke rekening $account, bukan rekening yang dipilih.';
  }

  @override
  String paySwitchAccountBtn(String account) {
    return 'Pilih $account';
  }

  @override
  String payOverpaid(String amount) {
    return 'Kelebihan $amount masuk saldo titipan rumah abis diverifikasi.';
  }

  @override
  String get payOverpayTitle => 'Jumlah transfer jauh di atas tagihan';

  @override
  String payOverpayBody(String amount, String bill) {
    return 'Elu ngisi $amount, padahal tagihannye $bill. Kalo bener, kelebihannye masuk saldo titipan rumah abis diverifikasi bendahara.';
  }

  @override
  String get payOverpayFix => 'Benerin jumlah';

  @override
  String get payOverpayConfirm => 'Iye, bener';

  @override
  String get paySubmitted => 'Bukti udeh kekirim! Tagihan nunggu verifikasi.';

  @override
  String get paySubmittedOffline =>
      'Bukti kesimpen di HP terus bakal dikirim otomatis pas online.';

  @override
  String get payNoAccount =>
      'Rekening tujuan transfer belon diisi pengurus. Sementara iuran dibayar tunai ke pengurus terus dicatet di aplikasi.';

  @override
  String get payNothingDue => 'Kagak ada tagihan yang perlu dibayar sekarang.';

  @override
  String payNothingDuePending(String note) {
    return 'Kagak ada tagihan laen yang perlu dibayar. $note';
  }

  @override
  String payCoveredByCredit(String months, String amount) {
    return 'Tagihan $months udeh ketutup saldo titipan rumah ($amount). Kagak perlu transfer.';
  }

  @override
  String payBatchTotal(int count) {
    return 'Jumlah yang ditransfer ($count struk)';
  }

  @override
  String payBatchMinMet(String amount) {
    return 'Min. $amount udeh cukup';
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
  String get payBatchOcrUnread => 'Nominal kagak kebaca · isi manual';

  @override
  String get payBatchRemove => 'Hapus struk';

  @override
  String payDuplicatesSkipped(int count) {
    return '$count foto dobel dilewatin otomatis.';
  }

  @override
  String get unsyncedQueueLogoutTitle => 'Ada data belon kekirim';

  @override
  String unsyncedQueueLogoutBody(int count) {
    return 'Masih ada $count data offline yang belon kekirim ke server. Data ntu tetep disimpen di HP ini dan kekirim otomatis pas situ masuk lagi pake akun yang sama. Akun laen kagak bisa liat atau ngirim. Kalo kagak masuk lagi dalem 30 hari, data ntu dihapus.';
  }

  @override
  String get unsyncedQueueLogoutConfirm => 'Tetep keluar';

  @override
  String get fieldHouseWatchSelectHouse => 'Pilih rumah';

  @override
  String get fieldHouseWatchEmergencyContactOptional =>
      'Kontak darurat (kalo ade)';

  @override
  String get hintHouseWatchEmergencyContact =>
      'Conto: 0812xxxx atawa sodare di blok sebelah';

  @override
  String get fieldHouseWatchNotesOptional => 'Catetan buat satpam (kalo ade)';

  @override
  String get hintHouseWatchNotes =>
      'Conto: lampu teras nyala otomatis, kunci dititipin ke sodare';

  @override
  String get fieldGuardPinOptional =>
      'PIN 6 angka (opsional — kosongin aje buat diacak otomatis)';

  @override
  String get hintGuardPinExample => 'Conto: 739204';

  @override
  String get fieldGuardNewPinSixDigits => 'PIN baru 6 angka';

  @override
  String get adminAddGuardTitle => 'Tambah satpam';

  @override
  String get adminPosQrTitle => 'Bikin QR HP Pos';

  @override
  String get adminPublishScheduleTitle => 'Terbitin jadwal shift';

  @override
  String get cancelRegistrationBtn => 'Batalin pendaftaran';

  @override
  String get cancelRegistrationConfirmTitle => 'Batalin pendaftaran rumah?';

  @override
  String get cancelRegistrationConfirmBody =>
      'Pengajuan rumah lu bakal dibatalin biar bisa daftar di komplek laen atawa mulai ulang.';

  @override
  String get cancelRegistrationConfirmAction => 'Iye, batalin';

  @override
  String get cancellingRegistrationLabel => 'Ngebatalin...';

  @override
  String get editShortLabel => 'Ubah';

  @override
  String get addShortLabel => 'Tambah';

  @override
  String registeredVehiclesCount(int count) {
    return 'Kendaraan kedaftar ($count)';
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
  String get hintVehicleBrandModel => 'Conto: Avanza, Beat';

  @override
  String get dialogRemoveVehicleTitle => 'Hapus kendaraan?';

  @override
  String dialogRemoveVehicleBody(String plate, String model) {
    return 'Hapus $plate ($model) dari daftar kendaraan rumah lu?';
  }

  @override
  String get vehicleRemovedSuccess => 'Kendaraan udeh dihapus.';

  @override
  String get saveShortLabel => 'Simpen';

  @override
  String get deleteShortLabel => 'Hapus';

  @override
  String get caTitle => 'Akses pengurus';

  @override
  String get caInfo =>
      'Semua pengurus bisa ngatur semua fitur. Pengeluaran gede tetep kudu disetujuin pengurus laen, dan kagak ada yang nyetujuin bayaran rumahnye sendiri.';

  @override
  String get caCanManage => 'Bisa ngatur semua fitur';

  @override
  String get caReadOnly => 'Baca doang';

  @override
  String get caYou => 'Situ';

  @override
  String get caAuditorToggle => 'Pemeriksa kas ikut ngatur';

  @override
  String get caAuditorToggleHelp =>
      'Kalo mati, pemeriksa kas cuman bisa ngeliat ama nandain pemeriksaan laporan.';

  @override
  String get caAuditorOn => 'Pemeriksa kas sekarang bisa ngatur semua fitur.';

  @override
  String get caAuditorOff => 'Pemeriksa kas balik baca doang.';

  @override
  String get caRemoveAction => 'Berentiin';

  @override
  String caRemoveTitle(String name) {
    return 'Berentiin $name?';
  }

  @override
  String caRemoveBody(String name) {
    return 'Usulan ini kudu disetujuin pengurus laen dalem 7 hari. Abis disetujuin, akses pengurus $name langsung berenti.';
  }

  @override
  String get caReasonLabel => 'Alesan';

  @override
  String get caReasonHint => 'Contoh: kagak aktif tiga bulan';

  @override
  String get caReasonTooShort => 'Tulis alesan paling sedikit 5 huruf.';

  @override
  String get caSendProposal => 'Kirim usulan';

  @override
  String get caProposalSent =>
      'Usulan dikirim. Nungguin persetujuan pengurus laen.';

  @override
  String get caResignAction => 'Mundur dari pengurus';

  @override
  String get caResignTitle => 'Mundur dari pengurus?';

  @override
  String get caResignBody =>
      'Akses pengurus situ berenti hari ini. Data yang udeh situ catet tetep kesimpen.';

  @override
  String get caResignConfirm => 'Iye, mundur';

  @override
  String get caResignDone => 'Situ udeh mundur dari pengurus.';

  @override
  String get caPendingTitle => 'Usulan nungguin persetujuan';

  @override
  String caPendingItem(String requester, String target, String reason) {
    return '$requester ngusulin berentiin $target: $reason';
  }

  @override
  String get caApprove => 'Setujuin';

  @override
  String get caCancelProposal => 'Batalin';

  @override
  String get caApproved => 'Pemberentian disetujuin.';

  @override
  String get caCancelled => 'Usulan dibatalin.';

  @override
  String get caDemoOnly =>
      'Di mode demo, pemberentian ama mundur kagak dijalanin.';

  @override
  String get caLoadFailed => 'Daftar pengurus belon bisa dimuat.';

  @override
  String get caRetry => 'Coba lagi';

  @override
  String caApprovalProgress(int count, int required) {
    return 'Udah $count dari $required persetujuan.';
  }

  @override
  String caEffectiveAt(String time) {
    return 'Berlaku $time kecuali dibatalin ketua.';
  }

  @override
  String get caApprovalRecorded => 'Persetujuan lu udah dicatet.';

  @override
  String get caKeepRoleAction => 'Batalin pake alesan';

  @override
  String get caKeepRoleTitle => 'Batalin pemberentian lu?';

  @override
  String get caKeepRoleBody =>
      'Tulis alesannya. Alesan ini dikirim ke semua warga.';

  @override
  String get caKeepRoleSend => 'Batalin pemberentian';

  @override
  String get hwResultSafe => 'Aman';

  @override
  String get hwResultIssue => 'Ada yang aneh';

  @override
  String get hwIssueNoteLabel => 'Apa yang aneh?';

  @override
  String get hwIssueNoteHint => 'Contoh: pintu samping kebuka';

  @override
  String get hwIssueNoteTooShort =>
      'Tulis apa yang aneh, paling sedikit 5 huruf.';

  @override
  String get hwPhotoOptional => 'Foto kondisi rumah (boleh dilewatin)';

  @override
  String get hwSaveCheck => 'Simpen cek';

  @override
  String hwSavedSafe(String house) {
    return 'Rumah $house kecatet aman.';
  }

  @override
  String hwSavedIssue(String house) {
    return 'Yang aneh di rumah $house kecatet. Penghuni ama pengurus udeh dikabarin.';
  }

  @override
  String get hwContactTitle => 'Kontak darurat';

  @override
  String hwContactBody(String contact) {
    return 'Hubungin $contact kalo perlu penghuni.';
  }

  @override
  String get hwContactEmpty =>
      'Penghuni kagak ninggalin kontak darurat. Hubungin pengurus.';

  @override
  String get hwContactFailed =>
      'Kontak darurat belon bisa dibuka. Hubungin pengurus.';

  @override
  String hwLastIssue(String note) {
    return 'Yang aneh terakhir: $note';
  }

  @override
  String get pdTitle => 'HP Pos yang kepasang';

  @override
  String get pdLimitNote => 'Paling banyak 5 HP Pos aktif per komplek.';

  @override
  String get pdEmpty => 'Belon ada HP Pos yang kepasang.';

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
    return 'Dipasang ame $name';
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
      'HP ini langsung keluar dari mode Pos. Kalo mau dipake lagi, pasang ulang pake QR baru.';

  @override
  String get pdRenameLabel => 'Nama HP Pos';

  @override
  String get pdRenameHint => 'Contoh: Pos Gerbang Utara';

  @override
  String get pdLabelInvalid => 'Nama HP Pos 2 sampe 40 huruf.';

  @override
  String get pdSave => 'Simpen';

  @override
  String get pdRenamed => 'Nama HP Pos disimpen.';

  @override
  String get pdRevokedDone => 'HP Pos dicabut.';

  @override
  String get pdDemoOnly => 'Di mode demo, daftar HP Pos kagak ada.';

  @override
  String get pdLoadFailed => 'Daftar HP Pos belon bisa dimuat.';

  @override
  String get cwDraftRestored => 'Isian lu yang tadi udeh dibalikin.';

  @override
  String get cwStartOver => 'Mulai dari awal';

  @override
  String get cashAmountReceivedLabel => 'Nominal yang diterima';

  @override
  String get cashReceiverLabel => 'Yang nerima duit';

  @override
  String get cashNotesOptionalLabel => 'Catetan (opsional)';

  @override
  String get voidReasonLabel => 'Alesan batalin';

  @override
  String get hintBankCsvExample => 'Contoh: 200012;TRSF CR BUDI A12';

  @override
  String get hintSpecialDuesName => 'Contoh: Benerin jalan gang';

  @override
  String get hoTitle => 'Serah terima jabatan';

  @override
  String get hoInfo =>
      'Serahin jabatan ke warga laen. Penerus nerima dulu, abis itu saldo dipindahin terus dicocokin sebelon jabatan pindah.';

  @override
  String get hoDemoNote =>
      'Mode demo: penerus nerima ama saldo dipindahin cuman di aplikasi beneran.';

  @override
  String hoHandOverRole(String role) {
    return 'Serahin $role';
  }

  @override
  String get hoEmpty => 'Belon ada serah terima.';

  @override
  String get hoLoadFailed => 'Serah terima belon bisa dimuat.';

  @override
  String get hoPickInfo => 'Pilih warga penerus. Die kudu nerima dalem 7 hari.';

  @override
  String get hoSearchHint => 'Cari nama ato rumah';

  @override
  String get hoNoCandidates => 'Kagak ada warga yang bisa dipilih.';

  @override
  String get hoAuditorConflict =>
      'Pengurus pengelola kagak bisa jadi pemeriksa kas';

  @override
  String get hoWillEndAuditor => 'Jabatan pemeriksa kasnye abis kalo nerima';

  @override
  String get hoNoteLabel => 'Catetan buat penerus (boleh kosong)';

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
    return '$from mau nyerahin jabatan $role ke situ.';
  }

  @override
  String hoFromTo(String role, String from, String to) {
    return '$role: $from ke $to';
  }

  @override
  String hoNote(String note) {
    return 'Catetan: $note';
  }

  @override
  String hoReason(String reason) {
    return 'Alesan: $reason';
  }

  @override
  String hoExpires(String date) {
    return 'Berlaku ampe $date';
  }

  @override
  String get hoReportTitle => 'Laporan serah terima';

  @override
  String hoReportBalance(String amount) {
    return 'Saldo di aplikasi: $amount';
  }

  @override
  String hoReportPendingPayments(int count) {
    return '$count bayaran warga belon diverifikasi';
  }

  @override
  String hoReportPendingExpenses(int count) {
    return '$count pengeluaran nungguin persetujuan';
  }

  @override
  String hoReportCashAdvances(int count) {
    return '$count kasbon belon kelar';
  }

  @override
  String hoReportComplaints(int count) {
    return '$count keluhan yang ditugasin masih kebuka';
  }

  @override
  String hoReportArrears(int count) {
    return '$count rumah nunggak';
  }

  @override
  String get hoAccept => 'Terima';

  @override
  String get hoReject => 'Tolak';

  @override
  String get hoRejectTitle => 'Tolak tawaran jabatan?';

  @override
  String get hoReasonLabel => 'Alesan (boleh kosong)';

  @override
  String get hoAccepted =>
      'Situ nerima. Abis ini saldo dipindahin terus dicocokin.';

  @override
  String get hoAcceptedDone => 'Jabatan udeh pindah ke situ.';

  @override
  String get hoRejected => 'Tawaran ditolak.';

  @override
  String get hoCancel => 'Batalin';

  @override
  String get hoCancelTitle => 'Batalin serah terima?';

  @override
  String get hoCancelled => 'Serah terima dibatalin.';

  @override
  String get hoAddAccount => 'Daftarin rekening penerima';

  @override
  String get hoBankName => 'Nama bank';

  @override
  String get hoAccountNumber => 'Nomor rekening';

  @override
  String get hoHolderName => 'Nama yang punya rekening';

  @override
  String get hoAccountAdded => 'Rekening penerima kecatet.';

  @override
  String get hoNeedsAccount =>
      'Penerus kudu daftarin rekening penerima sebelon saldo bank dipindahin.';

  @override
  String hoLineApp(String label, String amount) {
    return '$label: saldo aplikasi $amount';
  }

  @override
  String hoLineRecorded(String amount) {
    return 'Dicatet dipindahin $amount';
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
  String get hoRecordTransfer => 'Catet pemindahan';

  @override
  String hoRecordTitle(String label) {
    return 'Pindahin saldo $label';
  }

  @override
  String get hoCashInfo =>
      'Kas tunai diserahin langsung. Foto berita acara itungan kas.';

  @override
  String get hoBankInfo =>
      'Transfer ke rekening penerus, abis itu foto bukti transfernye.';

  @override
  String get hoToAccount => 'Ke rekening penerus';

  @override
  String get hoAmountLabel => 'Jumlah dipindahin (Rp)';

  @override
  String hoAmountMax(String amount) {
    return 'Paling banyak $amount';
  }

  @override
  String get hoProofTitle => 'Foto bukti';

  @override
  String get hoRecorded => 'Pemindahan dicatet. Nungguin konfirmasi penerus.';

  @override
  String get hoConfirm => 'Konfirmasi diterima';

  @override
  String hoConfirmTitle(String label) {
    return 'Berape yang situ terima di $label?';
  }

  @override
  String get hoReceivedLabel => 'Jumlah diterima (Rp)';

  @override
  String get hoReceivedHelp =>
      'Isi sesuai mutasi rekening ato duit yang situ itung.';

  @override
  String get hoConfirmed => 'Saldo dikonfirmasi.';

  @override
  String get hoExplain => 'Jelasin selisih';

  @override
  String get hoExplainTitle => 'Jelasin selisih saldo';

  @override
  String get hoExplainLabel => 'Penjelasan';

  @override
  String get hoExplained => 'Penjelasan kesimpen.';

  @override
  String get hoMinFive => 'Paling dikit 5 huruf';

  @override
  String get hoSave => 'Simpen';

  @override
  String get hoComplete => 'Kelarin serah terima';

  @override
  String hoCompleteBody(String role, String name) {
    return 'Jabatan $role ama rekeningnye pindah ke $name. Akses pengurus lama buat jabatan ini abis.';
  }

  @override
  String get hoCompleted => 'Serah terima kelar.';

  @override
  String get hoStatusWaitingSuccessor => 'Nungguin penerus';

  @override
  String get hoStatusRejected => 'Ditolak';

  @override
  String get hoStatusAccepted => 'Diterima';

  @override
  String get hoStatusWaitingBalance => 'Pindahin saldo';

  @override
  String get hoStatusWaitingConfirm => 'Konfirmasi saldo';

  @override
  String get hoStatusWaitingExplanation => 'Selisih kudu dijelasin';

  @override
  String get hoStatusReady => 'Siap dikelarin';

  @override
  String get hoStatusDone => 'Kelar';

  @override
  String get hoStatusDoneForced => 'Kelar paksa';

  @override
  String get hoStatusCancelled => 'Dibatalin';

  @override
  String get hoStatusExpired => 'Kedaluwarsa';

  @override
  String get invitePhoneLabel => 'Nomor WhatsApp calon pengurus';

  @override
  String get invitePhoneHint => '0812 3456 7890';

  @override
  String get inviteApprovalNote =>
      'Link berlaku 10 menit, cuman bisa dipake sekali. Abis orangnye buka link, ente tinggal pencet Setujui.';

  @override
  String get invitePhoneRequired =>
      'Nomor WhatsApp belon bener. Contoh: 0812 3456 7890.';

  @override
  String get inviteSendWhatsApp => 'Kirim lewat WhatsApp';

  @override
  String inviteSentTo(String phone, String time) {
    return 'Link udah dikirim ke $phone. Berlaku ampe jam $time.';
  }

  @override
  String get inviteExpiredResend =>
      'Link udah lewat 10 menit. Kirim lagi kalo orangnye belon sempet buka.';

  @override
  String get inviteResend => 'Kirim lagi';

  @override
  String get inviteOtherNumber => 'Undang nomor laen';

  @override
  String get joinRequestsTitle => 'Nunggu persetujuan ente';

  @override
  String get joinRequestsHint =>
      'Setujui cuman kalo ente kenal ame orang ini. Sebelon disetujui, die belon punya akses pengurus.';

  @override
  String joinRequestWants(String name, String role) {
    return '$name mau jadi $role';
  }

  @override
  String get joinRequestApprove => 'Setujui';

  @override
  String get joinRequestReject => 'Tolak';

  @override
  String joinRequestApproved(String name) {
    return '$name sekarang jadi pengurus.';
  }

  @override
  String joinRequestRejected(String name) {
    return 'Permintaan $name ditolak.';
  }

  @override
  String get joinWaitingTitle => 'Nunggu persetujuan';

  @override
  String get joinWaitingBody =>
      'Pengurus nyang ngundang udah dikasih tau. Abis disetujui, ente bisa langsung masuk jadi pengurus.';

  @override
  String get joinWaitingCheck => 'Muat ulang & cek status';

  @override
  String get joinWaitingStill => 'Belon disetujuin. Coba lagi bentaran lagi.';

  @override
  String get inviteCopiedPasteWa => 'Udah disalin. Tempel di WhatsApp.';

  @override
  String get bankChangeListTitle => 'Perubahan rekening';

  @override
  String bankChangeRequestedBy(String name) {
    return 'Diajuin $name';
  }

  @override
  String get bankChangeWaitingOther => 'Nunggu persetujuan pengurus inti laen.';

  @override
  String bankChangeEffectiveAt(String time) {
    return 'Berlaku mulai $time.';
  }

  @override
  String get bankChangeApprove => 'Setujuin';

  @override
  String get bankChangeReject => 'Tolak';

  @override
  String get bankChangeCancel => 'Batalin';

  @override
  String get bankChangeSavedPending =>
      'Perubahan rekening udeh dikirim. Rekening lama tetep dipake ampe pengurus inti laen nyetujuin, abis itu nunggu 24 jam.';

  @override
  String get bankChangeSavedApproved =>
      'Rekening baru berlaku 24 jam lagi. Semua warga udeh dikasih tau.';

  @override
  String get bankChangeApproved =>
      'Disetujuin. Rekening baru berlaku 24 jam lagi, semua warga dikasih tau.';

  @override
  String get bankChangeRejected => 'Perubahan rekening ditolak.';

  @override
  String get bankChangeCancelled => 'Perubahan rekening dibatalin.';

  @override
  String get posWaitingApprovalTitle => 'Nungguin persetujuan pengurus';

  @override
  String get posWaitingApprovalBody =>
      'Minta pengurus mencet \"Setujui HP ini\" di layar QR-nya.';

  @override
  String get posPairingRejected =>
      'Pengurus nolak HP ini. Minta QR baru kalo ini emang HP pos.';

  @override
  String get posPairingTimedOut =>
      'Waktu persetujuan abis. Pindai QR baru dari HP pengurus.';

  @override
  String get posQrPrivacyHint => 'Jangan tunjukin QR di depan orang laen.';

  @override
  String get posScannedTitle => 'Ada HP yang mindai QR ini';

  @override
  String posScannedBody(String label, String time) {
    return '$label, dipindai jam $time. Setujui cuman kalo HP itu ada di depan situ.';
  }

  @override
  String get posApproveButton => 'Setujui HP ini';

  @override
  String get posRejectButton => 'Tolak';

  @override
  String get posApprovedMessage =>
      'HP pos udah aktif. Satpam udah bisa masuk shift dari HP itu.';

  @override
  String get posRejectedMessage => 'HP itu ditolak dan kagak bisa dipake.';

  @override
  String get posQrExpiredMessage => 'QR udah kagak berlaku. Bikin QR baru.';

  @override
  String get joinWaitingGuardBody =>
      'Pengurus udah dikasih tau. Abis HP ini dikonfirmasi, situ bisa langsung masuk shift.';

  @override
  String get guardLinkRequestsTitle => 'HP satpam nungguin konfirmasi';

  @override
  String get guardLinkRequestsHint =>
      'Konfirmasi cuman kalo situ yakin ini HP satpam itu.';

  @override
  String guardLinkRequestWho(String name) {
    return '$name buka link satpam';
  }

  @override
  String get guardLinkConfirm => 'Bener, ini HP-nya';

  @override
  String get guardLinkReject => 'Bukan';

  @override
  String guardLinkConfirmed(String name) {
    return 'HP $name udah dikonfirmasi.';
  }

  @override
  String guardLinkRejected(String name) {
    return 'Link $name dibatalin. Bikin link baru kalo perlu.';
  }

  @override
  String get guardNewLinkButton => 'Link baru';

  @override
  String guardNewLinkTitle(String name) {
    return 'Link baru buat $name';
  }

  @override
  String get guardLinkScanHint =>
      'Mendingan link ini dibuka langsung di HP satpam, jangan dikirim lewat grup. Berlaku 24 jam, dan pengurus kudu konfirmasi HP-nya.';

  @override
  String guardShareLinkTo(String name) {
    return 'Kirim link ke WA $name';
  }

  @override
  String guardLinkMessage(String name, String link) {
    return 'Halo $name, ini tautan masuk Jaga Komplek buat situ. Pasang aplikasinya terus buka tautan ini buat bikin PIN sendiri: $link (berlaku 24 jam).';
  }

  @override
  String get guardLinkNeedsConnection =>
      'Butuh internet buat bikin link baru. Coba lagi kalo ada sinyal.';

  @override
  String get financeApprovalsTitle => 'Perlu persetujuan pengurus';

  @override
  String get financeApprovalsHint =>
      'Perubahan ini baru berlaku kalo udah disetujuin pengurus laen.';

  @override
  String financeApprovalFrom(String name) {
    return 'Diajuin $name';
  }

  @override
  String get financeApprovalWaitingOther => 'Nunggu persetujuan pengurus laen';

  @override
  String financeApprovalWriteoff(String amount) {
    return 'Apus juga tagihan lama rumah ini ($amount)';
  }

  @override
  String get financeApprovalApprove => 'Setujuin';

  @override
  String get financeApprovalReject => 'Tolak';

  @override
  String get financeApprovalApproved =>
      'Udah disetujuin. Perubahan udah berlaku.';

  @override
  String get financeApprovalRejected => 'Permintaan ditolak.';

  @override
  String get duplicateProofTitle => 'Bukti mirip bukti lama';

  @override
  String get duplicateProofHint =>
      'Cocokin ama mutasi rekening. Kalo emang transfer laen, tulis alesannya terus setujuin.';

  @override
  String get duplicateProofViewOld => 'Liat bukti lama';

  @override
  String duplicateProofOldTitle(String house) {
    return 'Bukti lama · Rumah $house';
  }

  @override
  String get duplicateProofReasonLabel => 'Alesan tetep disetujuin';

  @override
  String get duplicateProofApprove => 'Tetep setujuin';

  @override
  String get payRevisionLimitHint =>
      'Bukti buat bulan ini udah 3 kali ditolak. Minta pengurus bukain lagi biar bisa kirim ulang.';

  @override
  String payRevisionSenders(String names) {
    return 'Bukti sebelonnya dikirim ama $names.';
  }

  @override
  String get payRevisionAskReset => 'Minta dibukain';

  @override
  String get payRevisionAskSent =>
      'Permintaan udah kekirim. Pengurus bakal ngecek dulu.';

  @override
  String get payRevisionAskPending =>
      'Permintaan udah dikirim dari tadi. Tunggu pengurus ya.';

  @override
  String get payRevisionAskOffline =>
      'Hubungin bendahara atau ketua buat bukain batesnya.';

  @override
  String regEmailLine(String email) {
    return 'Akun Google: $email';
  }

  @override
  String regAttemptCount(int count) {
    return 'Akun ini udah daftar $count kali dalem 30 hari.';
  }

  @override
  String get regOwnerConflictWarning =>
      'Rumah ini udah ada pemilik terdaftar, dan pemiliknya udah dikasih tau. Pastiin dulu orangnya bener. Persetujuan perlu dua pengurus.';

  @override
  String get qrScanTitle => 'Scan QR pos';

  @override
  String get qrScanHint =>
      'Arahin kamera ke stiker QR di pos. Kalo HP minta izin kamera, pilih Izinkan.';

  @override
  String get qrScanTypeCode => 'Ketik kode';

  @override
  String get qrScanCameraError =>
      'Kamera kagak bisa dibuka. Izinin kamera di setelan HP, atau ketik kode di bawah QR.';

  @override
  String get qrManualTitle => 'Ketik kode di bawah QR';

  @override
  String get qrManualHint => 'Contoh: 3FA9-0C1B';

  @override
  String get qrManualInvalid =>
      'Kodenya 8 huruf atau angka, sama kayak di stiker.';

  @override
  String get qrManualUse => 'Pake kode';

  @override
  String patrolQrNeeded(String name) {
    return 'Scan stiker QR di $name dulu, abis itu ambil foto.';
  }

  @override
  String get patrolQrScanButton => 'Scan QR pos';

  @override
  String patrolQrReady(String name) {
    return 'QR $name kebaca. Silakan ambil foto.';
  }

  @override
  String patrolQrCodeReady(String name) {
    return 'Kode $name dicatet. Silakan ambil foto.';
  }

  @override
  String get patrolQrUnknown =>
      'QR kagak dikenalin. Coba scan lagi atau ketik kode di bawah QR.';

  @override
  String get patrolQrOtherComplex => 'QR ini bukan buat pos di komplek ini.';

  @override
  String get patrolQrRescan => 'Scan lagi';

  @override
  String get flagQrCheckpoint => 'Wajib scan QR di pos patroli';

  @override
  String get flagQrCheckpointHint =>
      'Satpam scan stiker QR di tiap pos sebelon foto. Tempel stikernya dulu.';

  @override
  String get qrStickersButton => 'Liat QR pos buat dicetak';

  @override
  String get qrStickersTitle => 'QR pos patroli';

  @override
  String get qrStickersIntro =>
      'Cetak atau foto layar tiap QR, terus tempel di posnya. Kode di bawah QR dipake kalo kamera satpam kagak bisa baca stiker.';

  @override
  String get qrStickersEmpty => 'Belon ada pos patroli. Tambahin pos dulu.';

  @override
  String qrStickersBackupCode(String code) {
    return 'Kode cadangan: $code';
  }

  @override
  String get qrStickersLoadError =>
      'QR pos belon bisa dimuat. Cek internet terus coba lagi.';

  @override
  String get qrStickersDemo =>
      'Ini contoh. QR asli muncul abis komplek nyambung ke server.';

  @override
  String get qrTurnOnTitle => 'Wajibin scan QR?';

  @override
  String get qrTurnOnBody =>
      'Abis dinyalain, satpam kagak bisa foto patroli di pos tanpa scan QR. Pastiin stiker QR udah ditempel di semua pos.';

  @override
  String get qrTurnOnConfirm => 'Nyalain';

  @override
  String get qrTurnOnSeeStickers => 'Liat QR dulu';

  @override
  String guardPinConfirmTitle(String name) {
    return 'PIN $name';
  }

  @override
  String get guardPinConfirmBody =>
      'Ketik PIN satpam ini. Di HP Pos, PIN mastiin pengajuan ama selesai shift cuman dilakuin ama satpam itu sendiri.';

  @override
  String get guardPinConfirmAction => 'Lanjut';

  @override
  String joinRequestsLoadFailed(String message) {
    return 'Ada orang nyang nunggu persetujuan, tapi daptarnya belon bisa dimuat. $message';
  }

  @override
  String get joinRequestsRetry => 'Muat lagi';

  @override
  String joinRequestHouseConflict(String text) {
    return 'Awas: $text Satu rume cuman boleh satu pengurus.';
  }

  @override
  String get houseHasCommitteeTitle => 'Rume ini udah ada pengurusnya';

  @override
  String get houseHasCommitteeOk => 'Ngarti';

  @override
  String inviteRowWaiting(String name) {
    return '$name buka link. Nunggu persetujuan pengurus.';
  }

  @override
  String inviteRowJoined(String name) {
    return 'Udah gabung: $name';
  }

  @override
  String get inviteRowRejected => 'Ditolak';

  @override
  String get inviteRowExpired => 'Kagak diputusin 24 jam, permintaan ditutup';

  @override
  String get inviteRowCancelled => 'Dibatalin ama orangnya';

  @override
  String get joinWaitingAuto => 'Layar ini ngecek sendiri tiap 10 detik.';

  @override
  String get joinCancelRequest => 'Batalin permintaan';

  @override
  String get joinCancelConfirmTitle => 'Batalin permintaan?';

  @override
  String get joinCancelConfirmBody =>
      'Pengurus kagak bisa lagi nyetujuin permintaan ini. Kalo mau gabung lagi, situ perlu link baru.';

  @override
  String get joinCancelKeep => 'Tetep nunggu';

  @override
  String get joinCancelConfirm => 'Batalin';

  @override
  String get joinCancelledMessage =>
      'Permintaan situ udah dibatalin. Minta link baru ke pengurus kalo mau gabung lagi.';

  @override
  String auditModule(String module) {
    String _temp0 = intl.Intl.selectLogic(module, {
      'houses': 'Rumah',
      'payments': 'Pembayaran',
      'transactions': 'Kas',
      'finance': 'Duit',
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
      'ratings': 'Nilai',
      'emergency': 'Darurat',
      'links': 'Tautan',
      'other': 'Laennye',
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
      'note': 'Catetan',
      'reason': 'Alesan',
      'description': 'Keterangan',
      'category': 'Kategori',
      'tx_type': 'Jenis',
      'tx_date': 'Tanggal',
      'heir_process': 'Urusan warisan',
      'agreement_note': 'Catetan kesepakatan',
      'is_active': 'Aktif',
      'expires_at': 'Berlaku ampe',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String auditValue(String value) {
    String _temp0 = intl.Intl.selectLogic(value, {
      'occupied': 'Ditempatin',
      'rented': 'Disewa',
      'vacant': 'Kosong',
      'pending': 'Nunggu',
      'approved': 'Disetujuin',
      'rejected': 'Ditolak',
      'verified': 'Udeh dicek',
      'paid': 'Lunas',
      'cancelled': 'Dibatalin',
      'income': 'Pemasukan',
      'expense': 'Pengeluaran',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String auditRawAction(String op) {
    String _temp0 = intl.Intl.selectLogic(op, {
      'INSERT': 'Nambahin data',
      'UPDATE': 'Ngubah data',
      'DELETE': 'Ngapus data',
      'other': 'Ngubah data',
    });
    return '$_temp0';
  }

  @override
  String auditHouseEdited(String address) {
    return 'Ngubah data rumah $address';
  }

  @override
  String auditHouseMoved(String from, String to) {
    return 'Ngubah data rumah $from → $to';
  }

  @override
  String get auditYes => 'Iye';

  @override
  String get auditNo => 'Kagak';

  @override
  String get auditEmpty => 'Belon ade catetan perubahan.';

  @override
  String get sharedHousesTitle => 'Atu rume dipake dua pengurus';

  @override
  String get sharedHousesHint =>
      'Atu rume cuman boleh atu pengurus. Rume di bawah ini kecatet sebelon aturan entu ade. Pilih sape nyang tetep, terus ganti rume atawa udahin jabatan pengurus nyang laen. Kagak ade data nyang diapus otomatis.';

  @override
  String sharedHousesRow(String house, String names) {
    return 'Rume $house: $names';
  }

  @override
  String get sharedHousesOpenCommittee => 'Buka daptar pengurus';

  @override
  String joinInvitedPhoneNote(String phone) {
    return 'Nomor WhatsApp dari undangan: $phone';
  }

  @override
  String get inviteSheetTitle => 'Ajak pengurus';

  @override
  String get inviteSheetSubtitle =>
      'Pilih jabatan, terus bikin link buat dibagiin. Abis orangnye buka link, situ tinggal pencet Setujui.';

  @override
  String get inviteHistoryTitle => 'Riwayat undangan';

  @override
  String inviteRowWaitingOpen(String time) {
    return 'Nunggu dibuka · berlaku ampe $time';
  }

  @override
  String get inviteRowRevoked => 'Dibatalin pengurus';

  @override
  String get inviteRowLinkExpired => 'Kedaluwarsa (lewat bates 10 menit)';

  @override
  String get inviteRevokeAction => 'Batalin';

  @override
  String inviteTimestampWib(String date, String time) {
    return 'Dibikin $date · $time';
  }

  @override
  String inviteRowBadge(String status) {
    String _temp0 = intl.Intl.selectLogic(status, {
      'active': 'Aktif',
      'pending': 'Perlu setuju',
      'joined': 'Gabung',
      'rejected': 'Ditolak',
      'cancelled': 'Dibatalin',
      'revoked': 'Dicabut',
      'expired': 'Kedaluwarsa',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String inviteWarnPositionHeld(String role, String holders) {
    return '$role udah dipegang $holders. Bikin link baru cuman kalo emang perlu orang kedua.';
  }

  @override
  String inviteWarnActiveLink(String role, String code) {
    return 'Masih ada link $role nyang belon dibuka ($code). Kirim ulang link entu, atawa batalin dulu sebelon bikin nyang baru.';
  }

  @override
  String inviteCreateLinkBtn(String role) {
    return 'Bikin link $role';
  }

  @override
  String inviteLinkActiveUntil(String time) {
    return 'Link aktif ampe $time dan cuman bisa dipake atu orang.';
  }

  @override
  String get inviteExpiredMakeNew =>
      'Link udah lewat 10 menit. Bikin link baru biar tetep bisa dibuka.';

  @override
  String get inviteCopyLinkBtn => 'Salin link';

  @override
  String get inviteShareLinkBtn => 'Bagiin';

  @override
  String get inviteLinkCopied => 'Link undangan disalin.';

  @override
  String get inviteMakeAnotherBtn => 'Pilih jabatan laen';

  @override
  String get inviteRenewLinkBtn => 'Bikin link baru';

  @override
  String joinApprovedSuccess(String role) {
    return 'Selamat! Situ resmi gabung jadi $role.';
  }

  @override
  String get setupCommitteeGuide =>
      'Cara gampang:\n1. Pilih jabatan (misal Bendahara).\n2. Ketuk tombol Bikin link.\n3. Salin atawa bagiin link ke orangnye.';

  @override
  String get setupCommitteeHint =>
      'Ketuk \"Bikin link\" di atas buat lanjut ke langkah berikutnye.';

  @override
  String get joinApprovedReadyTitle => 'Permintaan situ udah disetujuin';

  @override
  String get joinApprovedEnterBtn => 'Muat ulang & masuk';

  @override
  String appVersionLabel(String version) {
    return 'Versi $version';
  }

  @override
  String get cpRecordBtn => 'Catet bayaran';

  @override
  String get cpQuickEntryBtn => 'Catet Transfer / Tunai Warge';

  @override
  String get cpSheetTitle => 'Catet Bayaran Warge';

  @override
  String cpSheetTitleHouse(String house) {
    return 'Catet Bayaran · Rumah $house';
  }

  @override
  String get cpMethodLabel => 'Care bayaran';

  @override
  String get cpMethodTransferWa => 'Transfer Bank (lewat WA)';

  @override
  String get cpMethodCash => 'Tunai';

  @override
  String get cpChannelTransferWa => 'Transfer lewat WA';

  @override
  String get cpChannelTransferBank => 'Transfer Bank';

  @override
  String get cpNoBankAccountWarning =>
      'Belon ade rekening bank aktif. Tambahin rekening di menu Keuangan dulu atawa pilih Tunai.';

  @override
  String get cpCashRegisterMissing => 'Akun Kas Tunai kaga ketemu.';

  @override
  String cpCashDestinationInfo(String account, String balance) {
    return 'Masuk ke $account (saldo $balance)';
  }

  @override
  String cpCreditBanner(String house, String amount) {
    return 'Rumah $house punye saldo kredit aktif $amount.';
  }

  @override
  String cpMonthsHeader(String count) {
    return 'Bulan tagihan ($count dipilih)';
  }

  @override
  String cpSelectAllMonths(String count) {
    return 'Pilih semuanye ($count)';
  }

  @override
  String get cpSelectOneMonth => 'Pilih 1 bulan';

  @override
  String cpNoUnpaidBillsHouse(String house) {
    return 'Semue tagihan nyang keluar buat Rumah $house udah lunas atawa bebas iuran.';
  }

  @override
  String cpSelectedMonthsTotal(String count) {
    return 'Total $count bulan dipilih';
  }

  @override
  String get cpArrearsBadge => 'Tunggakan';

  @override
  String get cpAutoMaterializeHint => 'Tagihan bulan ini bakal keluar otomatis';

  @override
  String get cpTransferAmountLabel => 'Nominal transfer nyang masuk';

  @override
  String cpMutationDateBtn(String date) {
    return 'Tanggal mutasi / transfer: $date (WIB)';
  }

  @override
  String cpCashDateBtn(String date) {
    return 'Tanggal nerime: $date (WIB)';
  }

  @override
  String get cpBookClosedHint =>
      'Buku kas bulan entu udah ditutup. Pilih tanggal di bulan nyang masih buke terus tulis tanggal aslinye di catetan.';

  @override
  String get cpProofPhotoTitle => 'Poto bukti transfer (dari WhatsApp)';

  @override
  String cpProofPhotoSubtitle(String house) {
    return 'Disaranin ye. Otomatis dikompres < 1 MB terus disimpen ke arsip Rumah $house.';
  }

  @override
  String get cpBankRefLabel => 'Nomor referensi mutasi bank';

  @override
  String get cpBankRefHint => 'Contoh: TRF-BCA-2026121401';

  @override
  String get cpBankRefOptionalHelper =>
      'Boleh kosong kalo poto bukti transfer udah dilampirin.';

  @override
  String get cpBankRefRequiredHelper =>
      'Wajib diisi (min. 3 huruf) kalo belon ngelampirin poto bukti.';

  @override
  String get cpKp1Hint =>
      'Lampirin poto bukti transfer atawa isi nomor referensi mutasi bank (minimal salah atu).';

  @override
  String get cpSenderNameLabel => 'Name pengirim di rekening / WA (opsional)';

  @override
  String get cpSenderNameHint => 'Contoh: Siti (bininye Pak Budi)';

  @override
  String get cpNotesTransferHint => 'Contoh: Transfer lewat WA a.n. bini';

  @override
  String get cpNotesCashHint => 'Contoh: Nitip di pos satpam';

  @override
  String cpSubmitWithHouse(String amount, String house) {
    return 'Catet $amount dari Rumah $house';
  }

  @override
  String get cpSubmitGeneric => 'Simpen Bayaran';

  @override
  String get cpSaveAndNextBtn => 'Simpen & Catet Berikutnye';

  @override
  String get cpDoneBtn => 'Keluar';

  @override
  String get cpOfflineBanner =>
      'Butuh sinyal internet buat nyatet bayaran warge ame upload bukti transfer.';

  @override
  String get cpOfflineShortHint =>
      'Butuh sinyal internet buat nyatet atawa batalin bayaran.';

  @override
  String cpBatchRecordedBanner(String house, String amount, String count) {
    return 'Udah kecatet: Rumah $house ($amount) · Total sesi ini: $count rumah.';
  }

  @override
  String get cpCreditPendingSuffix =>
      ' (lebih bayar nunggu persetujuan pengurus kedua)';

  @override
  String get cpSelfHouseBanner =>
      'Ini rumah situ sendiri (SELF_HOUSE). Nyatet ame batalin bayaran kudu dilakuin pengurus inti laen.';

  @override
  String get cpSelfHouseSingleOfficerHint =>
      'Komplek baru punye 1 pengurus inti aktif. Ajak pengurus inti kedua biar bayaran rumah situ bise dicatet atawa diverifikasi.';

  @override
  String get cpInviteSecondOfficerBtn => 'Ajak pengurus inti kedua';

  @override
  String get cpRecent24hTitle => 'Catetan pengurus 24 jam terakhir';

  @override
  String get cpOlderOver24hTitle => 'Catetan pengurus sebelonnye (>24 jam)';

  @override
  String get cpReverseAction => 'Batalin catetan';

  @override
  String get cpRequestReverseOver24hAction =>
      'Ajuin Pembatalan (Perlu Persetujuan Pengurus Laen)';

  @override
  String cpReverseDialogTitle(String house) {
    return 'Batalin catetan $house?';
  }

  @override
  String cpRequestReverseDialogTitle(String house) {
    return 'Ajuin pembatalan $house?';
  }

  @override
  String get cpOver24hApprovalBadge => 'Lewat 24 jam · Perlu pengurus laen';

  @override
  String get cpApprovalBadgeReverseOver24h => 'Pembatalan bayaran >24 jam';

  @override
  String get cpApprovalBadgeOverpayment => 'Lebih bayar';

  @override
  String cpRecordedByWaBadge(String name) {
    return 'Dicatet ame $name · Transfer lewat WhatsApp';
  }

  @override
  String cpRecordedByCashBadge(String name) {
    return 'Dicatet tunai ame $name';
  }

  @override
  String get cpViewTransferProofBtn => 'Liat bukti transfer';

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
    return 'Catetan: $note';
  }

  @override
  String cpReversalReasonPrefix(String reason) {
    return 'Alesan batal: $reason';
  }

  @override
  String get cpPartialPaidBadge => 'Bayar sebagian';

  @override
  String get cpAlreadyPaidLabel => 'Udah dibayar';

  @override
  String get cpRemainingDueLabel => 'Sise tagihan';

  @override
  String cpPartialPaidSubtitle(String paid) {
    return 'Udah dibayar $paid · Sise tagihan belon lunas';
  }

  @override
  String cpPartialHouseNote(String remaining) {
    return 'Bayar sebagian · Sise $remaining';
  }

  @override
  String get cpViewPaymentDetailBtn => 'Liat rincian bayaran';

  @override
  String cpRecordedByLabel(String name) {
    return 'Dicatet ame: $name';
  }

  @override
  String cpVerifiedByLabel(String name) {
    return 'Diverifikasi ame: $name';
  }

  @override
  String get logoutConfirmTitle => 'Yakin lu mau keluar?';

  @override
  String get logoutConfirmBody =>
      'Semua sesi di HP ini bakal diapus: data offline, poto, kunci sidik jari, ama draf. Lu kudu masuk lagi.';

  @override
  String get logoutConfirmAction => 'Iye, keluar';

  @override
  String get caResignSignOutNote =>
      'Abis mundur, lu otomatis keluar dari aplikasi ama semua sesi di HP ini diapus.';

  @override
  String get caResignAskTitle => 'Yakin mau berenti jadi pengurus?';

  @override
  String get caResignCancel => 'Batal';

  @override
  String get fieldSearchHouseOrResidentHint =>
      'Cari blok, nomer rumah, atawa nama warga';

  @override
  String get lmTitle => 'Migrasi & Tunggakan Lama';

  @override
  String get lmCutoffTitle => 'Bulan mulai aplikasi';

  @override
  String get lmCutoffSubtitle =>
      'Bulan sebelon ini dicatet jadi tunggakan lama (pra-aplikasi).';

  @override
  String get lmCutoffExplain =>
      'Pilih bulan pertama iuran ditagih lewat aplikasi. Tagihan otomatis nyang belon dibayar sebelon bulan ini diapus biar kaga ketagih dobel.';

  @override
  String get lmStartMonthLabel => 'Bulan mulai';

  @override
  String lmStartMonthValue(String month) {
    return 'Mulai ditagih aplikasi: $month';
  }

  @override
  String get lmStartMonthDefault =>
      'Belon dipilih: pake bulan komplek dibikin.';

  @override
  String lmReviewDeadline(String date) {
    return 'Batas sanggah warga: $date';
  }

  @override
  String get lmReviewNoDeadline =>
      'Warga bisa nyanggah ampe data awal dikunci.';

  @override
  String lmSummary(int houses, int months, String amount) {
    return '$houses rumah · $months bulan · $amount';
  }

  @override
  String get lmNoArrearsYet => 'Belon ada tunggakan lama nyang dicatet.';

  @override
  String get lmNoneConfirmed => 'Dikonfirmasi: kaga ada tunggakan lama.';

  @override
  String get lmEditCutoff => 'Atur bulan mulai';

  @override
  String get lmNoneButton => 'Kaga ada tunggakan lama';

  @override
  String get lmDefaultRateLabel => 'Iuran per bulan dulu (opsional)';

  @override
  String get lmPickDeadline => 'Pilih batas sanggah warga (opsional)';

  @override
  String get lmClearDeadline => 'Apus batas sanggah';

  @override
  String lmCutoffSaved(String month) {
    return 'Bulan mulai aplikasi: $month.';
  }

  @override
  String get lmGridTitle => 'Isi cepet tunggakan';

  @override
  String get lmGridSubtitle =>
      'Ketok kotak bulan nyang belon dibayar. Teken lama buat nominal nyang laen.';

  @override
  String get lmRateLabel => 'Nominal per bulan';

  @override
  String get lmSearchHouse => 'Cari rumah';

  @override
  String get lmPasteWa => 'Tempel daftar dari WhatsApp';

  @override
  String get lmShow12Months => 'Tampilin 12 bulan';

  @override
  String get lmShow24Months => 'Tampilin 24 bulan';

  @override
  String get lmNoHouses => 'Belon ada rumah. Impor rumah dari Excel dulu.';

  @override
  String get lmHouse => 'Rumah';

  @override
  String lmDraftSummary(int houses, int months, String amount) {
    return 'Belon disimpen: $houses rumah, $months bulan, $amount';
  }

  @override
  String get lmDiscard => 'Buang perubahan';

  @override
  String get lmSaveGrid => 'Simpen tunggakan';

  @override
  String get lmRateRequired => 'Isi nominal per bulan dulu.';

  @override
  String lmSaved(int count, int deleted) {
    return '$count bulan kesimpen, $deleted diapus.';
  }

  @override
  String lmSavedWithConflicts(int count, int conflicts) {
    return '$count bulan kesimpen. $conflicts baris dilewatin soalnya tabrakan ama tagihan nyang ada.';
  }

  @override
  String lmCellAmountTitle(String month) {
    return 'Nominal $month';
  }

  @override
  String lmPasteHint(String month) {
    return 'Satu rumah per baris, misal \"B2 ❌ Agu Sep Okt\". Bulan tanpa taon dianggep sebelon $month. Rumah nyang kaga dikenal kaga dibikin.';
  }

  @override
  String get lmPasteLabel => 'Rekap dari grup WhatsApp';

  @override
  String get lmPasteCheck => 'Periksa';

  @override
  String get lmPasteNothing => 'Kaga ada baris rumah nyang kebaca.';

  @override
  String lmPasteApply(int count) {
    return 'Masukin ke grid ($count)';
  }

  @override
  String lmPasteApplied(int count) {
    return '$count rumah dimasukin ke grid. Periksa terus simpen.';
  }

  @override
  String get lmPasteNoMonths => 'tanpa bulan nunggak';

  @override
  String lmLineMatched(String house) {
    return 'Cocok: $house';
  }

  @override
  String get lmLineAmbiguous => 'Kaga jelas, pilih rumahnya';

  @override
  String get lmLineUnmatched => 'Rumah kaga dikenal';

  @override
  String get lmLineNoMonths => 'Kaga ada bulan nunggak';

  @override
  String lmLineRejected(String months) {
    return 'Bukan tunggakan lama (udah masuk aplikasi): $months';
  }

  @override
  String lmLineUnknown(String words) {
    return 'Kata kaga dikenal: $words';
  }

  @override
  String get lmChooseHouse => 'Pilih rumah';

  @override
  String get lmSkip => 'Lewatin baris ini';

  @override
  String get lmLockSection => 'Kunci data awal';

  @override
  String get lmLockHint =>
      'Abis dikunci, koreksi tunggakan lama butuh persetujuan pengurus kedua.';

  @override
  String get lmLockedHint =>
      'Data awal udah dikunci. Koreksi lewat detail rumah.';

  @override
  String get lmLockedPill => 'Kekunci';

  @override
  String get lmLockAction => 'Kunci data awal';

  @override
  String get lmLockTitle => 'Kunci data awal sekarang?';

  @override
  String get lmLockBody =>
      'Bulan mulai kaga bisa diubah lagi, masa sanggah warga ditutup, dan koreksi berikutnye butuh pengurus kedua.';

  @override
  String get lmLocked => 'Data awal dikunci.';

  @override
  String lmLockBlocked(int count) {
    return 'Masih ada $count sanggahan warga nyang belon dijawab.';
  }

  @override
  String get lmSaveFirst => 'Simpen atawa buang perubahan grid dulu.';

  @override
  String get lmDisputeTitle => 'Sanggahan data awal';

  @override
  String get lmDisputeSubtitle =>
      'Disetujuin artinye bulan itu dianggep lunas sebelon aplikasi, kaga nambahin kas.';

  @override
  String get lmDisputeEmpty => 'Kaga ada sanggahan nyang nunggu.';

  @override
  String lmDisputeLine(String house, String month, String amount) {
    return 'Rumah $house · $month · $amount';
  }

  @override
  String get lmDisputeOwnHouse =>
      'Rumah situ sendiri: minta pengurus laen nyang mutusin.';

  @override
  String get lmApproveExempt => 'Setujuin (bebasin)';

  @override
  String get lmReject => 'Tolak';

  @override
  String get lmRejectTitle => 'Tolak sanggahan';

  @override
  String get lmRejectReason => 'Alesan nolak';

  @override
  String get lmDisputeApproved =>
      'Sanggahan disetujuin. Bulan itu kecatet lunas pra-aplikasi.';

  @override
  String get lmDisputeRejected => 'Sanggahan ditolak. Warga dapet alesannye.';

  @override
  String get lmHistoryTitle => 'Riwayat & tunggakan lama';

  @override
  String get lmHistoryEmpty => 'Kaga ada data sebelon aplikasi buat rumah ini.';

  @override
  String get lmOpenMigration => 'Atur tunggakan lama';

  @override
  String get lmExempt => 'Bebasin';

  @override
  String get lmAdjust => 'Ubah nominal';

  @override
  String get lmDelete => 'Apus';

  @override
  String lmExemptTitle(String month) {
    return 'Bebasin $month?';
  }

  @override
  String lmAdjustTitle(String month) {
    return 'Ubah nominal $month';
  }

  @override
  String lmDeleteTitle(String month) {
    return 'Apus catetan $month?';
  }

  @override
  String get lmReasonLabel => 'Alesan (wajib)';

  @override
  String get lmNeedsSecondOfficer =>
      'Data awal udah dikunci: perubahan ini nunggu persetujuan pengurus kedua.';

  @override
  String get lmAdjustPending =>
      'Usulan kekirim. Nunggu persetujuan pengurus kedua.';

  @override
  String get lmAdjustDone => 'Catetan tunggakan lama diperbarui.';

  @override
  String get lmBadgePreApp => 'Pra-aplikasi';

  @override
  String get lmBadgePrepaid => 'Lunas pra-aplikasi';

  @override
  String get lmBadgeLumpsum => 'Tunggakan gelondongan';

  @override
  String get lmBadgeExempt => 'Dibebasin';

  @override
  String lmExcelPreview(int houses, int months, int lumpsum, int prepaid) {
    return 'Data lama di file: $houses rumah, $months bulan nunggak, $lumpsum gelondongan, $prepaid bulan lunas duluan. Ikut disimpen pas impor.';
  }

  @override
  String lmExcelMoreIssues(int count) {
    return '…sama $count catetan laen.';
  }

  @override
  String lmPriorArrearsBadge(int count) {
    return 'Nunggak $count bulan lalu';
  }

  @override
  String get lmRecapButton => 'Salin Rekap WA';

  @override
  String lmRecapTitle(String complex, String month) {
    return 'Rekap iuran $complex per $month';
  }

  @override
  String get lmRecapAllPaid => 'Semua rumah udah lunas. Makasih 🙏';

  @override
  String get lmRecapCopied => 'Rekap disalin. Tempel di grup WhatsApp warga.';

  @override
  String lmPriorArrearsVerify(int count) {
    return 'Masih ada tunggakan $count bulan sebelonnye';
  }

  @override
  String get lmApprovalBadgeLegacy => 'Koreksi tunggakan lama';

  @override
  String lmAllYearsTotal(String amount, int count) {
    return 'Total semua tunggakan: $amount ($count bulan)';
  }

  @override
  String lmPayArrears(int count) {
    return 'Bayar tunggakan ($count bulan)';
  }

  @override
  String get lmDisputeBtn => 'Udah bayar? Sanggah';

  @override
  String lmDisputeDialogTitle(String month) {
    return 'Sanggah tagihan $month';
  }

  @override
  String get lmDisputeDialogBody =>
      'Ceritain kapan ama ke siapa situ bayar dulu. Pengurus bakal nyocokin ama catetan lama.';

  @override
  String get lmDisputeReasonLabel => 'Keterangan (wajib)';

  @override
  String get lmDisputeSend => 'Kirim sanggahan';

  @override
  String get lmDisputeSent => 'Sanggahan kekirim. Pengurus bakal meriksa.';

  @override
  String get lmDisputePending => 'Sanggahan situ lagi diperiksa pengurus';

  @override
  String lmDisputeRejectedNote(String note) {
    return 'Sanggahan sebelonnya ditolak: $note';
  }

  @override
  String homeArrearsTotalNote(int count) {
    return 'Total tunggakan $count bulan';
  }

  @override
  String lmHomePaidButPrior(String month, int count) {
    return '$month lunas · Masih ada $count bulan tunggakan sebelonnya';
  }

  @override
  String get lmReviewBanner =>
      'Pengurus nyatet tunggakan lama buat rumah situ. Periksa, terus sanggah kalo udah dibayar.';

  @override
  String lmReviewBannerDeadline(String date) {
    return 'Batas sanggah: $date';
  }

  @override
  String get lmReviewBannerAction => 'Periksa catetan';

  @override
  String lmQuickPayLegacy(int count) {
    return 'Lunasin tunggakan lama ($count bulan)';
  }

  @override
  String lmQuickPayUntilNow(int count) {
    return 'Semua ampe bulan ini ($count bulan)';
  }

  @override
  String lmSkipWarning(String months) {
    return 'Masih ada tunggakan lebih lama ($months). Mendingan dilunasin duluan.';
  }

  @override
  String lmSplitInfo(int count) {
    return 'Paling banyak 24 bulan sekali transfer. Sisa $count bulan bisa dibayar di transfer berikutnya.';
  }

  @override
  String get lmMatrixTab => 'Matriks Taonan';

  @override
  String get lmMatrixAllBlocks => 'Semua blok';

  @override
  String get lmMatrixSearch => 'Cari nomor rumah';

  @override
  String get lmMatrixEmpty => 'Belon ada data buat taon ini.';

  @override
  String get lmMatrixLoadFailed => 'Gagal muat matriks. Coba lagi.';

  @override
  String get lmLegendPaid => 'Lunas';

  @override
  String get lmLegendUnpaid => 'Belon bayar';

  @override
  String get lmLegendPartial => 'Kurang bayar';

  @override
  String get lmLegendPending => 'Nunggu';

  @override
  String get lmLegendExempt => 'Bebas';

  @override
  String get lmLegendNone => 'Belon ditagih';

  @override
  String get lmMatrixHint => 'Status iuran tiap rumah, kagak pake nominal.';

  @override
  String get lmPasteExample => 'B2 ❌ Agu Sep Okt Des\nC1 ❌ Des';

  @override
  String get lmMatrixThisMonth => 'Bulan ini';

  @override
  String get reqReject => 'Tolak';

  @override
  String get reqApprove => 'Setujuin';

  @override
  String reqApprovePoints(int points) {
    return 'Setujuin +$points';
  }

  @override
  String reqViewPhotos(int count) {
    return 'Liat foto ($count)';
  }

  @override
  String get reqViewProof => 'Liat bukti';

  @override
  String get reqKeepDeduction => 'Tetep dipotong';

  @override
  String get reqAcceptDispute => 'Terima sanggahan';

  @override
  String get reqRecheckProof => 'Periksa lagi buktinya';

  @override
  String get reqAssignStandIn => 'Tunjuk pengganti';

  @override
  String get reqApproveCashAdvance => 'Setujuin kasbon';

  @override
  String reqCommitteeAnswer(String note) {
    return 'Jawaban pengurus: $note';
  }

  @override
  String get paymentDisputeBtn => 'Sanggah penolakan';

  @override
  String get paperLogbookBtn => 'Catet dari buku kertas';

  @override
  String get showOlderRoundsBtn => 'Tampilin ronde sebelonnya';

  @override
  String get coordinatorRatingLabel => 'Nile koordinator';

  @override
  String get closeBookMonthLabel => 'Bulan nyang ditutup';

  @override
  String get markPaidBtn => 'Catet bayar';

  @override
  String get securityComplaintCommitteeOnly =>
      'Keluhan keamanan ditutup ama pengurus. Kasih tau hasilnye ke pengurus.';

  @override
  String get moneyDuplicateTitle => 'Catetan nyang sama udah ada';

  @override
  String moneyDuplicateBody(
    String amount,
    String date,
    String description,
    String name,
  ) {
    return '$amount tanggal $date udah dicatet ama $name: $description.\n\nCatet lagi cuma kalo ini emang duit nyang beda.';
  }

  @override
  String get moneyDuplicateConfirm => 'Tetep catet';

  @override
  String get apTitle => 'Titik absen satpam';

  @override
  String get apIntro =>
      'Satpam cuman bisa masuk shift kalo ada di titik ini. Boleh dikosongin; begitu ada satu titik, aturannye langsung wajib.';

  @override
  String get apDemoOnly => 'Di mode demo, titik absen belon bisa diatur.';

  @override
  String get apOffline =>
      'Belon nyambung ke server. Buka lagi kalo ada internet.';

  @override
  String get apDefaultName => 'Pos Satpam';

  @override
  String get apNameRequired =>
      'Isi nama titik dulu, misalnye Pos Satpam Depan.';

  @override
  String get apNameTaken => 'Nama titik ini udah ada. Pake nama laen.';

  @override
  String get apReadingLocation => 'Baca lokasi...';

  @override
  String get apSaving => 'Nyimpen...';

  @override
  String apSaved(String name) {
    return 'Titik $name kesimpen. Berlaku buat absen berikutnye.';
  }

  @override
  String get apStateOff => 'Belon diatur';

  @override
  String get apStateOn => 'Aktif ame wajib';

  @override
  String get apStateOffHint =>
      'Satpam bisa masuk shift tanpa cek titik lokasi.';

  @override
  String get apStateOnHint =>
      'Satpam cukup ada di salah satu titik ini pas neken Mulai shift.';

  @override
  String apWithin(int meters) {
    return 'Absen dalem jarak $meters m';
  }

  @override
  String apSavedBy(String name, String time) {
    return 'Disimpen $name, $time';
  }

  @override
  String apYouInside(String distance) {
    return 'Ente $distance dari titik ini, di dalem jarak absen';
  }

  @override
  String apYouOutside(String distance) {
    return 'Ente $distance dari titik ini, di luar jarak absen';
  }

  @override
  String get apTestHere => 'Coba cek jarak dari tempat aye';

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
    return 'Satpam kagak bisa absen lagi di $name. Titik laen tetep wajib.';
  }

  @override
  String apDeleted(String name) {
    return 'Titik $name dihapus.';
  }

  @override
  String get apTurnOffTitle => 'Matiin aturan titik absen?';

  @override
  String apTurnOffBody(String name) {
    return '$name titik terakhir. Abis dihapus, satpam bisa masuk shift tanpa cek lokasi. Pengurus laen dikasi tau.';
  }

  @override
  String get apTurnOff => 'Matiin';

  @override
  String get apTurnedOff => 'Aturan titik absen dimatiin.';

  @override
  String get apUseCheckpointTitle => 'Pake lokasi titik patroli?';

  @override
  String apUseCheckpointBody(String checkpoint, String name) {
    return 'Lokasi titik patroli $checkpoint dipake buat titik absen $name.';
  }

  @override
  String get apUse => 'Pake';

  @override
  String get apMaxPoints =>
      'Udah 5 titik, paling banyak. Hapus salah satu buat nambah.';

  @override
  String apEditHeading(String name) {
    return 'Ubah $name';
  }

  @override
  String get apAddFirstHeading => 'Atur titik absen';

  @override
  String get apAddMoreHeading => 'Tambah titik laen';

  @override
  String get apNameLabel => 'Nama titik';

  @override
  String get apNameHint => 'Misalnye Pos Satpam Depan';

  @override
  String get apRadiusLabel => 'Seberapa deket satpam mesti ada?';

  @override
  String apRadiusChip(int meters) {
    return '$meters m';
  }

  @override
  String apRadiusRecommended(int meters) {
    return '$meters m (disaranin)';
  }

  @override
  String get apRadiusHint =>
      'GPS HP bisa meleset 5 ampe 30 m. Pake 100 m kalo posnye atep beton atawa di antara gedong tinggi.';

  @override
  String get apSaveHere => 'Simpen lokasi aye jadi titik absen';

  @override
  String get apSaveHereHint =>
      'Berdiri di pos satpam terus teken tombol ini. Abis kesimpen, satpam wajib absen di titik ini.';

  @override
  String get apSaveEdit => 'Simpen perubahan';

  @override
  String get apMoveHere => 'Pindahin titik ke lokasi aye';

  @override
  String get apCancelEdit => 'Kagak jadi ubah';

  @override
  String get apFromCheckpoint =>
      'Lagi kagak di pos? Pake lokasi titik patroli yang udah kesimpen:';

  @override
  String get apHistory => 'Riwayat lokasi absen';

  @override
  String get apHistoryHint => '30 percobaan terakhir, termasuk yang ditolak.';

  @override
  String get apHistoryEmpty => 'Belon ada absen yang dicek lokasinye.';

  @override
  String get apLogOk => 'Di titik absen';

  @override
  String get apLogPermit => 'Pake izin pengurus';

  @override
  String get apLogFake => 'Ditolak: lokasi palsu';

  @override
  String get apLogOutside => 'Ditolak: di luar titik';

  @override
  String get apLogInaccurate => 'Ditolak: GPS kurang tepat';

  @override
  String get apLogOldApp => 'Ditolak: aplikasi versi lama';

  @override
  String get apLogNoLocation => 'Lokasi kagak kebaca';

  @override
  String apLogDistance(String distance, String point) {
    return '$distance dari $point';
  }

  @override
  String apLogPermitBy(String name, String reason) {
    return 'Diizinin $name. Alesan: $reason';
  }

  @override
  String get apPermitCardTitle => 'Satpam minta izin absen di luar titik';

  @override
  String get apPermitCardHint =>
      'Telepon dulu biar yakin satpam emang di pos. Izin berlaku 30 menit ame cuman sekali.';

  @override
  String apPermitReason(String reason) {
    return 'Alesan: $reason';
  }

  @override
  String get apPermitAllow => 'Izinin sekali';

  @override
  String get apPermitOwn =>
      'Ini permintaan ente sendiri. Pengurus laen yang mutusin.';

  @override
  String apPermitApproved(String name) {
    return '$name diizinin absen sekali.';
  }

  @override
  String apPermitRejected(String name) {
    return 'Permintaan $name ditolak.';
  }

  @override
  String get apGuardTitle => 'Absen mesti di titik ini';

  @override
  String apGuardPoint(String name, int meters) {
    return '$name, dalem jarak $meters m';
  }

  @override
  String apGuardInside(String distance, String name) {
    return '$distance dari $name, siap absen';
  }

  @override
  String get apGuardApproximate =>
      'Izin lokasi HP ini masih \"Perkiraan\". Buka pengaturan aplikasi, pilih Izin terus Lokasi, ame nyalain \"Gunakan lokasi akurat\".';

  @override
  String get apGuardPermitOk => 'Pengurus ngizinin. Teken Mulai shift';

  @override
  String apGuardPermitOkUntil(String time) {
    return 'Diizinin ampe $time. Teken Mulai shift';
  }

  @override
  String get apGuardPermitWaiting =>
      'Nungguin izin pengurus. Layar ini muat ulang sendiri.';

  @override
  String get apGuardPermitRefresh => 'Cek izin';

  @override
  String get apGuardPermitRejected => 'Izin sebelonnye ditolak pengurus.';

  @override
  String get apGuardPermitExpired => 'Izin sebelonnye udah lewat waktu.';

  @override
  String get apGuardCheck => 'Cek jarak aye';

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
      'Pengurus ngeliat alesan ame jarak ente dari titik absen. Izin cuman buat shift ini.';

  @override
  String get apGuardAskReason => 'Alesan, misalnye GPS HP rusak';

  @override
  String get apGuardAskSend => 'Kirim ke pengurus';

  @override
  String get apStartShift => 'Mulai shift';

  @override
  String get apStartingShift => 'Meriksa lokasi ame absen...';

  @override
  String get apGuardPermitAfterTry =>
      'Kalo GPS tetep gagal di pos, teken Mulai shift dulu. Abis itu tombol Minta izin pengurus nongol di sini.';

  @override
  String get selfiePickNameFirst => 'Pilih nama ente dulu, baru ambil selfie.';

  @override
  String get selfieNoFace =>
      'Muke kagak keliatan di foto. Ambil lagi: ngadep kamera, cari tempat terang, lepas masker.';

  @override
  String get selfieUseAnyway => 'Tetep pake foto ini';

  @override
  String get selfieUseAnywayHint => 'Pengurus bakal diminta cek foto ini.';

  @override
  String get selfieFlaggedNote =>
      'Muke kagak kebaca. Pengurus bakal cek foto ini.';

  @override
  String clockWrongNote(String time) {
    return 'Jam HP ini kagak pas. Absen tetep pake jam server: $time.';
  }

  @override
  String get selfieRecentTitle => 'Selfie absen terakhir';

  @override
  String get selfieRecentHint =>
      'Ketok foto buat gedein. Jam di bawahnye itu jam server pas absen diterima.';

  @override
  String get apRulesTitle => 'Aturan absen satpam';

  @override
  String get apRulesHint =>
      'Kalo ada masalah, matiin salah satu biar satpam tetep bisa absen. Titik ame riwayat kagak ilang.';

  @override
  String get apRulePoint => 'Wajib di titik absen';

  @override
  String get apRulePointHint => 'Mati: lokasi kagak dicek same sekali.';

  @override
  String get apRuleSelfie => 'Cek keaslian selfie';

  @override
  String get apRuleSelfieHint =>
      'Mati: selfie tetep wajib, tapi kagak pake cek muke ame foto lama.';

  @override
  String apRuleOffTitle(String rule) {
    return 'Matiin \"$rule\"?';
  }

  @override
  String get apRuleOffBody =>
      'Langsung berlaku buat absen berikutnye. Pengurus laen dikasi tau. Nyalain lagi kalo masalahnye udah beres.';

  @override
  String apRuleTurnedOn(String rule) {
    return '\"$rule\" nyala.';
  }

  @override
  String apRuleTurnedOff(String rule) {
    return '\"$rule\" mati.';
  }

  @override
  String get apStatePaused => 'Dimatiin';

  @override
  String get apStatePausedHint =>
      'Titik kesimpen, tapi satpam bisa masuk shift tanpa cek lokasi.';

  @override
  String get termsTitle => 'Syarat pemakéan';

  @override
  String get termsIntro =>
      'Sebelom ngirim, setujuin dulu nih aturan. Kiriman ente bisa diliat warga laen di komplek.';

  @override
  String get termsRulePornography =>
      'Kagak boleh ngirim pornografi, telanjang, ape kekerasan, termasuk di poto.';

  @override
  String get termsRuleHate =>
      'Kagak boleh ngehina, ngancem, nipu, ape nyebar kebencian.';

  @override
  String get termsRulePrivacy =>
      'Kagak boleh nyebar data pribadi orang laen kalo kagak ade ijin.';

  @override
  String get termsConsequence =>
      'Pengurus bisa nolak poto, ngumpetin kiriman, ame ngebatesin pengirim nyang ngelanggar.';

  @override
  String get termsReadFull => 'Baca syarat lengkapnye';

  @override
  String get termsAccept => 'Aye setuju';

  @override
  String get termsLinkCopied =>
      'Browser kagak kebuka. Alamat syarat pemakéan udeh disalin.';

  @override
  String get photoAwaitingReview => 'Poto nungguin moderasi pengurus';

  @override
  String get photoOwnPending =>
      'Poto ente lagi nungguin moderasi pengurus. Warga laen belon bisa ngeliat.';

  @override
  String get photoOwnRejected =>
      'Poto ditolak pengurus, jadi kagak ditampilin. Keluhannye tetep diproses.';

  @override
  String get complaintHiddenNote =>
      'Keluhan ini kagak ditampilin ke warga laen. Pengurus tetep bisa ngeliat.';

  @override
  String get complaintPhotoFormNote =>
      'Warga laen baru bisa ngeliat poto abis diperiksa pengurus. Poto pornografi ape kekerasan kagak boleh.';

  @override
  String get photoReviewHint =>
      'Poto ini belon keliatan ame warga laen. Periksa dulu isinye.';

  @override
  String photoReviewFilter(int count) {
    return 'Poto kudu dicek ($count)';
  }

  @override
  String get photoApproveBtn => 'Tampilin poto';

  @override
  String get photoRejectBtn => 'Tolak poto';

  @override
  String get photoRejectBody =>
      'Poto dicopot dari keluhan dan kagak bisa dibalikin. Keluhannye tetep ade, pengirimnye dikasi tau.';

  @override
  String get photoShown => 'Poto sekarang udeh keliatan ame warga.';

  @override
  String get photoRejected => 'Poto ditolak. Keluhannye tetep ade.';

  @override
  String get reportOrBlock => 'Laporin ape blokir';

  @override
  String get reportComplaintContent => 'Laporin keluhan ini';

  @override
  String get reportAuthor => 'Laporin pengirimnye';

  @override
  String get reportAnnouncement => 'Laporin pengumuman';

  @override
  String get reportDialogIntro =>
      'Pilih alesannye. Pengurus bakal meriksa, nama ente kagak ditampilin.';

  @override
  String get reportReasonPornography => 'Pornografi';

  @override
  String get reportReasonViolence => 'Kekerasan';

  @override
  String get reportReasonHate => 'Hinaan ape kebencian';

  @override
  String get reportReasonScam => 'Penipuan';

  @override
  String get reportReasonPersonalData => 'Data pribadi';

  @override
  String get reportReasonOther => 'Laennye';

  @override
  String get reportNoteLabel => 'Keterangan (kalo ade)';

  @override
  String get reportSend => 'Kirim laporan';

  @override
  String get reportSent => 'Laporan udeh dikirim ke pengurus. Makasih.';

  @override
  String get blockAuthor => 'Blokir pengirimnye';

  @override
  String blockAuthorBody(String house) {
    return 'Keluhan dari $house kagak bakal nongol lagi buat ente. Pengirimnye kagak dikasi tau, blokirnye bisa dibuka lagi di Profil.';
  }

  @override
  String get blockConfirm => 'Blokir';

  @override
  String get blockDone => 'Pengirimnye udeh diblokir.';

  @override
  String get blockedUsersTitle => 'Warga nyang diblokir';

  @override
  String get blockedUsersEmpty => 'Belon ade nyang ente blokir.';

  @override
  String get unblock => 'Buka blokir';

  @override
  String reportsPanelTitle(int count) {
    return 'Kiriman nyang dilaporin ($count)';
  }

  @override
  String get reportsLoadFailed => 'Daptar laporan belon bisa dimuat.';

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
  String get reportHideComplaint => 'Umpetin keluhan';

  @override
  String get reportHideComplaintBody =>
      'Keluhan kagak nongol lagi ke warga laen. Pengurus, satpam, ame pengirimnye tetep bisa ngeliat, pengirimnye dikasi tau.';

  @override
  String get reportRestrictAuthor => 'Batesin pengirim';

  @override
  String get reportRestrictAuthorBody =>
      'Semua keluhan pake nama dari pengirim ini diumpetin dari warga laen, termasuk nyang baru selama 30 ari. Pengurus tetep nerima keluhannye, pengirimnye dikasi tau.';

  @override
  String get reportDeleteAnnouncement => 'Apus pengumuman';

  @override
  String get reportDeleteAnnouncementBody =>
      'Pengumuman diapus buat semua warga dan kagak bisa dibalikin. Nyang bikin dikasi tau.';

  @override
  String get reportDismiss => 'Cuekin laporan';

  @override
  String get reportDecided => 'Laporan udeh beres diproses.';

  @override
  String get complaintRestoreBtn => 'Tampilin lagi ke warga';

  @override
  String get complaintRestored =>
      'Keluhan nongol lagi ke warga. Batesan pengirimnye dicabut.';

  @override
  String get announcementHomeTitle => 'Pengumuman';

  @override
  String get announcementSeeAll => 'Liat semua';

  @override
  String announcementMoreUnread(int count) {
    return '$count lagi belon dibaca';
  }

  @override
  String get announcementImportant => 'Penting';

  @override
  String get announcementAudienceAll => 'Semua warga';

  @override
  String announcementAudienceBlocks(String blocks) {
    return 'Blok $blocks';
  }

  @override
  String get announcementRecipients => 'Nyang nerima';

  @override
  String get announcementAddTime => 'Tambah waktu acara';

  @override
  String get announcementRemoveTime => 'Apus waktu acara';

  @override
  String get announcementTimeHint =>
      'Isi kalo ada acaranye aje. Kalo waktunye udah lewat, pengumuman kaga nongol lagi di beranda warga.';

  @override
  String get announcementEventPassed => 'Udah lewat';

  @override
  String announcementPublishedTo(String audience) {
    return 'Pengumuman udah diterbitin. Nyang nerima: $audience.';
  }

  @override
  String get announcementEditTitle => 'Ubah pengumuman';

  @override
  String get announcementNotifyAgain => 'Kasi tau warga lagi';

  @override
  String get announcementNotifyAgainHint =>
      'Pengumuman jadi Baru lagi dan notifikasi dikirim lagi ke HP warga. Biarin mati kalo cuma benerin dikit.';

  @override
  String get announcementEdited => 'Perubahan udah disimpen.';

  @override
  String get announcementEditedNotified =>
      'Perubahan udah disimpen dan warga udah dikasi tau lagi.';

  @override
  String get announcementEditedNoPush =>
      'Perubahan udah disimpen, tapi notifikasi kaga dikirim soalnye hari ini udah ada 5 pengumuman atawa acaranye udah lewat.';

  @override
  String get announcementEditNeedsApproval =>
      'Isinye ada link atawa nomor. Perubahan ini nongol di warga abis disetujuin pengurus laen.';

  @override
  String announcementDeleteBody(String title) {
    return '\"$title\" ilang dari beranda semua warga dan kaga bisa dibalikin.';
  }

  @override
  String get announcementDeleted => 'Pengumuman udah diapus.';

  @override
  String get valFillHouseNumber => 'Isi nomor rumahnye';

  @override
  String get regMemberQuestion => 'Ente di rumah ini sebagai';

  @override
  String get regOccupantQuestion => 'Siapa nyang nempatin rumah ini?';

  @override
  String get regOccupantOwner => 'Nyang punya/keluarga';

  @override
  String get regOccupantTenant => 'Nyang ngontrak';

  @override
  String get regPushPrompt =>
      'Nyalain notifikasi biar HP ini langsung ngabarin begitu pengurus nerima atawa nolak pendaftaran ente.';

  @override
  String get regPushActive =>
      'Notifikasi udeh nyala. HP ini dikabarin begitu pengurus mutusin.';

  @override
  String get cjSection => 'Perjalanan laporan';

  @override
  String get cjReported => 'Dilaporin';

  @override
  String get cjHandled => 'Dikerjain';

  @override
  String get cjUpdate => 'Kabar terbaru';

  @override
  String get cjDone => 'Kelar';

  @override
  String get cjRejected => 'Ditolak';

  @override
  String get cjReopened => 'Dibuka lagi';

  @override
  String get cjNextHandled => 'Nunggu pengurus nugasin petugas.';

  @override
  String get cjNextDone => 'Poto hasilnya entar nongol di mari.';

  @override
  String get cjUnderMinute => 'kurang dari semenit';

  @override
  String cjBy(String name) {
    return 'sama $name';
  }

  @override
  String cjGuard(String name) {
    return 'Petugas: $name';
  }

  @override
  String cjDoneIn(String duration) {
    return 'Kelar dalam $duration';
  }

  @override
  String cjClosedAfter(String duration) {
    return 'Ditutup abis $duration';
  }

  @override
  String cjRunningFor(String duration) {
    return 'Udah jalan $duration';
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
    return 'Harusnye $name';
  }

  @override
  String get gdCallCoordinator => 'Telpon koordinator';

  @override
  String get gdPrevious => 'Sebelonnye';

  @override
  String get gdNext => 'Abis ini';

  @override
  String hoursInZone(String zone) {
    return 'Jam pake $zone';
  }

  @override
  String get sosHomeActiveTitle => 'Panggilan darurat masih nyale';

  @override
  String get sosHomeActiveHint => 'Liat status atawa batalin';

  @override
  String get sosHomeFailedTitle => 'Panggilan darurat belon kekirim';

  @override
  String get sosHomeFailedHint => 'Buka buat nelpon petugas';

  @override
  String get sosClosedBadge => 'Udah ditutup';

  @override
  String get sosClosedHint =>
      'Masih butuh bantuan? Telepon di bawah, atawa tahan lagi tombol SOS di Beranda.';

  @override
  String get duesNotIssuedShort => 'Belon terbit';

  @override
  String get duesNotIssuedNote =>
      'Tagihan bulan ini belon diterbitin pengurus.';

  @override
  String get duesExemptShort => 'Bebas iuran';

  @override
  String get duesExemptNote => 'Rumah Ente kagak perlu bayar iuran bulan ini.';

  @override
  String get clWaiting => 'Nunggu';

  @override
  String clWaitingFor(String duration) {
    return 'Nunggu ditanganin, udah $duration';
  }

  @override
  String clWorkingFor(String duration) {
    return 'Lagi dikerjain, udah $duration';
  }

  @override
  String get clBefore => 'Sebelonnye';

  @override
  String get clAfter => 'Sesudahnye';

  @override
  String billsYearProgress(int paid, int total) {
    return '$paid dari $total bulan lunas';
  }

  @override
  String get billsYearNone => 'Belon ade tagihan terbit';

  @override
  String billsNoArrears(int count) {
    return 'Kagak ade tunggakan. $count bulan ke depan bisa dibayar duluan.';
  }

  @override
  String billsOpenOne(String month, String amount) {
    return 'Sise tagihan $month: $amount';
  }

  @override
  String billsOpenMany(int count, String amount) {
    return 'Sise tagihan $count bulan: $amount';
  }

  @override
  String get billsAdvance => 'Bisa bayar duluan';

  @override
  String get billsNoBill => 'Kagak ade tagihan';

  @override
  String get billsNoBillNote => 'Rumah ente kagak punya tagihan di bulan ini.';

  @override
  String get billsTotal => 'Total tagihan';

  @override
  String get billsTotalPaid => 'Total dibayar';

  @override
  String billsCredit(String amount) {
    return 'Titipan $amount';
  }
}

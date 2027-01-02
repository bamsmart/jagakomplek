// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Javanese (`jv`).
class AppLocalizationsJv extends AppLocalizations {
  AppLocalizationsJv([String locale = 'jv']) : super(locale);

  @override
  String get appTitle => 'Jaga Komplek';

  @override
  String get greetingMorning => 'Sugeng enjang,';

  @override
  String get greetingAfternoon => 'Sugeng siang,';

  @override
  String get greetingEvening => 'Sugeng sonten,';

  @override
  String get greetingNight => 'Sugeng ndalu,';

  @override
  String get back => 'Bali';

  @override
  String get cancel => 'Batal';

  @override
  String get close => 'Tutup';

  @override
  String get retry => 'Coba Maneh';

  @override
  String get skip => 'Liwati';

  @override
  String get next => 'Terusake';

  @override
  String get startNow => 'Miwiti Saiki';

  @override
  String get seeAll => 'Deleng kabeh';

  @override
  String get exitAppTitle => 'Metu saka aplikasi?';

  @override
  String get exitAppMessage => 'Yakin arep metu saka aplikasi Jaga Komplek?';

  @override
  String get exitAppConfirm => 'Nggih, metu';

  @override
  String get offlineModeBanner =>
      'Mode offline · Nampilake data pungkasan sing kesimpen';

  @override
  String failedQueueBanner(int count) {
    return '$count kiriman offline gagal permanen.';
  }

  @override
  String get updateRequiredTitle => 'Monggo dianyari dhisik aplikasine';

  @override
  String get updateRequiredMessage =>
      'Versi ing HP iki wis lawas banget. Anyari saiki supaya data iuran, patroli, lan SOS tetep bener. Data panjenengan aman.';

  @override
  String get updateRequiredAction => 'Anyari ing Play Store';

  @override
  String get updateRequiredEmergency => 'Darurat? Bukak aplikasi dhisik';

  @override
  String get updateRequiredStoreFailed =>
      'Play Store ora bisa dibukak. Alamate wis disalin.';

  @override
  String get languageSectionTitle => 'Basa aplikasi';

  @override
  String get languageSectionSubtitle =>
      'Pilih basa sing paling gayeng lan kepenak diwaca (ID, EN, Jawa, Sunda, Betawi).';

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
      'Pilih gaya sing paling kepenak diwaca. Mung disimpen ing HP iki.';

  @override
  String get introSlide1Badge => '1 · KEAMANAN POS';

  @override
  String get introSlide1Title => 'Patroli Satpam Kepantau Langsung';

  @override
  String get introSlide1Subtitle =>
      'Foto patroli nganggo GPS lan jam asli anti-titip absen, pepak karo cathetan tamu lan gerbang.';

  @override
  String get introSlide1Highlight1 =>
      'Selfie mlebu shift lan proteksi PIN \"Dudu aku\"';

  @override
  String get introSlide1Highlight2 =>
      'Tetep mlaku senajan sinyal pos ilang (offline-first)';

  @override
  String get introSlide2Badge => '2 · IURAN & KAS';

  @override
  String get introSlide2Title => 'Iuran Kecathet, Arus Kas Terbuka';

  @override
  String get introSlide2Subtitle =>
      'Unggah akeh struk bebarengan nganggo waca otomatis OCR, pepak grafik deteksi kejanggalan kas.';

  @override
  String get introSlide2Highlight1 =>
      'Bukti bayar lan kuitansi digital langsung ing HP warga';

  @override
  String get introSlide2Highlight2 =>
      'Pengeling iuran otomatis saben jam 12:30 WIB nganti lunas';

  @override
  String get introSlide3Badge => '3 · WARGA TENTREM';

  @override
  String get introSlide3Title => 'Tanggap Darurat 1 Pencetan & Info Komplek';

  @override
  String get introSlide3Subtitle =>
      'Undang satpam jaga sanalika nalika darurat, pantau wara-wara penting, lan lapor keluhan kanthi gampang.';

  @override
  String get introSlide3Highlight1 =>
      'Alarm darurat langsung muni ing HP Pos lan Pengurus';

  @override
  String get introSlide3Highlight2 =>
      'Dirancang gampang banget, kepenak diwaca kabeh umur';

  @override
  String get loginTagline =>
      'Patroli satpam kepantau, iuran kecathet, warga tentrem.';

  @override
  String get signInCardTitle => 'Mlebu minangka Warga / Pengurus';

  @override
  String get signInCardSubtitle =>
      'Gunakake akun Google panjenengan supaya mlebu cepet tanpa sandi tambahan.';

  @override
  String get signInGoogle => 'Terusake nganggo Google';

  @override
  String get signingInGoogle => 'Nyambungake akun Google...';

  @override
  String get emailSignInLink => 'Mlebu nganggo email';

  @override
  String get emailSignInTitle => 'Mlebu nganggo email';

  @override
  String get emailSignInBody =>
      'Mung kanggo akun sing digawekake pengelola aplikasi. Warga lan pengurus mlebu nganggo Google.';

  @override
  String get emailSignInEmailLabel => 'Email';

  @override
  String get emailSignInPasswordLabel => 'Tembung sandi';

  @override
  String get emailSignInSubmit => 'Mlebu';

  @override
  String get emailSignInBusy => 'Nyambungake akun...';

  @override
  String get emailSignInWrong => 'Email utawa tembung sandi kleru.';

  @override
  String get emailSignInTooMany =>
      'Kakehan nyoba. Enteni sawetara menit banjur coba maneh.';

  @override
  String get emailSignInDisabled =>
      'Mlebu nganggo email durung aktif ing server. Gunakake akun Google.';

  @override
  String get orGuardDivider => 'utawa mlebu petugas';

  @override
  String get guardShiftMode => 'Mlebu minangka Satpam (PIN 6 angka)';

  @override
  String get registerHousePill => 'Daftarke omah';

  @override
  String get installAppPill => 'Pasang aplikasi';

  @override
  String get firstTimeTitle => 'Nembe sepisan?';

  @override
  String get firstTimeSubtitle =>
      'Pengurus nggawe komplek mung 2 menit. Pengurus liya, satpam, lan warga cukup mbukak link undangan.';

  @override
  String get createComplex => 'Gawe komplek anyar';

  @override
  String get joinComplex => 'Duwe link undangan? Gabung';

  @override
  String get demoRoleWarga => 'Warga';

  @override
  String get demoRoleSatpam => 'Satpam';

  @override
  String get demoRolePengurus => 'Pengurus';

  @override
  String get navHome => 'Ngarep';

  @override
  String get navBills => 'Tagihan';

  @override
  String get navReport => 'Lapor';

  @override
  String get navMore => 'Liyane';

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
  String get statusPendingShort => 'Ngenteni';

  @override
  String get statusUnpaidShort => 'Durung bayar';

  @override
  String get statusUnpaidTiny => 'Durung';

  @override
  String get heroPaidSubtitle =>
      'Matur nuwun sampun njagi komplek tetep aman lan resik.';

  @override
  String get heroPendingSubtitle =>
      'Bukti transfer panjenengan nembe dicocogake karo mutasi rekening.';

  @override
  String heroUnpaidSubtitle(int unpaidCount) {
    return 'Omah panjenengan kalebu $unpaidCount omah sing durung bayar wulan iki.';
  }

  @override
  String housesPaidProgress(int paidCount, int activeHouseCount) {
    return '$paidCount saka $activeHouseCount omah wis lunas';
  }

  @override
  String get payNow => 'Bayar saiki';

  @override
  String get payShort => 'Bayar';

  @override
  String get viewBillDetails => 'Deleng rincian tagihan';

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
  String get scheduleToday => 'Dina iki';

  @override
  String get scheduleTomorrow => 'Sesuk';

  @override
  String get menuGroupHome => 'Omahku';

  @override
  String get menuGroupDues => 'Iuran & kas';

  @override
  String get menuGroupComplex => 'Komplek & satpam';

  @override
  String get guardPointsThisMonth => 'Poin wulan iki';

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
  String get menuGroupApp => 'Setelan & liyane';

  @override
  String get announcementRead => 'Diwaca';

  @override
  String get announcementNew => 'Anyar';

  @override
  String get announcementSensitiveWarning =>
      'Ati-ati: pengumuman iki ana link utawa nomer. Bayar iuran mung menyang rekening sing ana ing kaca pembayaran aplikasi.';

  @override
  String get announcementHeldLabel => 'Ngenteni persetujuan pengurus liyane';

  @override
  String emergencyIdleLabel(int totalSeconds) {
    return 'DARURAT · tahan $totalSeconds detik';
  }

  @override
  String emergencyTapHint(int totalSeconds) {
    return 'Tahan $totalSeconds detik aja diculake';
  }

  @override
  String emergencyHoldingLabel(int remainingSeconds) {
    return 'Nahan darurat... ($remainingSeconds dtk)';
  }

  @override
  String get kasTitle => 'Kas komplek';

  @override
  String get totalCashNow => 'Total kas komplek saiki';

  @override
  String get cashInLabel => 'Dhuwit Mlebu';

  @override
  String get cashOutLabel => 'Dhuwit Metu';

  @override
  String get cashInShort => 'Mlebu';

  @override
  String get cashOutShort => 'Metu';

  @override
  String get cashBalanceLabel => 'Saldo Kas';

  @override
  String get cashflowChartTitle => 'Grafik Arus Kas & Deteksi Kejanggalan';

  @override
  String get cashflowHealthyBadge => 'Arus Kas Aman';

  @override
  String cashflowAlertBadge(int count) {
    return '$count Perlu Dicek';
  }

  @override
  String get cashflowTapMonthHint =>
      'Tutul wulan ing ngisor kanggo ndeleng rincian mlebu, metu, lan saldo pungkasan kas.';

  @override
  String cashflowSummaryMonth(String fullMonthName) {
    return 'Ringkesan $fullMonthName';
  }

  @override
  String get adminPanelTitle => 'Panel Pengurus';

  @override
  String get adminVerifyTitle => 'Verifikasi bukti transfer';

  @override
  String get adminVerifySubtitle =>
      'Cocogake transfer warga karo mutasi rekening';

  @override
  String get acceptMatchedBtn => 'Tampa sing cocok';

  @override
  String get adminSectionActionCenter => 'Perlu ditangani';

  @override
  String get adminSectionHousesResidents => 'Omah & warga';

  @override
  String get adminSectionDuesMutations => 'Iuran & mutasi';

  @override
  String get adminSectionSchedulePatrol => 'Jadwal & patroli';

  @override
  String get adminSectionFinanceReports => 'Keuangan & laporan';

  @override
  String get adminSectionComplaintsNotices => 'Keluhan & wara-wara';

  @override
  String get adminSectionCommitteeSettings => 'Pengurus & setelan';

  @override
  String get adminSectionSystemSetup => 'Sistem & setup';

  @override
  String get billsHouseTitle => 'Tagihan omah';

  @override
  String get historyBtn => 'Riwayat';

  @override
  String get payDuesTitle => 'Bayar iuran';

  @override
  String get uploadProofTitle => 'Kirim bukti transfer';

  @override
  String get alreadyTransferredBtn => 'Kula sampun transfer, kirim bukti';

  @override
  String get viewDigitalReceiptBtn => 'Deleng kuitansi digital';

  @override
  String get officialReceiptBadge => 'Kuitansi Resmi · Wis Diverifikasi';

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
  String get reportNewBtn => 'Lapor anyar';

  @override
  String get noComplaintsTitle => 'Durung ana keluhan warga';

  @override
  String get createFirstReportBtn => 'Gawe laporan sepisan';

  @override
  String get submitReportBtn => 'Kirim laporan';

  @override
  String get beforePhotoTitle => 'Foto kahanan sadurunge (before)';

  @override
  String get beforePhotoSubtitle =>
      'Foto mbantu satpam lan pengurus langsung mriksa lokasi.';

  @override
  String get afterPhotoTitle => 'Foto sawise rampung (after)';

  @override
  String get afterPhotoSubtitle =>
      'Wajib njupuk foto bukti sawise masalah ditangani.';

  @override
  String get sirenActiveBadge => 'SIRINE POS & KOORDINATOR MURUB';

  @override
  String callGuardPost(String phoneSuffix) {
    return 'Telpon Pos Satpam$phoneSuffix';
  }

  @override
  String get callEmergency112 => 'Telpon 112 (Ambulans / Damkar / Polisi)';

  @override
  String get cancelFalseAlarmBtn => 'Batalake (salah pencet)';

  @override
  String get infoCctvTitle => 'Info & CCTV komplek';

  @override
  String guardRatingTitle(String period) {
    return 'Rating satpam $period';
  }

  @override
  String noGuardsOnDutyTitle(String period) {
    return 'Durung ana satpam jaga ing $period';
  }

  @override
  String get alreadyRatedNotice =>
      'Omah panjenengan sampun ngirim rating periode iki';

  @override
  String guardRatingClosedNotice(String startDay, String endDay, String month) {
    return 'Penilaian dibukak tanggal $startDay–$endDay $month';
  }

  @override
  String guardRatingOpenUntil(String endDay, String month) {
    return 'Penilaian dibukak nganti $endDay $month';
  }

  @override
  String guardRatingOpensButton(String startDay, String month) {
    return 'Dibukak tanggal $startDay $month';
  }

  @override
  String get profileMoreTitle => 'Profil & menu liyane';

  @override
  String get switchToAdminMode => 'Ganti menyang Mode Pengurus';

  @override
  String get menuCashAndReports => 'Kas & laporan keuangan komplek';

  @override
  String get menuPaymentHistory => 'Riwayat bayar & kuitansi';

  @override
  String get menuAllHousesStatus => 'Status iuran kabeh omah';

  @override
  String menuAllHousesCount(int count) {
    return 'Status iuran $count omah';
  }

  @override
  String get menuAllAnnouncements => 'Kabeh wara-wara komplek';

  @override
  String get menuCctvAndContacts => 'CCTV, grup WA & nomer penting';

  @override
  String get menuMonthlyGuardRating => 'Rating satpam saben wulan';

  @override
  String get menuRegisterTenant => 'Daftarke sing ngontrak omah';

  @override
  String get menuNotificationSettings => 'Setelan notifikasi';

  @override
  String get menuReportIssue => 'Laporake masalah & saran';

  @override
  String get menuInstallGuide => 'Panduan pasang aplikasi ing layar ngarep';

  @override
  String get menuPrivacyPolicy => 'Kebijakan privasi';

  @override
  String get privacyPolicyCopied =>
      'Alamat kebijakan privasi wis disalin. Tempel ing browser.';

  @override
  String get menuSwitchAccount => 'Ganti akun / metu';

  @override
  String get allHousesStatusTitle => 'Status iuran kabeh omah';

  @override
  String get myHouseTitle => 'Omah panjenengan';

  @override
  String get aboutThisPageTitle => 'Babagan kaca iki';

  @override
  String allHousesPrivacyInfo(String house) {
    return 'Mung nampilake nomer omah lan status kanggo njaga privasi warga. Omah panjenengan ($house) ditandhani bingkai kandel.';
  }

  @override
  String get registerTenantTitle => 'Daftarke penyewa';

  @override
  String get notificationSettingsTitle => 'Setelan notifikasi';

  @override
  String get installGuideTitle => 'Pasang aplikasi ing layar ngarep';

  @override
  String get waitingAdminApprovalBadge => 'Ngenteni persetujuan pengurus';

  @override
  String get backToLoginDemoBtn => 'Bali menyang Mlebu / Coba demo';

  @override
  String get paymentHistoryTitle => 'Riwayat pembayaran';

  @override
  String get financeAndSpecialDuesTitle => 'Laporan keuangan & iuran tambahan';

  @override
  String get noMonthlyReportsTitle => 'Durung ana laporan saben wulan';

  @override
  String get noSpecialDuesTitle => 'Durung ana iuran tambahan';

  @override
  String get complaintDetailTitle => 'Rincian keluhan';

  @override
  String get reopenComplaintBtn => 'Masalah durung rampung? Bukak maneh';

  @override
  String get announcementsTitle => 'Wara-wara komplek';

  @override
  String get activeResidentScoreTitle => 'Skor Warga Aktif';

  @override
  String get feedbackTitle => 'Laporake masalah & saran';

  @override
  String get sendToDevAndAdminBtn => 'Kirim menyang developer & pengurus';

  @override
  String get communityModulesTitle => 'Modul komunitas warga';

  @override
  String get guardPostTitle => 'Pos Satpam';

  @override
  String get noRoundYet => 'Durung ana ronde';

  @override
  String patrolRoundLabel(int roundNumber) {
    return 'Patroli Ronde $roundNumber';
  }

  @override
  String get notCheckedInShift => 'Durung mlebu shift';

  @override
  String get notOnDuty => 'Ora jaga';

  @override
  String get noCheckpointsYet => 'Durung ana pos patroli';

  @override
  String get askAdminAddCheckpoint =>
      'Nyuwun pengurus nambahake titik pos dhisik';

  @override
  String photoCheckpointBtn(String checkpointName) {
    return 'Foto $checkpointName';
  }

  @override
  String roundCompleteLabel(String roundLabel) {
    return '$roundLabel pepak';
  }

  @override
  String get guardMenuShiftSchedule => 'Jadwal shift & tawaran ganti';

  @override
  String get guardMenuPatrolHistory => 'Riwayat patroli & sanggahan';

  @override
  String get guardMenuEntrustedHouses => 'Omah titipan (rahasia pos)';

  @override
  String get guardMenuComplaints => 'Tugas keluhan warga';

  @override
  String get guardMenuExtraActivity => 'Lapor aktivitas tambahan (+5 poin)';

  @override
  String get guardMenuShiftSwap => 'Tukar shift / Nyuwun izin';

  @override
  String get guardMenuPayslip => 'Slip gaji saben wulan';

  @override
  String get guardMenuCashAdvance => 'Ajokake kasbon';

  @override
  String get guardMenuEmergency => 'Penanganan darurat pos';

  @override
  String get guardMenuRules => 'Aturan tugas & poin satpam';

  @override
  String get guardSwitchAccountBtn => 'Ganti akun / metu pos';

  @override
  String get guardEndShiftConfirmTitle => 'Mungkasi shift?';

  @override
  String get fieldGuardMonthlySalary => 'Bayaran pokok saben sasi';

  @override
  String patrolCameraTitle(String checkpointName) {
    return 'Kamera Patroli · $checkpointName';
  }

  @override
  String get extraActivityTitle => 'Lapor aktivitas tambahan';

  @override
  String get shiftSwapTitle => 'Tukar shift / Nyuwun izin';

  @override
  String get payslipTitle => 'Slip gaji saben wulan';

  @override
  String get gateAndLogbookTitle => 'Pos gerbang & buku mutasi';

  @override
  String get pointsAndRatingTitle => 'Poin & rating wulan iki';

  @override
  String get cashAdvanceTitle => 'Ajokake kasbon';

  @override
  String get guardRulesTitle => 'Aturan tugas & poin satpam';

  @override
  String get submitRequestBtn => 'Kirim pengajuan';

  @override
  String get submitCashAdvanceBtn => 'Kirim pengajuan kasbon';

  @override
  String get saveToLogbookBtn => 'Simpen ing buku mutasi';

  @override
  String get notMeLockPinBtn => 'Dudu aku (Kunci PIN)';

  @override
  String get takeThisShiftBtn => 'Jupuk shift iki';

  @override
  String get markHandledAndLogBtn => 'Tandhani rampung & cathet mutasi';

  @override
  String get activeEmergencyAlarmBadge => 'ALARM DARURAT MURUB';

  @override
  String get noActiveEmergencyLabel => 'Ora ana panggilan darurat aktif saiki';

  @override
  String get noActiveComplaintsTask => 'Ora ana tugas keluhan aktif';

  @override
  String get proportionalBaseSalary => 'Gaji pokok proporsional';

  @override
  String get patrolDeduction => 'Potongan patroli';

  @override
  String get netTakeHomePay => 'Total ditampa resik';

  @override
  String get adminShiftPatrolApprovalTitle =>
      'Persetujuan pengganti shift & patroli ditandhani';

  @override
  String get adminDualApprovalExpenseTitle =>
      'Dhuwit metu butuh acc pengurus kapindho (>Rp1 jt)';

  @override
  String get adminTotalCash => 'Total kas';

  @override
  String adminPendingTransfers(int count) {
    return '$count bukti transfer';
  }

  @override
  String adminUnpaidCount(int count) {
    return '$count durung bayar';
  }

  @override
  String get createComplexTitle => 'Gawe komplek anyar';

  @override
  String get joinByInviteTitle => 'Gabung liwat undangan';

  @override
  String get securityCategory => 'Keamanan';

  @override
  String get cleaningCategory => 'Karesikan';

  @override
  String get committeeInviteBadge => 'Undangan pengurus';

  @override
  String get guardPersonalPhoneBadge => 'HP pribadi satpam';

  @override
  String get pinLabel => 'PIN';

  @override
  String get repeatPinLabel => 'Baleni PIN';

  @override
  String get savePinBtn => 'Simpen PIN';

  @override
  String onboardingStepProgress(int current, int total) {
    return 'Langkah $current saka $total';
  }

  @override
  String valRequired(String fieldName) {
    return '$fieldName kudu diisi.';
  }

  @override
  String get valTextUnclear =>
      'Laporane durung bisa dimangerteni. Tulisen masalah lan panggonane, contone: Lampu dalan mati ing ngarep blok B.';

  @override
  String valMinChars(String fieldName, int minLength) {
    return '$fieldName paling sethithik $minLength aksara.';
  }

  @override
  String valMaxChars(String fieldName, int maxLength) {
    return '$fieldName paling akeh $maxLength aksara.';
  }

  @override
  String valPhoneChars(String fieldName) {
    return '$fieldName mung entuk isi angka, spasi, +, utawa garis.';
  }

  @override
  String valPhoneInvalid(String fieldName) {
    return 'Format $fieldName ora pas (nganggo 08... utawa +628..., 10–14 angka).';
  }

  @override
  String valEmailInvalid(String fieldName) {
    return 'Format $fieldName ora pas (contone: jeneng@email.com).';
  }

  @override
  String valNameNeedLetter(String fieldName) {
    return '$fieldName kudu ana hurufe.';
  }

  @override
  String valNameChars(String fieldName) {
    return '$fieldName mung entuk isi huruf, spasi, titik, koma, utawa petik.';
  }

  @override
  String get valPlateRequired => 'Nomor polisi kudu diisi.';

  @override
  String get valPlateInvalid =>
      'Format nomor polisi ora pas (contone: B 1234 ABC).';

  @override
  String get valPinRequired => 'PIN 6 angka kudu diisi.';

  @override
  String get valPinSixDigits => 'PIN kudu 6 angka.';

  @override
  String valAmountTooBig(String fieldName, String maxFormatted) {
    return '$fieldName kegedhen (maksimal $maxFormatted).';
  }

  @override
  String valAmountInvalid(String fieldName) {
    return '$fieldName kudu angka sing bener.';
  }

  @override
  String valAmountPositive(String fieldName) {
    return '$fieldName kudu luwih saka Rp0.';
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
  String get valComplexNameMin => 'Jeneng komplek minimal 3 huruf.';

  @override
  String get valFillBlock => 'Isi blok';

  @override
  String get valHouseNumberHint => 'Contone 12 utawa 12A';

  @override
  String get valEnterDigits => 'Isi angka';

  @override
  String get valAtLeastOneFee => 'Isi minimal siji iuran saben wulan.';

  @override
  String get valPinMismatch => 'PIN lan baleni PIN durung padha.';

  @override
  String get pickFromContactsTooltip => 'Pilih saka Kontak HP';

  @override
  String get photoZoomViewLabel => 'Deleng';

  @override
  String get createComplexHeadline => 'Cukup isi iki, liyane bisa mengko';

  @override
  String get createComplexSubtitle =>
      'Panjenengan dadi Ketua. Isi omah panjenengan lan rekening tujuan transfer. Titik patroli, jadwal satpam, lan aturan liyane bisa dilengkapi mengko.';

  @override
  String get fieldComplexName => 'Jeneng komplek';

  @override
  String get hintComplexName => 'Contone: Perumahan Griya Asri';

  @override
  String get fieldYourName => 'Jeneng Panjenengan';

  @override
  String get hintGoogleAccountName => 'Cocog karo akun Google';

  @override
  String get helperFounderHouse =>
      'Omahe Panjenengan dhewe. Pengurus uga warga lan melu bayar iuran.';

  @override
  String get sectionMonthlyDuesPerHouse => 'Iuran saben omah saben wulan';

  @override
  String get helperFirstBillNextMonth =>
      'Tagihan pisanan metu kanggo wulan iki. Isi 0 yen ora ana.';

  @override
  String get btnCreatingComplex => 'Lagi gawe komplek...';

  @override
  String get btnCreateComplex => 'Gawe komplek';

  @override
  String get fieldBlock => 'Blok';

  @override
  String get hintBlock => 'A';

  @override
  String get fieldHouseNumber => 'Nomor omah';

  @override
  String get hintHouseNumber => '12';

  @override
  String get joinCodeHeadline => 'Tempel link utawa ketik kode';

  @override
  String get joinCodeSubtitle =>
      'Link dikirim pengurus liwat WhatsApp. Warga uga bisa scan poster QR ing pos.';

  @override
  String get fieldInviteLinkOrCode => 'Link utawa kode undangan';

  @override
  String get hintInviteCode => 'Contone: K7MP4QRA';

  @override
  String get fieldWhatsappOptional => 'Nomor WhatsApp (opsional)';

  @override
  String btnJoinAsPosition(String position) {
    return 'Gabung dadi $position';
  }

  @override
  String get fieldPosQrCode => 'Kode QR HP pos (8 aksara)';

  @override
  String get hintEnterSixDigitPin => 'Lebokake 6 angka PIN';

  @override
  String get fieldComplexCode => 'Kode komplek';

  @override
  String get hintComplexCode => 'Contone: MELATI';

  @override
  String get fieldFullNameKtp => 'Jeneng lengkap miturut KTP';

  @override
  String get hintPersonNameExample => 'Contone: Hendro Kusuma';

  @override
  String get fieldActiveWhatsapp => 'Nomor WhatsApp aktif';

  @override
  String get hintPhoneExample => 'Contone: 0812-8899-8737';

  @override
  String get fieldActiveEmailOptional => 'Email aktif (opsional)';

  @override
  String get hintEmailExample => 'jeneng@email.com';

  @override
  String get fieldTenantName => 'Jeneng penyewa';

  @override
  String get hintTenantName => 'Contone: Mas Rizky';

  @override
  String get fieldTenantPhone => 'Nomor HP / WhatsApp penyewa';

  @override
  String get fieldTenantEmailOptional => 'Email penyewa (opsional)';

  @override
  String get hintTenantEmail => 'penyewa@email.com';

  @override
  String get fieldReceiptAmount => 'Nominal struk iki';

  @override
  String get fieldNoteOptional => 'Cathetan (opsional)';

  @override
  String get hintPayNextMonth => 'Contone: bayar sisan wulan ngarep';

  @override
  String get fieldDescribeComplaint => 'Critakake keluhan';

  @override
  String get hintDescribeComplaint =>
      'Contone: Lampu dalan cedhak blok B mati wiwit mau bengi';

  @override
  String get fieldFeedbackOptional => 'Saran utawa apresiasi (opsional)';

  @override
  String guardCommentLabel(String name) {
    return 'Komentar kanggo $name (opsional)';
  }

  @override
  String get guardCommentHint => 'Tuladha: grapyak, cekatan mbukak portal';

  @override
  String get fieldLicensePlate => 'Nomor polisi';

  @override
  String get hintLicensePlate => 'Contone: B 1026 EZP';

  @override
  String get fieldVehicleTypeNote => 'Jenis / warna kendaraan (opsional)';

  @override
  String hintSearchHouse(String exampleHouse) {
    return 'Golek nomor omah (contone $exampleHouse)…';
  }

  @override
  String get fieldExplainProof => 'Jelasake bukti Panjenengan';

  @override
  String get hintExplainProof =>
      'Contone: Wis transfer saka BCA a.n. Budi tanggal 5';

  @override
  String get fieldDescribeIssueOrFeedback => 'Critakake kendala utawa saran';

  @override
  String get hintAppFeedbackExample =>
      'Contone: Tombol bayar wis gampang banget';

  @override
  String get fieldShortNotes => 'Keterangan cekak';

  @override
  String get hintGateBulbExample => 'Contone: Ganti bohlam gerbang sisih kidul';

  @override
  String get fieldRequestReason => 'Alasan pengajuan';

  @override
  String get hintFamilyEventExample =>
      'Contone: Acara kulawarga ing njaba kutha';

  @override
  String get fieldAddLogbookNote => 'Tambah cathetan jaga';

  @override
  String get hintLogbookExample =>
      'Contone: Portal gerbang lancar, HT & senter pepak';

  @override
  String get fieldCoordinatorExplanation =>
      'Penjelasan cekak kanggo koordinator';

  @override
  String get hintRainHelpExample =>
      'Contone: Udan deres lan ngewangi warga ngunci gerbang';

  @override
  String get fieldConditionNote => 'Cathetan kahanan';

  @override
  String get hintHouseConditionExample =>
      'Contone: Pagar dikunci rapet, lampu teras murub';

  @override
  String get fieldResolutionNote => 'Cathetan rampunge tugas';

  @override
  String get hintLampFixedExample =>
      'Contone: Lampu wis diganti lan murub normal';

  @override
  String get fieldFieldHandlingNote => 'Cathetan penanganan ing lapangan';

  @override
  String get hintAmbulanceCoordExample =>
      'Contone: Wis koordinasi ambulans & kulawarga';

  @override
  String get fieldCashAdvanceAmount => 'Jumlah kasbon';

  @override
  String get hintCashAdvanceAmount => 'Contone: 500.000';

  @override
  String get fieldCashAdvancePurpose => 'Keperluan';

  @override
  String get hintCashAdvancePurpose => 'Contone: Biaya sekolah anak';

  @override
  String get fieldFromAccount => 'Saka rekening';

  @override
  String get fieldToAccount => 'Menyang rekening';

  @override
  String get fieldDestinationAccount => 'Rekening tujuan';

  @override
  String get fieldSelectAccount => 'Pilih rekening';

  @override
  String get fieldCategory => 'Kategori';

  @override
  String get fieldAmount => 'Nominal';

  @override
  String get hintAmountLarge => 'Contone: 1.250.000';

  @override
  String get hintAmountMedium => 'Contone: 250.000';

  @override
  String get hintAmountMillion => 'Contone: 1.000.000';

  @override
  String get fieldDescription => 'Keterangan';

  @override
  String get hintPortalRepair => 'Contone: Dandani palang portal gerbang';

  @override
  String get fieldNote => 'Cathetan';

  @override
  String get fieldBankOrCashBalance => 'Saldo mutasi bank / itungan fisik';

  @override
  String get fieldDiscrepancyNote => 'Cathetan selisih (yen ana)';

  @override
  String get fieldSelectGuard => 'Pilih satpam';

  @override
  String get fieldInstructionForGuard => 'Arahan kanggo satpam';

  @override
  String get hintFixedNormal => 'Contone: Wis didandani lan mlaku normal';

  @override
  String get fieldAnnouncementTitle => 'Judhul pengumuman';

  @override
  String get fieldAnnouncementBody => 'Isi pengumuman';

  @override
  String get fieldPosition => 'Jabatan';

  @override
  String get fieldSuccessorAdminName => 'Jeneng pengurus penerus';

  @override
  String get fieldBalanceVerificationNote =>
      'Cathetan verifikasi saldo / selisih';

  @override
  String get hintCsvHouses => 'A,15,Gang Melati';

  @override
  String get fieldFullName => 'Jeneng lengkap';

  @override
  String get hintGuardName => 'Contone: Pak Agus';

  @override
  String get fieldPhoneNumber => 'Nomor HP';

  @override
  String get fieldGuardName => 'Jeneng satpam';

  @override
  String get fieldGuardWhatsappOptional => 'Nomor WA satpam (opsional)';

  @override
  String get fieldCheckpointName => 'Jeneng titik';

  @override
  String get hintCheckpointName => 'Contone: Gang Mawar';

  @override
  String get fieldBankName => 'Jeneng bank';

  @override
  String get hintBankName => 'Contone: BCA';

  @override
  String get fieldAccountNumber => 'Nomor rekening';

  @override
  String get fieldAccountHolder => 'Atas nama';

  @override
  String get fieldMergePrimaryHouse =>
      'Gabung menyang omah utama (2 kavling = 1)';

  @override
  String get fieldSearchHouseOrResident =>
      'Golek nomor omah utawa jeneng warga';

  @override
  String get fieldNewMonthlyRate => 'Tarif anyar saben wulan';

  @override
  String get hintNewMonthlyRate => 'Contone: 120.000';

  @override
  String get fieldDuesName => 'Jeneng iuran';

  @override
  String get fieldMonthlyAmountPerHouse => 'Nominal saben omah saben wulan';

  @override
  String get hintSpecialDuesAmount => 'Contone: 50.000';

  @override
  String get fieldPasteBankCsv => 'Tempel CSV / mutasi rekening BCA';

  @override
  String get fieldAdditionalNoteOptional => 'Cathetan tambahan (opsional)';

  @override
  String get hintUniqueCodeShortfall => 'Contone: Kurang kode unik Rp12';

  @override
  String get takeFacePhotoTitle => 'Jupuk foto rai';

  @override
  String get takeFacePhotoSubtitle => 'Rai madhep kamera, tanpa topi/masker';

  @override
  String get pickFromGalleryTitle => 'Pilih saka galeri';

  @override
  String get guardCheckInTitle => 'Mlebu shift satpam';

  @override
  String get dialogRecordExpenseTitle => 'Cathet dhuwit metu';

  @override
  String get dialogRecordOtherIncomeTitle => 'Cathet pemasukan liyane';

  @override
  String get dialogAccountTransferTitle => 'Transfer antar rekening';

  @override
  String get dialogReconcileBalanceTitle => 'Rekonsiliasi saldo';

  @override
  String get dialogAssignToGuardTitle => 'Tugaske menyang satpam';

  @override
  String get markImportantAnnouncement => 'Tandhani pengumuman penting';

  @override
  String get flagCommunityVoting => 'Kegiatan & Voting warga';

  @override
  String get flagGateGuestbook => 'Buku tamu ing pos gerbang';

  @override
  String get flagEntrustedHouses => 'Titip Omah';

  @override
  String get flagNeighborHelp => 'Tulung-tinulung & Silih Barang';

  @override
  String get flagResidentDirectory => 'Usaha Warga (Direktori)';

  @override
  String get flagGangCompetition => 'Lomba Gang & Hadiah Warga Paling Aktif';

  @override
  String get flagNightWatchNews => 'Ronda Warga & Kabar Warga';

  @override
  String get flagCommitteeAppreciation =>
      'Apresiasi Pengurus (Warga menyang Pengurus)';

  @override
  String get dialogAddGuardTitle => 'Tambah satpam';

  @override
  String get dialogCreateSpecialDuesTitle => 'Gawe iuran tambahan';

  @override
  String get dialogDuesPeriodTitle => 'Dawakke masa laku iuran';

  @override
  String get dialogRegistrationRejectedTitle => 'Pendaftaran ditolak';

  @override
  String get adminAuditLogTitle => 'Log Audit Pengurus';

  @override
  String get dialogNotYouCheckInTitle => 'Dudu Panjenengan sing mlebu shift?';

  @override
  String get cashAdvanceShortTitle => 'Kasbon';

  @override
  String get dialogAddVehicleTitle => 'Tambah kendaraan omah';

  @override
  String get dialogDeleteAccountTitle => 'Busak akun & data pribadi?';

  @override
  String get registerHouseTitle => 'Dhaftarake omah Panjenengan';

  @override
  String get waitingApprovalTitle => 'Ngenteni persetujuan';

  @override
  String get fieldOpeningAccount => 'Rekening';

  @override
  String get fieldOpeningAmount => 'Saldo (Rp)';

  @override
  String get hintOpeningAmount => 'Conto: 2500000';

  @override
  String get openingEstimatedTitle => 'Isih kira-kira';

  @override
  String get fieldLinkTitle => 'Judul';

  @override
  String get fieldEmergencyContactName => 'Jeneng kontak darurat';

  @override
  String get fieldEmergencyContactPhone => 'Nomer kontak darurat';

  @override
  String get profileWaReminderTitle => 'Pangeling iuran liwat WhatsApp';

  @override
  String get profileWaReminderSubtitle => 'Dikirim sadurunge jatuh tempo.';

  @override
  String get profileCompletionTitle => 'Lengkapi data diri';

  @override
  String get removeReasonLabel => 'Alesan';

  @override
  String get rejectReasonLabel => 'Alesan ditolak';

  @override
  String get rotateCodeDialogTitle => 'Ganti kode komplek?';

  @override
  String get complexSetupTitle => 'Persiapan komplek';

  @override
  String get payMonthsLabel => 'Pilih cacahe sasi';

  @override
  String payMonthsChip(int count) {
    return '$count sasi';
  }

  @override
  String payMonthsNotIssued(int count) {
    return 'Lagi $count sasi tagihan sing metu; sasi sabanjure durung bisa dibayar dhisik.';
  }

  @override
  String payMonthsPending(String months) {
    return '$months lagi dicek bendahara.';
  }

  @override
  String get payBankLabel => 'Rekening tujuan komplek';

  @override
  String get payExactNominalLabel => 'Transfer persis nominal iki';

  @override
  String get payCopyBtn => 'Salin';

  @override
  String payAccountCopied(String bank) {
    return 'Nomer rekening $bank wis disalin.';
  }

  @override
  String get payCopyAccountTooltip => 'Salin nomer rekening';

  @override
  String payCopied(String amount) {
    return 'Nominal $amount wis disalin.';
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
    return 'Wis dipotong saldo titipan $amount';
  }

  @override
  String get payProofTitle => 'Bukti transfer & nominal';

  @override
  String get payNeedsAction => 'Perlu tindakan sampeyan';

  @override
  String get payGalleryBtn => 'Galeri';

  @override
  String get payCameraBtn => 'Kamera';

  @override
  String get payManyBtn => 'Akeh';

  @override
  String payManyCount(int count) {
    return '+ ($count/10)';
  }

  @override
  String get payScanning => 'Lagi mindai teks bukti transfer...';

  @override
  String get payNoProofYet => 'Durung ana bukti transfer, tutul Galeri/Kamera';

  @override
  String get payProofAttached => 'Bukti wis dilampirake';

  @override
  String get payProofView => 'Deleng';

  @override
  String get payOcrUnread =>
      'Nominal durung kewaca otomatis, isi jumlah ing ngisor';

  @override
  String payOcrDetails(String amount, String date, String ref, String status) {
    return '$amount · $date · Ref $ref · $status';
  }

  @override
  String get payOcrStatusSucceeded => 'Kasil';

  @override
  String get payOcrStatusInProgress => 'Lagi diproses';

  @override
  String get payOcrStatusFailed => 'Gagal';

  @override
  String get payOcrStatusManual => 'Perlu dicek manual';

  @override
  String get payDateUnread => 'Tanggal ora kewaca';

  @override
  String get payRemoveProof => 'Busak bukti';

  @override
  String get payRescanOcr => 'Pindai maneh';

  @override
  String payProofLabel(String house) {
    return 'Bukti transfer $house';
  }

  @override
  String payProofAmountSubtitle(String amount) {
    return 'Jumlah $amount';
  }

  @override
  String get payAmountLabel => 'Jumlah sing ditransfer *';

  @override
  String payMinAmount(String amount) {
    return 'Min. $amount';
  }

  @override
  String get payNoteHint =>
      'Cathetan (opsional, umpamane wis kalebu kebersihan)';

  @override
  String get paySubmitBtn => 'Kirim bukti bayar';

  @override
  String payHintNoProofNoAmount(String amount) {
    return 'Lampirake bukti transfer lan isi jumlah paling sithik $amount.';
  }

  @override
  String get payHintNoProof =>
      'Lampirake bukti transfer (Galeri utawa Kamera) dhisik.';

  @override
  String get payHintOcrFailed =>
      'Struk nuduhake transfer GAGAL. Lampirake bukti transfer sing kasil.';

  @override
  String get payHintBatchMissing => 'Isi nominal ing saben struk dhisik.';

  @override
  String payHintBatchBelowMin(String amount) {
    return 'Total kabeh struk paling sithik $amount miturut total tagihan.';
  }

  @override
  String payHintBelowMin(String amount) {
    return 'Jumlah transfer paling sithik $amount miturut total tagihan. Transfer luwih saka sepisan? Nganggo \"Akeh\".';
  }

  @override
  String get payWarnReused =>
      'Foto bukti iki wis tau dikirim. Priksa dudu struk lawas; bendahara bakal mriksa.';

  @override
  String get payWarnInProgress =>
      'Struk statuse \"Lagi diproses\". Priksa transfer wis kasil sadurunge ngirim.';

  @override
  String payWarnOcrMismatch(String amount) {
    return 'Nominal ing struk ($amount) beda karo sing sampeyan isi. Bendahara bakal nyocokake manual.';
  }

  @override
  String payWarnNoUniqueCode(String code) {
    return 'Tanpa kode unik +Rp$code, bendahara nyocokake transfer manual dadi verifikasi bisa luwih suwe.';
  }

  @override
  String payWarnDateFuture(String date) {
    return 'Tanggal struk ($date) ana ing mbesuk. Priksa fotone bener; bendahara bakal mriksa.';
  }

  @override
  String payWarnDateOld(String date, String month) {
    return 'Tanggal struk ($date) adoh sadurunge tagihan $month. Priksa dudu struk lawas; bendahara bakal mriksa.';
  }

  @override
  String payWarnOtherAccount(String account) {
    return 'Struk kayane menyang rekening $account, dudu rekening sing dipilih.';
  }

  @override
  String paySwitchAccountBtn(String account) {
    return 'Pilih $account';
  }

  @override
  String payOverpaid(String amount) {
    return 'Kaluwihan $amount mlebu saldo titipan omah sawise diverifikasi.';
  }

  @override
  String get payOverpayTitle => 'Jumlah transfer adoh ing ndhuwur tagihan';

  @override
  String payOverpayBody(String amount, String bill) {
    return 'Sampeyan ngisi $amount, tagihane $bill. Yen bener, kaluwihane mlebu saldo titipan omah sawise diverifikasi bendahara.';
  }

  @override
  String get payOverpayFix => 'Benerake jumlah';

  @override
  String get payOverpayConfirm => 'Iya, bener';

  @override
  String get paySubmitted => 'Bukti wis dikirim! Tagihan ngenteni verifikasi.';

  @override
  String get paySubmittedOffline =>
      'Bukti disimpen ing HP lan bakal dikirim otomatis yen online.';

  @override
  String get payNoAccount =>
      'Rekening tujuan transfer durung diisi pengurus. Sauntara iuran dibayar tunai menyang pengurus lan dicathet ing aplikasi.';

  @override
  String get payNothingDue => 'Ora ana tagihan sing kudu dibayar saiki.';

  @override
  String payNothingDuePending(String note) {
    return 'Ora ana tagihan liyane sing kudu dibayar. $note';
  }

  @override
  String payCoveredByCredit(String months, String amount) {
    return 'Tagihan $months wis ketutup saldo titipan omah ($amount). Ora perlu transfer.';
  }

  @override
  String payBatchTotal(int count) {
    return 'Jumlah sing ditransfer ($count struk)';
  }

  @override
  String payBatchMinMet(String amount) {
    return 'Min. $amount wis cukup';
  }

  @override
  String payBatchShort(String amount) {
    return 'Kurang $amount saka tagihan';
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
  String get payBatchOcrUnread => 'Nominal ora kewaca · isi manual';

  @override
  String get payBatchRemove => 'Busak struk';

  @override
  String payDuplicatesSkipped(int count) {
    return '$count foto dobel dilewati otomatis.';
  }

  @override
  String get unsyncedQueueLogoutTitle => 'Ana data durung kekirim';

  @override
  String unsyncedQueueLogoutBody(int count) {
    return 'Isih ana $count data offline sing durung kekirim menyang server. Data kuwi tetep disimpen ing HP iki lan kekirim otomatis yen sampeyan mlebu maneh nganggo akun sing padha. Akun liya ora bisa ndeleng utawa ngirim. Yen ora mlebu maneh sajroning 30 dina, data kuwi dibusak.';
  }

  @override
  String get unsyncedQueueLogoutConfirm => 'Tetep metu';

  @override
  String get fieldHouseWatchSelectHouse => 'Pilih omah';

  @override
  String get fieldHouseWatchEmergencyContactOptional =>
      'Kontak darurat (opsional)';

  @override
  String get hintHouseWatchEmergencyContact =>
      'Conto: 0812xxxx utawa kulawarga ing blok sebelah';

  @override
  String get fieldHouseWatchNotesOptional =>
      'Cathetan kanggo satpam (opsional)';

  @override
  String get hintHouseWatchNotes =>
      'Conto: lampu teras otomatis murub, kunci dititipake sedulur';

  @override
  String get fieldGuardPinOptional =>
      'PIN 6 angka (opsional — kosongake kanggo acak otomatis)';

  @override
  String get hintGuardPinExample => 'Conto: 739204';

  @override
  String get fieldGuardNewPinSixDigits => 'PIN anyar 6 angka';

  @override
  String get adminAddGuardTitle => 'Tambah satpam';

  @override
  String get adminPosQrTitle => 'Gawe QR HP Pos';

  @override
  String get adminPublishScheduleTitle => 'Terbitake jadwal shift';

  @override
  String get cancelRegistrationBtn => 'Batalake pendaftaran';

  @override
  String get cancelRegistrationConfirmTitle => 'Batalake pendaftaran omah?';

  @override
  String get cancelRegistrationConfirmBody =>
      'Pengajuan omah sampeyan bakal dibatalake supaya bisa ndaftar ing komplek liya utawa miwiti maneh.';

  @override
  String get cancelRegistrationConfirmAction => 'Ya, batalake';

  @override
  String get cancellingRegistrationLabel => 'Mbatalake...';

  @override
  String get editShortLabel => 'Owah';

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
  String get dialogRemoveVehicleTitle => 'Busak kendaraan?';

  @override
  String dialogRemoveVehicleBody(String plate, String model) {
    return 'Busak $plate ($model) saka dhaptar kendaraan omah sampeyan?';
  }

  @override
  String get vehicleRemovedSuccess => 'Kendaraan kabusak.';

  @override
  String get saveShortLabel => 'Simpen';

  @override
  String get deleteShortLabel => 'Busak';

  @override
  String get caTitle => 'Akses pengurus';

  @override
  String get caInfo =>
      'Kabeh pengurus bisa ngatur kabeh fitur. Pengeluaran gedhe tetep butuh persetujuan pengurus liyane, lan ora ana sing nyetujoni pembayaran omahe dhewe.';

  @override
  String get caCanManage => 'Bisa ngatur kabeh fitur';

  @override
  String get caReadOnly => 'Maca wae';

  @override
  String get caYou => 'Panjenengan';

  @override
  String get caAuditorToggle => 'Pemeriksa kas melu ngatur';

  @override
  String get caAuditorToggleHelp =>
      'Yen mati, pemeriksa kas mung bisa ndeleng lan menehi tandha pemeriksaan laporan.';

  @override
  String get caAuditorOn => 'Pemeriksa kas saiki bisa ngatur kabeh fitur.';

  @override
  String get caAuditorOff => 'Pemeriksa kas bali maca wae.';

  @override
  String get caRemoveAction => 'Mandhegake';

  @override
  String caRemoveTitle(String name) {
    return 'Mandhegake $name?';
  }

  @override
  String caRemoveBody(String name) {
    return 'Usulan iki kudu disetujoni pengurus liyane sajrone 7 dina. Sawise disetujoni, akses pengurus $name langsung mandheg.';
  }

  @override
  String get caReasonLabel => 'Alasan';

  @override
  String get caReasonHint => 'Contone: ora aktif telung sasi';

  @override
  String get caReasonTooShort => 'Tulisen alasan paling sithik 5 huruf.';

  @override
  String get caSendProposal => 'Kirim usulan';

  @override
  String get caProposalSent =>
      'Usulan dikirim. Ngenteni persetujuan pengurus liyane.';

  @override
  String get caResignAction => 'Mundur saka pengurus';

  @override
  String get caResignTitle => 'Mundur saka pengurus?';

  @override
  String get caResignBody =>
      'Akses pengurus panjenengan mandheg dina iki. Data sing wis dicathet tetep kasimpen.';

  @override
  String get caResignConfirm => 'Iya, mundur';

  @override
  String get caResignDone => 'Panjenengan wis mundur saka pengurus.';

  @override
  String get caPendingTitle => 'Usulan ngenteni persetujuan';

  @override
  String caPendingItem(String requester, String target, String reason) {
    return '$requester ngusulake mandhegake $target: $reason';
  }

  @override
  String get caApprove => 'Setujoni';

  @override
  String get caCancelProposal => 'Batalake';

  @override
  String get caApproved => 'Pemberhentian disetujoni.';

  @override
  String get caCancelled => 'Usulan dibatalake.';

  @override
  String get caDemoOnly =>
      'Ing mode demo, pemberhentian lan mundur ora dilakokake.';

  @override
  String get caLoadFailed => 'Dhaptar pengurus durung bisa dimuat.';

  @override
  String get caRetry => 'Coba maneh';

  @override
  String caApprovalProgress(int count, int required) {
    return 'Wis $count saka $required persetujuan.';
  }

  @override
  String caEffectiveAt(String time) {
    return 'Berlaku $time kejaba dibatalake ketua.';
  }

  @override
  String get caApprovalRecorded => 'Persetujuan sampeyan wis dicathet.';

  @override
  String get caKeepRoleAction => 'Batalake nganggo alasan';

  @override
  String get caKeepRoleTitle => 'Batalake pemberhentian sampeyan?';

  @override
  String get caKeepRoleBody =>
      'Tulis alasane. Alasan iki dikirim menyang kabeh warga.';

  @override
  String get caKeepRoleSend => 'Batalake pemberhentian';

  @override
  String get hwResultSafe => 'Aman';

  @override
  String get hwResultIssue => 'Ana sing aneh';

  @override
  String get hwIssueNoteLabel => 'Apa sing aneh?';

  @override
  String get hwIssueNoteHint => 'Contone: lawang samping kebukak';

  @override
  String get hwIssueNoteTooShort =>
      'Tulisen apa sing aneh, paling sithik 5 huruf.';

  @override
  String get hwPhotoOptional => 'Foto kahanan omah (oleh dilewati)';

  @override
  String get hwSaveCheck => 'Simpen cek';

  @override
  String hwSavedSafe(String house) {
    return 'Omah $house kacathet aman.';
  }

  @override
  String hwSavedIssue(String house) {
    return 'Kahanan aneh ing omah $house kacathet. Sing manggon lan pengurus wis dikabari.';
  }

  @override
  String get hwContactTitle => 'Kontak darurat';

  @override
  String hwContactBody(String contact) {
    return 'Hubungi $contact yen butuh sing manggon.';
  }

  @override
  String get hwContactEmpty =>
      'Sing manggon ora ninggal kontak darurat. Hubungi pengurus.';

  @override
  String get hwContactFailed =>
      'Kontak darurat durung bisa dibukak. Hubungi pengurus.';

  @override
  String hwLastIssue(String note) {
    return 'Kahanan aneh pungkasan: $note';
  }

  @override
  String get pdTitle => 'HP Pos sing kepasang';

  @override
  String get pdLimitNote => 'Paling akeh 5 HP Pos aktif saben komplek.';

  @override
  String get pdEmpty => 'Durung ana HP Pos sing kepasang.';

  @override
  String get pdActive => 'Aktif';

  @override
  String get pdRevoked => 'Dicabut';

  @override
  String pdLastSeen(String when) {
    return 'Pungkasan aktif $when';
  }

  @override
  String pdPairedBy(String name) {
    return 'Dipasang dening $name';
  }

  @override
  String get pdRename => 'Ganti jeneng';

  @override
  String get pdRevoke => 'Cabut';

  @override
  String pdRevokeTitle(String label) {
    return 'Cabut $label?';
  }

  @override
  String get pdRevokeBody =>
      'HP iki langsung metu saka mode Pos. Yen arep dienggo maneh, pasang ulang nganggo QR anyar.';

  @override
  String get pdRenameLabel => 'Jeneng HP Pos';

  @override
  String get pdRenameHint => 'Contone: Pos Gerbang Lor';

  @override
  String get pdLabelInvalid => 'Jeneng HP Pos 2 nganti 40 huruf.';

  @override
  String get pdSave => 'Simpen';

  @override
  String get pdRenamed => 'Jeneng HP Pos disimpen.';

  @override
  String get pdRevokedDone => 'HP Pos dicabut.';

  @override
  String get pdDemoOnly => 'Ing mode demo, dhaptar HP Pos ora ana.';

  @override
  String get pdLoadFailed => 'Dhaptar HP Pos durung bisa dimuat.';

  @override
  String get cwDraftRestored => 'Isian sampeyan sing mau wis dibalekake.';

  @override
  String get cwStartOver => 'Wiwiti saka awal';

  @override
  String get cashAmountReceivedLabel => 'Nominal sing ditampa';

  @override
  String get cashReceiverLabel => 'Sing nampa dhuwit';

  @override
  String get cashNotesOptionalLabel => 'Cathetan (opsional)';

  @override
  String get voidReasonLabel => 'Alesan mbatalake';

  @override
  String get hintBankCsvExample => 'Contone: 200012;TRSF CR BUDI A12';

  @override
  String get hintSpecialDuesName => 'Contone: Ndandani dalan gang';

  @override
  String get hoTitle => 'Serah tampa jabatan';

  @override
  String get hoInfo =>
      'Pasrahke jabatan menyang warga liyane. Penerus nampa dhisik, banjur saldo dipindhah lan dicocogke sadurunge jabatan pindhah.';

  @override
  String get hoDemoNote =>
      'Mode demo: penerus nampa lan saldo dipindhah mung ing aplikasi sing asli.';

  @override
  String hoHandOverRole(String role) {
    return 'Pasrahke $role';
  }

  @override
  String get hoEmpty => 'Durung ana serah tampa.';

  @override
  String get hoLoadFailed => 'Serah tampa durung bisa dimuat.';

  @override
  String get hoPickInfo =>
      'Pilih warga penerus. Panjenengane kudu nampa sajrone 7 dina.';

  @override
  String get hoSearchHint => 'Golek jeneng utawa omah';

  @override
  String get hoNoCandidates => 'Ora ana warga sing bisa dipilih.';

  @override
  String get hoAuditorConflict =>
      'Pengurus pangelola ora bisa dadi pemeriksa kas';

  @override
  String get hoWillEndAuditor => 'Jabatan pemeriksa kase rampung yen nampa';

  @override
  String get hoNoteLabel => 'Cathetan kanggo penerus (oleh kosong)';

  @override
  String get hoSend => 'Kirim panjaluk';

  @override
  String hoSent(String name) {
    return 'Panjaluk dikirim menyang $name. Laku 7 dina.';
  }

  @override
  String get hoOfferHeader => 'Tawaran jabatan pengurus';

  @override
  String hoOfferTitle(String from, String role) {
    return '$from kepengin masrahke jabatan $role marang panjenengan.';
  }

  @override
  String hoFromTo(String role, String from, String to) {
    return '$role: $from menyang $to';
  }

  @override
  String hoNote(String note) {
    return 'Cathetan: $note';
  }

  @override
  String hoReason(String reason) {
    return 'Alesan: $reason';
  }

  @override
  String hoExpires(String date) {
    return 'Laku nganti $date';
  }

  @override
  String get hoReportTitle => 'Laporan serah tampa';

  @override
  String hoReportBalance(String amount) {
    return 'Saldo ing aplikasi: $amount';
  }

  @override
  String hoReportPendingPayments(int count) {
    return '$count pembayaran warga durung diverifikasi';
  }

  @override
  String hoReportPendingExpenses(int count) {
    return '$count pengeluaran ngenteni persetujuan';
  }

  @override
  String hoReportCashAdvances(int count) {
    return '$count kasbon durung rampung';
  }

  @override
  String hoReportComplaints(int count) {
    return '$count keluhan sing ditugasake isih kabuka';
  }

  @override
  String hoReportArrears(int count) {
    return '$count omah nunggak';
  }

  @override
  String get hoAccept => 'Tampa';

  @override
  String get hoReject => 'Tolak';

  @override
  String get hoRejectTitle => 'Tolak tawaran jabatan?';

  @override
  String get hoReasonLabel => 'Alesan (oleh kosong)';

  @override
  String get hoAccepted =>
      'Panjenengan nampa. Sabanjure saldo dipindhah lan dicocogke.';

  @override
  String get hoAcceptedDone => 'Jabatan wis pindhah marang panjenengan.';

  @override
  String get hoRejected => 'Tawaran ditolak.';

  @override
  String get hoCancel => 'Batalke';

  @override
  String get hoCancelTitle => 'Batalke serah tampa?';

  @override
  String get hoCancelled => 'Serah tampa dibatalke.';

  @override
  String get hoAddAccount => 'Dhaptarke rekening panampa';

  @override
  String get hoBankName => 'Jeneng bank';

  @override
  String get hoAccountNumber => 'Nomer rekening';

  @override
  String get hoHolderName => 'Jeneng sing duwe rekening';

  @override
  String get hoAccountAdded => 'Rekening panampa kacathet.';

  @override
  String get hoNeedsAccount =>
      'Penerus kudu ndhaptarke rekening panampa sadurunge saldo bank dipindhah.';

  @override
  String hoLineApp(String label, String amount) {
    return '$label: saldo aplikasi $amount';
  }

  @override
  String hoLineRecorded(String amount) {
    return 'Dicathet dipindhah $amount';
  }

  @override
  String hoLineConfirmed(String amount) {
    return 'Ditampa penerus $amount';
  }

  @override
  String hoLineVariance(String amount) {
    return 'Bedane $amount';
  }

  @override
  String get hoRecordTransfer => 'Cathet pamindhahan';

  @override
  String hoRecordTitle(String label) {
    return 'Pindhahke saldo $label';
  }

  @override
  String get hoCashInfo =>
      'Kas tunai dipasrahke langsung. Foto berita acara etungan kas.';

  @override
  String get hoBankInfo =>
      'Transfer menyang rekening penerus, banjur foto bukti transfere.';

  @override
  String get hoToAccount => 'Menyang rekening penerus';

  @override
  String get hoAmountLabel => 'Jumlah dipindhah (Rp)';

  @override
  String hoAmountMax(String amount) {
    return 'Paling akeh $amount';
  }

  @override
  String get hoProofTitle => 'Foto bukti';

  @override
  String get hoRecorded => 'Pamindhahan dicathet. Ngenteni konfirmasi penerus.';

  @override
  String get hoConfirm => 'Konfirmasi ditampa';

  @override
  String hoConfirmTitle(String label) {
    return 'Pira sing panjenengan tampa ing $label?';
  }

  @override
  String get hoReceivedLabel => 'Jumlah ditampa (Rp)';

  @override
  String get hoReceivedHelp =>
      'Isi miturut mutasi rekening utawa dhuwit sing panjenengan etung.';

  @override
  String get hoConfirmed => 'Saldo dikonfirmasi.';

  @override
  String get hoExplain => 'Jelasake bedane';

  @override
  String get hoExplainTitle => 'Jelasake bedane saldo';

  @override
  String get hoExplainLabel => 'Katrangan';

  @override
  String get hoExplained => 'Katrangan kasimpen.';

  @override
  String get hoMinFive => 'Paling sethithik 5 aksara';

  @override
  String get hoSave => 'Simpen';

  @override
  String get hoComplete => 'Rampungke serah tampa';

  @override
  String hoCompleteBody(String role, String name) {
    return 'Jabatan $role lan rekeninge pindhah menyang $name. Akses pengurus lawas kanggo jabatan iki rampung.';
  }

  @override
  String get hoCompleted => 'Serah tampa rampung.';

  @override
  String get hoStatusWaitingSuccessor => 'Ngenteni penerus';

  @override
  String get hoStatusRejected => 'Ditolak';

  @override
  String get hoStatusAccepted => 'Ditampa';

  @override
  String get hoStatusWaitingBalance => 'Mindhah saldo';

  @override
  String get hoStatusWaitingConfirm => 'Konfirmasi saldo';

  @override
  String get hoStatusWaitingExplanation => 'Bedane kudu dijelasake';

  @override
  String get hoStatusReady => 'Siap dirampungke';

  @override
  String get hoStatusDone => 'Rampung';

  @override
  String get hoStatusDoneForced => 'Rampung paksa';

  @override
  String get hoStatusCancelled => 'Dibatalke';

  @override
  String get hoStatusExpired => 'Kadaluwarsa';

  @override
  String get invitePhoneLabel => 'Nomer WhatsApp calon pengurus';

  @override
  String get invitePhoneHint => '0812 3456 7890';

  @override
  String get inviteApprovalNote =>
      'Link laku 10 menit lan mung isa dienggo sepisan. Sawise wonge mbukak link, sampeyan kari mencet Setujui.';

  @override
  String get invitePhoneRequired =>
      'Nomer WhatsApp durung bener. Tuladha: 0812 3456 7890.';

  @override
  String get inviteSendWhatsApp => 'Kirim lewat WhatsApp';

  @override
  String inviteSentTo(String phone, String time) {
    return 'Link wis dikirim menyang $phone. Laku nganti jam $time.';
  }

  @override
  String get inviteExpiredResend =>
      'Link wis luwih 10 menit. Kirim maneh yen wonge durung sempat mbukak.';

  @override
  String get inviteResend => 'Kirim maneh';

  @override
  String get inviteOtherNumber => 'Undang nomer liya';

  @override
  String get joinRequestsTitle => 'Ngenteni persetujuan sampeyan';

  @override
  String get joinRequestsHint =>
      'Setujui mung yen sampeyan kenal wong iki. Sadurunge disetujui, dheweke durung duwe akses pengurus.';

  @override
  String joinRequestWants(String name, String role) {
    return '$name kepengin dadi $role';
  }

  @override
  String get joinRequestApprove => 'Setujui';

  @override
  String get joinRequestReject => 'Tolak';

  @override
  String joinRequestApproved(String name) {
    return '$name saiki dadi pengurus.';
  }

  @override
  String joinRequestRejected(String name) {
    return 'Panjaluke $name ditolak.';
  }

  @override
  String get joinWaitingTitle => 'Ngenteni persetujuan';

  @override
  String get joinWaitingBody =>
      'Pengurus sing ngundang wis dikabari. Sawise disetujui, sampeyan bisa langsung mlebu dadi pengurus.';

  @override
  String get joinWaitingCheck => 'Muat manèh & priksa status';

  @override
  String get joinWaitingStill =>
      'Durung disetujoni. Cobanen maneh sedhela engkas.';

  @override
  String get inviteCopiedPasteWa => 'Wis disalin. Tempelen ing WhatsApp.';

  @override
  String get bankChangeListTitle => 'Owah-owahan rekening';

  @override
  String bankChangeRequestedBy(String name) {
    return 'Diajukake $name';
  }

  @override
  String get bankChangeWaitingOther =>
      'Ngenteni persetujuan pengurus inti liyane.';

  @override
  String bankChangeEffectiveAt(String time) {
    return 'Laku wiwit $time.';
  }

  @override
  String get bankChangeApprove => 'Setujoni';

  @override
  String get bankChangeReject => 'Tolak';

  @override
  String get bankChangeCancel => 'Batalke';

  @override
  String get bankChangeSavedPending =>
      'Owah-owahan rekening dikirim. Rekening lawas tetep dienggo nganti pengurus inti liyane nyetujoni, banjur ana wektu tunggu 24 jam.';

  @override
  String get bankChangeSavedApproved =>
      'Rekening anyar laku 24 jam maneh. Kabeh warga wis dikabari.';

  @override
  String get bankChangeApproved =>
      'Disetujoni. Rekening anyar laku 24 jam maneh lan kabeh warga dikabari.';

  @override
  String get bankChangeRejected => 'Owah-owahan rekening ditolak.';

  @override
  String get bankChangeCancelled => 'Owah-owahan rekening dibatalke.';

  @override
  String get posWaitingApprovalTitle => 'Ngentosi persetujuan pengurus';

  @override
  String get posWaitingApprovalBody =>
      'Nyuwun pengurus mencet \"Setujui HP ini\" ing layar QR-ne.';

  @override
  String get posPairingRejected =>
      'Pengurus nolak HP iki. Nyuwun QR anyar yen iki pancen HP pos.';

  @override
  String get posPairingTimedOut =>
      'Wektu persetujuan entek. Pindai QR anyar saka HP pengurus.';

  @override
  String get posQrPrivacyHint => 'Aja nuduhake QR ing ngarepe wong liya.';

  @override
  String get posScannedTitle => 'Ana HP sing mindai QR iki';

  @override
  String posScannedBody(String label, String time) {
    return '$label, dipindai jam $time. Setujui mung yen HP kuwi ana ing ngarep panjenengan.';
  }

  @override
  String get posApproveButton => 'Setujui HP iki';

  @override
  String get posRejectButton => 'Tolak';

  @override
  String get posApprovedMessage =>
      'HP pos wis aktif. Satpam wis bisa mlebu shift saka HP kuwi.';

  @override
  String get posRejectedMessage => 'HP kuwi ditolak lan ora bisa dienggo.';

  @override
  String get posQrExpiredMessage => 'QR wis ora laku. Gawe QR anyar.';

  @override
  String get joinWaitingGuardBody =>
      'Pengurus wis diwenehi kabar. Sawise dikonfirmasi, panjenengan bisa langsung mlebu shift.';

  @override
  String get guardLinkRequestsTitle => 'HP satpam ngentosi konfirmasi';

  @override
  String get guardLinkRequestsHint =>
      'Konfirmasi mung yen panjenengan yakin iki HP satpam kuwi.';

  @override
  String guardLinkRequestWho(String name) {
    return '$name mbukak link satpam';
  }

  @override
  String get guardLinkConfirm => 'Bener, iki HP-ne';

  @override
  String get guardLinkReject => 'Dudu';

  @override
  String guardLinkConfirmed(String name) {
    return 'HP $name wis dikonfirmasi.';
  }

  @override
  String guardLinkRejected(String name) {
    return 'Link $name dibatalake. Gawe link anyar yen perlu.';
  }

  @override
  String get guardNewLinkButton => 'Link anyar';

  @override
  String guardNewLinkTitle(String name) {
    return 'Link anyar kanggo $name';
  }

  @override
  String get guardLinkScanHint =>
      'Luwih becik link iki dibukak langsung ing HP satpam, aja dikirim lewat grup. Laku 24 jam, lan pengurus kudu konfirmasi HP-ne.';

  @override
  String guardShareLinkTo(String name) {
    return 'Kirim link menyang WA $name';
  }

  @override
  String guardLinkMessage(String name, String link) {
    return 'Halo $name, iki tautan mlebu Jaga Komplek kanggo panjenengan. Pasang aplikasine banjur bukak tautan iki kanggo gawe PIN dhewe: $link (laku 24 jam).';
  }

  @override
  String get guardLinkNeedsConnection =>
      'Butuh internet kanggo gawe link anyar. Coba maneh yen ana sinyal.';

  @override
  String get financeApprovalsTitle => 'Butuh persetujuan pengurus';

  @override
  String get financeApprovalsHint =>
      'Owahan iki lagi berlaku sawise disetujoni pengurus liyane.';

  @override
  String financeApprovalFrom(String name) {
    return 'Diajokake $name';
  }

  @override
  String get financeApprovalWaitingOther =>
      'Ngenteni persetujuan pengurus liyane';

  @override
  String financeApprovalWriteoff(String amount) {
    return 'Busak uga tagihan lawas omah iki ($amount)';
  }

  @override
  String get financeApprovalApprove => 'Setujoni';

  @override
  String get financeApprovalReject => 'Tolak';

  @override
  String get financeApprovalApproved => 'Disetujoni. Owahan wis berlaku.';

  @override
  String get financeApprovalRejected => 'Panjaluk ditolak.';

  @override
  String get duplicateProofTitle => 'Bukti mirip bukti lawas';

  @override
  String get duplicateProofHint =>
      'Cocokna karo mutasi rekening. Yen pancen transfer beda, tulis alesane banjur setujoni.';

  @override
  String get duplicateProofViewOld => 'Deleng bukti lawas';

  @override
  String duplicateProofOldTitle(String house) {
    return 'Bukti lawas · Omah $house';
  }

  @override
  String get duplicateProofReasonLabel => 'Alesan tetep disetujoni';

  @override
  String get duplicateProofApprove => 'Tetep setujoni';

  @override
  String get payRevisionLimitHint =>
      'Bukti kanggo sasi iki wis ditolak 3 kaping. Nyuwun pengurus mbukak maneh supaya bisa ngirim ulang.';

  @override
  String payRevisionSenders(String names) {
    return 'Bukti sadurunge dikirim dening $names.';
  }

  @override
  String get payRevisionAskReset => 'Nyuwun dibukak';

  @override
  String get payRevisionAskSent =>
      'Panjaluk wis dikirim. Pengurus bakal mriksa dhisik.';

  @override
  String get payRevisionAskPending =>
      'Panjaluk wis tau dikirim. Entenana pengurus ya.';

  @override
  String get payRevisionAskOffline =>
      'Hubungi bendahara utawa ketua kanggo mbukak watese.';

  @override
  String regEmailLine(String email) {
    return 'Akun Google: $email';
  }

  @override
  String regAttemptCount(int count) {
    return 'Akun iki wis ndaftar $count kaping sajrone 30 dina.';
  }

  @override
  String get regOwnerConflictWarning =>
      'Omah iki wis duwe pemilik kadhaftar, lan pemilike wis dikabari. Priksanen dhisik wonge bener. Persetujuan butuh pengurus loro.';

  @override
  String get qrScanTitle => 'Scan QR pos';

  @override
  String get qrScanHint =>
      'Arahke kamera menyang stiker QR ing pos. Yen HP njaluk idin kamera, pilih Izinkan.';

  @override
  String get qrScanTypeCode => 'Ketik kode';

  @override
  String get qrScanCameraError =>
      'Kamera ora bisa dibukak. Idinke kamera ing setelan HP, utawa ketik kode ing ngisor QR.';

  @override
  String get qrManualTitle => 'Ketik kode ing ngisor QR';

  @override
  String get qrManualHint => 'Conto: 3FA9-0C1B';

  @override
  String get qrManualInvalid =>
      'Kode isine 8 huruf utawa angka, padha kaya ing stiker.';

  @override
  String get qrManualUse => 'Nganggo kode';

  @override
  String patrolQrNeeded(String name) {
    return 'Scan stiker QR ing $name dhisik, banjur jupuk foto.';
  }

  @override
  String get patrolQrScanButton => 'Scan QR pos';

  @override
  String patrolQrReady(String name) {
    return 'QR $name kewaca. Mangga jupuk foto.';
  }

  @override
  String patrolQrCodeReady(String name) {
    return 'Kode $name dicathet. Mangga jupuk foto.';
  }

  @override
  String get patrolQrUnknown =>
      'QR ora dikenali. Coba scan maneh utawa ketik kode ing ngisor QR.';

  @override
  String get patrolQrOtherComplex => 'QR iki dudu kanggo pos ing komplek iki.';

  @override
  String get patrolQrRescan => 'Scan maneh';

  @override
  String get flagQrCheckpoint => 'Wajib scan QR ing pos patroli';

  @override
  String get flagQrCheckpointHint =>
      'Satpam scan stiker QR ing saben pos sadurunge foto. Tempel stikere dhisik.';

  @override
  String get qrStickersButton => 'Deleng QR pos kanggo dicetak';

  @override
  String get qrStickersTitle => 'QR pos patroli';

  @override
  String get qrStickersIntro =>
      'Cetak utawa foto layar saben QR, banjur tempel ing pose. Kode ing ngisor QR dienggo yen kamera satpam ora bisa maca stiker.';

  @override
  String get qrStickersEmpty => 'Durung ana pos patroli. Tambahna pos dhisik.';

  @override
  String qrStickersBackupCode(String code) {
    return 'Kode cadangan: $code';
  }

  @override
  String get qrStickersLoadError =>
      'QR pos durung bisa dimuat. Cek internet banjur coba maneh.';

  @override
  String get qrStickersDemo =>
      'Iki conto. QR asli metu sawise komplek kasambung menyang server.';

  @override
  String get qrTurnOnTitle => 'Wajibke scan QR?';

  @override
  String get qrTurnOnBody =>
      'Sawise diurupke, satpam ora bisa foto patroli ing pos tanpa scan QR. Pesthekake stiker QR wis ditempel ing kabeh pos.';

  @override
  String get qrTurnOnConfirm => 'Urupke';

  @override
  String get qrTurnOnSeeStickers => 'Deleng QR dhisik';

  @override
  String guardPinConfirmTitle(String name) {
    return 'PIN $name';
  }

  @override
  String get guardPinConfirmBody =>
      'Ketik PIN satpam iki. Ing HP Pos, PIN mesthekake pengajuan lan mungkasi shift mung ditindakake satpam kasebut dhewe.';

  @override
  String get guardPinConfirmAction => 'Lanjut';

  @override
  String joinRequestsLoadFailed(String message) {
    return 'Ana wong sing ngenteni persetujuan, nanging dhaftare durung bisa dimuat. $message';
  }

  @override
  String get joinRequestsRetry => 'Muat maneh';

  @override
  String joinRequestHouseConflict(String text) {
    return 'Pènget: $text Siji omah mung olèh siji pengurus.';
  }

  @override
  String get houseHasCommitteeTitle => 'Omah iki wis duwé pengurus';

  @override
  String get houseHasCommitteeOk => 'Ngerti';

  @override
  String inviteRowWaiting(String name) {
    return '$name mbukak link. Ngenteni persetujuan pengurus.';
  }

  @override
  String inviteRowJoined(String name) {
    return 'Wis gabung: $name';
  }

  @override
  String get inviteRowRejected => 'Ditolak';

  @override
  String get inviteRowExpired => 'Ora diputusaké 24 jam, panjaluk ditutup';

  @override
  String get inviteRowCancelled => 'Dibatalaké déning wongé';

  @override
  String get joinWaitingAuto => 'Layar iki mriksa dhéwé saben 10 detik.';

  @override
  String get joinCancelRequest => 'Batalaké panjaluk';

  @override
  String get joinCancelConfirmTitle => 'Batalaké panjaluk?';

  @override
  String get joinCancelConfirmBody =>
      'Pengurus ora bisa nyetujoni panjaluk iki manèh. Yèn arep gabung manèh, sampéyan butuh link anyar.';

  @override
  String get joinCancelKeep => 'Tetep ngenteni';

  @override
  String get joinCancelConfirm => 'Batalaké';

  @override
  String get joinCancelledMessage =>
      'Panjaluk sampéyan wis dibatalaké. Njaluk link anyar marang pengurus yèn arep gabung manèh.';

  @override
  String auditModule(String module) {
    String _temp0 = intl.Intl.selectLogic(module, {
      'houses': 'Omah',
      'payments': 'Pambayaran',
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
      'payroll': 'Bayaran',
      'schedule': 'Jadwal',
      'schedules': 'Jadwal',
      'patrol': 'Patroli',
      'setup': 'Setelan',
      'config': 'Setelan',
      'vehicles': 'Kendaraan',
      'pos_devices': 'HP Pos',
      'complaints': 'Keluhan',
      'announcements': 'Woro-woro',
      'house_watch': 'Titip omah',
      'house_watches': 'Titip omah',
      'residents': 'Warga',
      'ratings': 'Biji',
      'emergency': 'Darurat',
      'links': 'Tautan',
      'other': 'Liyane',
    });
    return '$_temp0';
  }

  @override
  String auditField(String field) {
    String _temp0 = intl.Intl.selectLogic(field, {
      'block': 'Blok',
      'number': 'Nomer',
      'status': 'Status',
      'gang': 'Gang',
      'amount_idr': 'Jumlah',
      'role': 'Jabatan',
      'target_phone': 'No. HP',
      'phone': 'No. HP',
      'full_name': 'Jeneng',
      'name': 'Jeneng',
      'note': 'Cathetan',
      'reason': 'Alesan',
      'description': 'Katerangan',
      'category': 'Kategori',
      'tx_type': 'Jinis',
      'tx_date': 'Tanggal',
      'heir_process': 'Proses warisan',
      'agreement_note': 'Cathetan kesepakatan',
      'is_active': 'Aktif',
      'expires_at': 'Laku nganti',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String auditValue(String value) {
    String _temp0 = intl.Intl.selectLogic(value, {
      'occupied': 'Dienggoni',
      'rented': 'Disewa',
      'vacant': 'Kosong',
      'pending': 'Ngenteni',
      'approved': 'Disetujoni',
      'rejected': 'Ditolak',
      'verified': 'Wis dicek',
      'paid': 'Lunas',
      'cancelled': 'Dibatalake',
      'income': 'Mlebu',
      'expense': 'Metu',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String auditRawAction(String op) {
    String _temp0 = intl.Intl.selectLogic(op, {
      'INSERT': 'Nambah data',
      'UPDATE': 'Ngowahi data',
      'DELETE': 'Mbusak data',
      'other': 'Ngowahi data',
    });
    return '$_temp0';
  }

  @override
  String auditHouseEdited(String address) {
    return 'Ngowahi data omah $address';
  }

  @override
  String auditHouseMoved(String from, String to) {
    return 'Ngowahi data omah $from → $to';
  }

  @override
  String get auditYes => 'Iya';

  @override
  String get auditNo => 'Ora';

  @override
  String get auditEmpty => 'Durung ana cathetan owah-owahan.';

  @override
  String get sharedHousesTitle => 'Siji omah dienggo pengurus loro';

  @override
  String get sharedHousesHint =>
      'Siji omah mung oleh siji pengurus. Omah ing ngisor iki kacathet sadurunge aturan kuwi ana. Pilih sapa sing tetep, banjur ganti omah utawa rampungake jabatan pengurus liyane. Ora ana data sing dibusak otomatis.';

  @override
  String sharedHousesRow(String house, String names) {
    return 'Omah $house: $names';
  }

  @override
  String get sharedHousesOpenCommittee => 'Bukak daftar pengurus';

  @override
  String joinInvitedPhoneNote(String phone) {
    return 'Nomer WhatsApp saka undangan: $phone';
  }

  @override
  String get inviteSheetTitle => 'Ajak pengurus';

  @override
  String get inviteSheetSubtitle =>
      'Pilih jabatan, banjur gawé link kanggo dibagèkaké. Sawisé wongé mbukak link, sampéyan mung kari menet Setujui.';

  @override
  String get inviteHistoryTitle => 'Riwayat undangan';

  @override
  String inviteRowWaitingOpen(String time) {
    return 'Ngenteni dibukak · laku nganti $time';
  }

  @override
  String get inviteRowRevoked => 'Dibatalaké pengurus';

  @override
  String get inviteRowLinkExpired => 'Kedaluwarsa (liwati wates 10 menit)';

  @override
  String get inviteRevokeAction => 'Batalaké';

  @override
  String inviteTimestampWib(String date, String time) {
    return 'Digawé $date · $time';
  }

  @override
  String inviteRowBadge(String status) {
    String _temp0 = intl.Intl.selectLogic(status, {
      'active': 'Aktif',
      'pending': 'Perlu setuju',
      'joined': 'Gabung',
      'rejected': 'Ditolak',
      'cancelled': 'Dibatalaké',
      'revoked': 'Dicabut',
      'expired': 'Kedaluwarsa',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String inviteWarnPositionHeld(String role, String holders) {
    return '$role wis dicekel $holders. Gawé link anyar mung yèn pancèn butuh wong keloro.';
  }

  @override
  String inviteWarnActiveLink(String role, String code) {
    return 'Isih ana link $role sing durung dibukak ($code). Kirim ulang link kuwi, utawa batalaké dhisik sadurungé gawé sing anyar.';
  }

  @override
  String inviteCreateLinkBtn(String role) {
    return 'Gawé link $role';
  }

  @override
  String inviteLinkActiveUntil(String time) {
    return 'Link aktif nganti $time lan mung bisa dienggo wong siji.';
  }

  @override
  String get inviteExpiredMakeNew =>
      'Link wis liwat 10 menit. Gawé link anyar supaya isih bisa dibukak.';

  @override
  String get inviteCopyLinkBtn => 'Salin link';

  @override
  String get inviteShareLinkBtn => 'Bagèkaké';

  @override
  String get inviteLinkCopied => 'Link undangan disalin.';

  @override
  String get inviteMakeAnotherBtn => 'Pilih jabatan liya';

  @override
  String get inviteRenewLinkBtn => 'Gawé link anyar';

  @override
  String joinApprovedSuccess(String role) {
    return 'Sugeng! Sampéyan resmi gabung minangka $role.';
  }

  @override
  String get setupCommitteeGuide =>
      'Cara gampang:\n1. Pilih jabatan (umpama Bendahara).\n2. Tutul tombol Gawé link.\n3. Salin utawa bagèkaké link menyang wongé.';

  @override
  String get setupCommitteeHint =>
      'Tutul \"Gawé link\" ing dhuwur kanggo nerusaké menyang langkah sabanjuré.';

  @override
  String get joinApprovedReadyTitle => 'Panyuwunan sampéyan wis disetujoni';

  @override
  String get joinApprovedEnterBtn => 'Muat manèh & mlebu';

  @override
  String appVersionLabel(String version) {
    return 'Vèrsi $version';
  }

  @override
  String get cpRecordBtn => 'Cathet pembayaran';

  @override
  String get cpQuickEntryBtn => 'Cathet Transfer / Tunai Warga';

  @override
  String get cpSheetTitle => 'Cathet Pembayaran Warga';

  @override
  String cpSheetTitleHouse(String house) {
    return 'Cathet Pembayaran · Griya $house';
  }

  @override
  String get cpMethodLabel => 'Cara pembayaran';

  @override
  String get cpMethodTransferWa => 'Transfer Bank (liwat WA)';

  @override
  String get cpMethodCash => 'Tunai';

  @override
  String get cpChannelTransferWa => 'Transfer liwat WA';

  @override
  String get cpChannelTransferBank => 'Transfer Bank';

  @override
  String get cpNoBankAccountWarning =>
      'Dereng wonten rekening bank aktif. Tambahaken rekening ing menu Keuangan rumiyin utawi pilih cara Tunai.';

  @override
  String get cpCashRegisterMissing => 'Akun Kas Tunai boten kapanggih.';

  @override
  String cpCashDestinationInfo(String account, String balance) {
    return 'Mlebet dhateng $account (saldo $balance)';
  }

  @override
  String cpCreditBanner(String house, String amount) {
    return 'Griya $house gadhah saldo krèdit aktif $amount.';
  }

  @override
  String cpMonthsHeader(String count) {
    return 'Wulan tagihan ($count dipilih)';
  }

  @override
  String cpSelectAllMonths(String count) {
    return 'Pilih sedaya ($count)';
  }

  @override
  String get cpSelectOneMonth => 'Pilih 1 wulan';

  @override
  String cpNoUnpaidBillsHouse(String house) {
    return 'Sedaya tagihan ingkang terbit kanggé Griya $house sampun lunas utawi bébas iuran.';
  }

  @override
  String cpSelectedMonthsTotal(String count) {
    return 'Total $count wulan dipilih';
  }

  @override
  String get cpArrearsBadge => 'Tunggakan';

  @override
  String get cpAutoMaterializeHint =>
      'Tagihan wulan punika badhé terbit otomatis';

  @override
  String get cpTransferAmountLabel => 'Nominal transfer dipuntampi';

  @override
  String cpMutationDateBtn(String date) {
    return 'Tanggal mutasi / transfer: $date (WIB)';
  }

  @override
  String cpCashDateBtn(String date) {
    return 'Tanggal nampi: $date (WIB)';
  }

  @override
  String get cpBookClosedHint =>
      'Buku kas wulan punika sampun katutup. Pilih tanggal ing wulan ingkang taksih kabuka lan serat tanggal aslinipun ing cathetan.';

  @override
  String get cpProofPhotoTitle => 'Foto bukti transfer (saking WhatsApp)';

  @override
  String cpProofPhotoSubtitle(String house) {
    return 'Dipunsaranaken. Otomatis dikomprès < 1 MB lan kasimpen dhateng arsip Griya $house.';
  }

  @override
  String get cpBankRefLabel => 'Nomer référènsi mutasi bank';

  @override
  String get cpBankRefHint => 'Tuladha: TRF-BCA-2026121401';

  @override
  String get cpBankRefOptionalHelper =>
      'Opsional menawi foto bukti transfer sampun dipunlampiraken.';

  @override
  String get cpBankRefRequiredHelper =>
      'Wajib diisi (min. 3 karakter) menawi boten nglampiraken foto bukti.';

  @override
  String get cpKp1Hint =>
      'Lampiraken foto bukti transfer utawi isi nomer référènsi mutasi bank (minimal salah satunggal).';

  @override
  String get cpSenderNameLabel => 'Asma pengirim ing rekening / WA (opsional)';

  @override
  String get cpSenderNameHint => 'Tuladha: Siti (garwanipun Pak Budi)';

  @override
  String get cpNotesTransferHint => 'Tuladha: Transfer liwat WA a.n. garwa';

  @override
  String get cpNotesCashHint => 'Tuladha: Titip ing pos satpam';

  @override
  String cpSubmitWithHouse(String amount, String house) {
    return 'Cathet $amount saking Griya $house';
  }

  @override
  String get cpSubmitGeneric => 'Simpen Pembayaran';

  @override
  String get cpSaveAndNextBtn => 'Simpen & Cathet Salajengipun';

  @override
  String get cpDoneBtn => 'Rampung';

  @override
  String get cpOfflineBanner =>
      'Betah sambungan internèt kanggé nyathet pembayaran warga lan ngunggah bukti transfer.';

  @override
  String get cpOfflineShortHint =>
      'Betah sambungan internèt kanggé nyathet utawi mbatalaken pembayaran.';

  @override
  String cpBatchRecordedBanner(String house, String amount, String count) {
    return 'Kacathet: Griya $house ($amount) · Total sèsi punika: $count griya.';
  }

  @override
  String get cpCreditPendingSuffix =>
      ' (langkung bayar ngentosi persetujuan pengurus kaping kalih)';

  @override
  String get cpSelfHouseBanner =>
      'Punika griya panjenengan piyambak (SELF_HOUSE). Nyathet lan mbatalaken pembayaran kedah dipuntindakaken pengurus inti sanèsipun.';

  @override
  String get cpSelfHouseSingleOfficerHint =>
      'Komplèk nembé gadhah 1 pengurus inti aktif. Undang pengurus inti kaping kalih supados pembayaran griya panjenengan saged kacathet utawi dipunverifikasi.';

  @override
  String get cpInviteSecondOfficerBtn => 'Undang pengurus inti kaping kalih';

  @override
  String get cpRecent24hTitle => 'Cathetan pengurus 24 jam pungkasan';

  @override
  String get cpOlderOver24hTitle => 'Cathetan pengurus sadèrèngipun (>24 jam)';

  @override
  String get cpReverseAction => 'Batalaken cathetan';

  @override
  String get cpRequestReverseOver24hAction =>
      'Ajokaken Pembatalan (Perlu Persetujuan Pengurus Liyane)';

  @override
  String cpReverseDialogTitle(String house) {
    return 'Batalaken cathetan $house?';
  }

  @override
  String cpRequestReverseDialogTitle(String house) {
    return 'Ajokaken pembatalan $house?';
  }

  @override
  String get cpOver24hApprovalBadge => 'Liwat 24 jam · Perlu pengurus liyane';

  @override
  String get cpApprovalBadgeReverseOver24h => 'Pembatalan pembayaran >24 jam';

  @override
  String get cpApprovalBadgeOverpayment => 'Langkung bayar';

  @override
  String cpRecordedByWaBadge(String name) {
    return 'Kacathet déning $name · Transfer liwat WhatsApp';
  }

  @override
  String cpRecordedByCashBadge(String name) {
    return 'Kacathet tunai déning $name';
  }

  @override
  String get cpViewTransferProofBtn => 'Tingali bukti transfer';

  @override
  String cpBankRefPrefix(String ref) {
    return 'Réf. mutasi: $ref';
  }

  @override
  String cpSenderPrefix(String sender) {
    return 'Pengirim: $sender';
  }

  @override
  String cpNotePrefix(String note) {
    return 'Cathetan: $note';
  }

  @override
  String cpReversalReasonPrefix(String reason) {
    return 'Alesan pembatalan: $reason';
  }

  @override
  String get cpPartialPaidBadge => 'Bayar sapérangan';

  @override
  String get cpAlreadyPaidLabel => 'Sampun dibayar';

  @override
  String get cpRemainingDueLabel => 'Sisa tagihan';

  @override
  String cpPartialPaidSubtitle(String paid) {
    return 'Sampun dibayar $paid · Sisa tagihan dereng lunas';
  }

  @override
  String cpPartialHouseNote(String remaining) {
    return 'Bayar sapérangan · Sisa $remaining';
  }

  @override
  String get cpViewPaymentDetailBtn => 'Tingali rincian pembayaran';

  @override
  String cpRecordedByLabel(String name) {
    return 'Kacathet déning: $name';
  }

  @override
  String cpVerifiedByLabel(String name) {
    return 'Dipunverifikasi déning: $name';
  }

  @override
  String get logoutConfirmTitle => 'Panjenengan yakin badhe medal?';

  @override
  String get logoutConfirmBody =>
      'Sedaya sesi ing HP menika badhe dipunbusak: data offline, foto, kunci sidik driji, lan draf. Panjenengan kedah mlebet malih.';

  @override
  String get logoutConfirmAction => 'Nggih, medal';

  @override
  String get caResignSignOutNote =>
      'Sasampunipun mundur, Panjenengan otomatis medal saking aplikasi lan sedaya sesi ing HP menika dipunbusak.';

  @override
  String get caResignAskTitle => 'Yakin badhe kendel dados pangurus?';

  @override
  String get caResignCancel => 'Batal';

  @override
  String get fieldSearchHouseOrResidentHint =>
      'Goleki blok, nomer omah, utawa jeneng warga';

  @override
  String get lmTitle => 'Migrasi & Utang Lawas';

  @override
  String get lmCutoffTitle => 'Wulan wiwit aplikasi';

  @override
  String get lmCutoffSubtitle =>
      'Wulan sadurunge iki dicathet minangka utang lawas (pra-aplikasi).';

  @override
  String get lmCutoffExplain =>
      'Pilih wulan kapisan iuran ditagih liwat aplikasi. Tagihan otomatis sing durung dibayar sadurunge wulan iki dibusak supaya ora ketagih kaping pindho.';

  @override
  String get lmStartMonthLabel => 'Wulan wiwit';

  @override
  String lmStartMonthValue(String month) {
    return 'Wiwit ditagih aplikasi: $month';
  }

  @override
  String get lmStartMonthDefault =>
      'Durung dipilih: nganggo wulan komplek digawe.';

  @override
  String lmReviewDeadline(String date) {
    return 'Wates sanggah warga: $date';
  }

  @override
  String get lmReviewNoDeadline =>
      'Warga bisa nyanggah nganti data awal dikunci.';

  @override
  String lmSummary(int houses, int months, String amount) {
    return '$houses omah · $months wulan · $amount';
  }

  @override
  String get lmNoArrearsYet => 'Durung ana utang lawas sing dicathet.';

  @override
  String get lmNoneConfirmed => 'Dikonfirmasi: ora ana utang lawas.';

  @override
  String get lmEditCutoff => 'Atur wulan wiwit';

  @override
  String get lmNoneButton => 'Ora ana utang lawas';

  @override
  String get lmDefaultRateLabel => 'Iuran saben wulan biyen (opsional)';

  @override
  String get lmPickDeadline => 'Pilih wates sanggah warga (opsional)';

  @override
  String get lmClearDeadline => 'Busak wates sanggah';

  @override
  String lmCutoffSaved(String month) {
    return 'Wulan wiwit aplikasi: $month.';
  }

  @override
  String get lmGridTitle => 'Isi cepet utang';

  @override
  String get lmGridSubtitle =>
      'Tutul kothak wulan sing durung dibayar. Pencet suwe kanggo nominal sing beda.';

  @override
  String get lmRateLabel => 'Nominal saben wulan';

  @override
  String get lmSearchHouse => 'Goleki omah';

  @override
  String get lmPasteWa => 'Tempel daftar saka WhatsApp';

  @override
  String get lmShow12Months => 'Tampilake 12 wulan';

  @override
  String get lmShow24Months => 'Tampilake 24 wulan';

  @override
  String get lmNoHouses => 'Durung ana omah. Impor omah saka Excel dhisik.';

  @override
  String get lmHouse => 'Omah';

  @override
  String lmDraftSummary(int houses, int months, String amount) {
    return 'Durung disimpen: $houses omah, $months wulan, $amount';
  }

  @override
  String get lmDiscard => 'Buang owahan';

  @override
  String get lmSaveGrid => 'Simpen utang';

  @override
  String get lmRateRequired => 'Isi nominal saben wulan dhisik.';

  @override
  String lmSaved(int count, int deleted) {
    return '$count wulan kesimpen, $deleted dibusak.';
  }

  @override
  String lmSavedWithConflicts(int count, int conflicts) {
    return '$count wulan kesimpen. $conflicts baris dilewati amarga tabrakan karo tagihan sing ana.';
  }

  @override
  String lmCellAmountTitle(String month) {
    return 'Nominal $month';
  }

  @override
  String lmPasteHint(String month) {
    return 'Siji omah saben baris, umpamane \"B2 ❌ Agu Sep Okt\". Wulan tanpa taun dianggep sadurunge $month. Omah sing ora dikenal ora digawe.';
  }

  @override
  String get lmPasteLabel => 'Rekap saka grup WhatsApp';

  @override
  String get lmPasteCheck => 'Priksa';

  @override
  String get lmPasteNothing => 'Ora ana baris omah sing kewaca.';

  @override
  String lmPasteApply(int count) {
    return 'Lebokake menyang grid ($count)';
  }

  @override
  String lmPasteApplied(int count) {
    return '$count omah dilebokake menyang grid. Priksa banjur simpen.';
  }

  @override
  String get lmPasteNoMonths => 'tanpa wulan utang';

  @override
  String lmLineMatched(String house) {
    return 'Cocog: $house';
  }

  @override
  String get lmLineAmbiguous => 'Ora cetha, pilih omahe';

  @override
  String get lmLineUnmatched => 'Omah ora dikenal';

  @override
  String get lmLineNoMonths => 'Ora ana wulan utang';

  @override
  String lmLineRejected(String months) {
    return 'Dudu utang lawas (wis mlebu aplikasi): $months';
  }

  @override
  String lmLineUnknown(String words) {
    return 'Tembung ora dikenal: $words';
  }

  @override
  String get lmChooseHouse => 'Pilih omah';

  @override
  String get lmSkip => 'Lewati baris iki';

  @override
  String get lmLockSection => 'Kunci data awal';

  @override
  String get lmLockHint =>
      'Sawise dikunci, koreksi utang lawas butuh persetujuan pengurus kapindho.';

  @override
  String get lmLockedHint =>
      'Data awal wis dikunci. Koreksi liwat rincian omah.';

  @override
  String get lmLockedPill => 'Dikunci';

  @override
  String get lmLockAction => 'Kunci data awal';

  @override
  String get lmLockTitle => 'Kunci data awal saiki?';

  @override
  String get lmLockBody =>
      'Wulan wiwit ora bisa diowahi maneh, wektu sanggah warga ditutup, lan koreksi sabanjure butuh pengurus kapindho.';

  @override
  String get lmLocked => 'Data awal dikunci.';

  @override
  String lmLockBlocked(int count) {
    return 'Isih ana $count sanggahan warga sing durung dijawab.';
  }

  @override
  String get lmSaveFirst => 'Simpen utawa buang owahan grid dhisik.';

  @override
  String get lmDisputeTitle => 'Sanggahan data awal';

  @override
  String get lmDisputeSubtitle =>
      'Disetujoni ateges wulan kuwi dianggep lunas sadurunge aplikasi, tanpa nambah kas.';

  @override
  String get lmDisputeEmpty => 'Ora ana sanggahan sing ngenteni.';

  @override
  String lmDisputeLine(String house, String month, String amount) {
    return 'Omah $house · $month · $amount';
  }

  @override
  String get lmDisputeOwnHouse =>
      'Omah panjenengan dhewe: njaluk pengurus liya sing mutusake.';

  @override
  String get lmApproveExempt => 'Setujoni (bebasake)';

  @override
  String get lmReject => 'Tolak';

  @override
  String get lmRejectTitle => 'Tolak sanggahan';

  @override
  String get lmRejectReason => 'Alesan nolak';

  @override
  String get lmDisputeApproved =>
      'Sanggahan disetujoni. Wulan kuwi kacathet lunas pra-aplikasi.';

  @override
  String get lmDisputeRejected => 'Sanggahan ditolak. Warga nampa alesane.';

  @override
  String get lmHistoryTitle => 'Riwayat & utang lawas';

  @override
  String get lmHistoryEmpty =>
      'Ora ana data sadurunge aplikasi kanggo omah iki.';

  @override
  String get lmOpenMigration => 'Atur utang lawas';

  @override
  String get lmExempt => 'Bebasake';

  @override
  String get lmAdjust => 'Owahi nominal';

  @override
  String get lmDelete => 'Busak';

  @override
  String lmExemptTitle(String month) {
    return 'Bebasake $month?';
  }

  @override
  String lmAdjustTitle(String month) {
    return 'Owahi nominal $month';
  }

  @override
  String lmDeleteTitle(String month) {
    return 'Busak cathetan $month?';
  }

  @override
  String get lmReasonLabel => 'Alesan (wajib)';

  @override
  String get lmNeedsSecondOfficer =>
      'Data awal wis dikunci: owahan iki ngenteni persetujuan pengurus kapindho.';

  @override
  String get lmAdjustPending =>
      'Usulan kekirim. Ngenteni persetujuan pengurus kapindho.';

  @override
  String get lmAdjustDone => 'Cathetan utang lawas dianyari.';

  @override
  String get lmBadgePreApp => 'Pra-aplikasi';

  @override
  String get lmBadgePrepaid => 'Lunas pra-aplikasi';

  @override
  String get lmBadgeLumpsum => 'Utang gelondongan';

  @override
  String get lmBadgeExempt => 'Dibebasake';

  @override
  String lmExcelPreview(int houses, int months, int lumpsum, int prepaid) {
    return 'Data lawas ing file: $houses omah, $months wulan utang, $lumpsum gelondongan, $prepaid wulan lunas dhisik. Melu disimpen nalika impor.';
  }

  @override
  String lmExcelMoreIssues(int count) {
    return '…lan $count cathetan liyane.';
  }

  @override
  String lmPriorArrearsBadge(int count) {
    return 'Utang $count wulan kepungkur';
  }

  @override
  String get lmRecapButton => 'Salin Rekap WA';

  @override
  String lmRecapTitle(String complex, String month) {
    return 'Rekap iuran $complex per $month';
  }

  @override
  String get lmRecapAllPaid => 'Kabeh omah wis lunas. Matur nuwun 🙏';

  @override
  String get lmRecapCopied => 'Rekap disalin. Tempel ing grup WhatsApp warga.';

  @override
  String lmPriorArrearsVerify(int count) {
    return 'Isih ana utang $count wulan sadurunge';
  }

  @override
  String get lmApprovalBadgeLegacy => 'Koreksi tunggakan lawas';

  @override
  String lmAllYearsTotal(String amount, int count) {
    return 'Total kabeh tunggakan: $amount ($count sasi)';
  }

  @override
  String lmPayArrears(int count) {
    return 'Bayar tunggakan ($count sasi)';
  }

  @override
  String get lmDisputeBtn => 'Wis mbayar? Sanggah';

  @override
  String lmDisputeDialogTitle(String month) {
    return 'Sanggah tagihan $month';
  }

  @override
  String get lmDisputeDialogBody =>
      'Critakna kapan lan menyang sapa panjenengan mbayar. Pengurus bakal nyocokake karo cathetan lawas.';

  @override
  String get lmDisputeReasonLabel => 'Katrangan (wajib)';

  @override
  String get lmDisputeSend => 'Kirim sanggahan';

  @override
  String get lmDisputeSent => 'Sanggahan kekirim. Pengurus bakal mriksa.';

  @override
  String get lmDisputePending => 'Sanggahan panjenengan lagi dipriksa pengurus';

  @override
  String lmDisputeRejectedNote(String note) {
    return 'Sanggahan sadurunge ditolak: $note';
  }

  @override
  String homeArrearsTotalNote(int count) {
    return 'Total tunggakan $count sasi';
  }

  @override
  String lmHomePaidButPrior(String month, int count) {
    return '$month lunas · Isih ana $count sasi tunggakan sadurunge';
  }

  @override
  String get lmReviewBanner =>
      'Pengurus nyathet tunggakan lawas kanggo omah panjenengan. Priksa, banjur sanggah yen wis dibayar.';

  @override
  String lmReviewBannerDeadline(String date) {
    return 'Wates sanggah: $date';
  }

  @override
  String get lmReviewBannerAction => 'Priksa cathetan';

  @override
  String lmQuickPayLegacy(int count) {
    return 'Lunasi tunggakan lawas ($count sasi)';
  }

  @override
  String lmQuickPayUntilNow(int count) {
    return 'Kabeh nganti sasi iki ($count sasi)';
  }

  @override
  String lmSkipWarning(String months) {
    return 'Isih ana tunggakan luwih lawas ($months). Luwih becik dilunasi dhisik.';
  }

  @override
  String lmSplitInfo(int count) {
    return 'Paling akeh 24 sasi saben transfer. Sisa $count sasi bisa dibayar ing transfer sabanjure.';
  }

  @override
  String get lmMatrixTab => 'Matriks Taunan';

  @override
  String get lmMatrixAllBlocks => 'Kabeh blok';

  @override
  String get lmMatrixSearch => 'Golek nomer omah';

  @override
  String get lmMatrixEmpty => 'Durung ana data kanggo taun iki.';

  @override
  String get lmMatrixLoadFailed => 'Gagal mbukak matriks. Coba maneh.';

  @override
  String get lmLegendPaid => 'Lunas';

  @override
  String get lmLegendUnpaid => 'Durung mbayar';

  @override
  String get lmLegendPartial => 'Kurang mbayar';

  @override
  String get lmLegendPending => 'Ngenteni';

  @override
  String get lmLegendExempt => 'Bebas';

  @override
  String get lmLegendNone => 'Durung ditagih';

  @override
  String get lmMatrixHint => 'Status iuran saben omah, tanpa nominal.';

  @override
  String get lmPasteExample => 'B2 ❌ Agu Sep Okt Des\nC1 ❌ Des';

  @override
  String get lmMatrixThisMonth => 'Sasi iki';

  @override
  String get reqReject => 'Tolak';

  @override
  String get reqApprove => 'Setujoni';

  @override
  String reqApprovePoints(int points) {
    return 'Setujoni +$points';
  }

  @override
  String reqViewPhotos(int count) {
    return 'Deleng foto ($count)';
  }

  @override
  String get reqViewProof => 'Deleng bukti';

  @override
  String get reqKeepDeduction => 'Tetep dipotong';

  @override
  String get reqAcceptDispute => 'Tampa sanggahan';

  @override
  String get reqRecheckProof => 'Priksa maneh buktine';

  @override
  String get reqAssignStandIn => 'Tunjuk ganti';

  @override
  String get reqApproveCashAdvance => 'Setujoni kasbon';

  @override
  String reqCommitteeAnswer(String note) {
    return 'Wangsulan pengurus: $note';
  }

  @override
  String get paymentDisputeBtn => 'Sanggah penolakan';

  @override
  String get paperLogbookBtn => 'Cathet saka buku kertas';

  @override
  String get showOlderRoundsBtn => 'Tampilake ronde sadurunge';

  @override
  String get coordinatorRatingLabel => 'Biji koordinator';

  @override
  String get closeBookMonthLabel => 'Sasi sing ditutup';

  @override
  String get markPaidBtn => 'Cathet bayar';

  @override
  String get securityComplaintCommitteeOnly =>
      'Keluhan keamanan ditutup dening pengurus. Aturna asile marang pengurus.';

  @override
  String get moneyDuplicateTitle => 'Cathetan sing padha wis ana';

  @override
  String moneyDuplicateBody(
    String amount,
    String date,
    String description,
    String name,
  ) {
    return '$amount tanggal $date wis dicathet dening $name: $description.\n\nCathet maneh mung yen iki pancen dhuwit sing beda.';
  }

  @override
  String get moneyDuplicateConfirm => 'Tetep cathet';

  @override
  String get apTitle => 'Titik absen satpam';

  @override
  String get apIntro =>
      'Satpam mung bisa mlebu shift yen ana ing titik iki. Oleh dikosongake; yen wis ana siji titik, aturane langsung wajib.';

  @override
  String get apDemoOnly => 'Ing mode demo, titik absen durung bisa diatur.';

  @override
  String get apOffline =>
      'Durung nyambung menyang server. Bukak maneh yen ana internet.';

  @override
  String get apDefaultName => 'Pos Satpam';

  @override
  String get apNameRequired =>
      'Isi jeneng titik dhisik, upamane Pos Satpam Ngarep.';

  @override
  String get apNameTaken => 'Jeneng titik iki wis ana. Nganggo jeneng liyane.';

  @override
  String get apReadingLocation => 'Maca lokasi...';

  @override
  String get apSaving => 'Nyimpen...';

  @override
  String apSaved(String name) {
    return 'Titik $name kasimpen. Lumaku kanggo absen sabanjure.';
  }

  @override
  String get apStateOff => 'Durung diatur';

  @override
  String get apStateOn => 'Aktif lan wajib';

  @override
  String get apStateOffHint =>
      'Satpam bisa mlebu shift tanpa priksa titik lokasi.';

  @override
  String get apStateOnHint =>
      'Satpam cukup ana ing salah siji titik iki nalika mencet Mulai shift.';

  @override
  String apWithin(int meters) {
    return 'Absen ing jarak $meters m';
  }

  @override
  String apSavedBy(String name, String time) {
    return 'Disimpen $name, $time';
  }

  @override
  String apYouInside(String distance) {
    return 'Sampeyan $distance saka titik iki, ing njero jarak absen';
  }

  @override
  String apYouOutside(String distance) {
    return 'Sampeyan $distance saka titik iki, ing njaba jarak absen';
  }

  @override
  String get apTestHere => 'Coba priksa jarak saka panggonanku';

  @override
  String get apEdit => 'Owahi';

  @override
  String get apDelete => 'Busek';

  @override
  String apDeleteTitle(String name) {
    return 'Busek titik $name?';
  }

  @override
  String apDeleteBody(String name) {
    return 'Satpam ora bisa absen maneh ing $name. Titik liyane tetep wajib.';
  }

  @override
  String apDeleted(String name) {
    return 'Titik $name dibusek.';
  }

  @override
  String get apTurnOffTitle => 'Pateni aturan titik absen?';

  @override
  String apTurnOffBody(String name) {
    return '$name titik pungkasan. Sawise dibusek, satpam bisa mlebu shift tanpa priksa lokasi. Pengurus liyane dikabari.';
  }

  @override
  String get apTurnOff => 'Pateni';

  @override
  String get apTurnedOff => 'Aturan titik absen dipateni.';

  @override
  String get apUseCheckpointTitle => 'Nganggo lokasi titik patroli?';

  @override
  String apUseCheckpointBody(String checkpoint, String name) {
    return 'Lokasi titik patroli $checkpoint dienggo kanggo titik absen $name.';
  }

  @override
  String get apUse => 'Nganggo';

  @override
  String get apMaxPoints =>
      'Wis 5 titik, paling akeh. Busek salah siji kanggo nambah.';

  @override
  String apEditHeading(String name) {
    return 'Owahi $name';
  }

  @override
  String get apAddFirstHeading => 'Atur titik absen';

  @override
  String get apAddMoreHeading => 'Tambah titik liyane';

  @override
  String get apNameLabel => 'Jeneng titik';

  @override
  String get apNameHint => 'Upamane Pos Satpam Ngarep';

  @override
  String get apRadiusLabel => 'Sepira cedhake satpam kudu ana?';

  @override
  String apRadiusChip(int meters) {
    return '$meters m';
  }

  @override
  String apRadiusRecommended(int meters) {
    return '$meters m (disaranake)';
  }

  @override
  String get apRadiusHint =>
      'GPS HP bisa meleset 5 nganti 30 m. Nganggo 100 m yen pos atap beton utawa ing antarane bangunan dhuwur.';

  @override
  String get apSaveHere => 'Simpen lokasiku dadi titik absen';

  @override
  String get apSaveHereHint =>
      'Ngadeg ing pos satpam banjur pencet tombol iki. Sawise kasimpen, satpam wajib absen ing titik iki.';

  @override
  String get apSaveEdit => 'Simpen owah-owahan';

  @override
  String get apMoveHere => 'Pindhah titik menyang lokasiku';

  @override
  String get apCancelEdit => 'Batal ngowahi';

  @override
  String get apFromCheckpoint =>
      'Ora ing pos? Nganggo lokasi titik patroli sing wis kasimpen:';

  @override
  String get apHistory => 'Riwayat lokasi absen';

  @override
  String get apHistoryHint => '30 coban pungkasan, kalebu sing ditolak.';

  @override
  String get apHistoryEmpty => 'Durung ana absen sing dipriksa lokasine.';

  @override
  String get apLogOk => 'Ing titik absen';

  @override
  String get apLogPermit => 'Kanthi idin pengurus';

  @override
  String get apLogFake => 'Ditolak: lokasi palsu';

  @override
  String get apLogOutside => 'Ditolak: ing njaba titik';

  @override
  String get apLogInaccurate => 'Ditolak: GPS kurang pas';

  @override
  String get apLogOldApp => 'Ditolak: aplikasi versi lawas';

  @override
  String get apLogNoLocation => 'Lokasi ora kewaca';

  @override
  String apLogDistance(String distance, String point) {
    return '$distance saka $point';
  }

  @override
  String apLogPermitBy(String name, String reason) {
    return 'Diidini $name. Alesan: $reason';
  }

  @override
  String get apPermitCardTitle => 'Satpam njaluk idin absen ing njaba titik';

  @override
  String get apPermitCardHint =>
      'Telpon dhisik supaya yakin satpam pancen ing pos. Idin lumaku 30 menit lan mung sepisan.';

  @override
  String apPermitReason(String reason) {
    return 'Alesan: $reason';
  }

  @override
  String get apPermitAllow => 'Idini sepisan';

  @override
  String get apPermitOwn =>
      'Iki panjaluk sampeyan dhewe. Pengurus liyane sing mutusake.';

  @override
  String apPermitApproved(String name) {
    return '$name diidini absen sepisan.';
  }

  @override
  String apPermitRejected(String name) {
    return 'Panjaluk $name ditolak.';
  }

  @override
  String get apGuardTitle => 'Absen kudu ing titik iki';

  @override
  String apGuardPoint(String name, int meters) {
    return '$name, ing jarak $meters m';
  }

  @override
  String apGuardInside(String distance, String name) {
    return '$distance saka $name, siap absen';
  }

  @override
  String get apGuardApproximate =>
      'Idin lokasi HP iki isih \"Perkiraan\". Bukak setelan aplikasi, pilih Idin banjur Lokasi, lan uripake \"Gunakan lokasi akurat\".';

  @override
  String get apGuardPermitOk => 'Pengurus ngidini. Pencet Mulai shift';

  @override
  String apGuardPermitOkUntil(String time) {
    return 'Diidini nganti $time. Pencet Mulai shift';
  }

  @override
  String get apGuardPermitWaiting =>
      'Ngenteni idin pengurus. Layar iki muat ulang dhewe.';

  @override
  String get apGuardPermitRefresh => 'Priksa idin';

  @override
  String get apGuardPermitRejected => 'Idin sadurunge ditolak pengurus.';

  @override
  String get apGuardPermitExpired => 'Idin sadurunge wis kliwat wektu.';

  @override
  String get apGuardCheck => 'Priksa jarakku';

  @override
  String get apGuardCheckAgain => 'Priksa lokasi maneh';

  @override
  String get apGuardOpenSettings => 'Bukak setelan HP';

  @override
  String get apGuardAskPermit => 'Njaluk idin pengurus';

  @override
  String get apGuardAskTitle => 'Njaluk idin absen';

  @override
  String get apGuardAskBody =>
      'Pengurus ndeleng alesan lan jarak sampeyan saka titik absen. Idin mung kanggo shift iki.';

  @override
  String get apGuardAskReason => 'Alesan, upamane GPS HP rusak';

  @override
  String get apGuardAskSend => 'Kirim menyang pengurus';

  @override
  String get apStartShift => 'Mulai shift';

  @override
  String get apStartingShift => 'Mriksa lokasi lan absen...';

  @override
  String get apGuardPermitAfterTry =>
      'Yen GPS tetep gagal ing pos, pencet Mulai shift dhisik. Sawise iku tombol Njaluk idin pengurus katon ing kene.';

  @override
  String get selfiePickNameFirst =>
      'Pilih jeneng Sampeyan dhisik, lagi njupuk selfie.';

  @override
  String get selfieNoFace =>
      'Rai ora katon ing foto. Jupuk maneh: madhep kamera, golek panggonan padhang, copot masker.';

  @override
  String get selfieUseAnyway => 'Tetep nganggo foto iki';

  @override
  String get selfieUseAnywayHint => 'Pengurus bakal dijaluk mriksa foto iki.';

  @override
  String get selfieFlaggedNote =>
      'Rai ora kewaca. Pengurus bakal mriksa foto iki.';

  @override
  String clockWrongNote(String time) {
    return 'Jam HP iki ora pas. Absen tetep nganggo jam server: $time.';
  }

  @override
  String get selfieRecentTitle => 'Selfie absen pungkasan';

  @override
  String get selfieRecentHint =>
      'Tutul foto kanggo nggedhekake. Jam ing ngisore yaiku jam server nalika absen ditampa.';

  @override
  String get apRulesTitle => 'Aturan absen satpam';

  @override
  String get apRulesHint =>
      'Yen ana masalah, pateni salah siji supaya satpam tetep bisa absen. Titik lan riwayat ora ilang.';

  @override
  String get apRulePoint => 'Wajib ing titik absen';

  @override
  String get apRulePointHint => 'Mati: lokasi ora dipriksa babar pisan.';

  @override
  String get apRuleSelfie => 'Priksa keaslian selfie';

  @override
  String get apRuleSelfieHint =>
      'Mati: selfie tetep wajib, nanging tanpa priksa rai lan foto lawas.';

  @override
  String apRuleOffTitle(String rule) {
    return 'Pateni \"$rule\"?';
  }

  @override
  String get apRuleOffBody =>
      'Langsung lumaku kanggo absen sabanjure. Pengurus liyane dikabari. Uripake maneh yen masalahe wis rampung.';

  @override
  String apRuleTurnedOn(String rule) {
    return '\"$rule\" urip.';
  }

  @override
  String apRuleTurnedOff(String rule) {
    return '\"$rule\" mati.';
  }

  @override
  String get apStatePaused => 'Dipateni';

  @override
  String get apStatePausedHint =>
      'Titik kasimpen, nanging satpam bisa mlebu shift tanpa priksa lokasi.';

  @override
  String get termsTitle => 'Syarat panggunaan';

  @override
  String get termsIntro =>
      'Sadurunge ngirim, setujoni aturan iki dhisik. Kirimane panjenengan bisa dideleng warga liya ing komplek.';

  @override
  String get termsRulePornography =>
      'Dilarang ngirim pornografi, wuda, utawa kekerasan, kalebu ing foto.';

  @override
  String get termsRuleHate =>
      'Dilarang ngina, ngancam, ngapusi, utawa nyebar kebencian.';

  @override
  String get termsRulePrivacy =>
      'Dilarang nyebar data pribadi wong liya tanpa idin.';

  @override
  String get termsConsequence =>
      'Pengurus bisa nolak foto, ndhelikake kiriman, lan mbatesi pangirim sing nglanggar.';

  @override
  String get termsReadFull => 'Waca syarat lengkap';

  @override
  String get termsAccept => 'Kula sarujuk';

  @override
  String get termsLinkCopied =>
      'Browser ora kebukak. Alamat syarat panggunaan wis disalin.';

  @override
  String get photoAwaitingReview => 'Foto ngenteni moderasi pengurus';

  @override
  String get photoOwnPending =>
      'Foto panjenengan ngenteni moderasi pengurus. Warga liya durung bisa ndeleng.';

  @override
  String get photoOwnRejected =>
      'Foto ditolak pengurus lan ora ditampilake. Keluhane tetep diproses.';

  @override
  String get complaintHiddenNote =>
      'Keluhan iki ora ditampilake marang warga liya. Pengurus tetep bisa ndeleng.';

  @override
  String get complaintPhotoFormNote =>
      'Warga liya lagi bisa ndeleng foto sawise dipriksa pengurus. Foto pornografi utawa kekerasan dilarang.';

  @override
  String get photoReviewHint =>
      'Foto iki durung katon marang warga liya. Priksa dhisik isine.';

  @override
  String photoReviewFilter(int count) {
    return 'Foto perlu dipriksa ($count)';
  }

  @override
  String get photoApproveBtn => 'Tampilake foto';

  @override
  String get photoRejectBtn => 'Tolak foto';

  @override
  String get photoRejectBody =>
      'Foto dicopot saka keluhan lan ora bisa dibalekake. Keluhane tetep ana, lan pangirim dikabari.';

  @override
  String get photoShown => 'Foto saiki katon marang warga.';

  @override
  String get photoRejected => 'Foto ditolak. Keluhane tetep ana.';

  @override
  String get reportOrBlock => 'Laporake utawa blokir';

  @override
  String get reportComplaintContent => 'Laporake keluhan iki';

  @override
  String get reportAuthor => 'Laporake pangirim';

  @override
  String get reportAnnouncement => 'Laporake pengumuman';

  @override
  String get reportDialogIntro =>
      'Pilih alasane. Pengurus bakal mriksa, lan jeneng panjenengan ora ditampilake.';

  @override
  String get reportReasonPornography => 'Pornografi';

  @override
  String get reportReasonViolence => 'Kekerasan';

  @override
  String get reportReasonHate => 'Hinaan utawa kebencian';

  @override
  String get reportReasonScam => 'Penipuan';

  @override
  String get reportReasonPersonalData => 'Data pribadi';

  @override
  String get reportReasonOther => 'Liyane';

  @override
  String get reportNoteLabel => 'Katrangan (opsional)';

  @override
  String get reportSend => 'Kirim laporan';

  @override
  String get reportSent => 'Laporan wis dikirim menyang pengurus. Matur nuwun.';

  @override
  String get blockAuthor => 'Blokir pangirim';

  @override
  String blockAuthorBody(String house) {
    return 'Keluhan saka $house ora bakal katon maneh kanggo panjenengan. Pangirim ora dikabari, lan blokir bisa dibukak maneh ing Profil.';
  }

  @override
  String get blockConfirm => 'Blokir';

  @override
  String get blockDone => 'Pangirim diblokir.';

  @override
  String get blockedUsersTitle => 'Warga sing diblokir';

  @override
  String get blockedUsersEmpty => 'Durung ana sing panjenengan blokir.';

  @override
  String get unblock => 'Bukak blokir';

  @override
  String reportsPanelTitle(int count) {
    return 'Kiriman sing dilaporake ($count)';
  }

  @override
  String get reportsLoadFailed => 'Dhaptar laporan durung bisa dimuat.';

  @override
  String get reportedComplaint => 'Keluhan';

  @override
  String get reportedAuthor => 'Pangirim keluhan';

  @override
  String get reportedAnnouncement => 'Pengumuman';

  @override
  String reportNoteFromResident(String note) {
    return 'Katrangan pelapor: $note';
  }

  @override
  String get reportHideComplaint => 'Dhelikake keluhan';

  @override
  String get reportHideComplaintBody =>
      'Keluhan ora katon maneh marang warga liya. Pengurus, satpam, lan pangirim tetep bisa ndeleng, lan pangirim dikabari.';

  @override
  String get reportRestrictAuthor => 'Watesi pangirim';

  @override
  String get reportRestrictAuthorBody =>
      'Kabeh keluhan nganggo jeneng saka pangirim iki didhelikake saka warga liya, kalebu sing anyar suwene 30 dina. Pengurus tetep nampa keluhane, lan pangirim dikabari.';

  @override
  String get reportDeleteAnnouncement => 'Busak pengumuman';

  @override
  String get reportDeleteAnnouncementBody =>
      'Pengumuman dibusak kanggo kabeh warga lan ora bisa dibalekake. Sing nggawe dikabari.';

  @override
  String get reportDismiss => 'Lirwakake laporan';

  @override
  String get reportDecided => 'Laporan rampung diproses.';

  @override
  String get complaintRestoreBtn => 'Tampilake maneh marang warga';

  @override
  String get complaintRestored =>
      'Keluhan katon maneh marang warga. Watesan pangirime dicabut.';

  @override
  String get announcementHomeTitle => 'Woro-woro';

  @override
  String get announcementSeeAll => 'Deleng kabeh';

  @override
  String announcementMoreUnread(int count) {
    return '$count liyane durung diwaca';
  }

  @override
  String get announcementImportant => 'Penting';

  @override
  String get announcementAudienceAll => 'Kabeh warga';

  @override
  String announcementAudienceBlocks(String blocks) {
    return 'Blok $blocks';
  }

  @override
  String get announcementRecipients => 'Sing nampa';

  @override
  String get announcementAddTime => 'Tambah wektu acara';

  @override
  String get announcementRemoveTime => 'Busak wektu acara';

  @override
  String get announcementTimeHint =>
      'Isinen mung yen ana acarane. Sawise wektune liwat, woro-woro ora katon maneh ing beranda warga.';

  @override
  String get announcementEventPassed => 'Wis liwat';

  @override
  String announcementPublishedTo(String audience) {
    return 'Woro-woro wis diterbitake. Sing nampa: $audience.';
  }

  @override
  String get announcementEditTitle => 'Owahi woro-woro';

  @override
  String get announcementNotifyAgain => 'Kabari warga maneh';

  @override
  String get announcementNotifyAgainHint =>
      'Woro-woro dadi Anyar maneh lan notifikasi dikirim maneh menyang HP warga. Aja diuripake yen mung mbenerake sithik.';

  @override
  String get announcementEdited => 'Owahan wis disimpen.';

  @override
  String get announcementEditedNotified =>
      'Owahan wis disimpen lan warga wis dikabari maneh.';

  @override
  String get announcementEditedNoPush =>
      'Owahan wis disimpen, nanging notifikasi ora dikirim amarga dina iki wis ana 5 woro-woro utawa acarane wis liwat.';

  @override
  String get announcementEditNeedsApproval =>
      'Isine ana link utawa nomer. Owahan iki katon ing warga sawise disetujoni pengurus liyane.';

  @override
  String announcementDeleteBody(String title) {
    return '\"$title\" ilang saka beranda kabeh warga lan ora bisa dibalekake.';
  }

  @override
  String get announcementDeleted => 'Woro-woro wis dibusak.';

  @override
  String get valFillHouseNumber => 'Isi nomer omah';

  @override
  String get regMemberQuestion => 'Panjenengan ing omah iki minangka';

  @override
  String get regOccupantQuestion => 'Sapa sing manggon ing omah iki?';

  @override
  String get regOccupantOwner => 'Sing duwe/kulawarga';

  @override
  String get regOccupantTenant => 'Sing nyewa';

  @override
  String get regPushPrompt =>
      'Uripna notifikasi supaya HP iki langsung ngabari yen pengurus nampa utawa nolak pendhaftaran Panjenengan.';

  @override
  String get regPushActive =>
      'Notifikasi wis urip. HP iki dikabari yen pengurus wis mutusake.';

  @override
  String get cjSection => 'Lampahing laporan';

  @override
  String get cjReported => 'Dilapurake';

  @override
  String get cjHandled => 'Digarap';

  @override
  String get cjUpdate => 'Kabar anyar';

  @override
  String get cjDone => 'Rampung';

  @override
  String get cjRejected => 'Ditolak';

  @override
  String get cjReopened => 'Dibukak maneh';

  @override
  String get cjNextHandled => 'Ngenteni pengurus nugasake petugas.';

  @override
  String get cjNextDone => 'Foto asile bakal katon ing kene.';

  @override
  String get cjUnderMinute => 'kurang saka semenit';

  @override
  String cjBy(String name) {
    return 'dening $name';
  }

  @override
  String cjGuard(String name) {
    return 'Petugas: $name';
  }

  @override
  String cjDoneIn(String duration) {
    return 'Rampung sajrone $duration';
  }

  @override
  String cjClosedAfter(String duration) {
    return 'Ditutup sawise $duration';
  }

  @override
  String cjRunningFor(String duration) {
    return 'Wis mlaku $duration';
  }

  @override
  String cjLater(String duration) {
    return '$duration sabanjure';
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
    return '$count dina';
  }

  @override
  String gdExpected(String name) {
    return 'Kudune $name';
  }

  @override
  String get gdCallCoordinator => 'Telpon koordinator';

  @override
  String get gdPrevious => 'Sadurunge';

  @override
  String get gdNext => 'Sabanjure';

  @override
  String hoursInZone(String zone) {
    return 'Jam nganggo $zone';
  }

  @override
  String get sosHomeActiveTitle => 'Panggilan darurat isih aktif';

  @override
  String get sosHomeActiveHint => 'Delok status utawa batalna';

  @override
  String get sosHomeFailedTitle => 'Panggilan darurat durung kekirim';

  @override
  String get sosHomeFailedHint => 'Bukak kanggo nelpon petugas';

  @override
  String get sosClosedBadge => 'Wis ditutup';

  @override
  String get sosClosedHint =>
      'Isih butuh bantuan? Telpon ing ngisor, utawa tahan maneh tombol SOS ing Beranda.';

  @override
  String get duesNotIssuedShort => 'Durung terbit';

  @override
  String get duesNotIssuedNote =>
      'Tagihan sasi iki durung diterbitake pengurus.';

  @override
  String get duesExemptShort => 'Bebas iuran';

  @override
  String get duesExemptNote =>
      'Omah panjenengan ora perlu mbayar iuran sasi iki.';

  @override
  String get clWaiting => 'Ngenteni';

  @override
  String clWaitingFor(String duration) {
    return 'Ngenteni ditandangi, wis $duration';
  }

  @override
  String clWorkingFor(String duration) {
    return 'Lagi digarap, wis $duration';
  }

  @override
  String get clBefore => 'Sadurunge';

  @override
  String get clAfter => 'Sawise';

  @override
  String billsYearProgress(int paid, int total) {
    return '$paid saka $total wulan lunas';
  }

  @override
  String get billsYearNone => 'Durung ana tagihan terbit';

  @override
  String billsNoArrears(int count) {
    return 'Ora ana tunggakan. $count wulan sabanjure bisa dibayar luwih dhisik.';
  }

  @override
  String billsOpenOne(String month, String amount) {
    return 'Sisa tagihan $month: $amount';
  }

  @override
  String billsOpenMany(int count, String amount) {
    return 'Sisa tagihan $count wulan: $amount';
  }

  @override
  String get billsAdvance => 'Bisa bayar dhisik';

  @override
  String get billsNoBill => 'Ora ana tagihan';

  @override
  String get billsNoBillNote =>
      'Griya panjenengan mboten wonten tagihan wulan menika.';

  @override
  String get billsTotal => 'Total tagihan';

  @override
  String get billsTotalPaid => 'Total dibayar';

  @override
  String billsCredit(String amount) {
    return 'Titipan $amount';
  }
}

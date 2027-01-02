// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Sundanese (`su`).
class AppLocalizationsSu extends AppLocalizations {
  AppLocalizationsSu([String locale = 'su']) : super(locale);

  @override
  String get appTitle => 'Jaga Komplek';

  @override
  String get greetingMorning => 'Wilujeng enjing,';

  @override
  String get greetingAfternoon => 'Wilujeng siang,';

  @override
  String get greetingEvening => 'Wilujeng sonten,';

  @override
  String get greetingNight => 'Wilujeng wengi,';

  @override
  String get back => 'Balik';

  @override
  String get cancel => 'Batal';

  @override
  String get close => 'Tutup';

  @override
  String get retry => 'Cobi Deui';

  @override
  String get skip => 'Liwat';

  @override
  String get next => 'Lajeng';

  @override
  String get startNow => 'Mimitian Ayeuna';

  @override
  String get seeAll => 'Tingali sadaya';

  @override
  String get exitAppTitle => 'Kaluar tina aplikasi?';

  @override
  String get exitAppMessage => 'Yakin bade kaluar tina aplikasi Jaga Komplek?';

  @override
  String get exitAppConfirm => 'Muhun, kaluar';

  @override
  String get offlineModeBanner =>
      'Mode offline · Nampilkeun data panungtung nu kasimpen';

  @override
  String failedQueueBanner(int count) {
    return '$count kiriman offline gagal permanen.';
  }

  @override
  String get updateRequiredTitle => 'Mangga énggalan heula aplikasina';

  @override
  String get updateRequiredMessage =>
      'Versi dina HP ieu tos lami teuing. Énggalan ayeuna supados data iuran, patroli, sareng SOS tetep leres. Data anjeun aman.';

  @override
  String get updateRequiredAction => 'Énggalan di Play Store';

  @override
  String get updateRequiredEmergency => 'Darurat? Buka heula aplikasina';

  @override
  String get updateRequiredStoreFailed =>
      'Play Store teu tiasa dibuka. Alamatna tos disalin.';

  @override
  String get languageSectionTitle => 'Basa aplikasi';

  @override
  String get languageSectionSubtitle =>
      'Pilih basa anu pangseruna sareng genah dibaca (ID, EN, Jawa, Sunda, Betawi).';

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
      'Pilih gaya anu panggenahna dibaca. Mung disimpen di HP ieu.';

  @override
  String get introSlide1Badge => '1 · KAAMANAN POS';

  @override
  String get introSlide1Title => 'Patroli Satpam Kapantau Langsung';

  @override
  String get introSlide1Subtitle =>
      'Poto patroli mawa GPS sareng jam asli anti-titip absen, lengkep sareng catetan tamu katut gerbang.';

  @override
  String get introSlide1Highlight1 =>
      'Selfie lebet shift sareng proteksi PIN \"Sanes abdi\"';

  @override
  String get introSlide1Highlight2 =>
      'Tetep jalan sanaos sinyal pos leungit (offline-first)';

  @override
  String get introSlide2Badge => '2 · IURAN & KAS';

  @override
  String get introSlide2Title => 'Iuran Kacatet, Arus Kas Transparan';

  @override
  String get introSlide2Subtitle =>
      'Unggah sababaraha struk sakaligus mawa baca otomatis OCR, lengkep grafik deteksi anomali kas.';

  @override
  String get introSlide2Highlight1 =>
      'Bukti bayar sareng kuitansi digital langsung di HP wargi';

  @override
  String get introSlide2Highlight2 =>
      'Panginget iuran otomatis saban tabuh 12:30 WIB dugi ka lunas';

  @override
  String get introSlide3Badge => '3 · WARGI TENGTREM';

  @override
  String get introSlide3Title => 'Tanggap Darurat 1 Ketukan & Bewara Komplek';

  @override
  String get introSlide3Subtitle =>
      'Sauran satpam jaga harita keneh waktos darurat, pantau bewara penting, sareng lapor keluhan kalayan gampil.';

  @override
  String get introSlide3Highlight1 =>
      'Alarm darurat langsung disada di HP Pos sareng Pangurus';

  @override
  String get introSlide3Highlight2 =>
      'Dirancang gampil pisan, genah dibaca ku sadaya yuswa';

  @override
  String get loginTagline =>
      'Patroli satpam kapantau, iuran kacatet, wargi tengtrem.';

  @override
  String get signInCardTitle => 'Lebet salaku Wargi / Pangurus';

  @override
  String get signInCardSubtitle =>
      'Anggo akun Google anjeun pikeun lebet gancang tanpa sandi tambahan.';

  @override
  String get signInGoogle => 'Lajengkeun nganggo Google';

  @override
  String get signingInGoogle => 'Nyambungkeun akun Google...';

  @override
  String get emailSignInLink => 'Lebet nganggo email';

  @override
  String get emailSignInTitle => 'Lebet nganggo email';

  @override
  String get emailSignInBody =>
      'Mung kanggo akun nu didamelkeun ku pangelola aplikasi. Wargi sareng pangurus lebet nganggo Google.';

  @override
  String get emailSignInEmailLabel => 'Email';

  @override
  String get emailSignInPasswordLabel => 'Kecap sandi';

  @override
  String get emailSignInSubmit => 'Lebet';

  @override
  String get emailSignInBusy => 'Nyambungkeun akun...';

  @override
  String get emailSignInWrong => 'Email atanapi kecap sandi lepat.';

  @override
  String get emailSignInTooMany =>
      'Seueur teuing nyobian. Antosan sababaraha menit teras cobian deui.';

  @override
  String get emailSignInDisabled =>
      'Lebet nganggo email teu acan aktip di server. Anggo akun Google.';

  @override
  String get orGuardDivider => 'atanapi lebet petugas';

  @override
  String get guardShiftMode => 'Lebet salaku Satpam (PIN 6 angka)';

  @override
  String get registerHousePill => 'Daftarkeun bumi';

  @override
  String get installAppPill => 'Pasang aplikasi';

  @override
  String get firstTimeTitle => 'Anyar mimiti?';

  @override
  String get firstTimeSubtitle =>
      'Pangurus ngadamel komplek mung 2 menit. Pangurus sejen, satpam, sareng wargi cekap muka tautan uleman.';

  @override
  String get createComplex => 'Damel komplek anyar';

  @override
  String get joinComplex => 'Gaduh tautan uleman? Gabung';

  @override
  String get demoRoleWarga => 'Wargi';

  @override
  String get demoRoleSatpam => 'Satpam';

  @override
  String get demoRolePengurus => 'Pangurus';

  @override
  String get navHome => 'Tepas';

  @override
  String get navBills => 'Tagihan';

  @override
  String get navReport => 'Lapor';

  @override
  String get navMore => 'Sejenna';

  @override
  String get switchToAdmin => 'Panel Pangurus';

  @override
  String get switchToResident => 'Mode Wargi';

  @override
  String duesForMonth(String monthLabel) {
    return 'Iuran $monthLabel';
  }

  @override
  String get statusPaid => 'Lunas';

  @override
  String get statusPendingShort => 'Ngantosan';

  @override
  String get statusUnpaidShort => 'Can bayar';

  @override
  String get statusUnpaidTiny => 'Can';

  @override
  String get heroPaidSubtitle =>
      'Hatur nuhun tos ngajagi komplek tetep aman sareng beresih.';

  @override
  String get heroPendingSubtitle =>
      'Bukti transfer anjeun nuju dicocogkeun sareng mutasi rekening.';

  @override
  String heroUnpaidSubtitle(int unpaidCount) {
    return 'Bumi anjeun kalebet $unpaidCount bumi anu teu acan bayar sasih ieu.';
  }

  @override
  String housesPaidProgress(int paidCount, int activeHouseCount) {
    return '$paidCount tina $activeHouseCount bumi parantos lunas';
  }

  @override
  String get payNow => 'Bayar ayeuna';

  @override
  String get payShort => 'Bayar';

  @override
  String get viewBillDetails => 'Tingali rincian tagihan';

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
  String get scheduleToday => 'Poé ieu';

  @override
  String get scheduleTomorrow => 'Isukan';

  @override
  String get menuGroupHome => 'Bumi abdi';

  @override
  String get menuGroupDues => 'Iuran & kas';

  @override
  String get menuGroupComplex => 'Komplek & satpam';

  @override
  String get guardPointsThisMonth => 'Poin bulan ieu';

  @override
  String get guardResidentRating => 'Rating warga';

  @override
  String get guardGroupDuty => 'Tugas jaga';

  @override
  String get guardGroupSchedule => 'Jadwal & izin';

  @override
  String get guardGroupPay => 'Gajih & poin';

  @override
  String get securityCoordinator => 'Koordinator kaamanan';

  @override
  String get menuGroupApp => 'Setélan & sanésna';

  @override
  String get announcementRead => 'Dibaca';

  @override
  String get announcementNew => 'Anyar';

  @override
  String get announcementSensitiveWarning =>
      'Ati-ati: pengumuman ieu aya link atawa nomer. Bayar iuran ngan ka rekening anu aya dina kaca pamayaran aplikasi.';

  @override
  String get announcementHeldLabel => 'Ngantosan persetujuan pengurus séjén';

  @override
  String emergencyIdleLabel(int totalSeconds) {
    return 'DARURAT · tahan $totalSeconds detik';
  }

  @override
  String emergencyTapHint(int totalSeconds) {
    return 'Tahan $totalSeconds detik ulah dileupaskeun';
  }

  @override
  String emergencyHoldingLabel(int remainingSeconds) {
    return 'Nahan darurat... ($remainingSeconds dtk)';
  }

  @override
  String get kasTitle => 'Kas komplek';

  @override
  String get totalCashNow => 'Total kas komplek ayeuna';

  @override
  String get cashInLabel => 'Artos Lebet';

  @override
  String get cashOutLabel => 'Artos Kaluar';

  @override
  String get cashInShort => 'Lebet';

  @override
  String get cashOutShort => 'Kaluar';

  @override
  String get cashBalanceLabel => 'Saldo Kas';

  @override
  String get cashflowChartTitle => 'Grafik Arus Kas & Deteksi Anomali';

  @override
  String get cashflowHealthyBadge => 'Arus Kas Aman';

  @override
  String cashflowAlertBadge(int count) {
    return '$count Perlu Diparios';
  }

  @override
  String get cashflowTapMonthHint =>
      'Ketuk sasih di handap pikeun ningali rincian artos lebet, kaluar, sareng saldo kas.';

  @override
  String cashflowSummaryMonth(String fullMonthName) {
    return 'Ringkesan $fullMonthName';
  }

  @override
  String get adminPanelTitle => 'Panel Pangurus';

  @override
  String get adminVerifyTitle => 'Verifikasi bukti transfer';

  @override
  String get adminVerifySubtitle =>
      'Cocogkeun transfer wargi sareng mutasi rekening';

  @override
  String get acceptMatchedBtn => 'Tampi nu cocok';

  @override
  String get adminSectionActionCenter => 'Perlu tindakan';

  @override
  String get adminSectionHousesResidents => 'Bumi & wargi';

  @override
  String get adminSectionDuesMutations => 'Iuran & mutasi';

  @override
  String get adminSectionSchedulePatrol => 'Jadwal & patroli';

  @override
  String get adminSectionFinanceReports => 'Kauangan & laporan';

  @override
  String get adminSectionComplaintsNotices => 'Keluhan & bewara';

  @override
  String get adminSectionCommitteeSettings => 'Pangurus & setelan';

  @override
  String get adminSectionSystemSetup => 'Sistem & setup';

  @override
  String get billsHouseTitle => 'Tagihan bumi';

  @override
  String get historyBtn => 'Riwayat';

  @override
  String get payDuesTitle => 'Bayar iuran';

  @override
  String get uploadProofTitle => 'Kintun bukti transfer';

  @override
  String get alreadyTransferredBtn => 'Abdi parantos transfer, kintun bukti';

  @override
  String get viewDigitalReceiptBtn => 'Tingali kuitansi digital';

  @override
  String get officialReceiptBadge => 'Kuitansi Resmi · Parantos Diverifikasi';

  @override
  String get sendProofBtn => 'Kintun bukti';

  @override
  String sendBatchReceiptsBtn(int count) {
    return 'Kintun Paket $count Struk';
  }

  @override
  String get reportComplaintTitle => 'Lapor keluhan';

  @override
  String get complaintsListTitle => 'Keluhan wargi';

  @override
  String get reportNewBtn => 'Lapor anyar';

  @override
  String get noComplaintsTitle => 'Teu acan aya keluhan wargi';

  @override
  String get createFirstReportBtn => 'Damel laporan kahiji';

  @override
  String get submitReportBtn => 'Kintun laporan';

  @override
  String get beforePhotoTitle => 'Poto kaayaan sateuacan (before)';

  @override
  String get beforePhotoSubtitle =>
      'Poto ngabantos satpam sareng pangurus mariksa lokasi.';

  @override
  String get afterPhotoTitle => 'Poto saatos rengse (after)';

  @override
  String get afterPhotoSubtitle =>
      'Wajib nyandak poto bukti saatos masalah ditangani.';

  @override
  String get sirenActiveBadge => 'SIRINE POS & KOORDINATOR AKTIF';

  @override
  String callGuardPost(String phoneSuffix) {
    return 'Telepon Pos Satpam$phoneSuffix';
  }

  @override
  String get callEmergency112 => 'Telepon 112 (Ambulans / Damkar / Pulisi)';

  @override
  String get cancelFalseAlarmBtn => 'Batalkeun (lepat mencet)';

  @override
  String get infoCctvTitle => 'Bewara & CCTV komplek';

  @override
  String guardRatingTitle(String period) {
    return 'Rating satpam $period';
  }

  @override
  String noGuardsOnDutyTitle(String period) {
    return 'Teu acan aya satpam tugas di $period';
  }

  @override
  String get alreadyRatedNotice =>
      'Bumi anjeun parantos ngintun peunteun periode ieu';

  @override
  String guardRatingClosedNotice(String startDay, String endDay, String month) {
    return 'Peunteun dibuka tanggal $startDay–$endDay $month';
  }

  @override
  String guardRatingOpenUntil(String endDay, String month) {
    return 'Peunteun dibuka dugi ka $endDay $month';
  }

  @override
  String guardRatingOpensButton(String startDay, String month) {
    return 'Dibuka tanggal $startDay $month';
  }

  @override
  String get profileMoreTitle => 'Profil & menu sejenna';

  @override
  String get switchToAdminMode => 'Pindah ka Mode Pangurus';

  @override
  String get menuCashAndReports => 'Kas & laporan kauangan komplek';

  @override
  String get menuPaymentHistory => 'Riwayat bayar & kuitansi';

  @override
  String get menuAllHousesStatus => 'Status iuran sadaya bumi';

  @override
  String menuAllHousesCount(int count) {
    return 'Status iuran $count bumi';
  }

  @override
  String get menuAllAnnouncements => 'Sadaya bewara komplek';

  @override
  String get menuCctvAndContacts => 'CCTV, grup WA & nomer penting';

  @override
  String get menuMonthlyGuardRating => 'Rating satpam sasihan';

  @override
  String get menuRegisterTenant => 'Daftarkeun nu nyewa bumi';

  @override
  String get menuNotificationSettings => 'Setelan notifikasi';

  @override
  String get menuReportIssue => 'Laporkeun masalah & saran';

  @override
  String get menuInstallGuide => 'Panduan pasang aplikasi ka layar utama';

  @override
  String get menuPrivacyPolicy => 'Kawijakan privasi';

  @override
  String get privacyPolicyCopied =>
      'Alamat kawijakan privasi geus disalin. Témpélkeun dina browser.';

  @override
  String get menuSwitchAccount => 'Gentos akun / kaluar';

  @override
  String get allHousesStatusTitle => 'Status iuran sadaya bumi';

  @override
  String get myHouseTitle => 'Bumi anjeun';

  @override
  String get aboutThisPageTitle => 'Ngeunaan kaca ieu';

  @override
  String allHousesPrivacyInfo(String house) {
    return 'Ngan nampilkeun nomer bumi sareng status pikeun ngajagi privasi warga. Bumi anjeun ($house) ditandaan ku bingkai kandel.';
  }

  @override
  String get registerTenantTitle => 'Daftarkeun nu nyewa';

  @override
  String get notificationSettingsTitle => 'Setelan notifikasi';

  @override
  String get installGuideTitle => 'Pasang aplikasi ka layar utama';

  @override
  String get waitingAdminApprovalBadge => 'Ngantosan persetujuan pangurus';

  @override
  String get backToLoginDemoBtn => 'Balik ka Lebet / Cobi demo';

  @override
  String get paymentHistoryTitle => 'Riwayat pembayaran';

  @override
  String get financeAndSpecialDuesTitle => 'Laporan kauangan & iuran tambahan';

  @override
  String get noMonthlyReportsTitle => 'Teu acan aya laporan sasihan';

  @override
  String get noSpecialDuesTitle => 'Teu acan aya iuran tambahan';

  @override
  String get complaintDetailTitle => 'Rincian keluhan';

  @override
  String get reopenComplaintBtn => 'Masalah teu acan beres? Buka deui';

  @override
  String get announcementsTitle => 'Bewara komplek';

  @override
  String get activeResidentScoreTitle => 'Skor Wargi Aktif';

  @override
  String get feedbackTitle => 'Laporkeun masalah & saran';

  @override
  String get sendToDevAndAdminBtn => 'Kintun ka developer & pangurus';

  @override
  String get communityModulesTitle => 'Modul komunitas wargi';

  @override
  String get guardPostTitle => 'Pos Satpam';

  @override
  String get noRoundYet => 'Teu acan aya ronde';

  @override
  String patrolRoundLabel(int roundNumber) {
    return 'Patroli Ronde $roundNumber';
  }

  @override
  String get notCheckedInShift => 'Teu acan lebet shift';

  @override
  String get notOnDuty => 'Henteu nuju tugas';

  @override
  String get noCheckpointsYet => 'Teu acan aya pos patroli';

  @override
  String get askAdminAddCheckpoint =>
      'Nyuhunkeun pangurus nambihan titik pos heula';

  @override
  String photoCheckpointBtn(String checkpointName) {
    return 'Poto $checkpointName';
  }

  @override
  String roundCompleteLabel(String roundLabel) {
    return '$roundLabel lengkep';
  }

  @override
  String get guardMenuShiftSchedule => 'Jadwal shift & tawaran gentos';

  @override
  String get guardMenuPatrolHistory => 'Riwayat patroli & sanggahan';

  @override
  String get guardMenuEntrustedHouses => 'Bumi titipan (rahasia pos)';

  @override
  String get guardMenuComplaints => 'Tugas keluhan wargi';

  @override
  String get guardMenuExtraActivity => 'Lapor kagiatan tambahan (+5 poin)';

  @override
  String get guardMenuShiftSwap => 'Gentos shift / Nyuhunkeun izin';

  @override
  String get guardMenuPayslip => 'Slip gajih sasihan';

  @override
  String get guardMenuCashAdvance => 'Ajukeun kasbon';

  @override
  String get guardMenuEmergency => 'Penanganan darurat pos';

  @override
  String get guardMenuRules => 'Aturan tugas & poin satpam';

  @override
  String get guardSwitchAccountBtn => 'Gentos akun / kaluar pos';

  @override
  String get guardEndShiftConfirmTitle => 'Tungtungan shift?';

  @override
  String get fieldGuardMonthlySalary => 'Gajih pokok per bulan';

  @override
  String patrolCameraTitle(String checkpointName) {
    return 'Kamera Patroli · $checkpointName';
  }

  @override
  String get extraActivityTitle => 'Lapor kagiatan tambahan';

  @override
  String get shiftSwapTitle => 'Gentos shift / Nyuhunkeun izin';

  @override
  String get payslipTitle => 'Slip gajih sasihan';

  @override
  String get gateAndLogbookTitle => 'Pos gerbang & buku mutasi';

  @override
  String get pointsAndRatingTitle => 'Poin & rating sasih ieu';

  @override
  String get cashAdvanceTitle => 'Ajukeun kasbon';

  @override
  String get guardRulesTitle => 'Aturan tugas & poin satpam';

  @override
  String get submitRequestBtn => 'Kintun pangajuan';

  @override
  String get submitCashAdvanceBtn => 'Kintun pangajuan kasbon';

  @override
  String get saveToLogbookBtn => 'Simpen kana buku mutasi';

  @override
  String get notMeLockPinBtn => 'Sanes abdi (Konci PIN)';

  @override
  String get takeThisShiftBtn => 'Candak shift ieu';

  @override
  String get markHandledAndLogBtn => 'Tandaan rengse & catet mutasi';

  @override
  String get activeEmergencyAlarmBadge => 'ALARM DARURAT AKTIF';

  @override
  String get noActiveEmergencyLabel => 'Teu aya panggilan darurat aktif ayeuna';

  @override
  String get noActiveComplaintsTask => 'Teu aya tugas keluhan aktif';

  @override
  String get proportionalBaseSalary => 'Gajih poko proporsional';

  @override
  String get patrolDeduction => 'Potongan patroli';

  @override
  String get netTakeHomePay => 'Total katampi beresih';

  @override
  String get adminShiftPatrolApprovalTitle =>
      'Persetujuan gentos shift & patroli ditandaan';

  @override
  String get adminDualApprovalExpenseTitle =>
      'Artos kaluar peryogi acc pangurus kadua (>Rp1 jt)';

  @override
  String get adminTotalCash => 'Total kas';

  @override
  String adminPendingTransfers(int count) {
    return '$count bukti transfer';
  }

  @override
  String adminUnpaidCount(int count) {
    return '$count can bayar';
  }

  @override
  String get createComplexTitle => 'Damel komplek anyar';

  @override
  String get joinByInviteTitle => 'Gabung ngalangkungan uleman';

  @override
  String get securityCategory => 'Kaamanan';

  @override
  String get cleaningCategory => 'Kaberesihan';

  @override
  String get committeeInviteBadge => 'Uleman pangurus';

  @override
  String get guardPersonalPhoneBadge => 'HP pribadi satpam';

  @override
  String get pinLabel => 'PIN';

  @override
  String get repeatPinLabel => 'Ulangi PIN';

  @override
  String get savePinBtn => 'Simpen PIN';

  @override
  String onboardingStepProgress(int current, int total) {
    return 'Lengkah $current tina $total';
  }

  @override
  String valRequired(String fieldName) {
    return '$fieldName wajib dieusi.';
  }

  @override
  String get valTextUnclear =>
      'Laporanana can kaharti. Tulis masalah jeung tempatna, contona: Lampu jalan pareum di hareupeun blok B.';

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
    return '$fieldName ngan kenging dieusi angka, spasi, +, atanapi tanda hubung.';
  }

  @override
  String valPhoneInvalid(String fieldName) {
    return 'Format $fieldName teu leres (anggo 08... atanapi +628..., 10–14 angka).';
  }

  @override
  String valEmailInvalid(String fieldName) {
    return 'Format $fieldName teu leres (conto: nami@email.com).';
  }

  @override
  String valNameNeedLetter(String fieldName) {
    return '$fieldName kedah ngandung huruf.';
  }

  @override
  String valNameChars(String fieldName) {
    return '$fieldName ngan kenging dieusi huruf, spasi, titik, koma, atanapi tanda petik.';
  }

  @override
  String get valPlateRequired => 'Nomor pulisi wajib dieusi.';

  @override
  String get valPlateInvalid =>
      'Format nomor pulisi teu leres (conto: B 1234 ABC).';

  @override
  String get valPinRequired => 'PIN 6 angka wajib dieusi.';

  @override
  String get valPinSixDigits => 'PIN kedah 6 angka.';

  @override
  String valAmountTooBig(String fieldName, String maxFormatted) {
    return '$fieldName ageung teuing (maksimal $maxFormatted).';
  }

  @override
  String valAmountInvalid(String fieldName) {
    return '$fieldName kedah mangrupa angka nu leres.';
  }

  @override
  String valAmountPositive(String fieldName) {
    return '$fieldName kedah langkung ti Rp0.';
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
  String get valComplexNameMin => 'Nami komplek minimal 3 huruf.';

  @override
  String get valFillBlock => 'Eusian blok';

  @override
  String get valHouseNumberHint => 'Conto 12 atanapi 12A';

  @override
  String get valEnterDigits => 'Eusian angka';

  @override
  String get valAtLeastOneFee => 'Eusian minimal hiji iuran sasihan.';

  @override
  String get valPinMismatch => 'PIN sareng ulangi PIN teu acan sami.';

  @override
  String get pickFromContactsTooltip => 'Pilih tina Kontak HP';

  @override
  String get photoZoomViewLabel => 'Tingali';

  @override
  String get createComplexHeadline => 'Cekap eusian ieu, sesana tiasa engke';

  @override
  String get createComplexSubtitle =>
      'Anjeun janten Ketua. Eusian bumi anjeun sareng rekening tujuan transfer. Titik patroli, jadwal satpam, sareng aturan sanésna tiasa dilengkepan engké.';

  @override
  String get fieldComplexName => 'Nami komplek';

  @override
  String get hintComplexName => 'Conto: Perumahan Griya Asri';

  @override
  String get fieldYourName => 'Nami Anjeun';

  @override
  String get hintGoogleAccountName => 'Luyu sareng akun Google';

  @override
  String get helperFounderHouse =>
      'Bumi Anjeun nyalira. Pangurus oge wargi sareng ngiring mayar iuran.';

  @override
  String get sectionMonthlyDuesPerHouse => 'Iuran per bumi per sasih';

  @override
  String get helperFirstBillNextMonth =>
      'Tagihan kahiji medal kanggo sasih ieu. Eusian 0 upami teu aya.';

  @override
  String get btnCreatingComplex => 'Nuju ngadamel komplek...';

  @override
  String get btnCreateComplex => 'Damel komplek';

  @override
  String get fieldBlock => 'Blok';

  @override
  String get hintBlock => 'A';

  @override
  String get fieldHouseNumber => 'Nomor bumi';

  @override
  String get hintHouseNumber => '12';

  @override
  String get joinCodeHeadline => 'Tempel tautan atanapi ketik kode';

  @override
  String get joinCodeSubtitle =>
      'Tautan dikintun pangurus lewat WhatsApp. Wargi oge tiasa scan poster QR di pos.';

  @override
  String get fieldInviteLinkOrCode => 'Tautan atanapi kode uleman';

  @override
  String get hintInviteCode => 'Conto: K7MP4QRA';

  @override
  String get fieldWhatsappOptional => 'Nomor WhatsApp (opsional)';

  @override
  String btnJoinAsPosition(String position) {
    return 'Gabung janten $position';
  }

  @override
  String get fieldPosQrCode => 'Kode QR HP pos (8 karakter)';

  @override
  String get hintEnterSixDigitPin => 'Lebetkeun 6 angka PIN';

  @override
  String get fieldComplexCode => 'Kode komplek';

  @override
  String get hintComplexCode => 'Conto: MELATI';

  @override
  String get fieldFullNameKtp => 'Nami lengkep luyu KTP';

  @override
  String get hintPersonNameExample => 'Conto: Hendro Kusuma';

  @override
  String get fieldActiveWhatsapp => 'Nomor WhatsApp aktif';

  @override
  String get hintPhoneExample => 'Conto: 0812-8899-8737';

  @override
  String get fieldActiveEmailOptional => 'Email aktif (opsional)';

  @override
  String get hintEmailExample => 'nami@email.com';

  @override
  String get fieldTenantName => 'Nami nu nyewa';

  @override
  String get hintTenantName => 'Conto: Mas Rizky';

  @override
  String get fieldTenantPhone => 'Nomor HP / WhatsApp nu nyewa';

  @override
  String get fieldTenantEmailOptional => 'Email nu nyewa (opsional)';

  @override
  String get hintTenantEmail => 'nyewa@email.com';

  @override
  String get fieldReceiptAmount => 'Nominal struk ieu';

  @override
  String get fieldNoteOptional => 'Catetan (opsional)';

  @override
  String get hintPayNextMonth => 'Conto: mayar sakantenan sasih payun';

  @override
  String get fieldDescribeComplaint => 'Carioskeun keluhan';

  @override
  String get hintDescribeComplaint =>
      'Conto: Lampu jalan caket blok B pareum ti wengi tadi';

  @override
  String get fieldFeedbackOptional => 'Saran atanapi apresiasi (opsional)';

  @override
  String guardCommentLabel(String name) {
    return 'Koméntar kanggo $name (opsional)';
  }

  @override
  String get guardCommentHint => 'Conto: someah, gancang muka portal';

  @override
  String get fieldLicensePlate => 'Nomor pulisi';

  @override
  String get hintLicensePlate => 'Conto: B 1026 EZP';

  @override
  String get fieldVehicleTypeNote => 'Jenis / warna kandaraan (opsional)';

  @override
  String hintSearchHouse(String exampleHouse) {
    return 'Pilari nomor bumi (cont. $exampleHouse)…';
  }

  @override
  String get fieldExplainProof => 'Jelaskeun bukti Anjeun';

  @override
  String get hintExplainProof =>
      'Conto: Tos transfer ti BCA a.n. Budi kaping 5';

  @override
  String get fieldDescribeIssueOrFeedback => 'Carioskeun kendala atanapi saran';

  @override
  String get hintAppFeedbackExample =>
      'Conto: Tombol bayar gampil pisan dianggo';

  @override
  String get fieldShortNotes => 'Katerangan pondok';

  @override
  String get hintGateBulbExample => 'Conto: Gentos bohlam gerbang palih kidul';

  @override
  String get fieldRequestReason => 'Alesan pangajuan';

  @override
  String get hintFamilyEventExample => 'Conto: Acara kulawarga di luar kota';

  @override
  String get fieldAddLogbookNote => 'Tambih catetan jaga';

  @override
  String get hintLogbookExample =>
      'Conto: Portal gerbang lancar, HT & senter lengkep';

  @override
  String get fieldCoordinatorExplanation =>
      'Panjelasan pondok kanggo koordinator';

  @override
  String get hintRainHelpExample =>
      'Conto: Hujan ageung sareng ngabantosan wargi ngonci gerbang';

  @override
  String get fieldConditionNote => 'Catetan kaayaan';

  @override
  String get hintHouseConditionExample =>
      'Conto: Pager dikonci rapet, lampu teras hurung';

  @override
  String get fieldResolutionNote => 'Catetan panyelesaian';

  @override
  String get hintLampFixedExample =>
      'Conto: Lampu tos digentos sareng hurung normal';

  @override
  String get fieldFieldHandlingNote => 'Catetan penanganan di lapangan';

  @override
  String get hintAmbulanceCoordExample =>
      'Conto: Tos koordinasi ambulans & kulawarga';

  @override
  String get fieldCashAdvanceAmount => 'Jumlah kasbon';

  @override
  String get hintCashAdvanceAmount => 'Conto: 500.000';

  @override
  String get fieldCashAdvancePurpose => 'Kaperluan';

  @override
  String get hintCashAdvancePurpose => 'Conto: Biaya sakola murangkalih';

  @override
  String get fieldFromAccount => 'Ti rekening';

  @override
  String get fieldToAccount => 'Ka rekening';

  @override
  String get fieldDestinationAccount => 'Rekening tujuan';

  @override
  String get fieldSelectAccount => 'Pilih rekening';

  @override
  String get fieldCategory => 'Kategori';

  @override
  String get fieldAmount => 'Nominal';

  @override
  String get hintAmountLarge => 'Conto: 1.250.000';

  @override
  String get hintAmountMedium => 'Conto: 250.000';

  @override
  String get hintAmountMillion => 'Conto: 1.000.000';

  @override
  String get fieldDescription => 'Katerangan';

  @override
  String get hintPortalRepair => 'Conto: Ngalereskeun palang portal gerbang';

  @override
  String get fieldNote => 'Catetan';

  @override
  String get fieldBankOrCashBalance => 'Saldo mutasi bank / itungan fisik';

  @override
  String get fieldDiscrepancyNote => 'Catetan selisih (upami aya)';

  @override
  String get fieldSelectGuard => 'Pilih satpam';

  @override
  String get fieldInstructionForGuard => 'Arahan kanggo satpam';

  @override
  String get hintFixedNormal => 'Conto: Tos dilereskeun sareng jalan normal';

  @override
  String get fieldAnnouncementTitle => 'Judul bewara';

  @override
  String get fieldAnnouncementBody => 'Eusi bewara';

  @override
  String get fieldPosition => 'Jabatan';

  @override
  String get fieldSuccessorAdminName => 'Nami pangurus panerus';

  @override
  String get fieldBalanceVerificationNote =>
      'Catetan verifikasi saldo / selisih';

  @override
  String get hintCsvHouses => 'A,15,Gang Melati';

  @override
  String get fieldFullName => 'Nami lengkep';

  @override
  String get hintGuardName => 'Conto: Pak Agus';

  @override
  String get fieldPhoneNumber => 'Nomor HP';

  @override
  String get fieldGuardName => 'Nami satpam';

  @override
  String get fieldGuardWhatsappOptional => 'Nomor WA satpam (opsional)';

  @override
  String get fieldCheckpointName => 'Nami titik';

  @override
  String get hintCheckpointName => 'Conto: Gang Mawar';

  @override
  String get fieldBankName => 'Nami bank';

  @override
  String get hintBankName => 'Conto: BCA';

  @override
  String get fieldAccountNumber => 'Nomor rekening';

  @override
  String get fieldAccountHolder => 'Atas nami';

  @override
  String get fieldMergePrimaryHouse => 'Gabung ka bumi utama (2 kavling = 1)';

  @override
  String get fieldSearchHouseOrResident =>
      'Pilari nomor bumi atanapi nami wargi';

  @override
  String get fieldNewMonthlyRate => 'Tarif anyar per sasih';

  @override
  String get hintNewMonthlyRate => 'Conto: 120.000';

  @override
  String get fieldDuesName => 'Nami iuran';

  @override
  String get fieldMonthlyAmountPerHouse => 'Nominal per bumi per sasih';

  @override
  String get hintSpecialDuesAmount => 'Conto: 50.000';

  @override
  String get fieldPasteBankCsv => 'Tempel CSV / mutasi rekening BCA';

  @override
  String get fieldAdditionalNoteOptional => 'Catetan tambahan (opsional)';

  @override
  String get hintUniqueCodeShortfall => 'Conto: Kirang kode unik Rp12';

  @override
  String get takeFacePhotoTitle => 'Candak poto raray';

  @override
  String get takeFacePhotoSubtitle =>
      'Raray mayun ka kamera, teu nganggo topi/masker';

  @override
  String get pickFromGalleryTitle => 'Pilih tina galeri';

  @override
  String get guardCheckInTitle => 'Lebet shift satpam';

  @override
  String get dialogRecordExpenseTitle => 'Catet artos kaluar';

  @override
  String get dialogRecordOtherIncomeTitle => 'Catet artos lebet sanesna';

  @override
  String get dialogAccountTransferTitle => 'Transfer antar rekening';

  @override
  String get dialogReconcileBalanceTitle => 'Rekonsiliasi saldo';

  @override
  String get dialogAssignToGuardTitle => 'Tugaskeun ka satpam';

  @override
  String get markImportantAnnouncement => 'Tandaan bewara penting';

  @override
  String get flagCommunityVoting => 'Kagiatan & Voting wargi';

  @override
  String get flagGateGuestbook => 'Buku tamu di pos gerbang';

  @override
  String get flagEntrustedHouses => 'Titip Bumi';

  @override
  String get flagNeighborHelp => 'Silih tulungan & Nginjeum Barang';

  @override
  String get flagResidentDirectory => 'Usaha Wargi (Direktori)';

  @override
  String get flagGangCompetition => 'Lomba Gang & Hadiah Wargi Pangaktifna';

  @override
  String get flagNightWatchNews => 'Ronda Wargi & Warta Wargi';

  @override
  String get flagCommitteeAppreciation =>
      'Apresiasi Pangurus (Wargi ka Pangurus)';

  @override
  String get dialogAddGuardTitle => 'Tambih satpam';

  @override
  String get dialogCreateSpecialDuesTitle => 'Damel iuran tambahan';

  @override
  String get dialogDuesPeriodTitle => 'Panjangkeun masa laku iuran';

  @override
  String get dialogRegistrationRejectedTitle => 'Pendaftaran ditolak';

  @override
  String get adminAuditLogTitle => 'Log Audit Pangurus';

  @override
  String get dialogNotYouCheckInTitle => 'Sanes Anjeun anu lebet shift?';

  @override
  String get cashAdvanceShortTitle => 'Kasbon';

  @override
  String get dialogAddVehicleTitle => 'Tambih kandaraan bumi';

  @override
  String get dialogDeleteAccountTitle => 'Hapus akun & data pribadi?';

  @override
  String get registerHouseTitle => 'Daftarkeun bumi Anjeun';

  @override
  String get waitingApprovalTitle => 'Ngantosan persetujuan';

  @override
  String get fieldOpeningAccount => 'Rekening';

  @override
  String get fieldOpeningAmount => 'Saldo (Rp)';

  @override
  String get hintOpeningAmount => 'Conto: 2500000';

  @override
  String get openingEstimatedTitle => 'Masih perkiraan';

  @override
  String get fieldLinkTitle => 'Judul';

  @override
  String get fieldEmergencyContactName => 'Nami kontak darurat';

  @override
  String get fieldEmergencyContactPhone => 'Nomer kontak darurat';

  @override
  String get profileWaReminderTitle => 'Panginget iuran ngalangkungan WhatsApp';

  @override
  String get profileWaReminderSubtitle => 'Dikintun sateuacan jatuh tempo.';

  @override
  String get profileCompletionTitle => 'Lengkepan data diri';

  @override
  String get removeReasonLabel => 'Alesan';

  @override
  String get rejectReasonLabel => 'Alesan ditolak';

  @override
  String get rotateCodeDialogTitle => 'Gentos kode komplek?';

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
    return 'Nembe $count bulan tagihan anu medal; bulan saterasna teu acan tiasa dibayar ti payun.';
  }

  @override
  String payMonthsPending(String months) {
    return '$months nuju dipariksa bendahara.';
  }

  @override
  String get payBankLabel => 'Rekening tujuan komplek';

  @override
  String get payExactNominalLabel => 'Transfer persis nominal ieu';

  @override
  String get payCopyBtn => 'Salin';

  @override
  String payAccountCopied(String bank) {
    return 'Nomer rekening $bank parantos disalin.';
  }

  @override
  String get payCopyAccountTooltip => 'Salin nomer rekening';

  @override
  String payCopied(String amount) {
    return 'Nominal $amount parantos disalin.';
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
    return 'Parantos dipotong saldo titipan $amount';
  }

  @override
  String get payProofTitle => 'Bukti transfer & nominal';

  @override
  String get payNeedsAction => 'Peryogi tindakan anjeun';

  @override
  String get payGalleryBtn => 'Galeri';

  @override
  String get payCameraBtn => 'Kaméra';

  @override
  String get payManyBtn => 'Seueur';

  @override
  String payManyCount(int count) {
    return '+ ($count/10)';
  }

  @override
  String get payScanning => 'Nuju maca téks bukti transfer...';

  @override
  String get payNoProofYet => 'Teu acan aya bukti transfer, toél Galeri/Kaméra';

  @override
  String get payProofAttached => 'Bukti parantos dilampirkeun';

  @override
  String get payProofView => 'Tingali';

  @override
  String get payOcrUnread =>
      'Nominal teu acan kabaca otomatis, eusian jumlah di handap';

  @override
  String payOcrDetails(String amount, String date, String ref, String status) {
    return '$amount · $date · Ref $ref · $status';
  }

  @override
  String get payOcrStatusSucceeded => 'Hasil';

  @override
  String get payOcrStatusInProgress => 'Nuju diprosés';

  @override
  String get payOcrStatusFailed => 'Gagal';

  @override
  String get payOcrStatusManual => 'Peryogi dipariksa manual';

  @override
  String get payDateUnread => 'Tanggal teu kabaca';

  @override
  String get payRemoveProof => 'Hapus bukti';

  @override
  String get payRescanOcr => 'Pindai deui';

  @override
  String payProofLabel(String house) {
    return 'Bukti transfer $house';
  }

  @override
  String payProofAmountSubtitle(String amount) {
    return 'Jumlah $amount';
  }

  @override
  String get payAmountLabel => 'Jumlah anu ditransfer *';

  @override
  String payMinAmount(String amount) {
    return 'Min. $amount';
  }

  @override
  String get payNoteHint =>
      'Catetan (opsional, conto parantos kalebet kabersihan)';

  @override
  String get paySubmitBtn => 'Kintun bukti bayar';

  @override
  String payHintNoProofNoAmount(String amount) {
    return 'Lampirkeun bukti transfer sareng eusian jumlah sahenteuna $amount.';
  }

  @override
  String get payHintNoProof =>
      'Lampirkeun heula bukti transfer (Galeri atanapi Kaméra).';

  @override
  String get payHintOcrFailed =>
      'Struk nunjukkeun transfer GAGAL. Lampirkeun bukti transfer anu hasil.';

  @override
  String get payHintBatchMissing => 'Eusian heula nominal dina unggal struk.';

  @override
  String payHintBatchBelowMin(String amount) {
    return 'Total sadaya struk sahenteuna $amount saluyu sareng total tagihan.';
  }

  @override
  String payHintBelowMin(String amount) {
    return 'Jumlah transfer sahenteuna $amount saluyu sareng total tagihan. Transfer langkung ti sakali? Anggo \"Seueur\".';
  }

  @override
  String get payWarnReused =>
      'Poto bukti ieu kantos dikintun. Pastikeun sanés struk lami; bendahara bakal mariksa.';

  @override
  String get payWarnInProgress =>
      'Struk statusna \"Nuju diprosés\". Pastikeun transfer parantos hasil sateuacan ngintun.';

  @override
  String payWarnOcrMismatch(String amount) {
    return 'Nominal dina struk ($amount) béda sareng anu anjeun eusian. Bendahara bakal nyocogkeun manual.';
  }

  @override
  String payWarnNoUniqueCode(String code) {
    return 'Tanpa kode unik +Rp$code, bendahara nyocogkeun transfer sacara manual janten verifikasi tiasa langkung lami.';
  }

  @override
  String payWarnDateFuture(String date) {
    return 'Tanggal struk ($date) aya di mangsa payun. Pastikeun potona leres; bendahara bakal mariksa.';
  }

  @override
  String payWarnDateOld(String date, String month) {
    return 'Tanggal struk ($date) tebih sateuacan tagihan $month. Pastikeun sanés struk lami; bendahara bakal mariksa.';
  }

  @override
  String payWarnOtherAccount(String account) {
    return 'Struk sigana ka rekening $account, sanés rekening anu dipilih.';
  }

  @override
  String paySwitchAccountBtn(String account) {
    return 'Pilih $account';
  }

  @override
  String payOverpaid(String amount) {
    return 'Kaleuwihan $amount lebet kana saldo titipan bumi saatos diverifikasi.';
  }

  @override
  String get payOverpayTitle => 'Jumlah transfer jauh di luhur tagihan';

  @override
  String payOverpayBody(String amount, String bill) {
    return 'Anjeun ngeusian $amount, ari tagihanna $bill. Upami leres, kaleuwihanana lebet kana saldo titipan bumi saatos diverifikasi bendahara.';
  }

  @override
  String get payOverpayFix => 'Lereskeun jumlah';

  @override
  String get payOverpayConfirm => 'Leres';

  @override
  String get paySubmitted =>
      'Bukti parantos dikintun! Tagihan ngantosan verifikasi.';

  @override
  String get paySubmittedOffline =>
      'Bukti disimpen di HP sareng bakal dikintun otomatis nalika online.';

  @override
  String get payNoAccount =>
      'Rekening tujuan transfer teu acan dieusian pangurus. Samentawis iuran dibayar tunai ka pangurus sareng dicatet dina aplikasi.';

  @override
  String get payNothingDue => 'Teu aya tagihan anu kedah dibayar ayeuna.';

  @override
  String payNothingDuePending(String note) {
    return 'Teu aya tagihan sanés anu kedah dibayar. $note';
  }

  @override
  String payCoveredByCredit(String months, String amount) {
    return 'Tagihan $months parantos katutup ku saldo titipan bumi ($amount). Teu kedah transfer.';
  }

  @override
  String payBatchTotal(int count) {
    return 'Jumlah anu ditransfer ($count struk)';
  }

  @override
  String payBatchMinMet(String amount) {
    return 'Min. $amount parantos kacumponan';
  }

  @override
  String payBatchShort(String amount) {
    return 'Kirang $amount tina tagihan';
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
  String get payBatchOcrUnread => 'Nominal teu kabaca · eusian manual';

  @override
  String get payBatchRemove => 'Hapus struk';

  @override
  String payDuplicatesSkipped(int count) {
    return '$count poto duplikat dilangkungan otomatis.';
  }

  @override
  String get unsyncedQueueLogoutTitle => 'Aya data teu acan kakirim';

  @override
  String unsyncedQueueLogoutBody(int count) {
    return 'Masih aya $count data offline anu teu acan kakirim ka server. Data éta tetep disimpen dina HP ieu sarta kakirim otomatis nalika anjeun lebet deui nganggo akun anu sami. Akun séjén teu tiasa ningali atanapi ngirimna. Upami teu lebet deui dina 30 dinten, data éta dihapus.';
  }

  @override
  String get unsyncedQueueLogoutConfirm => 'Tetep kaluar';

  @override
  String get fieldHouseWatchSelectHouse => 'Pilih bumi';

  @override
  String get fieldHouseWatchEmergencyContactOptional =>
      'Kontak darurat (opsional)';

  @override
  String get hintHouseWatchEmergencyContact =>
      'Conto: 0812xxxx atanapi kulawargi di blok gigireun';

  @override
  String get fieldHouseWatchNotesOptional => 'Catetan kanggo satpam (opsional)';

  @override
  String get hintHouseWatchNotes =>
      'Conto: lampu téras otomatis hurung, konci dititipkeun ka baraya';

  @override
  String get fieldGuardPinOptional =>
      'PIN 6 angka (opsional — kosongkeun kanggo acak otomatis)';

  @override
  String get hintGuardPinExample => 'Conto: 739204';

  @override
  String get fieldGuardNewPinSixDigits => 'PIN énggal 6 angka';

  @override
  String get adminAddGuardTitle => 'Tambah satpam';

  @override
  String get adminPosQrTitle => 'Damel QR HP Pos';

  @override
  String get adminPublishScheduleTitle => 'Terbitkeun jadwal shift';

  @override
  String get cancelRegistrationBtn => 'Batalkeun pendaptaran';

  @override
  String get cancelRegistrationConfirmTitle => 'Batalkeun pendaptaran bumi?';

  @override
  String get cancelRegistrationConfirmBody =>
      'Pangajuan bumi anjeun bakal dibatalkeun supados tiasa daptar ka komplek sanés atanapi ngamimitian deui.';

  @override
  String get cancelRegistrationConfirmAction => 'Muhun, batalkeun';

  @override
  String get cancellingRegistrationLabel => 'Ngabatalkeun...';

  @override
  String get editShortLabel => 'Robah';

  @override
  String get addShortLabel => 'Tambih';

  @override
  String registeredVehiclesCount(int count) {
    return 'Kandaraan kadaptar ($count)';
  }

  @override
  String get uniqueCodeLabel => 'Kode unik';

  @override
  String pointsOutOfMax(int points, int max) {
    return '$points / $max poin';
  }

  @override
  String get fieldVehicleType => 'Jenis kandaraan';

  @override
  String get vehicleTypeCar => 'Mobil';

  @override
  String get vehicleTypeMotorcycle => 'Motor';

  @override
  String get fieldVehicleBrandModel => 'Merek / modél';

  @override
  String get hintVehicleBrandModel => 'Conto: Avanza, Beat';

  @override
  String get dialogRemoveVehicleTitle => 'Hapus kandaraan?';

  @override
  String dialogRemoveVehicleBody(String plate, String model) {
    return 'Hapus $plate ($model) tina daptar kandaraan bumi anjeun?';
  }

  @override
  String get vehicleRemovedSuccess => 'Kandaraan kahapus.';

  @override
  String get saveShortLabel => 'Simpen';

  @override
  String get deleteShortLabel => 'Hapus';

  @override
  String get caTitle => 'Aksés pangurus';

  @override
  String get caInfo =>
      'Sadaya pangurus tiasa ngatur sadaya fitur. Pengeluaran ageung tetep peryogi persetujuan pangurus kadua, sareng teu aya nu nyatujuan pamayaran bumina nyalira.';

  @override
  String get caCanManage => 'Tiasa ngatur sadaya fitur';

  @override
  String get caReadOnly => 'Maca wungkul';

  @override
  String get caYou => 'Anjeun';

  @override
  String get caAuditorToggle => 'Pamariksa kas ngiring ngatur';

  @override
  String get caAuditorToggleHelp =>
      'Upami pareum, pamariksa kas ngan ukur tiasa ningali sareng nandaan pamariksaan laporan.';

  @override
  String get caAuditorOn => 'Pamariksa kas ayeuna tiasa ngatur sadaya fitur.';

  @override
  String get caAuditorOff => 'Pamariksa kas deui maca wungkul.';

  @override
  String get caRemoveAction => 'Eureunkeun';

  @override
  String caRemoveTitle(String name) {
    return 'Eureunkeun $name?';
  }

  @override
  String caRemoveBody(String name) {
    return 'Usulan ieu kedah disatujuan pangurus sanes dina 7 dinten. Saatos disatujuan, aksés pangurus $name langsung eureun.';
  }

  @override
  String get caReasonLabel => 'Alesan';

  @override
  String get caReasonHint => 'Conto: teu aktif tilu bulan';

  @override
  String get caReasonTooShort => 'Serat alesan sahenteuna 5 hurup.';

  @override
  String get caSendProposal => 'Kirim usulan';

  @override
  String get caProposalSent =>
      'Usulan dikirim. Ngantosan persetujuan pangurus sanes.';

  @override
  String get caResignAction => 'Mundur ti pangurus';

  @override
  String get caResignTitle => 'Mundur ti pangurus?';

  @override
  String get caResignBody =>
      'Aksés pangurus anjeun eureun dinten ieu. Data anu parantos dicatet tetep disimpen.';

  @override
  String get caResignConfirm => 'Leres, mundur';

  @override
  String get caResignDone => 'Anjeun parantos mundur ti pangurus.';

  @override
  String get caPendingTitle => 'Usulan ngantosan persetujuan';

  @override
  String caPendingItem(String requester, String target, String reason) {
    return '$requester ngusulkeun ngeureunkeun $target: $reason';
  }

  @override
  String get caApprove => 'Satujuan';

  @override
  String get caCancelProposal => 'Bolaykeun';

  @override
  String get caApproved => 'Pangeureunan disatujuan.';

  @override
  String get caCancelled => 'Usulan dibolaykeun.';

  @override
  String get caDemoOnly =>
      'Dina mode demo, pangeureunan sareng mundur henteu dijalankeun.';

  @override
  String get caLoadFailed => 'Daptar pangurus teu acan tiasa dimuat.';

  @override
  String get caRetry => 'Cobian deui';

  @override
  String caApprovalProgress(int count, int required) {
    return 'Parantos $count tina $required persetujuan.';
  }

  @override
  String caEffectiveAt(String time) {
    return 'Berlaku $time iwal dibolaykeun ku ketua.';
  }

  @override
  String get caApprovalRecorded => 'Persetujuan anjeun parantos dicatet.';

  @override
  String get caKeepRoleAction => 'Bolaykeun ku alesan';

  @override
  String get caKeepRoleTitle => 'Bolaykeun pangeureunan anjeun?';

  @override
  String get caKeepRoleBody =>
      'Tulis alesanana. Alesan ieu dikirim ka sadaya warga.';

  @override
  String get caKeepRoleSend => 'Bolaykeun pangeureunan';

  @override
  String get hwResultSafe => 'Aman';

  @override
  String get hwResultIssue => 'Aya nu aneh';

  @override
  String get hwIssueNoteLabel => 'Naon nu aneh?';

  @override
  String get hwIssueNoteHint => 'Conto: panto gigir muka';

  @override
  String get hwIssueNoteTooShort => 'Serat naon nu aneh, sahenteuna 5 hurup.';

  @override
  String get hwPhotoOptional => 'Poto kaayaan bumi (tiasa dilangkungan)';

  @override
  String get hwSaveCheck => 'Simpen cek';

  @override
  String hwSavedSafe(String house) {
    return 'Bumi $house kacatet aman.';
  }

  @override
  String hwSavedIssue(String house) {
    return 'Kaayaan aneh di bumi $house kacatet. Pangeusi sareng pangurus parantos dibéjaan.';
  }

  @override
  String get hwContactTitle => 'Kontak darurat';

  @override
  String hwContactBody(String contact) {
    return 'Hubungi $contact upami peryogi pangeusi.';
  }

  @override
  String get hwContactEmpty =>
      'Pangeusi teu ngantunkeun kontak darurat. Hubungi pangurus.';

  @override
  String get hwContactFailed =>
      'Kontak darurat teu acan tiasa dibuka. Hubungi pangurus.';

  @override
  String hwLastIssue(String note) {
    return 'Kaayaan aneh pamungkas: $note';
  }

  @override
  String get pdTitle => 'HP Pos nu kapasang';

  @override
  String get pdLimitNote => 'Pangseueurna 5 HP Pos aktif per komplek.';

  @override
  String get pdEmpty => 'Teu acan aya HP Pos nu kapasang.';

  @override
  String get pdActive => 'Aktif';

  @override
  String get pdRevoked => 'Dicabut';

  @override
  String pdLastSeen(String when) {
    return 'Pamungkas aktif $when';
  }

  @override
  String pdPairedBy(String name) {
    return 'Dipasang ku $name';
  }

  @override
  String get pdRename => 'Ganti nami';

  @override
  String get pdRevoke => 'Cabut';

  @override
  String pdRevokeTitle(String label) {
    return 'Cabut $label?';
  }

  @override
  String get pdRevokeBody =>
      'HP ieu langsung kaluar tina mode Pos. Upami bade dianggo deui, pasang deui ku QR énggal.';

  @override
  String get pdRenameLabel => 'Nami HP Pos';

  @override
  String get pdRenameHint => 'Conto: Pos Gerbang Kalér';

  @override
  String get pdLabelInvalid => 'Nami HP Pos 2 dugi ka 40 hurup.';

  @override
  String get pdSave => 'Simpen';

  @override
  String get pdRenamed => 'Nami HP Pos disimpen.';

  @override
  String get pdRevokedDone => 'HP Pos dicabut.';

  @override
  String get pdDemoOnly => 'Dina mode demo, daptar HP Pos teu aya.';

  @override
  String get pdLoadFailed => 'Daptar HP Pos teu acan tiasa dimuat.';

  @override
  String get cwDraftRestored => 'Eusian anjeun anu tadi parantos dipulihkeun.';

  @override
  String get cwStartOver => 'Mimitian ti awal';

  @override
  String get cashAmountReceivedLabel => 'Nominal anu ditampi';

  @override
  String get cashReceiverLabel => 'Anu nampi artos';

  @override
  String get cashNotesOptionalLabel => 'Catetan (opsional)';

  @override
  String get voidReasonLabel => 'Alesan ngabatalkeun';

  @override
  String get hintBankCsvExample => 'Conto: 200012;TRSF CR BUDI A12';

  @override
  String get hintSpecialDuesName => 'Conto: Ngalereskeun jalan gang';

  @override
  String get hoTitle => 'Serah tarima jabatan';

  @override
  String get hoInfo =>
      'Pasrahkeun jabatan ka warga sanés. Panerus narima heula, teras saldo dipindahkeun sareng dicocogkeun samemeh jabatan pindah.';

  @override
  String get hoDemoNote =>
      'Mode demo: panerus narima sareng saldo dipindahkeun ngan di aplikasi saleresna.';

  @override
  String hoHandOverRole(String role) {
    return 'Pasrahkeun $role';
  }

  @override
  String get hoEmpty => 'Teu acan aya serah tarima.';

  @override
  String get hoLoadFailed => 'Serah tarima teu acan tiasa dimuat.';

  @override
  String get hoPickInfo =>
      'Pilih warga panerus. Anjeunna kedah narima dina 7 dinten.';

  @override
  String get hoSearchHint => 'Milarian nami atanapi bumi';

  @override
  String get hoNoCandidates => 'Teu aya warga anu tiasa dipilih.';

  @override
  String get hoAuditorConflict =>
      'Pangurus pangelola teu tiasa janten pamariksa kas';

  @override
  String get hoWillEndAuditor => 'Jabatan pamariksa kasna réngsé upami narima';

  @override
  String get hoNoteLabel => 'Catetan kanggo panerus (tiasa kosong)';

  @override
  String get hoSend => 'Kirim pamundut';

  @override
  String hoSent(String name) {
    return 'Pamundut dikirim ka $name. Lumaku 7 dinten.';
  }

  @override
  String get hoOfferHeader => 'Tawaran jabatan pangurus';

  @override
  String hoOfferTitle(String from, String role) {
    return '$from hoyong masrahkeun jabatan $role ka anjeun.';
  }

  @override
  String hoFromTo(String role, String from, String to) {
    return '$role: $from ka $to';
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
    return 'Lumaku dugi ka $date';
  }

  @override
  String get hoReportTitle => 'Laporan serah tarima';

  @override
  String hoReportBalance(String amount) {
    return 'Saldo di aplikasi: $amount';
  }

  @override
  String hoReportPendingPayments(int count) {
    return '$count pamayaran warga teu acan diverifikasi';
  }

  @override
  String hoReportPendingExpenses(int count) {
    return '$count pengeluaran ngantosan persetujuan';
  }

  @override
  String hoReportCashAdvances(int count) {
    return '$count kasbon teu acan réngsé';
  }

  @override
  String hoReportComplaints(int count) {
    return '$count keluhan anu ditugaskeun masih kabuka';
  }

  @override
  String hoReportArrears(int count) {
    return '$count bumi nunggak';
  }

  @override
  String get hoAccept => 'Tampi';

  @override
  String get hoReject => 'Tolak';

  @override
  String get hoRejectTitle => 'Tolak tawaran jabatan?';

  @override
  String get hoReasonLabel => 'Alesan (tiasa kosong)';

  @override
  String get hoAccepted =>
      'Anjeun narima. Salajengna saldo dipindahkeun sareng dicocogkeun.';

  @override
  String get hoAcceptedDone => 'Jabatan parantos pindah ka anjeun.';

  @override
  String get hoRejected => 'Tawaran ditolak.';

  @override
  String get hoCancel => 'Batalkeun';

  @override
  String get hoCancelTitle => 'Batalkeun serah tarima?';

  @override
  String get hoCancelled => 'Serah tarima dibatalkeun.';

  @override
  String get hoAddAccount => 'Daptarkeun rekening panarima';

  @override
  String get hoBankName => 'Nami bank';

  @override
  String get hoAccountNumber => 'Nomer rekening';

  @override
  String get hoHolderName => 'Nami nu gaduh rekening';

  @override
  String get hoAccountAdded => 'Rekening panarima kacatet.';

  @override
  String get hoNeedsAccount =>
      'Panerus kedah ngadaptarkeun rekening panarima samemeh saldo bank dipindahkeun.';

  @override
  String hoLineApp(String label, String amount) {
    return '$label: saldo aplikasi $amount';
  }

  @override
  String hoLineRecorded(String amount) {
    return 'Dicatet dipindahkeun $amount';
  }

  @override
  String hoLineConfirmed(String amount) {
    return 'Ditampi panerus $amount';
  }

  @override
  String hoLineVariance(String amount) {
    return 'Bentenna $amount';
  }

  @override
  String get hoRecordTransfer => 'Catet pamindahan';

  @override
  String hoRecordTitle(String label) {
    return 'Pindahkeun saldo $label';
  }

  @override
  String get hoCashInfo =>
      'Kas tunai dipasrahkeun langsung. Poto berita acara itungan kas.';

  @override
  String get hoBankInfo =>
      'Transfer ka rekening panerus, teras poto bukti transferna.';

  @override
  String get hoToAccount => 'Ka rekening panerus';

  @override
  String get hoAmountLabel => 'Jumlah dipindahkeun (Rp)';

  @override
  String hoAmountMax(String amount) {
    return 'Paling seueur $amount';
  }

  @override
  String get hoProofTitle => 'Poto bukti';

  @override
  String get hoRecorded => 'Pamindahan dicatet. Ngantosan konfirmasi panerus.';

  @override
  String get hoConfirm => 'Konfirmasi ditampi';

  @override
  String hoConfirmTitle(String label) {
    return 'Sabaraha anu anjeun tampi di $label?';
  }

  @override
  String get hoReceivedLabel => 'Jumlah ditampi (Rp)';

  @override
  String get hoReceivedHelp =>
      'Eusian saluyu sareng mutasi rekening atanapi artos anu anjeun itung.';

  @override
  String get hoConfirmed => 'Saldo dikonfirmasi.';

  @override
  String get hoExplain => 'Jelaskeun bentenna';

  @override
  String get hoExplainTitle => 'Jelaskeun bentenna saldo';

  @override
  String get hoExplainLabel => 'Katerangan';

  @override
  String get hoExplained => 'Katerangan disimpen.';

  @override
  String get hoMinFive => 'Sahenteuna 5 hurup';

  @override
  String get hoSave => 'Simpen';

  @override
  String get hoComplete => 'Réngsékeun serah tarima';

  @override
  String hoCompleteBody(String role, String name) {
    return 'Jabatan $role sareng rekeningna pindah ka $name. Aksés pangurus lami kanggo jabatan ieu réngsé.';
  }

  @override
  String get hoCompleted => 'Serah tarima réngsé.';

  @override
  String get hoStatusWaitingSuccessor => 'Ngantosan panerus';

  @override
  String get hoStatusRejected => 'Ditolak';

  @override
  String get hoStatusAccepted => 'Ditampi';

  @override
  String get hoStatusWaitingBalance => 'Mindahkeun saldo';

  @override
  String get hoStatusWaitingConfirm => 'Konfirmasi saldo';

  @override
  String get hoStatusWaitingExplanation => 'Bentenna kedah dijelaskeun';

  @override
  String get hoStatusReady => 'Siap diréngsékeun';

  @override
  String get hoStatusDone => 'Réngsé';

  @override
  String get hoStatusDoneForced => 'Réngsé paksa';

  @override
  String get hoStatusCancelled => 'Dibatalkeun';

  @override
  String get hoStatusExpired => 'Kadaluwarsa';

  @override
  String get invitePhoneLabel => 'Nomer WhatsApp calon pangurus';

  @override
  String get invitePhoneHint => '0812 3456 7890';

  @override
  String get inviteApprovalNote =>
      'Link lumaku 10 menit sarta ngan ukur bisa dipake sakali. Saparantos jalmana muka link, anjeun tinggal mencet Satujuan.';

  @override
  String get invitePhoneRequired =>
      'Nomer WhatsApp teu acan leres. Conto: 0812 3456 7890.';

  @override
  String get inviteSendWhatsApp => 'Kirim ngaliwatan WhatsApp';

  @override
  String inviteSentTo(String phone, String time) {
    return 'Link parantos dikirim ka $phone. Lumaku dugi ka tabuh $time.';
  }

  @override
  String get inviteExpiredResend =>
      'Link parantos langkung ti 10 menit. Kirim deui upami jalmana teu acan sempet muka.';

  @override
  String get inviteResend => 'Kirim deui';

  @override
  String get inviteOtherNumber => 'Ondang nomer sanes';

  @override
  String get joinRequestsTitle => 'Ngantosan persetujuan anjeun';

  @override
  String get joinRequestsHint =>
      'Satujuan ngan upami anjeun wawuh ka jalma ieu. Saacan disatujuan, anjeunna teu acan gaduh aksés pangurus.';

  @override
  String joinRequestWants(String name, String role) {
    return '$name hoyong janten $role';
  }

  @override
  String get joinRequestApprove => 'Satujuan';

  @override
  String get joinRequestReject => 'Tolak';

  @override
  String joinRequestApproved(String name) {
    return '$name ayeuna janten pangurus.';
  }

  @override
  String joinRequestRejected(String name) {
    return 'Paménta $name ditolak.';
  }

  @override
  String get joinWaitingTitle => 'Ngantosan persetujuan';

  @override
  String get joinWaitingBody =>
      'Pangurus anu ngondang parantos dibéjaan. Saparantos disatujuan, anjeun tiasa langsung lebet janten pangurus.';

  @override
  String get joinWaitingCheck => 'Muat deui & pariksa status';

  @override
  String get joinWaitingStill =>
      'Teu acan disatujuan. Cobian deui sakedap deui.';

  @override
  String get inviteCopiedPasteWa => 'Parantos disalin. Tempelkeun di WhatsApp.';

  @override
  String get bankChangeListTitle => 'Parobahan rekening';

  @override
  String bankChangeRequestedBy(String name) {
    return 'Diajukeun ku $name';
  }

  @override
  String get bankChangeWaitingOther =>
      'Ngantosan persetujuan pangurus inti sanés.';

  @override
  String bankChangeEffectiveAt(String time) {
    return 'Lumaku ti $time.';
  }

  @override
  String get bankChangeApprove => 'Satujuan';

  @override
  String get bankChangeReject => 'Tolak';

  @override
  String get bankChangeCancel => 'Batalkeun';

  @override
  String get bankChangeSavedPending =>
      'Parobahan rekening dikirim. Rekening heubeul tetep dipaké nepi ka pangurus inti sanés nyatujuan, teras aya waktu antosan 24 jam.';

  @override
  String get bankChangeSavedApproved =>
      'Rekening anyar lumaku 24 jam deui. Sadaya warga parantos dibéjaan.';

  @override
  String get bankChangeApproved =>
      'Disatujuan. Rekening anyar lumaku 24 jam deui sarta sadaya warga dibéjaan.';

  @override
  String get bankChangeRejected => 'Parobahan rekening ditolak.';

  @override
  String get bankChangeCancelled => 'Parobahan rekening dibatalkeun.';

  @override
  String get posWaitingApprovalTitle => 'Ngantosan persetujuan pengurus';

  @override
  String get posWaitingApprovalBody =>
      'Pénta pengurus mencét \"Setujui HP ini\" dina layar QR-na.';

  @override
  String get posPairingRejected =>
      'Pengurus nolak HP ieu. Pénta QR anyar upami ieu leres HP pos.';

  @override
  String get posPairingTimedOut =>
      'Waktos persetujuan béak. Pindai QR anyar ti HP pengurus.';

  @override
  String get posQrPrivacyHint => 'Ulah némbongkeun QR di payuneun batur.';

  @override
  String get posScannedTitle => 'Aya HP nu mindai QR ieu';

  @override
  String posScannedBody(String label, String time) {
    return '$label, dipindai jam $time. Setujui ngan upami HP éta aya di payuneun anjeun.';
  }

  @override
  String get posApproveButton => 'Setujui HP ieu';

  @override
  String get posRejectButton => 'Tolak';

  @override
  String get posApprovedMessage =>
      'HP pos parantos aktip. Satpam tiasa lebet shift tina HP éta.';

  @override
  String get posRejectedMessage => 'HP éta ditolak sareng teu tiasa dianggo.';

  @override
  String get posQrExpiredMessage => 'QR parantos teu laku. Damel QR anyar.';

  @override
  String get joinWaitingGuardBody =>
      'Pengurus parantos dibéjaan. Saatos HP ieu dikonfirmasi, anjeun tiasa langsung lebet shift.';

  @override
  String get guardLinkRequestsTitle => 'HP satpam ngantosan konfirmasi';

  @override
  String get guardLinkRequestsHint =>
      'Konfirmasi ngan upami anjeun yakin ieu HP satpam éta.';

  @override
  String guardLinkRequestWho(String name) {
    return '$name muka link satpam';
  }

  @override
  String get guardLinkConfirm => 'Leres, ieu HP-na';

  @override
  String get guardLinkReject => 'Sanés';

  @override
  String guardLinkConfirmed(String name) {
    return 'HP $name parantos dikonfirmasi.';
  }

  @override
  String guardLinkRejected(String name) {
    return 'Link $name dibatalkeun. Damel link anyar upami peryogi.';
  }

  @override
  String get guardNewLinkButton => 'Link anyar';

  @override
  String guardNewLinkTitle(String name) {
    return 'Link anyar kanggo $name';
  }

  @override
  String get guardLinkScanHint =>
      'Langkung saé link ieu dibuka langsung dina HP satpam, ulah dikirim ngaliwatan grup. Laku 24 jam, sareng pengurus kedah konfirmasi HP-na.';

  @override
  String guardShareLinkTo(String name) {
    return 'Kirim link ka WA $name';
  }

  @override
  String guardLinkMessage(String name, String link) {
    return 'Halo $name, ieu tautan lebet Jaga Komplek kanggo anjeun. Pasang aplikasina teras buka tautan ieu kanggo ngadamel PIN nyalira: $link (laku 24 jam).';
  }

  @override
  String get guardLinkNeedsConnection =>
      'Peryogi internét kanggo ngadamel link anyar. Cobian deui upami aya sinyal.';

  @override
  String get financeApprovalsTitle => 'Peryogi persetujuan pengurus';

  @override
  String get financeApprovalsHint =>
      'Robahan ieu nembe lumaku saparantos disatujuan pengurus sanés.';

  @override
  String financeApprovalFrom(String name) {
    return 'Diajukeun ku $name';
  }

  @override
  String get financeApprovalWaitingOther =>
      'Ngantosan persetujuan pengurus sanés';

  @override
  String financeApprovalWriteoff(String amount) {
    return 'Pupus ogé tagihan lami bumi ieu ($amount)';
  }

  @override
  String get financeApprovalApprove => 'Satujuan';

  @override
  String get financeApprovalReject => 'Tolak';

  @override
  String get financeApprovalApproved => 'Disatujuan. Robahan parantos lumaku.';

  @override
  String get financeApprovalRejected => 'Pamundut ditolak.';

  @override
  String get duplicateProofTitle => 'Bukti mirip bukti lami';

  @override
  String get duplicateProofHint =>
      'Cocogkeun sareng mutasi rekening. Upami leres transfer anu bénten, serat alesanana teras satujuan.';

  @override
  String get duplicateProofViewOld => 'Tingali bukti lami';

  @override
  String duplicateProofOldTitle(String house) {
    return 'Bukti lami · Bumi $house';
  }

  @override
  String get duplicateProofReasonLabel => 'Alesan tetep disatujuan';

  @override
  String get duplicateProofApprove => 'Tetep satujuan';

  @override
  String get payRevisionLimitHint =>
      'Bukti kanggo bulan ieu parantos ditolak 3 kali. Pénta pangurus muka deui supados tiasa ngirim deui.';

  @override
  String payRevisionSenders(String names) {
    return 'Bukti saméméhna dikirim ku $names.';
  }

  @override
  String get payRevisionAskReset => 'Pénta dibuka';

  @override
  String get payRevisionAskSent =>
      'Paménta parantos dikirim. Pangurus badé mariksa heula.';

  @override
  String get payRevisionAskPending =>
      'Paménta parantos dikirim saméméhna. Antosan pangurus nya.';

  @override
  String get payRevisionAskOffline =>
      'Hubungi bendahara atanapi ketua pikeun muka watesna.';

  @override
  String regEmailLine(String email) {
    return 'Akun Google: $email';
  }

  @override
  String regAttemptCount(int count) {
    return 'Akun ieu parantos daptar $count kali dina 30 dinten.';
  }

  @override
  String get regOwnerConflictWarning =>
      'Bumi ieu parantos gaduh nu gaduh kadaptar, sareng nu gaduhna parantos dibéjaan. Pastikeun heula jalmana leres. Persetujuan peryogi dua pangurus.';

  @override
  String get qrScanTitle => 'Scan QR pos';

  @override
  String get qrScanHint =>
      'Arahkeun kaméra ka stiker QR di pos. Upami HP nyuhunkeun idin kaméra, pilih Izinkan.';

  @override
  String get qrScanTypeCode => 'Ketik kode';

  @override
  String get qrScanCameraError =>
      'Kaméra teu tiasa dibuka. Idinan kaméra dina setélan HP, atanapi ketik kode di handapeun QR.';

  @override
  String get qrManualTitle => 'Ketik kode di handapeun QR';

  @override
  String get qrManualHint => 'Conto: 3FA9-0C1B';

  @override
  String get qrManualInvalid =>
      'Kode eusina 8 hurup atanapi angka, sami sareng dina stiker.';

  @override
  String get qrManualUse => 'Anggo kode';

  @override
  String patrolQrNeeded(String name) {
    return 'Scan stiker QR di $name heula, teras candak poto.';
  }

  @override
  String get patrolQrScanButton => 'Scan QR pos';

  @override
  String patrolQrReady(String name) {
    return 'QR $name kabaca. Mangga candak poto.';
  }

  @override
  String patrolQrCodeReady(String name) {
    return 'Kode $name dicatet. Mangga candak poto.';
  }

  @override
  String get patrolQrUnknown =>
      'QR teu dikenal. Cobi scan deui atanapi ketik kode di handapeun QR.';

  @override
  String get patrolQrOtherComplex => 'QR ieu sanés kanggo pos di komplek ieu.';

  @override
  String get patrolQrRescan => 'Scan deui';

  @override
  String get flagQrCheckpoint => 'Wajib scan QR di pos patroli';

  @override
  String get flagQrCheckpointHint =>
      'Satpam scan stiker QR di unggal pos saacan poto. Tempel stikerna heula.';

  @override
  String get qrStickersButton => 'Tingali QR pos kanggo dicitak';

  @override
  String get qrStickersTitle => 'QR pos patroli';

  @override
  String get qrStickersIntro =>
      'Citak atanapi poto layar unggal QR, teras tempel di posna. Kode di handapeun QR dianggo upami kaméra satpam teu tiasa maca stiker.';

  @override
  String get qrStickersEmpty => 'Teu acan aya pos patroli. Tambihan pos heula.';

  @override
  String qrStickersBackupCode(String code) {
    return 'Kode cadangan: $code';
  }

  @override
  String get qrStickersLoadError =>
      'QR pos teu acan tiasa dimuat. Cék internét teras cobi deui.';

  @override
  String get qrStickersDemo =>
      'Ieu conto. QR asli muncul saparantos komplek nyambung ka server.';

  @override
  String get qrTurnOnTitle => 'Wajibkeun scan QR?';

  @override
  String get qrTurnOnBody =>
      'Saparantos dihurungkeun, satpam teu tiasa poto patroli di pos tanpa scan QR. Pastikeun stiker QR parantos ditempel di sadaya pos.';

  @override
  String get qrTurnOnConfirm => 'Hurungkeun';

  @override
  String get qrTurnOnSeeStickers => 'Tingali QR heula';

  @override
  String guardPinConfirmTitle(String name) {
    return 'PIN $name';
  }

  @override
  String get guardPinConfirmBody =>
      'Ketik PIN satpam ieu. Dina HP Pos, PIN mastikeun pangajuan sareng ngeureunkeun shift ngan dilakukeun ku satpam éta nyalira.';

  @override
  String get guardPinConfirmAction => 'Teraskeun';

  @override
  String joinRequestsLoadFailed(String message) {
    return 'Aya nu nungguan persetujuan, tapi daptarna teu acan tiasa dimuat. $message';
  }

  @override
  String get joinRequestsRetry => 'Muat deui';

  @override
  String joinRequestHouseConflict(String text) {
    return 'Perhatosan: $text Hiji bumi ngan ukur hiji pengurus.';
  }

  @override
  String get houseHasCommitteeTitle => 'Bumi ieu parantos gaduh pengurus';

  @override
  String get houseHasCommitteeOk => 'Ngartos';

  @override
  String inviteRowWaiting(String name) {
    return '$name muka link. Ngantosan persetujuan pangurus.';
  }

  @override
  String inviteRowJoined(String name) {
    return 'Parantos gabung: $name';
  }

  @override
  String get inviteRowRejected => 'Ditolak';

  @override
  String get inviteRowExpired => 'Teu diputuskeun 24 jam, pamundut ditutup';

  @override
  String get inviteRowCancelled => 'Dibolaykeun ku jalmana';

  @override
  String get joinWaitingAuto => 'Layar ieu mariksa nyalira unggal 10 detik.';

  @override
  String get joinCancelRequest => 'Bolaykeun pamundut';

  @override
  String get joinCancelConfirmTitle => 'Bolaykeun pamundut?';

  @override
  String get joinCancelConfirmBody =>
      'Pengurus moal tiasa nyatujuan pamundut ieu deui. Upami hoyong gabung deui, anjeun peryogi link énggal.';

  @override
  String get joinCancelKeep => 'Tetep nungguan';

  @override
  String get joinCancelConfirm => 'Bolaykeun';

  @override
  String get joinCancelledMessage =>
      'Pamundut anjeun parantos dibolaykeun. Pundut link énggal ka pengurus upami hoyong gabung deui.';

  @override
  String auditModule(String module) {
    String _temp0 = intl.Intl.selectLogic(module, {
      'houses': 'Imah',
      'payments': 'Pamayaran',
      'transactions': 'Kas',
      'finance': 'Kauangan',
      'billing': 'Tagihan',
      'committee': 'Pangurus',
      'pengurus': 'Pangurus',
      'approvals': 'Persetujuan',
      'privacy': 'Privasi',
      'privasi': 'Privasi',
      'satpam': 'Satpam',
      'guards': 'Satpam',
      'payroll': 'Gajih',
      'schedule': 'Jadwal',
      'schedules': 'Jadwal',
      'patrol': 'Patroli',
      'setup': 'Setélan',
      'config': 'Setélan',
      'vehicles': 'Kandaraan',
      'pos_devices': 'HP Pos',
      'complaints': 'Keluhan',
      'announcements': 'Wawaran',
      'house_watch': 'Titip imah',
      'house_watches': 'Titip imah',
      'residents': 'Warga',
      'ratings': 'Peunteun',
      'emergency': 'Darurat',
      'links': 'Tautan',
      'other': 'Lianna',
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
      'full_name': 'Ngaran',
      'name': 'Ngaran',
      'note': 'Catetan',
      'reason': 'Alesan',
      'description': 'Katerangan',
      'category': 'Kategori',
      'tx_type': 'Jenis',
      'tx_date': 'Tanggal',
      'heir_process': 'Prosés warisan',
      'agreement_note': 'Catetan kasapukan',
      'is_active': 'Aktip',
      'expires_at': 'Lumaku dugi ka',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String auditValue(String value) {
    String _temp0 = intl.Intl.selectLogic(value, {
      'occupied': 'Dicicingan',
      'rented': 'Disewa',
      'vacant': 'Kosong',
      'pending': 'Ngantosan',
      'approved': 'Disatujuan',
      'rejected': 'Ditolak',
      'verified': 'Parantos dipariksa',
      'paid': 'Lunas',
      'cancelled': 'Dibolaykeun',
      'income': 'Asup',
      'expense': 'Kaluar',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String auditRawAction(String op) {
    String _temp0 = intl.Intl.selectLogic(op, {
      'INSERT': 'Nambahan data',
      'UPDATE': 'Ngarobah data',
      'DELETE': 'Mupus data',
      'other': 'Ngarobah data',
    });
    return '$_temp0';
  }

  @override
  String auditHouseEdited(String address) {
    return 'Ngarobah data imah $address';
  }

  @override
  String auditHouseMoved(String from, String to) {
    return 'Ngarobah data imah $from → $to';
  }

  @override
  String get auditYes => 'Muhun';

  @override
  String get auditNo => 'Henteu';

  @override
  String get auditEmpty => 'Teu acan aya catetan parobahan.';

  @override
  String get sharedHousesTitle => 'Hiji imah dipaké ku dua pangurus';

  @override
  String get sharedHousesHint =>
      'Hiji imah ngan meunang hiji pangurus. Imah di handap kacatet saméméh aturan éta aya. Pilih saha nu tetep, teras gentos imah atanapi réngsékeun jabatan pangurus nu séjén. Teu aya data nu dihapus otomatis.';

  @override
  String sharedHousesRow(String house, String names) {
    return 'Imah $house: $names';
  }

  @override
  String get sharedHousesOpenCommittee => 'Buka daptar pangurus';

  @override
  String joinInvitedPhoneNote(String phone) {
    return 'Nomer WhatsApp tina uleman: $phone';
  }

  @override
  String get inviteSheetTitle => 'Ajak pangurus';

  @override
  String get inviteSheetSubtitle =>
      'Pilih jabatan, teras damel link kanggo dibagikeun. Saatos anjeunna muka link, anjeun kantun mencét Setujui.';

  @override
  String get inviteHistoryTitle => 'Riwayat uleman';

  @override
  String inviteRowWaitingOpen(String time) {
    return 'Ngantosan dibuka · lumaku dugi ka $time';
  }

  @override
  String get inviteRowRevoked => 'Dibolaykeun ku pangurus';

  @override
  String get inviteRowLinkExpired => 'Kadaluwarsa (ngaliwatan wates 10 menit)';

  @override
  String get inviteRevokeAction => 'Bolaykeun';

  @override
  String inviteTimestampWib(String date, String time) {
    return 'Didamel $date · $time';
  }

  @override
  String inviteRowBadge(String status) {
    String _temp0 = intl.Intl.selectLogic(status, {
      'active': 'Aktip',
      'pending': 'Peryogi satuju',
      'joined': 'Gabung',
      'rejected': 'Ditolak',
      'cancelled': 'Dibolaykeun',
      'revoked': 'Dicabut',
      'expired': 'Kadaluwarsa',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String inviteWarnPositionHeld(String role, String holders) {
    return '$role parantos dicepeng ku $holders. Damel link énggal mung upami leres-leres peryogi jalmi kadua.';
  }

  @override
  String inviteWarnActiveLink(String role, String code) {
    return 'Masih aya link $role anu teu acan dibuka ($code). Kirim deui link éta, atanapi bolaykeun heula sateuacan ngadamel anu énggal.';
  }

  @override
  String inviteCreateLinkBtn(String role) {
    return 'Damel link $role';
  }

  @override
  String inviteLinkActiveUntil(String time) {
    return 'Link aktip dugi ka $time sareng mung tiasa dianggo ku hiji jalmi.';
  }

  @override
  String get inviteExpiredMakeNew =>
      'Link parantos langkung ti 10 menit. Damel link énggal supados masih tiasa dibuka.';

  @override
  String get inviteCopyLinkBtn => 'Salin link';

  @override
  String get inviteShareLinkBtn => 'Bagikeun';

  @override
  String get inviteLinkCopied => 'Link uleman disalin.';

  @override
  String get inviteMakeAnotherBtn => 'Pilih jabatan séjén';

  @override
  String get inviteRenewLinkBtn => 'Damel link énggal';

  @override
  String joinApprovedSuccess(String role) {
    return 'Wilujeng! Anjeun resmi gabung salaku $role.';
  }

  @override
  String get setupCommitteeGuide =>
      'Cara gampil:\n1. Pilih jabatan (misalna Bendahara).\n2. Toél tombol Damel link.\n3. Salin atanapi bagikeun link ka jalmina.';

  @override
  String get setupCommitteeHint =>
      'Toél \"Damel link\" di luhur kanggo neraskeun ka léngkah salajengna.';

  @override
  String get joinApprovedReadyTitle => 'Paménta anjeun tos disatujuan';

  @override
  String get joinApprovedEnterBtn => 'Muat deui & lebet';

  @override
  String appVersionLabel(String version) {
    return 'Vérsi $version';
  }

  @override
  String get cpRecordBtn => 'Catet pamayaran';

  @override
  String get cpQuickEntryBtn => 'Catet Transfer / Tunai Warga';

  @override
  String get cpSheetTitle => 'Catet Pamayaran Warga';

  @override
  String cpSheetTitleHouse(String house) {
    return 'Catet Pamayaran · Bumi $house';
  }

  @override
  String get cpMethodLabel => 'Cara pamayaran';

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
      'Teu acan aya rékening bank aktip. Tambihkeun rékening di menu Keuangan heula atanapi pilih cara Tunai.';

  @override
  String get cpCashRegisterMissing => 'Akun Kas Tunai teu kapendak.';

  @override
  String cpCashDestinationInfo(String account, String balance) {
    return 'Lebet ka $account (saldo $balance)';
  }

  @override
  String cpCreditBanner(String house, String amount) {
    return 'Bumi $house gaduh saldo krédit aktip $amount.';
  }

  @override
  String cpMonthsHeader(String count) {
    return 'Sasih tagihan ($count dipilih)';
  }

  @override
  String cpSelectAllMonths(String count) {
    return 'Pilih sadayana ($count)';
  }

  @override
  String get cpSelectOneMonth => 'Pilih 1 sasih';

  @override
  String cpNoUnpaidBillsHouse(String house) {
    return 'Sadaya tagihan anu terbit kanggo Bumi $house parantos lunas atanapi bébas iuran.';
  }

  @override
  String cpSelectedMonthsTotal(String count) {
    return 'Total $count sasih dipilih';
  }

  @override
  String get cpArrearsBadge => 'Tunggakan';

  @override
  String get cpAutoMaterializeHint =>
      'Tagihan sasih ieu badé diterbitkeun otomatis';

  @override
  String get cpTransferAmountLabel => 'Nominal transfer katampi';

  @override
  String cpMutationDateBtn(String date) {
    return 'Kaping mutasi / transfer: $date (WIB)';
  }

  @override
  String cpCashDateBtn(String date) {
    return 'Kaping katampi: $date (WIB)';
  }

  @override
  String get cpBookClosedHint =>
      'Buku kas sasih éta parantos ditutup. Pilih kaping dina sasih anu masih kabuka teras serat kaping aslina dina catetan.';

  @override
  String get cpProofPhotoTitle => 'Poto bukti transfer (tina WhatsApp)';

  @override
  String cpProofPhotoSubtitle(String house) {
    return 'Disarankeun. Otomatis dikomprés < 1 MB sareng disimpen ka arsip Bumi $house.';
  }

  @override
  String get cpBankRefLabel => 'Nomer référénsi mutasi bank';

  @override
  String get cpBankRefHint => 'Conto: TRF-BCA-2026121401';

  @override
  String get cpBankRefOptionalHelper =>
      'Opsional upami poto bukti transfer parantos dilampirkeun.';

  @override
  String get cpBankRefRequiredHelper =>
      'Wajib dieusian (min. 3 karakter) upami henteu ngalampirkeun poto bukti.';

  @override
  String get cpKp1Hint =>
      'Lampirkeun poto bukti transfer atanapi eusian nomer référénsi mutasi bank (minimal salah sahiji).';

  @override
  String get cpSenderNameLabel => 'Nami pangirim di rékening / WA (opsional)';

  @override
  String get cpSenderNameHint => 'Conto: Siti (garwa Pa Budi)';

  @override
  String get cpNotesTransferHint => 'Conto: Transfer via WA a.n. garwa';

  @override
  String get cpNotesCashHint => 'Conto: Titip di pos satpam';

  @override
  String cpSubmitWithHouse(String amount, String house) {
    return 'Catet $amount ti Bumi $house';
  }

  @override
  String get cpSubmitGeneric => 'Simpen Pamayaran';

  @override
  String get cpSaveAndNextBtn => 'Simpen & Catet Salajengna';

  @override
  String get cpDoneBtn => 'Réngsé';

  @override
  String get cpOfflineBanner =>
      'Peryogi sambungan internét kanggo nyatet pamayaran warga sareng unggah bukti transfer.';

  @override
  String get cpOfflineShortHint =>
      'Peryogi sambungan internét kanggo nyatet atanapi ngabolaykeun pamayaran.';

  @override
  String cpBatchRecordedBanner(String house, String amount, String count) {
    return 'Kacatet: Bumi $house ($amount) · Total sési ieu: $count bumi.';
  }

  @override
  String get cpCreditPendingSuffix =>
      ' (langkung bayar ngantosan persetujuan pangurus kadua)';

  @override
  String get cpSelfHouseBanner =>
      'Ieu bumi anjeun nyalira (SELF_HOUSE). Nyatet sareng ngabolaykeun pamayaran kedah ku pangurus inti sanés.';

  @override
  String get cpSelfHouseSingleOfficerHint =>
      'Komplék nembé gaduh 1 pangurus inti aktip. Ulem pangurus inti kadua supados pamayaran bumi anjeun tiasa kacatet atanapi divérifikasi.';

  @override
  String get cpInviteSecondOfficerBtn => 'Ulem pangurus inti kadua';

  @override
  String get cpRecent24hTitle => 'Catetan pangurus 24 jam panungtung';

  @override
  String get cpOlderOver24hTitle => 'Catetan pangurus sateuacanna (>24 jam)';

  @override
  String get cpReverseAction => 'Bolaykeun catetan';

  @override
  String get cpRequestReverseOver24hAction =>
      'Ajukeun Pambolayan (Peryogi Persetujuan Pangurus Sanés)';

  @override
  String cpReverseDialogTitle(String house) {
    return 'Bolaykeun catetan $house?';
  }

  @override
  String cpRequestReverseDialogTitle(String house) {
    return 'Ajukeun pambolayan $house?';
  }

  @override
  String get cpOver24hApprovalBadge =>
      'Langkung 24 jam · Peryogi pangurus sanés';

  @override
  String get cpApprovalBadgeReverseOver24h => 'Pambolayan pamayaran >24 jam';

  @override
  String get cpApprovalBadgeOverpayment => 'Langkung bayar';

  @override
  String cpRecordedByWaBadge(String name) {
    return 'Kacatet ku $name · Transfer via WhatsApp';
  }

  @override
  String cpRecordedByCashBadge(String name) {
    return 'Kacatet tunai ku $name';
  }

  @override
  String get cpViewTransferProofBtn => 'Tingali bukti transfer';

  @override
  String cpBankRefPrefix(String ref) {
    return 'Réf. mutasi: $ref';
  }

  @override
  String cpSenderPrefix(String sender) {
    return 'Pangirim: $sender';
  }

  @override
  String cpNotePrefix(String note) {
    return 'Catetan: $note';
  }

  @override
  String cpReversalReasonPrefix(String reason) {
    return 'Alesan pambolayan: $reason';
  }

  @override
  String get cpPartialPaidBadge => 'Bayar sabagian';

  @override
  String get cpAlreadyPaidLabel => 'Parantos dibayar';

  @override
  String get cpRemainingDueLabel => 'Sésa tagihan';

  @override
  String cpPartialPaidSubtitle(String paid) {
    return 'Parantos dibayar $paid · Sésa tagihan teu acan lunas';
  }

  @override
  String cpPartialHouseNote(String remaining) {
    return 'Bayar sabagian · Sésa $remaining';
  }

  @override
  String get cpViewPaymentDetailBtn => 'Tingali rincian pamayaran';

  @override
  String cpRecordedByLabel(String name) {
    return 'Kacatet ku: $name';
  }

  @override
  String cpVerifiedByLabel(String name) {
    return 'Divérifikasi ku: $name';
  }

  @override
  String get logoutConfirmTitle => 'Leres badé kaluar?';

  @override
  String get logoutConfirmBody =>
      'Sadaya sési di HP ieu bakal dihapus: data offline, poto, konci sidik ramo, sareng draf. Anjeun kedah lebet deui.';

  @override
  String get logoutConfirmAction => 'Muhun, kaluar';

  @override
  String get caResignSignOutNote =>
      'Saparantos mundur, Anjeun otomatis kaluar tina aplikasi sareng sadaya sési di HP ieu dihapus.';

  @override
  String get caResignAskTitle => 'Leres badé lirén janten pangurus?';

  @override
  String get caResignCancel => 'Bolay';

  @override
  String get fieldSearchHouseOrResidentHint =>
      'Milarian blok, nomer bumi, atanapi nami warga';

  @override
  String get lmTitle => 'Migrasi & Tunggakan Baheula';

  @override
  String get lmCutoffTitle => 'Bulan mimiti aplikasi';

  @override
  String get lmCutoffSubtitle =>
      'Bulan saacan ieu dicatet salaku tunggakan baheula (pra-aplikasi).';

  @override
  String get lmCutoffExplain =>
      'Pilih bulan kahiji iuran ditagih ngaliwatan aplikasi. Tagihan otomatis nu can dibayar saacan bulan ieu dipupus sangkan teu katagih dua kali.';

  @override
  String get lmStartMonthLabel => 'Bulan mimiti';

  @override
  String lmStartMonthValue(String month) {
    return 'Mimiti ditagih aplikasi: $month';
  }

  @override
  String get lmStartMonthDefault =>
      'Can dipilih: ngagunakeun bulan komplek dijieun.';

  @override
  String lmReviewDeadline(String date) {
    return 'Wates sanggah warga: $date';
  }

  @override
  String get lmReviewNoDeadline =>
      'Warga tiasa nyanggah dugi ka data awal dikonci.';

  @override
  String lmSummary(int houses, int months, String amount) {
    return '$houses bumi · $months bulan · $amount';
  }

  @override
  String get lmNoArrearsYet => 'Teu acan aya tunggakan baheula nu dicatet.';

  @override
  String get lmNoneConfirmed => 'Dikonfirmasi: teu aya tunggakan baheula.';

  @override
  String get lmEditCutoff => 'Atur bulan mimiti';

  @override
  String get lmNoneButton => 'Teu aya tunggakan baheula';

  @override
  String get lmDefaultRateLabel => 'Iuran per bulan baheula (opsional)';

  @override
  String get lmPickDeadline => 'Pilih wates sanggah warga (opsional)';

  @override
  String get lmClearDeadline => 'Pupus wates sanggah';

  @override
  String lmCutoffSaved(String month) {
    return 'Bulan mimiti aplikasi: $month.';
  }

  @override
  String get lmGridTitle => 'Eusian gancang tunggakan';

  @override
  String get lmGridSubtitle =>
      'Toel kotak bulan nu can dibayar. Pencet lila pikeun nominal nu béda.';

  @override
  String get lmRateLabel => 'Nominal per bulan';

  @override
  String get lmSearchHouse => 'Milarian bumi';

  @override
  String get lmPasteWa => 'Tempelkeun daptar ti WhatsApp';

  @override
  String get lmShow12Months => 'Témbongkeun 12 bulan';

  @override
  String get lmShow24Months => 'Témbongkeun 24 bulan';

  @override
  String get lmNoHouses => 'Teu acan aya bumi. Impor bumi ti Excel heula.';

  @override
  String get lmHouse => 'Bumi';

  @override
  String lmDraftSummary(int houses, int months, String amount) {
    return 'Can disimpen: $houses bumi, $months bulan, $amount';
  }

  @override
  String get lmDiscard => 'Piceun parobahan';

  @override
  String get lmSaveGrid => 'Simpen tunggakan';

  @override
  String get lmRateRequired => 'Eusian nominal per bulan heula.';

  @override
  String lmSaved(int count, int deleted) {
    return '$count bulan kasimpen, $deleted dipupus.';
  }

  @override
  String lmSavedWithConflicts(int count, int conflicts) {
    return '$count bulan kasimpen. $conflicts baris dilangkungan kusabab pasea jeung tagihan nu aya.';
  }

  @override
  String lmCellAmountTitle(String month) {
    return 'Nominal $month';
  }

  @override
  String lmPasteHint(String month) {
    return 'Hiji bumi per baris, conto \"B2 ❌ Agu Sep Okt\". Bulan tanpa taun dianggap saacan $month. Bumi nu teu dikenal moal dijieun.';
  }

  @override
  String get lmPasteLabel => 'Rekap ti grup WhatsApp';

  @override
  String get lmPasteCheck => 'Pariksa';

  @override
  String get lmPasteNothing => 'Teu aya baris bumi nu kabaca.';

  @override
  String lmPasteApply(int count) {
    return 'Asupkeun ka grid ($count)';
  }

  @override
  String lmPasteApplied(int count) {
    return '$count bumi diasupkeun ka grid. Pariksa tuluy simpen.';
  }

  @override
  String get lmPasteNoMonths => 'tanpa bulan tunggakan';

  @override
  String lmLineMatched(String house) {
    return 'Cocog: $house';
  }

  @override
  String get lmLineAmbiguous => 'Teu jelas, pilih bumina';

  @override
  String get lmLineUnmatched => 'Bumi teu dikenal';

  @override
  String get lmLineNoMonths => 'Teu aya bulan tunggakan';

  @override
  String lmLineRejected(String months) {
    return 'Lain tunggakan baheula (geus asup aplikasi): $months';
  }

  @override
  String lmLineUnknown(String words) {
    return 'Kecap teu dikenal: $words';
  }

  @override
  String get lmChooseHouse => 'Pilih bumi';

  @override
  String get lmSkip => 'Langkungan baris ieu';

  @override
  String get lmLockSection => 'Konci data awal';

  @override
  String get lmLockHint =>
      'Sanggeus dikonci, koreksi tunggakan baheula butuh persetujuan pengurus kadua.';

  @override
  String get lmLockedHint =>
      'Data awal parantos dikonci. Koreksi ngaliwatan rincian bumi.';

  @override
  String get lmLockedPill => 'Dikonci';

  @override
  String get lmLockAction => 'Konci data awal';

  @override
  String get lmLockTitle => 'Konci data awal ayeuna?';

  @override
  String get lmLockBody =>
      'Bulan mimiti teu tiasa dirobih deui, waktos sanggah warga ditutup, sareng koreksi salajengna butuh pengurus kadua.';

  @override
  String get lmLocked => 'Data awal dikonci.';

  @override
  String lmLockBlocked(int count) {
    return 'Masih aya $count sanggahan warga nu can dijawab.';
  }

  @override
  String get lmSaveFirst => 'Simpen atanapi piceun parobahan grid heula.';

  @override
  String get lmDisputeTitle => 'Sanggahan data awal';

  @override
  String get lmDisputeSubtitle =>
      'Disatujuan hartosna bulan éta dianggap lunas saacan aplikasi, tanpa nambihan kas.';

  @override
  String get lmDisputeEmpty => 'Teu aya sanggahan nu ngantosan.';

  @override
  String lmDisputeLine(String house, String month, String amount) {
    return 'Bumi $house · $month · $amount';
  }

  @override
  String get lmDisputeOwnHouse =>
      'Bumi anjeun nyalira: menta pengurus séjén nu mutuskeun.';

  @override
  String get lmApproveExempt => 'Satujuan (bébaskeun)';

  @override
  String get lmReject => 'Tolak';

  @override
  String get lmRejectTitle => 'Tolak sanggahan';

  @override
  String get lmRejectReason => 'Alesan nolak';

  @override
  String get lmDisputeApproved =>
      'Sanggahan disatujuan. Bulan éta kacatet lunas pra-aplikasi.';

  @override
  String get lmDisputeRejected => 'Sanggahan ditolak. Warga nampi alesanana.';

  @override
  String get lmHistoryTitle => 'Riwayat & tunggakan baheula';

  @override
  String get lmHistoryEmpty => 'Teu aya data saacan aplikasi pikeun bumi ieu.';

  @override
  String get lmOpenMigration => 'Atur tunggakan baheula';

  @override
  String get lmExempt => 'Bébaskeun';

  @override
  String get lmAdjust => 'Robih nominal';

  @override
  String get lmDelete => 'Pupus';

  @override
  String lmExemptTitle(String month) {
    return 'Bébaskeun $month?';
  }

  @override
  String lmAdjustTitle(String month) {
    return 'Robih nominal $month';
  }

  @override
  String lmDeleteTitle(String month) {
    return 'Pupus catetan $month?';
  }

  @override
  String get lmReasonLabel => 'Alesan (wajib)';

  @override
  String get lmNeedsSecondOfficer =>
      'Data awal parantos dikonci: parobahan ieu ngantosan persetujuan pengurus kadua.';

  @override
  String get lmAdjustPending =>
      'Usulan dikirim. Ngantosan persetujuan pengurus kadua.';

  @override
  String get lmAdjustDone => 'Catetan tunggakan baheula diénggalan.';

  @override
  String get lmBadgePreApp => 'Pra-aplikasi';

  @override
  String get lmBadgePrepaid => 'Lunas pra-aplikasi';

  @override
  String get lmBadgeLumpsum => 'Tunggakan gelondongan';

  @override
  String get lmBadgeExempt => 'Dibébaskeun';

  @override
  String lmExcelPreview(int houses, int months, int lumpsum, int prepaid) {
    return 'Data baheula dina file: $houses bumi, $months bulan tunggakan, $lumpsum gelondongan, $prepaid bulan lunas tiheula. Milu disimpen nalika impor.';
  }

  @override
  String lmExcelMoreIssues(int count) {
    return '…sareng $count catetan séjénna.';
  }

  @override
  String lmPriorArrearsBadge(int count) {
    return 'Nunggak $count bulan katukang';
  }

  @override
  String get lmRecapButton => 'Salin Rekap WA';

  @override
  String lmRecapTitle(String complex, String month) {
    return 'Rekap iuran $complex per $month';
  }

  @override
  String get lmRecapAllPaid => 'Sadaya bumi parantos lunas. Hatur nuhun 🙏';

  @override
  String get lmRecapCopied =>
      'Rekap disalin. Tempelkeun di grup WhatsApp warga.';

  @override
  String lmPriorArrearsVerify(int count) {
    return 'Masih aya tunggakan $count bulan saacanna';
  }

  @override
  String get lmApprovalBadgeLegacy => 'Koréksi tunggakan heubeul';

  @override
  String lmAllYearsTotal(String amount, int count) {
    return 'Total sadaya tunggakan: $amount ($count bln)';
  }

  @override
  String lmPayArrears(int count) {
    return 'Bayar tunggakan ($count bln)';
  }

  @override
  String get lmDisputeBtn => 'Tos mayar? Sanggah';

  @override
  String lmDisputeDialogTitle(String month) {
    return 'Sanggah tagihan $month';
  }

  @override
  String get lmDisputeDialogBody =>
      'Caritakeun iraha sareng ka saha anjeun mayar. Pangurus bakal nyocogkeun sareng catetan heubeul.';

  @override
  String get lmDisputeReasonLabel => 'Katerangan (wajib)';

  @override
  String get lmDisputeSend => 'Kirim sanggahan';

  @override
  String get lmDisputeSent => 'Sanggahan dikirim. Pangurus bakal mariksa.';

  @override
  String get lmDisputePending => 'Sanggahan anjeun nuju dipariksa pangurus';

  @override
  String lmDisputeRejectedNote(String note) {
    return 'Sanggahan saméméhna ditolak: $note';
  }

  @override
  String homeArrearsTotalNote(int count) {
    return 'Total tunggakan $count bulan';
  }

  @override
  String lmHomePaidButPrior(String month, int count) {
    return '$month lunas · Masih aya $count bln tunggakan saméméhna';
  }

  @override
  String get lmReviewBanner =>
      'Pangurus nyatet tunggakan heubeul kanggo bumi anjeun. Pariksa, teras sanggah upami tos dibayar.';

  @override
  String lmReviewBannerDeadline(String date) {
    return 'Wates sanggah: $date';
  }

  @override
  String get lmReviewBannerAction => 'Pariksa catetan';

  @override
  String lmQuickPayLegacy(int count) {
    return 'Lunasan tunggakan heubeul ($count bln)';
  }

  @override
  String lmQuickPayUntilNow(int count) {
    return 'Sadayana dugi ka bulan ieu ($count bln)';
  }

  @override
  String lmSkipWarning(String months) {
    return 'Masih aya tunggakan nu langkung lami ($months). Saéna dilunasan heula.';
  }

  @override
  String lmSplitInfo(int count) {
    return 'Paling seueur 24 bulan per transfer. Sésa $count bulan tiasa dibayar dina transfer salajengna.';
  }

  @override
  String get lmMatrixTab => 'Matriks Taunan';

  @override
  String get lmMatrixAllBlocks => 'Sadaya blok';

  @override
  String get lmMatrixSearch => 'Milarian nomer bumi';

  @override
  String get lmMatrixEmpty => 'Teu acan aya data kanggo taun ieu.';

  @override
  String get lmMatrixLoadFailed => 'Gagal ngamuat matriks. Cobian deui.';

  @override
  String get lmLegendPaid => 'Lunas';

  @override
  String get lmLegendUnpaid => 'Teu acan mayar';

  @override
  String get lmLegendPartial => 'Kirang mayar';

  @override
  String get lmLegendPending => 'Ngantosan';

  @override
  String get lmLegendExempt => 'Bébas';

  @override
  String get lmLegendNone => 'Teu acan ditagih';

  @override
  String get lmMatrixHint => 'Status iuran unggal bumi, tanpa nominal.';

  @override
  String get lmPasteExample => 'B2 ❌ Agu Sep Okt Des\nC1 ❌ Des';

  @override
  String get lmMatrixThisMonth => 'Bulan ieu';

  @override
  String get reqReject => 'Tolak';

  @override
  String get reqApprove => 'Satujuan';

  @override
  String reqApprovePoints(int points) {
    return 'Satujuan +$points';
  }

  @override
  String reqViewPhotos(int count) {
    return 'Tingali poto ($count)';
  }

  @override
  String get reqViewProof => 'Tingali bukti';

  @override
  String get reqKeepDeduction => 'Tetep dipotong';

  @override
  String get reqAcceptDispute => 'Tarima sanggahan';

  @override
  String get reqRecheckProof => 'Pariksa deui buktina';

  @override
  String get reqAssignStandIn => 'Tunjuk gaganti';

  @override
  String get reqApproveCashAdvance => 'Satujuan kasbon';

  @override
  String reqCommitteeAnswer(String note) {
    return 'Waleran pangurus: $note';
  }

  @override
  String get paymentDisputeBtn => 'Sanggah panolakan';

  @override
  String get paperLogbookBtn => 'Catet tina buku kertas';

  @override
  String get showOlderRoundsBtn => 'Tembongkeun ronde saméméhna';

  @override
  String get coordinatorRatingLabel => 'Peunteun koordinator';

  @override
  String get closeBookMonthLabel => 'Bulan anu ditutup';

  @override
  String get markPaidBtn => 'Catet bayar';

  @override
  String get securityComplaintCommitteeOnly =>
      'Keluhan kaamanan ditutup ku pangurus. Bejakeun hasilna ka pangurus.';

  @override
  String get moneyDuplicateTitle => 'Catetan anu sarua geus aya';

  @override
  String moneyDuplicateBody(
    String amount,
    String date,
    String description,
    String name,
  ) {
    return '$amount tanggal $date geus dicatet ku $name: $description.\n\nCatet deui ngan mun ieu memang duit anu béda.';
  }

  @override
  String get moneyDuplicateConfirm => 'Tetep catet';

  @override
  String get apTitle => 'Titik absen satpam';

  @override
  String get apIntro =>
      'Satpam ngan bisa asup shift lamun aya di titik ieu. Meunang dikosongkeun; lamun geus aya hiji titik, aturanana langsung wajib.';

  @override
  String get apDemoOnly => 'Dina mode demo, titik absen can bisa diatur.';

  @override
  String get apOffline => 'Can nyambung ka server. Buka deui mun aya internet.';

  @override
  String get apDefaultName => 'Pos Satpam';

  @override
  String get apNameRequired =>
      'Eusi heula ngaran titik, contona Pos Satpam Hareup.';

  @override
  String get apNameTaken => 'Ngaran titik ieu geus aya. Paké ngaran séjén.';

  @override
  String get apReadingLocation => 'Maca lokasi...';

  @override
  String get apSaving => 'Nyimpen...';

  @override
  String apSaved(String name) {
    return 'Titik $name kasimpen. Lumaku pikeun absen saterusna.';
  }

  @override
  String get apStateOff => 'Can diatur';

  @override
  String get apStateOn => 'Aktip jeung wajib';

  @override
  String get apStateOffHint =>
      'Satpam bisa asup shift tanpa pariksa titik lokasi.';

  @override
  String get apStateOnHint =>
      'Satpam cukup aya di salah sahiji titik ieu nalika mencét Mulai shift.';

  @override
  String apWithin(int meters) {
    return 'Absen dina jarak $meters m';
  }

  @override
  String apSavedBy(String name, String time) {
    return 'Disimpen $name, $time';
  }

  @override
  String apYouInside(String distance) {
    return 'Anjeun $distance ti titik ieu, di jero jarak absen';
  }

  @override
  String apYouOutside(String distance) {
    return 'Anjeun $distance ti titik ieu, di luar jarak absen';
  }

  @override
  String get apTestHere => 'Coba pariksa jarak ti tempat kuring';

  @override
  String get apEdit => 'Robah';

  @override
  String get apDelete => 'Hapus';

  @override
  String apDeleteTitle(String name) {
    return 'Hapus titik $name?';
  }

  @override
  String apDeleteBody(String name) {
    return 'Satpam moal bisa absen deui di $name. Titik séjén tetep wajib.';
  }

  @override
  String apDeleted(String name) {
    return 'Titik $name dihapus.';
  }

  @override
  String get apTurnOffTitle => 'Pareuman aturan titik absen?';

  @override
  String apTurnOffBody(String name) {
    return '$name titik panungtungan. Sanggeus dihapus, satpam bisa asup shift tanpa pariksa lokasi. Pangurus séjén dibéjaan.';
  }

  @override
  String get apTurnOff => 'Pareuman';

  @override
  String get apTurnedOff => 'Aturan titik absen dipareuman.';

  @override
  String get apUseCheckpointTitle => 'Paké lokasi titik patroli?';

  @override
  String apUseCheckpointBody(String checkpoint, String name) {
    return 'Lokasi titik patroli $checkpoint dipaké pikeun titik absen $name.';
  }

  @override
  String get apUse => 'Paké';

  @override
  String get apMaxPoints =>
      'Geus 5 titik, pangréana. Hapus salah sahiji pikeun nambah.';

  @override
  String apEditHeading(String name) {
    return 'Robah $name';
  }

  @override
  String get apAddFirstHeading => 'Atur titik absen';

  @override
  String get apAddMoreHeading => 'Tambah titik séjén';

  @override
  String get apNameLabel => 'Ngaran titik';

  @override
  String get apNameHint => 'Contona Pos Satpam Hareup';

  @override
  String get apRadiusLabel => 'Sabaraha deukeut satpam kudu aya?';

  @override
  String apRadiusChip(int meters) {
    return '$meters m';
  }

  @override
  String apRadiusRecommended(int meters) {
    return '$meters m (disarankeun)';
  }

  @override
  String get apRadiusHint =>
      'GPS HP bisa ngésér 5 nepi ka 30 m. Paké 100 m mun pos hateupna beton atawa di antara wangunan luhur.';

  @override
  String get apSaveHere => 'Simpen lokasi kuring jadi titik absen';

  @override
  String get apSaveHereHint =>
      'Nangtung di pos satpam tuluy pencét tombol ieu. Sanggeus kasimpen, satpam wajib absen di titik ieu.';

  @override
  String get apSaveEdit => 'Simpen parobahan';

  @override
  String get apMoveHere => 'Pindahkeun titik ka lokasi kuring';

  @override
  String get apCancelEdit => 'Batal ngarobah';

  @override
  String get apFromCheckpoint =>
      'Teu di pos? Paké lokasi titik patroli nu geus kasimpen:';

  @override
  String get apHistory => 'Riwayat lokasi absen';

  @override
  String get apHistoryHint => '30 percobaan panungtungan, kaasup nu ditolak.';

  @override
  String get apHistoryEmpty => 'Can aya absen nu dipariksa lokasina.';

  @override
  String get apLogOk => 'Di titik absen';

  @override
  String get apLogPermit => 'Ku idin pangurus';

  @override
  String get apLogFake => 'Ditolak: lokasi palsu';

  @override
  String get apLogOutside => 'Ditolak: di luar titik';

  @override
  String get apLogInaccurate => 'Ditolak: GPS kurang tepat';

  @override
  String get apLogOldApp => 'Ditolak: aplikasi vérsi heubeul';

  @override
  String get apLogNoLocation => 'Lokasi teu kabaca';

  @override
  String apLogDistance(String distance, String point) {
    return '$distance ti $point';
  }

  @override
  String apLogPermitBy(String name, String reason) {
    return 'Diidinan $name. Alesan: $reason';
  }

  @override
  String get apPermitCardTitle => 'Satpam ménta idin absen di luar titik';

  @override
  String get apPermitCardHint =>
      'Telepon heula sangkan yakin satpam memang di pos. Idin lumaku 30 menit jeung ngan sakali.';

  @override
  String apPermitReason(String reason) {
    return 'Alesan: $reason';
  }

  @override
  String get apPermitAllow => 'Idinan sakali';

  @override
  String get apPermitOwn =>
      'Ieu paménta anjeun sorangan. Pangurus séjén nu mutuskeun.';

  @override
  String apPermitApproved(String name) {
    return '$name diidinan absen sakali.';
  }

  @override
  String apPermitRejected(String name) {
    return 'Paménta $name ditolak.';
  }

  @override
  String get apGuardTitle => 'Absen kudu di titik ieu';

  @override
  String apGuardPoint(String name, int meters) {
    return '$name, dina jarak $meters m';
  }

  @override
  String apGuardInside(String distance, String name) {
    return '$distance ti $name, siap absen';
  }

  @override
  String get apGuardApproximate =>
      'Idin lokasi HP ieu kénéh \"Perkiraan\". Buka setélan aplikasi, pilih Idin tuluy Lokasi, jeung hurungkeun \"Gunakan lokasi akurat\".';

  @override
  String get apGuardPermitOk => 'Pangurus ngidinan. Pencét Mulai shift';

  @override
  String apGuardPermitOkUntil(String time) {
    return 'Diidinan nepi ka $time. Pencét Mulai shift';
  }

  @override
  String get apGuardPermitWaiting =>
      'Ngadagoan idin pangurus. Layar ieu ngamuat ulang sorangan.';

  @override
  String get apGuardPermitRefresh => 'Pariksa idin';

  @override
  String get apGuardPermitRejected => 'Idin saméméhna ditolak pangurus.';

  @override
  String get apGuardPermitExpired => 'Idin saméméhna geus kaliwat waktu.';

  @override
  String get apGuardCheck => 'Pariksa jarak kuring';

  @override
  String get apGuardCheckAgain => 'Pariksa lokasi deui';

  @override
  String get apGuardOpenSettings => 'Buka setélan HP';

  @override
  String get apGuardAskPermit => 'Ménta idin pangurus';

  @override
  String get apGuardAskTitle => 'Ménta idin absen';

  @override
  String get apGuardAskBody =>
      'Pangurus ningali alesan jeung jarak anjeun ti titik absen. Idin ngan pikeun shift ieu.';

  @override
  String get apGuardAskReason => 'Alesan, contona GPS HP ruksak';

  @override
  String get apGuardAskSend => 'Kirim ka pangurus';

  @override
  String get apStartShift => 'Mulai shift';

  @override
  String get apStartingShift => 'Mariksa lokasi jeung absen...';

  @override
  String get apGuardPermitAfterTry =>
      'Mun GPS tetep gagal di pos, pencét heula Mulai shift. Sanggeus éta tombol Ménta idin pangurus muncul di dieu.';

  @override
  String get selfiePickNameFirst =>
      'Pilih heula ngaran Anjeun, kakara nyokot selfie.';

  @override
  String get selfieNoFace =>
      'Beungeut teu katingali dina foto. Cokot deui: nyanghareup kaméra, néangan tempat caang, laan masker.';

  @override
  String get selfieUseAnyway => 'Tetep paké foto ieu';

  @override
  String get selfieUseAnywayHint => 'Pangurus bakal dipénta mariksa foto ieu.';

  @override
  String get selfieFlaggedNote =>
      'Beungeut teu kabaca. Pangurus bakal mariksa foto ieu.';

  @override
  String clockWrongNote(String time) {
    return 'Jam HP ieu teu pas. Absen tetep maké jam server: $time.';
  }

  @override
  String get selfieRecentTitle => 'Selfie absen panungtung';

  @override
  String get selfieRecentHint =>
      'Toél foto pikeun ngagedéan. Jam di handapna nyaéta jam server nalika absen ditarima.';

  @override
  String get apRulesTitle => 'Aturan absen satpam';

  @override
  String get apRulesHint =>
      'Mun aya masalah, pareuman salah sahiji sangkan satpam tetep bisa absen. Titik jeung riwayat teu leungit.';

  @override
  String get apRulePoint => 'Wajib di titik absen';

  @override
  String get apRulePointHint => 'Pareum: lokasi teu dipariksa pisan.';

  @override
  String get apRuleSelfie => 'Pariksa kaaslian selfie';

  @override
  String get apRuleSelfieHint =>
      'Pareum: selfie tetep wajib, tapi tanpa pariksa beungeut jeung foto heubeul.';

  @override
  String apRuleOffTitle(String rule) {
    return 'Pareuman \"$rule\"?';
  }

  @override
  String get apRuleOffBody =>
      'Langsung lumaku pikeun absen saterusna. Pangurus séjén dibéjaan. Hurungkeun deui sanggeus masalahna réngsé.';

  @override
  String apRuleTurnedOn(String rule) {
    return '\"$rule\" hurung.';
  }

  @override
  String apRuleTurnedOff(String rule) {
    return '\"$rule\" pareum.';
  }

  @override
  String get apStatePaused => 'Dipareuman';

  @override
  String get apStatePausedHint =>
      'Titik kasimpen, tapi satpam bisa asup shift tanpa pariksa lokasi.';

  @override
  String get termsTitle => 'Sarat pamakéan';

  @override
  String get termsIntro =>
      'Saméméh ngirim, satujuan heula aturan ieu. Kiriman anjeun tiasa ditingali warga séjén di komplék.';

  @override
  String get termsRulePornography =>
      'Dilarang ngirim pornografi, buligir, atawa kekerasan, kaasup dina poto.';

  @override
  String get termsRuleHate =>
      'Dilarang ngahina, ngancam, nipu, atawa nyebarkeun kabencian.';

  @override
  String get termsRulePrivacy =>
      'Dilarang nyebarkeun data pribadi batur tanpa idin.';

  @override
  String get termsConsequence =>
      'Pangurus tiasa nolak poto, nyumputkeun kiriman, sareng ngawatesan pangirim anu ngalanggar.';

  @override
  String get termsReadFull => 'Baca sarat lengkepna';

  @override
  String get termsAccept => 'Abdi satuju';

  @override
  String get termsLinkCopied =>
      'Browser teu kabuka. Alamat sarat pamakéan parantos disalin.';

  @override
  String get photoAwaitingReview => 'Poto ngantosan moderasi pangurus';

  @override
  String get photoOwnPending =>
      'Poto anjeun ngantosan moderasi pangurus. Warga séjén can tiasa ningali.';

  @override
  String get photoOwnRejected =>
      'Poto ditolak pangurus sareng teu ditingalikeun. Keluhanna tetep diprosés.';

  @override
  String get complaintHiddenNote =>
      'Keluhan ieu teu ditingalikeun ka warga séjén. Pangurus tetep tiasa ningali.';

  @override
  String get complaintPhotoFormNote =>
      'Warga séjén nembé tiasa ningali poto saatos dipariksa pangurus. Poto pornografi atawa kekerasan dilarang.';

  @override
  String get photoReviewHint =>
      'Poto ieu can katingali ku warga séjén. Pariksa heula eusina.';

  @override
  String photoReviewFilter(int count) {
    return 'Poto kedah dipariksa ($count)';
  }

  @override
  String get photoApproveBtn => 'Tingalikeun poto';

  @override
  String get photoRejectBtn => 'Tolak poto';

  @override
  String get photoRejectBody =>
      'Poto dileupaskeun tina keluhan sareng teu tiasa dibalikkeun. Keluhanna tetep aya, sareng pangirim dibéjaan.';

  @override
  String get photoShown => 'Poto ayeuna katingali ku warga.';

  @override
  String get photoRejected => 'Poto ditolak. Keluhanna tetep aya.';

  @override
  String get reportOrBlock => 'Laporkeun atawa blokir';

  @override
  String get reportComplaintContent => 'Laporkeun keluhan ieu';

  @override
  String get reportAuthor => 'Laporkeun pangirim';

  @override
  String get reportAnnouncement => 'Laporkeun pengumuman';

  @override
  String get reportDialogIntro =>
      'Pilih alesanna. Pangurus bakal mariksa, sareng nami anjeun teu ditingalikeun.';

  @override
  String get reportReasonPornography => 'Pornografi';

  @override
  String get reportReasonViolence => 'Kekerasan';

  @override
  String get reportReasonHate => 'Hinaan atawa kabencian';

  @override
  String get reportReasonScam => 'Panipuan';

  @override
  String get reportReasonPersonalData => 'Data pribadi';

  @override
  String get reportReasonOther => 'Lianna';

  @override
  String get reportNoteLabel => 'Katerangan (opsional)';

  @override
  String get reportSend => 'Kirim laporan';

  @override
  String get reportSent => 'Laporan parantos dikirim ka pangurus. Hatur nuhun.';

  @override
  String get blockAuthor => 'Blokir pangirim';

  @override
  String blockAuthorBody(String house) {
    return 'Keluhan ti $house moal katingali deui ku anjeun. Pangirim teu dibéjaan, sareng blokir tiasa dibuka deui di Profil.';
  }

  @override
  String get blockConfirm => 'Blokir';

  @override
  String get blockDone => 'Pangirim diblokir.';

  @override
  String get blockedUsersTitle => 'Warga anu diblokir';

  @override
  String get blockedUsersEmpty => 'Teu acan aya anu diblokir.';

  @override
  String get unblock => 'Buka blokir';

  @override
  String reportsPanelTitle(int count) {
    return 'Kiriman anu dilaporkeun ($count)';
  }

  @override
  String get reportsLoadFailed => 'Daptar laporan can tiasa dimuat.';

  @override
  String get reportedComplaint => 'Keluhan';

  @override
  String get reportedAuthor => 'Pangirim keluhan';

  @override
  String get reportedAnnouncement => 'Pengumuman';

  @override
  String reportNoteFromResident(String note) {
    return 'Katerangan palapor: $note';
  }

  @override
  String get reportHideComplaint => 'Sumputkeun keluhan';

  @override
  String get reportHideComplaintBody =>
      'Keluhan moal katingali deui ku warga séjén. Pangurus, satpam, sareng pangirim tetep tiasa ningali, sareng pangirim dibéjaan.';

  @override
  String get reportRestrictAuthor => 'Watesan pangirim';

  @override
  String get reportRestrictAuthorBody =>
      'Sadaya keluhan nganggo nami ti pangirim ieu disumputkeun ti warga séjén, kaasup anu énggal salami 30 dinten. Pangurus tetep nampi keluhanna, sareng pangirim dibéjaan.';

  @override
  String get reportDeleteAnnouncement => 'Pupus pengumuman';

  @override
  String get reportDeleteAnnouncementBody =>
      'Pengumuman dipupus kanggo sadaya warga sareng teu tiasa dibalikkeun. Nu nyieunna dibéjaan.';

  @override
  String get reportDismiss => 'Antep laporan';

  @override
  String get reportDecided => 'Laporan réngsé diprosés.';

  @override
  String get complaintRestoreBtn => 'Tingalikeun deui ka warga';

  @override
  String get complaintRestored =>
      'Keluhan katingali deui ku warga. Watesan pangirimna dicabut.';

  @override
  String get announcementHomeTitle => 'Pengumuman';

  @override
  String get announcementSeeAll => 'Tingali sadaya';

  @override
  String announcementMoreUnread(int count) {
    return '$count deui can dibaca';
  }

  @override
  String get announcementImportant => 'Penting';

  @override
  String get announcementAudienceAll => 'Sadaya warga';

  @override
  String announcementAudienceBlocks(String blocks) {
    return 'Blok $blocks';
  }

  @override
  String get announcementRecipients => 'Nu nampi';

  @override
  String get announcementAddTime => 'Tambah waktos acara';

  @override
  String get announcementRemoveTime => 'Hapus waktos acara';

  @override
  String get announcementTimeHint =>
      'Eusian ngan upami aya acarana. Saatos waktosna liwat, pengumuman moal muncul deui di beranda warga.';

  @override
  String get announcementEventPassed => 'Atos liwat';

  @override
  String announcementPublishedTo(String audience) {
    return 'Pengumuman parantos diterbitkeun. Nu nampi: $audience.';
  }

  @override
  String get announcementEditTitle => 'Robih pengumuman';

  @override
  String get announcementNotifyAgain => 'Béjaan deui warga';

  @override
  String get announcementNotifyAgainHint =>
      'Pengumuman janten Anyar deui sareng bewara dikirim deui ka HP warga. Ulah dihurungkeun upami ngan ngoméan saeutik.';

  @override
  String get announcementEdited => 'Parobahan parantos disimpen.';

  @override
  String get announcementEditedNotified =>
      'Parobahan parantos disimpen sareng warga parantos dibéjaan deui.';

  @override
  String get announcementEditedNoPush =>
      'Parobahan parantos disimpen, nanging bewara teu dikirim margi dinten ieu parantos aya 5 pengumuman atanapi acarana parantos liwat.';

  @override
  String get announcementEditNeedsApproval =>
      'Eusina aya link atanapi nomer. Parobahan ieu muncul ka warga saatos disatujuan pengurus séjén.';

  @override
  String announcementDeleteBody(String title) {
    return '\"$title\" ical tina beranda sadaya warga sareng teu tiasa dibalikkeun.';
  }

  @override
  String get announcementDeleted => 'Pengumuman parantos dipupus.';

  @override
  String get valFillHouseNumber => 'Eusian nomer bumi';

  @override
  String get regMemberQuestion => 'Anjeun di bumi ieu salaku';

  @override
  String get regOccupantQuestion => 'Saha anu ngeusian bumi ieu?';

  @override
  String get regOccupantOwner => 'Nu gaduh/kulawarga';

  @override
  String get regOccupantTenant => 'Nu nyewa';

  @override
  String get regPushPrompt =>
      'Hurungkeun notifikasi supados HP ieu langsung ngawartosan nalika pangurus nampi atanapi nolak pendaptaran Anjeun.';

  @override
  String get regPushActive =>
      'Notifikasi hurung. HP ieu diwartosan nalika pangurus mutuskeun.';

  @override
  String get cjSection => 'Lalampahan laporan';

  @override
  String get cjReported => 'Dilaporkeun';

  @override
  String get cjHandled => 'Digawean';

  @override
  String get cjUpdate => 'Kabar anyar';

  @override
  String get cjDone => 'Rengse';

  @override
  String get cjRejected => 'Ditolak';

  @override
  String get cjReopened => 'Dibuka deui';

  @override
  String get cjNextHandled => 'Ngantosan pangurus nugaskeun patugas.';

  @override
  String get cjNextDone => 'Foto hasilna bakal témbong di dieu.';

  @override
  String get cjUnderMinute => 'kurang ti saménit';

  @override
  String cjBy(String name) {
    return 'ku $name';
  }

  @override
  String cjGuard(String name) {
    return 'Patugas: $name';
  }

  @override
  String cjDoneIn(String duration) {
    return 'Rengse dina $duration';
  }

  @override
  String cjClosedAfter(String duration) {
    return 'Ditutup sanggeus $duration';
  }

  @override
  String cjRunningFor(String duration) {
    return 'Geus lumangsung $duration';
  }

  @override
  String cjLater(String duration) {
    return '$duration saterusna';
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
    return '$count poé';
  }

  @override
  String gdExpected(String name) {
    return 'Kuduna $name';
  }

  @override
  String get gdCallCoordinator => 'Telepon koordinator';

  @override
  String get gdPrevious => 'Saméméhna';

  @override
  String get gdNext => 'Salajengna';

  @override
  String hoursInZone(String zone) {
    return 'Jam dina $zone';
  }

  @override
  String get sosHomeActiveTitle => 'Panggilan darurat masih aktip';

  @override
  String get sosHomeActiveHint => 'Tingali status atawa batalkeun';

  @override
  String get sosHomeFailedTitle => 'Panggilan darurat can kakirim';

  @override
  String get sosHomeFailedHint => 'Buka pikeun nelepon patugas';

  @override
  String get sosClosedBadge => 'Parantos ditutup';

  @override
  String get sosClosedHint =>
      'Masih peryogi bantosan? Telepon di handap, atanapi tahan deui tombol SOS di Beranda.';

  @override
  String get duesNotIssuedShort => 'Teu acan medal';

  @override
  String get duesNotIssuedNote =>
      'Tagihan sasih ieu teu acan dikaluarkeun ku pangurus.';

  @override
  String get duesExemptShort => 'Bebas iuran';

  @override
  String get duesExemptNote => 'Bumi anjeun teu kedah mayar iuran sasih ieu.';

  @override
  String get clWaiting => 'Ngantosan';

  @override
  String clWaitingFor(String duration) {
    return 'Ngantosan ditanganan, tos $duration';
  }

  @override
  String clWorkingFor(String duration) {
    return 'Nuju digarap, tos $duration';
  }

  @override
  String get clBefore => 'Sateuacanna';

  @override
  String get clAfter => 'Saatosna';

  @override
  String billsYearProgress(int paid, int total) {
    return '$paid tina $total sasih lunas';
  }

  @override
  String get billsYearNone => 'Teu acan aya tagihan medal';

  @override
  String billsNoArrears(int count) {
    return 'Teu aya tunggakan. $count sasih ka payun tiasa dibayar tiheula.';
  }

  @override
  String billsOpenOne(String month, String amount) {
    return 'Sésa tagihan $month: $amount';
  }

  @override
  String billsOpenMany(int count, String amount) {
    return 'Sésa tagihan $count sasih: $amount';
  }

  @override
  String get billsAdvance => 'Tiasa bayar tiheula';

  @override
  String get billsNoBill => 'Teu aya tagihan';

  @override
  String get billsNoBillNote => 'Bumi anjeun teu gaduh tagihan dina sasih ieu.';

  @override
  String get billsTotal => 'Total tagihan';

  @override
  String get billsTotalPaid => 'Total dibayar';

  @override
  String billsCredit(String amount) {
    return 'Titipan $amount';
  }
}

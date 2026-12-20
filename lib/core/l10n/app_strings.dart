import 'package:jaga_komplek/core/l10n/app_language.dart';
import 'package:jaga_komplek/core/l10n/app_locale_controller.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';

/// Context-free facade backed directly by Flutter's official generated
/// [AppLocalizations] (`lib/l10n/app_{id,en,jv,su}.arb` via `flutter gen-l10n`).
///
/// Widgets with a [BuildContext] may also use `context.l10n` directly.
class AppStrings {
  AppStrings._(this.language) : l10n = lookupAppLocalizations(language.locale);

  final AppLanguage language;

  /// Generated [AppLocalizations] instance for [language].
  final AppLocalizations l10n;

  /// Returns strings for the currently active [AppLanguage].
  static AppStrings get current =>
      forLanguage(AppLocaleController.instance.language);

  /// Returns strings for a specific [AppLanguage].
  static AppStrings forLanguage(AppLanguage language) => switch (language) {
    AppLanguage.id => _id,
    AppLanguage.en => _en,
    AppLanguage.jv => _jv,
    AppLanguage.su => _su,
    AppLanguage.bew => _bew,
  };

  static final AppStrings _id = AppStrings._(AppLanguage.id);
  static final AppStrings _en = AppStrings._(AppLanguage.en);
  static final AppStrings _jv = AppStrings._(AppLanguage.jv);
  static final AppStrings _su = AppStrings._(AppLanguage.su);
  static final AppStrings _bew = AppStrings._(AppLanguage.bew);

  // ── Time-of-day greetings ───────────────────────────────────────────────

  String greetingForHour(int hour) {
    if (hour < 11) return l10n.greetingMorning;
    if (hour < 15) return l10n.greetingAfternoon;
    if (hour < 19) return l10n.greetingEvening;
    return l10n.greetingNight;
  }

  // ── Common actions & labels ─────────────────────────────────────────────

  String get appTitle => l10n.appTitle;
  String get back => l10n.back;
  String get cancel => l10n.cancel;
  String get close => l10n.close;
  String get retry => l10n.retry;
  String get skip => l10n.skip;
  String get next => l10n.next;
  String get startNow => l10n.startNow;
  String get seeAll => l10n.seeAll;

  // ── App exit dialog & offline resilience banner ─────────────────────────

  String get exitAppTitle => l10n.exitAppTitle;
  String get exitAppMessage => l10n.exitAppMessage;
  String get exitAppConfirm => l10n.exitAppConfirm;
  String get offlineModeBanner => l10n.offlineModeBanner;
  String failedQueueBanner(int count) => l10n.failedQueueBanner(count);

  // ── Language Picker & Settings ──────────────────────────────────────────

  String get languageSectionTitle => l10n.languageSectionTitle;
  String get languageSectionSubtitle => l10n.languageSectionSubtitle;
  String languageChangedToast(AppLanguage chosen) => switch (chosen) {
    AppLanguage.id => l10n.languageChangedId,
    AppLanguage.en => l10n.languageChangedEn,
    AppLanguage.jv => l10n.languageChangedJv,
    AppLanguage.su => l10n.languageChangedSu,
    AppLanguage.bew => l10n.languageChangedBew,
  };
  String get themeSectionTitle => l10n.themeSectionTitle;
  String get themeSectionSubtitle => l10n.themeSectionSubtitle;

  // ── Intro Splash (3 Product Highlight Slides) ───────────────────────────

  String get introSlide1Badge => l10n.introSlide1Badge;
  String get introSlide1Title => l10n.introSlide1Title;
  String get introSlide1Subtitle => l10n.introSlide1Subtitle;
  List<String> get introSlide1Highlights => <String>[
    l10n.introSlide1Highlight1,
    l10n.introSlide1Highlight2,
  ];

  String get introSlide2Badge => l10n.introSlide2Badge;
  String get introSlide2Title => l10n.introSlide2Title;
  String get introSlide2Subtitle => l10n.introSlide2Subtitle;
  List<String> get introSlide2Highlights => <String>[
    l10n.introSlide2Highlight1,
    l10n.introSlide2Highlight2,
  ];

  String get introSlide3Badge => l10n.introSlide3Badge;
  String get introSlide3Title => l10n.introSlide3Title;
  String get introSlide3Subtitle => l10n.introSlide3Subtitle;
  List<String> get introSlide3Highlights => <String>[
    l10n.introSlide3Highlight1,
    l10n.introSlide3Highlight2,
  ];

  // ── Login & Demo switcher ───────────────────────────────────────────────

  String get loginTagline => l10n.loginTagline;
  String get signInCardTitle => l10n.signInCardTitle;
  String get signInCardSubtitle => l10n.signInCardSubtitle;
  String get signInGoogle => l10n.signInGoogle;
  String get signingInGoogle => l10n.signingInGoogle;
  String get orGuardDivider => l10n.orGuardDivider;
  String get guardShiftMode => l10n.guardShiftMode;
  String get registerHousePill => l10n.registerHousePill;
  String get installAppPill => l10n.installAppPill;
  String get firstTimeTitle => l10n.firstTimeTitle;
  String get firstTimeSubtitle => l10n.firstTimeSubtitle;
  String get createComplex => l10n.createComplex;
  String get joinComplex => l10n.joinComplex;
  String get demoRoleWarga => l10n.demoRoleWarga;
  String get demoRoleSatpam => l10n.demoRoleSatpam;
  String get demoRolePengurus => l10n.demoRolePengurus;

  // ── Warga Bottom Navigation ─────────────────────────────────────────────

  String get navHome => l10n.navHome;
  String get navBills => l10n.navBills;
  String get navReport => l10n.navReport;
  String get navMore => l10n.navMore;

  // ── Warga Home ──────────────────────────────────────────────────────────

  String get switchToAdmin => l10n.switchToAdmin;
  String get switchToResident => l10n.switchToResident;
  String duesForMonth(String monthLabel) => l10n.duesForMonth(monthLabel);
  String get statusPaid => l10n.statusPaid;
  String get statusPendingShort => l10n.statusPendingShort;
  String get statusUnpaidShort => l10n.statusUnpaidShort;
  String get statusUnpaidTiny => l10n.statusUnpaidTiny;
  String get heroPaidTitle => l10n.heroPaidTitle;
  String get heroPendingTitle => l10n.heroPendingTitle;
  String get heroPaidSubtitle => l10n.heroPaidSubtitle;
  String get heroPendingSubtitle => l10n.heroPendingSubtitle;
  String heroUnpaidSubtitle(int unpaidCount) =>
      l10n.heroUnpaidSubtitle(unpaidCount);
  String housesPaidProgress(int paidCount, int activeHouseCount) =>
      l10n.housesPaidProgress(paidCount, activeHouseCount);
  String get viewStatusLink => l10n.viewStatusLink;
  String get payNow => l10n.payNow;
  String get payShort => l10n.payShort;
  String get viewBillDetails => l10n.viewBillDetails;
  String get quickTileBills => l10n.quickTileBills;
  String get quickTileReport => l10n.quickTileReport;
  String get quickTileCash => l10n.quickTileCash;
  String get quickTileRating => l10n.quickTileRating;
  String get quickTileInfo => l10n.quickTileInfo;
  String get scheduleToday => l10n.scheduleToday;
  String get scheduleTomorrow => l10n.scheduleTomorrow;
  String get menuGroupDues => l10n.menuGroupDues;
  String get menuGroupComplex => l10n.menuGroupComplex;
  String get menuGroupMyHouse => l10n.menuGroupMyHouse;
  String get menuGroupApp => l10n.menuGroupApp;
  String get announcementRead => l10n.announcementRead;
  String get announcementNew => l10n.announcementNew;

  // ── Hold Emergency Button ───────────────────────────────────────────────

  String emergencyIdleLabel(int totalSeconds) =>
      l10n.emergencyIdleLabel(totalSeconds);
  String emergencyTapHint(int totalSeconds) =>
      l10n.emergencyTapHint(totalSeconds);
  String emergencyHoldingLabel(int remainingSeconds) =>
      l10n.emergencyHoldingLabel(remainingSeconds);

  // ── Cash Flow & Anomaly Chart ───────────────────────────────────────────

  String get kasTitle => l10n.kasTitle;
  String get totalCashNow => l10n.totalCashNow;
  String get cashInLabel => l10n.cashInLabel;
  String get cashOutLabel => l10n.cashOutLabel;
  String get cashInShort => l10n.cashInShort;
  String get cashOutShort => l10n.cashOutShort;
  String get cashBalanceLabel => l10n.cashBalanceLabel;
  String get cashflowChartTitle => l10n.cashflowChartTitle;
  String get cashflowHealthyBadge => l10n.cashflowHealthyBadge;
  String cashflowAlertBadge(int count) => l10n.cashflowAlertBadge(count);
  String get cashflowTapMonthHint => l10n.cashflowTapMonthHint;
  String cashflowSummaryMonth(String fullMonthName) =>
      l10n.cashflowSummaryMonth(fullMonthName);

  // ── Pengurus Panel ──────────────────────────────────────────────────────

  String get adminPanelTitle => l10n.adminPanelTitle;
  String get adminVerifyTitle => l10n.adminVerifyTitle;
  String get adminVerifySubtitle => l10n.adminVerifySubtitle;
  String get acceptMatchedBtn => l10n.acceptMatchedBtn;
  String adminSectionLabel(String sectionKey) => switch (sectionKey) {
    'Perlu tindakan' => l10n.adminSectionActionCenter,
    'Rumah & warga' => l10n.adminSectionHousesResidents,
    'Iuran & mutasi' => l10n.adminSectionDuesMutations,
    'Jadwal & patroli' => l10n.adminSectionSchedulePatrol,
    'Keuangan & laporan' => l10n.adminSectionFinanceReports,
    'Keluhan & pengumuman' => l10n.adminSectionComplaintsNotices,
    'Pengurus & pengaturan' => l10n.adminSectionCommitteeSettings,
    'Sistem & setup' => l10n.adminSectionSystemSetup,
    _ => sectionKey,
  };
}

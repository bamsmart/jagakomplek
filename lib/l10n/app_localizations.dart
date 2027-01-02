import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_bew.dart';
import 'app_localizations_en.dart';
import 'app_localizations_id.dart';
import 'app_localizations_jv.dart';
import 'app_localizations_su.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('bew'),
    Locale('en'),
    Locale('id'),
    Locale('jv'),
    Locale('su'),
  ];

  /// Application display title
  ///
  /// In id, this message translates to:
  /// **'Jaga Komplek'**
  String get appTitle;

  /// No description provided for @greetingMorning.
  ///
  /// In id, this message translates to:
  /// **'Selamat pagi,'**
  String get greetingMorning;

  /// No description provided for @greetingAfternoon.
  ///
  /// In id, this message translates to:
  /// **'Selamat siang,'**
  String get greetingAfternoon;

  /// No description provided for @greetingEvening.
  ///
  /// In id, this message translates to:
  /// **'Selamat sore,'**
  String get greetingEvening;

  /// No description provided for @greetingNight.
  ///
  /// In id, this message translates to:
  /// **'Selamat malam,'**
  String get greetingNight;

  /// No description provided for @back.
  ///
  /// In id, this message translates to:
  /// **'Kembali'**
  String get back;

  /// No description provided for @cancel.
  ///
  /// In id, this message translates to:
  /// **'Batal'**
  String get cancel;

  /// No description provided for @close.
  ///
  /// In id, this message translates to:
  /// **'Tutup'**
  String get close;

  /// No description provided for @retry.
  ///
  /// In id, this message translates to:
  /// **'Coba Ulang'**
  String get retry;

  /// No description provided for @skip.
  ///
  /// In id, this message translates to:
  /// **'Lewati'**
  String get skip;

  /// No description provided for @next.
  ///
  /// In id, this message translates to:
  /// **'Lanjut'**
  String get next;

  /// No description provided for @startNow.
  ///
  /// In id, this message translates to:
  /// **'Mulai Sekarang'**
  String get startNow;

  /// No description provided for @seeAll.
  ///
  /// In id, this message translates to:
  /// **'Lihat semua'**
  String get seeAll;

  /// No description provided for @exitAppTitle.
  ///
  /// In id, this message translates to:
  /// **'Keluar dari aplikasi?'**
  String get exitAppTitle;

  /// No description provided for @exitAppMessage.
  ///
  /// In id, this message translates to:
  /// **'Yakin mau keluar dari aplikasi Jaga Komplek?'**
  String get exitAppMessage;

  /// No description provided for @exitAppConfirm.
  ///
  /// In id, this message translates to:
  /// **'Ya, keluar'**
  String get exitAppConfirm;

  /// No description provided for @offlineModeBanner.
  ///
  /// In id, this message translates to:
  /// **'Mode offline · Menampilkan data terakhir tersimpan'**
  String get offlineModeBanner;

  /// No description provided for @failedQueueBanner.
  ///
  /// In id, this message translates to:
  /// **'{count} kiriman offline gagal permanen.'**
  String failedQueueBanner(int count);

  /// No description provided for @updateRequiredTitle.
  ///
  /// In id, this message translates to:
  /// **'Perbarui aplikasi dulu'**
  String get updateRequiredTitle;

  /// No description provided for @updateRequiredMessage.
  ///
  /// In id, this message translates to:
  /// **'Versi di HP ini sudah terlalu lama. Perbarui sekarang supaya data iuran, patroli, dan SOS tetap benar. Data Anda aman.'**
  String get updateRequiredMessage;

  /// No description provided for @updateRequiredAction.
  ///
  /// In id, this message translates to:
  /// **'Perbarui di Play Store'**
  String get updateRequiredAction;

  /// No description provided for @updateRequiredEmergency.
  ///
  /// In id, this message translates to:
  /// **'Darurat? Buka aplikasi dulu'**
  String get updateRequiredEmergency;

  /// No description provided for @updateRequiredStoreFailed.
  ///
  /// In id, this message translates to:
  /// **'Play Store tidak bisa dibuka. Alamatnya sudah disalin.'**
  String get updateRequiredStoreFailed;

  /// No description provided for @languageSectionTitle.
  ///
  /// In id, this message translates to:
  /// **'Bahasa aplikasi'**
  String get languageSectionTitle;

  /// No description provided for @languageSectionSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Pilih bahasa paling seru & nyaman dibaca (ID, EN, Jawa, Sunda, Betawi).'**
  String get languageSectionSubtitle;

  /// No description provided for @languageChangedId.
  ///
  /// In id, this message translates to:
  /// **'Bahasa diubah ke Bahasa Indonesia'**
  String get languageChangedId;

  /// No description provided for @languageChangedEn.
  ///
  /// In id, this message translates to:
  /// **'Language switched to English'**
  String get languageChangedEn;

  /// No description provided for @languageChangedJv.
  ///
  /// In id, this message translates to:
  /// **'Basa diganti dadi Basa Jawa — sugeng rawuh!'**
  String get languageChangedJv;

  /// No description provided for @languageChangedSu.
  ///
  /// In id, this message translates to:
  /// **'Basa digentos jadi Basa Sunda — wilujeng sumping!'**
  String get languageChangedSu;

  /// No description provided for @languageChangedBew.
  ///
  /// In id, this message translates to:
  /// **'Bahase diganti jadi Betawi Jakarte — monggo, Bang/Mpok!'**
  String get languageChangedBew;

  /// No description provided for @themeSectionTitle.
  ///
  /// In id, this message translates to:
  /// **'Tampilan aplikasi'**
  String get themeSectionTitle;

  /// No description provided for @themeSectionSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Pilih gaya yang paling nyaman dibaca. Hanya di HP ini.'**
  String get themeSectionSubtitle;

  /// No description provided for @introSlide1Badge.
  ///
  /// In id, this message translates to:
  /// **'1 · KEAMANAN POS'**
  String get introSlide1Badge;

  /// No description provided for @introSlide1Title.
  ///
  /// In id, this message translates to:
  /// **'Patroli Satpam Terpantau Real-Time'**
  String get introSlide1Title;

  /// No description provided for @introSlide1Subtitle.
  ///
  /// In id, this message translates to:
  /// **'Foto patroli bertanda GPS & jam asli anti-titip absen, lengkap dengan log tamu dan gerbang.'**
  String get introSlide1Subtitle;

  /// No description provided for @introSlide1Highlight1.
  ///
  /// In id, this message translates to:
  /// **'Selfie masuk shift & proteksi PIN \"Bukan saya\"'**
  String get introSlide1Highlight1;

  /// No description provided for @introSlide1Highlight2.
  ///
  /// In id, this message translates to:
  /// **'Tetap jalan walau sinyal pos hilang (offline-first)'**
  String get introSlide1Highlight2;

  /// No description provided for @introSlide2Badge.
  ///
  /// In id, this message translates to:
  /// **'2 · IURAN & KAS'**
  String get introSlide2Badge;

  /// No description provided for @introSlide2Title.
  ///
  /// In id, this message translates to:
  /// **'Iuran Tercatat, Arus Kas Transparan'**
  String get introSlide2Title;

  /// No description provided for @introSlide2Subtitle.
  ///
  /// In id, this message translates to:
  /// **'Upload banyak struk sekaligus dengan baca otomatis OCR, lengkap dengan grafik deteksi kejanggalan kas.'**
  String get introSlide2Subtitle;

  /// No description provided for @introSlide2Highlight1.
  ///
  /// In id, this message translates to:
  /// **'Bukti bayar & kuitansi digital langsung di HP warga'**
  String get introSlide2Highlight1;

  /// No description provided for @introSlide2Highlight2.
  ///
  /// In id, this message translates to:
  /// **'Pengingat iuran otomatis tiap 12:30 WIB sampai lunas'**
  String get introSlide2Highlight2;

  /// No description provided for @introSlide3Badge.
  ///
  /// In id, this message translates to:
  /// **'3 · WARGA TENANG'**
  String get introSlide3Badge;

  /// No description provided for @introSlide3Title.
  ///
  /// In id, this message translates to:
  /// **'Tanggap Darurat 1 Ketukan & Info Komplek'**
  String get introSlide3Title;

  /// No description provided for @introSlide3Subtitle.
  ///
  /// In id, this message translates to:
  /// **'Panggil satpam jaga seketika saat darurat, pantau pengumuman penting, dan lapor keluhan dengan mudah.'**
  String get introSlide3Subtitle;

  /// No description provided for @introSlide3Highlight1.
  ///
  /// In id, this message translates to:
  /// **'Alarm darurat langsung bunyi di HP Pos & Pengurus'**
  String get introSlide3Highlight1;

  /// No description provided for @introSlide3Highlight2.
  ///
  /// In id, this message translates to:
  /// **'Dirancang super mudah, nyaman dibaca segala usia'**
  String get introSlide3Highlight2;

  /// No description provided for @loginTagline.
  ///
  /// In id, this message translates to:
  /// **'Patroli satpam terpantau, iuran tercatat, warga tenang.'**
  String get loginTagline;

  /// No description provided for @signInCardTitle.
  ///
  /// In id, this message translates to:
  /// **'Masuk sebagai Warga / Pengurus'**
  String get signInCardTitle;

  /// No description provided for @signInCardSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Gunakan akun Google Anda untuk akses cepat tanpa kata sandi tambahan.'**
  String get signInCardSubtitle;

  /// No description provided for @signInGoogle.
  ///
  /// In id, this message translates to:
  /// **'Lanjutkan dengan Google'**
  String get signInGoogle;

  /// No description provided for @signingInGoogle.
  ///
  /// In id, this message translates to:
  /// **'Menghubungkan akun Google...'**
  String get signingInGoogle;

  /// No description provided for @emailSignInLink.
  ///
  /// In id, this message translates to:
  /// **'Masuk dengan email'**
  String get emailSignInLink;

  /// No description provided for @emailSignInTitle.
  ///
  /// In id, this message translates to:
  /// **'Masuk dengan email'**
  String get emailSignInTitle;

  /// No description provided for @emailSignInBody.
  ///
  /// In id, this message translates to:
  /// **'Hanya untuk akun yang dibuatkan pengelola aplikasi. Warga dan pengurus masuk dengan Google.'**
  String get emailSignInBody;

  /// No description provided for @emailSignInEmailLabel.
  ///
  /// In id, this message translates to:
  /// **'Email'**
  String get emailSignInEmailLabel;

  /// No description provided for @emailSignInPasswordLabel.
  ///
  /// In id, this message translates to:
  /// **'Kata sandi'**
  String get emailSignInPasswordLabel;

  /// No description provided for @emailSignInSubmit.
  ///
  /// In id, this message translates to:
  /// **'Masuk'**
  String get emailSignInSubmit;

  /// No description provided for @emailSignInBusy.
  ///
  /// In id, this message translates to:
  /// **'Menghubungkan akun...'**
  String get emailSignInBusy;

  /// No description provided for @emailSignInWrong.
  ///
  /// In id, this message translates to:
  /// **'Email atau kata sandi salah.'**
  String get emailSignInWrong;

  /// No description provided for @emailSignInTooMany.
  ///
  /// In id, this message translates to:
  /// **'Terlalu banyak percobaan. Tunggu beberapa menit lalu coba lagi.'**
  String get emailSignInTooMany;

  /// No description provided for @emailSignInDisabled.
  ///
  /// In id, this message translates to:
  /// **'Masuk dengan email belum aktif di server. Gunakan akun Google.'**
  String get emailSignInDisabled;

  /// No description provided for @orGuardDivider.
  ///
  /// In id, this message translates to:
  /// **'atau masuk petugas'**
  String get orGuardDivider;

  /// No description provided for @guardShiftMode.
  ///
  /// In id, this message translates to:
  /// **'Masuk sebagai Satpam (PIN 6 digit)'**
  String get guardShiftMode;

  /// No description provided for @registerHousePill.
  ///
  /// In id, this message translates to:
  /// **'Daftarkan rumah'**
  String get registerHousePill;

  /// No description provided for @installAppPill.
  ///
  /// In id, this message translates to:
  /// **'Pasang aplikasi'**
  String get installAppPill;

  /// No description provided for @firstTimeTitle.
  ///
  /// In id, this message translates to:
  /// **'Baru pertama kali?'**
  String get firstTimeTitle;

  /// No description provided for @firstTimeSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Pengurus membuat komplek dalam 2 menit. Pengurus lain, satpam, dan warga cukup membuka link undangan.'**
  String get firstTimeSubtitle;

  /// No description provided for @createComplex.
  ///
  /// In id, this message translates to:
  /// **'Buat komplek baru'**
  String get createComplex;

  /// No description provided for @joinComplex.
  ///
  /// In id, this message translates to:
  /// **'Punya link undangan? Gabung'**
  String get joinComplex;

  /// No description provided for @demoRoleWarga.
  ///
  /// In id, this message translates to:
  /// **'Warga'**
  String get demoRoleWarga;

  /// No description provided for @demoRoleSatpam.
  ///
  /// In id, this message translates to:
  /// **'Satpam'**
  String get demoRoleSatpam;

  /// No description provided for @demoRolePengurus.
  ///
  /// In id, this message translates to:
  /// **'Pengurus'**
  String get demoRolePengurus;

  /// No description provided for @navHome.
  ///
  /// In id, this message translates to:
  /// **'Beranda'**
  String get navHome;

  /// No description provided for @navBills.
  ///
  /// In id, this message translates to:
  /// **'Tagihan'**
  String get navBills;

  /// No description provided for @navReport.
  ///
  /// In id, this message translates to:
  /// **'Lapor'**
  String get navReport;

  /// No description provided for @navMore.
  ///
  /// In id, this message translates to:
  /// **'Lainnya'**
  String get navMore;

  /// No description provided for @switchToAdmin.
  ///
  /// In id, this message translates to:
  /// **'Panel Pengurus'**
  String get switchToAdmin;

  /// No description provided for @switchToResident.
  ///
  /// In id, this message translates to:
  /// **'Mode Warga'**
  String get switchToResident;

  /// No description provided for @duesForMonth.
  ///
  /// In id, this message translates to:
  /// **'Iuran {monthLabel}'**
  String duesForMonth(String monthLabel);

  /// No description provided for @statusPaid.
  ///
  /// In id, this message translates to:
  /// **'Lunas'**
  String get statusPaid;

  /// No description provided for @statusPendingShort.
  ///
  /// In id, this message translates to:
  /// **'Menunggu'**
  String get statusPendingShort;

  /// No description provided for @statusUnpaidShort.
  ///
  /// In id, this message translates to:
  /// **'Belum bayar'**
  String get statusUnpaidShort;

  /// No description provided for @statusUnpaidTiny.
  ///
  /// In id, this message translates to:
  /// **'Belum'**
  String get statusUnpaidTiny;

  /// No description provided for @heroPaidSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Terima kasih sudah menjaga komplek tetap aman & bersih.'**
  String get heroPaidSubtitle;

  /// No description provided for @heroPendingSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Bukti transfer Anda sedang dicocokkan dengan mutasi rekening.'**
  String get heroPendingSubtitle;

  /// No description provided for @heroUnpaidSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Rumah Anda termasuk {unpaidCount} rumah yang belum bayar bulan ini.'**
  String heroUnpaidSubtitle(int unpaidCount);

  /// No description provided for @housesPaidProgress.
  ///
  /// In id, this message translates to:
  /// **'{paidCount} dari {activeHouseCount} rumah lunas'**
  String housesPaidProgress(int paidCount, int activeHouseCount);

  /// No description provided for @payNow.
  ///
  /// In id, this message translates to:
  /// **'Bayar sekarang'**
  String get payNow;

  /// No description provided for @payShort.
  ///
  /// In id, this message translates to:
  /// **'Bayar'**
  String get payShort;

  /// No description provided for @viewBillDetails.
  ///
  /// In id, this message translates to:
  /// **'Lihat rincian tagihan'**
  String get viewBillDetails;

  /// No description provided for @quickTileBills.
  ///
  /// In id, this message translates to:
  /// **'Tagihan'**
  String get quickTileBills;

  /// No description provided for @quickTileReport.
  ///
  /// In id, this message translates to:
  /// **'Lapor'**
  String get quickTileReport;

  /// No description provided for @quickTileCash.
  ///
  /// In id, this message translates to:
  /// **'Kas'**
  String get quickTileCash;

  /// No description provided for @quickTileRating.
  ///
  /// In id, this message translates to:
  /// **'Rating'**
  String get quickTileRating;

  /// No description provided for @quickTileInfo.
  ///
  /// In id, this message translates to:
  /// **'Info'**
  String get quickTileInfo;

  /// No description provided for @scheduleToday.
  ///
  /// In id, this message translates to:
  /// **'Hari ini'**
  String get scheduleToday;

  /// No description provided for @scheduleTomorrow.
  ///
  /// In id, this message translates to:
  /// **'Besok'**
  String get scheduleTomorrow;

  /// No description provided for @menuGroupHome.
  ///
  /// In id, this message translates to:
  /// **'Rumah saya'**
  String get menuGroupHome;

  /// No description provided for @menuGroupDues.
  ///
  /// In id, this message translates to:
  /// **'Iuran & kas'**
  String get menuGroupDues;

  /// No description provided for @menuGroupComplex.
  ///
  /// In id, this message translates to:
  /// **'Komplek & satpam'**
  String get menuGroupComplex;

  /// No description provided for @guardPointsThisMonth.
  ///
  /// In id, this message translates to:
  /// **'Poin bulan ini'**
  String get guardPointsThisMonth;

  /// No description provided for @guardResidentRating.
  ///
  /// In id, this message translates to:
  /// **'Rating warga'**
  String get guardResidentRating;

  /// No description provided for @guardGroupDuty.
  ///
  /// In id, this message translates to:
  /// **'Tugas jaga'**
  String get guardGroupDuty;

  /// No description provided for @guardGroupSchedule.
  ///
  /// In id, this message translates to:
  /// **'Jadwal & izin'**
  String get guardGroupSchedule;

  /// No description provided for @guardGroupPay.
  ///
  /// In id, this message translates to:
  /// **'Gaji & poin'**
  String get guardGroupPay;

  /// No description provided for @securityCoordinator.
  ///
  /// In id, this message translates to:
  /// **'Koordinator keamanan'**
  String get securityCoordinator;

  /// No description provided for @menuGroupApp.
  ///
  /// In id, this message translates to:
  /// **'Pengaturan & lainnya'**
  String get menuGroupApp;

  /// No description provided for @announcementRead.
  ///
  /// In id, this message translates to:
  /// **'Dibaca'**
  String get announcementRead;

  /// No description provided for @announcementNew.
  ///
  /// In id, this message translates to:
  /// **'Baru'**
  String get announcementNew;

  /// AB-24: warning under an announcement that contains a link or a long number
  ///
  /// In id, this message translates to:
  /// **'Hati-hati: pengumuman ini berisi link atau nomor. Bayar iuran hanya ke rekening yang tertera di halaman pembayaran aplikasi.'**
  String get announcementSensitiveWarning;

  /// AB-24: badge on an announcement held for a second committee approval
  ///
  /// In id, this message translates to:
  /// **'Menunggu persetujuan pengurus lain'**
  String get announcementHeldLabel;

  /// No description provided for @emergencyIdleLabel.
  ///
  /// In id, this message translates to:
  /// **'DARURAT · tahan {totalSeconds} detik'**
  String emergencyIdleLabel(int totalSeconds);

  /// No description provided for @emergencyTapHint.
  ///
  /// In id, this message translates to:
  /// **'Tahan {totalSeconds} detik tanpa dilepas'**
  String emergencyTapHint(int totalSeconds);

  /// No description provided for @emergencyHoldingLabel.
  ///
  /// In id, this message translates to:
  /// **'Menahan darurat... ({remainingSeconds} dtk)'**
  String emergencyHoldingLabel(int remainingSeconds);

  /// No description provided for @kasTitle.
  ///
  /// In id, this message translates to:
  /// **'Kas komplek'**
  String get kasTitle;

  /// No description provided for @totalCashNow.
  ///
  /// In id, this message translates to:
  /// **'Total kas komplek saat ini'**
  String get totalCashNow;

  /// No description provided for @cashInLabel.
  ///
  /// In id, this message translates to:
  /// **'Penerimaan'**
  String get cashInLabel;

  /// No description provided for @cashOutLabel.
  ///
  /// In id, this message translates to:
  /// **'Pengeluaran'**
  String get cashOutLabel;

  /// No description provided for @cashInShort.
  ///
  /// In id, this message translates to:
  /// **'Masuk'**
  String get cashInShort;

  /// No description provided for @cashOutShort.
  ///
  /// In id, this message translates to:
  /// **'Keluar'**
  String get cashOutShort;

  /// No description provided for @cashBalanceLabel.
  ///
  /// In id, this message translates to:
  /// **'Saldo Kas'**
  String get cashBalanceLabel;

  /// No description provided for @cashflowChartTitle.
  ///
  /// In id, this message translates to:
  /// **'Grafik Arus Kas & Deteksi Kejanggalan'**
  String get cashflowChartTitle;

  /// No description provided for @cashflowHealthyBadge.
  ///
  /// In id, this message translates to:
  /// **'Arus Kas Sehat'**
  String get cashflowHealthyBadge;

  /// No description provided for @cashflowAlertBadge.
  ///
  /// In id, this message translates to:
  /// **'{count} Perlu Cek'**
  String cashflowAlertBadge(int count);

  /// No description provided for @cashflowTapMonthHint.
  ///
  /// In id, this message translates to:
  /// **'Ketuk bulan di bawah untuk melihat detail penerimaan, pengeluaran, dan saldo akhir kas.'**
  String get cashflowTapMonthHint;

  /// No description provided for @cashflowSummaryMonth.
  ///
  /// In id, this message translates to:
  /// **'Ringkasan {fullMonthName}'**
  String cashflowSummaryMonth(String fullMonthName);

  /// No description provided for @adminPanelTitle.
  ///
  /// In id, this message translates to:
  /// **'Panel Pengurus'**
  String get adminPanelTitle;

  /// No description provided for @adminVerifyTitle.
  ///
  /// In id, this message translates to:
  /// **'Verifikasi bukti transfer'**
  String get adminVerifyTitle;

  /// No description provided for @adminVerifySubtitle.
  ///
  /// In id, this message translates to:
  /// **'Cocokkan transfer warga dengan mutasi rekening'**
  String get adminVerifySubtitle;

  /// No description provided for @acceptMatchedBtn.
  ///
  /// In id, this message translates to:
  /// **'Terima yang cocok'**
  String get acceptMatchedBtn;

  /// No description provided for @adminSectionActionCenter.
  ///
  /// In id, this message translates to:
  /// **'Perlu tindakan'**
  String get adminSectionActionCenter;

  /// No description provided for @adminSectionHousesResidents.
  ///
  /// In id, this message translates to:
  /// **'Rumah & warga'**
  String get adminSectionHousesResidents;

  /// No description provided for @adminSectionDuesMutations.
  ///
  /// In id, this message translates to:
  /// **'Iuran & mutasi'**
  String get adminSectionDuesMutations;

  /// No description provided for @adminSectionSchedulePatrol.
  ///
  /// In id, this message translates to:
  /// **'Jadwal & patroli'**
  String get adminSectionSchedulePatrol;

  /// No description provided for @adminSectionFinanceReports.
  ///
  /// In id, this message translates to:
  /// **'Keuangan & laporan'**
  String get adminSectionFinanceReports;

  /// No description provided for @adminSectionComplaintsNotices.
  ///
  /// In id, this message translates to:
  /// **'Keluhan & pengumuman'**
  String get adminSectionComplaintsNotices;

  /// No description provided for @adminSectionCommitteeSettings.
  ///
  /// In id, this message translates to:
  /// **'Pengurus & pengaturan'**
  String get adminSectionCommitteeSettings;

  /// No description provided for @adminSectionSystemSetup.
  ///
  /// In id, this message translates to:
  /// **'Sistem & setup'**
  String get adminSectionSystemSetup;

  /// No description provided for @billsHouseTitle.
  ///
  /// In id, this message translates to:
  /// **'Tagihan rumah'**
  String get billsHouseTitle;

  /// No description provided for @historyBtn.
  ///
  /// In id, this message translates to:
  /// **'Riwayat'**
  String get historyBtn;

  /// No description provided for @payDuesTitle.
  ///
  /// In id, this message translates to:
  /// **'Bayar iuran'**
  String get payDuesTitle;

  /// No description provided for @uploadProofTitle.
  ///
  /// In id, this message translates to:
  /// **'Kirim bukti transfer'**
  String get uploadProofTitle;

  /// No description provided for @alreadyTransferredBtn.
  ///
  /// In id, this message translates to:
  /// **'Saya sudah transfer, kirim bukti'**
  String get alreadyTransferredBtn;

  /// No description provided for @viewDigitalReceiptBtn.
  ///
  /// In id, this message translates to:
  /// **'Lihat kuitansi digital'**
  String get viewDigitalReceiptBtn;

  /// No description provided for @officialReceiptBadge.
  ///
  /// In id, this message translates to:
  /// **'Kuitansi Resmi · Terverifikasi'**
  String get officialReceiptBadge;

  /// No description provided for @sendProofBtn.
  ///
  /// In id, this message translates to:
  /// **'Kirim bukti'**
  String get sendProofBtn;

  /// No description provided for @sendBatchReceiptsBtn.
  ///
  /// In id, this message translates to:
  /// **'Kirim Paket {count} Struk'**
  String sendBatchReceiptsBtn(int count);

  /// No description provided for @reportComplaintTitle.
  ///
  /// In id, this message translates to:
  /// **'Lapor keluhan'**
  String get reportComplaintTitle;

  /// No description provided for @complaintsListTitle.
  ///
  /// In id, this message translates to:
  /// **'Keluhan warga'**
  String get complaintsListTitle;

  /// No description provided for @reportNewBtn.
  ///
  /// In id, this message translates to:
  /// **'Lapor baru'**
  String get reportNewBtn;

  /// No description provided for @noComplaintsTitle.
  ///
  /// In id, this message translates to:
  /// **'Belum ada keluhan warga'**
  String get noComplaintsTitle;

  /// No description provided for @createFirstReportBtn.
  ///
  /// In id, this message translates to:
  /// **'Buat laporan pertama'**
  String get createFirstReportBtn;

  /// No description provided for @submitReportBtn.
  ///
  /// In id, this message translates to:
  /// **'Kirim laporan'**
  String get submitReportBtn;

  /// No description provided for @beforePhotoTitle.
  ///
  /// In id, this message translates to:
  /// **'Foto kondisi sebelum (before)'**
  String get beforePhotoTitle;

  /// No description provided for @beforePhotoSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Foto membantu satpam & pengurus langsung cek lokasi.'**
  String get beforePhotoSubtitle;

  /// No description provided for @afterPhotoTitle.
  ///
  /// In id, this message translates to:
  /// **'Foto sesudah (after)'**
  String get afterPhotoTitle;

  /// No description provided for @afterPhotoSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Wajib ambil bukti foto setelah masalah ditangani.'**
  String get afterPhotoSubtitle;

  /// No description provided for @sirenActiveBadge.
  ///
  /// In id, this message translates to:
  /// **'SIRINE POS & KOORDINATOR AKTIF'**
  String get sirenActiveBadge;

  /// No description provided for @callGuardPost.
  ///
  /// In id, this message translates to:
  /// **'Telepon Pos Satpam{phoneSuffix}'**
  String callGuardPost(String phoneSuffix);

  /// No description provided for @callEmergency112.
  ///
  /// In id, this message translates to:
  /// **'Telepon 112 (Ambulans / Damkar / Polisi)'**
  String get callEmergency112;

  /// No description provided for @cancelFalseAlarmBtn.
  ///
  /// In id, this message translates to:
  /// **'Batalkan (salah tekan)'**
  String get cancelFalseAlarmBtn;

  /// No description provided for @infoCctvTitle.
  ///
  /// In id, this message translates to:
  /// **'Info & CCTV komplek'**
  String get infoCctvTitle;

  /// No description provided for @guardRatingTitle.
  ///
  /// In id, this message translates to:
  /// **'Rating satpam {period}'**
  String guardRatingTitle(String period);

  /// No description provided for @noGuardsOnDutyTitle.
  ///
  /// In id, this message translates to:
  /// **'Belum ada satpam bertugas di {period}'**
  String noGuardsOnDutyTitle(String period);

  /// No description provided for @alreadyRatedNotice.
  ///
  /// In id, this message translates to:
  /// **'Rumah Anda sudah mengirim penilaian periode ini'**
  String get alreadyRatedNotice;

  /// No description provided for @guardRatingClosedNotice.
  ///
  /// In id, this message translates to:
  /// **'Penilaian dibuka tanggal {startDay}–{endDay} {month}'**
  String guardRatingClosedNotice(String startDay, String endDay, String month);

  /// No description provided for @guardRatingOpenUntil.
  ///
  /// In id, this message translates to:
  /// **'Penilaian dibuka sampai {endDay} {month}'**
  String guardRatingOpenUntil(String endDay, String month);

  /// No description provided for @guardRatingOpensButton.
  ///
  /// In id, this message translates to:
  /// **'Dibuka tanggal {startDay} {month}'**
  String guardRatingOpensButton(String startDay, String month);

  /// No description provided for @profileMoreTitle.
  ///
  /// In id, this message translates to:
  /// **'Profil & menu lainnya'**
  String get profileMoreTitle;

  /// No description provided for @switchToAdminMode.
  ///
  /// In id, this message translates to:
  /// **'Beralih ke Mode Pengurus'**
  String get switchToAdminMode;

  /// No description provided for @menuCashAndReports.
  ///
  /// In id, this message translates to:
  /// **'Kas & laporan keuangan komplek'**
  String get menuCashAndReports;

  /// No description provided for @menuPaymentHistory.
  ///
  /// In id, this message translates to:
  /// **'Riwayat bayar & kuitansi'**
  String get menuPaymentHistory;

  /// No description provided for @menuAllHousesStatus.
  ///
  /// In id, this message translates to:
  /// **'Status iuran semua rumah'**
  String get menuAllHousesStatus;

  /// No description provided for @menuAllHousesCount.
  ///
  /// In id, this message translates to:
  /// **'Status iuran {count} rumah'**
  String menuAllHousesCount(int count);

  /// No description provided for @menuAllAnnouncements.
  ///
  /// In id, this message translates to:
  /// **'Semua pengumuman komplek'**
  String get menuAllAnnouncements;

  /// No description provided for @menuCctvAndContacts.
  ///
  /// In id, this message translates to:
  /// **'CCTV, grup WA & nomor penting'**
  String get menuCctvAndContacts;

  /// No description provided for @menuMonthlyGuardRating.
  ///
  /// In id, this message translates to:
  /// **'Rating satpam bulanan'**
  String get menuMonthlyGuardRating;

  /// No description provided for @menuRegisterTenant.
  ///
  /// In id, this message translates to:
  /// **'Daftarkan penyewa rumah'**
  String get menuRegisterTenant;

  /// No description provided for @menuNotificationSettings.
  ///
  /// In id, this message translates to:
  /// **'Pengaturan notifikasi'**
  String get menuNotificationSettings;

  /// No description provided for @menuReportIssue.
  ///
  /// In id, this message translates to:
  /// **'Laporkan masalah & saran'**
  String get menuReportIssue;

  /// No description provided for @menuInstallGuide.
  ///
  /// In id, this message translates to:
  /// **'Panduan pasang aplikasi ke layar utama'**
  String get menuInstallGuide;

  /// No description provided for @menuPrivacyPolicy.
  ///
  /// In id, this message translates to:
  /// **'Kebijakan privasi'**
  String get menuPrivacyPolicy;

  /// No description provided for @privacyPolicyCopied.
  ///
  /// In id, this message translates to:
  /// **'Alamat kebijakan privasi disalin. Tempel di browser.'**
  String get privacyPolicyCopied;

  /// No description provided for @menuSwitchAccount.
  ///
  /// In id, this message translates to:
  /// **'Ganti akun / keluar'**
  String get menuSwitchAccount;

  /// No description provided for @allHousesStatusTitle.
  ///
  /// In id, this message translates to:
  /// **'Status iuran semua rumah'**
  String get allHousesStatusTitle;

  /// No description provided for @myHouseTitle.
  ///
  /// In id, this message translates to:
  /// **'Rumah Anda'**
  String get myHouseTitle;

  /// No description provided for @aboutThisPageTitle.
  ///
  /// In id, this message translates to:
  /// **'Tentang halaman ini'**
  String get aboutThisPageTitle;

  /// No description provided for @allHousesPrivacyInfo.
  ///
  /// In id, this message translates to:
  /// **'Hanya menampilkan nomor rumah dan status demi privasi warga. Rumah Anda ({house}) ditandai bingkai tebal.'**
  String allHousesPrivacyInfo(String house);

  /// No description provided for @registerTenantTitle.
  ///
  /// In id, this message translates to:
  /// **'Daftarkan penyewa'**
  String get registerTenantTitle;

  /// No description provided for @notificationSettingsTitle.
  ///
  /// In id, this message translates to:
  /// **'Pengaturan notifikasi'**
  String get notificationSettingsTitle;

  /// No description provided for @installGuideTitle.
  ///
  /// In id, this message translates to:
  /// **'Pasang aplikasi ke layar utama'**
  String get installGuideTitle;

  /// No description provided for @waitingAdminApprovalBadge.
  ///
  /// In id, this message translates to:
  /// **'Menunggu persetujuan pengurus'**
  String get waitingAdminApprovalBadge;

  /// No description provided for @backToLoginDemoBtn.
  ///
  /// In id, this message translates to:
  /// **'Kembali ke Masuk / Uji coba demo'**
  String get backToLoginDemoBtn;

  /// No description provided for @paymentHistoryTitle.
  ///
  /// In id, this message translates to:
  /// **'Riwayat pembayaran'**
  String get paymentHistoryTitle;

  /// No description provided for @financeAndSpecialDuesTitle.
  ///
  /// In id, this message translates to:
  /// **'Laporan keuangan & iuran tambahan'**
  String get financeAndSpecialDuesTitle;

  /// No description provided for @noMonthlyReportsTitle.
  ///
  /// In id, this message translates to:
  /// **'Belum ada laporan bulanan'**
  String get noMonthlyReportsTitle;

  /// No description provided for @noSpecialDuesTitle.
  ///
  /// In id, this message translates to:
  /// **'Belum ada iuran tambahan'**
  String get noSpecialDuesTitle;

  /// No description provided for @complaintDetailTitle.
  ///
  /// In id, this message translates to:
  /// **'Detail keluhan'**
  String get complaintDetailTitle;

  /// No description provided for @reopenComplaintBtn.
  ///
  /// In id, this message translates to:
  /// **'Masalah belum tuntas? Buka ulang'**
  String get reopenComplaintBtn;

  /// No description provided for @announcementsTitle.
  ///
  /// In id, this message translates to:
  /// **'Pengumuman komplek'**
  String get announcementsTitle;

  /// No description provided for @activeResidentScoreTitle.
  ///
  /// In id, this message translates to:
  /// **'Skor Warga Aktif'**
  String get activeResidentScoreTitle;

  /// No description provided for @feedbackTitle.
  ///
  /// In id, this message translates to:
  /// **'Laporkan masalah & saran'**
  String get feedbackTitle;

  /// No description provided for @sendToDevAndAdminBtn.
  ///
  /// In id, this message translates to:
  /// **'Kirim ke developer & pengurus'**
  String get sendToDevAndAdminBtn;

  /// No description provided for @communityModulesTitle.
  ///
  /// In id, this message translates to:
  /// **'Modul komunitas warga'**
  String get communityModulesTitle;

  /// No description provided for @guardPostTitle.
  ///
  /// In id, this message translates to:
  /// **'Pos Satpam'**
  String get guardPostTitle;

  /// No description provided for @noRoundYet.
  ///
  /// In id, this message translates to:
  /// **'Belum ada ronde'**
  String get noRoundYet;

  /// No description provided for @patrolRoundLabel.
  ///
  /// In id, this message translates to:
  /// **'Patroli Ronde {roundNumber}'**
  String patrolRoundLabel(int roundNumber);

  /// No description provided for @notCheckedInShift.
  ///
  /// In id, this message translates to:
  /// **'Belum masuk shift'**
  String get notCheckedInShift;

  /// No description provided for @notOnDuty.
  ///
  /// In id, this message translates to:
  /// **'Tidak bertugas'**
  String get notOnDuty;

  /// No description provided for @noCheckpointsYet.
  ///
  /// In id, this message translates to:
  /// **'Belum ada pos patroli'**
  String get noCheckpointsYet;

  /// No description provided for @askAdminAddCheckpoint.
  ///
  /// In id, this message translates to:
  /// **'Minta pengurus menambahkan titik pos terlebih dahulu'**
  String get askAdminAddCheckpoint;

  /// No description provided for @photoCheckpointBtn.
  ///
  /// In id, this message translates to:
  /// **'Foto {checkpointName}'**
  String photoCheckpointBtn(String checkpointName);

  /// No description provided for @roundCompleteLabel.
  ///
  /// In id, this message translates to:
  /// **'{roundLabel} lengkap'**
  String roundCompleteLabel(String roundLabel);

  /// No description provided for @guardMenuShiftSchedule.
  ///
  /// In id, this message translates to:
  /// **'Jadwal shift & tawaran ganti'**
  String get guardMenuShiftSchedule;

  /// No description provided for @guardMenuPatrolHistory.
  ///
  /// In id, this message translates to:
  /// **'Riwayat patroli & sanggahan'**
  String get guardMenuPatrolHistory;

  /// No description provided for @guardMenuEntrustedHouses.
  ///
  /// In id, this message translates to:
  /// **'Rumah titipan (rahasia pos)'**
  String get guardMenuEntrustedHouses;

  /// No description provided for @guardMenuComplaints.
  ///
  /// In id, this message translates to:
  /// **'Tugas keluhan warga'**
  String get guardMenuComplaints;

  /// No description provided for @guardMenuExtraActivity.
  ///
  /// In id, this message translates to:
  /// **'Lapor aktivitas tambahan (+5 poin)'**
  String get guardMenuExtraActivity;

  /// No description provided for @guardMenuShiftSwap.
  ///
  /// In id, this message translates to:
  /// **'Tukar shift / Ajukan izin'**
  String get guardMenuShiftSwap;

  /// No description provided for @guardMenuPayslip.
  ///
  /// In id, this message translates to:
  /// **'Slip gaji bulanan'**
  String get guardMenuPayslip;

  /// No description provided for @guardMenuCashAdvance.
  ///
  /// In id, this message translates to:
  /// **'Ajukan kasbon'**
  String get guardMenuCashAdvance;

  /// No description provided for @guardMenuEmergency.
  ///
  /// In id, this message translates to:
  /// **'Penanganan darurat pos'**
  String get guardMenuEmergency;

  /// No description provided for @guardMenuRules.
  ///
  /// In id, this message translates to:
  /// **'Aturan tugas & poin satpam'**
  String get guardMenuRules;

  /// No description provided for @guardSwitchAccountBtn.
  ///
  /// In id, this message translates to:
  /// **'Ganti akun / keluar pos'**
  String get guardSwitchAccountBtn;

  /// No description provided for @guardEndShiftConfirmTitle.
  ///
  /// In id, this message translates to:
  /// **'Akhiri shift?'**
  String get guardEndShiftConfirmTitle;

  /// No description provided for @fieldGuardMonthlySalary.
  ///
  /// In id, this message translates to:
  /// **'Gaji pokok per bulan'**
  String get fieldGuardMonthlySalary;

  /// No description provided for @patrolCameraTitle.
  ///
  /// In id, this message translates to:
  /// **'Kamera Patroli · {checkpointName}'**
  String patrolCameraTitle(String checkpointName);

  /// No description provided for @extraActivityTitle.
  ///
  /// In id, this message translates to:
  /// **'Lapor aktivitas tambahan'**
  String get extraActivityTitle;

  /// No description provided for @shiftSwapTitle.
  ///
  /// In id, this message translates to:
  /// **'Tukar shift / Ajukan izin'**
  String get shiftSwapTitle;

  /// No description provided for @payslipTitle.
  ///
  /// In id, this message translates to:
  /// **'Slip gaji bulanan'**
  String get payslipTitle;

  /// No description provided for @gateAndLogbookTitle.
  ///
  /// In id, this message translates to:
  /// **'Pos gerbang & buku mutasi'**
  String get gateAndLogbookTitle;

  /// No description provided for @pointsAndRatingTitle.
  ///
  /// In id, this message translates to:
  /// **'Poin & rating bulan ini'**
  String get pointsAndRatingTitle;

  /// No description provided for @cashAdvanceTitle.
  ///
  /// In id, this message translates to:
  /// **'Ajukan kasbon'**
  String get cashAdvanceTitle;

  /// No description provided for @guardRulesTitle.
  ///
  /// In id, this message translates to:
  /// **'Aturan tugas & poin satpam'**
  String get guardRulesTitle;

  /// No description provided for @submitRequestBtn.
  ///
  /// In id, this message translates to:
  /// **'Kirim pengajuan'**
  String get submitRequestBtn;

  /// No description provided for @submitCashAdvanceBtn.
  ///
  /// In id, this message translates to:
  /// **'Kirim pengajuan kasbon'**
  String get submitCashAdvanceBtn;

  /// No description provided for @saveToLogbookBtn.
  ///
  /// In id, this message translates to:
  /// **'Simpan ke buku mutasi'**
  String get saveToLogbookBtn;

  /// No description provided for @notMeLockPinBtn.
  ///
  /// In id, this message translates to:
  /// **'Bukan saya (Kunci PIN)'**
  String get notMeLockPinBtn;

  /// No description provided for @takeThisShiftBtn.
  ///
  /// In id, this message translates to:
  /// **'Ambil shift ini'**
  String get takeThisShiftBtn;

  /// No description provided for @markHandledAndLogBtn.
  ///
  /// In id, this message translates to:
  /// **'Tandai selesai ditangani & catat mutasi'**
  String get markHandledAndLogBtn;

  /// No description provided for @activeEmergencyAlarmBadge.
  ///
  /// In id, this message translates to:
  /// **'ALARM DARURAT AKTIF'**
  String get activeEmergencyAlarmBadge;

  /// No description provided for @noActiveEmergencyLabel.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada panggilan darurat aktif saat ini'**
  String get noActiveEmergencyLabel;

  /// No description provided for @noActiveComplaintsTask.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada tugas keluhan aktif'**
  String get noActiveComplaintsTask;

  /// No description provided for @proportionalBaseSalary.
  ///
  /// In id, this message translates to:
  /// **'Gaji pokok proporsional'**
  String get proportionalBaseSalary;

  /// No description provided for @patrolDeduction.
  ///
  /// In id, this message translates to:
  /// **'Potongan patroli'**
  String get patrolDeduction;

  /// No description provided for @netTakeHomePay.
  ///
  /// In id, this message translates to:
  /// **'Total diterima bersih'**
  String get netTakeHomePay;

  /// No description provided for @adminShiftPatrolApprovalTitle.
  ///
  /// In id, this message translates to:
  /// **'Persetujuan pengganti shift & patroli ditandai'**
  String get adminShiftPatrolApprovalTitle;

  /// No description provided for @adminDualApprovalExpenseTitle.
  ///
  /// In id, this message translates to:
  /// **'Pengeluaran butuh persetujuan pengurus kedua (>Rp1 jt)'**
  String get adminDualApprovalExpenseTitle;

  /// No description provided for @adminTotalCash.
  ///
  /// In id, this message translates to:
  /// **'Total kas'**
  String get adminTotalCash;

  /// No description provided for @adminPendingTransfers.
  ///
  /// In id, this message translates to:
  /// **'{count} bukti transfer'**
  String adminPendingTransfers(int count);

  /// No description provided for @adminUnpaidCount.
  ///
  /// In id, this message translates to:
  /// **'{count} belum bayar'**
  String adminUnpaidCount(int count);

  /// No description provided for @createComplexTitle.
  ///
  /// In id, this message translates to:
  /// **'Buat komplek baru'**
  String get createComplexTitle;

  /// No description provided for @joinByInviteTitle.
  ///
  /// In id, this message translates to:
  /// **'Gabung lewat undangan'**
  String get joinByInviteTitle;

  /// No description provided for @securityCategory.
  ///
  /// In id, this message translates to:
  /// **'Keamanan'**
  String get securityCategory;

  /// No description provided for @cleaningCategory.
  ///
  /// In id, this message translates to:
  /// **'Kebersihan'**
  String get cleaningCategory;

  /// No description provided for @committeeInviteBadge.
  ///
  /// In id, this message translates to:
  /// **'Undangan pengurus'**
  String get committeeInviteBadge;

  /// No description provided for @guardPersonalPhoneBadge.
  ///
  /// In id, this message translates to:
  /// **'HP pribadi satpam'**
  String get guardPersonalPhoneBadge;

  /// No description provided for @pinLabel.
  ///
  /// In id, this message translates to:
  /// **'PIN'**
  String get pinLabel;

  /// No description provided for @repeatPinLabel.
  ///
  /// In id, this message translates to:
  /// **'Ulangi PIN'**
  String get repeatPinLabel;

  /// No description provided for @savePinBtn.
  ///
  /// In id, this message translates to:
  /// **'Simpan PIN'**
  String get savePinBtn;

  /// No description provided for @onboardingStepProgress.
  ///
  /// In id, this message translates to:
  /// **'Langkah {current} dari {total}'**
  String onboardingStepProgress(int current, int total);

  /// No description provided for @valRequired.
  ///
  /// In id, this message translates to:
  /// **'{fieldName} wajib diisi.'**
  String valRequired(String fieldName);

  /// No description provided for @valTextUnclear.
  ///
  /// In id, this message translates to:
  /// **'Laporan belum bisa dipahami. Tulis masalah dan tempatnya, misalnya: Lampu jalan mati di depan blok B.'**
  String get valTextUnclear;

  /// No description provided for @valMinChars.
  ///
  /// In id, this message translates to:
  /// **'{fieldName} minimal {minLength} karakter.'**
  String valMinChars(String fieldName, int minLength);

  /// No description provided for @valMaxChars.
  ///
  /// In id, this message translates to:
  /// **'{fieldName} maksimal {maxLength} karakter.'**
  String valMaxChars(String fieldName, int maxLength);

  /// No description provided for @valPhoneChars.
  ///
  /// In id, this message translates to:
  /// **'{fieldName} hanya boleh berisi angka, spasi, +, atau tanda hubung.'**
  String valPhoneChars(String fieldName);

  /// No description provided for @valPhoneInvalid.
  ///
  /// In id, this message translates to:
  /// **'Format {fieldName} tidak valid (gunakan 08... atau +628..., 10–14 digit).'**
  String valPhoneInvalid(String fieldName);

  /// No description provided for @valEmailInvalid.
  ///
  /// In id, this message translates to:
  /// **'Format {fieldName} tidak valid (contoh: nama@email.com).'**
  String valEmailInvalid(String fieldName);

  /// No description provided for @valNameNeedLetter.
  ///
  /// In id, this message translates to:
  /// **'{fieldName} harus mengandung huruf.'**
  String valNameNeedLetter(String fieldName);

  /// No description provided for @valNameChars.
  ///
  /// In id, this message translates to:
  /// **'{fieldName} hanya boleh berisi huruf, spasi, titik, koma, atau tanda petik.'**
  String valNameChars(String fieldName);

  /// No description provided for @valPlateRequired.
  ///
  /// In id, this message translates to:
  /// **'Nomor polisi wajib diisi.'**
  String get valPlateRequired;

  /// No description provided for @valPlateInvalid.
  ///
  /// In id, this message translates to:
  /// **'Format nomor polisi tidak valid (contoh: B 1234 ABC).'**
  String get valPlateInvalid;

  /// No description provided for @valPinRequired.
  ///
  /// In id, this message translates to:
  /// **'PIN 6 digit wajib diisi.'**
  String get valPinRequired;

  /// No description provided for @valPinSixDigits.
  ///
  /// In id, this message translates to:
  /// **'PIN harus 6 digit angka.'**
  String get valPinSixDigits;

  /// No description provided for @valAmountTooBig.
  ///
  /// In id, this message translates to:
  /// **'{fieldName} terlalu besar (maksimal {maxFormatted}).'**
  String valAmountTooBig(String fieldName, String maxFormatted);

  /// No description provided for @valAmountInvalid.
  ///
  /// In id, this message translates to:
  /// **'{fieldName} harus berupa angka yang valid.'**
  String valAmountInvalid(String fieldName);

  /// No description provided for @valAmountPositive.
  ///
  /// In id, this message translates to:
  /// **'{fieldName} harus lebih dari Rp0.'**
  String valAmountPositive(String fieldName);

  /// No description provided for @valAmountMin.
  ///
  /// In id, this message translates to:
  /// **'{fieldName} minimal {minFormatted}.'**
  String valAmountMin(String fieldName, String minFormatted);

  /// No description provided for @valAmountMax.
  ///
  /// In id, this message translates to:
  /// **'{fieldName} maksimal {maxFormatted}.'**
  String valAmountMax(String fieldName, String maxFormatted);

  /// No description provided for @valComplexNameMin.
  ///
  /// In id, this message translates to:
  /// **'Nama komplek minimal 3 huruf.'**
  String get valComplexNameMin;

  /// No description provided for @valFillBlock.
  ///
  /// In id, this message translates to:
  /// **'Isi blok'**
  String get valFillBlock;

  /// No description provided for @valHouseNumberHint.
  ///
  /// In id, this message translates to:
  /// **'Contoh 12 atau 12A'**
  String get valHouseNumberHint;

  /// No description provided for @valEnterDigits.
  ///
  /// In id, this message translates to:
  /// **'Isi angka'**
  String get valEnterDigits;

  /// No description provided for @valAtLeastOneFee.
  ///
  /// In id, this message translates to:
  /// **'Isi minimal satu iuran bulanan.'**
  String get valAtLeastOneFee;

  /// No description provided for @valPinMismatch.
  ///
  /// In id, this message translates to:
  /// **'PIN dan ulangi PIN belum sama.'**
  String get valPinMismatch;

  /// No description provided for @pickFromContactsTooltip.
  ///
  /// In id, this message translates to:
  /// **'Pilih dari Kontak HP'**
  String get pickFromContactsTooltip;

  /// No description provided for @photoZoomViewLabel.
  ///
  /// In id, this message translates to:
  /// **'Lihat'**
  String get photoZoomViewLabel;

  /// No description provided for @createComplexHeadline.
  ///
  /// In id, this message translates to:
  /// **'Cukup isi ini, sisanya bisa nanti'**
  String get createComplexHeadline;

  /// No description provided for @createComplexSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Anda menjadi Ketua. Isi rumah Anda dan rekening tujuan transfer. Titik patroli, jadwal satpam, dan aturan lain bisa dilengkapi nanti.'**
  String get createComplexSubtitle;

  /// No description provided for @fieldComplexName.
  ///
  /// In id, this message translates to:
  /// **'Nama komplek'**
  String get fieldComplexName;

  /// No description provided for @hintComplexName.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Perumahan Griya Asri'**
  String get hintComplexName;

  /// No description provided for @fieldYourName.
  ///
  /// In id, this message translates to:
  /// **'Nama Anda'**
  String get fieldYourName;

  /// No description provided for @hintGoogleAccountName.
  ///
  /// In id, this message translates to:
  /// **'Sesuai akun Google'**
  String get hintGoogleAccountName;

  /// No description provided for @helperFounderHouse.
  ///
  /// In id, this message translates to:
  /// **'Rumah Anda sendiri. Pengurus juga warga dan ikut bayar iuran.'**
  String get helperFounderHouse;

  /// No description provided for @sectionMonthlyDuesPerHouse.
  ///
  /// In id, this message translates to:
  /// **'Iuran per rumah per bulan'**
  String get sectionMonthlyDuesPerHouse;

  /// No description provided for @helperFirstBillNextMonth.
  ///
  /// In id, this message translates to:
  /// **'Tagihan pertama terbit bulan ini (bulan berjalan). Isi 0 kalau tidak ada.'**
  String get helperFirstBillNextMonth;

  /// No description provided for @btnCreatingComplex.
  ///
  /// In id, this message translates to:
  /// **'Membuat komplek...'**
  String get btnCreatingComplex;

  /// No description provided for @btnCreateComplex.
  ///
  /// In id, this message translates to:
  /// **'Buat komplek'**
  String get btnCreateComplex;

  /// No description provided for @fieldBlock.
  ///
  /// In id, this message translates to:
  /// **'Blok'**
  String get fieldBlock;

  /// No description provided for @hintBlock.
  ///
  /// In id, this message translates to:
  /// **'A'**
  String get hintBlock;

  /// No description provided for @fieldHouseNumber.
  ///
  /// In id, this message translates to:
  /// **'Nomor rumah'**
  String get fieldHouseNumber;

  /// No description provided for @hintHouseNumber.
  ///
  /// In id, this message translates to:
  /// **'12'**
  String get hintHouseNumber;

  /// No description provided for @joinCodeHeadline.
  ///
  /// In id, this message translates to:
  /// **'Tempel link atau ketik kode'**
  String get joinCodeHeadline;

  /// No description provided for @joinCodeSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Link dikirim pengurus lewat WhatsApp. Warga juga bisa memindai poster QR di pos.'**
  String get joinCodeSubtitle;

  /// No description provided for @fieldInviteLinkOrCode.
  ///
  /// In id, this message translates to:
  /// **'Link atau kode undangan'**
  String get fieldInviteLinkOrCode;

  /// No description provided for @hintInviteCode.
  ///
  /// In id, this message translates to:
  /// **'Contoh: K7MP4QRA'**
  String get hintInviteCode;

  /// No description provided for @fieldWhatsappOptional.
  ///
  /// In id, this message translates to:
  /// **'Nomor WhatsApp (opsional)'**
  String get fieldWhatsappOptional;

  /// No description provided for @btnJoinAsPosition.
  ///
  /// In id, this message translates to:
  /// **'Gabung sebagai {position}'**
  String btnJoinAsPosition(String position);

  /// No description provided for @fieldPosQrCode.
  ///
  /// In id, this message translates to:
  /// **'Kode QR HP pos (8 karakter)'**
  String get fieldPosQrCode;

  /// No description provided for @hintEnterSixDigitPin.
  ///
  /// In id, this message translates to:
  /// **'Masukkan 6 digit PIN'**
  String get hintEnterSixDigitPin;

  /// No description provided for @fieldComplexCode.
  ///
  /// In id, this message translates to:
  /// **'Kode komplek'**
  String get fieldComplexCode;

  /// No description provided for @hintComplexCode.
  ///
  /// In id, this message translates to:
  /// **'Contoh: MELATI'**
  String get hintComplexCode;

  /// No description provided for @fieldFullNameKtp.
  ///
  /// In id, this message translates to:
  /// **'Nama lengkap sesuai KTP'**
  String get fieldFullNameKtp;

  /// No description provided for @hintPersonNameExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Hendro Kusuma'**
  String get hintPersonNameExample;

  /// No description provided for @fieldActiveWhatsapp.
  ///
  /// In id, this message translates to:
  /// **'Nomor WhatsApp aktif'**
  String get fieldActiveWhatsapp;

  /// No description provided for @hintPhoneExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 0812-8899-8737'**
  String get hintPhoneExample;

  /// No description provided for @fieldActiveEmailOptional.
  ///
  /// In id, this message translates to:
  /// **'Email aktif (opsional)'**
  String get fieldActiveEmailOptional;

  /// No description provided for @hintEmailExample.
  ///
  /// In id, this message translates to:
  /// **'nama@email.com'**
  String get hintEmailExample;

  /// No description provided for @fieldTenantName.
  ///
  /// In id, this message translates to:
  /// **'Nama penyewa'**
  String get fieldTenantName;

  /// No description provided for @hintTenantName.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Mas Rizky'**
  String get hintTenantName;

  /// No description provided for @fieldTenantPhone.
  ///
  /// In id, this message translates to:
  /// **'Nomor HP / WhatsApp penyewa'**
  String get fieldTenantPhone;

  /// No description provided for @fieldTenantEmailOptional.
  ///
  /// In id, this message translates to:
  /// **'Email penyewa (opsional)'**
  String get fieldTenantEmailOptional;

  /// No description provided for @hintTenantEmail.
  ///
  /// In id, this message translates to:
  /// **'penyewa@email.com'**
  String get hintTenantEmail;

  /// No description provided for @fieldReceiptAmount.
  ///
  /// In id, this message translates to:
  /// **'Nominal struk ini'**
  String get fieldReceiptAmount;

  /// No description provided for @fieldNoteOptional.
  ///
  /// In id, this message translates to:
  /// **'Catatan (opsional)'**
  String get fieldNoteOptional;

  /// No description provided for @hintPayNextMonth.
  ///
  /// In id, this message translates to:
  /// **'Misal: bayar sekalian bulan depan'**
  String get hintPayNextMonth;

  /// No description provided for @fieldDescribeComplaint.
  ///
  /// In id, this message translates to:
  /// **'Ceritakan keluhan'**
  String get fieldDescribeComplaint;

  /// No description provided for @hintDescribeComplaint.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Lampu jalan dekat blok B mati sejak kemarin malam'**
  String get hintDescribeComplaint;

  /// No description provided for @fieldFeedbackOptional.
  ///
  /// In id, this message translates to:
  /// **'Masukan atau apresiasi (opsional)'**
  String get fieldFeedbackOptional;

  /// No description provided for @guardCommentLabel.
  ///
  /// In id, this message translates to:
  /// **'Komentar untuk {name} (opsional)'**
  String guardCommentLabel(String name);

  /// No description provided for @guardCommentHint.
  ///
  /// In id, this message translates to:
  /// **'Contoh: ramah, sigap bantu buka portal'**
  String get guardCommentHint;

  /// No description provided for @fieldLicensePlate.
  ///
  /// In id, this message translates to:
  /// **'Nomor polisi'**
  String get fieldLicensePlate;

  /// No description provided for @hintLicensePlate.
  ///
  /// In id, this message translates to:
  /// **'Contoh: B 1026 EZP'**
  String get hintLicensePlate;

  /// No description provided for @fieldVehicleTypeNote.
  ///
  /// In id, this message translates to:
  /// **'Jenis / warna kendaraan (opsional)'**
  String get fieldVehicleTypeNote;

  /// No description provided for @hintSearchHouse.
  ///
  /// In id, this message translates to:
  /// **'Cari nomor rumah (mis. {exampleHouse})…'**
  String hintSearchHouse(String exampleHouse);

  /// No description provided for @fieldExplainProof.
  ///
  /// In id, this message translates to:
  /// **'Jelaskan bukti Anda'**
  String get fieldExplainProof;

  /// No description provided for @hintExplainProof.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Sudah transfer dari BCA a.n. Budi tanggal 5'**
  String get hintExplainProof;

  /// No description provided for @fieldDescribeIssueOrFeedback.
  ///
  /// In id, this message translates to:
  /// **'Ceritakan kendala atau masukan'**
  String get fieldDescribeIssueOrFeedback;

  /// No description provided for @hintAppFeedbackExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Tombol bayar sudah mudah digunakan'**
  String get hintAppFeedbackExample;

  /// No description provided for @fieldShortNotes.
  ///
  /// In id, this message translates to:
  /// **'Keterangan singkat'**
  String get fieldShortNotes;

  /// No description provided for @hintGateBulbExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Ganti bohlam gerbang sisi selatan'**
  String get hintGateBulbExample;

  /// No description provided for @fieldRequestReason.
  ///
  /// In id, this message translates to:
  /// **'Alasan pengajuan'**
  String get fieldRequestReason;

  /// No description provided for @hintFamilyEventExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Acara keluarga di luar kota'**
  String get hintFamilyEventExample;

  /// No description provided for @fieldAddLogbookNote.
  ///
  /// In id, this message translates to:
  /// **'Tambah catatan jaga'**
  String get fieldAddLogbookNote;

  /// No description provided for @hintLogbookExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Portal gerbang lancar, HT & senter lengkap'**
  String get hintLogbookExample;

  /// No description provided for @fieldCoordinatorExplanation.
  ///
  /// In id, this message translates to:
  /// **'Penjelasan singkat untuk koordinator'**
  String get fieldCoordinatorExplanation;

  /// No description provided for @hintRainHelpExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Hujan deras dan membantu warga kunci gerbang'**
  String get hintRainHelpExample;

  /// No description provided for @fieldConditionNote.
  ///
  /// In id, this message translates to:
  /// **'Catatan kondisi'**
  String get fieldConditionNote;

  /// No description provided for @hintHouseConditionExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Pagar terkunci rapat, lampu teras menyala'**
  String get hintHouseConditionExample;

  /// No description provided for @fieldResolutionNote.
  ///
  /// In id, this message translates to:
  /// **'Catatan penyelesaian'**
  String get fieldResolutionNote;

  /// No description provided for @hintLampFixedExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Lampu sudah diganti dan menyala normal'**
  String get hintLampFixedExample;

  /// No description provided for @fieldFieldHandlingNote.
  ///
  /// In id, this message translates to:
  /// **'Catatan penanganan di lapangan'**
  String get fieldFieldHandlingNote;

  /// No description provided for @hintAmbulanceCoordExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Sudah koordinasi ambulans & keluarga'**
  String get hintAmbulanceCoordExample;

  /// No description provided for @fieldCashAdvanceAmount.
  ///
  /// In id, this message translates to:
  /// **'Jumlah kasbon'**
  String get fieldCashAdvanceAmount;

  /// No description provided for @hintCashAdvanceAmount.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 500.000'**
  String get hintCashAdvanceAmount;

  /// No description provided for @fieldCashAdvancePurpose.
  ///
  /// In id, this message translates to:
  /// **'Keperluan'**
  String get fieldCashAdvancePurpose;

  /// No description provided for @hintCashAdvancePurpose.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Biaya sekolah anak'**
  String get hintCashAdvancePurpose;

  /// No description provided for @fieldFromAccount.
  ///
  /// In id, this message translates to:
  /// **'Dari rekening'**
  String get fieldFromAccount;

  /// No description provided for @fieldToAccount.
  ///
  /// In id, this message translates to:
  /// **'Ke rekening'**
  String get fieldToAccount;

  /// No description provided for @fieldDestinationAccount.
  ///
  /// In id, this message translates to:
  /// **'Rekening tujuan'**
  String get fieldDestinationAccount;

  /// No description provided for @fieldSelectAccount.
  ///
  /// In id, this message translates to:
  /// **'Pilih rekening'**
  String get fieldSelectAccount;

  /// No description provided for @fieldCategory.
  ///
  /// In id, this message translates to:
  /// **'Kategori'**
  String get fieldCategory;

  /// No description provided for @fieldAmount.
  ///
  /// In id, this message translates to:
  /// **'Nominal'**
  String get fieldAmount;

  /// No description provided for @hintAmountLarge.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 1.250.000'**
  String get hintAmountLarge;

  /// No description provided for @hintAmountMedium.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 250.000'**
  String get hintAmountMedium;

  /// No description provided for @hintAmountMillion.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 1.000.000'**
  String get hintAmountMillion;

  /// No description provided for @fieldDescription.
  ///
  /// In id, this message translates to:
  /// **'Keterangan'**
  String get fieldDescription;

  /// No description provided for @hintPortalRepair.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Perbaikan palang portal gerbang'**
  String get hintPortalRepair;

  /// No description provided for @fieldNote.
  ///
  /// In id, this message translates to:
  /// **'Catatan'**
  String get fieldNote;

  /// No description provided for @fieldBankOrCashBalance.
  ///
  /// In id, this message translates to:
  /// **'Saldo mutasi bank / hitung fisik'**
  String get fieldBankOrCashBalance;

  /// No description provided for @fieldDiscrepancyNote.
  ///
  /// In id, this message translates to:
  /// **'Catatan selisih (bila ada)'**
  String get fieldDiscrepancyNote;

  /// No description provided for @fieldSelectGuard.
  ///
  /// In id, this message translates to:
  /// **'Pilih satpam'**
  String get fieldSelectGuard;

  /// No description provided for @fieldInstructionForGuard.
  ///
  /// In id, this message translates to:
  /// **'Arahan untuk satpam'**
  String get fieldInstructionForGuard;

  /// No description provided for @hintFixedNormal.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Sudah diperbaiki dan berfungsi normal'**
  String get hintFixedNormal;

  /// No description provided for @fieldAnnouncementTitle.
  ///
  /// In id, this message translates to:
  /// **'Judul pengumuman'**
  String get fieldAnnouncementTitle;

  /// No description provided for @fieldAnnouncementBody.
  ///
  /// In id, this message translates to:
  /// **'Isi pengumuman'**
  String get fieldAnnouncementBody;

  /// No description provided for @fieldPosition.
  ///
  /// In id, this message translates to:
  /// **'Jabatan'**
  String get fieldPosition;

  /// No description provided for @fieldSuccessorAdminName.
  ///
  /// In id, this message translates to:
  /// **'Nama pengurus penerus'**
  String get fieldSuccessorAdminName;

  /// No description provided for @fieldBalanceVerificationNote.
  ///
  /// In id, this message translates to:
  /// **'Catatan verifikasi saldo / selisih'**
  String get fieldBalanceVerificationNote;

  /// No description provided for @hintCsvHouses.
  ///
  /// In id, this message translates to:
  /// **'A,15,Gang Melati'**
  String get hintCsvHouses;

  /// No description provided for @fieldFullName.
  ///
  /// In id, this message translates to:
  /// **'Nama lengkap'**
  String get fieldFullName;

  /// No description provided for @hintGuardName.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Pak Agus'**
  String get hintGuardName;

  /// No description provided for @fieldPhoneNumber.
  ///
  /// In id, this message translates to:
  /// **'Nomor HP'**
  String get fieldPhoneNumber;

  /// No description provided for @fieldGuardName.
  ///
  /// In id, this message translates to:
  /// **'Nama satpam'**
  String get fieldGuardName;

  /// No description provided for @fieldGuardWhatsappOptional.
  ///
  /// In id, this message translates to:
  /// **'Nomor WA satpam (opsional)'**
  String get fieldGuardWhatsappOptional;

  /// No description provided for @fieldCheckpointName.
  ///
  /// In id, this message translates to:
  /// **'Nama titik'**
  String get fieldCheckpointName;

  /// No description provided for @hintCheckpointName.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Gang Mawar'**
  String get hintCheckpointName;

  /// No description provided for @fieldBankName.
  ///
  /// In id, this message translates to:
  /// **'Nama bank'**
  String get fieldBankName;

  /// No description provided for @hintBankName.
  ///
  /// In id, this message translates to:
  /// **'Contoh: BCA'**
  String get hintBankName;

  /// No description provided for @fieldAccountNumber.
  ///
  /// In id, this message translates to:
  /// **'Nomor rekening'**
  String get fieldAccountNumber;

  /// No description provided for @fieldAccountHolder.
  ///
  /// In id, this message translates to:
  /// **'Atas nama'**
  String get fieldAccountHolder;

  /// No description provided for @fieldMergePrimaryHouse.
  ///
  /// In id, this message translates to:
  /// **'Gabung ke rumah utama (2 kavling = 1)'**
  String get fieldMergePrimaryHouse;

  /// No description provided for @fieldSearchHouseOrResident.
  ///
  /// In id, this message translates to:
  /// **'Cari nomor rumah atau nama warga'**
  String get fieldSearchHouseOrResident;

  /// No description provided for @fieldNewMonthlyRate.
  ///
  /// In id, this message translates to:
  /// **'Tarif baru per bulan'**
  String get fieldNewMonthlyRate;

  /// No description provided for @hintNewMonthlyRate.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 120.000'**
  String get hintNewMonthlyRate;

  /// No description provided for @fieldDuesName.
  ///
  /// In id, this message translates to:
  /// **'Nama iuran'**
  String get fieldDuesName;

  /// No description provided for @fieldMonthlyAmountPerHouse.
  ///
  /// In id, this message translates to:
  /// **'Nominal per rumah per bulan'**
  String get fieldMonthlyAmountPerHouse;

  /// No description provided for @hintSpecialDuesAmount.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 50.000'**
  String get hintSpecialDuesAmount;

  /// No description provided for @fieldPasteBankCsv.
  ///
  /// In id, this message translates to:
  /// **'Tempel CSV / mutasi rekening BCA'**
  String get fieldPasteBankCsv;

  /// No description provided for @fieldAdditionalNoteOptional.
  ///
  /// In id, this message translates to:
  /// **'Catatan tambahan (opsional)'**
  String get fieldAdditionalNoteOptional;

  /// No description provided for @hintUniqueCodeShortfall.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Kurang kode unik Rp12'**
  String get hintUniqueCodeShortfall;

  /// No description provided for @takeFacePhotoTitle.
  ///
  /// In id, this message translates to:
  /// **'Ambil foto wajah'**
  String get takeFacePhotoTitle;

  /// No description provided for @takeFacePhotoSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Wajah menghadap kamera, tanpa topi/masker'**
  String get takeFacePhotoSubtitle;

  /// No description provided for @pickFromGalleryTitle.
  ///
  /// In id, this message translates to:
  /// **'Pilih dari galeri'**
  String get pickFromGalleryTitle;

  /// No description provided for @guardCheckInTitle.
  ///
  /// In id, this message translates to:
  /// **'Masuk shift satpam'**
  String get guardCheckInTitle;

  /// No description provided for @dialogRecordExpenseTitle.
  ///
  /// In id, this message translates to:
  /// **'Catat pengeluaran'**
  String get dialogRecordExpenseTitle;

  /// No description provided for @dialogRecordOtherIncomeTitle.
  ///
  /// In id, this message translates to:
  /// **'Catat pemasukan lain'**
  String get dialogRecordOtherIncomeTitle;

  /// No description provided for @dialogAccountTransferTitle.
  ///
  /// In id, this message translates to:
  /// **'Transfer antar rekening'**
  String get dialogAccountTransferTitle;

  /// No description provided for @dialogReconcileBalanceTitle.
  ///
  /// In id, this message translates to:
  /// **'Rekonsiliasi saldo'**
  String get dialogReconcileBalanceTitle;

  /// No description provided for @dialogAssignToGuardTitle.
  ///
  /// In id, this message translates to:
  /// **'Tugaskan ke satpam'**
  String get dialogAssignToGuardTitle;

  /// No description provided for @markImportantAnnouncement.
  ///
  /// In id, this message translates to:
  /// **'Tandai pengumuman penting'**
  String get markImportantAnnouncement;

  /// No description provided for @flagCommunityVoting.
  ///
  /// In id, this message translates to:
  /// **'Kegiatan & Voting warga'**
  String get flagCommunityVoting;

  /// No description provided for @flagGateGuestbook.
  ///
  /// In id, this message translates to:
  /// **'Buku tamu di pos gerbang'**
  String get flagGateGuestbook;

  /// No description provided for @flagEntrustedHouses.
  ///
  /// In id, this message translates to:
  /// **'Titip Rumah'**
  String get flagEntrustedHouses;

  /// No description provided for @flagNeighborHelp.
  ///
  /// In id, this message translates to:
  /// **'Tolong-menolong & Pinjam Barang'**
  String get flagNeighborHelp;

  /// No description provided for @flagResidentDirectory.
  ///
  /// In id, this message translates to:
  /// **'Usaha Warga (Direktori)'**
  String get flagResidentDirectory;

  /// No description provided for @flagGangCompetition.
  ///
  /// In id, this message translates to:
  /// **'Lomba Gang & Hadiah Warga Teraktif'**
  String get flagGangCompetition;

  /// No description provided for @flagNightWatchNews.
  ///
  /// In id, this message translates to:
  /// **'Ronda Warga & Kabar Warga'**
  String get flagNightWatchNews;

  /// No description provided for @flagCommitteeAppreciation.
  ///
  /// In id, this message translates to:
  /// **'Apresiasi Pengurus (Warga ke Pengurus)'**
  String get flagCommitteeAppreciation;

  /// No description provided for @dialogAddGuardTitle.
  ///
  /// In id, this message translates to:
  /// **'Tambah satpam'**
  String get dialogAddGuardTitle;

  /// No description provided for @dialogCreateSpecialDuesTitle.
  ///
  /// In id, this message translates to:
  /// **'Buat iuran tambahan'**
  String get dialogCreateSpecialDuesTitle;

  /// No description provided for @dialogDuesPeriodTitle.
  ///
  /// In id, this message translates to:
  /// **'Perpanjang masa berlaku iuran'**
  String get dialogDuesPeriodTitle;

  /// No description provided for @dialogRegistrationRejectedTitle.
  ///
  /// In id, this message translates to:
  /// **'Pendaftaran ditolak'**
  String get dialogRegistrationRejectedTitle;

  /// No description provided for @adminAuditLogTitle.
  ///
  /// In id, this message translates to:
  /// **'Log Audit Pengurus'**
  String get adminAuditLogTitle;

  /// No description provided for @dialogNotYouCheckInTitle.
  ///
  /// In id, this message translates to:
  /// **'Bukan Anda yang masuk shift?'**
  String get dialogNotYouCheckInTitle;

  /// No description provided for @cashAdvanceShortTitle.
  ///
  /// In id, this message translates to:
  /// **'Kasbon'**
  String get cashAdvanceShortTitle;

  /// No description provided for @dialogAddVehicleTitle.
  ///
  /// In id, this message translates to:
  /// **'Tambah kendaraan rumah'**
  String get dialogAddVehicleTitle;

  /// No description provided for @dialogDeleteAccountTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus akun & data pribadi?'**
  String get dialogDeleteAccountTitle;

  /// No description provided for @registerHouseTitle.
  ///
  /// In id, this message translates to:
  /// **'Daftarkan rumah Anda'**
  String get registerHouseTitle;

  /// No description provided for @waitingApprovalTitle.
  ///
  /// In id, this message translates to:
  /// **'Menunggu persetujuan'**
  String get waitingApprovalTitle;

  /// No description provided for @fieldOpeningAccount.
  ///
  /// In id, this message translates to:
  /// **'Rekening'**
  String get fieldOpeningAccount;

  /// No description provided for @fieldOpeningAmount.
  ///
  /// In id, this message translates to:
  /// **'Saldo (Rp)'**
  String get fieldOpeningAmount;

  /// No description provided for @hintOpeningAmount.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 2500000'**
  String get hintOpeningAmount;

  /// No description provided for @openingEstimatedTitle.
  ///
  /// In id, this message translates to:
  /// **'Masih perkiraan'**
  String get openingEstimatedTitle;

  /// No description provided for @fieldLinkTitle.
  ///
  /// In id, this message translates to:
  /// **'Judul'**
  String get fieldLinkTitle;

  /// No description provided for @fieldEmergencyContactName.
  ///
  /// In id, this message translates to:
  /// **'Nama kontak darurat'**
  String get fieldEmergencyContactName;

  /// No description provided for @fieldEmergencyContactPhone.
  ///
  /// In id, this message translates to:
  /// **'Nomor kontak darurat'**
  String get fieldEmergencyContactPhone;

  /// No description provided for @profileWaReminderTitle.
  ///
  /// In id, this message translates to:
  /// **'Pengingat iuran lewat WhatsApp'**
  String get profileWaReminderTitle;

  /// No description provided for @profileWaReminderSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Dikirim menjelang jatuh tempo.'**
  String get profileWaReminderSubtitle;

  /// No description provided for @profileCompletionTitle.
  ///
  /// In id, this message translates to:
  /// **'Lengkapi data diri'**
  String get profileCompletionTitle;

  /// No description provided for @removeReasonLabel.
  ///
  /// In id, this message translates to:
  /// **'Alasan'**
  String get removeReasonLabel;

  /// No description provided for @rejectReasonLabel.
  ///
  /// In id, this message translates to:
  /// **'Alasan penolakan'**
  String get rejectReasonLabel;

  /// No description provided for @rotateCodeDialogTitle.
  ///
  /// In id, this message translates to:
  /// **'Ganti kode komplek?'**
  String get rotateCodeDialogTitle;

  /// No description provided for @complexSetupTitle.
  ///
  /// In id, this message translates to:
  /// **'Persiapan komplek'**
  String get complexSetupTitle;

  /// No description provided for @payMonthsLabel.
  ///
  /// In id, this message translates to:
  /// **'Pilih jumlah bulan'**
  String get payMonthsLabel;

  /// No description provided for @payMonthsChip.
  ///
  /// In id, this message translates to:
  /// **'{count} bln'**
  String payMonthsChip(int count);

  /// No description provided for @payMonthsNotIssued.
  ///
  /// In id, this message translates to:
  /// **'Baru {count} bulan tagihan yang terbit; bulan berikutnya belum bisa dibayar di muka.'**
  String payMonthsNotIssued(int count);

  /// No description provided for @payMonthsPending.
  ///
  /// In id, this message translates to:
  /// **'{months} sedang diverifikasi bendahara.'**
  String payMonthsPending(String months);

  /// No description provided for @payBankLabel.
  ///
  /// In id, this message translates to:
  /// **'Rekening tujuan komplek'**
  String get payBankLabel;

  /// No description provided for @payExactNominalLabel.
  ///
  /// In id, this message translates to:
  /// **'Transfer persis nominal ini'**
  String get payExactNominalLabel;

  /// No description provided for @payCopyBtn.
  ///
  /// In id, this message translates to:
  /// **'Salin'**
  String get payCopyBtn;

  /// No description provided for @payAccountCopied.
  ///
  /// In id, this message translates to:
  /// **'Nomor rekening {bank} disalin.'**
  String payAccountCopied(String bank);

  /// No description provided for @payCopyAccountTooltip.
  ///
  /// In id, this message translates to:
  /// **'Salin nomor rekening'**
  String get payCopyAccountTooltip;

  /// No description provided for @payCopied.
  ///
  /// In id, this message translates to:
  /// **'Nominal {amount} disalin.'**
  String payCopied(String amount);

  /// No description provided for @payDestination.
  ///
  /// In id, this message translates to:
  /// **'Tujuan: {bank} a.n. {holder}'**
  String payDestination(String bank, String holder);

  /// No description provided for @payUniqueCode.
  ///
  /// In id, this message translates to:
  /// **'Kode unik +Rp{code}'**
  String payUniqueCode(String code);

  /// No description provided for @payCreditApplied.
  ///
  /// In id, this message translates to:
  /// **'Sudah dipotong saldo titipan {amount}'**
  String payCreditApplied(String amount);

  /// No description provided for @payProofTitle.
  ///
  /// In id, this message translates to:
  /// **'Bukti transfer & nominal'**
  String get payProofTitle;

  /// No description provided for @payNeedsAction.
  ///
  /// In id, this message translates to:
  /// **'Perlu aksi Anda'**
  String get payNeedsAction;

  /// No description provided for @payGalleryBtn.
  ///
  /// In id, this message translates to:
  /// **'Galeri'**
  String get payGalleryBtn;

  /// No description provided for @payCameraBtn.
  ///
  /// In id, this message translates to:
  /// **'Kamera'**
  String get payCameraBtn;

  /// No description provided for @payManyBtn.
  ///
  /// In id, this message translates to:
  /// **'Banyak'**
  String get payManyBtn;

  /// No description provided for @payManyCount.
  ///
  /// In id, this message translates to:
  /// **'+ ({count}/10)'**
  String payManyCount(int count);

  /// No description provided for @payScanning.
  ///
  /// In id, this message translates to:
  /// **'Memindai teks bukti transfer...'**
  String get payScanning;

  /// No description provided for @payNoProofYet.
  ///
  /// In id, this message translates to:
  /// **'Belum ada bukti transfer, ketuk Galeri/Kamera'**
  String get payNoProofYet;

  /// No description provided for @payProofAttached.
  ///
  /// In id, this message translates to:
  /// **'Bukti terlampir'**
  String get payProofAttached;

  /// No description provided for @payProofView.
  ///
  /// In id, this message translates to:
  /// **'Lihat'**
  String get payProofView;

  /// No description provided for @payOcrUnread.
  ///
  /// In id, this message translates to:
  /// **'Nominal belum terbaca otomatis, isi jumlah di bawah'**
  String get payOcrUnread;

  /// No description provided for @payOcrDetails.
  ///
  /// In id, this message translates to:
  /// **'{amount} · {date} · Ref {ref} · {status}'**
  String payOcrDetails(String amount, String date, String ref, String status);

  /// No description provided for @payOcrStatusSucceeded.
  ///
  /// In id, this message translates to:
  /// **'Berhasil'**
  String get payOcrStatusSucceeded;

  /// No description provided for @payOcrStatusInProgress.
  ///
  /// In id, this message translates to:
  /// **'Dalam proses'**
  String get payOcrStatusInProgress;

  /// No description provided for @payOcrStatusFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal'**
  String get payOcrStatusFailed;

  /// No description provided for @payOcrStatusManual.
  ///
  /// In id, this message translates to:
  /// **'Perlu cek manual'**
  String get payOcrStatusManual;

  /// No description provided for @payDateUnread.
  ///
  /// In id, this message translates to:
  /// **'Tanggal tidak terbaca'**
  String get payDateUnread;

  /// No description provided for @payRemoveProof.
  ///
  /// In id, this message translates to:
  /// **'Hapus bukti'**
  String get payRemoveProof;

  /// No description provided for @payRescanOcr.
  ///
  /// In id, this message translates to:
  /// **'Pindai ulang'**
  String get payRescanOcr;

  /// No description provided for @payProofLabel.
  ///
  /// In id, this message translates to:
  /// **'Bukti transfer {house}'**
  String payProofLabel(String house);

  /// No description provided for @payProofAmountSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Jumlah {amount}'**
  String payProofAmountSubtitle(String amount);

  /// No description provided for @payAmountLabel.
  ///
  /// In id, this message translates to:
  /// **'Jumlah yang ditransfer *'**
  String get payAmountLabel;

  /// No description provided for @payMinAmount.
  ///
  /// In id, this message translates to:
  /// **'Min. {amount}'**
  String payMinAmount(String amount);

  /// No description provided for @payNoteHint.
  ///
  /// In id, this message translates to:
  /// **'Catatan (opsional, mis. sudah termasuk kebersihan)'**
  String get payNoteHint;

  /// No description provided for @paySubmitBtn.
  ///
  /// In id, this message translates to:
  /// **'Kirim bukti bayar'**
  String get paySubmitBtn;

  /// No description provided for @payHintNoProofNoAmount.
  ///
  /// In id, this message translates to:
  /// **'Lampirkan bukti transfer dan isi jumlah minimal {amount}.'**
  String payHintNoProofNoAmount(String amount);

  /// No description provided for @payHintNoProof.
  ///
  /// In id, this message translates to:
  /// **'Lampirkan bukti transfer (Galeri atau Kamera) terlebih dahulu.'**
  String get payHintNoProof;

  /// No description provided for @payHintOcrFailed.
  ///
  /// In id, this message translates to:
  /// **'Struk menunjukkan transfer GAGAL. Lampirkan bukti transfer yang berhasil.'**
  String get payHintOcrFailed;

  /// No description provided for @payHintBatchMissing.
  ///
  /// In id, this message translates to:
  /// **'Isi nominal di setiap struk terlebih dahulu.'**
  String get payHintBatchMissing;

  /// No description provided for @payHintBatchBelowMin.
  ///
  /// In id, this message translates to:
  /// **'Total semua struk minimal {amount} sesuai total tagihan.'**
  String payHintBatchBelowMin(String amount);

  /// No description provided for @payHintBelowMin.
  ///
  /// In id, this message translates to:
  /// **'Jumlah transfer minimal {amount} sesuai total tagihan. Transfer lebih dari sekali? Pakai \"Banyak\".'**
  String payHintBelowMin(String amount);

  /// No description provided for @payWarnReused.
  ///
  /// In id, this message translates to:
  /// **'Foto bukti ini pernah dikirim sebelumnya. Pastikan bukan struk lama; bendahara akan memeriksanya.'**
  String get payWarnReused;

  /// No description provided for @payWarnInProgress.
  ///
  /// In id, this message translates to:
  /// **'Struk berstatus \"Dalam proses\". Pastikan transfer sudah berhasil sebelum mengirim.'**
  String get payWarnInProgress;

  /// No description provided for @payWarnOcrMismatch.
  ///
  /// In id, this message translates to:
  /// **'Nominal di struk ({amount}) berbeda dengan yang Anda isi. Bendahara akan mencocokkan manual.'**
  String payWarnOcrMismatch(String amount);

  /// No description provided for @payWarnNoUniqueCode.
  ///
  /// In id, this message translates to:
  /// **'Tanpa kode unik +Rp{code}, bendahara mencocokkan transfer secara manual sehingga verifikasi bisa lebih lama.'**
  String payWarnNoUniqueCode(String code);

  /// No description provided for @payWarnDateFuture.
  ///
  /// In id, this message translates to:
  /// **'Tanggal struk ({date}) ada di masa depan. Pastikan foto yang benar; bendahara akan memeriksanya.'**
  String payWarnDateFuture(String date);

  /// No description provided for @payWarnDateOld.
  ///
  /// In id, this message translates to:
  /// **'Tanggal struk ({date}) jauh sebelum tagihan {month}. Pastikan bukan struk lama; bendahara akan memeriksanya.'**
  String payWarnDateOld(String date, String month);

  /// No description provided for @payWarnOtherAccount.
  ///
  /// In id, this message translates to:
  /// **'Struk sepertinya ke rekening {account}, bukan rekening yang dipilih.'**
  String payWarnOtherAccount(String account);

  /// No description provided for @paySwitchAccountBtn.
  ///
  /// In id, this message translates to:
  /// **'Pilih {account}'**
  String paySwitchAccountBtn(String account);

  /// No description provided for @payOverpaid.
  ///
  /// In id, this message translates to:
  /// **'Kelebihan {amount} masuk saldo titipan rumah setelah diverifikasi.'**
  String payOverpaid(String amount);

  /// No description provided for @payOverpayTitle.
  ///
  /// In id, this message translates to:
  /// **'Jumlah transfer jauh di atas tagihan'**
  String get payOverpayTitle;

  /// No description provided for @payOverpayBody.
  ///
  /// In id, this message translates to:
  /// **'Anda mengisi {amount}, sedangkan tagihan {bill}. Kalau benar, kelebihannya masuk saldo titipan rumah setelah diverifikasi bendahara.'**
  String payOverpayBody(String amount, String bill);

  /// No description provided for @payOverpayFix.
  ///
  /// In id, this message translates to:
  /// **'Perbaiki jumlah'**
  String get payOverpayFix;

  /// No description provided for @payOverpayConfirm.
  ///
  /// In id, this message translates to:
  /// **'Ya, benar'**
  String get payOverpayConfirm;

  /// No description provided for @paySubmitted.
  ///
  /// In id, this message translates to:
  /// **'Bukti terkirim! Status tagihan menunggu verifikasi.'**
  String get paySubmitted;

  /// No description provided for @paySubmittedOffline.
  ///
  /// In id, this message translates to:
  /// **'Bukti tersimpan di HP dan akan dikirim otomatis saat online.'**
  String get paySubmittedOffline;

  /// No description provided for @payNoAccount.
  ///
  /// In id, this message translates to:
  /// **'Rekening tujuan transfer belum diisi pengurus. Sementara ini iuran dibayar tunai ke pengurus dan dicatat di aplikasi.'**
  String get payNoAccount;

  /// No description provided for @payNothingDue.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada tagihan yang perlu dibayar saat ini.'**
  String get payNothingDue;

  /// No description provided for @payNothingDuePending.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada tagihan lain yang perlu dibayar. {note}'**
  String payNothingDuePending(String note);

  /// No description provided for @payCoveredByCredit.
  ///
  /// In id, this message translates to:
  /// **'Tagihan {months} sudah tertutup saldo titipan rumah ({amount}). Tidak perlu transfer.'**
  String payCoveredByCredit(String months, String amount);

  /// No description provided for @payBatchTotal.
  ///
  /// In id, this message translates to:
  /// **'Jumlah yang ditransfer ({count} struk)'**
  String payBatchTotal(int count);

  /// No description provided for @payBatchMinMet.
  ///
  /// In id, this message translates to:
  /// **'Min. {amount} terpenuhi'**
  String payBatchMinMet(String amount);

  /// No description provided for @payBatchShort.
  ///
  /// In id, this message translates to:
  /// **'Kurang {amount} dari tagihan'**
  String payBatchShort(String amount);

  /// No description provided for @payBatchReceiptTitle.
  ///
  /// In id, this message translates to:
  /// **'Struk #{index} · {date} · {status}'**
  String payBatchReceiptTitle(int index, String date, String status);

  /// No description provided for @payBatchDateAuto.
  ///
  /// In id, this message translates to:
  /// **'Tanggal otomatis'**
  String get payBatchDateAuto;

  /// No description provided for @payBatchOcrAmount.
  ///
  /// In id, this message translates to:
  /// **'OCR: {amount}'**
  String payBatchOcrAmount(String amount);

  /// No description provided for @payBatchOcrUnread.
  ///
  /// In id, this message translates to:
  /// **'Nominal tidak terbaca · isi manual'**
  String get payBatchOcrUnread;

  /// No description provided for @payBatchRemove.
  ///
  /// In id, this message translates to:
  /// **'Hapus struk'**
  String get payBatchRemove;

  /// No description provided for @payDuplicatesSkipped.
  ///
  /// In id, this message translates to:
  /// **'{count} foto duplikat dilewati otomatis.'**
  String payDuplicatesSkipped(int count);

  /// No description provided for @unsyncedQueueLogoutTitle.
  ///
  /// In id, this message translates to:
  /// **'Ada data belum terkirim'**
  String get unsyncedQueueLogoutTitle;

  /// No description provided for @unsyncedQueueLogoutBody.
  ///
  /// In id, this message translates to:
  /// **'Masih ada {count} data offline yang belum terkirim ke server. Data itu tetap disimpan di HP ini dan terkirim otomatis saat Anda masuk lagi dengan akun yang sama. Akun lain tidak bisa melihat atau mengirimnya. Kalau tidak masuk lagi dalam 30 hari, data itu dihapus.'**
  String unsyncedQueueLogoutBody(int count);

  /// No description provided for @unsyncedQueueLogoutConfirm.
  ///
  /// In id, this message translates to:
  /// **'Tetap keluar'**
  String get unsyncedQueueLogoutConfirm;

  /// No description provided for @fieldHouseWatchSelectHouse.
  ///
  /// In id, this message translates to:
  /// **'Pilih rumah'**
  String get fieldHouseWatchSelectHouse;

  /// No description provided for @fieldHouseWatchEmergencyContactOptional.
  ///
  /// In id, this message translates to:
  /// **'Kontak darurat (opsional)'**
  String get fieldHouseWatchEmergencyContactOptional;

  /// No description provided for @hintHouseWatchEmergencyContact.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 0812xxxx atau keluarga di blok sebelah'**
  String get hintHouseWatchEmergencyContact;

  /// No description provided for @fieldHouseWatchNotesOptional.
  ///
  /// In id, this message translates to:
  /// **'Catatan untuk satpam (opsional)'**
  String get fieldHouseWatchNotesOptional;

  /// No description provided for @hintHouseWatchNotes.
  ///
  /// In id, this message translates to:
  /// **'Contoh: lampu teras otomatis nyala, kunci dititip kerabat'**
  String get hintHouseWatchNotes;

  /// No description provided for @fieldGuardPinOptional.
  ///
  /// In id, this message translates to:
  /// **'PIN 6 angka (opsional — kosongkan untuk acak otomatis)'**
  String get fieldGuardPinOptional;

  /// No description provided for @hintGuardPinExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 739204'**
  String get hintGuardPinExample;

  /// No description provided for @fieldGuardNewPinSixDigits.
  ///
  /// In id, this message translates to:
  /// **'PIN baru 6 angka'**
  String get fieldGuardNewPinSixDigits;

  /// No description provided for @adminAddGuardTitle.
  ///
  /// In id, this message translates to:
  /// **'Tambah satpam'**
  String get adminAddGuardTitle;

  /// No description provided for @adminPosQrTitle.
  ///
  /// In id, this message translates to:
  /// **'Buat QR HP Pos'**
  String get adminPosQrTitle;

  /// No description provided for @adminPublishScheduleTitle.
  ///
  /// In id, this message translates to:
  /// **'Terbitkan jadwal shift'**
  String get adminPublishScheduleTitle;

  /// No description provided for @cancelRegistrationBtn.
  ///
  /// In id, this message translates to:
  /// **'Batalkan pendaftaran'**
  String get cancelRegistrationBtn;

  /// No description provided for @cancelRegistrationConfirmTitle.
  ///
  /// In id, this message translates to:
  /// **'Batalkan pendaftaran rumah?'**
  String get cancelRegistrationConfirmTitle;

  /// No description provided for @cancelRegistrationConfirmBody.
  ///
  /// In id, this message translates to:
  /// **'Pengajuan rumah Anda akan dibatalkan sehingga Anda dapat mendaftar di komplek lain atau memulai ulang.'**
  String get cancelRegistrationConfirmBody;

  /// No description provided for @cancelRegistrationConfirmAction.
  ///
  /// In id, this message translates to:
  /// **'Ya, batalkan'**
  String get cancelRegistrationConfirmAction;

  /// No description provided for @cancellingRegistrationLabel.
  ///
  /// In id, this message translates to:
  /// **'Membatalkan...'**
  String get cancellingRegistrationLabel;

  /// No description provided for @editShortLabel.
  ///
  /// In id, this message translates to:
  /// **'Ubah'**
  String get editShortLabel;

  /// No description provided for @addShortLabel.
  ///
  /// In id, this message translates to:
  /// **'Tambah'**
  String get addShortLabel;

  /// No description provided for @registeredVehiclesCount.
  ///
  /// In id, this message translates to:
  /// **'Kendaraan terdaftar ({count})'**
  String registeredVehiclesCount(int count);

  /// No description provided for @uniqueCodeLabel.
  ///
  /// In id, this message translates to:
  /// **'Kode unik'**
  String get uniqueCodeLabel;

  /// No description provided for @pointsOutOfMax.
  ///
  /// In id, this message translates to:
  /// **'{points} / {max} poin'**
  String pointsOutOfMax(int points, int max);

  /// No description provided for @fieldVehicleType.
  ///
  /// In id, this message translates to:
  /// **'Jenis kendaraan'**
  String get fieldVehicleType;

  /// No description provided for @vehicleTypeCar.
  ///
  /// In id, this message translates to:
  /// **'Mobil'**
  String get vehicleTypeCar;

  /// No description provided for @vehicleTypeMotorcycle.
  ///
  /// In id, this message translates to:
  /// **'Motor'**
  String get vehicleTypeMotorcycle;

  /// No description provided for @fieldVehicleBrandModel.
  ///
  /// In id, this message translates to:
  /// **'Merek / model'**
  String get fieldVehicleBrandModel;

  /// No description provided for @hintVehicleBrandModel.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Avanza, Beat'**
  String get hintVehicleBrandModel;

  /// No description provided for @dialogRemoveVehicleTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus kendaraan?'**
  String get dialogRemoveVehicleTitle;

  /// No description provided for @dialogRemoveVehicleBody.
  ///
  /// In id, this message translates to:
  /// **'Hapus {plate} ({model}) dari daftar kendaraan rumah Anda?'**
  String dialogRemoveVehicleBody(String plate, String model);

  /// No description provided for @vehicleRemovedSuccess.
  ///
  /// In id, this message translates to:
  /// **'Kendaraan dihapus.'**
  String get vehicleRemovedSuccess;

  /// No description provided for @saveShortLabel.
  ///
  /// In id, this message translates to:
  /// **'Simpan'**
  String get saveShortLabel;

  /// No description provided for @deleteShortLabel.
  ///
  /// In id, this message translates to:
  /// **'Hapus'**
  String get deleteShortLabel;

  /// No description provided for @caTitle.
  ///
  /// In id, this message translates to:
  /// **'Akses pengurus'**
  String get caTitle;

  /// No description provided for @caInfo.
  ///
  /// In id, this message translates to:
  /// **'Semua pengurus bisa mengatur semua fitur. Pengeluaran besar tetap perlu persetujuan pengurus kedua, dan tidak ada yang menyetujui pembayaran rumahnya sendiri.'**
  String get caInfo;

  /// No description provided for @caCanManage.
  ///
  /// In id, this message translates to:
  /// **'Bisa mengatur semua fitur'**
  String get caCanManage;

  /// No description provided for @caReadOnly.
  ///
  /// In id, this message translates to:
  /// **'Baca saja'**
  String get caReadOnly;

  /// No description provided for @caYou.
  ///
  /// In id, this message translates to:
  /// **'Anda'**
  String get caYou;

  /// No description provided for @caAuditorToggle.
  ///
  /// In id, this message translates to:
  /// **'Pemeriksa kas ikut mengatur'**
  String get caAuditorToggle;

  /// No description provided for @caAuditorToggleHelp.
  ///
  /// In id, this message translates to:
  /// **'Kalau mati, pemeriksa kas hanya bisa melihat dan menandai pemeriksaan laporan.'**
  String get caAuditorToggleHelp;

  /// No description provided for @caAuditorOn.
  ///
  /// In id, this message translates to:
  /// **'Pemeriksa kas sekarang bisa mengatur semua fitur.'**
  String get caAuditorOn;

  /// No description provided for @caAuditorOff.
  ///
  /// In id, this message translates to:
  /// **'Pemeriksa kas kembali baca saja.'**
  String get caAuditorOff;

  /// No description provided for @caRemoveAction.
  ///
  /// In id, this message translates to:
  /// **'Berhentikan'**
  String get caRemoveAction;

  /// No description provided for @caRemoveTitle.
  ///
  /// In id, this message translates to:
  /// **'Berhentikan {name}?'**
  String caRemoveTitle(String name);

  /// No description provided for @caRemoveBody.
  ///
  /// In id, this message translates to:
  /// **'Usulan ini perlu disetujui pengurus lain dalam 7 hari. Setelah disetujui, akses pengurus {name} langsung berhenti.'**
  String caRemoveBody(String name);

  /// No description provided for @caReasonLabel.
  ///
  /// In id, this message translates to:
  /// **'Alasan'**
  String get caReasonLabel;

  /// No description provided for @caReasonHint.
  ///
  /// In id, this message translates to:
  /// **'Contoh: tidak aktif tiga bulan'**
  String get caReasonHint;

  /// No description provided for @caReasonTooShort.
  ///
  /// In id, this message translates to:
  /// **'Tulis alasan minimal 5 huruf.'**
  String get caReasonTooShort;

  /// No description provided for @caSendProposal.
  ///
  /// In id, this message translates to:
  /// **'Kirim usulan'**
  String get caSendProposal;

  /// No description provided for @caProposalSent.
  ///
  /// In id, this message translates to:
  /// **'Usulan dikirim. Menunggu persetujuan pengurus lain.'**
  String get caProposalSent;

  /// No description provided for @caResignAction.
  ///
  /// In id, this message translates to:
  /// **'Mundur dari pengurus'**
  String get caResignAction;

  /// No description provided for @caResignTitle.
  ///
  /// In id, this message translates to:
  /// **'Mundur dari pengurus?'**
  String get caResignTitle;

  /// No description provided for @caResignBody.
  ///
  /// In id, this message translates to:
  /// **'Akses pengurus Anda berhenti hari ini. Data yang sudah Anda catat tetap tersimpan.'**
  String get caResignBody;

  /// No description provided for @caResignConfirm.
  ///
  /// In id, this message translates to:
  /// **'Ya, mundur'**
  String get caResignConfirm;

  /// No description provided for @caResignDone.
  ///
  /// In id, this message translates to:
  /// **'Anda sudah mundur dari pengurus.'**
  String get caResignDone;

  /// No description provided for @caPendingTitle.
  ///
  /// In id, this message translates to:
  /// **'Usulan menunggu persetujuan'**
  String get caPendingTitle;

  /// No description provided for @caPendingItem.
  ///
  /// In id, this message translates to:
  /// **'{requester} mengusulkan memberhentikan {target}: {reason}'**
  String caPendingItem(String requester, String target, String reason);

  /// No description provided for @caApprove.
  ///
  /// In id, this message translates to:
  /// **'Setujui'**
  String get caApprove;

  /// No description provided for @caCancelProposal.
  ///
  /// In id, this message translates to:
  /// **'Batalkan'**
  String get caCancelProposal;

  /// No description provided for @caApproved.
  ///
  /// In id, this message translates to:
  /// **'Pemberhentian disetujui.'**
  String get caApproved;

  /// No description provided for @caCancelled.
  ///
  /// In id, this message translates to:
  /// **'Usulan dibatalkan.'**
  String get caCancelled;

  /// No description provided for @caDemoOnly.
  ///
  /// In id, this message translates to:
  /// **'Di mode demo, pemberhentian dan mundur tidak dijalankan.'**
  String get caDemoOnly;

  /// No description provided for @caLoadFailed.
  ///
  /// In id, this message translates to:
  /// **'Daftar pengurus belum bisa dimuat.'**
  String get caLoadFailed;

  /// No description provided for @caRetry.
  ///
  /// In id, this message translates to:
  /// **'Coba lagi'**
  String get caRetry;

  /// No description provided for @caApprovalProgress.
  ///
  /// In id, this message translates to:
  /// **'Sudah {count} dari {required} persetujuan.'**
  String caApprovalProgress(int count, int required);

  /// No description provided for @caEffectiveAt.
  ///
  /// In id, this message translates to:
  /// **'Berlaku {time} kecuali dibatalkan ketua.'**
  String caEffectiveAt(String time);

  /// No description provided for @caApprovalRecorded.
  ///
  /// In id, this message translates to:
  /// **'Persetujuan Anda dicatat.'**
  String get caApprovalRecorded;

  /// No description provided for @caKeepRoleAction.
  ///
  /// In id, this message translates to:
  /// **'Batalkan dengan alasan'**
  String get caKeepRoleAction;

  /// No description provided for @caKeepRoleTitle.
  ///
  /// In id, this message translates to:
  /// **'Batalkan pemberhentian Anda?'**
  String get caKeepRoleTitle;

  /// No description provided for @caKeepRoleBody.
  ///
  /// In id, this message translates to:
  /// **'Tulis alasannya. Alasan ini dikirim ke semua warga.'**
  String get caKeepRoleBody;

  /// No description provided for @caKeepRoleSend.
  ///
  /// In id, this message translates to:
  /// **'Batalkan pemberhentian'**
  String get caKeepRoleSend;

  /// No description provided for @hwResultSafe.
  ///
  /// In id, this message translates to:
  /// **'Aman'**
  String get hwResultSafe;

  /// No description provided for @hwResultIssue.
  ///
  /// In id, this message translates to:
  /// **'Ada kejanggalan'**
  String get hwResultIssue;

  /// No description provided for @hwIssueNoteLabel.
  ///
  /// In id, this message translates to:
  /// **'Apa yang janggal?'**
  String get hwIssueNoteLabel;

  /// No description provided for @hwIssueNoteHint.
  ///
  /// In id, this message translates to:
  /// **'Contoh: pintu samping terbuka'**
  String get hwIssueNoteHint;

  /// No description provided for @hwIssueNoteTooShort.
  ///
  /// In id, this message translates to:
  /// **'Tulis apa yang janggal, minimal 5 huruf.'**
  String get hwIssueNoteTooShort;

  /// No description provided for @hwPhotoOptional.
  ///
  /// In id, this message translates to:
  /// **'Foto kondisi rumah (boleh dilewati)'**
  String get hwPhotoOptional;

  /// No description provided for @hwSaveCheck.
  ///
  /// In id, this message translates to:
  /// **'Simpan cek'**
  String get hwSaveCheck;

  /// No description provided for @hwSavedSafe.
  ///
  /// In id, this message translates to:
  /// **'Rumah {house} tercatat aman.'**
  String hwSavedSafe(String house);

  /// No description provided for @hwSavedIssue.
  ///
  /// In id, this message translates to:
  /// **'Kejanggalan di rumah {house} tercatat. Penghuni dan pengurus sudah dikabari.'**
  String hwSavedIssue(String house);

  /// No description provided for @hwContactTitle.
  ///
  /// In id, this message translates to:
  /// **'Kontak darurat'**
  String get hwContactTitle;

  /// No description provided for @hwContactBody.
  ///
  /// In id, this message translates to:
  /// **'Hubungi {contact} kalau perlu bantuan penghuni.'**
  String hwContactBody(String contact);

  /// No description provided for @hwContactEmpty.
  ///
  /// In id, this message translates to:
  /// **'Penghuni tidak meninggalkan kontak darurat. Hubungi pengurus.'**
  String get hwContactEmpty;

  /// No description provided for @hwContactFailed.
  ///
  /// In id, this message translates to:
  /// **'Kontak darurat belum bisa dibuka. Hubungi pengurus.'**
  String get hwContactFailed;

  /// No description provided for @hwLastIssue.
  ///
  /// In id, this message translates to:
  /// **'Kejanggalan terakhir: {note}'**
  String hwLastIssue(String note);

  /// No description provided for @pdTitle.
  ///
  /// In id, this message translates to:
  /// **'HP Pos terpasang'**
  String get pdTitle;

  /// No description provided for @pdLimitNote.
  ///
  /// In id, this message translates to:
  /// **'Maksimal 5 HP Pos aktif per komplek.'**
  String get pdLimitNote;

  /// No description provided for @pdEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada HP Pos terpasang.'**
  String get pdEmpty;

  /// No description provided for @pdActive.
  ///
  /// In id, this message translates to:
  /// **'Aktif'**
  String get pdActive;

  /// No description provided for @pdRevoked.
  ///
  /// In id, this message translates to:
  /// **'Dicabut'**
  String get pdRevoked;

  /// No description provided for @pdLastSeen.
  ///
  /// In id, this message translates to:
  /// **'Terakhir aktif {when}'**
  String pdLastSeen(String when);

  /// No description provided for @pdPairedBy.
  ///
  /// In id, this message translates to:
  /// **'Dipasang oleh {name}'**
  String pdPairedBy(String name);

  /// No description provided for @pdRename.
  ///
  /// In id, this message translates to:
  /// **'Ganti nama'**
  String get pdRename;

  /// No description provided for @pdRevoke.
  ///
  /// In id, this message translates to:
  /// **'Cabut'**
  String get pdRevoke;

  /// No description provided for @pdRevokeTitle.
  ///
  /// In id, this message translates to:
  /// **'Cabut {label}?'**
  String pdRevokeTitle(String label);

  /// No description provided for @pdRevokeBody.
  ///
  /// In id, this message translates to:
  /// **'HP ini langsung keluar dari mode Pos. Untuk memakainya lagi, pasang ulang dengan QR baru.'**
  String get pdRevokeBody;

  /// No description provided for @pdRenameLabel.
  ///
  /// In id, this message translates to:
  /// **'Nama HP Pos'**
  String get pdRenameLabel;

  /// No description provided for @pdRenameHint.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Pos Gerbang Utara'**
  String get pdRenameHint;

  /// No description provided for @pdLabelInvalid.
  ///
  /// In id, this message translates to:
  /// **'Nama HP Pos 2 sampai 40 huruf.'**
  String get pdLabelInvalid;

  /// No description provided for @pdSave.
  ///
  /// In id, this message translates to:
  /// **'Simpan'**
  String get pdSave;

  /// No description provided for @pdRenamed.
  ///
  /// In id, this message translates to:
  /// **'Nama HP Pos disimpan.'**
  String get pdRenamed;

  /// No description provided for @pdRevokedDone.
  ///
  /// In id, this message translates to:
  /// **'HP Pos dicabut.'**
  String get pdRevokedDone;

  /// No description provided for @pdDemoOnly.
  ///
  /// In id, this message translates to:
  /// **'Di mode demo, daftar HP Pos tidak tersedia.'**
  String get pdDemoOnly;

  /// No description provided for @pdLoadFailed.
  ///
  /// In id, this message translates to:
  /// **'Daftar HP Pos belum bisa dimuat.'**
  String get pdLoadFailed;

  /// No description provided for @cwDraftRestored.
  ///
  /// In id, this message translates to:
  /// **'Isian Anda yang tadi sudah dipulihkan.'**
  String get cwDraftRestored;

  /// No description provided for @cwStartOver.
  ///
  /// In id, this message translates to:
  /// **'Mulai dari awal'**
  String get cwStartOver;

  /// No description provided for @cashAmountReceivedLabel.
  ///
  /// In id, this message translates to:
  /// **'Nominal diterima'**
  String get cashAmountReceivedLabel;

  /// No description provided for @cashReceiverLabel.
  ///
  /// In id, this message translates to:
  /// **'Penerima uang'**
  String get cashReceiverLabel;

  /// No description provided for @cashNotesOptionalLabel.
  ///
  /// In id, this message translates to:
  /// **'Catatan (opsional)'**
  String get cashNotesOptionalLabel;

  /// No description provided for @voidReasonLabel.
  ///
  /// In id, this message translates to:
  /// **'Alasan pembatalan'**
  String get voidReasonLabel;

  /// No description provided for @hintBankCsvExample.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 200012;TRSF CR BUDI A12'**
  String get hintBankCsvExample;

  /// No description provided for @hintSpecialDuesName.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Perbaikan jalan gang'**
  String get hintSpecialDuesName;

  /// No description provided for @hoTitle.
  ///
  /// In id, this message translates to:
  /// **'Serah terima jabatan'**
  String get hoTitle;

  /// No description provided for @hoInfo.
  ///
  /// In id, this message translates to:
  /// **'Serahkan jabatan ke warga lain. Penerus menerima dulu, lalu saldo dipindah dan dicocokkan sebelum jabatan berpindah.'**
  String get hoInfo;

  /// No description provided for @hoDemoNote.
  ///
  /// In id, this message translates to:
  /// **'Mode demo: penerus menerima dan saldo dipindah hanya di aplikasi sungguhan.'**
  String get hoDemoNote;

  /// No description provided for @hoHandOverRole.
  ///
  /// In id, this message translates to:
  /// **'Serahkan {role}'**
  String hoHandOverRole(String role);

  /// No description provided for @hoEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada serah terima.'**
  String get hoEmpty;

  /// No description provided for @hoLoadFailed.
  ///
  /// In id, this message translates to:
  /// **'Serah terima belum bisa dimuat.'**
  String get hoLoadFailed;

  /// No description provided for @hoPickInfo.
  ///
  /// In id, this message translates to:
  /// **'Pilih warga penerus. Ia perlu menerima dalam 7 hari.'**
  String get hoPickInfo;

  /// No description provided for @hoSearchHint.
  ///
  /// In id, this message translates to:
  /// **'Cari nama atau rumah'**
  String get hoSearchHint;

  /// No description provided for @hoNoCandidates.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada warga yang bisa dipilih.'**
  String get hoNoCandidates;

  /// No description provided for @hoAuditorConflict.
  ///
  /// In id, this message translates to:
  /// **'Pengurus pengelola tidak bisa jadi pemeriksa kas'**
  String get hoAuditorConflict;

  /// No description provided for @hoWillEndAuditor.
  ///
  /// In id, this message translates to:
  /// **'Jabatan pemeriksa kasnya berakhir bila menerima'**
  String get hoWillEndAuditor;

  /// No description provided for @hoNoteLabel.
  ///
  /// In id, this message translates to:
  /// **'Catatan untuk penerus (boleh kosong)'**
  String get hoNoteLabel;

  /// No description provided for @hoSend.
  ///
  /// In id, this message translates to:
  /// **'Kirim permintaan'**
  String get hoSend;

  /// No description provided for @hoSent.
  ///
  /// In id, this message translates to:
  /// **'Permintaan dikirim ke {name}. Berlaku 7 hari.'**
  String hoSent(String name);

  /// No description provided for @hoOfferHeader.
  ///
  /// In id, this message translates to:
  /// **'Tawaran jabatan pengurus'**
  String get hoOfferHeader;

  /// No description provided for @hoOfferTitle.
  ///
  /// In id, this message translates to:
  /// **'{from} ingin menyerahkan jabatan {role} kepada Anda.'**
  String hoOfferTitle(String from, String role);

  /// No description provided for @hoFromTo.
  ///
  /// In id, this message translates to:
  /// **'{role}: {from} ke {to}'**
  String hoFromTo(String role, String from, String to);

  /// No description provided for @hoNote.
  ///
  /// In id, this message translates to:
  /// **'Catatan: {note}'**
  String hoNote(String note);

  /// No description provided for @hoReason.
  ///
  /// In id, this message translates to:
  /// **'Alasan: {reason}'**
  String hoReason(String reason);

  /// No description provided for @hoExpires.
  ///
  /// In id, this message translates to:
  /// **'Berlaku sampai {date}'**
  String hoExpires(String date);

  /// No description provided for @hoReportTitle.
  ///
  /// In id, this message translates to:
  /// **'Laporan serah terima'**
  String get hoReportTitle;

  /// No description provided for @hoReportBalance.
  ///
  /// In id, this message translates to:
  /// **'Saldo di aplikasi: {amount}'**
  String hoReportBalance(String amount);

  /// No description provided for @hoReportPendingPayments.
  ///
  /// In id, this message translates to:
  /// **'{count} pembayaran warga belum diverifikasi'**
  String hoReportPendingPayments(int count);

  /// No description provided for @hoReportPendingExpenses.
  ///
  /// In id, this message translates to:
  /// **'{count} pengeluaran menunggu persetujuan'**
  String hoReportPendingExpenses(int count);

  /// No description provided for @hoReportCashAdvances.
  ///
  /// In id, this message translates to:
  /// **'{count} kasbon belum selesai'**
  String hoReportCashAdvances(int count);

  /// No description provided for @hoReportComplaints.
  ///
  /// In id, this message translates to:
  /// **'{count} keluhan yang ditugaskan masih terbuka'**
  String hoReportComplaints(int count);

  /// No description provided for @hoReportArrears.
  ///
  /// In id, this message translates to:
  /// **'{count} rumah menunggak'**
  String hoReportArrears(int count);

  /// No description provided for @hoAccept.
  ///
  /// In id, this message translates to:
  /// **'Terima'**
  String get hoAccept;

  /// No description provided for @hoReject.
  ///
  /// In id, this message translates to:
  /// **'Tolak'**
  String get hoReject;

  /// No description provided for @hoRejectTitle.
  ///
  /// In id, this message translates to:
  /// **'Tolak tawaran jabatan?'**
  String get hoRejectTitle;

  /// No description provided for @hoReasonLabel.
  ///
  /// In id, this message translates to:
  /// **'Alasan (boleh kosong)'**
  String get hoReasonLabel;

  /// No description provided for @hoAccepted.
  ///
  /// In id, this message translates to:
  /// **'Anda menerima. Berikutnya saldo dipindah dan dicocokkan.'**
  String get hoAccepted;

  /// No description provided for @hoAcceptedDone.
  ///
  /// In id, this message translates to:
  /// **'Jabatan sudah berpindah ke Anda.'**
  String get hoAcceptedDone;

  /// No description provided for @hoRejected.
  ///
  /// In id, this message translates to:
  /// **'Tawaran ditolak.'**
  String get hoRejected;

  /// No description provided for @hoCancel.
  ///
  /// In id, this message translates to:
  /// **'Batalkan'**
  String get hoCancel;

  /// No description provided for @hoCancelTitle.
  ///
  /// In id, this message translates to:
  /// **'Batalkan serah terima?'**
  String get hoCancelTitle;

  /// No description provided for @hoCancelled.
  ///
  /// In id, this message translates to:
  /// **'Serah terima dibatalkan.'**
  String get hoCancelled;

  /// No description provided for @hoAddAccount.
  ///
  /// In id, this message translates to:
  /// **'Daftarkan rekening penerima'**
  String get hoAddAccount;

  /// No description provided for @hoBankName.
  ///
  /// In id, this message translates to:
  /// **'Nama bank'**
  String get hoBankName;

  /// No description provided for @hoAccountNumber.
  ///
  /// In id, this message translates to:
  /// **'Nomor rekening'**
  String get hoAccountNumber;

  /// No description provided for @hoHolderName.
  ///
  /// In id, this message translates to:
  /// **'Nama pemilik rekening'**
  String get hoHolderName;

  /// No description provided for @hoAccountAdded.
  ///
  /// In id, this message translates to:
  /// **'Rekening penerima tercatat.'**
  String get hoAccountAdded;

  /// No description provided for @hoNeedsAccount.
  ///
  /// In id, this message translates to:
  /// **'Penerus perlu mendaftarkan rekening penerima sebelum saldo bank dipindah.'**
  String get hoNeedsAccount;

  /// No description provided for @hoLineApp.
  ///
  /// In id, this message translates to:
  /// **'{label}: saldo aplikasi {amount}'**
  String hoLineApp(String label, String amount);

  /// No description provided for @hoLineRecorded.
  ///
  /// In id, this message translates to:
  /// **'Dicatat dipindah {amount}'**
  String hoLineRecorded(String amount);

  /// No description provided for @hoLineConfirmed.
  ///
  /// In id, this message translates to:
  /// **'Diterima penerus {amount}'**
  String hoLineConfirmed(String amount);

  /// No description provided for @hoLineVariance.
  ///
  /// In id, this message translates to:
  /// **'Selisih {amount}'**
  String hoLineVariance(String amount);

  /// No description provided for @hoRecordTransfer.
  ///
  /// In id, this message translates to:
  /// **'Catat pemindahan'**
  String get hoRecordTransfer;

  /// No description provided for @hoRecordTitle.
  ///
  /// In id, this message translates to:
  /// **'Pindahkan saldo {label}'**
  String hoRecordTitle(String label);

  /// No description provided for @hoCashInfo.
  ///
  /// In id, this message translates to:
  /// **'Kas tunai diserahkan langsung. Foto berita acara hitung kas.'**
  String get hoCashInfo;

  /// No description provided for @hoBankInfo.
  ///
  /// In id, this message translates to:
  /// **'Transfer ke rekening penerus, lalu foto bukti transfernya.'**
  String get hoBankInfo;

  /// No description provided for @hoToAccount.
  ///
  /// In id, this message translates to:
  /// **'Ke rekening penerus'**
  String get hoToAccount;

  /// No description provided for @hoAmountLabel.
  ///
  /// In id, this message translates to:
  /// **'Jumlah dipindah (Rp)'**
  String get hoAmountLabel;

  /// No description provided for @hoAmountMax.
  ///
  /// In id, this message translates to:
  /// **'Paling banyak {amount}'**
  String hoAmountMax(String amount);

  /// No description provided for @hoProofTitle.
  ///
  /// In id, this message translates to:
  /// **'Foto bukti'**
  String get hoProofTitle;

  /// No description provided for @hoRecorded.
  ///
  /// In id, this message translates to:
  /// **'Pemindahan dicatat. Menunggu konfirmasi penerus.'**
  String get hoRecorded;

  /// No description provided for @hoConfirm.
  ///
  /// In id, this message translates to:
  /// **'Konfirmasi diterima'**
  String get hoConfirm;

  /// No description provided for @hoConfirmTitle.
  ///
  /// In id, this message translates to:
  /// **'Berapa yang Anda terima di {label}?'**
  String hoConfirmTitle(String label);

  /// No description provided for @hoReceivedLabel.
  ///
  /// In id, this message translates to:
  /// **'Jumlah diterima (Rp)'**
  String get hoReceivedLabel;

  /// No description provided for @hoReceivedHelp.
  ///
  /// In id, this message translates to:
  /// **'Isi sesuai mutasi rekening atau uang yang Anda hitung.'**
  String get hoReceivedHelp;

  /// No description provided for @hoConfirmed.
  ///
  /// In id, this message translates to:
  /// **'Saldo dikonfirmasi.'**
  String get hoConfirmed;

  /// No description provided for @hoExplain.
  ///
  /// In id, this message translates to:
  /// **'Jelaskan selisih'**
  String get hoExplain;

  /// No description provided for @hoExplainTitle.
  ///
  /// In id, this message translates to:
  /// **'Jelaskan selisih saldo'**
  String get hoExplainTitle;

  /// No description provided for @hoExplainLabel.
  ///
  /// In id, this message translates to:
  /// **'Penjelasan'**
  String get hoExplainLabel;

  /// No description provided for @hoExplained.
  ///
  /// In id, this message translates to:
  /// **'Penjelasan tersimpan.'**
  String get hoExplained;

  /// No description provided for @hoMinFive.
  ///
  /// In id, this message translates to:
  /// **'Minimal 5 huruf'**
  String get hoMinFive;

  /// No description provided for @hoSave.
  ///
  /// In id, this message translates to:
  /// **'Simpan'**
  String get hoSave;

  /// No description provided for @hoComplete.
  ///
  /// In id, this message translates to:
  /// **'Selesaikan serah terima'**
  String get hoComplete;

  /// No description provided for @hoCompleteBody.
  ///
  /// In id, this message translates to:
  /// **'Jabatan {role} dan rekeningnya berpindah ke {name}. Akses pengurus lama untuk jabatan ini berakhir.'**
  String hoCompleteBody(String role, String name);

  /// No description provided for @hoCompleted.
  ///
  /// In id, this message translates to:
  /// **'Serah terima selesai.'**
  String get hoCompleted;

  /// No description provided for @hoStatusWaitingSuccessor.
  ///
  /// In id, this message translates to:
  /// **'Menunggu penerus'**
  String get hoStatusWaitingSuccessor;

  /// No description provided for @hoStatusRejected.
  ///
  /// In id, this message translates to:
  /// **'Ditolak'**
  String get hoStatusRejected;

  /// No description provided for @hoStatusAccepted.
  ///
  /// In id, this message translates to:
  /// **'Diterima'**
  String get hoStatusAccepted;

  /// No description provided for @hoStatusWaitingBalance.
  ///
  /// In id, this message translates to:
  /// **'Pindah saldo'**
  String get hoStatusWaitingBalance;

  /// No description provided for @hoStatusWaitingConfirm.
  ///
  /// In id, this message translates to:
  /// **'Konfirmasi saldo'**
  String get hoStatusWaitingConfirm;

  /// No description provided for @hoStatusWaitingExplanation.
  ///
  /// In id, this message translates to:
  /// **'Selisih perlu dijelaskan'**
  String get hoStatusWaitingExplanation;

  /// No description provided for @hoStatusReady.
  ///
  /// In id, this message translates to:
  /// **'Siap diselesaikan'**
  String get hoStatusReady;

  /// No description provided for @hoStatusDone.
  ///
  /// In id, this message translates to:
  /// **'Selesai'**
  String get hoStatusDone;

  /// No description provided for @hoStatusDoneForced.
  ///
  /// In id, this message translates to:
  /// **'Selesai paksa'**
  String get hoStatusDoneForced;

  /// No description provided for @hoStatusCancelled.
  ///
  /// In id, this message translates to:
  /// **'Dibatalkan'**
  String get hoStatusCancelled;

  /// No description provided for @hoStatusExpired.
  ///
  /// In id, this message translates to:
  /// **'Kedaluwarsa'**
  String get hoStatusExpired;

  /// No description provided for @invitePhoneLabel.
  ///
  /// In id, this message translates to:
  /// **'Nomor WhatsApp calon pengurus'**
  String get invitePhoneLabel;

  /// No description provided for @invitePhoneHint.
  ///
  /// In id, this message translates to:
  /// **'0812 3456 7890'**
  String get invitePhoneHint;

  /// No description provided for @inviteApprovalNote.
  ///
  /// In id, this message translates to:
  /// **'Link berlaku 10 menit dan hanya bisa dipakai sekali. Setelah orangnya membuka link, Anda tinggal menekan Setujui.'**
  String get inviteApprovalNote;

  /// No description provided for @invitePhoneRequired.
  ///
  /// In id, this message translates to:
  /// **'Nomor WhatsApp belum benar. Contoh: 0812 3456 7890.'**
  String get invitePhoneRequired;

  /// No description provided for @inviteSendWhatsApp.
  ///
  /// In id, this message translates to:
  /// **'Kirim lewat WhatsApp'**
  String get inviteSendWhatsApp;

  /// No description provided for @inviteSentTo.
  ///
  /// In id, this message translates to:
  /// **'Link terkirim ke {phone}. Berlaku sampai pukul {time}.'**
  String inviteSentTo(String phone, String time);

  /// No description provided for @inviteExpiredResend.
  ///
  /// In id, this message translates to:
  /// **'Link sudah lewat 10 menit. Kirim ulang kalau orangnya belum sempat membuka.'**
  String get inviteExpiredResend;

  /// No description provided for @inviteResend.
  ///
  /// In id, this message translates to:
  /// **'Kirim ulang'**
  String get inviteResend;

  /// No description provided for @inviteOtherNumber.
  ///
  /// In id, this message translates to:
  /// **'Undang nomor lain'**
  String get inviteOtherNumber;

  /// No description provided for @joinRequestsTitle.
  ///
  /// In id, this message translates to:
  /// **'Menunggu persetujuan Anda'**
  String get joinRequestsTitle;

  /// No description provided for @joinRequestsHint.
  ///
  /// In id, this message translates to:
  /// **'Setujui hanya kalau Anda kenal orang ini. Sebelum disetujui, dia belum punya akses pengurus.'**
  String get joinRequestsHint;

  /// No description provided for @joinRequestWants.
  ///
  /// In id, this message translates to:
  /// **'{name} ingin jadi {role}'**
  String joinRequestWants(String name, String role);

  /// No description provided for @joinRequestApprove.
  ///
  /// In id, this message translates to:
  /// **'Setujui'**
  String get joinRequestApprove;

  /// No description provided for @joinRequestReject.
  ///
  /// In id, this message translates to:
  /// **'Tolak'**
  String get joinRequestReject;

  /// No description provided for @joinRequestApproved.
  ///
  /// In id, this message translates to:
  /// **'{name} sekarang pengurus.'**
  String joinRequestApproved(String name);

  /// No description provided for @joinRequestRejected.
  ///
  /// In id, this message translates to:
  /// **'Permintaan {name} ditolak.'**
  String joinRequestRejected(String name);

  /// No description provided for @joinWaitingTitle.
  ///
  /// In id, this message translates to:
  /// **'Menunggu persetujuan'**
  String get joinWaitingTitle;

  /// No description provided for @joinWaitingBody.
  ///
  /// In id, this message translates to:
  /// **'Pengurus yang mengundang sudah diberi tahu. Setelah disetujui, Anda bisa langsung masuk sebagai pengurus.'**
  String get joinWaitingBody;

  /// No description provided for @joinWaitingCheck.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang & cek status'**
  String get joinWaitingCheck;

  /// No description provided for @joinWaitingStill.
  ///
  /// In id, this message translates to:
  /// **'Belum disetujui. Coba lagi sebentar lagi.'**
  String get joinWaitingStill;

  /// No description provided for @inviteCopiedPasteWa.
  ///
  /// In id, this message translates to:
  /// **'Disalin. Tempel di WhatsApp.'**
  String get inviteCopiedPasteWa;

  /// No description provided for @bankChangeListTitle.
  ///
  /// In id, this message translates to:
  /// **'Perubahan rekening'**
  String get bankChangeListTitle;

  /// No description provided for @bankChangeRequestedBy.
  ///
  /// In id, this message translates to:
  /// **'Diajukan {name}'**
  String bankChangeRequestedBy(String name);

  /// No description provided for @bankChangeWaitingOther.
  ///
  /// In id, this message translates to:
  /// **'Menunggu persetujuan pengurus inti lain.'**
  String get bankChangeWaitingOther;

  /// No description provided for @bankChangeEffectiveAt.
  ///
  /// In id, this message translates to:
  /// **'Berlaku mulai {time}.'**
  String bankChangeEffectiveAt(String time);

  /// No description provided for @bankChangeApprove.
  ///
  /// In id, this message translates to:
  /// **'Setujui'**
  String get bankChangeApprove;

  /// No description provided for @bankChangeReject.
  ///
  /// In id, this message translates to:
  /// **'Tolak'**
  String get bankChangeReject;

  /// No description provided for @bankChangeCancel.
  ///
  /// In id, this message translates to:
  /// **'Batalkan'**
  String get bankChangeCancel;

  /// No description provided for @bankChangeSavedPending.
  ///
  /// In id, this message translates to:
  /// **'Perubahan rekening dikirim. Rekening lama tetap dipakai sampai pengurus inti lain menyetujui, lalu ada masa tunggu 24 jam.'**
  String get bankChangeSavedPending;

  /// No description provided for @bankChangeSavedApproved.
  ///
  /// In id, this message translates to:
  /// **'Rekening baru berlaku 24 jam lagi. Semua warga sudah diberi tahu.'**
  String get bankChangeSavedApproved;

  /// No description provided for @bankChangeApproved.
  ///
  /// In id, this message translates to:
  /// **'Disetujui. Rekening baru berlaku 24 jam lagi dan semua warga diberi tahu.'**
  String get bankChangeApproved;

  /// No description provided for @bankChangeRejected.
  ///
  /// In id, this message translates to:
  /// **'Perubahan rekening ditolak.'**
  String get bankChangeRejected;

  /// No description provided for @bankChangeCancelled.
  ///
  /// In id, this message translates to:
  /// **'Perubahan rekening dibatalkan.'**
  String get bankChangeCancelled;

  /// No description provided for @posWaitingApprovalTitle.
  ///
  /// In id, this message translates to:
  /// **'Menunggu persetujuan pengurus'**
  String get posWaitingApprovalTitle;

  /// No description provided for @posWaitingApprovalBody.
  ///
  /// In id, this message translates to:
  /// **'Minta pengurus menekan \"Setujui HP ini\" di layar QR-nya.'**
  String get posWaitingApprovalBody;

  /// No description provided for @posPairingRejected.
  ///
  /// In id, this message translates to:
  /// **'Pengurus menolak HP ini. Minta QR baru bila ini memang HP pos.'**
  String get posPairingRejected;

  /// No description provided for @posPairingTimedOut.
  ///
  /// In id, this message translates to:
  /// **'Waktu persetujuan habis. Pindai QR baru dari HP pengurus.'**
  String get posPairingTimedOut;

  /// No description provided for @posQrPrivacyHint.
  ///
  /// In id, this message translates to:
  /// **'Jangan tampilkan QR di depan orang lain.'**
  String get posQrPrivacyHint;

  /// No description provided for @posScannedTitle.
  ///
  /// In id, this message translates to:
  /// **'Ada HP yang memindai QR ini'**
  String get posScannedTitle;

  /// No description provided for @posScannedBody.
  ///
  /// In id, this message translates to:
  /// **'{label}, dipindai pukul {time}. Setujui hanya bila HP itu ada di depan Anda.'**
  String posScannedBody(String label, String time);

  /// No description provided for @posApproveButton.
  ///
  /// In id, this message translates to:
  /// **'Setujui HP ini'**
  String get posApproveButton;

  /// No description provided for @posRejectButton.
  ///
  /// In id, this message translates to:
  /// **'Tolak'**
  String get posRejectButton;

  /// No description provided for @posApprovedMessage.
  ///
  /// In id, this message translates to:
  /// **'HP pos aktif. Satpam sudah bisa masuk shift dari HP itu.'**
  String get posApprovedMessage;

  /// No description provided for @posRejectedMessage.
  ///
  /// In id, this message translates to:
  /// **'HP itu ditolak dan tidak bisa dipakai.'**
  String get posRejectedMessage;

  /// No description provided for @posQrExpiredMessage.
  ///
  /// In id, this message translates to:
  /// **'QR sudah tidak berlaku. Buat QR baru.'**
  String get posQrExpiredMessage;

  /// No description provided for @joinWaitingGuardBody.
  ///
  /// In id, this message translates to:
  /// **'Pengurus sudah diberi tahu. Setelah mereka mengonfirmasi HP ini, Anda bisa langsung masuk shift.'**
  String get joinWaitingGuardBody;

  /// No description provided for @guardLinkRequestsTitle.
  ///
  /// In id, this message translates to:
  /// **'HP satpam menunggu konfirmasi'**
  String get guardLinkRequestsTitle;

  /// No description provided for @guardLinkRequestsHint.
  ///
  /// In id, this message translates to:
  /// **'Konfirmasi hanya bila Anda yakin ini HP satpam tersebut.'**
  String get guardLinkRequestsHint;

  /// No description provided for @guardLinkRequestWho.
  ///
  /// In id, this message translates to:
  /// **'{name} membuka link satpam'**
  String guardLinkRequestWho(String name);

  /// No description provided for @guardLinkConfirm.
  ///
  /// In id, this message translates to:
  /// **'Benar, ini HP-nya'**
  String get guardLinkConfirm;

  /// No description provided for @guardLinkReject.
  ///
  /// In id, this message translates to:
  /// **'Bukan'**
  String get guardLinkReject;

  /// No description provided for @guardLinkConfirmed.
  ///
  /// In id, this message translates to:
  /// **'HP {name} sudah dikonfirmasi.'**
  String guardLinkConfirmed(String name);

  /// No description provided for @guardLinkRejected.
  ///
  /// In id, this message translates to:
  /// **'Link {name} dibatalkan. Buat link baru bila perlu.'**
  String guardLinkRejected(String name);

  /// No description provided for @guardNewLinkButton.
  ///
  /// In id, this message translates to:
  /// **'Link baru'**
  String get guardNewLinkButton;

  /// No description provided for @guardNewLinkTitle.
  ///
  /// In id, this message translates to:
  /// **'Link baru untuk {name}'**
  String guardNewLinkTitle(String name);

  /// No description provided for @guardLinkScanHint.
  ///
  /// In id, this message translates to:
  /// **'Sebaiknya buka link ini langsung di HP satpam, jangan kirim lewat grup. Berlaku 24 jam, dan pengurus perlu mengonfirmasi HP-nya.'**
  String get guardLinkScanHint;

  /// No description provided for @guardShareLinkTo.
  ///
  /// In id, this message translates to:
  /// **'Kirim link ke WA {name}'**
  String guardShareLinkTo(String name);

  /// No description provided for @guardLinkMessage.
  ///
  /// In id, this message translates to:
  /// **'Halo {name}, ini tautan masuk Jaga Komplek untuk Anda. Pasang aplikasinya lalu buka tautan ini untuk membuat PIN sendiri: {link} (berlaku 24 jam).'**
  String guardLinkMessage(String name, String link);

  /// No description provided for @guardLinkNeedsConnection.
  ///
  /// In id, this message translates to:
  /// **'Perlu internet untuk membuat link baru. Coba lagi saat sinyal ada.'**
  String get guardLinkNeedsConnection;

  /// No description provided for @financeApprovalsTitle.
  ///
  /// In id, this message translates to:
  /// **'Perlu persetujuan pengurus'**
  String get financeApprovalsTitle;

  /// No description provided for @financeApprovalsHint.
  ///
  /// In id, this message translates to:
  /// **'Perubahan ini baru berlaku setelah disetujui pengurus lain.'**
  String get financeApprovalsHint;

  /// No description provided for @financeApprovalFrom.
  ///
  /// In id, this message translates to:
  /// **'Diajukan {name}'**
  String financeApprovalFrom(String name);

  /// No description provided for @financeApprovalWaitingOther.
  ///
  /// In id, this message translates to:
  /// **'Menunggu persetujuan pengurus lain'**
  String get financeApprovalWaitingOther;

  /// No description provided for @financeApprovalWriteoff.
  ///
  /// In id, this message translates to:
  /// **'Hapus juga tagihan lama rumah ini ({amount})'**
  String financeApprovalWriteoff(String amount);

  /// No description provided for @financeApprovalApprove.
  ///
  /// In id, this message translates to:
  /// **'Setujui'**
  String get financeApprovalApprove;

  /// No description provided for @financeApprovalReject.
  ///
  /// In id, this message translates to:
  /// **'Tolak'**
  String get financeApprovalReject;

  /// No description provided for @financeApprovalApproved.
  ///
  /// In id, this message translates to:
  /// **'Disetujui. Perubahan sudah berlaku.'**
  String get financeApprovalApproved;

  /// No description provided for @financeApprovalRejected.
  ///
  /// In id, this message translates to:
  /// **'Permintaan ditolak.'**
  String get financeApprovalRejected;

  /// No description provided for @duplicateProofTitle.
  ///
  /// In id, this message translates to:
  /// **'Bukti mirip bukti lama'**
  String get duplicateProofTitle;

  /// No description provided for @duplicateProofHint.
  ///
  /// In id, this message translates to:
  /// **'Cocokkan dengan mutasi rekening. Kalau memang transfer berbeda, tulis alasannya lalu setujui.'**
  String get duplicateProofHint;

  /// No description provided for @duplicateProofViewOld.
  ///
  /// In id, this message translates to:
  /// **'Lihat bukti lama'**
  String get duplicateProofViewOld;

  /// No description provided for @duplicateProofOldTitle.
  ///
  /// In id, this message translates to:
  /// **'Bukti lama · Rumah {house}'**
  String duplicateProofOldTitle(String house);

  /// No description provided for @duplicateProofReasonLabel.
  ///
  /// In id, this message translates to:
  /// **'Alasan tetap disetujui'**
  String get duplicateProofReasonLabel;

  /// No description provided for @duplicateProofApprove.
  ///
  /// In id, this message translates to:
  /// **'Tetap setujui'**
  String get duplicateProofApprove;

  /// No description provided for @payRevisionLimitHint.
  ///
  /// In id, this message translates to:
  /// **'Bukti untuk bulan ini sudah 3 kali ditolak. Minta pengurus membuka lagi supaya bisa kirim ulang.'**
  String get payRevisionLimitHint;

  /// No description provided for @payRevisionSenders.
  ///
  /// In id, this message translates to:
  /// **'Bukti sebelumnya dikirim oleh {names}.'**
  String payRevisionSenders(String names);

  /// No description provided for @payRevisionAskReset.
  ///
  /// In id, this message translates to:
  /// **'Minta dibuka'**
  String get payRevisionAskReset;

  /// No description provided for @payRevisionAskSent.
  ///
  /// In id, this message translates to:
  /// **'Permintaan terkirim. Pengurus akan memeriksa dulu.'**
  String get payRevisionAskSent;

  /// No description provided for @payRevisionAskPending.
  ///
  /// In id, this message translates to:
  /// **'Permintaan sudah terkirim sebelumnya. Tunggu pengurus ya.'**
  String get payRevisionAskPending;

  /// No description provided for @payRevisionAskOffline.
  ///
  /// In id, this message translates to:
  /// **'Hubungi bendahara atau ketua untuk membuka batas.'**
  String get payRevisionAskOffline;

  /// No description provided for @regEmailLine.
  ///
  /// In id, this message translates to:
  /// **'Akun Google: {email}'**
  String regEmailLine(String email);

  /// No description provided for @regAttemptCount.
  ///
  /// In id, this message translates to:
  /// **'Akun ini sudah mendaftar {count} kali dalam 30 hari.'**
  String regAttemptCount(int count);

  /// No description provided for @regOwnerConflictWarning.
  ///
  /// In id, this message translates to:
  /// **'Rumah ini sudah punya pemilik terdaftar, dan pemiliknya sudah diberi tahu. Pastikan dulu orangnya benar. Persetujuan perlu dua pengurus.'**
  String get regOwnerConflictWarning;

  /// No description provided for @qrScanTitle.
  ///
  /// In id, this message translates to:
  /// **'Scan QR pos'**
  String get qrScanTitle;

  /// No description provided for @qrScanHint.
  ///
  /// In id, this message translates to:
  /// **'Arahkan kamera ke stiker QR di pos. Kalau HP minta izin kamera, pilih Izinkan.'**
  String get qrScanHint;

  /// No description provided for @qrScanTypeCode.
  ///
  /// In id, this message translates to:
  /// **'Ketik kode'**
  String get qrScanTypeCode;

  /// No description provided for @qrScanCameraError.
  ///
  /// In id, this message translates to:
  /// **'Kamera tidak bisa dibuka. Izinkan kamera di pengaturan HP, atau ketik kode di bawah QR.'**
  String get qrScanCameraError;

  /// No description provided for @qrManualTitle.
  ///
  /// In id, this message translates to:
  /// **'Ketik kode di bawah QR'**
  String get qrManualTitle;

  /// No description provided for @qrManualHint.
  ///
  /// In id, this message translates to:
  /// **'Contoh: 3FA9-0C1B'**
  String get qrManualHint;

  /// No description provided for @qrManualInvalid.
  ///
  /// In id, this message translates to:
  /// **'Kode berisi 8 huruf atau angka, sama seperti di stiker.'**
  String get qrManualInvalid;

  /// No description provided for @qrManualUse.
  ///
  /// In id, this message translates to:
  /// **'Pakai kode'**
  String get qrManualUse;

  /// No description provided for @patrolQrNeeded.
  ///
  /// In id, this message translates to:
  /// **'Scan stiker QR di {name} dulu, lalu ambil foto.'**
  String patrolQrNeeded(String name);

  /// No description provided for @patrolQrScanButton.
  ///
  /// In id, this message translates to:
  /// **'Scan QR pos'**
  String get patrolQrScanButton;

  /// No description provided for @patrolQrReady.
  ///
  /// In id, this message translates to:
  /// **'QR {name} terbaca. Silakan ambil foto.'**
  String patrolQrReady(String name);

  /// No description provided for @patrolQrCodeReady.
  ///
  /// In id, this message translates to:
  /// **'Kode {name} dicatat. Silakan ambil foto.'**
  String patrolQrCodeReady(String name);

  /// No description provided for @patrolQrUnknown.
  ///
  /// In id, this message translates to:
  /// **'QR tidak dikenali. Coba scan lagi atau ketik kode di bawah QR.'**
  String get patrolQrUnknown;

  /// No description provided for @patrolQrOtherComplex.
  ///
  /// In id, this message translates to:
  /// **'QR ini bukan untuk pos di komplek ini.'**
  String get patrolQrOtherComplex;

  /// No description provided for @patrolQrRescan.
  ///
  /// In id, this message translates to:
  /// **'Scan ulang'**
  String get patrolQrRescan;

  /// No description provided for @flagQrCheckpoint.
  ///
  /// In id, this message translates to:
  /// **'Wajib scan QR di pos patroli'**
  String get flagQrCheckpoint;

  /// No description provided for @flagQrCheckpointHint.
  ///
  /// In id, this message translates to:
  /// **'Satpam scan stiker QR di tiap pos sebelum foto. Tempel stikernya dulu.'**
  String get flagQrCheckpointHint;

  /// No description provided for @qrStickersButton.
  ///
  /// In id, this message translates to:
  /// **'Lihat QR pos untuk dicetak'**
  String get qrStickersButton;

  /// No description provided for @qrStickersTitle.
  ///
  /// In id, this message translates to:
  /// **'QR pos patroli'**
  String get qrStickersTitle;

  /// No description provided for @qrStickersIntro.
  ///
  /// In id, this message translates to:
  /// **'Cetak atau foto layar tiap QR, lalu tempel di posnya. Kode di bawah QR dipakai kalau kamera satpam tidak bisa membaca stiker.'**
  String get qrStickersIntro;

  /// No description provided for @qrStickersEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada pos patroli. Tambahkan pos dulu.'**
  String get qrStickersEmpty;

  /// No description provided for @qrStickersBackupCode.
  ///
  /// In id, this message translates to:
  /// **'Kode cadangan: {code}'**
  String qrStickersBackupCode(String code);

  /// No description provided for @qrStickersLoadError.
  ///
  /// In id, this message translates to:
  /// **'QR pos belum bisa dimuat. Cek internet lalu coba lagi.'**
  String get qrStickersLoadError;

  /// No description provided for @qrStickersDemo.
  ///
  /// In id, this message translates to:
  /// **'Ini contoh. QR asli muncul setelah komplek tersambung ke server.'**
  String get qrStickersDemo;

  /// No description provided for @qrTurnOnTitle.
  ///
  /// In id, this message translates to:
  /// **'Wajibkan scan QR?'**
  String get qrTurnOnTitle;

  /// No description provided for @qrTurnOnBody.
  ///
  /// In id, this message translates to:
  /// **'Setelah dinyalakan, satpam tidak bisa foto patroli di pos tanpa scan QR. Pastikan stiker QR sudah tertempel di semua pos.'**
  String get qrTurnOnBody;

  /// No description provided for @qrTurnOnConfirm.
  ///
  /// In id, this message translates to:
  /// **'Nyalakan'**
  String get qrTurnOnConfirm;

  /// No description provided for @qrTurnOnSeeStickers.
  ///
  /// In id, this message translates to:
  /// **'Lihat QR dulu'**
  String get qrTurnOnSeeStickers;

  /// No description provided for @guardPinConfirmTitle.
  ///
  /// In id, this message translates to:
  /// **'PIN {name}'**
  String guardPinConfirmTitle(String name);

  /// No description provided for @guardPinConfirmBody.
  ///
  /// In id, this message translates to:
  /// **'Ketik PIN satpam ini. Di HP Pos, PIN memastikan pengajuan dan akhir shift hanya dilakukan oleh satpam itu sendiri.'**
  String get guardPinConfirmBody;

  /// No description provided for @guardPinConfirmAction.
  ///
  /// In id, this message translates to:
  /// **'Lanjut'**
  String get guardPinConfirmAction;

  /// No description provided for @joinRequestsLoadFailed.
  ///
  /// In id, this message translates to:
  /// **'Ada orang yang menunggu persetujuan, tapi daftarnya belum bisa dimuat. {message}'**
  String joinRequestsLoadFailed(String message);

  /// No description provided for @joinRequestsRetry.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang'**
  String get joinRequestsRetry;

  /// No description provided for @joinRequestHouseConflict.
  ///
  /// In id, this message translates to:
  /// **'Peringatan: {text} Satu rumah hanya boleh satu pengurus.'**
  String joinRequestHouseConflict(String text);

  /// No description provided for @houseHasCommitteeTitle.
  ///
  /// In id, this message translates to:
  /// **'Rumah ini sudah punya pengurus'**
  String get houseHasCommitteeTitle;

  /// No description provided for @houseHasCommitteeOk.
  ///
  /// In id, this message translates to:
  /// **'Mengerti'**
  String get houseHasCommitteeOk;

  /// No description provided for @inviteRowWaiting.
  ///
  /// In id, this message translates to:
  /// **'{name} membuka link. Menunggu persetujuan pengurus.'**
  String inviteRowWaiting(String name);

  /// No description provided for @inviteRowJoined.
  ///
  /// In id, this message translates to:
  /// **'Sudah bergabung: {name}'**
  String inviteRowJoined(String name);

  /// No description provided for @inviteRowRejected.
  ///
  /// In id, this message translates to:
  /// **'Ditolak'**
  String get inviteRowRejected;

  /// No description provided for @inviteRowExpired.
  ///
  /// In id, this message translates to:
  /// **'Tidak diputuskan 24 jam, permintaan ditutup'**
  String get inviteRowExpired;

  /// No description provided for @inviteRowCancelled.
  ///
  /// In id, this message translates to:
  /// **'Dibatalkan oleh orangnya'**
  String get inviteRowCancelled;

  /// No description provided for @joinWaitingAuto.
  ///
  /// In id, this message translates to:
  /// **'Layar ini memeriksa sendiri setiap 10 detik.'**
  String get joinWaitingAuto;

  /// No description provided for @joinCancelRequest.
  ///
  /// In id, this message translates to:
  /// **'Batalkan permintaan'**
  String get joinCancelRequest;

  /// No description provided for @joinCancelConfirmTitle.
  ///
  /// In id, this message translates to:
  /// **'Batalkan permintaan?'**
  String get joinCancelConfirmTitle;

  /// No description provided for @joinCancelConfirmBody.
  ///
  /// In id, this message translates to:
  /// **'Pengurus tidak bisa lagi menyetujui permintaan ini. Kalau ingin bergabung lagi, Anda perlu link baru.'**
  String get joinCancelConfirmBody;

  /// No description provided for @joinCancelKeep.
  ///
  /// In id, this message translates to:
  /// **'Tetap menunggu'**
  String get joinCancelKeep;

  /// No description provided for @joinCancelConfirm.
  ///
  /// In id, this message translates to:
  /// **'Batalkan'**
  String get joinCancelConfirm;

  /// No description provided for @joinCancelledMessage.
  ///
  /// In id, this message translates to:
  /// **'Permintaan Anda sudah dibatalkan. Minta link baru ke pengurus kalau ingin bergabung lagi.'**
  String get joinCancelledMessage;

  /// No description provided for @auditModule.
  ///
  /// In id, this message translates to:
  /// **'{module, select, houses{Rumah} payments{Pembayaran} transactions{Kas} finance{Keuangan} billing{Tagihan} committee{Pengurus} pengurus{Pengurus} approvals{Persetujuan} privacy{Privasi} privasi{Privasi} satpam{Satpam} guards{Satpam} payroll{Gaji} schedule{Jadwal} schedules{Jadwal} patrol{Patroli} setup{Pengaturan} config{Pengaturan} vehicles{Kendaraan} pos_devices{HP Pos} complaints{Keluhan} announcements{Pengumuman} house_watch{Titip rumah} house_watches{Titip rumah} residents{Warga} ratings{Penilaian} emergency{Darurat} links{Tautan} other{Lainnya}}'**
  String auditModule(String module);

  /// No description provided for @auditField.
  ///
  /// In id, this message translates to:
  /// **'{field, select, block{Blok} number{Nomor} status{Status} gang{Gang} amount_idr{Jumlah} role{Jabatan} target_phone{No. HP} phone{No. HP} full_name{Nama} name{Nama} note{Catatan} reason{Alasan} description{Keterangan} category{Kategori} tx_type{Jenis} tx_date{Tanggal} heir_process{Proses waris} agreement_note{Catatan kesepakatan} is_active{Aktif} expires_at{Berlaku sampai} other{-}}'**
  String auditField(String field);

  /// No description provided for @auditValue.
  ///
  /// In id, this message translates to:
  /// **'{value, select, occupied{Dihuni} rented{Disewa} vacant{Kosong} pending{Menunggu} approved{Disetujui} rejected{Ditolak} verified{Terverifikasi} paid{Lunas} cancelled{Dibatalkan} income{Pemasukan} expense{Pengeluaran} other{-}}'**
  String auditValue(String value);

  /// No description provided for @auditRawAction.
  ///
  /// In id, this message translates to:
  /// **'{op, select, INSERT{Tambah data} UPDATE{Ubah data} DELETE{Hapus data} other{Ubah data}}'**
  String auditRawAction(String op);

  /// No description provided for @auditHouseEdited.
  ///
  /// In id, this message translates to:
  /// **'Ubah data rumah {address}'**
  String auditHouseEdited(String address);

  /// No description provided for @auditHouseMoved.
  ///
  /// In id, this message translates to:
  /// **'Ubah data rumah {from} → {to}'**
  String auditHouseMoved(String from, String to);

  /// No description provided for @auditYes.
  ///
  /// In id, this message translates to:
  /// **'Ya'**
  String get auditYes;

  /// No description provided for @auditNo.
  ///
  /// In id, this message translates to:
  /// **'Tidak'**
  String get auditNo;

  /// No description provided for @auditEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada catatan perubahan.'**
  String get auditEmpty;

  /// No description provided for @sharedHousesTitle.
  ///
  /// In id, this message translates to:
  /// **'Satu rumah dipakai dua pengurus'**
  String get sharedHousesTitle;

  /// No description provided for @sharedHousesHint.
  ///
  /// In id, this message translates to:
  /// **'Satu rumah hanya boleh satu pengurus. Rumah di bawah ini tercatat sebelum aturan itu berlaku. Pilih siapa yang tetap, lalu ganti rumah atau akhiri jabatan pengurus yang lain. Tidak ada data yang dihapus otomatis.'**
  String get sharedHousesHint;

  /// No description provided for @sharedHousesRow.
  ///
  /// In id, this message translates to:
  /// **'Rumah {house}: {names}'**
  String sharedHousesRow(String house, String names);

  /// No description provided for @sharedHousesOpenCommittee.
  ///
  /// In id, this message translates to:
  /// **'Buka daftar pengurus'**
  String get sharedHousesOpenCommittee;

  /// Displayed when the officer invite already carries the phone number entered by the inviter
  ///
  /// In id, this message translates to:
  /// **'Nomor WhatsApp dari undangan: {phone}'**
  String joinInvitedPhoneNote(String phone);

  /// No description provided for @inviteSheetTitle.
  ///
  /// In id, this message translates to:
  /// **'Ajak pengurus'**
  String get inviteSheetTitle;

  /// No description provided for @inviteSheetSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Pilih jabatan, lalu buat link untuk dibagikan. Setelah orangnya membuka link, Anda tinggal menekan Setujui.'**
  String get inviteSheetSubtitle;

  /// No description provided for @inviteHistoryTitle.
  ///
  /// In id, this message translates to:
  /// **'Riwayat undangan'**
  String get inviteHistoryTitle;

  /// No description provided for @inviteRowWaitingOpen.
  ///
  /// In id, this message translates to:
  /// **'Menunggu dibuka · berlaku s/d {time}'**
  String inviteRowWaitingOpen(String time);

  /// No description provided for @inviteRowRevoked.
  ///
  /// In id, this message translates to:
  /// **'Dibatalkan pengurus'**
  String get inviteRowRevoked;

  /// No description provided for @inviteRowLinkExpired.
  ///
  /// In id, this message translates to:
  /// **'Kedaluwarsa (melewati batas 10 menit)'**
  String get inviteRowLinkExpired;

  /// No description provided for @inviteRevokeAction.
  ///
  /// In id, this message translates to:
  /// **'Batalkan'**
  String get inviteRevokeAction;

  /// No description provided for @inviteTimestampWib.
  ///
  /// In id, this message translates to:
  /// **'Dibuat {date} · {time}'**
  String inviteTimestampWib(String date, String time);

  /// No description provided for @inviteRowBadge.
  ///
  /// In id, this message translates to:
  /// **'{status, select, active{Aktif} pending{Perlu setuju} joined{Bergabung} rejected{Ditolak} cancelled{Dibatalkan} revoked{Dicabut} expired{Kedaluwarsa} other{-}}'**
  String inviteRowBadge(String status);

  /// No description provided for @inviteWarnPositionHeld.
  ///
  /// In id, this message translates to:
  /// **'{role} sudah dipegang {holders}. Buat link baru hanya kalau memang perlu orang kedua.'**
  String inviteWarnPositionHeld(String role, String holders);

  /// No description provided for @inviteWarnActiveLink.
  ///
  /// In id, this message translates to:
  /// **'Masih ada link {role} yang belum dibuka ({code}). Kirim ulang link itu, atau batalkan dulu sebelum membuat yang baru.'**
  String inviteWarnActiveLink(String role, String code);

  /// No description provided for @inviteCreateLinkBtn.
  ///
  /// In id, this message translates to:
  /// **'Buat link {role}'**
  String inviteCreateLinkBtn(String role);

  /// No description provided for @inviteLinkActiveUntil.
  ///
  /// In id, this message translates to:
  /// **'Link aktif sampai {time} dan hanya bisa dipakai satu orang.'**
  String inviteLinkActiveUntil(String time);

  /// No description provided for @inviteExpiredMakeNew.
  ///
  /// In id, this message translates to:
  /// **'Link sudah lewat 10 menit. Buat link baru agar tetap bisa dibuka.'**
  String get inviteExpiredMakeNew;

  /// No description provided for @inviteCopyLinkBtn.
  ///
  /// In id, this message translates to:
  /// **'Salin link'**
  String get inviteCopyLinkBtn;

  /// No description provided for @inviteShareLinkBtn.
  ///
  /// In id, this message translates to:
  /// **'Bagikan'**
  String get inviteShareLinkBtn;

  /// No description provided for @inviteLinkCopied.
  ///
  /// In id, this message translates to:
  /// **'Link undangan disalin.'**
  String get inviteLinkCopied;

  /// No description provided for @inviteMakeAnotherBtn.
  ///
  /// In id, this message translates to:
  /// **'Pilih jabatan lain'**
  String get inviteMakeAnotherBtn;

  /// No description provided for @inviteRenewLinkBtn.
  ///
  /// In id, this message translates to:
  /// **'Buat link baru'**
  String get inviteRenewLinkBtn;

  /// No description provided for @joinApprovedSuccess.
  ///
  /// In id, this message translates to:
  /// **'Selamat! Anda resmi bergabung sebagai {role}.'**
  String joinApprovedSuccess(String role);

  /// No description provided for @setupCommitteeGuide.
  ///
  /// In id, this message translates to:
  /// **'Cara mudah:\n1. Pilih jabatan (misal Bendahara).\n2. Ketuk tombol Buat link.\n3. Salin atau bagikan link ke orangnya.'**
  String get setupCommitteeGuide;

  /// No description provided for @setupCommitteeHint.
  ///
  /// In id, this message translates to:
  /// **'Ketuk \"Buat link\" di atas untuk lanjut ke langkah berikutnya.'**
  String get setupCommitteeHint;

  /// No description provided for @joinApprovedReadyTitle.
  ///
  /// In id, this message translates to:
  /// **'Permintaan Anda sudah disetujui'**
  String get joinApprovedReadyTitle;

  /// No description provided for @joinApprovedEnterBtn.
  ///
  /// In id, this message translates to:
  /// **'Muat ulang & masuk'**
  String get joinApprovedEnterBtn;

  /// No description provided for @appVersionLabel.
  ///
  /// In id, this message translates to:
  /// **'Versi {version}'**
  String appVersionLabel(String version);

  /// No description provided for @cpRecordBtn.
  ///
  /// In id, this message translates to:
  /// **'Catat pembayaran'**
  String get cpRecordBtn;

  /// No description provided for @cpQuickEntryBtn.
  ///
  /// In id, this message translates to:
  /// **'Catat Transfer / Tunai Warga'**
  String get cpQuickEntryBtn;

  /// No description provided for @cpSheetTitle.
  ///
  /// In id, this message translates to:
  /// **'Catat Pembayaran Warga'**
  String get cpSheetTitle;

  /// No description provided for @cpSheetTitleHouse.
  ///
  /// In id, this message translates to:
  /// **'Catat Pembayaran · Rumah {house}'**
  String cpSheetTitleHouse(String house);

  /// No description provided for @cpMethodLabel.
  ///
  /// In id, this message translates to:
  /// **'Metode pembayaran'**
  String get cpMethodLabel;

  /// No description provided for @cpMethodTransferWa.
  ///
  /// In id, this message translates to:
  /// **'Transfer Bank (via WA)'**
  String get cpMethodTransferWa;

  /// No description provided for @cpMethodCash.
  ///
  /// In id, this message translates to:
  /// **'Tunai'**
  String get cpMethodCash;

  /// No description provided for @cpChannelTransferWa.
  ///
  /// In id, this message translates to:
  /// **'Transfer via WA'**
  String get cpChannelTransferWa;

  /// No description provided for @cpChannelTransferBank.
  ///
  /// In id, this message translates to:
  /// **'Transfer Bank'**
  String get cpChannelTransferBank;

  /// No description provided for @cpNoBankAccountWarning.
  ///
  /// In id, this message translates to:
  /// **'Belum ada rekening bank aktif. Tambahkan rekening di menu Keuangan terlebih dahulu atau pilih metode Tunai.'**
  String get cpNoBankAccountWarning;

  /// No description provided for @cpCashRegisterMissing.
  ///
  /// In id, this message translates to:
  /// **'Akun Kas Tunai tidak ditemukan.'**
  String get cpCashRegisterMissing;

  /// No description provided for @cpCashDestinationInfo.
  ///
  /// In id, this message translates to:
  /// **'Masuk ke {account} (saldo {balance})'**
  String cpCashDestinationInfo(String account, String balance);

  /// No description provided for @cpCreditBanner.
  ///
  /// In id, this message translates to:
  /// **'Rumah {house} memiliki saldo kredit aktif {amount}.'**
  String cpCreditBanner(String house, String amount);

  /// No description provided for @cpMonthsHeader.
  ///
  /// In id, this message translates to:
  /// **'Bulan tagihan ({count} dipilih)'**
  String cpMonthsHeader(String count);

  /// No description provided for @cpSelectAllMonths.
  ///
  /// In id, this message translates to:
  /// **'Pilih semua ({count})'**
  String cpSelectAllMonths(String count);

  /// No description provided for @cpSelectOneMonth.
  ///
  /// In id, this message translates to:
  /// **'Pilih 1 bulan'**
  String get cpSelectOneMonth;

  /// No description provided for @cpNoUnpaidBillsHouse.
  ///
  /// In id, this message translates to:
  /// **'Semua tagihan terbit untuk Rumah {house} sudah lunas atau bebas iuran.'**
  String cpNoUnpaidBillsHouse(String house);

  /// No description provided for @cpSelectedMonthsTotal.
  ///
  /// In id, this message translates to:
  /// **'Total {count} bulan dipilih'**
  String cpSelectedMonthsTotal(String count);

  /// No description provided for @cpArrearsBadge.
  ///
  /// In id, this message translates to:
  /// **'Tunggakan'**
  String get cpArrearsBadge;

  /// No description provided for @cpAutoMaterializeHint.
  ///
  /// In id, this message translates to:
  /// **'Tagihan bulan ini akan diterbitkan otomatis'**
  String get cpAutoMaterializeHint;

  /// No description provided for @cpTransferAmountLabel.
  ///
  /// In id, this message translates to:
  /// **'Nominal transfer diterima'**
  String get cpTransferAmountLabel;

  /// No description provided for @cpMutationDateBtn.
  ///
  /// In id, this message translates to:
  /// **'Tanggal mutasi / transfer: {date} (WIB)'**
  String cpMutationDateBtn(String date);

  /// No description provided for @cpCashDateBtn.
  ///
  /// In id, this message translates to:
  /// **'Tanggal terima: {date} (WIB)'**
  String cpCashDateBtn(String date);

  /// No description provided for @cpBookClosedHint.
  ///
  /// In id, this message translates to:
  /// **'Buku kas bulan tersebut sudah ditutup. Pilih tanggal pada bulan yang masih terbuka dan tulis tanggal asli di catatan.'**
  String get cpBookClosedHint;

  /// No description provided for @cpProofPhotoTitle.
  ///
  /// In id, this message translates to:
  /// **'Foto bukti transfer (dari WhatsApp)'**
  String get cpProofPhotoTitle;

  /// No description provided for @cpProofPhotoSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Disarankan. Otomatis dikompres < 1 MB dan tersimpan ke arsip Rumah {house}.'**
  String cpProofPhotoSubtitle(String house);

  /// No description provided for @cpBankRefLabel.
  ///
  /// In id, this message translates to:
  /// **'Nomor referensi mutasi bank'**
  String get cpBankRefLabel;

  /// No description provided for @cpBankRefHint.
  ///
  /// In id, this message translates to:
  /// **'Contoh: TRF-BCA-2026121401'**
  String get cpBankRefHint;

  /// No description provided for @cpBankRefOptionalHelper.
  ///
  /// In id, this message translates to:
  /// **'Opsional jika foto bukti transfer sudah dilampirkan.'**
  String get cpBankRefOptionalHelper;

  /// No description provided for @cpBankRefRequiredHelper.
  ///
  /// In id, this message translates to:
  /// **'Wajib diisi (min. 3 karakter) bila tidak melampirkan foto bukti.'**
  String get cpBankRefRequiredHelper;

  /// No description provided for @cpKp1Hint.
  ///
  /// In id, this message translates to:
  /// **'Lampirkan foto bukti transfer atau isi nomor referensi mutasi bank (minimal salah satu).'**
  String get cpKp1Hint;

  /// No description provided for @cpSenderNameLabel.
  ///
  /// In id, this message translates to:
  /// **'Nama pengirim di rekening / WA (opsional)'**
  String get cpSenderNameLabel;

  /// No description provided for @cpSenderNameHint.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Siti (istri Pak Budi)'**
  String get cpSenderNameHint;

  /// No description provided for @cpNotesTransferHint.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Transfer via WA a.n. istri'**
  String get cpNotesTransferHint;

  /// No description provided for @cpNotesCashHint.
  ///
  /// In id, this message translates to:
  /// **'Contoh: Titip di pos satpam'**
  String get cpNotesCashHint;

  /// No description provided for @cpSubmitWithHouse.
  ///
  /// In id, this message translates to:
  /// **'Catat {amount} dari Rumah {house}'**
  String cpSubmitWithHouse(String amount, String house);

  /// No description provided for @cpSubmitGeneric.
  ///
  /// In id, this message translates to:
  /// **'Simpan Pembayaran'**
  String get cpSubmitGeneric;

  /// No description provided for @cpSaveAndNextBtn.
  ///
  /// In id, this message translates to:
  /// **'Simpan & Catat Berikutnya'**
  String get cpSaveAndNextBtn;

  /// No description provided for @cpDoneBtn.
  ///
  /// In id, this message translates to:
  /// **'Selesai'**
  String get cpDoneBtn;

  /// No description provided for @cpOfflineBanner.
  ///
  /// In id, this message translates to:
  /// **'Butuh koneksi internet untuk mencatat pembayaran warga dan mengunggah bukti transfer.'**
  String get cpOfflineBanner;

  /// No description provided for @cpOfflineShortHint.
  ///
  /// In id, this message translates to:
  /// **'Butuh koneksi internet untuk mencatat atau membatalkan pembayaran.'**
  String get cpOfflineShortHint;

  /// No description provided for @cpBatchRecordedBanner.
  ///
  /// In id, this message translates to:
  /// **'Tercatat: Rumah {house} ({amount}) · Total sesi ini: {count} rumah.'**
  String cpBatchRecordedBanner(String house, String amount, String count);

  /// No description provided for @cpCreditPendingSuffix.
  ///
  /// In id, this message translates to:
  /// **' (lebih bayar menunggu persetujuan pengurus kedua)'**
  String get cpCreditPendingSuffix;

  /// No description provided for @cpSelfHouseBanner.
  ///
  /// In id, this message translates to:
  /// **'Ini rumah Anda sendiri (SELF_HOUSE). Pencatatan dan pembatalan pembayaran harus dilakukan oleh pengurus inti lain.'**
  String get cpSelfHouseBanner;

  /// No description provided for @cpSelfHouseSingleOfficerHint.
  ///
  /// In id, this message translates to:
  /// **'Komplek baru memiliki 1 pengurus inti aktif. Undang pengurus inti kedua agar pembayaran rumah Anda dapat dicatat atau diverifikasi.'**
  String get cpSelfHouseSingleOfficerHint;

  /// No description provided for @cpInviteSecondOfficerBtn.
  ///
  /// In id, this message translates to:
  /// **'Undang pengurus inti kedua'**
  String get cpInviteSecondOfficerBtn;

  /// No description provided for @cpRecent24hTitle.
  ///
  /// In id, this message translates to:
  /// **'Pencatatan pengurus 24 jam terakhir'**
  String get cpRecent24hTitle;

  /// No description provided for @cpOlderOver24hTitle.
  ///
  /// In id, this message translates to:
  /// **'Pencatatan pengurus sebelumnya (>24 jam)'**
  String get cpOlderOver24hTitle;

  /// No description provided for @cpReverseAction.
  ///
  /// In id, this message translates to:
  /// **'Batalkan pencatatan'**
  String get cpReverseAction;

  /// No description provided for @cpRequestReverseOver24hAction.
  ///
  /// In id, this message translates to:
  /// **'Ajukan Pembatalan (Perlu Persetujuan Pengurus Lain)'**
  String get cpRequestReverseOver24hAction;

  /// No description provided for @cpReverseDialogTitle.
  ///
  /// In id, this message translates to:
  /// **'Batalkan pencatatan {house}?'**
  String cpReverseDialogTitle(String house);

  /// No description provided for @cpRequestReverseDialogTitle.
  ///
  /// In id, this message translates to:
  /// **'Ajukan pembatalan {house}?'**
  String cpRequestReverseDialogTitle(String house);

  /// No description provided for @cpOver24hApprovalBadge.
  ///
  /// In id, this message translates to:
  /// **'Lewat 24 jam · Perlu pengurus lain'**
  String get cpOver24hApprovalBadge;

  /// No description provided for @cpApprovalBadgeReverseOver24h.
  ///
  /// In id, this message translates to:
  /// **'Pembatalan pembayaran >24 jam'**
  String get cpApprovalBadgeReverseOver24h;

  /// No description provided for @cpApprovalBadgeOverpayment.
  ///
  /// In id, this message translates to:
  /// **'Kelebihan bayar'**
  String get cpApprovalBadgeOverpayment;

  /// No description provided for @cpRecordedByWaBadge.
  ///
  /// In id, this message translates to:
  /// **'Dicatat oleh {name} · Transfer via WhatsApp'**
  String cpRecordedByWaBadge(String name);

  /// No description provided for @cpRecordedByCashBadge.
  ///
  /// In id, this message translates to:
  /// **'Dicatat tunai oleh {name}'**
  String cpRecordedByCashBadge(String name);

  /// No description provided for @cpViewTransferProofBtn.
  ///
  /// In id, this message translates to:
  /// **'Lihat bukti transfer'**
  String get cpViewTransferProofBtn;

  /// No description provided for @cpBankRefPrefix.
  ///
  /// In id, this message translates to:
  /// **'Ref. mutasi: {ref}'**
  String cpBankRefPrefix(String ref);

  /// No description provided for @cpSenderPrefix.
  ///
  /// In id, this message translates to:
  /// **'Pengirim: {sender}'**
  String cpSenderPrefix(String sender);

  /// No description provided for @cpNotePrefix.
  ///
  /// In id, this message translates to:
  /// **'Catatan: {note}'**
  String cpNotePrefix(String note);

  /// No description provided for @cpReversalReasonPrefix.
  ///
  /// In id, this message translates to:
  /// **'Alasan pembatalan: {reason}'**
  String cpReversalReasonPrefix(String reason);

  /// No description provided for @cpPartialPaidBadge.
  ///
  /// In id, this message translates to:
  /// **'Bayar sebagian'**
  String get cpPartialPaidBadge;

  /// No description provided for @cpAlreadyPaidLabel.
  ///
  /// In id, this message translates to:
  /// **'Sudah dibayar'**
  String get cpAlreadyPaidLabel;

  /// No description provided for @cpRemainingDueLabel.
  ///
  /// In id, this message translates to:
  /// **'Sisa tagihan'**
  String get cpRemainingDueLabel;

  /// No description provided for @cpPartialPaidSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Sudah dibayar {paid} · Sisa tagihan belum lunas'**
  String cpPartialPaidSubtitle(String paid);

  /// No description provided for @cpPartialHouseNote.
  ///
  /// In id, this message translates to:
  /// **'Bayar sebagian · Sisa {remaining}'**
  String cpPartialHouseNote(String remaining);

  /// No description provided for @cpViewPaymentDetailBtn.
  ///
  /// In id, this message translates to:
  /// **'Lihat rincian pembayaran'**
  String get cpViewPaymentDetailBtn;

  /// No description provided for @cpRecordedByLabel.
  ///
  /// In id, this message translates to:
  /// **'Dicatat oleh: {name}'**
  String cpRecordedByLabel(String name);

  /// No description provided for @cpVerifiedByLabel.
  ///
  /// In id, this message translates to:
  /// **'Diverifikasi oleh: {name}'**
  String cpVerifiedByLabel(String name);

  /// No description provided for @logoutConfirmTitle.
  ///
  /// In id, this message translates to:
  /// **'Yakin Anda keluar?'**
  String get logoutConfirmTitle;

  /// No description provided for @logoutConfirmBody.
  ///
  /// In id, this message translates to:
  /// **'Semua sesi di HP ini akan dihapus: data offline, foto tersimpan, kunci sidik jari, dan draf. Anda perlu masuk lagi untuk memakai aplikasi.'**
  String get logoutConfirmBody;

  /// No description provided for @logoutConfirmAction.
  ///
  /// In id, this message translates to:
  /// **'Ya, keluar'**
  String get logoutConfirmAction;

  /// No description provided for @caResignSignOutNote.
  ///
  /// In id, this message translates to:
  /// **'Setelah mundur, Anda otomatis keluar dari aplikasi dan semua sesi di HP ini dihapus.'**
  String get caResignSignOutNote;

  /// No description provided for @caResignAskTitle.
  ///
  /// In id, this message translates to:
  /// **'Yakin mau berhenti jadi pengurus?'**
  String get caResignAskTitle;

  /// No description provided for @caResignCancel.
  ///
  /// In id, this message translates to:
  /// **'Batal'**
  String get caResignCancel;

  /// No description provided for @fieldSearchHouseOrResidentHint.
  ///
  /// In id, this message translates to:
  /// **'Cari blok, nomor rumah, atau nama warga'**
  String get fieldSearchHouseOrResidentHint;

  /// No description provided for @lmTitle.
  ///
  /// In id, this message translates to:
  /// **'Migrasi & Tunggakan Lama'**
  String get lmTitle;

  /// No description provided for @lmCutoffTitle.
  ///
  /// In id, this message translates to:
  /// **'Bulan mulai aplikasi'**
  String get lmCutoffTitle;

  /// No description provided for @lmCutoffSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Bulan sebelum ini dicatat sebagai tunggakan lama (pra-aplikasi).'**
  String get lmCutoffSubtitle;

  /// No description provided for @lmCutoffExplain.
  ///
  /// In id, this message translates to:
  /// **'Pilih bulan pertama iuran ditagih lewat aplikasi. Tagihan otomatis yang belum dibayar sebelum bulan ini dihapus supaya tidak tertagih ganda.'**
  String get lmCutoffExplain;

  /// No description provided for @lmStartMonthLabel.
  ///
  /// In id, this message translates to:
  /// **'Bulan mulai'**
  String get lmStartMonthLabel;

  /// No description provided for @lmStartMonthValue.
  ///
  /// In id, this message translates to:
  /// **'Mulai ditagih aplikasi: {month}'**
  String lmStartMonthValue(String month);

  /// No description provided for @lmStartMonthDefault.
  ///
  /// In id, this message translates to:
  /// **'Belum dipilih: memakai bulan komplek dibuat.'**
  String get lmStartMonthDefault;

  /// No description provided for @lmReviewDeadline.
  ///
  /// In id, this message translates to:
  /// **'Batas sanggah warga: {date}'**
  String lmReviewDeadline(String date);

  /// No description provided for @lmReviewNoDeadline.
  ///
  /// In id, this message translates to:
  /// **'Warga bisa menyanggah sampai data awal dikunci.'**
  String get lmReviewNoDeadline;

  /// No description provided for @lmSummary.
  ///
  /// In id, this message translates to:
  /// **'{houses} rumah · {months} bulan · {amount}'**
  String lmSummary(int houses, int months, String amount);

  /// No description provided for @lmNoArrearsYet.
  ///
  /// In id, this message translates to:
  /// **'Belum ada tunggakan lama yang dicatat.'**
  String get lmNoArrearsYet;

  /// No description provided for @lmNoneConfirmed.
  ///
  /// In id, this message translates to:
  /// **'Dikonfirmasi: tidak ada tunggakan lama.'**
  String get lmNoneConfirmed;

  /// No description provided for @lmEditCutoff.
  ///
  /// In id, this message translates to:
  /// **'Atur bulan mulai'**
  String get lmEditCutoff;

  /// No description provided for @lmNoneButton.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada tunggakan lama'**
  String get lmNoneButton;

  /// No description provided for @lmDefaultRateLabel.
  ///
  /// In id, this message translates to:
  /// **'Iuran per bulan dulu (opsional)'**
  String get lmDefaultRateLabel;

  /// No description provided for @lmPickDeadline.
  ///
  /// In id, this message translates to:
  /// **'Pilih batas sanggah warga (opsional)'**
  String get lmPickDeadline;

  /// No description provided for @lmClearDeadline.
  ///
  /// In id, this message translates to:
  /// **'Hapus batas sanggah'**
  String get lmClearDeadline;

  /// No description provided for @lmCutoffSaved.
  ///
  /// In id, this message translates to:
  /// **'Bulan mulai aplikasi: {month}.'**
  String lmCutoffSaved(String month);

  /// No description provided for @lmGridTitle.
  ///
  /// In id, this message translates to:
  /// **'Isi cepat tunggakan'**
  String get lmGridTitle;

  /// No description provided for @lmGridSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Ketuk kotak bulan yang belum dibayar. Tekan lama untuk nominal yang berbeda.'**
  String get lmGridSubtitle;

  /// No description provided for @lmRateLabel.
  ///
  /// In id, this message translates to:
  /// **'Nominal per bulan'**
  String get lmRateLabel;

  /// No description provided for @lmSearchHouse.
  ///
  /// In id, this message translates to:
  /// **'Cari rumah'**
  String get lmSearchHouse;

  /// No description provided for @lmPasteWa.
  ///
  /// In id, this message translates to:
  /// **'Tempel daftar dari WhatsApp'**
  String get lmPasteWa;

  /// No description provided for @lmShow12Months.
  ///
  /// In id, this message translates to:
  /// **'Tampilkan 12 bulan'**
  String get lmShow12Months;

  /// No description provided for @lmShow24Months.
  ///
  /// In id, this message translates to:
  /// **'Tampilkan 24 bulan'**
  String get lmShow24Months;

  /// No description provided for @lmNoHouses.
  ///
  /// In id, this message translates to:
  /// **'Belum ada rumah. Impor rumah dari Excel dulu.'**
  String get lmNoHouses;

  /// No description provided for @lmHouse.
  ///
  /// In id, this message translates to:
  /// **'Rumah'**
  String get lmHouse;

  /// No description provided for @lmDraftSummary.
  ///
  /// In id, this message translates to:
  /// **'Belum disimpan: {houses} rumah, {months} bulan, {amount}'**
  String lmDraftSummary(int houses, int months, String amount);

  /// No description provided for @lmDiscard.
  ///
  /// In id, this message translates to:
  /// **'Buang perubahan'**
  String get lmDiscard;

  /// No description provided for @lmSaveGrid.
  ///
  /// In id, this message translates to:
  /// **'Simpan tunggakan'**
  String get lmSaveGrid;

  /// No description provided for @lmRateRequired.
  ///
  /// In id, this message translates to:
  /// **'Isi nominal per bulan dulu.'**
  String get lmRateRequired;

  /// No description provided for @lmSaved.
  ///
  /// In id, this message translates to:
  /// **'{count} bulan tersimpan, {deleted} dihapus.'**
  String lmSaved(int count, int deleted);

  /// No description provided for @lmSavedWithConflicts.
  ///
  /// In id, this message translates to:
  /// **'{count} bulan tersimpan. {conflicts} baris dilewati karena bentrok dengan tagihan yang ada.'**
  String lmSavedWithConflicts(int count, int conflicts);

  /// No description provided for @lmCellAmountTitle.
  ///
  /// In id, this message translates to:
  /// **'Nominal {month}'**
  String lmCellAmountTitle(String month);

  /// No description provided for @lmPasteHint.
  ///
  /// In id, this message translates to:
  /// **'Satu rumah per baris, mis. \"B2 ❌ Agu Sep Okt\". Bulan tanpa tahun dianggap sebelum {month}. Rumah yang tidak dikenal tidak dibuat.'**
  String lmPasteHint(String month);

  /// No description provided for @lmPasteLabel.
  ///
  /// In id, this message translates to:
  /// **'Rekap dari grup WhatsApp'**
  String get lmPasteLabel;

  /// No description provided for @lmPasteCheck.
  ///
  /// In id, this message translates to:
  /// **'Periksa'**
  String get lmPasteCheck;

  /// No description provided for @lmPasteNothing.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada baris rumah yang terbaca.'**
  String get lmPasteNothing;

  /// No description provided for @lmPasteApply.
  ///
  /// In id, this message translates to:
  /// **'Masukkan ke grid ({count})'**
  String lmPasteApply(int count);

  /// No description provided for @lmPasteApplied.
  ///
  /// In id, this message translates to:
  /// **'{count} rumah dimasukkan ke grid. Periksa lalu simpan.'**
  String lmPasteApplied(int count);

  /// No description provided for @lmPasteNoMonths.
  ///
  /// In id, this message translates to:
  /// **'tanpa bulan menunggak'**
  String get lmPasteNoMonths;

  /// No description provided for @lmLineMatched.
  ///
  /// In id, this message translates to:
  /// **'Cocok: {house}'**
  String lmLineMatched(String house);

  /// No description provided for @lmLineAmbiguous.
  ///
  /// In id, this message translates to:
  /// **'Ambigu, pilih rumahnya'**
  String get lmLineAmbiguous;

  /// No description provided for @lmLineUnmatched.
  ///
  /// In id, this message translates to:
  /// **'Rumah tidak dikenal'**
  String get lmLineUnmatched;

  /// No description provided for @lmLineNoMonths.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada bulan menunggak'**
  String get lmLineNoMonths;

  /// No description provided for @lmLineRejected.
  ///
  /// In id, this message translates to:
  /// **'Bukan tunggakan lama (sudah masuk aplikasi): {months}'**
  String lmLineRejected(String months);

  /// No description provided for @lmLineUnknown.
  ///
  /// In id, this message translates to:
  /// **'Kata tidak dikenal: {words}'**
  String lmLineUnknown(String words);

  /// No description provided for @lmChooseHouse.
  ///
  /// In id, this message translates to:
  /// **'Pilih rumah'**
  String get lmChooseHouse;

  /// No description provided for @lmSkip.
  ///
  /// In id, this message translates to:
  /// **'Lewati baris ini'**
  String get lmSkip;

  /// No description provided for @lmLockSection.
  ///
  /// In id, this message translates to:
  /// **'Kunci data awal'**
  String get lmLockSection;

  /// No description provided for @lmLockHint.
  ///
  /// In id, this message translates to:
  /// **'Setelah dikunci, koreksi tunggakan lama butuh persetujuan pengurus kedua.'**
  String get lmLockHint;

  /// No description provided for @lmLockedHint.
  ///
  /// In id, this message translates to:
  /// **'Data awal sudah dikunci. Koreksi lewat detail rumah.'**
  String get lmLockedHint;

  /// No description provided for @lmLockedPill.
  ///
  /// In id, this message translates to:
  /// **'Terkunci'**
  String get lmLockedPill;

  /// No description provided for @lmLockAction.
  ///
  /// In id, this message translates to:
  /// **'Kunci data awal'**
  String get lmLockAction;

  /// No description provided for @lmLockTitle.
  ///
  /// In id, this message translates to:
  /// **'Kunci data awal sekarang?'**
  String get lmLockTitle;

  /// No description provided for @lmLockBody.
  ///
  /// In id, this message translates to:
  /// **'Bulan mulai tidak bisa diubah lagi, masa sanggah warga ditutup, dan koreksi berikutnya butuh pengurus kedua.'**
  String get lmLockBody;

  /// No description provided for @lmLocked.
  ///
  /// In id, this message translates to:
  /// **'Data awal dikunci.'**
  String get lmLocked;

  /// No description provided for @lmLockBlocked.
  ///
  /// In id, this message translates to:
  /// **'Masih ada {count} sanggahan warga yang belum dijawab.'**
  String lmLockBlocked(int count);

  /// No description provided for @lmSaveFirst.
  ///
  /// In id, this message translates to:
  /// **'Simpan atau buang perubahan grid dulu.'**
  String get lmSaveFirst;

  /// No description provided for @lmDisputeTitle.
  ///
  /// In id, this message translates to:
  /// **'Sanggahan data awal'**
  String get lmDisputeTitle;

  /// No description provided for @lmDisputeSubtitle.
  ///
  /// In id, this message translates to:
  /// **'Setujui berarti bulan itu dianggap lunas sebelum aplikasi, tanpa menambah kas.'**
  String get lmDisputeSubtitle;

  /// No description provided for @lmDisputeEmpty.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada sanggahan yang menunggu.'**
  String get lmDisputeEmpty;

  /// No description provided for @lmDisputeLine.
  ///
  /// In id, this message translates to:
  /// **'Rumah {house} · {month} · {amount}'**
  String lmDisputeLine(String house, String month, String amount);

  /// No description provided for @lmDisputeOwnHouse.
  ///
  /// In id, this message translates to:
  /// **'Rumah Anda sendiri: minta pengurus lain yang memutuskan.'**
  String get lmDisputeOwnHouse;

  /// No description provided for @lmApproveExempt.
  ///
  /// In id, this message translates to:
  /// **'Setujui (bebaskan)'**
  String get lmApproveExempt;

  /// No description provided for @lmReject.
  ///
  /// In id, this message translates to:
  /// **'Tolak'**
  String get lmReject;

  /// No description provided for @lmRejectTitle.
  ///
  /// In id, this message translates to:
  /// **'Tolak sanggahan'**
  String get lmRejectTitle;

  /// No description provided for @lmRejectReason.
  ///
  /// In id, this message translates to:
  /// **'Alasan penolakan'**
  String get lmRejectReason;

  /// No description provided for @lmDisputeApproved.
  ///
  /// In id, this message translates to:
  /// **'Sanggahan disetujui. Bulan itu tercatat lunas pra-aplikasi.'**
  String get lmDisputeApproved;

  /// No description provided for @lmDisputeRejected.
  ///
  /// In id, this message translates to:
  /// **'Sanggahan ditolak. Warga mendapat alasannya.'**
  String get lmDisputeRejected;

  /// No description provided for @lmHistoryTitle.
  ///
  /// In id, this message translates to:
  /// **'Riwayat & tunggakan lama'**
  String get lmHistoryTitle;

  /// No description provided for @lmHistoryEmpty.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada data sebelum aplikasi untuk rumah ini.'**
  String get lmHistoryEmpty;

  /// No description provided for @lmOpenMigration.
  ///
  /// In id, this message translates to:
  /// **'Atur tunggakan lama'**
  String get lmOpenMigration;

  /// No description provided for @lmExempt.
  ///
  /// In id, this message translates to:
  /// **'Bebaskan'**
  String get lmExempt;

  /// No description provided for @lmAdjust.
  ///
  /// In id, this message translates to:
  /// **'Ubah nominal'**
  String get lmAdjust;

  /// No description provided for @lmDelete.
  ///
  /// In id, this message translates to:
  /// **'Hapus'**
  String get lmDelete;

  /// No description provided for @lmExemptTitle.
  ///
  /// In id, this message translates to:
  /// **'Bebaskan {month}?'**
  String lmExemptTitle(String month);

  /// No description provided for @lmAdjustTitle.
  ///
  /// In id, this message translates to:
  /// **'Ubah nominal {month}'**
  String lmAdjustTitle(String month);

  /// No description provided for @lmDeleteTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus catatan {month}?'**
  String lmDeleteTitle(String month);

  /// No description provided for @lmReasonLabel.
  ///
  /// In id, this message translates to:
  /// **'Alasan (wajib)'**
  String get lmReasonLabel;

  /// No description provided for @lmNeedsSecondOfficer.
  ///
  /// In id, this message translates to:
  /// **'Data awal sudah dikunci: perubahan ini menunggu persetujuan pengurus kedua.'**
  String get lmNeedsSecondOfficer;

  /// No description provided for @lmAdjustPending.
  ///
  /// In id, this message translates to:
  /// **'Usulan terkirim. Menunggu persetujuan pengurus kedua.'**
  String get lmAdjustPending;

  /// No description provided for @lmAdjustDone.
  ///
  /// In id, this message translates to:
  /// **'Catatan tunggakan lama diperbarui.'**
  String get lmAdjustDone;

  /// No description provided for @lmBadgePreApp.
  ///
  /// In id, this message translates to:
  /// **'Pra-aplikasi'**
  String get lmBadgePreApp;

  /// No description provided for @lmBadgePrepaid.
  ///
  /// In id, this message translates to:
  /// **'Lunas pra-aplikasi'**
  String get lmBadgePrepaid;

  /// No description provided for @lmBadgeLumpsum.
  ///
  /// In id, this message translates to:
  /// **'Tunggakan gelondongan'**
  String get lmBadgeLumpsum;

  /// No description provided for @lmBadgeExempt.
  ///
  /// In id, this message translates to:
  /// **'Dibebaskan'**
  String get lmBadgeExempt;

  /// No description provided for @lmExcelPreview.
  ///
  /// In id, this message translates to:
  /// **'Data lama di file: {houses} rumah, {months} bulan menunggak, {lumpsum} gelondongan, {prepaid} bulan lunas di muka. Ikut disimpan saat impor.'**
  String lmExcelPreview(int houses, int months, int lumpsum, int prepaid);

  /// No description provided for @lmExcelMoreIssues.
  ///
  /// In id, this message translates to:
  /// **'…dan {count} catatan lain.'**
  String lmExcelMoreIssues(int count);

  /// No description provided for @lmPriorArrearsBadge.
  ///
  /// In id, this message translates to:
  /// **'Menunggak {count} bln lalu'**
  String lmPriorArrearsBadge(int count);

  /// No description provided for @lmRecapButton.
  ///
  /// In id, this message translates to:
  /// **'Salin Rekap WA'**
  String get lmRecapButton;

  /// No description provided for @lmRecapTitle.
  ///
  /// In id, this message translates to:
  /// **'Rekap iuran {complex} per {month}'**
  String lmRecapTitle(String complex, String month);

  /// No description provided for @lmRecapAllPaid.
  ///
  /// In id, this message translates to:
  /// **'Semua rumah sudah lunas. Terima kasih 🙏'**
  String get lmRecapAllPaid;

  /// No description provided for @lmRecapCopied.
  ///
  /// In id, this message translates to:
  /// **'Rekap disalin. Tempel di grup WhatsApp warga.'**
  String get lmRecapCopied;

  /// No description provided for @lmPriorArrearsVerify.
  ///
  /// In id, this message translates to:
  /// **'Masih ada tunggakan {count} bulan sebelumnya'**
  String lmPriorArrearsVerify(int count);

  /// No description provided for @lmApprovalBadgeLegacy.
  ///
  /// In id, this message translates to:
  /// **'Koreksi tunggakan lama'**
  String get lmApprovalBadgeLegacy;

  /// No description provided for @lmAllYearsTotal.
  ///
  /// In id, this message translates to:
  /// **'Total semua tunggakan: {amount} ({count} bln)'**
  String lmAllYearsTotal(String amount, int count);

  /// No description provided for @lmPayArrears.
  ///
  /// In id, this message translates to:
  /// **'Bayar tunggakan ({count} bln)'**
  String lmPayArrears(int count);

  /// No description provided for @lmDisputeBtn.
  ///
  /// In id, this message translates to:
  /// **'Sudah bayar? Sanggah'**
  String get lmDisputeBtn;

  /// No description provided for @lmDisputeDialogTitle.
  ///
  /// In id, this message translates to:
  /// **'Sanggah tagihan {month}'**
  String lmDisputeDialogTitle(String month);

  /// No description provided for @lmDisputeDialogBody.
  ///
  /// In id, this message translates to:
  /// **'Ceritakan kapan dan ke siapa Anda membayar dulu. Pengurus akan mencocokkan dengan catatan lama.'**
  String get lmDisputeDialogBody;

  /// No description provided for @lmDisputeReasonLabel.
  ///
  /// In id, this message translates to:
  /// **'Keterangan (wajib)'**
  String get lmDisputeReasonLabel;

  /// No description provided for @lmDisputeSend.
  ///
  /// In id, this message translates to:
  /// **'Kirim sanggahan'**
  String get lmDisputeSend;

  /// No description provided for @lmDisputeSent.
  ///
  /// In id, this message translates to:
  /// **'Sanggahan terkirim. Pengurus akan memeriksanya.'**
  String get lmDisputeSent;

  /// No description provided for @lmDisputePending.
  ///
  /// In id, this message translates to:
  /// **'Sanggahan Anda sedang diperiksa pengurus'**
  String get lmDisputePending;

  /// No description provided for @lmDisputeRejectedNote.
  ///
  /// In id, this message translates to:
  /// **'Sanggahan sebelumnya ditolak: {note}'**
  String lmDisputeRejectedNote(String note);

  /// No description provided for @homeArrearsTotalNote.
  ///
  /// In id, this message translates to:
  /// **'Total tunggakan {count} bulan'**
  String homeArrearsTotalNote(int count);

  /// No description provided for @lmHomePaidButPrior.
  ///
  /// In id, this message translates to:
  /// **'{month} lunas · Masih ada {count} bln tunggakan sebelumnya'**
  String lmHomePaidButPrior(String month, int count);

  /// No description provided for @lmReviewBanner.
  ///
  /// In id, this message translates to:
  /// **'Pengurus mencatat tunggakan lama untuk rumah Anda. Periksa, lalu sanggah bila sudah dibayar.'**
  String get lmReviewBanner;

  /// No description provided for @lmReviewBannerDeadline.
  ///
  /// In id, this message translates to:
  /// **'Batas sanggah: {date}'**
  String lmReviewBannerDeadline(String date);

  /// No description provided for @lmReviewBannerAction.
  ///
  /// In id, this message translates to:
  /// **'Periksa catatan'**
  String get lmReviewBannerAction;

  /// No description provided for @lmQuickPayLegacy.
  ///
  /// In id, this message translates to:
  /// **'Lunasi tunggakan lama ({count} bln)'**
  String lmQuickPayLegacy(int count);

  /// No description provided for @lmQuickPayUntilNow.
  ///
  /// In id, this message translates to:
  /// **'Semua sampai bulan ini ({count} bln)'**
  String lmQuickPayUntilNow(int count);

  /// No description provided for @lmSkipWarning.
  ///
  /// In id, this message translates to:
  /// **'Masih ada tunggakan lebih lama ({months}). Sebaiknya dilunasi lebih dulu.'**
  String lmSkipWarning(String months);

  /// No description provided for @lmSplitInfo.
  ///
  /// In id, this message translates to:
  /// **'Maksimal 24 bulan per transfer. Sisa {count} bulan bisa dibayar di transfer berikutnya.'**
  String lmSplitInfo(int count);

  /// No description provided for @lmMatrixTab.
  ///
  /// In id, this message translates to:
  /// **'Matriks Tahunan'**
  String get lmMatrixTab;

  /// No description provided for @lmMatrixAllBlocks.
  ///
  /// In id, this message translates to:
  /// **'Semua blok'**
  String get lmMatrixAllBlocks;

  /// No description provided for @lmMatrixSearch.
  ///
  /// In id, this message translates to:
  /// **'Cari nomor rumah'**
  String get lmMatrixSearch;

  /// No description provided for @lmMatrixEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada data untuk tahun ini.'**
  String get lmMatrixEmpty;

  /// No description provided for @lmMatrixLoadFailed.
  ///
  /// In id, this message translates to:
  /// **'Gagal memuat matriks. Coba lagi.'**
  String get lmMatrixLoadFailed;

  /// No description provided for @lmLegendPaid.
  ///
  /// In id, this message translates to:
  /// **'Lunas'**
  String get lmLegendPaid;

  /// No description provided for @lmLegendUnpaid.
  ///
  /// In id, this message translates to:
  /// **'Belum bayar'**
  String get lmLegendUnpaid;

  /// No description provided for @lmLegendPartial.
  ///
  /// In id, this message translates to:
  /// **'Kurang bayar'**
  String get lmLegendPartial;

  /// No description provided for @lmLegendPending.
  ///
  /// In id, this message translates to:
  /// **'Menunggu'**
  String get lmLegendPending;

  /// No description provided for @lmLegendExempt.
  ///
  /// In id, this message translates to:
  /// **'Bebas'**
  String get lmLegendExempt;

  /// No description provided for @lmLegendNone.
  ///
  /// In id, this message translates to:
  /// **'Belum ditagih'**
  String get lmLegendNone;

  /// No description provided for @lmMatrixHint.
  ///
  /// In id, this message translates to:
  /// **'Status iuran tiap rumah, tanpa nominal.'**
  String get lmMatrixHint;

  /// No description provided for @lmPasteExample.
  ///
  /// In id, this message translates to:
  /// **'B2 ❌ Agu Sep Okt Des\nC1 ❌ Des'**
  String get lmPasteExample;

  /// No description provided for @lmMatrixThisMonth.
  ///
  /// In id, this message translates to:
  /// **'Bulan ini'**
  String get lmMatrixThisMonth;

  /// No description provided for @reqReject.
  ///
  /// In id, this message translates to:
  /// **'Tolak'**
  String get reqReject;

  /// No description provided for @reqApprove.
  ///
  /// In id, this message translates to:
  /// **'Setujui'**
  String get reqApprove;

  /// No description provided for @reqApprovePoints.
  ///
  /// In id, this message translates to:
  /// **'Setujui +{points}'**
  String reqApprovePoints(int points);

  /// No description provided for @reqViewPhotos.
  ///
  /// In id, this message translates to:
  /// **'Lihat foto ({count})'**
  String reqViewPhotos(int count);

  /// No description provided for @reqViewProof.
  ///
  /// In id, this message translates to:
  /// **'Lihat bukti'**
  String get reqViewProof;

  /// No description provided for @reqKeepDeduction.
  ///
  /// In id, this message translates to:
  /// **'Tetap dipotong'**
  String get reqKeepDeduction;

  /// No description provided for @reqAcceptDispute.
  ///
  /// In id, this message translates to:
  /// **'Terima sanggahan'**
  String get reqAcceptDispute;

  /// No description provided for @reqRecheckProof.
  ///
  /// In id, this message translates to:
  /// **'Periksa ulang bukti'**
  String get reqRecheckProof;

  /// No description provided for @reqAssignStandIn.
  ///
  /// In id, this message translates to:
  /// **'Tunjuk pengganti'**
  String get reqAssignStandIn;

  /// No description provided for @reqApproveCashAdvance.
  ///
  /// In id, this message translates to:
  /// **'Setujui kasbon'**
  String get reqApproveCashAdvance;

  /// No description provided for @reqCommitteeAnswer.
  ///
  /// In id, this message translates to:
  /// **'Jawaban pengurus: {note}'**
  String reqCommitteeAnswer(String note);

  /// No description provided for @paymentDisputeBtn.
  ///
  /// In id, this message translates to:
  /// **'Sanggah penolakan'**
  String get paymentDisputeBtn;

  /// No description provided for @paperLogbookBtn.
  ///
  /// In id, this message translates to:
  /// **'Catat dari buku kertas'**
  String get paperLogbookBtn;

  /// No description provided for @showOlderRoundsBtn.
  ///
  /// In id, this message translates to:
  /// **'Tampilkan ronde sebelumnya'**
  String get showOlderRoundsBtn;

  /// No description provided for @coordinatorRatingLabel.
  ///
  /// In id, this message translates to:
  /// **'Nilai koordinator'**
  String get coordinatorRatingLabel;

  /// No description provided for @closeBookMonthLabel.
  ///
  /// In id, this message translates to:
  /// **'Bulan yang ditutup'**
  String get closeBookMonthLabel;

  /// No description provided for @markPaidBtn.
  ///
  /// In id, this message translates to:
  /// **'Catat bayar'**
  String get markPaidBtn;

  /// No description provided for @securityComplaintCommitteeOnly.
  ///
  /// In id, this message translates to:
  /// **'Keluhan keamanan ditutup oleh pengurus. Sampaikan hasilnya ke pengurus.'**
  String get securityComplaintCommitteeOnly;

  /// No description provided for @moneyDuplicateTitle.
  ///
  /// In id, this message translates to:
  /// **'Catatan yang sama sudah ada'**
  String get moneyDuplicateTitle;

  /// No description provided for @moneyDuplicateBody.
  ///
  /// In id, this message translates to:
  /// **'{amount} pada {date} sudah dicatat oleh {name}: {description}.\n\nCatat lagi hanya kalau ini memang uang yang berbeda.'**
  String moneyDuplicateBody(
    String amount,
    String date,
    String description,
    String name,
  );

  /// No description provided for @moneyDuplicateConfirm.
  ///
  /// In id, this message translates to:
  /// **'Tetap catat'**
  String get moneyDuplicateConfirm;

  /// No description provided for @apTitle.
  ///
  /// In id, this message translates to:
  /// **'Titik absen satpam'**
  String get apTitle;

  /// No description provided for @apIntro.
  ///
  /// In id, this message translates to:
  /// **'Satpam hanya bisa masuk shift kalau berada di titik ini. Boleh dikosongkan; begitu ada satu titik, aturannya langsung wajib.'**
  String get apIntro;

  /// No description provided for @apDemoOnly.
  ///
  /// In id, this message translates to:
  /// **'Di mode demo, titik absen belum bisa diatur.'**
  String get apDemoOnly;

  /// No description provided for @apOffline.
  ///
  /// In id, this message translates to:
  /// **'Belum tersambung ke server. Buka lagi saat ada internet.'**
  String get apOffline;

  /// No description provided for @apDefaultName.
  ///
  /// In id, this message translates to:
  /// **'Pos Satpam'**
  String get apDefaultName;

  /// No description provided for @apNameRequired.
  ///
  /// In id, this message translates to:
  /// **'Isi nama titik dulu, misalnya Pos Satpam Depan.'**
  String get apNameRequired;

  /// No description provided for @apNameTaken.
  ///
  /// In id, this message translates to:
  /// **'Nama titik ini sudah ada. Pakai nama lain.'**
  String get apNameTaken;

  /// No description provided for @apReadingLocation.
  ///
  /// In id, this message translates to:
  /// **'Membaca lokasi...'**
  String get apReadingLocation;

  /// No description provided for @apSaving.
  ///
  /// In id, this message translates to:
  /// **'Menyimpan...'**
  String get apSaving;

  /// No description provided for @apSaved.
  ///
  /// In id, this message translates to:
  /// **'Titik {name} tersimpan. Berlaku untuk absen berikutnya.'**
  String apSaved(String name);

  /// No description provided for @apStateOff.
  ///
  /// In id, this message translates to:
  /// **'Belum diatur'**
  String get apStateOff;

  /// No description provided for @apStateOn.
  ///
  /// In id, this message translates to:
  /// **'Aktif dan wajib'**
  String get apStateOn;

  /// No description provided for @apStateOffHint.
  ///
  /// In id, this message translates to:
  /// **'Satpam bisa masuk shift tanpa cek titik lokasi.'**
  String get apStateOffHint;

  /// No description provided for @apStateOnHint.
  ///
  /// In id, this message translates to:
  /// **'Satpam cukup berada di salah satu titik ini saat menekan Mulai shift.'**
  String get apStateOnHint;

  /// No description provided for @apWithin.
  ///
  /// In id, this message translates to:
  /// **'Absen dalam jarak {meters} m'**
  String apWithin(int meters);

  /// No description provided for @apSavedBy.
  ///
  /// In id, this message translates to:
  /// **'Disimpan {name}, {time}'**
  String apSavedBy(String name, String time);

  /// No description provided for @apYouInside.
  ///
  /// In id, this message translates to:
  /// **'Anda {distance} dari titik ini, di dalam jarak absen'**
  String apYouInside(String distance);

  /// No description provided for @apYouOutside.
  ///
  /// In id, this message translates to:
  /// **'Anda {distance} dari titik ini, di luar jarak absen'**
  String apYouOutside(String distance);

  /// No description provided for @apTestHere.
  ///
  /// In id, this message translates to:
  /// **'Coba cek jarak dari tempat saya'**
  String get apTestHere;

  /// No description provided for @apEdit.
  ///
  /// In id, this message translates to:
  /// **'Ubah'**
  String get apEdit;

  /// No description provided for @apDelete.
  ///
  /// In id, this message translates to:
  /// **'Hapus'**
  String get apDelete;

  /// No description provided for @apDeleteTitle.
  ///
  /// In id, this message translates to:
  /// **'Hapus titik {name}?'**
  String apDeleteTitle(String name);

  /// No description provided for @apDeleteBody.
  ///
  /// In id, this message translates to:
  /// **'Satpam tidak bisa lagi absen di {name}. Titik lain tetap wajib.'**
  String apDeleteBody(String name);

  /// No description provided for @apDeleted.
  ///
  /// In id, this message translates to:
  /// **'Titik {name} dihapus.'**
  String apDeleted(String name);

  /// No description provided for @apTurnOffTitle.
  ///
  /// In id, this message translates to:
  /// **'Matikan aturan titik absen?'**
  String get apTurnOffTitle;

  /// No description provided for @apTurnOffBody.
  ///
  /// In id, this message translates to:
  /// **'{name} adalah titik terakhir. Setelah dihapus, satpam bisa masuk shift tanpa cek lokasi. Pengurus lain diberi tahu.'**
  String apTurnOffBody(String name);

  /// No description provided for @apTurnOff.
  ///
  /// In id, this message translates to:
  /// **'Matikan'**
  String get apTurnOff;

  /// No description provided for @apTurnedOff.
  ///
  /// In id, this message translates to:
  /// **'Aturan titik absen dimatikan.'**
  String get apTurnedOff;

  /// No description provided for @apUseCheckpointTitle.
  ///
  /// In id, this message translates to:
  /// **'Pakai lokasi titik patroli?'**
  String get apUseCheckpointTitle;

  /// No description provided for @apUseCheckpointBody.
  ///
  /// In id, this message translates to:
  /// **'Lokasi titik patroli {checkpoint} dipakai untuk titik absen {name}.'**
  String apUseCheckpointBody(String checkpoint, String name);

  /// No description provided for @apUse.
  ///
  /// In id, this message translates to:
  /// **'Pakai'**
  String get apUse;

  /// No description provided for @apMaxPoints.
  ///
  /// In id, this message translates to:
  /// **'Sudah 5 titik, jumlah paling banyak. Hapus salah satu untuk menambah.'**
  String get apMaxPoints;

  /// No description provided for @apEditHeading.
  ///
  /// In id, this message translates to:
  /// **'Ubah {name}'**
  String apEditHeading(String name);

  /// No description provided for @apAddFirstHeading.
  ///
  /// In id, this message translates to:
  /// **'Atur titik absen'**
  String get apAddFirstHeading;

  /// No description provided for @apAddMoreHeading.
  ///
  /// In id, this message translates to:
  /// **'Tambah titik lain'**
  String get apAddMoreHeading;

  /// No description provided for @apNameLabel.
  ///
  /// In id, this message translates to:
  /// **'Nama titik'**
  String get apNameLabel;

  /// No description provided for @apNameHint.
  ///
  /// In id, this message translates to:
  /// **'Misalnya Pos Satpam Depan'**
  String get apNameHint;

  /// No description provided for @apRadiusLabel.
  ///
  /// In id, this message translates to:
  /// **'Seberapa dekat satpam harus berada?'**
  String get apRadiusLabel;

  /// No description provided for @apRadiusChip.
  ///
  /// In id, this message translates to:
  /// **'{meters} m'**
  String apRadiusChip(int meters);

  /// No description provided for @apRadiusRecommended.
  ///
  /// In id, this message translates to:
  /// **'{meters} m (disarankan)'**
  String apRadiusRecommended(int meters);

  /// No description provided for @apRadiusHint.
  ///
  /// In id, this message translates to:
  /// **'GPS HP bisa meleset 5 sampai 30 m. Pakai 100 m kalau pos beratap beton atau di antara bangunan tinggi.'**
  String get apRadiusHint;

  /// No description provided for @apSaveHere.
  ///
  /// In id, this message translates to:
  /// **'Simpan lokasi saya sebagai titik absen'**
  String get apSaveHere;

  /// No description provided for @apSaveHereHint.
  ///
  /// In id, this message translates to:
  /// **'Berdiri di pos satpam lalu tekan tombol ini. Setelah tersimpan, satpam wajib absen di titik ini.'**
  String get apSaveHereHint;

  /// No description provided for @apSaveEdit.
  ///
  /// In id, this message translates to:
  /// **'Simpan perubahan'**
  String get apSaveEdit;

  /// No description provided for @apMoveHere.
  ///
  /// In id, this message translates to:
  /// **'Pindahkan titik ke lokasi saya'**
  String get apMoveHere;

  /// No description provided for @apCancelEdit.
  ///
  /// In id, this message translates to:
  /// **'Batal ubah'**
  String get apCancelEdit;

  /// No description provided for @apFromCheckpoint.
  ///
  /// In id, this message translates to:
  /// **'Sedang tidak di pos? Pakai lokasi titik patroli yang sudah tersimpan:'**
  String get apFromCheckpoint;

  /// No description provided for @apHistory.
  ///
  /// In id, this message translates to:
  /// **'Riwayat lokasi absen'**
  String get apHistory;

  /// No description provided for @apHistoryHint.
  ///
  /// In id, this message translates to:
  /// **'30 percobaan terakhir, termasuk yang ditolak.'**
  String get apHistoryHint;

  /// No description provided for @apHistoryEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada absen yang dicek lokasinya.'**
  String get apHistoryEmpty;

  /// No description provided for @apLogOk.
  ///
  /// In id, this message translates to:
  /// **'Di titik absen'**
  String get apLogOk;

  /// No description provided for @apLogPermit.
  ///
  /// In id, this message translates to:
  /// **'Dengan izin pengurus'**
  String get apLogPermit;

  /// No description provided for @apLogFake.
  ///
  /// In id, this message translates to:
  /// **'Ditolak: lokasi palsu'**
  String get apLogFake;

  /// No description provided for @apLogOutside.
  ///
  /// In id, this message translates to:
  /// **'Ditolak: di luar titik'**
  String get apLogOutside;

  /// No description provided for @apLogInaccurate.
  ///
  /// In id, this message translates to:
  /// **'Ditolak: GPS kurang tepat'**
  String get apLogInaccurate;

  /// No description provided for @apLogOldApp.
  ///
  /// In id, this message translates to:
  /// **'Ditolak: aplikasi versi lama'**
  String get apLogOldApp;

  /// No description provided for @apLogNoLocation.
  ///
  /// In id, this message translates to:
  /// **'Lokasi tidak terbaca'**
  String get apLogNoLocation;

  /// No description provided for @apLogDistance.
  ///
  /// In id, this message translates to:
  /// **'{distance} dari {point}'**
  String apLogDistance(String distance, String point);

  /// No description provided for @apLogPermitBy.
  ///
  /// In id, this message translates to:
  /// **'Diizinkan {name}. Alasan: {reason}'**
  String apLogPermitBy(String name, String reason);

  /// No description provided for @apPermitCardTitle.
  ///
  /// In id, this message translates to:
  /// **'Satpam minta izin absen di luar titik'**
  String get apPermitCardTitle;

  /// No description provided for @apPermitCardHint.
  ///
  /// In id, this message translates to:
  /// **'Pastikan lewat telepon bahwa satpam memang di pos. Izin berlaku 30 menit dan hanya sekali.'**
  String get apPermitCardHint;

  /// No description provided for @apPermitReason.
  ///
  /// In id, this message translates to:
  /// **'Alasan: {reason}'**
  String apPermitReason(String reason);

  /// No description provided for @apPermitAllow.
  ///
  /// In id, this message translates to:
  /// **'Izinkan sekali'**
  String get apPermitAllow;

  /// No description provided for @apPermitOwn.
  ///
  /// In id, this message translates to:
  /// **'Ini permintaan Anda sendiri. Pengurus lain yang memutuskan.'**
  String get apPermitOwn;

  /// No description provided for @apPermitApproved.
  ///
  /// In id, this message translates to:
  /// **'{name} diizinkan absen sekali.'**
  String apPermitApproved(String name);

  /// No description provided for @apPermitRejected.
  ///
  /// In id, this message translates to:
  /// **'Permintaan {name} ditolak.'**
  String apPermitRejected(String name);

  /// No description provided for @apGuardTitle.
  ///
  /// In id, this message translates to:
  /// **'Absen harus di titik ini'**
  String get apGuardTitle;

  /// No description provided for @apGuardPoint.
  ///
  /// In id, this message translates to:
  /// **'{name}, dalam jarak {meters} m'**
  String apGuardPoint(String name, int meters);

  /// No description provided for @apGuardInside.
  ///
  /// In id, this message translates to:
  /// **'{distance} dari {name}, siap absen'**
  String apGuardInside(String distance, String name);

  /// No description provided for @apGuardApproximate.
  ///
  /// In id, this message translates to:
  /// **'Izin lokasi HP ini masih \"Perkiraan\". Buka pengaturan aplikasi, pilih Izin lalu Lokasi, dan nyalakan \"Gunakan lokasi akurat\".'**
  String get apGuardApproximate;

  /// No description provided for @apGuardPermitOk.
  ///
  /// In id, this message translates to:
  /// **'Pengurus mengizinkan. Tekan Mulai shift'**
  String get apGuardPermitOk;

  /// No description provided for @apGuardPermitOkUntil.
  ///
  /// In id, this message translates to:
  /// **'Diizinkan sampai {time}. Tekan Mulai shift'**
  String apGuardPermitOkUntil(String time);

  /// No description provided for @apGuardPermitWaiting.
  ///
  /// In id, this message translates to:
  /// **'Menunggu izin pengurus. Layar ini memuat ulang sendiri.'**
  String get apGuardPermitWaiting;

  /// No description provided for @apGuardPermitRefresh.
  ///
  /// In id, this message translates to:
  /// **'Cek izin'**
  String get apGuardPermitRefresh;

  /// No description provided for @apGuardPermitRejected.
  ///
  /// In id, this message translates to:
  /// **'Izin sebelumnya ditolak pengurus.'**
  String get apGuardPermitRejected;

  /// No description provided for @apGuardPermitExpired.
  ///
  /// In id, this message translates to:
  /// **'Izin sebelumnya sudah lewat waktu.'**
  String get apGuardPermitExpired;

  /// No description provided for @apGuardCheck.
  ///
  /// In id, this message translates to:
  /// **'Cek jarak saya'**
  String get apGuardCheck;

  /// No description provided for @apGuardCheckAgain.
  ///
  /// In id, this message translates to:
  /// **'Cek lokasi lagi'**
  String get apGuardCheckAgain;

  /// No description provided for @apGuardOpenSettings.
  ///
  /// In id, this message translates to:
  /// **'Buka pengaturan HP'**
  String get apGuardOpenSettings;

  /// No description provided for @apGuardAskPermit.
  ///
  /// In id, this message translates to:
  /// **'Minta izin pengurus'**
  String get apGuardAskPermit;

  /// No description provided for @apGuardAskTitle.
  ///
  /// In id, this message translates to:
  /// **'Minta izin absen'**
  String get apGuardAskTitle;

  /// No description provided for @apGuardAskBody.
  ///
  /// In id, this message translates to:
  /// **'Pengurus melihat alasan dan jarak Anda dari titik absen. Izin hanya untuk shift ini.'**
  String get apGuardAskBody;

  /// No description provided for @apGuardAskReason.
  ///
  /// In id, this message translates to:
  /// **'Alasan, misalnya GPS HP rusak'**
  String get apGuardAskReason;

  /// No description provided for @apGuardAskSend.
  ///
  /// In id, this message translates to:
  /// **'Kirim ke pengurus'**
  String get apGuardAskSend;

  /// No description provided for @apStartShift.
  ///
  /// In id, this message translates to:
  /// **'Mulai shift'**
  String get apStartShift;

  /// No description provided for @apStartingShift.
  ///
  /// In id, this message translates to:
  /// **'Memeriksa lokasi dan absen...'**
  String get apStartingShift;

  /// No description provided for @apGuardPermitAfterTry.
  ///
  /// In id, this message translates to:
  /// **'Kalau GPS tetap gagal di pos, tekan Mulai shift dulu. Setelah itu tombol Minta izin pengurus muncul di sini.'**
  String get apGuardPermitAfterTry;

  /// No description provided for @selfiePickNameFirst.
  ///
  /// In id, this message translates to:
  /// **'Pilih nama Anda dulu, baru ambil selfie.'**
  String get selfiePickNameFirst;

  /// No description provided for @selfieNoFace.
  ///
  /// In id, this message translates to:
  /// **'Wajah tidak terlihat di foto. Ambil lagi: hadap kamera, cari tempat terang, lepas masker.'**
  String get selfieNoFace;

  /// No description provided for @selfieUseAnyway.
  ///
  /// In id, this message translates to:
  /// **'Tetap pakai foto ini'**
  String get selfieUseAnyway;

  /// No description provided for @selfieUseAnywayHint.
  ///
  /// In id, this message translates to:
  /// **'Pengurus akan diminta memeriksa foto ini.'**
  String get selfieUseAnywayHint;

  /// No description provided for @selfieFlaggedNote.
  ///
  /// In id, this message translates to:
  /// **'Wajah tidak terbaca. Pengurus akan memeriksa foto ini.'**
  String get selfieFlaggedNote;

  /// No description provided for @clockWrongNote.
  ///
  /// In id, this message translates to:
  /// **'Jam HP ini tidak tepat. Absen tetap memakai jam server: {time}.'**
  String clockWrongNote(String time);

  /// No description provided for @selfieRecentTitle.
  ///
  /// In id, this message translates to:
  /// **'Selfie absen terakhir'**
  String get selfieRecentTitle;

  /// No description provided for @selfieRecentHint.
  ///
  /// In id, this message translates to:
  /// **'Ketuk foto untuk memperbesar. Jam di bawahnya adalah jam server saat absen diterima.'**
  String get selfieRecentHint;

  /// No description provided for @apRulesTitle.
  ///
  /// In id, this message translates to:
  /// **'Aturan absen satpam'**
  String get apRulesTitle;

  /// No description provided for @apRulesHint.
  ///
  /// In id, this message translates to:
  /// **'Kalau ada masalah, matikan salah satu supaya satpam tetap bisa absen. Titik dan riwayat tidak terhapus.'**
  String get apRulesHint;

  /// No description provided for @apRulePoint.
  ///
  /// In id, this message translates to:
  /// **'Wajib di titik absen'**
  String get apRulePoint;

  /// No description provided for @apRulePointHint.
  ///
  /// In id, this message translates to:
  /// **'Mati: lokasi tidak diperiksa sama sekali.'**
  String get apRulePointHint;

  /// No description provided for @apRuleSelfie.
  ///
  /// In id, this message translates to:
  /// **'Periksa keaslian selfie'**
  String get apRuleSelfie;

  /// No description provided for @apRuleSelfieHint.
  ///
  /// In id, this message translates to:
  /// **'Mati: selfie tetap wajib, tetapi tanpa cek wajah dan foto lama.'**
  String get apRuleSelfieHint;

  /// No description provided for @apRuleOffTitle.
  ///
  /// In id, this message translates to:
  /// **'Matikan \"{rule}\"?'**
  String apRuleOffTitle(String rule);

  /// No description provided for @apRuleOffBody.
  ///
  /// In id, this message translates to:
  /// **'Berlaku langsung untuk absen berikutnya. Pengurus lain diberi tahu. Nyalakan lagi setelah masalahnya selesai.'**
  String get apRuleOffBody;

  /// No description provided for @apRuleTurnedOn.
  ///
  /// In id, this message translates to:
  /// **'\"{rule}\" menyala.'**
  String apRuleTurnedOn(String rule);

  /// No description provided for @apRuleTurnedOff.
  ///
  /// In id, this message translates to:
  /// **'\"{rule}\" mati.'**
  String apRuleTurnedOff(String rule);

  /// No description provided for @apStatePaused.
  ///
  /// In id, this message translates to:
  /// **'Dimatikan'**
  String get apStatePaused;

  /// No description provided for @apStatePausedHint.
  ///
  /// In id, this message translates to:
  /// **'Titik tersimpan, tetapi satpam bisa masuk shift tanpa cek lokasi.'**
  String get apStatePausedHint;

  /// No description provided for @termsTitle.
  ///
  /// In id, this message translates to:
  /// **'Syarat penggunaan'**
  String get termsTitle;

  /// No description provided for @termsIntro.
  ///
  /// In id, this message translates to:
  /// **'Sebelum mengirim, setujui aturan ini dulu. Kiriman Anda bisa dilihat warga lain di komplek.'**
  String get termsIntro;

  /// No description provided for @termsRulePornography.
  ///
  /// In id, this message translates to:
  /// **'Dilarang mengirim pornografi, ketelanjangan, atau kekerasan, termasuk dalam foto.'**
  String get termsRulePornography;

  /// No description provided for @termsRuleHate.
  ///
  /// In id, this message translates to:
  /// **'Dilarang menghina, mengancam, menipu, atau menyebar kebencian.'**
  String get termsRuleHate;

  /// No description provided for @termsRulePrivacy.
  ///
  /// In id, this message translates to:
  /// **'Dilarang menyebar data pribadi orang lain tanpa izin.'**
  String get termsRulePrivacy;

  /// No description provided for @termsConsequence.
  ///
  /// In id, this message translates to:
  /// **'Pengurus bisa menolak foto, menyembunyikan kiriman, dan membatasi pengirim yang melanggar.'**
  String get termsConsequence;

  /// No description provided for @termsReadFull.
  ///
  /// In id, this message translates to:
  /// **'Baca syarat lengkap'**
  String get termsReadFull;

  /// No description provided for @termsAccept.
  ///
  /// In id, this message translates to:
  /// **'Saya setuju'**
  String get termsAccept;

  /// No description provided for @termsLinkCopied.
  ///
  /// In id, this message translates to:
  /// **'Browser tidak terbuka. Alamat syarat penggunaan sudah disalin.'**
  String get termsLinkCopied;

  /// No description provided for @photoAwaitingReview.
  ///
  /// In id, this message translates to:
  /// **'Foto menunggu moderasi pengurus'**
  String get photoAwaitingReview;

  /// No description provided for @photoOwnPending.
  ///
  /// In id, this message translates to:
  /// **'Foto Anda menunggu moderasi pengurus. Warga lain belum bisa melihatnya.'**
  String get photoOwnPending;

  /// No description provided for @photoOwnRejected.
  ///
  /// In id, this message translates to:
  /// **'Foto ditolak pengurus dan tidak ditampilkan. Keluhannya tetap diproses.'**
  String get photoOwnRejected;

  /// No description provided for @complaintHiddenNote.
  ///
  /// In id, this message translates to:
  /// **'Keluhan ini tidak ditampilkan ke warga lain. Pengurus tetap bisa melihatnya.'**
  String get complaintHiddenNote;

  /// No description provided for @complaintPhotoFormNote.
  ///
  /// In id, this message translates to:
  /// **'Warga lain baru bisa melihat foto setelah diperiksa pengurus. Foto pornografi atau kekerasan dilarang.'**
  String get complaintPhotoFormNote;

  /// No description provided for @photoReviewHint.
  ///
  /// In id, this message translates to:
  /// **'Foto ini belum terlihat warga lain. Periksa dulu isinya.'**
  String get photoReviewHint;

  /// No description provided for @photoReviewFilter.
  ///
  /// In id, this message translates to:
  /// **'Foto perlu dicek ({count})'**
  String photoReviewFilter(int count);

  /// No description provided for @photoApproveBtn.
  ///
  /// In id, this message translates to:
  /// **'Tampilkan foto'**
  String get photoApproveBtn;

  /// No description provided for @photoRejectBtn.
  ///
  /// In id, this message translates to:
  /// **'Tolak foto'**
  String get photoRejectBtn;

  /// No description provided for @photoRejectBody.
  ///
  /// In id, this message translates to:
  /// **'Foto dilepas dari keluhan dan tidak bisa dikembalikan. Keluhannya tetap ada, dan pengirim diberi tahu.'**
  String get photoRejectBody;

  /// No description provided for @photoShown.
  ///
  /// In id, this message translates to:
  /// **'Foto sekarang terlihat warga.'**
  String get photoShown;

  /// No description provided for @photoRejected.
  ///
  /// In id, this message translates to:
  /// **'Foto ditolak. Keluhannya tetap ada.'**
  String get photoRejected;

  /// No description provided for @reportOrBlock.
  ///
  /// In id, this message translates to:
  /// **'Laporkan atau blokir'**
  String get reportOrBlock;

  /// No description provided for @reportComplaintContent.
  ///
  /// In id, this message translates to:
  /// **'Laporkan keluhan ini'**
  String get reportComplaintContent;

  /// No description provided for @reportAuthor.
  ///
  /// In id, this message translates to:
  /// **'Laporkan pengirim'**
  String get reportAuthor;

  /// No description provided for @reportAnnouncement.
  ///
  /// In id, this message translates to:
  /// **'Laporkan pengumuman'**
  String get reportAnnouncement;

  /// No description provided for @reportDialogIntro.
  ///
  /// In id, this message translates to:
  /// **'Pilih alasannya. Pengurus akan memeriksa, dan nama Anda tidak ditampilkan ke mereka.'**
  String get reportDialogIntro;

  /// No description provided for @reportReasonPornography.
  ///
  /// In id, this message translates to:
  /// **'Pornografi'**
  String get reportReasonPornography;

  /// No description provided for @reportReasonViolence.
  ///
  /// In id, this message translates to:
  /// **'Kekerasan'**
  String get reportReasonViolence;

  /// No description provided for @reportReasonHate.
  ///
  /// In id, this message translates to:
  /// **'Hinaan atau kebencian'**
  String get reportReasonHate;

  /// No description provided for @reportReasonScam.
  ///
  /// In id, this message translates to:
  /// **'Penipuan'**
  String get reportReasonScam;

  /// No description provided for @reportReasonPersonalData.
  ///
  /// In id, this message translates to:
  /// **'Data pribadi'**
  String get reportReasonPersonalData;

  /// No description provided for @reportReasonOther.
  ///
  /// In id, this message translates to:
  /// **'Lainnya'**
  String get reportReasonOther;

  /// No description provided for @reportNoteLabel.
  ///
  /// In id, this message translates to:
  /// **'Keterangan (opsional)'**
  String get reportNoteLabel;

  /// No description provided for @reportSend.
  ///
  /// In id, this message translates to:
  /// **'Kirim laporan'**
  String get reportSend;

  /// No description provided for @reportSent.
  ///
  /// In id, this message translates to:
  /// **'Laporan terkirim ke pengurus. Terima kasih.'**
  String get reportSent;

  /// No description provided for @blockAuthor.
  ///
  /// In id, this message translates to:
  /// **'Blokir pengirim'**
  String get blockAuthor;

  /// No description provided for @blockAuthorBody.
  ///
  /// In id, this message translates to:
  /// **'Keluhan dari {house} tidak akan tampil lagi untuk Anda. Pengirim tidak diberi tahu, dan blokir bisa dibuka lagi di Profil.'**
  String blockAuthorBody(String house);

  /// No description provided for @blockConfirm.
  ///
  /// In id, this message translates to:
  /// **'Blokir'**
  String get blockConfirm;

  /// No description provided for @blockDone.
  ///
  /// In id, this message translates to:
  /// **'Pengirim diblokir.'**
  String get blockDone;

  /// No description provided for @blockedUsersTitle.
  ///
  /// In id, this message translates to:
  /// **'Warga yang diblokir'**
  String get blockedUsersTitle;

  /// No description provided for @blockedUsersEmpty.
  ///
  /// In id, this message translates to:
  /// **'Belum ada yang Anda blokir.'**
  String get blockedUsersEmpty;

  /// No description provided for @unblock.
  ///
  /// In id, this message translates to:
  /// **'Buka blokir'**
  String get unblock;

  /// No description provided for @reportsPanelTitle.
  ///
  /// In id, this message translates to:
  /// **'Kiriman yang dilaporkan ({count})'**
  String reportsPanelTitle(int count);

  /// No description provided for @reportsLoadFailed.
  ///
  /// In id, this message translates to:
  /// **'Daftar laporan belum bisa dimuat.'**
  String get reportsLoadFailed;

  /// No description provided for @reportedComplaint.
  ///
  /// In id, this message translates to:
  /// **'Keluhan'**
  String get reportedComplaint;

  /// No description provided for @reportedAuthor.
  ///
  /// In id, this message translates to:
  /// **'Pengirim keluhan'**
  String get reportedAuthor;

  /// No description provided for @reportedAnnouncement.
  ///
  /// In id, this message translates to:
  /// **'Pengumuman'**
  String get reportedAnnouncement;

  /// No description provided for @reportNoteFromResident.
  ///
  /// In id, this message translates to:
  /// **'Keterangan pelapor: {note}'**
  String reportNoteFromResident(String note);

  /// No description provided for @reportHideComplaint.
  ///
  /// In id, this message translates to:
  /// **'Sembunyikan keluhan'**
  String get reportHideComplaint;

  /// No description provided for @reportHideComplaintBody.
  ///
  /// In id, this message translates to:
  /// **'Keluhan tidak tampil lagi ke warga lain. Pengurus, satpam, dan pengirim tetap bisa melihatnya, dan pengirim diberi tahu.'**
  String get reportHideComplaintBody;

  /// No description provided for @reportRestrictAuthor.
  ///
  /// In id, this message translates to:
  /// **'Batasi pengirim'**
  String get reportRestrictAuthor;

  /// No description provided for @reportRestrictAuthorBody.
  ///
  /// In id, this message translates to:
  /// **'Semua keluhan bernama dari pengirim ini disembunyikan dari warga lain, termasuk yang baru selama 30 hari. Pengurus tetap menerima keluhannya, dan pengirim diberi tahu.'**
  String get reportRestrictAuthorBody;

  /// No description provided for @reportDeleteAnnouncement.
  ///
  /// In id, this message translates to:
  /// **'Hapus pengumuman'**
  String get reportDeleteAnnouncement;

  /// No description provided for @reportDeleteAnnouncementBody.
  ///
  /// In id, this message translates to:
  /// **'Pengumuman dihapus untuk semua warga dan tidak bisa dikembalikan. Pembuatnya diberi tahu.'**
  String get reportDeleteAnnouncementBody;

  /// No description provided for @reportDismiss.
  ///
  /// In id, this message translates to:
  /// **'Abaikan laporan'**
  String get reportDismiss;

  /// No description provided for @reportDecided.
  ///
  /// In id, this message translates to:
  /// **'Laporan selesai diproses.'**
  String get reportDecided;

  /// No description provided for @complaintRestoreBtn.
  ///
  /// In id, this message translates to:
  /// **'Tampilkan lagi ke warga'**
  String get complaintRestoreBtn;

  /// No description provided for @complaintRestored.
  ///
  /// In id, this message translates to:
  /// **'Keluhan tampil lagi ke warga. Batasan pengirimnya dicabut.'**
  String get complaintRestored;

  /// No description provided for @announcementHomeTitle.
  ///
  /// In id, this message translates to:
  /// **'Pengumuman'**
  String get announcementHomeTitle;

  /// No description provided for @announcementSeeAll.
  ///
  /// In id, this message translates to:
  /// **'Lihat semua'**
  String get announcementSeeAll;

  /// No description provided for @announcementMoreUnread.
  ///
  /// In id, this message translates to:
  /// **'{count} lainnya belum dibaca'**
  String announcementMoreUnread(int count);

  /// No description provided for @announcementImportant.
  ///
  /// In id, this message translates to:
  /// **'Penting'**
  String get announcementImportant;

  /// No description provided for @announcementAudienceAll.
  ///
  /// In id, this message translates to:
  /// **'Seluruh warga'**
  String get announcementAudienceAll;

  /// No description provided for @announcementAudienceBlocks.
  ///
  /// In id, this message translates to:
  /// **'Blok {blocks}'**
  String announcementAudienceBlocks(String blocks);

  /// No description provided for @announcementRecipients.
  ///
  /// In id, this message translates to:
  /// **'Penerima'**
  String get announcementRecipients;

  /// No description provided for @announcementAddTime.
  ///
  /// In id, this message translates to:
  /// **'Tambah waktu acara'**
  String get announcementAddTime;

  /// No description provided for @announcementRemoveTime.
  ///
  /// In id, this message translates to:
  /// **'Hapus waktu acara'**
  String get announcementRemoveTime;

  /// No description provided for @announcementTimeHint.
  ///
  /// In id, this message translates to:
  /// **'Isi hanya kalau ada acaranya. Setelah waktunya lewat, pengumuman tidak tampil lagi di beranda warga.'**
  String get announcementTimeHint;

  /// No description provided for @announcementEventPassed.
  ///
  /// In id, this message translates to:
  /// **'Sudah lewat'**
  String get announcementEventPassed;

  /// No description provided for @announcementPublishedTo.
  ///
  /// In id, this message translates to:
  /// **'Pengumuman diterbitkan. Penerima: {audience}.'**
  String announcementPublishedTo(String audience);

  /// No description provided for @announcementEditTitle.
  ///
  /// In id, this message translates to:
  /// **'Ubah pengumuman'**
  String get announcementEditTitle;

  /// No description provided for @announcementNotifyAgain.
  ///
  /// In id, this message translates to:
  /// **'Beri tahu warga lagi'**
  String get announcementNotifyAgain;

  /// No description provided for @announcementNotifyAgainHint.
  ///
  /// In id, this message translates to:
  /// **'Pengumuman kembali bertanda Baru dan notifikasi dikirim lagi ke HP warga. Biarkan mati untuk perbaikan kecil.'**
  String get announcementNotifyAgainHint;

  /// No description provided for @announcementEdited.
  ///
  /// In id, this message translates to:
  /// **'Perubahan disimpan.'**
  String get announcementEdited;

  /// No description provided for @announcementEditedNotified.
  ///
  /// In id, this message translates to:
  /// **'Perubahan disimpan dan notifikasi dikirim lagi ke warga.'**
  String get announcementEditedNotified;

  /// No description provided for @announcementEditedNoPush.
  ///
  /// In id, this message translates to:
  /// **'Perubahan disimpan, tetapi notifikasi tidak dikirim karena sudah 5 pengumuman hari ini atau acaranya sudah lewat.'**
  String get announcementEditedNoPush;

  /// No description provided for @announcementEditNeedsApproval.
  ///
  /// In id, this message translates to:
  /// **'Isinya berisi link atau nomor. Perubahan ini tampil ke warga setelah pengurus lain menyetujuinya.'**
  String get announcementEditNeedsApproval;

  /// No description provided for @announcementDeleteBody.
  ///
  /// In id, this message translates to:
  /// **'\"{title}\" hilang dari beranda semua warga dan tidak bisa dikembalikan.'**
  String announcementDeleteBody(String title);

  /// No description provided for @announcementDeleted.
  ///
  /// In id, this message translates to:
  /// **'Pengumuman dihapus.'**
  String get announcementDeleted;

  /// No description provided for @valFillHouseNumber.
  ///
  /// In id, this message translates to:
  /// **'Isi nomor rumah'**
  String get valFillHouseNumber;

  /// No description provided for @regMemberQuestion.
  ///
  /// In id, this message translates to:
  /// **'Anda di rumah ini sebagai'**
  String get regMemberQuestion;

  /// No description provided for @regOccupantQuestion.
  ///
  /// In id, this message translates to:
  /// **'Siapa yang menempati rumah ini?'**
  String get regOccupantQuestion;

  /// No description provided for @regOccupantOwner.
  ///
  /// In id, this message translates to:
  /// **'Pemilik/keluarga'**
  String get regOccupantOwner;

  /// No description provided for @regOccupantTenant.
  ///
  /// In id, this message translates to:
  /// **'Penyewa'**
  String get regOccupantTenant;

  /// No description provided for @regPushPrompt.
  ///
  /// In id, this message translates to:
  /// **'Aktifkan notifikasi supaya HP ini langsung mengabari begitu pengurus menerima atau menolak pendaftaran Anda.'**
  String get regPushPrompt;

  /// No description provided for @regPushActive.
  ///
  /// In id, this message translates to:
  /// **'Notifikasi aktif. HP ini dikabari begitu pengurus memutuskan.'**
  String get regPushActive;

  /// No description provided for @cjSection.
  ///
  /// In id, this message translates to:
  /// **'Perjalanan laporan'**
  String get cjSection;

  /// No description provided for @cjReported.
  ///
  /// In id, this message translates to:
  /// **'Dilaporkan'**
  String get cjReported;

  /// No description provided for @cjHandled.
  ///
  /// In id, this message translates to:
  /// **'Dikerjakan'**
  String get cjHandled;

  /// No description provided for @cjUpdate.
  ///
  /// In id, this message translates to:
  /// **'Kabar terbaru'**
  String get cjUpdate;

  /// No description provided for @cjDone.
  ///
  /// In id, this message translates to:
  /// **'Selesai'**
  String get cjDone;

  /// No description provided for @cjRejected.
  ///
  /// In id, this message translates to:
  /// **'Ditolak'**
  String get cjRejected;

  /// No description provided for @cjReopened.
  ///
  /// In id, this message translates to:
  /// **'Dibuka lagi'**
  String get cjReopened;

  /// No description provided for @cjNextHandled.
  ///
  /// In id, this message translates to:
  /// **'Menunggu pengurus menugaskan petugas.'**
  String get cjNextHandled;

  /// No description provided for @cjNextDone.
  ///
  /// In id, this message translates to:
  /// **'Foto hasilnya akan tampil di sini.'**
  String get cjNextDone;

  /// No description provided for @cjUnderMinute.
  ///
  /// In id, this message translates to:
  /// **'kurang dari semenit'**
  String get cjUnderMinute;

  /// No description provided for @cjBy.
  ///
  /// In id, this message translates to:
  /// **'oleh {name}'**
  String cjBy(String name);

  /// No description provided for @cjGuard.
  ///
  /// In id, this message translates to:
  /// **'Petugas: {name}'**
  String cjGuard(String name);

  /// No description provided for @cjDoneIn.
  ///
  /// In id, this message translates to:
  /// **'Tuntas dalam {duration}'**
  String cjDoneIn(String duration);

  /// No description provided for @cjClosedAfter.
  ///
  /// In id, this message translates to:
  /// **'Ditutup setelah {duration}'**
  String cjClosedAfter(String duration);

  /// No description provided for @cjRunningFor.
  ///
  /// In id, this message translates to:
  /// **'Sudah berjalan {duration}'**
  String cjRunningFor(String duration);

  /// No description provided for @cjLater.
  ///
  /// In id, this message translates to:
  /// **'{duration} kemudian'**
  String cjLater(String duration);

  /// No description provided for @cjMinutes.
  ///
  /// In id, this message translates to:
  /// **'{count} menit'**
  String cjMinutes(int count);

  /// No description provided for @cjHours.
  ///
  /// In id, this message translates to:
  /// **'{count} jam'**
  String cjHours(int count);

  /// No description provided for @cjDays.
  ///
  /// In id, this message translates to:
  /// **'{count} hari'**
  String cjDays(int count);

  /// No description provided for @gdExpected.
  ///
  /// In id, this message translates to:
  /// **'Seharusnya {name}'**
  String gdExpected(String name);

  /// No description provided for @gdCallCoordinator.
  ///
  /// In id, this message translates to:
  /// **'Telepon koordinator'**
  String get gdCallCoordinator;

  /// No description provided for @gdPrevious.
  ///
  /// In id, this message translates to:
  /// **'Sebelumnya'**
  String get gdPrevious;

  /// No description provided for @gdNext.
  ///
  /// In id, this message translates to:
  /// **'Berikutnya'**
  String get gdNext;

  /// No description provided for @hoursInZone.
  ///
  /// In id, this message translates to:
  /// **'Jam dalam {zone}'**
  String hoursInZone(String zone);

  /// No description provided for @sosHomeActiveTitle.
  ///
  /// In id, this message translates to:
  /// **'Panggilan darurat masih aktif'**
  String get sosHomeActiveTitle;

  /// No description provided for @sosHomeActiveHint.
  ///
  /// In id, this message translates to:
  /// **'Lihat status atau batalkan'**
  String get sosHomeActiveHint;

  /// No description provided for @sosHomeFailedTitle.
  ///
  /// In id, this message translates to:
  /// **'Panggilan darurat belum terkirim'**
  String get sosHomeFailedTitle;

  /// No description provided for @sosHomeFailedHint.
  ///
  /// In id, this message translates to:
  /// **'Buka untuk menelepon petugas'**
  String get sosHomeFailedHint;

  /// No description provided for @sosClosedBadge.
  ///
  /// In id, this message translates to:
  /// **'Sudah ditutup'**
  String get sosClosedBadge;

  /// No description provided for @sosClosedHint.
  ///
  /// In id, this message translates to:
  /// **'Masih butuh bantuan? Telepon di bawah, atau tahan tombol SOS di Beranda lagi.'**
  String get sosClosedHint;

  /// No description provided for @duesNotIssuedShort.
  ///
  /// In id, this message translates to:
  /// **'Belum terbit'**
  String get duesNotIssuedShort;

  /// No description provided for @duesNotIssuedNote.
  ///
  /// In id, this message translates to:
  /// **'Tagihan bulan ini belum diterbitkan pengurus.'**
  String get duesNotIssuedNote;

  /// No description provided for @duesExemptShort.
  ///
  /// In id, this message translates to:
  /// **'Bebas iuran'**
  String get duesExemptShort;

  /// No description provided for @duesExemptNote.
  ///
  /// In id, this message translates to:
  /// **'Rumah Anda tidak perlu bayar iuran bulan ini.'**
  String get duesExemptNote;

  /// No description provided for @clWaiting.
  ///
  /// In id, this message translates to:
  /// **'Menunggu'**
  String get clWaiting;

  /// No description provided for @clWaitingFor.
  ///
  /// In id, this message translates to:
  /// **'Menunggu ditangani, sudah {duration}'**
  String clWaitingFor(String duration);

  /// No description provided for @clWorkingFor.
  ///
  /// In id, this message translates to:
  /// **'Sedang dikerjakan, sudah {duration}'**
  String clWorkingFor(String duration);

  /// No description provided for @clBefore.
  ///
  /// In id, this message translates to:
  /// **'Sebelum'**
  String get clBefore;

  /// No description provided for @clAfter.
  ///
  /// In id, this message translates to:
  /// **'Sesudah'**
  String get clAfter;

  /// No description provided for @billsYearProgress.
  ///
  /// In id, this message translates to:
  /// **'{paid} dari {total} bulan lunas'**
  String billsYearProgress(int paid, int total);

  /// No description provided for @billsYearNone.
  ///
  /// In id, this message translates to:
  /// **'Belum ada tagihan terbit'**
  String get billsYearNone;

  /// No description provided for @billsNoArrears.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada tunggakan. {count} bulan ke depan bisa dibayar di muka.'**
  String billsNoArrears(int count);

  /// No description provided for @billsOpenOne.
  ///
  /// In id, this message translates to:
  /// **'Sisa tagihan {month}: {amount}'**
  String billsOpenOne(String month, String amount);

  /// No description provided for @billsOpenMany.
  ///
  /// In id, this message translates to:
  /// **'Sisa tagihan {count} bulan: {amount}'**
  String billsOpenMany(int count, String amount);

  /// No description provided for @billsAdvance.
  ///
  /// In id, this message translates to:
  /// **'Bisa bayar di muka'**
  String get billsAdvance;

  /// No description provided for @billsNoBill.
  ///
  /// In id, this message translates to:
  /// **'Tidak ada tagihan'**
  String get billsNoBill;

  /// No description provided for @billsNoBillNote.
  ///
  /// In id, this message translates to:
  /// **'Rumah Anda tidak punya tagihan di bulan ini.'**
  String get billsNoBillNote;

  /// No description provided for @billsTotal.
  ///
  /// In id, this message translates to:
  /// **'Total tagihan'**
  String get billsTotal;

  /// No description provided for @billsTotalPaid.
  ///
  /// In id, this message translates to:
  /// **'Total dibayar'**
  String get billsTotalPaid;

  /// No description provided for @billsCredit.
  ///
  /// In id, this message translates to:
  /// **'Titipan {amount}'**
  String billsCredit(String amount);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['bew', 'en', 'id', 'jv', 'su'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'bew':
      return AppLocalizationsBew();
    case 'en':
      return AppLocalizationsEn();
    case 'id':
      return AppLocalizationsId();
    case 'jv':
      return AppLocalizationsJv();
    case 'su':
      return AppLocalizationsSu();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}

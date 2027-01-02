// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Jaga Komplek';

  @override
  String get greetingMorning => 'Good morning,';

  @override
  String get greetingAfternoon => 'Good afternoon,';

  @override
  String get greetingEvening => 'Good evening,';

  @override
  String get greetingNight => 'Good night,';

  @override
  String get back => 'Back';

  @override
  String get cancel => 'Cancel';

  @override
  String get close => 'Close';

  @override
  String get retry => 'Retry';

  @override
  String get skip => 'Skip';

  @override
  String get next => 'Next';

  @override
  String get startNow => 'Get Started';

  @override
  String get seeAll => 'See all';

  @override
  String get exitAppTitle => 'Exit the app?';

  @override
  String get exitAppMessage => 'Are you sure you want to close Jaga Komplek?';

  @override
  String get exitAppConfirm => 'Yes, exit';

  @override
  String get offlineModeBanner => 'Offline mode · Showing last saved snapshot';

  @override
  String failedQueueBanner(int count) {
    return '$count offline uploads failed permanently.';
  }

  @override
  String get updateRequiredTitle => 'Please update the app';

  @override
  String get updateRequiredMessage =>
      'The version on this phone is too old. Update now so dues, patrols, and SOS keep working correctly. Your data is safe.';

  @override
  String get updateRequiredAction => 'Update on Play Store';

  @override
  String get updateRequiredEmergency => 'Emergency? Open the app first';

  @override
  String get updateRequiredStoreFailed =>
      'Play Store could not be opened. The address has been copied.';

  @override
  String get languageSectionTitle => 'App language';

  @override
  String get languageSectionSubtitle =>
      'Choose your favorite display language (ID, EN, Javanese, Sundanese, Betawi).';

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
  String get themeSectionTitle => 'App appearance';

  @override
  String get themeSectionSubtitle =>
      'Pick the visual theme easiest on your eyes. Stored on this phone only.';

  @override
  String get introSlide1Badge => '1 · GATE SECURITY';

  @override
  String get introSlide1Title => 'Real-Time Security Patrol Tracking';

  @override
  String get introSlide1Subtitle =>
      'GPS-tagged patrol photos with live timestamps to prevent proxy check-ins, plus visitor and gate logs.';

  @override
  String get introSlide1Highlight1 =>
      'Shift check-in selfie & \"Not me\" PIN hijack lock';

  @override
  String get introSlide1Highlight2 =>
      'Keeps working even when the guardhouse loses signal';

  @override
  String get introSlide2Badge => '2 · DUES & TREASURY';

  @override
  String get introSlide2Title => 'Clear Dues & Transparent Cash Flow';

  @override
  String get introSlide2Subtitle =>
      'Upload multiple payment receipts at once with auto OCR scanning and anomaly-detecting cash flow charts.';

  @override
  String get introSlide2Highlight1 =>
      'Digital payment proofs & receipts right on residents’ phones';

  @override
  String get introSlide2Highlight2 =>
      'Automatic daily 12:30 WIB dues reminder until paid';

  @override
  String get introSlide3Badge => '3 · PEACE OF MIND';

  @override
  String get introSlide3Title => 'One-Tap Emergency Alert & Complex Info';

  @override
  String get introSlide3Subtitle =>
      'Summon on-duty guards instantly in emergencies, read announcements, and report neighborhood issues easily.';

  @override
  String get introSlide3Highlight1 =>
      'Emergency alarm rings immediately on Guard & Admin phones';

  @override
  String get introSlide3Highlight2 =>
      'Designed to be effortless and legible for every age';

  @override
  String get loginTagline =>
      'Monitored patrols, clear dues, and peaceful neighborhoods.';

  @override
  String get signInCardTitle => 'Sign in as Resident / Admin';

  @override
  String get signInCardSubtitle =>
      'Use your Google account for fast sign-in with no extra password.';

  @override
  String get signInGoogle => 'Continue with Google';

  @override
  String get signingInGoogle => 'Connecting Google account...';

  @override
  String get emailSignInLink => 'Sign in with email';

  @override
  String get emailSignInTitle => 'Sign in with email';

  @override
  String get emailSignInBody =>
      'Only for accounts created by the app team. Residents and admins sign in with Google.';

  @override
  String get emailSignInEmailLabel => 'Email';

  @override
  String get emailSignInPasswordLabel => 'Password';

  @override
  String get emailSignInSubmit => 'Sign in';

  @override
  String get emailSignInBusy => 'Connecting account...';

  @override
  String get emailSignInWrong => 'Wrong email or password.';

  @override
  String get emailSignInTooMany =>
      'Too many attempts. Wait a few minutes, then try again.';

  @override
  String get emailSignInDisabled =>
      'Email sign-in is not enabled on the server yet. Use a Google account.';

  @override
  String get orGuardDivider => 'or guard sign-in';

  @override
  String get guardShiftMode => 'Sign in as Guard (6-digit PIN)';

  @override
  String get registerHousePill => 'Register house';

  @override
  String get installAppPill => 'Install app';

  @override
  String get firstTimeTitle => 'First time here?';

  @override
  String get firstTimeSubtitle =>
      'Admins create a complex in 2 minutes. Other admins, guards, and residents simply open the invite link.';

  @override
  String get createComplex => 'Create new complex';

  @override
  String get joinComplex => 'Have an invite link? Join';

  @override
  String get demoRoleWarga => 'Resident';

  @override
  String get demoRoleSatpam => 'Guard';

  @override
  String get demoRolePengurus => 'Admin';

  @override
  String get navHome => 'Home';

  @override
  String get navBills => 'Bills';

  @override
  String get navReport => 'Report';

  @override
  String get navMore => 'More';

  @override
  String get switchToAdmin => 'Admin Panel';

  @override
  String get switchToResident => 'Resident Mode';

  @override
  String duesForMonth(String monthLabel) {
    return '$monthLabel Dues';
  }

  @override
  String get statusPaid => 'Paid';

  @override
  String get statusPendingShort => 'Pending';

  @override
  String get statusUnpaidShort => 'Unpaid';

  @override
  String get statusUnpaidTiny => 'Unpaid';

  @override
  String get heroPaidSubtitle =>
      'Thank you for helping keep our neighborhood safe & clean.';

  @override
  String get heroPendingSubtitle =>
      'Your transfer receipt is being matched with the bank statement.';

  @override
  String heroUnpaidSubtitle(int unpaidCount) {
    return 'Your house is among $unpaidCount houses with unpaid dues this month.';
  }

  @override
  String housesPaidProgress(int paidCount, int activeHouseCount) {
    return '$paidCount of $activeHouseCount houses paid';
  }

  @override
  String get payNow => 'Pay now';

  @override
  String get payShort => 'Pay';

  @override
  String get viewBillDetails => 'View bill details';

  @override
  String get quickTileBills => 'Bills';

  @override
  String get quickTileReport => 'Report';

  @override
  String get quickTileCash => 'Cash';

  @override
  String get quickTileRating => 'Rating';

  @override
  String get quickTileInfo => 'Info';

  @override
  String get scheduleToday => 'Today';

  @override
  String get scheduleTomorrow => 'Tomorrow';

  @override
  String get menuGroupHome => 'My house';

  @override
  String get menuGroupDues => 'Dues & cash';

  @override
  String get menuGroupComplex => 'Complex & guards';

  @override
  String get guardPointsThisMonth => 'Points this month';

  @override
  String get guardResidentRating => 'Resident rating';

  @override
  String get guardGroupDuty => 'Guard duties';

  @override
  String get guardGroupSchedule => 'Schedule & leave';

  @override
  String get guardGroupPay => 'Pay & points';

  @override
  String get securityCoordinator => 'Security coordinator';

  @override
  String get menuGroupApp => 'Settings & more';

  @override
  String get announcementRead => 'Read';

  @override
  String get announcementNew => 'New';

  @override
  String get announcementSensitiveWarning =>
      'Careful: this notice contains a link or a number. Only pay dues to the account shown on the app\'s payment page.';

  @override
  String get announcementHeldLabel =>
      'Waiting for another committee member\'s approval';

  @override
  String emergencyIdleLabel(int totalSeconds) {
    return 'EMERGENCY · hold $totalSeconds sec';
  }

  @override
  String emergencyTapHint(int totalSeconds) {
    return 'Hold for $totalSeconds seconds without releasing';
  }

  @override
  String emergencyHoldingLabel(int remainingSeconds) {
    return 'Holding emergency... (${remainingSeconds}s)';
  }

  @override
  String get kasTitle => 'Complex cash';

  @override
  String get totalCashNow => 'Current complex cash balance';

  @override
  String get cashInLabel => 'Income';

  @override
  String get cashOutLabel => 'Expenses';

  @override
  String get cashInShort => 'In';

  @override
  String get cashOutShort => 'Out';

  @override
  String get cashBalanceLabel => 'Cash Balance';

  @override
  String get cashflowChartTitle => 'Cash Flow Chart & Anomaly Detection';

  @override
  String get cashflowHealthyBadge => 'Healthy Cash Flow';

  @override
  String cashflowAlertBadge(int count) {
    return '$count To Review';
  }

  @override
  String get cashflowTapMonthHint =>
      'Tap a month below to inspect income, expenses, and ending cash balance.';

  @override
  String cashflowSummaryMonth(String fullMonthName) {
    return '$fullMonthName Summary';
  }

  @override
  String get adminPanelTitle => 'Admin Panel';

  @override
  String get adminVerifyTitle => 'Verify transfer proofs';

  @override
  String get adminVerifySubtitle =>
      'Match resident transfers against bank statements';

  @override
  String get acceptMatchedBtn => 'Accept matched';

  @override
  String get adminSectionActionCenter => 'Action center';

  @override
  String get adminSectionHousesResidents => 'Houses & residents';

  @override
  String get adminSectionDuesMutations => 'Dues & statements';

  @override
  String get adminSectionSchedulePatrol => 'Schedule & patrols';

  @override
  String get adminSectionFinanceReports => 'Finance & reports';

  @override
  String get adminSectionComplaintsNotices => 'Complaints & notices';

  @override
  String get adminSectionCommitteeSettings => 'Committee & settings';

  @override
  String get adminSectionSystemSetup => 'System & setup';

  @override
  String get billsHouseTitle => 'House bills';

  @override
  String get historyBtn => 'History';

  @override
  String get payDuesTitle => 'Pay dues';

  @override
  String get uploadProofTitle => 'Upload transfer proof';

  @override
  String get alreadyTransferredBtn => 'I’ve transferred, send proof';

  @override
  String get viewDigitalReceiptBtn => 'View digital receipt';

  @override
  String get officialReceiptBadge => 'Official Receipt · Verified';

  @override
  String get sendProofBtn => 'Submit proof';

  @override
  String sendBatchReceiptsBtn(int count) {
    return 'Submit Bundle of $count Receipts';
  }

  @override
  String get reportComplaintTitle => 'Report issue';

  @override
  String get complaintsListTitle => 'Resident complaints';

  @override
  String get reportNewBtn => 'New report';

  @override
  String get noComplaintsTitle => 'No resident complaints yet';

  @override
  String get createFirstReportBtn => 'Create first report';

  @override
  String get submitReportBtn => 'Submit report';

  @override
  String get beforePhotoTitle => 'Before photo';

  @override
  String get beforePhotoSubtitle =>
      'Photos help guards & admins inspect the spot faster.';

  @override
  String get afterPhotoTitle => 'After photo';

  @override
  String get afterPhotoSubtitle =>
      'A completion photo is required after resolving the issue.';

  @override
  String get sirenActiveBadge => 'POST & COORDINATOR SIREN ACTIVE';

  @override
  String callGuardPost(String phoneSuffix) {
    return 'Call Guard Post$phoneSuffix';
  }

  @override
  String get callEmergency112 => 'Call 112 (Ambulance / Fire / Police)';

  @override
  String get cancelFalseAlarmBtn => 'Cancel (false alarm)';

  @override
  String get infoCctvTitle => 'Complex info & CCTV';

  @override
  String guardRatingTitle(String period) {
    return 'Guard rating · $period';
  }

  @override
  String noGuardsOnDutyTitle(String period) {
    return 'No guards on duty in $period';
  }

  @override
  String get alreadyRatedNotice =>
      'Your household already submitted ratings for this period';

  @override
  String guardRatingClosedNotice(String startDay, String endDay, String month) {
    return 'Rating opens $startDay–$endDay $month';
  }

  @override
  String guardRatingOpenUntil(String endDay, String month) {
    return 'Rating open until $endDay $month';
  }

  @override
  String guardRatingOpensButton(String startDay, String month) {
    return 'Opens on $startDay $month';
  }

  @override
  String get profileMoreTitle => 'Profile & more';

  @override
  String get switchToAdminMode => 'Switch to Admin Mode';

  @override
  String get menuCashAndReports => 'Complex cash & financial reports';

  @override
  String get menuPaymentHistory => 'Payment history & receipts';

  @override
  String get menuAllHousesStatus => 'All houses dues status';

  @override
  String menuAllHousesCount(int count) {
    return 'Dues status for $count houses';
  }

  @override
  String get menuAllAnnouncements => 'All complex announcements';

  @override
  String get menuCctvAndContacts => 'CCTV, WhatsApp group & hotlines';

  @override
  String get menuMonthlyGuardRating => 'Monthly guard ratings';

  @override
  String get menuRegisterTenant => 'Register house tenant';

  @override
  String get menuNotificationSettings => 'Notification settings';

  @override
  String get menuReportIssue => 'Report bug & feedback';

  @override
  String get menuInstallGuide => 'Install app to home screen';

  @override
  String get menuPrivacyPolicy => 'Privacy policy';

  @override
  String get privacyPolicyCopied =>
      'Privacy policy address copied. Paste it into a browser.';

  @override
  String get menuSwitchAccount => 'Switch account / sign out';

  @override
  String get allHousesStatusTitle => 'All houses dues status';

  @override
  String get myHouseTitle => 'Your house';

  @override
  String get aboutThisPageTitle => 'About this page';

  @override
  String allHousesPrivacyInfo(String house) {
    return 'Only house numbers and statuses are shown, to protect residents\' privacy. Your house ($house) has a thick outline.';
  }

  @override
  String get registerTenantTitle => 'Register tenant';

  @override
  String get notificationSettingsTitle => 'Notification settings';

  @override
  String get installGuideTitle => 'Install app to home screen';

  @override
  String get waitingAdminApprovalBadge => 'Waiting for admin approval';

  @override
  String get backToLoginDemoBtn => 'Back to Sign in / Try demo';

  @override
  String get paymentHistoryTitle => 'Payment history';

  @override
  String get financeAndSpecialDuesTitle => 'Financial reports & special dues';

  @override
  String get noMonthlyReportsTitle => 'No monthly reports yet';

  @override
  String get noSpecialDuesTitle => 'No special dues yet';

  @override
  String get complaintDetailTitle => 'Complaint details';

  @override
  String get reopenComplaintBtn => 'Issue not resolved? Reopen';

  @override
  String get announcementsTitle => 'Complex announcements';

  @override
  String get activeResidentScoreTitle => 'Active Resident Score';

  @override
  String get feedbackTitle => 'Report issue & feedback';

  @override
  String get sendToDevAndAdminBtn => 'Send to developer & admins';

  @override
  String get communityModulesTitle => 'Community modules';

  @override
  String get guardPostTitle => 'Guard Post';

  @override
  String get noRoundYet => 'No round yet';

  @override
  String patrolRoundLabel(int roundNumber) {
    return 'Patrol Round $roundNumber';
  }

  @override
  String get notCheckedInShift => 'Not checked in';

  @override
  String get notOnDuty => 'Off duty';

  @override
  String get noCheckpointsYet => 'No patrol checkpoints yet';

  @override
  String get askAdminAddCheckpoint =>
      'Ask an admin to add patrol checkpoints first';

  @override
  String photoCheckpointBtn(String checkpointName) {
    return 'Photo $checkpointName';
  }

  @override
  String roundCompleteLabel(String roundLabel) {
    return '$roundLabel complete';
  }

  @override
  String get guardMenuShiftSchedule => 'Shift schedule & cover offers';

  @override
  String get guardMenuPatrolHistory => 'Patrol history & appeals';

  @override
  String get guardMenuEntrustedHouses => 'Vacant watch houses (confidential)';

  @override
  String get guardMenuComplaints => 'Resident complaint tasks';

  @override
  String get guardMenuExtraActivity => 'Report extra activity (+5 pts)';

  @override
  String get guardMenuShiftSwap => 'Swap shift / Request leave';

  @override
  String get guardMenuPayslip => 'Monthly payslip';

  @override
  String get guardMenuCashAdvance => 'Request cash advance';

  @override
  String get guardMenuEmergency => 'Post emergency response';

  @override
  String get guardMenuRules => 'Guard duty & points rules';

  @override
  String get guardSwitchAccountBtn => 'Switch account / leave post';

  @override
  String get guardEndShiftConfirmTitle => 'End shift?';

  @override
  String get fieldGuardMonthlySalary => 'Monthly base salary';

  @override
  String patrolCameraTitle(String checkpointName) {
    return 'Patrol Camera · $checkpointName';
  }

  @override
  String get extraActivityTitle => 'Report extra activity';

  @override
  String get shiftSwapTitle => 'Swap shift / Request leave';

  @override
  String get payslipTitle => 'Monthly payslip';

  @override
  String get gateAndLogbookTitle => 'Gate post & logbook';

  @override
  String get pointsAndRatingTitle => 'Points & rating this month';

  @override
  String get cashAdvanceTitle => 'Request cash advance';

  @override
  String get guardRulesTitle => 'Guard duty & points rules';

  @override
  String get submitRequestBtn => 'Submit request';

  @override
  String get submitCashAdvanceBtn => 'Submit cash advance';

  @override
  String get saveToLogbookBtn => 'Save to logbook';

  @override
  String get notMeLockPinBtn => 'Not me (Lock PIN)';

  @override
  String get takeThisShiftBtn => 'Take this shift';

  @override
  String get markHandledAndLogBtn => 'Mark resolved & log to book';

  @override
  String get activeEmergencyAlarmBadge => 'EMERGENCY ALARM ACTIVE';

  @override
  String get noActiveEmergencyLabel => 'No active emergency alerts right now';

  @override
  String get noActiveComplaintsTask => 'No active complaint tasks';

  @override
  String get proportionalBaseSalary => 'Proportional base salary';

  @override
  String get patrolDeduction => 'Patrol deduction';

  @override
  String get netTakeHomePay => 'Net take-home pay';

  @override
  String get adminShiftPatrolApprovalTitle =>
      'Shift cover & flagged patrol approvals';

  @override
  String get adminDualApprovalExpenseTitle =>
      'Expenses needing 2nd admin approval (>Rp1M)';

  @override
  String get adminTotalCash => 'Total cash';

  @override
  String adminPendingTransfers(int count) {
    return '$count transfer proofs';
  }

  @override
  String adminUnpaidCount(int count) {
    return '$count unpaid';
  }

  @override
  String get createComplexTitle => 'Create new complex';

  @override
  String get joinByInviteTitle => 'Join via invite';

  @override
  String get securityCategory => 'Security';

  @override
  String get cleaningCategory => 'Cleaning';

  @override
  String get committeeInviteBadge => 'Admin invite';

  @override
  String get guardPersonalPhoneBadge => 'Guard personal phone';

  @override
  String get pinLabel => 'PIN';

  @override
  String get repeatPinLabel => 'Confirm PIN';

  @override
  String get savePinBtn => 'Save PIN';

  @override
  String onboardingStepProgress(int current, int total) {
    return 'Step $current of $total';
  }

  @override
  String valRequired(String fieldName) {
    return '$fieldName is required.';
  }

  @override
  String get valTextUnclear =>
      'We can\'t make sense of this report. Say what the problem is and where, e.g. Street light is out near Block B.';

  @override
  String valMinChars(String fieldName, int minLength) {
    return '$fieldName must be at least $minLength characters.';
  }

  @override
  String valMaxChars(String fieldName, int maxLength) {
    return '$fieldName must be at most $maxLength characters.';
  }

  @override
  String valPhoneChars(String fieldName) {
    return '$fieldName may only contain digits, spaces, +, or hyphens.';
  }

  @override
  String valPhoneInvalid(String fieldName) {
    return 'Invalid $fieldName format (use 08... or +628..., 10–14 digits).';
  }

  @override
  String valEmailInvalid(String fieldName) {
    return 'Invalid $fieldName format (e.g., name@email.com).';
  }

  @override
  String valNameNeedLetter(String fieldName) {
    return '$fieldName must contain letters.';
  }

  @override
  String valNameChars(String fieldName) {
    return '$fieldName may only contain letters, spaces, periods, commas, or apostrophes.';
  }

  @override
  String get valPlateRequired => 'License plate is required.';

  @override
  String get valPlateInvalid =>
      'Invalid license plate format (e.g., B 1234 ABC).';

  @override
  String get valPinRequired => '6-digit PIN is required.';

  @override
  String get valPinSixDigits => 'PIN must be 6 digits.';

  @override
  String valAmountTooBig(String fieldName, String maxFormatted) {
    return '$fieldName is too large (max $maxFormatted).';
  }

  @override
  String valAmountInvalid(String fieldName) {
    return '$fieldName must be a valid number.';
  }

  @override
  String valAmountPositive(String fieldName) {
    return '$fieldName must be greater than Rp0.';
  }

  @override
  String valAmountMin(String fieldName, String minFormatted) {
    return '$fieldName must be at least $minFormatted.';
  }

  @override
  String valAmountMax(String fieldName, String maxFormatted) {
    return '$fieldName must be at most $maxFormatted.';
  }

  @override
  String get valComplexNameMin => 'Complex name must be at least 3 letters.';

  @override
  String get valFillBlock => 'Enter block';

  @override
  String get valHouseNumberHint => 'e.g. 12 or 12A';

  @override
  String get valEnterDigits => 'Enter digits';

  @override
  String get valAtLeastOneFee => 'Enter at least one monthly due.';

  @override
  String get valPinMismatch => 'PIN and confirm PIN do not match.';

  @override
  String get pickFromContactsTooltip => 'Pick from Phone Contacts';

  @override
  String get photoZoomViewLabel => 'View';

  @override
  String get createComplexHeadline => 'Just fill this in, the rest can wait';

  @override
  String get createComplexSubtitle =>
      'You become the Chairperson. Fill in your house and the bank account for transfers. Patrol checkpoints, guard schedule, and other rules can be added later.';

  @override
  String get fieldComplexName => 'Complex name';

  @override
  String get hintComplexName => 'e.g., Griya Asri Residence';

  @override
  String get fieldYourName => 'Your name';

  @override
  String get hintGoogleAccountName => 'Matches Google account';

  @override
  String get helperFounderHouse =>
      'Your own house. Committee members are residents too and pay monthly dues.';

  @override
  String get sectionMonthlyDuesPerHouse => 'Monthly dues per house';

  @override
  String get helperFirstBillNextMonth =>
      'First bill is issued for the current month. Enter 0 if none.';

  @override
  String get btnCreatingComplex => 'Creating complex...';

  @override
  String get btnCreateComplex => 'Create complex';

  @override
  String get fieldBlock => 'Block';

  @override
  String get hintBlock => 'A';

  @override
  String get fieldHouseNumber => 'House number';

  @override
  String get hintHouseNumber => '12';

  @override
  String get joinCodeHeadline => 'Paste link or type code';

  @override
  String get joinCodeSubtitle =>
      'Admins send the link via WhatsApp. Residents can also scan the QR poster at the guard post.';

  @override
  String get fieldInviteLinkOrCode => 'Invite link or code';

  @override
  String get hintInviteCode => 'e.g., K7MP4QRA';

  @override
  String get fieldWhatsappOptional => 'WhatsApp number (optional)';

  @override
  String btnJoinAsPosition(String position) {
    return 'Join as $position';
  }

  @override
  String get fieldPosQrCode => 'Post phone QR code (8 characters)';

  @override
  String get hintEnterSixDigitPin => 'Enter 6-digit PIN';

  @override
  String get fieldComplexCode => 'Complex code';

  @override
  String get hintComplexCode => 'e.g., MELATI';

  @override
  String get fieldFullNameKtp => 'Full name per ID card';

  @override
  String get hintPersonNameExample => 'e.g., Hendro Kusuma';

  @override
  String get fieldActiveWhatsapp => 'Active WhatsApp number';

  @override
  String get hintPhoneExample => 'e.g., 0812-8899-8737';

  @override
  String get fieldActiveEmailOptional => 'Active email (optional)';

  @override
  String get hintEmailExample => 'name@email.com';

  @override
  String get fieldTenantName => 'Tenant name';

  @override
  String get hintTenantName => 'e.g., Mas Rizky';

  @override
  String get fieldTenantPhone => 'Tenant phone / WhatsApp number';

  @override
  String get fieldTenantEmailOptional => 'Tenant email (optional)';

  @override
  String get hintTenantEmail => 'tenant@email.com';

  @override
  String get fieldReceiptAmount => 'This receipt amount';

  @override
  String get fieldNoteOptional => 'Note (optional)';

  @override
  String get hintPayNextMonth => 'e.g., paying next month too';

  @override
  String get fieldDescribeComplaint => 'Describe the issue';

  @override
  String get hintDescribeComplaint =>
      'e.g., Street light near Block B has been out since last night';

  @override
  String get fieldFeedbackOptional => 'Feedback or appreciation (optional)';

  @override
  String guardCommentLabel(String name) {
    return 'Comment for $name (optional)';
  }

  @override
  String get guardCommentHint => 'E.g. friendly, quick to open the gate';

  @override
  String get fieldLicensePlate => 'License plate';

  @override
  String get hintLicensePlate => 'e.g., B 1026 EZP';

  @override
  String get fieldVehicleTypeNote => 'Vehicle type / color (optional)';

  @override
  String hintSearchHouse(String exampleHouse) {
    return 'Search house number (e.g. $exampleHouse)…';
  }

  @override
  String get fieldExplainProof => 'Explain your proof';

  @override
  String get hintExplainProof =>
      'e.g., Transferred from BCA under Budi on the 5th';

  @override
  String get fieldDescribeIssueOrFeedback => 'Describe the issue or suggestion';

  @override
  String get hintAppFeedbackExample =>
      'e.g., The pay button is very easy to use';

  @override
  String get fieldShortNotes => 'Short notes';

  @override
  String get hintGateBulbExample => 'e.g., Replaced south gate light bulb';

  @override
  String get fieldRequestReason => 'Reason for request';

  @override
  String get hintFamilyEventExample => 'e.g., Family event out of town';

  @override
  String get fieldAddLogbookNote => 'Add duty log note';

  @override
  String get hintLogbookExample =>
      'e.g., Main gate clear, radios & flashlights complete';

  @override
  String get fieldCoordinatorExplanation => 'Short explanation for coordinator';

  @override
  String get hintRainHelpExample =>
      'e.g., Heavy rain and helped resident lock gate';

  @override
  String get fieldConditionNote => 'Condition notes';

  @override
  String get hintHouseConditionExample =>
      'e.g., Gate locked securely, porch light on';

  @override
  String get fieldResolutionNote => 'Resolution notes';

  @override
  String get hintLampFixedExample =>
      'e.g., Light replaced and working normally';

  @override
  String get fieldFieldHandlingNote => 'Field handling notes';

  @override
  String get hintAmbulanceCoordExample =>
      'e.g., Coordinated with ambulance & family';

  @override
  String get fieldCashAdvanceAmount => 'Cash advance amount';

  @override
  String get hintCashAdvanceAmount => 'e.g., 500.000';

  @override
  String get fieldCashAdvancePurpose => 'Purpose';

  @override
  String get hintCashAdvancePurpose => 'e.g., Child\'s school fee';

  @override
  String get fieldFromAccount => 'From account';

  @override
  String get fieldToAccount => 'To account';

  @override
  String get fieldDestinationAccount => 'Destination account';

  @override
  String get fieldSelectAccount => 'Select account';

  @override
  String get fieldCategory => 'Category';

  @override
  String get fieldAmount => 'Amount';

  @override
  String get hintAmountLarge => 'e.g., 1.250.000';

  @override
  String get hintAmountMedium => 'e.g., 250.000';

  @override
  String get hintAmountMillion => 'e.g., 1.000.000';

  @override
  String get fieldDescription => 'Description';

  @override
  String get hintPortalRepair => 'e.g., Gate barrier repair';

  @override
  String get fieldNote => 'Note';

  @override
  String get fieldBankOrCashBalance => 'Bank statement / physical cash balance';

  @override
  String get fieldDiscrepancyNote => 'Discrepancy note (if any)';

  @override
  String get fieldSelectGuard => 'Select guard';

  @override
  String get fieldInstructionForGuard => 'Instructions for guard';

  @override
  String get hintFixedNormal => 'e.g., Repaired and functioning normally';

  @override
  String get fieldAnnouncementTitle => 'Announcement title';

  @override
  String get fieldAnnouncementBody => 'Announcement details';

  @override
  String get fieldPosition => 'Position';

  @override
  String get fieldSuccessorAdminName => 'Successor admin name';

  @override
  String get fieldBalanceVerificationNote =>
      'Balance / discrepancy verification note';

  @override
  String get hintCsvHouses => 'A,15,Gang Melati';

  @override
  String get fieldFullName => 'Full name';

  @override
  String get hintGuardName => 'e.g., Pak Agus';

  @override
  String get fieldPhoneNumber => 'Phone number';

  @override
  String get fieldGuardName => 'Guard name';

  @override
  String get fieldGuardWhatsappOptional => 'Guard WhatsApp (optional)';

  @override
  String get fieldCheckpointName => 'Checkpoint name';

  @override
  String get hintCheckpointName => 'e.g., Gang Mawar';

  @override
  String get fieldBankName => 'Bank name';

  @override
  String get hintBankName => 'e.g., BCA';

  @override
  String get fieldAccountNumber => 'Account number';

  @override
  String get fieldAccountHolder => 'Account holder';

  @override
  String get fieldMergePrimaryHouse => 'Merge to primary house (2 lots = 1)';

  @override
  String get fieldSearchHouseOrResident =>
      'Search house number or resident name';

  @override
  String get fieldNewMonthlyRate => 'New monthly rate';

  @override
  String get hintNewMonthlyRate => 'e.g., 120.000';

  @override
  String get fieldDuesName => 'Dues name';

  @override
  String get fieldMonthlyAmountPerHouse => 'Monthly amount per house';

  @override
  String get hintSpecialDuesAmount => 'e.g., 50.000';

  @override
  String get fieldPasteBankCsv => 'Paste BCA CSV / bank statement';

  @override
  String get fieldAdditionalNoteOptional => 'Additional note (optional)';

  @override
  String get hintUniqueCodeShortfall => 'e.g., Missing Rp12 unique code';

  @override
  String get takeFacePhotoTitle => 'Take face photo';

  @override
  String get takeFacePhotoSubtitle => 'Face the camera clearly, no hat or mask';

  @override
  String get pickFromGalleryTitle => 'Pick from gallery';

  @override
  String get guardCheckInTitle => 'Guard shift check-in';

  @override
  String get dialogRecordExpenseTitle => 'Record expense';

  @override
  String get dialogRecordOtherIncomeTitle => 'Record other income';

  @override
  String get dialogAccountTransferTitle => 'Account-to-account transfer';

  @override
  String get dialogReconcileBalanceTitle => 'Balance reconciliation';

  @override
  String get dialogAssignToGuardTitle => 'Assign to guard';

  @override
  String get markImportantAnnouncement => 'Mark as important announcement';

  @override
  String get flagCommunityVoting => 'Community events & voting';

  @override
  String get flagGateGuestbook => 'Gate post guestbook';

  @override
  String get flagEntrustedHouses => 'Vacant house watch';

  @override
  String get flagNeighborHelp => 'Neighbor help & item lending';

  @override
  String get flagResidentDirectory => 'Resident businesses (Directory)';

  @override
  String get flagGangCompetition => 'Alley contest & active resident reward';

  @override
  String get flagNightWatchNews => 'Resident watch & neighborhood news';

  @override
  String get flagCommitteeAppreciation =>
      'Committee appreciation (Residents to Admins)';

  @override
  String get dialogAddGuardTitle => 'Add guard';

  @override
  String get dialogCreateSpecialDuesTitle => 'Create special dues';

  @override
  String get dialogDuesPeriodTitle => 'Extend dues period';

  @override
  String get dialogRegistrationRejectedTitle => 'Registration rejected';

  @override
  String get adminAuditLogTitle => 'Committee Audit Log';

  @override
  String get dialogNotYouCheckInTitle => 'Wasn\'t you who checked in?';

  @override
  String get cashAdvanceShortTitle => 'Cash advance';

  @override
  String get dialogAddVehicleTitle => 'Add household vehicle';

  @override
  String get dialogDeleteAccountTitle => 'Delete account & personal data?';

  @override
  String get registerHouseTitle => 'Register your house';

  @override
  String get waitingApprovalTitle => 'Waiting for approval';

  @override
  String get fieldOpeningAccount => 'Account';

  @override
  String get fieldOpeningAmount => 'Balance (Rp)';

  @override
  String get hintOpeningAmount => 'Example: 2500000';

  @override
  String get openingEstimatedTitle => 'Still an estimate';

  @override
  String get fieldLinkTitle => 'Title';

  @override
  String get fieldEmergencyContactName => 'Emergency contact name';

  @override
  String get fieldEmergencyContactPhone => 'Emergency contact number';

  @override
  String get profileWaReminderTitle => 'Dues reminders on WhatsApp';

  @override
  String get profileWaReminderSubtitle => 'Sent before the due date.';

  @override
  String get profileCompletionTitle => 'Complete your profile';

  @override
  String get removeReasonLabel => 'Reason';

  @override
  String get rejectReasonLabel => 'Reason for rejection';

  @override
  String get rotateCodeDialogTitle => 'Change the complex code?';

  @override
  String get complexSetupTitle => 'Complex setup';

  @override
  String get payMonthsLabel => 'Choose number of months';

  @override
  String payMonthsChip(int count) {
    return '$count mo';
  }

  @override
  String payMonthsNotIssued(int count) {
    return 'Only $count monthly bills have been issued; later months cannot be prepaid yet.';
  }

  @override
  String payMonthsPending(String months) {
    return '$months is being verified by the treasurer.';
  }

  @override
  String get payBankLabel => 'Complex destination account';

  @override
  String get payExactNominalLabel => 'Transfer exactly this amount';

  @override
  String get payCopyBtn => 'Copy';

  @override
  String payAccountCopied(String bank) {
    return '$bank account number copied.';
  }

  @override
  String get payCopyAccountTooltip => 'Copy account number';

  @override
  String payCopied(String amount) {
    return 'Amount $amount copied.';
  }

  @override
  String payDestination(String bank, String holder) {
    return 'To: $bank, $holder';
  }

  @override
  String payUniqueCode(String code) {
    return 'Unique code +Rp$code';
  }

  @override
  String payCreditApplied(String amount) {
    return 'Credit balance $amount already deducted';
  }

  @override
  String get payProofTitle => 'Transfer proof & amount';

  @override
  String get payNeedsAction => 'Action needed';

  @override
  String get payGalleryBtn => 'Gallery';

  @override
  String get payCameraBtn => 'Camera';

  @override
  String get payManyBtn => 'Multiple';

  @override
  String payManyCount(int count) {
    return '+ ($count/10)';
  }

  @override
  String get payScanning => 'Scanning the transfer proof...';

  @override
  String get payNoProofYet => 'No transfer proof yet, tap Gallery/Camera';

  @override
  String get payProofAttached => 'Proof attached';

  @override
  String get payProofView => 'View';

  @override
  String get payOcrUnread => 'Amount not read automatically, enter it below';

  @override
  String payOcrDetails(String amount, String date, String ref, String status) {
    return '$amount · $date · Ref $ref · $status';
  }

  @override
  String get payOcrStatusSucceeded => 'Successful';

  @override
  String get payOcrStatusInProgress => 'In progress';

  @override
  String get payOcrStatusFailed => 'Failed';

  @override
  String get payOcrStatusManual => 'Needs manual check';

  @override
  String get payDateUnread => 'Date not readable';

  @override
  String get payRemoveProof => 'Remove proof';

  @override
  String get payRescanOcr => 'Scan again';

  @override
  String payProofLabel(String house) {
    return 'Transfer proof $house';
  }

  @override
  String payProofAmountSubtitle(String amount) {
    return 'Amount $amount';
  }

  @override
  String get payAmountLabel => 'Amount transferred *';

  @override
  String payMinAmount(String amount) {
    return 'Min. $amount';
  }

  @override
  String get payNoteHint => 'Note (optional, e.g. includes cleaning fee)';

  @override
  String get paySubmitBtn => 'Send payment proof';

  @override
  String payHintNoProofNoAmount(String amount) {
    return 'Attach the transfer proof and enter at least $amount.';
  }

  @override
  String get payHintNoProof =>
      'Attach the transfer proof (Gallery or Camera) first.';

  @override
  String get payHintOcrFailed =>
      'The receipt shows a FAILED transfer. Attach proof of a successful transfer.';

  @override
  String get payHintBatchMissing => 'Enter the amount on every receipt first.';

  @override
  String payHintBatchBelowMin(String amount) {
    return 'All receipts must total at least $amount, the billed amount.';
  }

  @override
  String payHintBelowMin(String amount) {
    return 'Transfer at least $amount, the billed amount. Transferred more than once? Use \"Multiple\".';
  }

  @override
  String get payWarnReused =>
      'This proof photo was sent before. Make sure it is not an old receipt; the treasurer will check it.';

  @override
  String get payWarnInProgress =>
      'The receipt says \"In progress\". Make sure the transfer succeeded before sending.';

  @override
  String payWarnOcrMismatch(String amount) {
    return 'The receipt amount ($amount) differs from what you entered. The treasurer will match it manually.';
  }

  @override
  String payWarnNoUniqueCode(String code) {
    return 'Without the unique code +Rp$code, the treasurer matches the transfer manually, so verification may take longer.';
  }

  @override
  String payWarnDateFuture(String date) {
    return 'The receipt date ($date) is in the future. Make sure it is the right photo; the treasurer will check it.';
  }

  @override
  String payWarnDateOld(String date, String month) {
    return 'The receipt date ($date) is long before the $month bill. Make sure it is not an old receipt; the treasurer will check it.';
  }

  @override
  String payWarnOtherAccount(String account) {
    return 'The receipt seems to be for $account, not the selected account.';
  }

  @override
  String paySwitchAccountBtn(String account) {
    return 'Choose $account';
  }

  @override
  String payOverpaid(String amount) {
    return 'The extra $amount goes to the house credit balance after verification.';
  }

  @override
  String get payOverpayTitle => 'Transfer is far above the bill';

  @override
  String payOverpayBody(String amount, String bill) {
    return 'You entered $amount, but the bill is $bill. If correct, the extra goes to the house credit balance after the treasurer verifies it.';
  }

  @override
  String get payOverpayFix => 'Fix amount';

  @override
  String get payOverpayConfirm => 'Yes, correct';

  @override
  String get paySubmitted => 'Proof sent! The bill is awaiting verification.';

  @override
  String get paySubmittedOffline =>
      'Proof saved on this phone and will be sent automatically when online.';

  @override
  String get payNoAccount =>
      'The committee has not set a transfer account yet. For now, pay dues in cash to the committee and it will be recorded in the app.';

  @override
  String get payNothingDue => 'There are no bills to pay right now.';

  @override
  String payNothingDuePending(String note) {
    return 'There are no other bills to pay. $note';
  }

  @override
  String payCoveredByCredit(String months, String amount) {
    return 'The $months bill is already covered by the house credit balance ($amount). No transfer needed.';
  }

  @override
  String payBatchTotal(int count) {
    return 'Amount transferred ($count receipts)';
  }

  @override
  String payBatchMinMet(String amount) {
    return 'Min. $amount met';
  }

  @override
  String payBatchShort(String amount) {
    return '$amount short of the bill';
  }

  @override
  String payBatchReceiptTitle(int index, String date, String status) {
    return 'Receipt #$index · $date · $status';
  }

  @override
  String get payBatchDateAuto => 'Auto date';

  @override
  String payBatchOcrAmount(String amount) {
    return 'OCR: $amount';
  }

  @override
  String get payBatchOcrUnread => 'Amount not read · enter manually';

  @override
  String get payBatchRemove => 'Remove receipt';

  @override
  String payDuplicatesSkipped(int count) {
    return '$count duplicate photos skipped automatically.';
  }

  @override
  String get unsyncedQueueLogoutTitle => 'Unsynced offline data';

  @override
  String unsyncedQueueLogoutBody(int count) {
    return 'There are still $count offline items not yet sent to the server. They stay on this device and are sent automatically when you sign in again with the same account. Other accounts cannot see or send them. If you do not sign in again within 30 days, they are deleted.';
  }

  @override
  String get unsyncedQueueLogoutConfirm => 'Sign out anyway';

  @override
  String get fieldHouseWatchSelectHouse => 'Choose house';

  @override
  String get fieldHouseWatchEmergencyContactOptional =>
      'Emergency contact (optional)';

  @override
  String get hintHouseWatchEmergencyContact =>
      'Example: 0812xxxx or relative in the next block';

  @override
  String get fieldHouseWatchNotesOptional => 'Notes for guard (optional)';

  @override
  String get hintHouseWatchNotes =>
      'Example: porch light turns on automatically, key left with relative';

  @override
  String get fieldGuardPinOptional =>
      '6-digit PIN (optional — leave blank to auto-generate)';

  @override
  String get hintGuardPinExample => 'Example: 739204';

  @override
  String get fieldGuardNewPinSixDigits => 'New 6-digit PIN';

  @override
  String get adminAddGuardTitle => 'Add guard';

  @override
  String get adminPosQrTitle => 'Create post phone QR';

  @override
  String get adminPublishScheduleTitle => 'Publish shift schedule';

  @override
  String get cancelRegistrationBtn => 'Cancel registration';

  @override
  String get cancelRegistrationConfirmTitle => 'Cancel house registration?';

  @override
  String get cancelRegistrationConfirmBody =>
      'Your house registration request will be cancelled so you can register at another complex or start over.';

  @override
  String get cancelRegistrationConfirmAction => 'Yes, cancel';

  @override
  String get cancellingRegistrationLabel => 'Cancelling...';

  @override
  String get editShortLabel => 'Edit';

  @override
  String get addShortLabel => 'Add';

  @override
  String registeredVehiclesCount(int count) {
    return 'Registered vehicles ($count)';
  }

  @override
  String get uniqueCodeLabel => 'Unique code';

  @override
  String pointsOutOfMax(int points, int max) {
    return '$points / $max points';
  }

  @override
  String get fieldVehicleType => 'Vehicle type';

  @override
  String get vehicleTypeCar => 'Car';

  @override
  String get vehicleTypeMotorcycle => 'Motorcycle';

  @override
  String get fieldVehicleBrandModel => 'Brand / model';

  @override
  String get hintVehicleBrandModel => 'Example: Avanza, Beat';

  @override
  String get dialogRemoveVehicleTitle => 'Remove vehicle?';

  @override
  String dialogRemoveVehicleBody(String plate, String model) {
    return 'Remove $plate ($model) from your household vehicles?';
  }

  @override
  String get vehicleRemovedSuccess => 'Vehicle removed.';

  @override
  String get saveShortLabel => 'Save';

  @override
  String get deleteShortLabel => 'Delete';

  @override
  String get caTitle => 'Committee access';

  @override
  String get caInfo =>
      'Every committee member can manage every feature. Large expenses still need a second member\'s approval, and nobody approves their own house\'s payment.';

  @override
  String get caCanManage => 'Can manage everything';

  @override
  String get caReadOnly => 'Read only';

  @override
  String get caYou => 'You';

  @override
  String get caAuditorToggle => 'Cash auditor can manage too';

  @override
  String get caAuditorToggleHelp =>
      'When off, the cash auditor can only view and mark report checks.';

  @override
  String get caAuditorOn => 'The cash auditor can now manage every feature.';

  @override
  String get caAuditorOff => 'The cash auditor is read only again.';

  @override
  String get caRemoveAction => 'Remove';

  @override
  String caRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String caRemoveBody(String name) {
    return 'Another committee member has 7 days to approve this. Once approved, $name\'s committee access stops right away.';
  }

  @override
  String get caReasonLabel => 'Reason';

  @override
  String get caReasonHint => 'Example: inactive for three months';

  @override
  String get caReasonTooShort => 'Write a reason of at least 5 characters.';

  @override
  String get caSendProposal => 'Send proposal';

  @override
  String get caProposalSent =>
      'Proposal sent. Waiting for another member\'s approval.';

  @override
  String get caResignAction => 'Step down';

  @override
  String get caResignTitle => 'Step down from the committee?';

  @override
  String get caResignBody =>
      'Your committee access ends today. Everything you recorded stays saved.';

  @override
  String get caResignConfirm => 'Yes, step down';

  @override
  String get caResignDone => 'You have stepped down from the committee.';

  @override
  String get caPendingTitle => 'Proposals waiting for approval';

  @override
  String caPendingItem(String requester, String target, String reason) {
    return '$requester proposes removing $target: $reason';
  }

  @override
  String get caApprove => 'Approve';

  @override
  String get caCancelProposal => 'Cancel';

  @override
  String get caApproved => 'Removal approved.';

  @override
  String get caCancelled => 'Proposal cancelled.';

  @override
  String get caDemoOnly =>
      'In demo mode, removing and stepping down are not run.';

  @override
  String get caLoadFailed => 'The committee list could not be loaded.';

  @override
  String get caRetry => 'Try again';

  @override
  String caApprovalProgress(int count, int required) {
    return '$count of $required approvals so far.';
  }

  @override
  String caEffectiveAt(String time) {
    return 'Takes effect $time unless the ketua cancels it.';
  }

  @override
  String get caApprovalRecorded => 'Your approval was recorded.';

  @override
  String get caKeepRoleAction => 'Cancel with a reason';

  @override
  String get caKeepRoleTitle => 'Cancel your removal?';

  @override
  String get caKeepRoleBody =>
      'Write your reason. It will be sent to all residents.';

  @override
  String get caKeepRoleSend => 'Cancel removal';

  @override
  String get hwResultSafe => 'Safe';

  @override
  String get hwResultIssue => 'Something\'s wrong';

  @override
  String get hwIssueNoteLabel => 'What looks wrong?';

  @override
  String get hwIssueNoteHint => 'Example: side door is open';

  @override
  String get hwIssueNoteTooShort =>
      'Describe what looks wrong, at least 5 characters.';

  @override
  String get hwPhotoOptional => 'Photo of the house (optional)';

  @override
  String get hwSaveCheck => 'Save check';

  @override
  String hwSavedSafe(String house) {
    return 'House $house recorded as safe.';
  }

  @override
  String hwSavedIssue(String house) {
    return 'The issue at house $house is recorded. The residents and committee have been told.';
  }

  @override
  String get hwContactTitle => 'Emergency contact';

  @override
  String hwContactBody(String contact) {
    return 'Call $contact if you need the residents.';
  }

  @override
  String get hwContactEmpty =>
      'The residents left no emergency contact. Call the committee.';

  @override
  String get hwContactFailed =>
      'The emergency contact could not be opened. Call the committee.';

  @override
  String hwLastIssue(String note) {
    return 'Last issue: $note';
  }

  @override
  String get pdTitle => 'Paired post phones';

  @override
  String get pdLimitNote => 'Up to 5 active post phones per complex.';

  @override
  String get pdEmpty => 'No post phone is paired yet.';

  @override
  String get pdActive => 'Active';

  @override
  String get pdRevoked => 'Revoked';

  @override
  String pdLastSeen(String when) {
    return 'Last active $when';
  }

  @override
  String pdPairedBy(String name) {
    return 'Paired by $name';
  }

  @override
  String get pdRename => 'Rename';

  @override
  String get pdRevoke => 'Revoke';

  @override
  String pdRevokeTitle(String label) {
    return 'Revoke $label?';
  }

  @override
  String get pdRevokeBody =>
      'This phone leaves post mode right away. To use it again, pair it with a new QR code.';

  @override
  String get pdRenameLabel => 'Post phone name';

  @override
  String get pdRenameHint => 'Example: North Gate Post';

  @override
  String get pdLabelInvalid => 'Use 2 to 40 characters for the name.';

  @override
  String get pdSave => 'Save';

  @override
  String get pdRenamed => 'Post phone name saved.';

  @override
  String get pdRevokedDone => 'Post phone revoked.';

  @override
  String get pdDemoOnly => 'The post phone list is not available in demo mode.';

  @override
  String get pdLoadFailed => 'The post phone list could not be loaded.';

  @override
  String get cwDraftRestored => 'Your earlier answers have been restored.';

  @override
  String get cwStartOver => 'Start over';

  @override
  String get cashAmountReceivedLabel => 'Amount received';

  @override
  String get cashReceiverLabel => 'Money received by';

  @override
  String get cashNotesOptionalLabel => 'Note (optional)';

  @override
  String get voidReasonLabel => 'Reason for cancelling';

  @override
  String get hintBankCsvExample => 'Example: 200012;TRSF CR BUDI A12';

  @override
  String get hintSpecialDuesName => 'Example: Alley road repair';

  @override
  String get hoTitle => 'Role handover';

  @override
  String get hoInfo =>
      'Hand your role to another resident. The successor accepts first, then the balance is moved and checked before the role changes hands.';

  @override
  String get hoDemoNote =>
      'Demo mode: accepting and moving the balance only work in the real app.';

  @override
  String hoHandOverRole(String role) {
    return 'Hand over $role';
  }

  @override
  String get hoEmpty => 'No handovers yet.';

  @override
  String get hoLoadFailed => 'Handovers could not be loaded.';

  @override
  String get hoPickInfo => 'Pick the successor. They have 7 days to accept.';

  @override
  String get hoSearchHint => 'Search name or house';

  @override
  String get hoNoCandidates => 'No resident can be picked.';

  @override
  String get hoAuditorConflict =>
      'A managing member cannot be the cash auditor';

  @override
  String get hoWillEndAuditor => 'Their cash auditor role ends if they accept';

  @override
  String get hoNoteLabel => 'Note for the successor (optional)';

  @override
  String get hoSend => 'Send request';

  @override
  String hoSent(String name) {
    return 'Request sent to $name. It stays open for 7 days.';
  }

  @override
  String get hoOfferHeader => 'Committee role offer';

  @override
  String hoOfferTitle(String from, String role) {
    return '$from wants to hand the $role role to you.';
  }

  @override
  String hoFromTo(String role, String from, String to) {
    return '$role: $from to $to';
  }

  @override
  String hoNote(String note) {
    return 'Note: $note';
  }

  @override
  String hoReason(String reason) {
    return 'Reason: $reason';
  }

  @override
  String hoExpires(String date) {
    return 'Open until $date';
  }

  @override
  String get hoReportTitle => 'Handover report';

  @override
  String hoReportBalance(String amount) {
    return 'Balance in the app: $amount';
  }

  @override
  String hoReportPendingPayments(int count) {
    return '$count resident payments not yet verified';
  }

  @override
  String hoReportPendingExpenses(int count) {
    return '$count expenses waiting for approval';
  }

  @override
  String hoReportCashAdvances(int count) {
    return '$count cash advances still open';
  }

  @override
  String hoReportComplaints(int count) {
    return '$count assigned complaints still open';
  }

  @override
  String hoReportArrears(int count) {
    return '$count houses in arrears';
  }

  @override
  String get hoAccept => 'Accept';

  @override
  String get hoReject => 'Decline';

  @override
  String get hoRejectTitle => 'Decline this role?';

  @override
  String get hoReasonLabel => 'Reason (optional)';

  @override
  String get hoAccepted =>
      'You accepted. Next, the balance is moved and checked.';

  @override
  String get hoAcceptedDone => 'The role is now yours.';

  @override
  String get hoRejected => 'Offer declined.';

  @override
  String get hoCancel => 'Cancel handover';

  @override
  String get hoCancelTitle => 'Cancel this handover?';

  @override
  String get hoCancelled => 'Handover cancelled.';

  @override
  String get hoAddAccount => 'Add receiving account';

  @override
  String get hoBankName => 'Bank name';

  @override
  String get hoAccountNumber => 'Account number';

  @override
  String get hoHolderName => 'Account holder name';

  @override
  String get hoAccountAdded => 'Receiving account saved.';

  @override
  String get hoNeedsAccount =>
      'The successor needs to add a receiving account before the bank balance is moved.';

  @override
  String hoLineApp(String label, String amount) {
    return '$label: app balance $amount';
  }

  @override
  String hoLineRecorded(String amount) {
    return 'Recorded as moved $amount';
  }

  @override
  String hoLineConfirmed(String amount) {
    return 'Received by successor $amount';
  }

  @override
  String hoLineVariance(String amount) {
    return 'Difference $amount';
  }

  @override
  String get hoRecordTransfer => 'Record transfer';

  @override
  String hoRecordTitle(String label) {
    return 'Move the $label balance';
  }

  @override
  String get hoCashInfo =>
      'Cash is handed over in person. Take a photo of the cash count record.';

  @override
  String get hoBankInfo =>
      'Transfer to the successor\'s account, then take a photo of the receipt.';

  @override
  String get hoToAccount => 'To the successor\'s account';

  @override
  String get hoAmountLabel => 'Amount moved (Rp)';

  @override
  String hoAmountMax(String amount) {
    return 'At most $amount';
  }

  @override
  String get hoProofTitle => 'Proof photo';

  @override
  String get hoRecorded =>
      'Transfer recorded. Waiting for the successor to confirm.';

  @override
  String get hoConfirm => 'Confirm received';

  @override
  String hoConfirmTitle(String label) {
    return 'How much did you receive in $label?';
  }

  @override
  String get hoReceivedLabel => 'Amount received (Rp)';

  @override
  String get hoReceivedHelp =>
      'Enter what your bank statement or cash count shows.';

  @override
  String get hoConfirmed => 'Balance confirmed.';

  @override
  String get hoExplain => 'Explain difference';

  @override
  String get hoExplainTitle => 'Explain the balance difference';

  @override
  String get hoExplainLabel => 'Explanation';

  @override
  String get hoExplained => 'Explanation saved.';

  @override
  String get hoMinFive => 'At least 5 characters';

  @override
  String get hoSave => 'Save';

  @override
  String get hoComplete => 'Finish handover';

  @override
  String hoCompleteBody(String role, String name) {
    return 'The $role role and its accounts move to $name. The previous member\'s access for this role ends.';
  }

  @override
  String get hoCompleted => 'Handover finished.';

  @override
  String get hoStatusWaitingSuccessor => 'Waiting for successor';

  @override
  String get hoStatusRejected => 'Declined';

  @override
  String get hoStatusAccepted => 'Accepted';

  @override
  String get hoStatusWaitingBalance => 'Moving balance';

  @override
  String get hoStatusWaitingConfirm => 'Confirming balance';

  @override
  String get hoStatusWaitingExplanation => 'Difference to explain';

  @override
  String get hoStatusReady => 'Ready to finish';

  @override
  String get hoStatusDone => 'Finished';

  @override
  String get hoStatusDoneForced => 'Force finished';

  @override
  String get hoStatusCancelled => 'Cancelled';

  @override
  String get hoStatusExpired => 'Expired';

  @override
  String get invitePhoneLabel => 'New officer\'s WhatsApp number';

  @override
  String get invitePhoneHint => '0812 3456 7890';

  @override
  String get inviteApprovalNote =>
      'The link lasts 10 minutes and works once. After the person opens it, you just tap Approve.';

  @override
  String get invitePhoneRequired =>
      'That WhatsApp number is not right yet. Example: 0812 3456 7890.';

  @override
  String get inviteSendWhatsApp => 'Send via WhatsApp';

  @override
  String inviteSentTo(String phone, String time) {
    return 'Link sent to $phone. Valid until $time.';
  }

  @override
  String get inviteExpiredResend =>
      'The link is past 10 minutes. Send it again if the person has not opened it yet.';

  @override
  String get inviteResend => 'Send again';

  @override
  String get inviteOtherNumber => 'Invite another number';

  @override
  String get joinRequestsTitle => 'Waiting for your approval';

  @override
  String get joinRequestsHint =>
      'Approve only if you know this person. Until approved, they have no officer access.';

  @override
  String joinRequestWants(String name, String role) {
    return '$name wants to be $role';
  }

  @override
  String get joinRequestApprove => 'Approve';

  @override
  String get joinRequestReject => 'Reject';

  @override
  String joinRequestApproved(String name) {
    return '$name is now an officer.';
  }

  @override
  String joinRequestRejected(String name) {
    return '$name\'s request was rejected.';
  }

  @override
  String get joinWaitingTitle => 'Waiting for approval';

  @override
  String get joinWaitingBody =>
      'The officer who invited you has been told. Once they approve, you can go straight in as an officer.';

  @override
  String get joinWaitingCheck => 'Refresh & check status';

  @override
  String get joinWaitingStill => 'Not approved yet. Try again in a moment.';

  @override
  String get inviteCopiedPasteWa => 'Copied. Paste it in WhatsApp.';

  @override
  String get bankChangeListTitle => 'Bank account changes';

  @override
  String bankChangeRequestedBy(String name) {
    return 'Requested by $name';
  }

  @override
  String get bankChangeWaitingOther =>
      'Waiting for another core officer to approve.';

  @override
  String bankChangeEffectiveAt(String time) {
    return 'Takes effect from $time.';
  }

  @override
  String get bankChangeApprove => 'Approve';

  @override
  String get bankChangeReject => 'Reject';

  @override
  String get bankChangeCancel => 'Cancel change';

  @override
  String get bankChangeSavedPending =>
      'Change sent. The old account stays in use until another core officer approves, then there is a 24-hour wait.';

  @override
  String get bankChangeSavedApproved =>
      'The new account takes effect in 24 hours. All residents have been told.';

  @override
  String get bankChangeApproved =>
      'Approved. The new account takes effect in 24 hours and all residents are told.';

  @override
  String get bankChangeRejected => 'Change rejected.';

  @override
  String get bankChangeCancelled => 'Change cancelled.';

  @override
  String get posWaitingApprovalTitle => 'Waiting for committee approval';

  @override
  String get posWaitingApprovalBody =>
      'Ask the committee member to tap \"Approve this phone\" on their QR screen.';

  @override
  String get posPairingRejected =>
      'The committee rejected this phone. Ask for a new QR if this is the post phone.';

  @override
  String get posPairingTimedOut =>
      'Approval time ran out. Scan a new QR from the committee phone.';

  @override
  String get posQrPrivacyHint => 'Do not show the QR in front of other people.';

  @override
  String get posScannedTitle => 'A phone scanned this QR';

  @override
  String posScannedBody(String label, String time) {
    return '$label, scanned at $time. Approve only if that phone is in front of you.';
  }

  @override
  String get posApproveButton => 'Approve this phone';

  @override
  String get posRejectButton => 'Reject';

  @override
  String get posApprovedMessage =>
      'The post phone is active. Guards can now start shifts on it.';

  @override
  String get posRejectedMessage =>
      'That phone was rejected and cannot be used.';

  @override
  String get posQrExpiredMessage => 'The QR has expired. Create a new QR.';

  @override
  String get joinWaitingGuardBody =>
      'The committee has been told. Once they confirm this phone, you can start your shift.';

  @override
  String get guardLinkRequestsTitle => 'Guard phones waiting for confirmation';

  @override
  String get guardLinkRequestsHint =>
      'Confirm only if you are sure this is that guard\'s phone.';

  @override
  String guardLinkRequestWho(String name) {
    return '$name opened the guard link';
  }

  @override
  String get guardLinkConfirm => 'Yes, it\'s their phone';

  @override
  String get guardLinkReject => 'No';

  @override
  String guardLinkConfirmed(String name) {
    return '$name\'s phone is confirmed.';
  }

  @override
  String guardLinkRejected(String name) {
    return '$name\'s link was cancelled. Make a new link if needed.';
  }

  @override
  String get guardNewLinkButton => 'New link';

  @override
  String guardNewLinkTitle(String name) {
    return 'New link for $name';
  }

  @override
  String get guardLinkScanHint =>
      'Best to open this link right on the guard\'s phone, not in a group chat. It lasts 24 hours, and the committee must confirm the phone.';

  @override
  String guardShareLinkTo(String name) {
    return 'Send the link to $name on WhatsApp';
  }

  @override
  String guardLinkMessage(String name, String link) {
    return 'Hi $name, here is your Jaga Komplek sign-in link. Install the app and open this link to make your own PIN: $link (valid for 24 hours).';
  }

  @override
  String get guardLinkNeedsConnection =>
      'You need internet to make a new link. Try again when you have signal.';

  @override
  String get financeApprovalsTitle => 'Needs committee approval';

  @override
  String get financeApprovalsHint =>
      'These changes take effect only after another committee member approves.';

  @override
  String financeApprovalFrom(String name) {
    return 'Requested by $name';
  }

  @override
  String get financeApprovalWaitingOther =>
      'Waiting for another committee member';

  @override
  String financeApprovalWriteoff(String amount) {
    return 'Also write off this house\'s old bills ($amount)';
  }

  @override
  String get financeApprovalApprove => 'Approve';

  @override
  String get financeApprovalReject => 'Reject';

  @override
  String get financeApprovalApproved =>
      'Approved. The change is now in effect.';

  @override
  String get financeApprovalRejected => 'Request rejected.';

  @override
  String get duplicateProofTitle => 'Proof looks like an older one';

  @override
  String get duplicateProofHint =>
      'Check it against the bank statement. If it really is a different transfer, write why and approve.';

  @override
  String get duplicateProofViewOld => 'View older proof';

  @override
  String duplicateProofOldTitle(String house) {
    return 'Older proof · House $house';
  }

  @override
  String get duplicateProofReasonLabel => 'Why approve anyway';

  @override
  String get duplicateProofApprove => 'Approve anyway';

  @override
  String get payRevisionLimitHint =>
      'Proof for this month was rejected 3 times. Ask the committee to reopen it so you can send again.';

  @override
  String payRevisionSenders(String names) {
    return 'Earlier proofs were sent by $names.';
  }

  @override
  String get payRevisionAskReset => 'Ask to reopen';

  @override
  String get payRevisionAskSent =>
      'Request sent. The committee will check it first.';

  @override
  String get payRevisionAskPending =>
      'You already sent a request. Please wait for the committee.';

  @override
  String get payRevisionAskOffline =>
      'Contact the treasurer or chair to reopen it.';

  @override
  String regEmailLine(String email) {
    return 'Google account: $email';
  }

  @override
  String regAttemptCount(int count) {
    return 'This account has registered $count times in 30 days.';
  }

  @override
  String get regOwnerConflictWarning =>
      'This house already has a registered owner, who has been notified. Make sure this person is genuine. Approval needs two committee members.';

  @override
  String get qrScanTitle => 'Scan the post QR';

  @override
  String get qrScanHint =>
      'Point the camera at the QR sticker at the post. If the phone asks for camera access, choose Allow.';

  @override
  String get qrScanTypeCode => 'Type the code';

  @override
  String get qrScanCameraError =>
      'The camera could not open. Allow camera access in the phone settings, or type the code under the QR.';

  @override
  String get qrManualTitle => 'Type the code under the QR';

  @override
  String get qrManualHint => 'Example: 3FA9-0C1B';

  @override
  String get qrManualInvalid =>
      'The code has 8 letters or numbers, exactly as on the sticker.';

  @override
  String get qrManualUse => 'Use code';

  @override
  String patrolQrNeeded(String name) {
    return 'Scan the QR sticker at $name first, then take the photo.';
  }

  @override
  String get patrolQrScanButton => 'Scan post QR';

  @override
  String patrolQrReady(String name) {
    return 'QR for $name read. You can take the photo now.';
  }

  @override
  String patrolQrCodeReady(String name) {
    return 'Code for $name saved. You can take the photo now.';
  }

  @override
  String get patrolQrUnknown =>
      'QR not recognised. Scan again or type the code under the QR.';

  @override
  String get patrolQrOtherComplex =>
      'This QR is not for a post in this complex.';

  @override
  String get patrolQrRescan => 'Scan again';

  @override
  String get flagQrCheckpoint => 'Require QR scan at patrol posts';

  @override
  String get flagQrCheckpointHint =>
      'Guards scan the QR sticker at each post before the photo. Put the stickers up first.';

  @override
  String get qrStickersButton => 'Show post QRs to print';

  @override
  String get qrStickersTitle => 'Patrol post QRs';

  @override
  String get qrStickersIntro =>
      'Print or screenshot each QR and put it up at its post. The code under the QR is for when the guard\'s camera cannot read the sticker.';

  @override
  String get qrStickersEmpty => 'No patrol posts yet. Add a post first.';

  @override
  String qrStickersBackupCode(String code) {
    return 'Backup code: $code';
  }

  @override
  String get qrStickersLoadError =>
      'Post QRs could not load. Check the internet and try again.';

  @override
  String get qrStickersDemo =>
      'This is a sample. Real QRs appear once the complex is connected to the server.';

  @override
  String get qrTurnOnTitle => 'Require QR scan?';

  @override
  String get qrTurnOnBody =>
      'Once on, guards cannot take patrol photos at a post without scanning its QR. Make sure every post has its QR sticker.';

  @override
  String get qrTurnOnConfirm => 'Turn on';

  @override
  String get qrTurnOnSeeStickers => 'See QRs first';

  @override
  String guardPinConfirmTitle(String name) {
    return 'PIN for $name';
  }

  @override
  String get guardPinConfirmBody =>
      'Type this guard\'s PIN. On the post phone, the PIN makes sure requests and ending a shift are done only by that guard.';

  @override
  String get guardPinConfirmAction => 'Continue';

  @override
  String joinRequestsLoadFailed(String message) {
    return 'Someone is waiting for approval, but the list could not be loaded. $message';
  }

  @override
  String get joinRequestsRetry => 'Reload';

  @override
  String joinRequestHouseConflict(String text) {
    return 'Warning: $text One house can have only one officer.';
  }

  @override
  String get houseHasCommitteeTitle => 'This house already has an officer';

  @override
  String get houseHasCommitteeOk => 'Got it';

  @override
  String inviteRowWaiting(String name) {
    return '$name opened the link. Waiting for officer approval.';
  }

  @override
  String inviteRowJoined(String name) {
    return 'Joined: $name';
  }

  @override
  String get inviteRowRejected => 'Rejected';

  @override
  String get inviteRowExpired => 'Not decided within 24 hours, request closed';

  @override
  String get inviteRowCancelled => 'Withdrawn by the person';

  @override
  String get joinWaitingAuto =>
      'This screen checks by itself every 10 seconds.';

  @override
  String get joinCancelRequest => 'Withdraw request';

  @override
  String get joinCancelConfirmTitle => 'Withdraw request?';

  @override
  String get joinCancelConfirmBody =>
      'The officers can no longer approve this request. To join later you need a new link.';

  @override
  String get joinCancelKeep => 'Keep waiting';

  @override
  String get joinCancelConfirm => 'Withdraw';

  @override
  String get joinCancelledMessage =>
      'Your request was withdrawn. Ask an officer for a new link if you want to join again.';

  @override
  String auditModule(String module) {
    String _temp0 = intl.Intl.selectLogic(module, {
      'houses': 'Houses',
      'payments': 'Payments',
      'transactions': 'Cash',
      'finance': 'Finance',
      'billing': 'Bills',
      'committee': 'Committee',
      'pengurus': 'Committee',
      'approvals': 'Approvals',
      'privacy': 'Privacy',
      'privasi': 'Privacy',
      'satpam': 'Guards',
      'guards': 'Guards',
      'payroll': 'Payroll',
      'schedule': 'Schedule',
      'schedules': 'Schedule',
      'patrol': 'Patrol',
      'setup': 'Settings',
      'config': 'Settings',
      'vehicles': 'Vehicles',
      'pos_devices': 'Post phone',
      'complaints': 'Complaints',
      'announcements': 'Announcements',
      'house_watch': 'House watch',
      'house_watches': 'House watch',
      'residents': 'Residents',
      'ratings': 'Ratings',
      'emergency': 'Emergency',
      'links': 'Links',
      'other': 'Other',
    });
    return '$_temp0';
  }

  @override
  String auditField(String field) {
    String _temp0 = intl.Intl.selectLogic(field, {
      'block': 'Block',
      'number': 'Number',
      'status': 'Status',
      'gang': 'Lane',
      'amount_idr': 'Amount',
      'role': 'Position',
      'target_phone': 'Phone',
      'phone': 'Phone',
      'full_name': 'Name',
      'name': 'Name',
      'note': 'Note',
      'reason': 'Reason',
      'description': 'Description',
      'category': 'Category',
      'tx_type': 'Type',
      'tx_date': 'Date',
      'heir_process': 'Inheritance in progress',
      'agreement_note': 'Agreement note',
      'is_active': 'Active',
      'expires_at': 'Valid until',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String auditValue(String value) {
    String _temp0 = intl.Intl.selectLogic(value, {
      'occupied': 'Occupied',
      'rented': 'Rented',
      'vacant': 'Vacant',
      'pending': 'Waiting',
      'approved': 'Approved',
      'rejected': 'Rejected',
      'verified': 'Verified',
      'paid': 'Paid',
      'cancelled': 'Cancelled',
      'income': 'Income',
      'expense': 'Expense',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String auditRawAction(String op) {
    String _temp0 = intl.Intl.selectLogic(op, {
      'INSERT': 'Add data',
      'UPDATE': 'Change data',
      'DELETE': 'Delete data',
      'other': 'Change data',
    });
    return '$_temp0';
  }

  @override
  String auditHouseEdited(String address) {
    return 'Change house $address';
  }

  @override
  String auditHouseMoved(String from, String to) {
    return 'Change house $from → $to';
  }

  @override
  String get auditYes => 'Yes';

  @override
  String get auditNo => 'No';

  @override
  String get auditEmpty => 'No change records yet.';

  @override
  String get sharedHousesTitle => 'One house used by two officers';

  @override
  String get sharedHousesHint =>
      'Each house may have only one officer. The houses below were recorded before that rule. Choose who stays, then change the other officer\'s house or end their term. Nothing is deleted automatically.';

  @override
  String sharedHousesRow(String house, String names) {
    return 'House $house: $names';
  }

  @override
  String get sharedHousesOpenCommittee => 'Open officer list';

  @override
  String joinInvitedPhoneNote(String phone) {
    return 'WhatsApp number from invite: $phone';
  }

  @override
  String get inviteSheetTitle => 'Invite officer';

  @override
  String get inviteSheetSubtitle =>
      'Pick a position, then create a link to share. Once they open the link, just tap Approve.';

  @override
  String get inviteHistoryTitle => 'Invite history';

  @override
  String inviteRowWaitingOpen(String time) {
    return 'Waiting to be opened · valid until $time';
  }

  @override
  String get inviteRowRevoked => 'Cancelled by officer';

  @override
  String get inviteRowLinkExpired => 'Expired (10-minute limit passed)';

  @override
  String get inviteRevokeAction => 'Revoke';

  @override
  String inviteTimestampWib(String date, String time) {
    return 'Created $date · $time';
  }

  @override
  String inviteRowBadge(String status) {
    String _temp0 = intl.Intl.selectLogic(status, {
      'active': 'Active',
      'pending': 'Needs approval',
      'joined': 'Joined',
      'rejected': 'Rejected',
      'cancelled': 'Cancelled',
      'revoked': 'Revoked',
      'expired': 'Expired',
      'other': '-',
    });
    return '$_temp0';
  }

  @override
  String inviteWarnPositionHeld(String role, String holders) {
    return '$role is already held by $holders. Create a new link only if a second person is needed.';
  }

  @override
  String inviteWarnActiveLink(String role, String code) {
    return 'There is still an unopened $role link ($code). Resend that link, or revoke it first before creating a new one.';
  }

  @override
  String inviteCreateLinkBtn(String role) {
    return 'Create $role link';
  }

  @override
  String inviteLinkActiveUntil(String time) {
    return 'Link is active until $time and can only be used by one person.';
  }

  @override
  String get inviteExpiredMakeNew =>
      'Link is past 10 minutes. Create a new link so it can still be opened.';

  @override
  String get inviteCopyLinkBtn => 'Copy link';

  @override
  String get inviteShareLinkBtn => 'Share';

  @override
  String get inviteLinkCopied => 'Invite link copied.';

  @override
  String get inviteMakeAnotherBtn => 'Pick another position';

  @override
  String get inviteRenewLinkBtn => 'Create new link';

  @override
  String joinApprovedSuccess(String role) {
    return 'Welcome! You are now active as $role.';
  }

  @override
  String get setupCommitteeGuide =>
      'Easy steps:\n1. Pick a position (e.g. Treasurer).\n2. Tap Create link.\n3. Copy or share the link with them.';

  @override
  String get setupCommitteeHint =>
      'Tap \"Create link\" above to continue to the next step.';

  @override
  String get joinApprovedReadyTitle => 'Your request has been approved';

  @override
  String get joinApprovedEnterBtn => 'Refresh & enter';

  @override
  String appVersionLabel(String version) {
    return 'Version $version';
  }

  @override
  String get cpRecordBtn => 'Record payment';

  @override
  String get cpQuickEntryBtn => 'Record Resident Transfer / Cash';

  @override
  String get cpSheetTitle => 'Record Resident Payment';

  @override
  String cpSheetTitleHouse(String house) {
    return 'Record Payment · House $house';
  }

  @override
  String get cpMethodLabel => 'Payment method';

  @override
  String get cpMethodTransferWa => 'Bank Transfer (via WA)';

  @override
  String get cpMethodCash => 'Cash';

  @override
  String get cpChannelTransferWa => 'Transfer via WA';

  @override
  String get cpChannelTransferBank => 'Bank Transfer';

  @override
  String get cpNoBankAccountWarning =>
      'No active bank account yet. Add a bank account in Finance first or choose Cash.';

  @override
  String get cpCashRegisterMissing => 'Cash register account not found.';

  @override
  String cpCashDestinationInfo(String account, String balance) {
    return 'Deposited to $account (balance $balance)';
  }

  @override
  String cpCreditBanner(String house, String amount) {
    return 'House $house has an active credit balance of $amount.';
  }

  @override
  String cpMonthsHeader(String count) {
    return 'Billing months ($count selected)';
  }

  @override
  String cpSelectAllMonths(String count) {
    return 'Select all ($count)';
  }

  @override
  String get cpSelectOneMonth => 'Select 1 month';

  @override
  String cpNoUnpaidBillsHouse(String house) {
    return 'All issued bills for House $house are paid or exempt.';
  }

  @override
  String cpSelectedMonthsTotal(String count) {
    return 'Total for $count selected months';
  }

  @override
  String get cpArrearsBadge => 'Arrears';

  @override
  String get cpAutoMaterializeHint =>
      'This month\'s bill will be issued automatically';

  @override
  String get cpTransferAmountLabel => 'Transfer amount received';

  @override
  String cpMutationDateBtn(String date) {
    return 'Transfer / statement date: $date (WIB)';
  }

  @override
  String cpCashDateBtn(String date) {
    return 'Date received: $date (WIB)';
  }

  @override
  String get cpBookClosedHint =>
      'That month\'s book is closed. Pick a date in an open month and note the original date in notes.';

  @override
  String get cpProofPhotoTitle => 'Transfer proof photo (from WhatsApp)';

  @override
  String cpProofPhotoSubtitle(String house) {
    return 'Recommended. Auto-compressed < 1 MB and saved to House $house\'s archive.';
  }

  @override
  String get cpBankRefLabel => 'Bank statement reference number';

  @override
  String get cpBankRefHint => 'Example: TRF-BCA-2026121401';

  @override
  String get cpBankRefOptionalHelper =>
      'Optional if a transfer proof photo is attached.';

  @override
  String get cpBankRefRequiredHelper =>
      'Required (min. 3 characters) when no proof photo is attached.';

  @override
  String get cpKp1Hint =>
      'Attach a transfer proof photo or enter a bank reference number (at least one).';

  @override
  String get cpSenderNameLabel => 'Sender name on bank / WA (optional)';

  @override
  String get cpSenderNameHint => 'Example: Siti (Mr. Budi\'s spouse)';

  @override
  String get cpNotesTransferHint => 'Example: Transfer via WA from spouse';

  @override
  String get cpNotesCashHint => 'Example: Left at guard post';

  @override
  String cpSubmitWithHouse(String amount, String house) {
    return 'Record $amount from House $house';
  }

  @override
  String get cpSubmitGeneric => 'Save Payment';

  @override
  String get cpSaveAndNextBtn => 'Save & Record Next';

  @override
  String get cpDoneBtn => 'Done';

  @override
  String get cpOfflineBanner =>
      'Internet connection is required to record resident payments and upload transfer proof.';

  @override
  String get cpOfflineShortHint =>
      'Internet connection is required to record or reverse payments.';

  @override
  String cpBatchRecordedBanner(String house, String amount, String count) {
    return 'Recorded: House $house ($amount) · Session total: $count houses.';
  }

  @override
  String get cpCreditPendingSuffix =>
      ' (overpayment awaiting second officer approval)';

  @override
  String get cpSelfHouseBanner =>
      'This is your own house (SELF_HOUSE). Recording and reversing payments must be done by another executive officer.';

  @override
  String get cpSelfHouseSingleOfficerHint =>
      'This complex currently has only 1 active executive officer. Invite a second officer so your house\'s payments can be recorded or verified.';

  @override
  String get cpInviteSecondOfficerBtn => 'Invite second executive officer';

  @override
  String get cpRecent24hTitle => 'Committee records in the last 24 hours';

  @override
  String get cpOlderOver24hTitle => 'Earlier committee records (>24 hours)';

  @override
  String get cpReverseAction => 'Reverse record';

  @override
  String get cpRequestReverseOver24hAction =>
      'Request Reversal (Needs Another Officer)';

  @override
  String cpReverseDialogTitle(String house) {
    return 'Reverse record for $house?';
  }

  @override
  String cpRequestReverseDialogTitle(String house) {
    return 'Request reversal for $house?';
  }

  @override
  String get cpOver24hApprovalBadge => 'Past 24 hours · Needs another officer';

  @override
  String get cpApprovalBadgeReverseOver24h => 'Payment reversal >24 hours';

  @override
  String get cpApprovalBadgeOverpayment => 'Overpayment credit';

  @override
  String cpRecordedByWaBadge(String name) {
    return 'Recorded by $name · Transfer via WhatsApp';
  }

  @override
  String cpRecordedByCashBadge(String name) {
    return 'Recorded in cash by $name';
  }

  @override
  String get cpViewTransferProofBtn => 'View transfer proof';

  @override
  String cpBankRefPrefix(String ref) {
    return 'Statement ref: $ref';
  }

  @override
  String cpSenderPrefix(String sender) {
    return 'Sender: $sender';
  }

  @override
  String cpNotePrefix(String note) {
    return 'Note: $note';
  }

  @override
  String cpReversalReasonPrefix(String reason) {
    return 'Reversal reason: $reason';
  }

  @override
  String get cpPartialPaidBadge => 'Partially paid';

  @override
  String get cpAlreadyPaidLabel => 'Paid so far';

  @override
  String get cpRemainingDueLabel => 'Remaining balance';

  @override
  String cpPartialPaidSubtitle(String paid) {
    return 'Paid $paid · Remaining balance unpaid';
  }

  @override
  String cpPartialHouseNote(String remaining) {
    return 'Partially paid · Remaining $remaining';
  }

  @override
  String get cpViewPaymentDetailBtn => 'View payment details';

  @override
  String cpRecordedByLabel(String name) {
    return 'Recorded by: $name';
  }

  @override
  String cpVerifiedByLabel(String name) {
    return 'Verified by: $name';
  }

  @override
  String get logoutConfirmTitle => 'Are you sure you want to sign out?';

  @override
  String get logoutConfirmBody =>
      'Every session on this phone will be deleted: offline data, saved photos, fingerprint unlock, and drafts. You will need to sign in again to use the app.';

  @override
  String get logoutConfirmAction => 'Yes, sign out';

  @override
  String get caResignSignOutNote =>
      'After stepping down you are signed out automatically and every session on this phone is deleted.';

  @override
  String get caResignAskTitle =>
      'Are you sure you want to stop being a committee member?';

  @override
  String get caResignCancel => 'Cancel';

  @override
  String get fieldSearchHouseOrResidentHint =>
      'Search block, house number, or resident name';

  @override
  String get lmTitle => 'Migration & Old Arrears';

  @override
  String get lmCutoffTitle => 'App start month';

  @override
  String get lmCutoffSubtitle =>
      'Months before this are recorded as old (pre-app) arrears.';

  @override
  String get lmCutoffExplain =>
      'Pick the first month billed through the app. Unpaid automatic bills before it are removed so nothing is billed twice.';

  @override
  String get lmStartMonthLabel => 'Start month';

  @override
  String lmStartMonthValue(String month) {
    return 'Billed by the app from: $month';
  }

  @override
  String get lmStartMonthDefault =>
      'Not chosen yet: using the month the complex was created.';

  @override
  String lmReviewDeadline(String date) {
    return 'Residents may dispute until: $date';
  }

  @override
  String get lmReviewNoDeadline =>
      'Residents can dispute until the initial data is locked.';

  @override
  String lmSummary(int houses, int months, String amount) {
    return '$houses houses · $months months · $amount';
  }

  @override
  String get lmNoArrearsYet => 'No old arrears recorded yet.';

  @override
  String get lmNoneConfirmed => 'Confirmed: no old arrears.';

  @override
  String get lmEditCutoff => 'Set start month';

  @override
  String get lmNoneButton => 'No old arrears';

  @override
  String get lmDefaultRateLabel => 'Old monthly dues (optional)';

  @override
  String get lmPickDeadline => 'Pick a dispute deadline (optional)';

  @override
  String get lmClearDeadline => 'Remove deadline';

  @override
  String lmCutoffSaved(String month) {
    return 'App start month: $month.';
  }

  @override
  String get lmGridTitle => 'Quick arrears entry';

  @override
  String get lmGridSubtitle =>
      'Tap each unpaid month. Long-press for a different amount.';

  @override
  String get lmRateLabel => 'Amount per month';

  @override
  String get lmSearchHouse => 'Find house';

  @override
  String get lmPasteWa => 'Paste list from WhatsApp';

  @override
  String get lmShow12Months => 'Show 12 months';

  @override
  String get lmShow24Months => 'Show 24 months';

  @override
  String get lmNoHouses => 'No houses yet. Import houses from Excel first.';

  @override
  String get lmHouse => 'House';

  @override
  String lmDraftSummary(int houses, int months, String amount) {
    return 'Not saved yet: $houses houses, $months months, $amount';
  }

  @override
  String get lmDiscard => 'Discard changes';

  @override
  String get lmSaveGrid => 'Save arrears';

  @override
  String get lmRateRequired => 'Enter the amount per month first.';

  @override
  String lmSaved(int count, int deleted) {
    return '$count months saved, $deleted removed.';
  }

  @override
  String lmSavedWithConflicts(int count, int conflicts) {
    return '$count months saved. $conflicts rows skipped because they clash with existing bills.';
  }

  @override
  String lmCellAmountTitle(String month) {
    return 'Amount for $month';
  }

  @override
  String lmPasteHint(String month) {
    return 'One house per line, e.g. \"B2 ❌ Aug Sep Oct\". Months without a year are taken as before $month. Unknown houses are not created.';
  }

  @override
  String get lmPasteLabel => 'Recap from the WhatsApp group';

  @override
  String get lmPasteCheck => 'Check';

  @override
  String get lmPasteNothing => 'No house lines were found.';

  @override
  String lmPasteApply(int count) {
    return 'Add to grid ($count)';
  }

  @override
  String lmPasteApplied(int count) {
    return '$count houses added to the grid. Check, then save.';
  }

  @override
  String get lmPasteNoMonths => 'no owed months';

  @override
  String lmLineMatched(String house) {
    return 'Matched: $house';
  }

  @override
  String get lmLineAmbiguous => 'Unclear, choose the house';

  @override
  String get lmLineUnmatched => 'Unknown house';

  @override
  String get lmLineNoMonths => 'No owed months';

  @override
  String lmLineRejected(String months) {
    return 'Not old arrears (already in the app): $months';
  }

  @override
  String lmLineUnknown(String words) {
    return 'Unknown words: $words';
  }

  @override
  String get lmChooseHouse => 'Choose house';

  @override
  String get lmSkip => 'Skip this line';

  @override
  String get lmLockSection => 'Lock initial data';

  @override
  String get lmLockHint =>
      'After locking, corrections to old arrears need a second officer\'s approval.';

  @override
  String get lmLockedHint =>
      'Initial data is locked. Correct it from the house details.';

  @override
  String get lmLockedPill => 'Locked';

  @override
  String get lmLockAction => 'Lock initial data';

  @override
  String get lmLockTitle => 'Lock the initial data now?';

  @override
  String get lmLockBody =>
      'The start month can no longer change, residents\' dispute window closes, and later corrections need a second officer.';

  @override
  String get lmLocked => 'Initial data locked.';

  @override
  String lmLockBlocked(int count) {
    return '$count resident disputes still need an answer.';
  }

  @override
  String get lmSaveFirst => 'Save or discard the grid changes first.';

  @override
  String get lmDisputeTitle => 'Initial data disputes';

  @override
  String get lmDisputeSubtitle =>
      'Approving marks the month as paid before the app, without adding to cash.';

  @override
  String get lmDisputeEmpty => 'No disputes waiting.';

  @override
  String lmDisputeLine(String house, String month, String amount) {
    return 'House $house · $month · $amount';
  }

  @override
  String get lmDisputeOwnHouse =>
      'Your own house: ask another officer to decide.';

  @override
  String get lmApproveExempt => 'Approve (exempt)';

  @override
  String get lmReject => 'Reject';

  @override
  String get lmRejectTitle => 'Reject dispute';

  @override
  String get lmRejectReason => 'Reason for rejecting';

  @override
  String get lmDisputeApproved =>
      'Dispute approved. The month is now paid before the app.';

  @override
  String get lmDisputeRejected =>
      'Dispute rejected. The resident gets the reason.';

  @override
  String get lmHistoryTitle => 'History & old arrears';

  @override
  String get lmHistoryEmpty => 'No pre-app data for this house.';

  @override
  String get lmOpenMigration => 'Manage old arrears';

  @override
  String get lmExempt => 'Exempt';

  @override
  String get lmAdjust => 'Change amount';

  @override
  String get lmDelete => 'Delete';

  @override
  String lmExemptTitle(String month) {
    return 'Exempt $month?';
  }

  @override
  String lmAdjustTitle(String month) {
    return 'Change amount for $month';
  }

  @override
  String lmDeleteTitle(String month) {
    return 'Delete the record for $month?';
  }

  @override
  String get lmReasonLabel => 'Reason (required)';

  @override
  String get lmNeedsSecondOfficer =>
      'Initial data is locked: this change waits for a second officer\'s approval.';

  @override
  String get lmAdjustPending =>
      'Request sent. Waiting for a second officer\'s approval.';

  @override
  String get lmAdjustDone => 'Old arrears record updated.';

  @override
  String get lmBadgePreApp => 'Pre-app';

  @override
  String get lmBadgePrepaid => 'Paid before the app';

  @override
  String get lmBadgeLumpsum => 'Lump-sum arrears';

  @override
  String get lmBadgeExempt => 'Exempted';

  @override
  String lmExcelPreview(int houses, int months, int lumpsum, int prepaid) {
    return 'Old data in the file: $houses houses, $months owed months, $lumpsum lump sums, $prepaid prepaid months. Saved with the import.';
  }

  @override
  String lmExcelMoreIssues(int count) {
    return '…and $count more notes.';
  }

  @override
  String lmPriorArrearsBadge(int count) {
    return 'Owes $count earlier months';
  }

  @override
  String get lmRecapButton => 'Copy WA recap';

  @override
  String lmRecapTitle(String complex, String month) {
    return 'Dues recap $complex as of $month';
  }

  @override
  String get lmRecapAllPaid => 'Every house has paid. Thank you 🙏';

  @override
  String get lmRecapCopied =>
      'Recap copied. Paste it in the residents\' WhatsApp group.';

  @override
  String lmPriorArrearsVerify(int count) {
    return 'Still owes $count earlier months';
  }

  @override
  String get lmApprovalBadgeLegacy => 'Legacy arrears correction';

  @override
  String lmAllYearsTotal(String amount, int count) {
    return 'All arrears: $amount ($count mo)';
  }

  @override
  String lmPayArrears(int count) {
    return 'Pay arrears ($count mo)';
  }

  @override
  String get lmDisputeBtn => 'Already paid? Dispute';

  @override
  String lmDisputeDialogTitle(String month) {
    return 'Dispute bill for $month';
  }

  @override
  String get lmDisputeDialogBody =>
      'Tell us when and to whom you paid. The committee will check it against the old records.';

  @override
  String get lmDisputeReasonLabel => 'Details (required)';

  @override
  String get lmDisputeSend => 'Send dispute';

  @override
  String get lmDisputeSent => 'Dispute sent. The committee will review it.';

  @override
  String get lmDisputePending => 'Your dispute is being reviewed';

  @override
  String lmDisputeRejectedNote(String note) {
    return 'Previous dispute rejected: $note';
  }

  @override
  String homeArrearsTotalNote(int count) {
    return 'Total for $count months owed';
  }

  @override
  String lmHomePaidButPrior(String month, int count) {
    return '$month paid · $count earlier months still owed';
  }

  @override
  String get lmReviewBanner =>
      'The committee recorded old arrears for your house. Check them and dispute any you already paid.';

  @override
  String lmReviewBannerDeadline(String date) {
    return 'Dispute deadline: $date';
  }

  @override
  String get lmReviewBannerAction => 'Check records';

  @override
  String lmQuickPayLegacy(int count) {
    return 'Clear old arrears ($count mo)';
  }

  @override
  String lmQuickPayUntilNow(int count) {
    return 'Everything up to this month ($count mo)';
  }

  @override
  String lmSkipWarning(String months) {
    return 'Older arrears remain ($months). It is best to clear them first.';
  }

  @override
  String lmSplitInfo(int count) {
    return 'Up to 24 months per transfer. The remaining $count months can go in the next transfer.';
  }

  @override
  String get lmMatrixTab => 'Yearly Grid';

  @override
  String get lmMatrixAllBlocks => 'All blocks';

  @override
  String get lmMatrixSearch => 'Search house number';

  @override
  String get lmMatrixEmpty => 'No data for this year yet.';

  @override
  String get lmMatrixLoadFailed => 'Could not load the grid. Try again.';

  @override
  String get lmLegendPaid => 'Paid';

  @override
  String get lmLegendUnpaid => 'Unpaid';

  @override
  String get lmLegendPartial => 'Partly paid';

  @override
  String get lmLegendPending => 'Pending';

  @override
  String get lmLegendExempt => 'Exempt';

  @override
  String get lmLegendNone => 'Not billed yet';

  @override
  String get lmMatrixHint => 'Each house\'s dues status, without amounts.';

  @override
  String get lmPasteExample => 'B2 ❌ Aug Sep Oct Dec\nC1 ❌ Dec';

  @override
  String get lmMatrixThisMonth => 'This month';

  @override
  String get reqReject => 'Reject';

  @override
  String get reqApprove => 'Approve';

  @override
  String reqApprovePoints(int points) {
    return 'Approve +$points';
  }

  @override
  String reqViewPhotos(int count) {
    return 'View photos ($count)';
  }

  @override
  String get reqViewProof => 'View proof';

  @override
  String get reqKeepDeduction => 'Keep the deduction';

  @override
  String get reqAcceptDispute => 'Accept the dispute';

  @override
  String get reqRecheckProof => 'Check the proof again';

  @override
  String get reqAssignStandIn => 'Assign a stand-in';

  @override
  String get reqApproveCashAdvance => 'Approve cash advance';

  @override
  String reqCommitteeAnswer(String note) {
    return 'Committee\'s answer: $note';
  }

  @override
  String get paymentDisputeBtn => 'Dispute the rejection';

  @override
  String get paperLogbookBtn => 'Record from the paper logbook';

  @override
  String get showOlderRoundsBtn => 'Show earlier rounds';

  @override
  String get coordinatorRatingLabel => 'Coordinator rating';

  @override
  String get closeBookMonthLabel => 'Month to close';

  @override
  String get markPaidBtn => 'Record payment';

  @override
  String get securityComplaintCommitteeOnly =>
      'Security complaints are closed by the committee. Tell the committee the result.';

  @override
  String get moneyDuplicateTitle => 'The same entry already exists';

  @override
  String moneyDuplicateBody(
    String amount,
    String date,
    String description,
    String name,
  ) {
    return '$amount on $date was already recorded by $name: $description.\n\nRecord it again only if this is different money.';
  }

  @override
  String get moneyDuplicateConfirm => 'Record anyway';

  @override
  String get apTitle => 'Guard check-in point';

  @override
  String get apIntro =>
      'Guards can only start a shift at this point. You may leave it empty; once there is one point, the rule is mandatory right away.';

  @override
  String get apDemoOnly => 'Check-in points cannot be set in demo mode.';

  @override
  String get apOffline =>
      'Not connected to the server. Open again when you are online.';

  @override
  String get apDefaultName => 'Guard Post';

  @override
  String get apNameRequired =>
      'Enter a name first, for example Front Guard Post.';

  @override
  String get apNameTaken => 'This name is already used. Choose another.';

  @override
  String get apReadingLocation => 'Reading location...';

  @override
  String get apSaving => 'Saving...';

  @override
  String apSaved(String name) {
    return 'Point $name saved. It applies to the next check-in.';
  }

  @override
  String get apStateOff => 'Not set';

  @override
  String get apStateOn => 'Active and mandatory';

  @override
  String get apStateOffHint =>
      'Guards can start a shift without a location check.';

  @override
  String get apStateOnHint =>
      'Guards must be at one of these points when pressing Start shift.';

  @override
  String apWithin(int meters) {
    return 'Check-in within $meters m';
  }

  @override
  String apSavedBy(String name, String time) {
    return 'Saved by $name, $time';
  }

  @override
  String apYouInside(String distance) {
    return 'You are $distance from this point, within range';
  }

  @override
  String apYouOutside(String distance) {
    return 'You are $distance from this point, out of range';
  }

  @override
  String get apTestHere => 'Check the distance from where I am';

  @override
  String get apEdit => 'Edit';

  @override
  String get apDelete => 'Delete';

  @override
  String apDeleteTitle(String name) {
    return 'Delete point $name?';
  }

  @override
  String apDeleteBody(String name) {
    return 'Guards can no longer check in at $name. The other points stay mandatory.';
  }

  @override
  String apDeleted(String name) {
    return 'Point $name deleted.';
  }

  @override
  String get apTurnOffTitle => 'Turn off the check-in point rule?';

  @override
  String apTurnOffBody(String name) {
    return '$name is the last point. After deleting it, guards can start a shift without a location check. Other committee members are notified.';
  }

  @override
  String get apTurnOff => 'Turn off';

  @override
  String get apTurnedOff => 'The check-in point rule is off.';

  @override
  String get apUseCheckpointTitle => 'Use a patrol point\'s location?';

  @override
  String apUseCheckpointBody(String checkpoint, String name) {
    return 'The location of patrol point $checkpoint is used for check-in point $name.';
  }

  @override
  String get apUse => 'Use';

  @override
  String get apMaxPoints =>
      'There are already 5 points, the maximum. Delete one to add another.';

  @override
  String apEditHeading(String name) {
    return 'Edit $name';
  }

  @override
  String get apAddFirstHeading => 'Set the check-in point';

  @override
  String get apAddMoreHeading => 'Add another point';

  @override
  String get apNameLabel => 'Point name';

  @override
  String get apNameHint => 'For example Front Guard Post';

  @override
  String get apRadiusLabel => 'How close must the guard be?';

  @override
  String apRadiusChip(int meters) {
    return '$meters m';
  }

  @override
  String apRadiusRecommended(int meters) {
    return '$meters m (recommended)';
  }

  @override
  String get apRadiusHint =>
      'Phone GPS can be off by 5 to 30 m. Use 100 m if the post has a concrete roof or sits between tall buildings.';

  @override
  String get apSaveHere => 'Save my location as the check-in point';

  @override
  String get apSaveHereHint =>
      'Stand at the guard post, then press this button. Once saved, guards must check in at this point.';

  @override
  String get apSaveEdit => 'Save changes';

  @override
  String get apMoveHere => 'Move the point to my location';

  @override
  String get apCancelEdit => 'Cancel editing';

  @override
  String get apFromCheckpoint =>
      'Not at the post? Use the location of a saved patrol point:';

  @override
  String get apHistory => 'Check-in location history';

  @override
  String get apHistoryHint => 'Last 30 attempts, including rejected ones.';

  @override
  String get apHistoryEmpty => 'No check-in has been location-checked yet.';

  @override
  String get apLogOk => 'At the point';

  @override
  String get apLogPermit => 'With committee permission';

  @override
  String get apLogFake => 'Rejected: fake location';

  @override
  String get apLogOutside => 'Rejected: outside the point';

  @override
  String get apLogInaccurate => 'Rejected: GPS not precise';

  @override
  String get apLogOldApp => 'Rejected: old app version';

  @override
  String get apLogNoLocation => 'Location not available';

  @override
  String apLogDistance(String distance, String point) {
    return '$distance from $point';
  }

  @override
  String apLogPermitBy(String name, String reason) {
    return 'Allowed by $name. Reason: $reason';
  }

  @override
  String get apPermitCardTitle => 'Guard asks to check in outside the point';

  @override
  String get apPermitCardHint =>
      'Call to make sure the guard really is at the post. Permission lasts 30 minutes and works once.';

  @override
  String apPermitReason(String reason) {
    return 'Reason: $reason';
  }

  @override
  String get apPermitAllow => 'Allow once';

  @override
  String get apPermitOwn =>
      'This is your own request. Another committee member decides.';

  @override
  String apPermitApproved(String name) {
    return '$name may check in once.';
  }

  @override
  String apPermitRejected(String name) {
    return '$name\'s request was rejected.';
  }

  @override
  String get apGuardTitle => 'You must check in at this point';

  @override
  String apGuardPoint(String name, int meters) {
    return '$name, within $meters m';
  }

  @override
  String apGuardInside(String distance, String name) {
    return '$distance from $name, ready to check in';
  }

  @override
  String get apGuardApproximate =>
      'This phone only allows approximate location. Open the app settings, choose Permissions then Location, and turn on \"Use precise location\".';

  @override
  String get apGuardPermitOk => 'Permission granted. Press Start shift';

  @override
  String apGuardPermitOkUntil(String time) {
    return 'Allowed until $time. Press Start shift';
  }

  @override
  String get apGuardPermitWaiting =>
      'Waiting for the committee. This screen refreshes by itself.';

  @override
  String get apGuardPermitRefresh => 'Check now';

  @override
  String get apGuardPermitRejected => 'The earlier request was rejected.';

  @override
  String get apGuardPermitExpired => 'The earlier permission has expired.';

  @override
  String get apGuardCheck => 'Check my distance';

  @override
  String get apGuardCheckAgain => 'Check location again';

  @override
  String get apGuardOpenSettings => 'Open phone settings';

  @override
  String get apGuardAskPermit => 'Ask the committee';

  @override
  String get apGuardAskTitle => 'Ask permission to check in';

  @override
  String get apGuardAskBody =>
      'The committee sees your reason and your distance from the point. Permission is for this shift only.';

  @override
  String get apGuardAskReason => 'Reason, for example broken GPS';

  @override
  String get apGuardAskSend => 'Send to the committee';

  @override
  String get apStartShift => 'Start shift';

  @override
  String get apStartingShift => 'Checking location and check-in...';

  @override
  String get apGuardPermitAfterTry =>
      'If GPS keeps failing at the post, press Start shift first. The Ask the committee button then appears here.';

  @override
  String get selfiePickNameFirst =>
      'Choose your name first, then take the selfie.';

  @override
  String get selfieNoFace =>
      'No face is visible in the photo. Try again: face the camera, find some light, remove your mask.';

  @override
  String get selfieUseAnyway => 'Use this photo anyway';

  @override
  String get selfieUseAnywayHint =>
      'The committee will be asked to check this photo.';

  @override
  String get selfieFlaggedNote =>
      'The face could not be read. The committee will check this photo.';

  @override
  String clockWrongNote(String time) {
    return 'This phone\'s clock is wrong. Check-in still uses the server time: $time.';
  }

  @override
  String get selfieRecentTitle => 'Latest check-in selfies';

  @override
  String get selfieRecentHint =>
      'Tap a photo to enlarge it. The time below is the server time when the check-in was accepted.';

  @override
  String get apRulesTitle => 'Guard check-in rules';

  @override
  String get apRulesHint =>
      'If something goes wrong, turn one off so guards can still check in. Points and history are kept.';

  @override
  String get apRulePoint => 'Must be at a check-in point';

  @override
  String get apRulePointHint => 'Off: location is not checked at all.';

  @override
  String get apRuleSelfie => 'Check that selfies are genuine';

  @override
  String get apRuleSelfieHint =>
      'Off: a selfie is still required, without the face and old photo checks.';

  @override
  String apRuleOffTitle(String rule) {
    return 'Turn off \"$rule\"?';
  }

  @override
  String get apRuleOffBody =>
      'It applies to the next check-in right away. Other committee members are notified. Turn it back on once the problem is solved.';

  @override
  String apRuleTurnedOn(String rule) {
    return '\"$rule\" is on.';
  }

  @override
  String apRuleTurnedOff(String rule) {
    return '\"$rule\" is off.';
  }

  @override
  String get apStatePaused => 'Turned off';

  @override
  String get apStatePausedHint =>
      'Points are kept, but guards can start a shift without a location check.';

  @override
  String get termsTitle => 'Terms of use';

  @override
  String get termsIntro =>
      'Agree to these rules before you post. Other residents in your complex can see your posts.';

  @override
  String get termsRulePornography =>
      'No pornography, nudity or violence, including in photos.';

  @override
  String get termsRuleHate => 'No insults, threats, scams or hate speech.';

  @override
  String get termsRulePrivacy =>
      'Do not share other people\'s personal data without permission.';

  @override
  String get termsConsequence =>
      'The committee can reject photos, hide posts and restrict people who break the rules.';

  @override
  String get termsReadFull => 'Read the full terms';

  @override
  String get termsAccept => 'I agree';

  @override
  String get termsLinkCopied =>
      'The browser did not open. The terms link was copied.';

  @override
  String get photoAwaitingReview => 'Photo awaiting committee review';

  @override
  String get photoOwnPending =>
      'Your photo is awaiting committee review. Other residents cannot see it yet.';

  @override
  String get photoOwnRejected =>
      'The committee rejected the photo, so it is not shown. The complaint is still being handled.';

  @override
  String get complaintHiddenNote =>
      'This complaint is not shown to other residents. The committee can still see it.';

  @override
  String get complaintPhotoFormNote =>
      'Other residents see the photo only after the committee reviews it. Pornographic or violent photos are not allowed.';

  @override
  String get photoReviewHint =>
      'Other residents cannot see this photo yet. Check it first.';

  @override
  String photoReviewFilter(int count) {
    return 'Photos to review ($count)';
  }

  @override
  String get photoApproveBtn => 'Show photo';

  @override
  String get photoRejectBtn => 'Reject photo';

  @override
  String get photoRejectBody =>
      'The photo is removed from the complaint and cannot be restored. The complaint stays, and the sender is notified.';

  @override
  String get photoShown => 'Residents can now see the photo.';

  @override
  String get photoRejected => 'Photo rejected. The complaint stays.';

  @override
  String get reportOrBlock => 'Report or block';

  @override
  String get reportComplaintContent => 'Report this complaint';

  @override
  String get reportAuthor => 'Report the sender';

  @override
  String get reportAnnouncement => 'Report announcement';

  @override
  String get reportDialogIntro =>
      'Pick a reason. The committee will review it, and your name is not shown to them.';

  @override
  String get reportReasonPornography => 'Pornography';

  @override
  String get reportReasonViolence => 'Violence';

  @override
  String get reportReasonHate => 'Insults or hate';

  @override
  String get reportReasonScam => 'Scam';

  @override
  String get reportReasonPersonalData => 'Personal data';

  @override
  String get reportReasonOther => 'Other';

  @override
  String get reportNoteLabel => 'Details (optional)';

  @override
  String get reportSend => 'Send report';

  @override
  String get reportSent => 'Report sent to the committee. Thank you.';

  @override
  String get blockAuthor => 'Block the sender';

  @override
  String blockAuthorBody(String house) {
    return 'You will no longer see complaints from $house. The sender is not told, and you can unblock them in Profile.';
  }

  @override
  String get blockConfirm => 'Block';

  @override
  String get blockDone => 'Sender blocked.';

  @override
  String get blockedUsersTitle => 'Blocked residents';

  @override
  String get blockedUsersEmpty => 'You have not blocked anyone.';

  @override
  String get unblock => 'Unblock';

  @override
  String reportsPanelTitle(int count) {
    return 'Reported posts ($count)';
  }

  @override
  String get reportsLoadFailed => 'Reports could not be loaded.';

  @override
  String get reportedComplaint => 'Complaint';

  @override
  String get reportedAuthor => 'Complaint sender';

  @override
  String get reportedAnnouncement => 'Announcement';

  @override
  String reportNoteFromResident(String note) {
    return 'Reporter\'s note: $note';
  }

  @override
  String get reportHideComplaint => 'Hide complaint';

  @override
  String get reportHideComplaintBody =>
      'Other residents will no longer see the complaint. The committee, guards and sender still can, and the sender is notified.';

  @override
  String get reportRestrictAuthor => 'Restrict sender';

  @override
  String get reportRestrictAuthorBody =>
      'All named complaints from this sender are hidden from other residents, including new ones for 30 days. The committee still receives them, and the sender is notified.';

  @override
  String get reportDeleteAnnouncement => 'Delete announcement';

  @override
  String get reportDeleteAnnouncementBody =>
      'The announcement is deleted for everyone and cannot be restored. Its author is notified.';

  @override
  String get reportDismiss => 'Dismiss report';

  @override
  String get reportDecided => 'Report handled.';

  @override
  String get complaintRestoreBtn => 'Show to residents again';

  @override
  String get complaintRestored =>
      'Residents can see the complaint again. The sender\'s restriction is lifted.';

  @override
  String get announcementHomeTitle => 'Announcements';

  @override
  String get announcementSeeAll => 'See all';

  @override
  String announcementMoreUnread(int count) {
    return '$count more unread';
  }

  @override
  String get announcementImportant => 'Important';

  @override
  String get announcementAudienceAll => 'All residents';

  @override
  String announcementAudienceBlocks(String blocks) {
    return 'Block $blocks';
  }

  @override
  String get announcementRecipients => 'Recipients';

  @override
  String get announcementAddTime => 'Add event time';

  @override
  String get announcementRemoveTime => 'Remove event time';

  @override
  String get announcementTimeHint =>
      'Only for events. Once the time has passed, the announcement leaves the residents’ home screen.';

  @override
  String get announcementEventPassed => 'Over';

  @override
  String announcementPublishedTo(String audience) {
    return 'Announcement published. Recipients: $audience.';
  }

  @override
  String get announcementEditTitle => 'Edit announcement';

  @override
  String get announcementNotifyAgain => 'Notify residents again';

  @override
  String get announcementNotifyAgainHint =>
      'The announcement is marked New again and residents get another notification. Leave it off for small fixes.';

  @override
  String get announcementEdited => 'Changes saved.';

  @override
  String get announcementEditedNotified =>
      'Changes saved and residents were notified again.';

  @override
  String get announcementEditedNoPush =>
      'Changes saved, but no notification was sent because there were already 5 announcements today or the event is over.';

  @override
  String get announcementEditNeedsApproval =>
      'The text contains a link or number. Residents see this change after another committee member approves it.';

  @override
  String announcementDeleteBody(String title) {
    return '\"$title\" disappears from every resident’s home screen and cannot be restored.';
  }

  @override
  String get announcementDeleted => 'Announcement deleted.';

  @override
  String get valFillHouseNumber => 'Enter house number';

  @override
  String get regMemberQuestion => 'Your role in this house';

  @override
  String get regOccupantQuestion => 'Who lives in this house?';

  @override
  String get regOccupantOwner => 'Owner/family';

  @override
  String get regOccupantTenant => 'A tenant';

  @override
  String get regPushPrompt =>
      'Turn on notifications so this phone tells you as soon as the committee accepts or rejects your registration.';

  @override
  String get regPushActive =>
      'Notifications are on. This phone is told as soon as the committee decides.';

  @override
  String get cjSection => 'Report journey';

  @override
  String get cjReported => 'Reported';

  @override
  String get cjHandled => 'In progress';

  @override
  String get cjUpdate => 'Update';

  @override
  String get cjDone => 'Solved';

  @override
  String get cjRejected => 'Rejected';

  @override
  String get cjReopened => 'Reopened';

  @override
  String get cjNextHandled => 'Waiting for the committee to assign someone.';

  @override
  String get cjNextDone => 'A photo of the result will appear here.';

  @override
  String get cjUnderMinute => 'under a minute';

  @override
  String cjBy(String name) {
    return 'by $name';
  }

  @override
  String cjGuard(String name) {
    return 'Assigned to: $name';
  }

  @override
  String cjDoneIn(String duration) {
    return 'Solved in $duration';
  }

  @override
  String cjClosedAfter(String duration) {
    return 'Closed after $duration';
  }

  @override
  String cjRunningFor(String duration) {
    return 'Open for $duration';
  }

  @override
  String cjLater(String duration) {
    return '$duration later';
  }

  @override
  String cjMinutes(int count) {
    return '$count min';
  }

  @override
  String cjHours(int count) {
    return '$count hr';
  }

  @override
  String cjDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '$count day',
    );
    return '$_temp0';
  }

  @override
  String gdExpected(String name) {
    return 'Should be $name';
  }

  @override
  String get gdCallCoordinator => 'Call coordinator';

  @override
  String get gdPrevious => 'Before';

  @override
  String get gdNext => 'Next';

  @override
  String hoursInZone(String zone) {
    return 'Times in $zone';
  }

  @override
  String get sosHomeActiveTitle => 'Your emergency call is still active';

  @override
  String get sosHomeActiveHint => 'See its status or cancel it';

  @override
  String get sosHomeFailedTitle => 'Your emergency call was not sent';

  @override
  String get sosHomeFailedHint => 'Open to phone the guards';

  @override
  String get sosClosedBadge => 'Closed';

  @override
  String get sosClosedHint =>
      'Still need help? Call below, or hold the SOS button on Home again.';

  @override
  String get duesNotIssuedShort => 'Not issued yet';

  @override
  String get duesNotIssuedNote =>
      'The committee has not issued this month\'s bill.';

  @override
  String get duesExemptShort => 'No dues';

  @override
  String get duesExemptNote => 'Your house does not pay dues this month.';

  @override
  String get clWaiting => 'Waiting';

  @override
  String clWaitingFor(String duration) {
    return 'Waiting to be handled for $duration';
  }

  @override
  String clWorkingFor(String duration) {
    return 'In progress for $duration';
  }

  @override
  String get clBefore => 'Before';

  @override
  String get clAfter => 'After';

  @override
  String billsYearProgress(int paid, int total) {
    return '$paid of $total months paid';
  }

  @override
  String get billsYearNone => 'No bills issued yet';

  @override
  String billsNoArrears(int count) {
    return 'Nothing overdue. You can pay the next $count months in advance.';
  }

  @override
  String billsOpenOne(String month, String amount) {
    return 'Still due for $month: $amount';
  }

  @override
  String billsOpenMany(int count, String amount) {
    return 'Still due for $count months: $amount';
  }

  @override
  String get billsAdvance => 'Can pay in advance';

  @override
  String get billsNoBill => 'No bill';

  @override
  String get billsNoBillNote => 'Your house has no bill for this month.';

  @override
  String get billsTotal => 'Total bill';

  @override
  String get billsTotalPaid => 'Total paid';

  @override
  String billsCredit(String amount) {
    return 'Credit $amount';
  }
}

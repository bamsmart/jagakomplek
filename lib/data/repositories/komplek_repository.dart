import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/config/complex_config.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/clock_integrity.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/patrol_qr_code.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/core/utils/server_clock.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/pin_auth_service.dart';
import 'package:jaga_komplek/domain/engines/billing_engine.dart';
import 'package:jaga_komplek/domain/engines/finance_and_payroll_engine.dart';
import 'package:jaga_komplek/domain/engines/payment_proof_checks.dart';
import 'package:jaga_komplek/domain/engines/schedule_and_patrol_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/content_safety.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/legacy_migration_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

part 'komplek_repository_legacy.dart';
part 'komplek_repository_onboarding.dart';

/// Single source of truth for the active complex, exposing reactive state and
/// strict domain-validated mutations.
class KomplekRepository extends ChangeNotifier {
  KomplekRepository({
    required ComplexConfig config,
    required this.billingEngine,
    required this.scheduleEngine,
    required this.financeEngine,
    required this.pinAuthService,
    required this.syncQueue,
    this.mediaOcrService = const PlatformMediaOcrService(),
    this.locationService = const GeolocatorLocationService(),
    required UserAccount currentUser,
    required List<UserAccount> demoAccounts,
    required List<House> houses,
    required List<BankAccount> bankAccounts,
    required List<FeeComponent> feeComponents,
    required List<BillItem> bills,
    required List<PaymentSubmission> payments,
    required List<BankMutationEntry> bankMutations,
    required List<GuardProfile> guards,
    required List<ShiftConfig> shiftConfigs,
    required List<ShiftAssignment> shiftAssignments,
    required List<ShiftAttendance> attendances,
    required List<ShiftOffer> shiftOffers,
    required List<Checkpoint> checkpoints,
    required List<PatrolRound> patrolRounds,
    required List<ExtraActivitySubmission> extraActivities,
    required List<PointLedgerEntry> pointLedger,
    required List<GuardMonthlyRatingSummary> guardRatings,
    required List<TransactionEntry> transactions,
    required List<Complaint> complaints,
    required List<Announcement> announcements,
    required List<ComplexLink> links,
    required List<GuestVisit> guestVisits,
    required List<PackageItem> packages,
    required List<LogbookEntry> logbookEntries,
    required List<AuditLogEntry> auditLogs,
    List<ResidentRegistrationRequest> registrationRequests =
        const <ResidentRegistrationRequest>[],
    List<VehicleInfo> vehicles = const <VehicleInfo>[],
    List<PaymentDispute> paymentDisputes = const <PaymentDispute>[],
    List<PublishedFinancialReport> publishedReports =
        const <PublishedFinancialReport>[],
    List<PatrolDispute> patrolDisputes = const <PatrolDispute>[],
    List<EntrustedHouseEntry> entrustedHouses = const <EntrustedHouseEntry>[],
    List<CashAdvance> cashAdvances = const <CashAdvance>[],
    Set<String> paidPayslipKeys = const <String>{},
    Map<String, Payslip> recordedPayslips = const <String, Payslip>{},
    Set<String> lockedRatingMonths = const <String>{},
    Map<String, DateTime> ratedHouseMonthAt = const <String, DateTime>{},
    List<AppFeedbackItem> feedbackItems = const <AppFeedbackItem>[],
    List<AccountReconciliation> reconciliations =
        const <AccountReconciliation>[],
    this.activeEmergencyAlert,
    DateTime Function()? clock,
    this.isDemoMode = false,
    String joinCode = 'MELATI',
    bool isGuardPostDevice = true,
    List<ComplexInvite> invites = const <ComplexInvite>[],
    ComplexReadiness? serverReadiness,
  }) : _clock = clock ?? ServerClock.nowWib,
       _serverReadiness = serverReadiness,
       _config = config,
       _currentUser = currentUser,
       _demoAccounts = demoAccounts,
       _houses = houses,
       _bankAccounts = bankAccounts,
       _feeComponents = feeComponents,
       _billStore = bills,
       _payments = payments,
       _bankMutations = bankMutations,
       _guards = guards,
       _shiftConfigs = List<ShiftConfig>.of(shiftConfigs),
       _shiftAssignments = shiftAssignments,
       _attendances = attendances,
       _shiftOffers = shiftOffers,
       _checkpoints = checkpoints,
       _patrolRounds = patrolRounds,
       _extraActivities = extraActivities,
       _pointLedger = pointLedger,
       _guardRatings = guardRatings,
       _transactions = transactions,
       _complaints = complaints,
       _announcements = announcements,
       _links = List<ComplexLink>.of(links),
       _guestVisits = guestVisits,
       _packages = packages,
       _logbookEntries = logbookEntries,
       _auditLogs = auditLogs,
       _registrationRequests = List<ResidentRegistrationRequest>.from(
         registrationRequests,
       ),
       _vehicles = List<VehicleInfo>.from(vehicles),
       _paymentDisputes = List<PaymentDispute>.from(paymentDisputes),
       _publishedReports = List<PublishedFinancialReport>.from(
         publishedReports,
       ),
       _patrolDisputes = List<PatrolDispute>.from(patrolDisputes),
       _entrustedHouses = List<EntrustedHouseEntry>.from(entrustedHouses),
       _cashAdvances = List<CashAdvance>.from(cashAdvances),
       _paidPayslipKeys = Set<String>.from(paidPayslipKeys),
       _recordedPayslips = Map<String, Payslip>.of(recordedPayslips),
       _lockedRatingMonths = Set<String>.from(lockedRatingMonths),
       _ratedHouseMonthAt = Map<String, DateTime>.from(ratedHouseMonthAt),
       _ratedHouseMonthKeys = Set<String>.from(ratedHouseMonthAt.keys),
       _feedbackItems = List<AppFeedbackItem>.from(feedbackItems),
       _reconciliations = List<AccountReconciliation>.from(reconciliations),
       _joinCode = joinCode,
       _isGuardPostDevice = isGuardPostDevice,
       _invites = List<ComplexInvite>.from(invites);

  /// A brand-new, empty complex created from the phone in under two minutes:
  /// only a name and the monthly dues are needed. The founder becomes Ketua.
  /// Houses appear as residents register; the rest is on "Kesiapan komplek".
  factory KomplekRepository.createNewComplex({
    required String complexName,
    required String founderName,
    String founderEmail = '',
    String founderPhone = '',
    int securityFeeIdr = 100000,
    int cleaningFeeIdr = 100000,
    String? founderBlock,
    String? founderNumber,
    bool founderHouseRented = false,
    DeviceMediaOcrService mediaOcrService = const PlatformMediaOcrService(),
    DeviceLocationService locationService = const GeolocatorLocationService(),
    DateTime Function()? clock,
    OfflineQueueStorage? offlineQueueStorage,
    bool isDemoMode = true,
    String? complexId,
    String? joinCode,
    String? founderUserId,
  }) => _buildNewComplex(
    complexName: complexName,
    founderName: founderName,
    founderEmail: founderEmail,
    founderPhone: founderPhone,
    securityFeeIdr: securityFeeIdr,
    cleaningFeeIdr: cleaningFeeIdr,
    founderBlock: founderBlock,
    founderNumber: founderNumber,
    founderHouseRented: founderHouseRented,
    mediaOcrService: mediaOcrService,
    locationService: locationService,
    clock: clock,
    offlineQueueStorage: offlineQueueStorage,
    isDemoMode: isDemoMode,
    complexIdOverride: complexId,
    joinCodeOverride: joinCode,
    founderUserIdOverride: founderUserId,
  );

  /// Creates realistic pilot dataset matching `docs/rancangan` & `.dc.html` screens:
  /// 40 houses (`A-01..C-13`), 3 gangs, 3 permanent + 1 reserve guards, 32 paid /
  /// 3 pending / 5 unpaid houses in Dec 2026, Rp12.450.000 complex cash.
  factory KomplekRepository.createPilotDemo({
    DeviceMediaOcrService mediaOcrService = const PlatformMediaOcrService(),
    DeviceLocationService locationService = const GeolocatorLocationService(),
    DateTime Function()? clock,
    OfflineQueueStorage? offlineQueueStorage,
    bool isDemoMode = true,
  }) {
    const complexId = '11111111-1111-1111-1111-111111111111';
    const config = ComplexConfig(
      complexId: complexId,
      complexName: 'Komplek Melati Asri',
      featureFlags: FeatureFlags(bukuTamu: true),
    );
    const billingEngine = BillingEngine();
    const scheduleEngine = ScheduleAndPatrolEngine();
    const financeEngine = FinanceAndPayrollEngine();
    final pinAuth = PinAuthService()
      ..registerGuardPin(guardId: 'guard_joko', initialPin: '123456')
      ..registerGuardPin(guardId: 'guard_darto', initialPin: '123456')
      ..registerGuardPin(guardId: 'guard_slamet', initialPin: '123456')
      ..registerGuardPin(guardId: 'guard_andi', initialPin: '123456');

    final syncQueue = OfflineSyncQueue(storage: offlineQueueStorage);

    final users = <UserAccount>[
      const UserAccount(
        id: 'user_budi',
        complexId: complexId,
        fullName: 'Keluarga Budi',
        phone: '081200000012',
        email: 'budi@gmail.com',
        primaryRole: AppRole.warga,
        houseIds: <String>['house_A12'],
      ),
      const UserAccount(
        id: 'user_rina',
        complexId: complexId,
        fullName: 'Rina Wulandari',
        phone: '081200000002',
        email: 'rina@gmail.com',
        primaryRole: AppRole.warga,
        houseIds: <String>['house_B01'],
        committeePositions: <CommitteePosition>[CommitteePosition.bendahara],
      ),
      const UserAccount(
        id: 'user_hendra',
        complexId: complexId,
        fullName: 'Hendra Saputra',
        phone: '081200000001',
        email: 'hendra@gmail.com',
        primaryRole: AppRole.warga,
        houseIds: <String>['house_A01'],
        committeePositions: <CommitteePosition>[CommitteePosition.ketua],
      ),
      const UserAccount(
        id: 'user_yusuf',
        complexId: complexId,
        fullName: 'Yusuf Pratama',
        phone: '081200000003',
        email: 'yusuf@gmail.com',
        primaryRole: AppRole.warga,
        houseIds: <String>['house_A04'],
        committeePositions: <CommitteePosition>[
          CommitteePosition.koordinatorKeamanan,
        ],
      ),
      const UserAccount(
        id: 'user_pemeriksa',
        complexId: complexId,
        fullName: 'Pak Bambang (Pemeriksa Kas)',
        phone: '081200000009',
        email: 'bambang.auditor@gmail.com',
        primaryRole: AppRole.warga,
        houseIds: <String>['house_C03'],
        committeePositions: <CommitteePosition>[CommitteePosition.pemeriksaKas],
      ),
      const UserAccount(
        id: 'user_darto',
        complexId: complexId,
        fullName: 'Pak Darto',
        phone: '081200001112',
        primaryRole: AppRole.satpam,
      ),
    ];

    // Generate 40 houses matching W11-Status-semua-rumah.dc.html
    final houses = <House>[];
    for (var i = 1; i <= 40; i++) {
      final String block;
      final String numStr;
      final String gang;
      if (i <= 14) {
        block = 'A';
        numStr = i.toString().padLeft(2, '0');
        gang = 'Gang Melati';
      } else if (i <= 27) {
        block = 'B';
        numStr = (i - 14).toString().padLeft(2, '0');
        gang = 'Gang Mawar';
      } else {
        block = 'C';
        numStr = (i - 27).toString().padLeft(2, '0');
        gang = 'Gang Kenanga';
      }
      final label = '$block-$numStr';
      houses.add(
        House(
          id: 'house_$block$numStr',
          complexId: complexId,
          block: block,
          number: numStr,
          gang: gang,
          uniqueCode: i,
          status: label == 'C-06'
              ? HouseStatus.vacant
              : label == 'B-08'
              ? HouseStatus.rented
              : HouseStatus.occupied,
          residentNames: label == 'A-12'
              ? const <String>['Budi Santoso', 'Sari Santoso']
              : label == 'B-08'
              ? const <String>['Pak Rahmat (Pemilik)', 'Mas Andi (Penyewa)']
              : <String>['Warga $label'],
          isRegisteredInApp: label != 'B-05' && label != 'A-03',
          daysSinceLastOpen: label == 'C-09' ? 34 : 1,
          leaseEndDateWib: label == 'B-08'
              ? WibDateTime.wib(2027, 6, 30)
              : null,
        ),
      );
    }

    final bankAccounts = <BankAccount>[
      const BankAccount(
        id: 'acc_bca_rina',
        complexId: complexId,
        holderUserId: 'user_rina',
        bankName: 'BCA',
        accountNumberMasked: '0123454821',
        holderName: 'Rina Wulandari',
        holderRoleLabel: 'Bendahara',
        balanceIdr: 7200000,
      ),
      const BankAccount(
        id: 'acc_mandiri_hendra',
        complexId: complexId,
        holderUserId: 'user_hendra',
        bankName: 'Mandiri',
        accountNumberMasked: '1370007730',
        holderName: 'Hendra Saputra',
        holderRoleLabel: 'Ketua',
        balanceIdr: 4850000,
      ),
      const BankAccount(
        id: 'acc_kas_tunai',
        complexId: complexId,
        holderUserId: 'user_rina',
        bankName: 'Kas tunai',
        accountNumberMasked: 'Tunai',
        holderName: 'Rina Wulandari',
        holderRoleLabel: 'Bendahara',
        balanceIdr: 400000,
        isCashRegister: true,
      ),
    ];

    final feeComponents = <FeeComponent>[
      const FeeComponent(
        id: 'comp_keamanan',
        complexId: complexId,
        name: 'Keamanan',
        isRoutine: true,
        isSecurityComponent: true,
        billableStatuses: <HouseStatus>{
          HouseStatus.occupied,
          HouseStatus.rented,
        },
        rates: <FeeRate>[
          FeeRate(
            id: 'rate_sec_2026',
            componentId: 'comp_keamanan',
            amountIdr: 100000,
            effectiveMonth: BillingMonth(2026, 1),
          ),
        ],
      ),
      const FeeComponent(
        id: 'comp_kebersihan',
        complexId: complexId,
        name: 'Kebersihan',
        isRoutine: true,
        billableStatuses: <HouseStatus>{
          HouseStatus.occupied,
          HouseStatus.rented,
        },
        rates: <FeeRate>[
          FeeRate(
            id: 'rate_clean_2026',
            componentId: 'comp_kebersihan',
            amountIdr: 100000,
            effectiveMonth: BillingMonth(2026, 1),
          ),
        ],
      ),
      const FeeComponent(
        id: 'comp_cctv',
        complexId: complexId,
        name: 'CCTV gerbang',
        isRoutine: false,
        startMonth: BillingMonth(2026, 5),
        installmentMonths: 6,
        billableStatuses: <HouseStatus>{
          HouseStatus.occupied,
          HouseStatus.rented,
        },
        rates: <FeeRate>[
          FeeRate(
            id: 'rate_cctv_2026',
            componentId: 'comp_cctv',
            amountIdr: 50000,
            effectiveMonth: BillingMonth(2026, 5),
          ),
        ],
      ),
    ];

    // Generate 2026 bills & first 5 months of 2027 so cross-year payment works
    var bills = <BillItem>[];
    for (var m = 1; m <= 12; m++) {
      bills = billingEngine.generateBillsForMonth(
        houses: houses,
        components: feeComponents,
        month: BillingMonth(2026, m),
        existingBills: bills,
      );
    }
    for (var m = 1; m <= 5; m++) {
      bills = billingEngine.generateBillsForMonth(
        houses: houses,
        components: feeComponents,
        month: BillingMonth(2027, m),
        existingBills: bills,
      );
    }

    // Mark Jan-Nov 2026 paid for all houses; in Dec 2026 match W11 screen:
    // Pending: A-07, B-03, C-13; Unpaid: A-12, B-05, B-11, C-02, C-09; Rest paid (32).
    const pendingLabels = <String>{'A-07', 'B-03', 'C-13'};
    const unpaidLabels = <String>{'A-12', 'B-05', 'B-11', 'C-02', 'C-09'};
    final labelByHouseId = <String, String>{
      for (final h in houses) h.id: h.displayLabel,
    };

    bills = bills.map((bill) {
      if (bill.month.year == 2026 && bill.month.month < 12) {
        return bill.copyWith(
          paidAmountIdr: bill.amountIdr,
          status: BillStatus.paid,
        );
      }
      if (bill.month == const BillingMonth(2026, 12)) {
        final label = labelByHouseId[bill.houseId];
        if (pendingLabels.contains(label)) {
          return bill.copyWith(status: BillStatus.pendingVerification);
        }
        if (unpaidLabels.contains(label)) {
          return bill;
        }
        return bill.copyWith(
          paidAmountIdr: bill.amountIdr,
          status: BillStatus.paid,
        );
      }
      return bill;
    }).toList();

    // ML-12: komplek ini sudah berjalan sebelum aplikasi (mulai Jan 2026).
    // Catatan grup WA lama: C-09 masih menunggak Agu, Sep, dan Nov 2025
    // (bolong-bolong, Okt sudah dibayar tunai ke bendahara lama).
    bills.addAll(<BillItem>[
      for (final m in const <int>[8, 9, 11])
        BillItem(
          id: 'bill_legacy_house_C09_2025-${m.toString().padLeft(2, '0')}',
          complexId: complexId,
          houseId: 'house_C09',
          month: BillingMonth(2025, m),
          componentId: '',
          label: 'IPL pra-aplikasi',
          amountIdr: 150000,
          origin: BillOrigin.legacyArrears,
          legacyNote: 'Dari rekap grup WA bendahara lama',
          createdBy: 'user_rina',
        ),
    ]);

    final payments = <PaymentSubmission>[
      PaymentSubmission(
        id: 'pay_a07_des',
        complexId: complexId,
        houseId: 'house_A07',
        houseLabel: 'A-07',
        submittedByUserId: 'user_yono',
        submittedByName: 'Pak Yono',
        bankAccountId: 'acc_bca_rina',
        months: const <BillingMonth>[BillingMonth(2026, 12)],
        baseAmountIdr: 200000,
        uniqueCodeIdr: 7,
        totalTransferIdr: 200007,
        submittedAtWib: WibDateTime.wib(2026, 12, 7, 12, 41),
        bankReference: '7710023',
        ocrAmountIdr: 200007,
        ocrDateText: '7 Des 2026',
        ocrStatusLabel: 'Berhasil',
        mutationMatched: true,
      ),
      PaymentSubmission(
        id: 'pay_b03_des',
        complexId: complexId,
        houseId: 'house_B03',
        houseLabel: 'B-03',
        submittedByUserId: 'user_b03',
        submittedByName: 'Ibu Dewi',
        bankAccountId: 'acc_bca_rina',
        months: const <BillingMonth>[
          BillingMonth(2026, 12),
          BillingMonth(2027, 1),
          BillingMonth(2027, 2),
        ],
        baseAmountIdr: 600000,
        uniqueCodeIdr: 3,
        totalTransferIdr: 600003,
        submittedAtWib: WibDateTime.wib(2026, 12, 7, 10, 15),
        bankReference: '8821904',
        ocrAmountIdr: 600003,
        ocrDateText: '7 Des 2026',
        ocrStatusLabel: 'Berhasil',
        mutationMatched: true,
      ),
      PaymentSubmission(
        id: 'pay_c15_des',
        complexId: complexId,
        houseId: 'house_C13',
        houseLabel: 'C-13',
        submittedByUserId: 'user_c13',
        submittedByName: 'Pak Arif',
        bankAccountId: 'acc_bca_rina',
        months: const <BillingMonth>[BillingMonth(2026, 12)],
        baseAmountIdr: 200000,
        uniqueCodeIdr: 0,
        totalTransferIdr: 200000,
        submittedAtWib: WibDateTime.wib(2026, 12, 7, 9, 5),
        ocrAmountIdr: 200000,
        ocrDateText: '7 Des 2026',
        ocrStatusLabel: 'Berhasil',
        isFlaggedSuspicious: true,
        suspiciousReason: 'Tanpa kode unik · cek manual',
      ),
      PaymentSubmission(
        id: 'pay_a12_nov',
        complexId: complexId,
        houseId: 'house_A12',
        houseLabel: 'A-12',
        submittedByUserId: 'user_budi',
        submittedByName: 'Keluarga Budi',
        bankAccountId: 'acc_bca_rina',
        months: const <BillingMonth>[BillingMonth(2026, 11)],
        baseAmountIdr: 200000,
        uniqueCodeIdr: 12,
        totalTransferIdr: 200012,
        submittedAtWib: WibDateTime.wib(2026, 11, 5, 9, 12),
        bankReference: '6619201',
        ocrAmountIdr: 200012,
        ocrDateText: '5 Nov 2026',
        ocrStatusLabel: 'Berhasil',
        mutationMatched: true,
        status: PaymentStatus.approved,
        verifiedByUserId: 'user_rina',
        verifiedByName: 'Rina Wulandari',
        verifiedAtWib: WibDateTime.wib(2026, 11, 5, 11, 40),
        receiptNumber: 'KWT-202611-A-12',
      ),
    ];

    final bankMutations = <BankMutationEntry>[
      BankMutationEntry(
        id: 'mut_1',
        bankAccountId: 'acc_bca_rina',
        amountIdr: 200007,
        mutationDateWib: WibDateTime.wib(2026, 12, 7, 12, 39),
        description: 'TRSF E-BANKING CR 07/12 YONO 200007',
        matchedPaymentId: 'pay_a07_des',
      ),
      BankMutationEntry(
        id: 'mut_2',
        bankAccountId: 'acc_bca_rina',
        amountIdr: 600003,
        mutationDateWib: WibDateTime.wib(2026, 12, 7, 10, 11),
        description: 'TRSF E-BANKING CR 07/12 DEWI 600003',
        matchedPaymentId: 'pay_b03_des',
      ),
    ];

    final guards = <GuardProfile>[
      GuardProfile(
        id: 'guard_joko',
        complexId: complexId,
        userId: 'user_joko',
        fullName: 'Pak Joko',
        initials: 'JK',
        phone: '081200001111',
        guardType: GuardType.permanent,
        phoneMode: GuardPhoneMode.postShared,
        baseSalaryIdr: 2600000,
        reserveShiftRateIdr: 100000,
        joinDateWib: WibDateTime.wib(2025, 1, 1),
      ),
      GuardProfile(
        id: 'guard_darto',
        complexId: complexId,
        userId: 'user_darto',
        fullName: 'Pak Darto',
        initials: 'DS',
        phone: '081200001111',
        guardType: GuardType.permanent,
        phoneMode: GuardPhoneMode.postShared,
        baseSalaryIdr: 2600000,
        reserveShiftRateIdr: 100000,
        joinDateWib: WibDateTime.wib(2025, 3, 1),
      ),
      GuardProfile(
        id: 'guard_slamet',
        complexId: complexId,
        userId: 'user_slamet',
        fullName: 'Pak Slamet',
        initials: 'SL',
        phone: '081200001111',
        guardType: GuardType.permanent,
        phoneMode: GuardPhoneMode.postShared,
        baseSalaryIdr: 2600000,
        reserveShiftRateIdr: 100000,
        joinDateWib: WibDateTime.wib(2025, 6, 1),
      ),
      GuardProfile(
        id: 'guard_andi',
        complexId: complexId,
        userId: 'user_andi',
        fullName: 'Pak Andi',
        initials: 'AN',
        phone: '081200001199',
        guardType: GuardType.reserve,
        phoneMode: GuardPhoneMode.personal,
        baseSalaryIdr: 0,
        reserveShiftRateIdr: 100000,
        joinDateWib: WibDateTime.wib(2025, 9, 1),
      ),
    ];

    const shiftConfigs = <ShiftConfig>[
      ShiftConfig(
        code: ShiftCode.pagi,
        label: 'Pagi',
        startHour: 6,
        endHour: 14,
      ),
      ShiftConfig(
        code: ShiftCode.siang,
        label: 'Siang',
        startHour: 14,
        endHour: 22,
      ),
      ShiftConfig(
        code: ShiftCode.malam,
        label: 'Malam',
        startHour: 22,
        endHour: 6,
      ),
    ];

    final today = WibDateTime.wib(2026, 12, 7);
    final tomorrow = WibDateTime.wib(2026, 12, 8);
    final dec9 = WibDateTime.wib(2026, 12, 9);
    final shiftAssignments = <ShiftAssignment>[
      ShiftAssignment(
        id: 'assign_dec7_pagi',
        complexId: complexId,
        shiftDateWib: today,
        shiftConfig: shiftConfigs[0],
        guardId: 'guard_joko',
      ),
      ShiftAssignment(
        id: 'assign_dec7_siang',
        complexId: complexId,
        shiftDateWib: today,
        shiftConfig: shiftConfigs[1],
        guardId: 'guard_darto',
      ),
      ShiftAssignment(
        id: 'assign_dec7_malam',
        complexId: complexId,
        shiftDateWib: today,
        shiftConfig: shiftConfigs[2],
        guardId: 'guard_slamet',
      ),
      ShiftAssignment(
        id: 'assign_dec8_pagi',
        complexId: complexId,
        shiftDateWib: tomorrow,
        shiftConfig: shiftConfigs[0],
        guardId: 'guard_joko',
      ),
      ShiftAssignment(
        id: 'assign_dec8_siang',
        complexId: complexId,
        shiftDateWib: tomorrow,
        shiftConfig: shiftConfigs[1],
        guardId: 'guard_darto',
        acknowledged: false,
        note: 'Perubahan jadwal: geser dari shift pagi karena tukar darurat',
      ),
      ShiftAssignment(
        id: 'assign_dec8_malam',
        complexId: complexId,
        shiftDateWib: tomorrow,
        shiftConfig: shiftConfigs[2],
        guardId: 'guard_slamet',
      ),
      ShiftAssignment(
        id: 'assign_dec9_pagi',
        complexId: complexId,
        shiftDateWib: dec9,
        shiftConfig: shiftConfigs[0],
        guardId: 'guard_joko',
      ),
      ShiftAssignment(
        id: 'assign_dec9_siang',
        complexId: complexId,
        shiftDateWib: dec9,
        shiftConfig: shiftConfigs[1],
        guardId: null,
        isWeeklyOffSlot: true,
      ),
    ];

    final attendances = <ShiftAttendance>[
      ShiftAttendance(
        id: 'att_dec7_siang',
        assignmentId: 'assign_dec7_siang',
        guardId: 'guard_darto',
        loginAtWib: WibDateTime.wib(2026, 12, 7, 13, 52),
        selfieCaptured: true,
        completedRoundsCount: 1,
      ),
    ];

    final shiftOffers = <ShiftOffer>[
      ShiftOffer(
        id: 'offer_dec9_pagi',
        assignmentId: 'assign_dec9_pagi',
        shiftDateWib: WibDateTime.wib(2026, 12, 9),
        shiftConfig: shiftConfigs[0],
        reason: 'Pak Joko izin acara keluarga',
        status: ShiftOfferStatus.claimed,
        claimedByGuardId: 'guard_andi',
        claimedAtWib: WibDateTime.wib(2026, 12, 7, 11),
      ),
      ShiftOffer(
        id: 'offer_dec9_siang',
        assignmentId: 'assign_dec9_siang',
        shiftDateWib: dec9,
        shiftConfig: shiftConfigs[1],
        reason: 'Slot libur mingguan Pak Darto (untuk cadangan)',
        status: ShiftOfferStatus.open,
      ),
    ];

    final checkpoints = <Checkpoint>[
      const Checkpoint(
        id: 'cp_melati',
        complexId: complexId,
        name: 'Gang Melati',
        latitude: -6.208800,
        longitude: 106.845600,
        sortOrder: 1,
      ),
      const Checkpoint(
        id: 'cp_mawar',
        complexId: complexId,
        name: 'Gang Mawar',
        latitude: -6.209100,
        longitude: 106.845900,
        sortOrder: 2,
      ),
      const Checkpoint(
        id: 'cp_kenanga',
        complexId: complexId,
        name: 'Gang Kenanga',
        latitude: -6.209400,
        longitude: 106.846200,
        sortOrder: 3,
      ),
    ];

    final windows = scheduleEngine.generatePatrolWindows(
      assignment: shiftAssignments[1],
      config: config,
    );

    // Pre-populate 3 photos for Gang Melati & 3 photos for Gang Mawar in Round 1
    List<PatrolPhotoCapture> seedCheckpointPhotos(
      String cpId,
      double lat,
      double lon,
      DateTime baseTime,
    ) {
      return List<PatrolPhotoCapture>.generate(3, (idx) {
        final raw = Uint8List.fromList(utf8.encode('$cpId-$idx'));
        return PatrolPhotoCapture(
          clientOperationId: 'seed_${cpId}_$idx',
          roundId: 'round_dec7_siang_1',
          checkpointId: cpId,
          guardId: 'guard_darto',
          photoSha256: ImageHasher.sha256Hex(raw),
          photoPerceptualSig: ImageHasher.perceptualSignatureHex(raw),
          latitude: lat,
          longitude: lon,
          gpsAccuracyMeters: 8.0,
          isMockLocation: false,
          clientCapturedAtWib: baseTime.add(Duration(seconds: idx * 10)),
        );
      });
    }

    final patrolRounds = <PatrolRound>[
      PatrolRound(
        id: 'round_dec7_siang_1',
        assignmentId: 'assign_dec7_siang',
        guardId: 'guard_darto',
        window: windows.first,
        status: PatrolRoundStatus.open,
        photos: <PatrolPhotoCapture>[
          ...seedCheckpointPhotos(
            'cp_melati',
            -6.208800,
            106.845600,
            WibDateTime.wib(2026, 12, 7, 15, 12),
          ),
          ...seedCheckpointPhotos(
            'cp_mawar',
            -6.209100,
            106.845900,
            WibDateTime.wib(2026, 12, 7, 15, 20),
          ),
        ],
      ),
      PatrolRound(
        id: 'round_dec6_malam_2',
        assignmentId: 'assign_dec6_malam',
        guardId: 'guard_slamet',
        window: PatrolWindow(
          roundNumber: 2,
          windowStartWib: WibDateTime.wib(2026, 12, 6, 1),
          windowEndWib: WibDateTime.wib(2026, 12, 6, 4),
          toleranceEndWib: WibDateTime.wib(2026, 12, 6, 4, 15),
        ),
        status: PatrolRoundStatus.flagged,
        photos: const <PatrolPhotoCapture>[],
        flagReason: 'Lokasi GPS 140 m di luar area komplek',
      ),
      PatrolRound(
        id: 'round_dec6_siang_3',
        assignmentId: 'assign_dec6_siang',
        guardId: 'guard_darto',
        window: PatrolWindow(
          roundNumber: 3,
          windowStartWib: WibDateTime.wib(2026, 12, 6, 20),
          windowEndWib: WibDateTime.wib(2026, 12, 6, 22),
          toleranceEndWib: WibDateTime.wib(2026, 12, 6, 22, 15),
        ),
        status: PatrolRoundStatus.missed,
        photos: const <PatrolPhotoCapture>[],
        flagReason: 'Belum ada foto patroli pada jendela 20.00–22.15',
      ),
    ];

    final pointLedger = <PointLedgerEntry>[
      PointLedgerEntry(
        id: 'pt_seed_darto',
        guardId: 'guard_darto',
        periodMonth: const BillingMonth(2026, 12),
        entryType: PointEntryType.patrolComplete,
        pointsDelta: 46,
        deductionIdr: 0,
        occurredAtWib: WibDateTime.wib(2026, 12, 7, 13),
        description: 'Akumulasi poin patroli & aktivitas Desember',
      ),
      PointLedgerEntry(
        id: 'pt_seed_joko',
        guardId: 'guard_joko',
        periodMonth: const BillingMonth(2026, 12),
        entryType: PointEntryType.patrolComplete,
        pointsDelta: 42,
        deductionIdr: 0,
        occurredAtWib: WibDateTime.wib(2026, 12, 7, 13),
        description: 'Akumulasi poin patroli Desember',
      ),
      PointLedgerEntry(
        id: 'pt_seed_slamet',
        guardId: 'guard_slamet',
        periodMonth: const BillingMonth(2026, 12),
        entryType: PointEntryType.patrolComplete,
        pointsDelta: 38,
        deductionIdr: 10000,
        occurredAtWib: WibDateTime.wib(2026, 12, 7, 6),
        description: 'Akumulasi poin patroli Desember',
      ),
    ];

    final guardRatings = <GuardMonthlyRatingSummary>[
      const GuardMonthlyRatingSummary(
        guardId: 'guard_darto',
        periodMonth: BillingMonth(2026, 11),
        citizenStars: <int>[5, 5, 4, 5, 4, 5, 4, 5],
        coordinatorStars: 4.6,
      ),
      const GuardMonthlyRatingSummary(
        guardId: 'guard_joko',
        periodMonth: BillingMonth(2026, 11),
        citizenStars: <int>[5, 4, 5, 5, 4, 5],
        coordinatorStars: 4.5,
      ),
      const GuardMonthlyRatingSummary(
        guardId: 'guard_slamet',
        periodMonth: BillingMonth(2026, 11),
        citizenStars: <int>[4, 4, 5, 4, 4],
        coordinatorStars: 4.2,
      ),
    ];

    final transactions = <TransactionEntry>[
      TransactionEntry(
        id: 'tx_1',
        complexId: complexId,
        bankAccountId: 'acc_bca_rina',
        type: TransactionType.income,
        category: 'Iuran warga',
        amountIdr: 6400000,
        txDateWib: WibDateTime.wib(2026, 12, 6, 10),
        description: 'Total iuran diterima Desember (32 rumah)',
        inputByUserId: 'user_rina',
        inputByName: 'Rina Wulandari',
      ),
      TransactionEntry(
        id: 'tx_2',
        complexId: complexId,
        bankAccountId: 'acc_bca_rina',
        type: TransactionType.expense,
        category: 'Kebersihan',
        amountIdr: 600000,
        txDateWib: WibDateTime.wib(2026, 12, 5, 9, 40),
        description: 'Angkut sampah',
        inputByUserId: 'user_rina',
        inputByName: 'Rina Wulandari',
      ),
      TransactionEntry(
        id: 'tx_3',
        complexId: complexId,
        bankAccountId: 'acc_kas_tunai',
        type: TransactionType.expense,
        category: 'Operasional pos',
        amountIdr: 150000,
        txDateWib: WibDateTime.wib(2026, 12, 3, 14, 20),
        description: 'Listrik pos satpam',
        inputByUserId: 'user_rina',
        inputByName: 'Rina Wulandari',
      ),
      TransactionEntry(
        id: 'tx_4',
        complexId: complexId,
        bankAccountId: 'acc_mandiri_hendra',
        type: TransactionType.expense,
        category: 'Perbaikan',
        amountIdr: 1350000,
        txDateWib: WibDateTime.wib(2026, 12, 7, 8, 50),
        description: 'Perbaikan pompa air pos',
        inputByUserId: 'user_hendra',
        inputByName: 'Hendra Saputra',
        requiresSecondApproval: true,
      ),
    ];

    final complaints = <Complaint>[
      Complaint(
        id: 'comp_1',
        complexId: complexId,
        houseId: 'house_A12',
        houseLabel: 'A-12',
        reporterUserId: 'user_budi',
        category: ComplaintCategory.lampuJalan,
        description: 'Lampu depan A-10 mati sejak kemarin malam',
        isAnonymous: false,
        status: ComplaintStatus.inProgress,
        createdAtWib: WibDateTime.wib(2026, 12, 6, 19, 10),
        locationLabel: 'Gang Melati',
        assignedGuardId: 'guard_darto',
        assignedGuardName: 'Pak Darto',
        history: <ComplaintHistoryItem>[
          ComplaintHistoryItem(
            status: ComplaintStatus.received,
            actorName: 'Sistem',
            atWib: WibDateTime.wib(2026, 12, 6, 19, 10),
            note: 'Laporan diterima',
          ),
          ComplaintHistoryItem(
            status: ComplaintStatus.inProgress,
            actorName: 'Hendra Saputra',
            atWib: WibDateTime.wib(2026, 12, 7, 8, 15),
            note: 'Ditugaskan ke Pak Darto untuk cek lampu',
          ),
        ],
      ),
      Complaint(
        id: 'comp_2',
        complexId: complexId,
        houseId: 'house_B04',
        houseLabel: 'B-04',
        reporterUserId: 'user_b04',
        category: ComplaintCategory.sampah,
        description: 'Bak sampah gang Mawar tutupnya lepas',
        isAnonymous: false,
        status: ComplaintStatus.received,
        createdAtWib: WibDateTime.wib(2026, 12, 7, 7, 30),
        locationLabel: 'Gang Mawar',
        history: <ComplaintHistoryItem>[
          ComplaintHistoryItem(
            status: ComplaintStatus.received,
            actorName: 'Sistem',
            atWib: WibDateTime.wib(2026, 12, 7, 7, 30),
            note: 'Laporan diterima',
          ),
        ],
      ),
    ];

    final announcements = <Announcement>[
      Announcement(
        id: 'ann_1',
        complexId: complexId,
        title: 'Kerja bakti Minggu, 13 Desember',
        body:
            'Kerja bakti pembersihan saluran air dimulai pukul 07.00 WIB berkumpul di Balai Warga.',
        publishedAtWib: WibDateTime.wib(2026, 12, 6, 9),
        publishedByName: 'Hendra Saputra (Ketua)',
        isImportant: true,
        eventAtWib: WibDateTime.wib(2026, 12, 13, 7),
        readHouseIds: const <String>{'house_A01', 'house_B01'},
      ),
      Announcement(
        id: 'ann_2',
        complexId: complexId,
        title: 'Batas bayar iuran Desember tanggal 10',
        body:
            'Mohon kirim bukti transfer dengan kode unik rumah agar verifikasi mutasi lebih cepat.',
        publishedAtWib: WibDateTime.wib(2026, 12, 1, 8),
        publishedByName: 'Rina Wulandari (Bendahara)',
        readHouseIds: const <String>{'house_A01', 'house_B01', 'house_A12'},
      ),
    ];

    const links = <ComplexLink>[
      ComplexLink(
        id: 'link_1',
        category: 'cctv',
        title: 'Gerbang utama',
        subtitle: 'Buka di aplikasi CCTV',
        targetValue: 'https://cctv.komplekkita.pages.dev/gerbang',
      ),
      ComplexLink(
        id: 'link_2',
        category: 'cctv',
        title: 'Gang Melati',
        subtitle: 'Kamera sudut utara',
        targetValue: 'https://cctv.komplekkita.pages.dev/melati',
      ),
      ComplexLink(
        id: 'link_3',
        category: 'cctv',
        title: 'Gang Kenanga',
        subtitle: 'Kamera ujung timur',
        targetValue: 'https://cctv.komplekkita.pages.dev/kenanga',
      ),
      ComplexLink(
        id: 'link_4',
        category: 'whatsapp',
        title: 'Grup WhatsApp warga',
        targetValue: 'https://chat.whatsapp.com/KomplekMelatiAsri',
      ),
      ComplexLink(
        id: 'link_5',
        category: 'sosmed',
        title: 'Instagram komplek',
        targetValue: 'https://instagram.com/komplekmelatiasri',
      ),
      ComplexLink(
        id: 'link_6',
        category: 'emergency_number',
        title: 'Pos satpam',
        subtitle: '0812-0000-1111',
        targetValue: '081200001111',
      ),
      ComplexLink(
        id: 'link_7',
        category: 'emergency_number',
        title: 'Ketua · Hendra',
        subtitle: '0812-0000-0001',
        targetValue: '081200000001',
      ),
      ComplexLink(
        id: 'link_8',
        category: 'emergency_number',
        title: 'Damkar / Ambulans / Darurat',
        subtitle: '112',
        targetValue: '112',
      ),
    ];

    final guestVisits = <GuestVisit>[
      GuestVisit(
        id: 'guest_1',
        guestName: 'Bapak Agus (Teknisi AC)',
        targetHouseId: 'house_A12',
        targetHouseLabel: 'A-12',
        purpose: 'Pekerja',
        visitorCount: 1,
        plateNormalized: 'B1829KLM',
        status: GuestVisitStatus.pendingResident,
        createdAtWib: WibDateTime.wib(2026, 12, 7, 14, 15),
      ),
    ];

    final packages = <PackageItem>[
      PackageItem(
        id: 'pkg_1',
        houseId: 'house_A12',
        houseLabel: 'A-12',
        recipientName: 'Sari Santoso',
        pickupCode: '4829',
        status: PackageStatus.atPost,
        receivedAtWib: WibDateTime.wib(2026, 12, 7, 11, 20),
      ),
    ];

    final logbookEntries = <LogbookEntry>[
      LogbookEntry(
        id: 'log_1',
        guardName: 'Pak Joko -> Pak Darto',
        entryType: 'handover',
        notes:
            'Situasi aman, portal berfungsi baik, 1 paket untuk A-12 di pos.',
        occurredAtWib: WibDateTime.wib(2026, 12, 7, 13, 55),
        inventorySummary:
            'HT (2) Baik · Senter (2) Baik · Kunci portal (1) Baik',
      ),
    ];

    final auditLogs = <AuditLogEntry>[
      AuditLogEntry(
        id: 'aud_1',
        occurredAtWib: WibDateTime.wib(2026, 12, 7, 10, 22),
        actorName: 'Rina',
        module: 'payments',
        action: 'Terima pembayaran A-06 Des',
        oldValue: 'Menunggu',
        newValue: 'Lunas',
      ),
      AuditLogEntry(
        id: 'aud_2',
        occurredAtWib: WibDateTime.wib(2026, 12, 6, 21, 5),
        actorName: 'Yusuf',
        module: 'patrol',
        action: 'Terima sanggahan patroli Slamet',
        oldValue: 'Potongan Rp10.000',
        newValue: 'Dibatalkan',
      ),
      AuditLogEntry(
        id: 'aud_3',
        occurredAtWib: WibDateTime.wib(2026, 12, 5, 9, 40),
        actorName: 'Rina',
        module: 'transactions',
        action: 'Input pengeluaran angkut sampah',
        oldValue: '—',
        newValue: 'Rp600.000',
      ),
      AuditLogEntry(
        id: 'aud_4',
        occurredAtWib: WibDateTime.wib(2026, 12, 1, 8),
        actorName: 'Sistem',
        module: 'bills',
        action: 'Terbitkan tagihan Desember',
        oldValue: '—',
        newValue: '40 rumah',
      ),
      AuditLogEntry(
        id: 'aud_5',
        occurredAtWib: WibDateTime.wib(2026, 11, 28, 19, 12),
        actorName: 'Hendra',
        module: 'houses',
        action: 'Ubah status C-06',
        oldValue: 'Dihuni',
        newValue: 'Kosong (bayar keamanan)',
      ),
    ];

    final registrationRequests = <ResidentRegistrationRequest>[
      ResidentRegistrationRequest(
        id: 'reg_1',
        fullName: 'Pak Teguh Wijaya',
        phone: '081311223344',
        email: 'teguh.w@gmail.com',
        houseId: 'house_B05',
        houseLabel: 'B-05',
        memberType: HouseMemberType.owner,
        submittedAtWib: WibDateTime.wib(2026, 12, 7, 11, 5),
      ),
    ];

    const vehicles = <VehicleInfo>[
      VehicleInfo(
        id: 'veh_1',
        houseId: 'house_A12',
        plateNormalized: 'B4128XYZ',
        vehicleType: 'Mobil',
        label: 'Avanza',
      ),
      VehicleInfo(
        id: 'veh_2',
        houseId: 'house_A12',
        plateNormalized: 'B6092JKT',
        vehicleType: 'Motor',
        label: 'Beat',
      ),
    ];

    final publishedReports = <PublishedFinancialReport>[
      PublishedFinancialReport(
        id: 'rep_2026_11',
        periodMonth: const BillingMonth(2026, 11),
        isAnnual: false,
        totalIncomeIdr: 8000000,
        totalExpenseIdr: 7250000,
        endingBalanceIdr: 6800000,
        publishedAtWib: WibDateTime.wib(2026, 12, 1, 9),
        publishedByName: 'Rina Wulandari',
        auditorCheckedBy: const <String>['Pak Bambang (Pemeriksa Kas)'],
        notes: 'Semua pos anggaran sesuai catatan mutasi November.',
      ),
    ];

    final entrustedHouses = <EntrustedHouseEntry>[
      EntrustedHouseEntry(
        id: 'ent_1',
        houseId: 'house_C06',
        houseLabel: 'C-06',
        ownerName: 'Pak Herman',
        startDateWib: WibDateTime.wib(2026, 12, 4),
        endDateWib: WibDateTime.wib(2026, 12, 10),
        notes: 'Cek gembok pagar depan dan lampu teras malam hari',
      ),
    ];

    final feedbackItems = <AppFeedbackItem>[
      AppFeedbackItem(
        id: 'fb_1',
        houseLabel: 'B-02',
        category: 'Saran fitur',
        satisfactionScore: 5,
        description:
            'Aplikasi ringan di HP Android lama, kode unik sangat membantu.',
        submittedAtWib: WibDateTime.wib(2026, 12, 5, 19),
      ),
    ];

    const reconciliations = <AccountReconciliation>[
      AccountReconciliation(
        id: 'rec_bca_nov',
        periodMonth: BillingMonth(2026, 12),
        accountId: 'acc_bca_rina',
        accountLabel: 'BCA •••• 4821 (Rina)',
        bankStatementBalanceIdr: 7200000,
        appBalanceIdr: 7200000,
        hasPhysicalCashPhoto: false,
      ),
      AccountReconciliation(
        id: 'rec_kas_des',
        periodMonth: BillingMonth(2026, 12),
        accountId: 'acc_kas_tunai',
        accountLabel: 'Kas tunai (Rina)',
        bankStatementBalanceIdr: 400000,
        appBalanceIdr: 400000,
        hasPhysicalCashPhoto: true,
      ),
    ];

    // November 2026 history: published schedule + real check-ins, so payroll
    // (S16/P12) is computed from attendance data instead of typed-in numbers.
    final novReport = scheduleEngine.generateMonthlySchedule(
      complexId: complexId,
      month: const BillingMonth(2026, 11),
      permanentGuards: guards,
      shiftConfigs: shiftConfigs,
    );
    final novAssignments = <ShiftAssignment>[];
    var reserveTurn = 0;
    for (final a in novReport.assignments) {
      if (a.isWeeklyOffSlot || a.guardId == null) {
        // Reserve guard (Pak Andi) takes every other open day-off slot.
        reserveTurn++;
        if (reserveTurn.isEven) {
          novAssignments.add(
            ShiftAssignment(
              id: a.id,
              complexId: complexId,
              shiftDateWib: a.shiftDateWib,
              shiftConfig: a.shiftConfig,
              guardId: 'guard_andi',
            ),
          );
        } else {
          novAssignments.add(a.copyWith(isPublished: true));
        }
      } else {
        novAssignments.add(a.copyWith(isPublished: true));
      }
    }
    final novAttendances = <ShiftAttendance>[];
    for (final a in novAssignments) {
      final gid = a.guardId;
      if (gid == null || a.isWeeklyOffSlot) continue;
      final day = a.shiftDateWib.day;
      // A few realistic gaps: Darto sick on 12 Nov, Slamet absent on 20 Nov.
      if (gid == 'guard_darto' && day == 12) continue;
      if (gid == 'guard_slamet' && day == 20) continue;
      var rounds = 3;
      if (gid == 'guard_slamet' && (day == 5 || day == 18)) rounds = 2;
      if (gid == 'guard_darto' && day == 25) rounds = 2;
      novAttendances.add(
        ShiftAttendance(
          id: 'att_${a.id}',
          assignmentId: a.id,
          guardId: gid,
          loginAtWib: a.startWib.subtract(const Duration(minutes: 10)),
          logoutAtWib: a.endWib,
          selfieCaptured: true,
          completedRoundsCount: rounds,
        ),
      );
    }
    shiftAssignments.insertAll(0, novAssignments);
    attendances.insertAll(0, novAttendances);

    return KomplekRepository(
        config: config,
        billingEngine: billingEngine,
        scheduleEngine: scheduleEngine,
        financeEngine: financeEngine,
        pinAuthService: pinAuth,
        syncQueue: syncQueue,
        mediaOcrService: mediaOcrService,
        locationService: locationService,
        currentUser: users.first,
        demoAccounts: users,
        houses: houses,
        bankAccounts: bankAccounts,
        feeComponents: feeComponents,
        bills: bills,
        payments: payments,
        bankMutations: bankMutations,
        guards: guards,
        shiftConfigs: shiftConfigs,
        shiftAssignments: shiftAssignments,
        attendances: attendances,
        shiftOffers: shiftOffers,
        checkpoints: checkpoints,
        patrolRounds: patrolRounds,
        extraActivities: <ExtraActivitySubmission>[
          ExtraActivitySubmission(
            id: 'act_seed_1',
            guardId: 'guard_joko',
            activityType: 'Bersihkan pos & saluran',
            activityDateWib: WibDateTime.wib(2026, 12, 7, 10, 30),
            pointsAwarded: 5,
            notes: 'Bersihkan saluran air di gerbang utama',
          ),
        ],
        pointLedger: pointLedger,
        guardRatings: guardRatings,
        transactions: transactions,
        complaints: complaints,
        announcements: announcements,
        links: links,
        guestVisits: guestVisits,
        packages: packages,
        logbookEntries: logbookEntries,
        auditLogs: auditLogs,
        registrationRequests: registrationRequests,
        vehicles: vehicles,
        publishedReports: publishedReports,
        entrustedHouses: entrustedHouses,
        feedbackItems: feedbackItems,
        reconciliations: reconciliations,
        clock: clock ?? (isDemoMode ? _demoClock() : null),
        isDemoMode: isDemoMode,
      )
      .._dismissedReadiness.addAll(
        ReadinessItem.values.where((i) => i.isOptional),
      )
      .._residentLinkShared = true
      .._legacySettings = LegacyMigrationSettings(
        appStartMonth: const BillingMonth(2026, 1),
        isExplicitStart: true,
        defaultRateIdr: 150000,
        disputeDeadline: DateTime(2026, 12, 31),
      )
      // The pilot is a complex that already runs: its balances and residents
      // predate the app.
      .._openingBalanceAccountIds.addAll(bankAccounts.map((a) => a.id));
  }

  /// Demo clock: starts at the pilot dataset moment (7 Des 2026 15.38 WIB) and
  /// keeps running in real time so time-based rules (5 s photo gap, patrol
  /// windows, check-in windows) behave like production.
  static DateTime Function() _demoClock() {
    final anchor = WibDateTime.wib(2026, 12, 7, 15, 38);
    final stopwatch = Stopwatch()..start();
    return () => anchor.add(stopwatch.elapsed);
  }

  /// Source of "now" as a WIB wall-clock value.
  final DateTime Function() _clock;

  /// True only for the in-memory pilot demo: enables demo-only helpers such as
  /// simulated photos when no camera is available and the anti-cheat test buttons.
  final bool isDemoMode;

  ComplexConfig _config;
  final BillingEngine billingEngine;
  final ScheduleAndPatrolEngine scheduleEngine;
  final FinanceAndPayrollEngine financeEngine;
  final PinAuthService pinAuthService;
  final OfflineSyncQueue syncQueue;
  final DeviceMediaOcrService mediaOcrService;
  final DeviceLocationService locationService;

  UserAccount _currentUser;
  final List<UserAccount> _demoAccounts;
  AppMode _activeMode = AppMode.warga;
  final List<House> _houses;
  final List<BankAccount> _bankAccounts;
  final List<FeeComponent> _feeComponents;
  List<BillItem> _billStore;

  /// Every bill change goes through this setter so the per-month status index
  /// below is rebuilt lazily instead of rescanning all bills for every house.
  List<BillItem> get _bills => _billStore;
  set _bills(List<BillItem> value) {
    _billStore = value;
    _houseStatusIndex.clear();
  }

  /// Drops demo bills before a page is shown. Never notifies.
  @visibleForTesting
  void debugKeepBills(bool Function(BillItem bill) keep) {
    _bills = _bills.where(keep).toList();
  }

  /// `isoMonth -> houseId -> aggregate status`, built once per month on demand.
  final Map<String, Map<String, BillStatus>> _houseStatusIndex =
      <String, Map<String, BillStatus>>{};
  final List<PaymentSubmission> _payments;
  final List<BankMutationEntry> _bankMutations;
  final List<GuardProfile> _guards;
  final List<ShiftConfig> _shiftConfigs;
  final List<ShiftAssignment> _shiftAssignments;
  final List<ShiftAttendance> _attendances;
  final List<ShiftOffer> _shiftOffers;
  final List<Checkpoint> _checkpoints;
  final List<PatrolRound> _patrolRounds;
  final List<ExtraActivitySubmission> _extraActivities;
  final List<PointLedgerEntry> _pointLedger;
  final List<GuardMonthlyRatingSummary> _guardRatings;
  final List<TransactionEntry> _transactions;
  final List<Complaint> _complaints;
  final List<Announcement> _announcements;
  final List<ComplexLink> _links;
  final List<GuestVisit> _guestVisits;
  final List<PackageItem> _packages;
  final List<LogbookEntry> _logbookEntries;
  final List<AuditLogEntry> _auditLogs;
  final List<ResidentRegistrationRequest> _registrationRequests;
  final List<VehicleInfo> _vehicles;
  final List<PaymentDispute> _paymentDisputes;

  /// Paid payslips as recorded on the server, per `guardId_YYYY-MM`.
  final Map<String, Payslip> _recordedPayslips;
  final List<PublishedFinancialReport> _publishedReports;
  final List<PatrolDispute> _patrolDisputes;
  final List<EntrustedHouseEntry> _entrustedHouses;
  final List<CashAdvance> _cashAdvances;
  final List<AppFeedbackItem> _feedbackItems;
  final List<AccountReconciliation> _reconciliations;
  bool _initialSetupLocked = false;
  int _setupCompletedSteps = 8;

  // Migrasi komplek & tunggakan lama (ML-11).
  LegacyMigrationSettings _legacySettings = const LegacyMigrationSettings();
  final List<LegacyBillDispute> _legacyDisputes = <LegacyBillDispute>[];

  // Self-serve start (see komplek_repository_onboarding.dart).
  String _joinCode;
  bool _isGuardPostDevice;
  final List<ComplexInvite> _invites;
  String? _boundGuardId;
  final Set<ReadinessItem> _dismissedReadiness = <ReadinessItem>{};
  bool _residentLinkShared = false;
  final Set<String> _openingBalanceAccountIds = <String>{};

  /// Status from `get_complex_readiness()` (0020); null in demo mode.
  ComplexReadiness? _serverReadiness;
  bool _autoScheduleActive = false;
  final Set<String> _lockedRatingMonths;
  final Set<String> _paidPayslipKeys;
  final Set<String> _ratedHouseMonthKeys;

  /// Kapan rumah mengirim penilaian satpam per bulan (`houseId_yyyy-mm`),
  /// dipakai untuk poin keaktifan "24 jam pertama" (AB-22).
  final Map<String, DateTime> _ratedHouseMonthAt;

  /// Batas durasi iuran tambahan (cicilan) supaya tagihan tidak meledak.
  static const int maxAdHocInstallmentMonths = 24;
  String? selectedComplaintId;
  EmergencyAlert? activeEmergencyAlert;

  OfflinePhotoBlobStore? _offlinePhotoBlobStore;
  Future<AppResult<void>> Function(OfflineSyncItem item)? _cloudOfflineFlusher;
  Future<AppResult<void>> Function(String? attendanceId)?
  _onCloudUnauthorizedShiftReported;
  Future<AppResult<void>> Function(
    PaymentSubmission payment,
    bool approve,
    String? rejectionReason,
  )?
  _onCloudVerifyPayment;
  Future<AppResult<void>> Function(
    String requestId,
    bool approve,
    String? rejectionNote,
  )?
  _onCloudReviewRegistration;
  Future<AppResult<String>> Function(EmergencyAlert alert)?
  _onCloudTriggerEmergency;
  Future<AppResult<void>> Function(
    String alertId,
    String status,
    String? resolutionNote,
  )?
  _onCloudResolveEmergency;
  Future<AppResult<PublishedAnnouncement>> Function(Announcement announcement)?
  _onCloudPublishAnnouncement;
  Future<AppResult<AnnouncementUpdateResult>> Function(
    Announcement announcement, {
    required bool notifyAgain,
  })?
  _onCloudUpdateAnnouncement;
  Future<AppResult<void>> Function(String announcementId)?
  _onCloudDeleteAnnouncement;
  Future<AppResult<String>> Function(Complaint complaint)?
  _onCloudSubmitComplaint;
  Future<AppResult<String>> Function(
    String clientOperationId,
    TransactionEntry expense,
  )?
  _onCloudRecordExpense;
  Future<AppResult<void>> Function(String guardId, Uint8List? photoBytes)?
  _onCloudSetGuardPhoto;
  Future<AppResult<void>> Function(
    String complaintId,
    String guardId,
    String? note,
  )?
  _onCloudAssignComplaint;
  Future<AppResult<void>> Function(
    String complaintId,
    Uint8List? afterPhotoBytes,
    String? note,
  )?
  _onCloudResolveComplaint;
  Future<AppResult<String>> Function(
    String clientOperationId,
    String guardId,
    String activityType,
    String notes,
    Uint8List? beforePhotoBytes,
    Uint8List? afterPhotoBytes,
  )?
  _onCloudSubmitExtraActivity;
  Future<AppResult<void>> Function(
    String activityId,
    bool approve,
    String? note,
  )?
  _onCloudDecideExtraActivity;
  Future<AppResult<void>> Function(String complaintId, String? reason)?
  _onCloudReopenComplaint;
  Future<AppResult<String>> Function(
    String houseId,
    String plateNumber,
    String vehicleType,
    String label,
  )?
  _onCloudAddVehicle;
  Future<AppResult<void>> Function(String vehicleId)? _onCloudRemoveVehicle;
  Future<AppResult<String>> Function(
    String houseId,
    String tenantName,
    String tenantPhone,
    DateTime leaseEndDateWib,
    String? tenantEmail,
  )?
  _onCloudRegisterTenant;
  Future<AppResult<void>> Function(
    String houseId,
    HouseStatus status,
    VacantFeeMode? vacantFeeMode,
    bool? heirProcess,
    String? agreementNote,
  )?
  _onCloudUpdateHouseStatus;
  Future<AppResult<void>> Function(String childHouseId, String targetHouseId)?
  _onCloudMergeHouses;
  Future<AppResult<int>> Function(List<Map<String, dynamic>> rows)?
  _onCloudImportHouses;
  Future<AppResult<String>> Function(
    String guardId,
    BillingMonth month,
    Payslip payslip,
  )?
  _onCloudRecordPayrollPaid;
  Future<AppResult<String>> Function(
    String guardId,
    int amountIdr,
    String reason,
  )?
  _onCloudRequestCashAdvance;
  Future<AppResult<void>> Function(String cashAdvanceId)?
  _onCloudApproveCashAdvance;
  Future<AppResult<void>> Function(String cashAdvanceId, String reason)?
  _onCloudRejectCashAdvance;
  Future<AppResult<String>> Function(
    String guardId,
    String assignmentId,
    String requestType,
    String reason,
  )?
  _onCloudRequestLeaveOrSwap;
  Future<AppResult<void>> Function(String offerId, String guardId)?
  _onCloudClaimShiftOffer;
  Future<AppResult<void>> Function(String offerId)? _onCloudApproveShiftOffer;
  Future<AppResult<int>> Function(
    BillingMonth month,
    List<Map<String, dynamic>> ratings,
  )?
  _onCloudSubmitGuardRatings;
  Future<AppResult<void>> Function(
    String guardId,
    BillingMonth month,
    double stars,
  )?
  _onCloudUpdateCoordinatorRating;
  Future<AppResult<void>> Function(BillingMonth month)?
  _onCloudLockMonthlyGuardRatings;
  Future<AppResult<String>> Function(
    String houseId,
    BillingMonth month, {
    int? amountIdr,
    DateTime? paidAtDate,
    String? receiverLabel,
    String? notes,
    String? clientOperationId,
  })?
  _onCloudRecordCashPayment;
  Future<AppResult<void>> Function(
    String paymentId,
    String reason,
    String clientOperationId,
  )?
  _onCloudReverseCashPayment;
  Future<AppResult<({String storagePath, String sha256, String dhash})>>
  Function(String houseId, Uint8List bytes, String clientOperationId)?
  _onCloudUploadCommitteePaymentProof;
  Future<
    AppResult<
      ({
        String paymentId,
        String status,
        String paymentChannel,
        String receiptNumber,
        int amountIdr,
        int allocatedIdr,
        int surplusIdr,
        String creditStatus,
        String? creditApprovalId,
        String bankAccountId,
        DateTime? paidAtDateWib,
        List<BillingMonth> billingMonths,
      })
    >
  >
  Function({
    required String houseId,
    required List<BillingMonth> billingMonths,
    required CommitteePaymentMethod method,
    String? bankAccountId,
    int? amountIdr,
    DateTime? paidAtDate,
    String? proofUrl,
    String? proofSha256,
    String? proofDhash,
    String? bankReference,
    String? senderName,
    String? receiverLabel,
    String? notes,
    required String clientOperationId,
  })?
  _onCloudRecordCommitteePayment;
  Future<
    AppResult<
      ({
        bool pendingApproval,
        String? approvalId,
        String status,
        int reversedAmountIdr,
      })
    >
  >
  Function(String paymentId, String reason, String clientOperationId)?
  _onCloudReverseCommitteePayment;
  Future<AppResult<List<PaymentSubmission>>> Function(String houseId)?
  _onCloudFetchPaymentsForHouse;
  Future<void> Function()? _onCloudRefreshCommitteePayments;
  Future<AppResult<String>> Function(
    String bankAccountId,
    String category,
    int amountIdr,
    String description,
    String clientOperationId,
  )?
  _onCloudRecordOtherIncome;
  Future<AppResult<void>> Function(
    String fromAccountId,
    String toAccountId,
    int amountIdr,
    String note,
    String clientOperationId,
  )?
  _onCloudCreateAccountTransfer;
  Future<AppResult<void>> Function(String txId)? _onCloudApproveSecondExpense;
  Future<AppResult<void>> Function(String txId, String reason)?
  _onCloudRejectSecondExpense;
  Future<AppResult<String>> Function(
    String accountId,
    int statementBalanceIdr,
    String? varianceNote,
    Uint8List? photoBytes,
  )?
  _onCloudSubmitReconciliation;
  Future<AppResult<void>> Function(String recId)?
  _onCloudMarkReconciliationAudited;
  Future<AppResult<String>> Function(BillingMonth month, String? notes)?
  _onCloudCloseMonthlyBook;
  Future<AppResult<void>> Function(String reportId)? _onCloudMarkReportAudited;
  Future<AppResult<String>> Function(String paymentId, String reason)?
  _onCloudSubmitPaymentDispute;
  Future<AppResult<void>> Function(
    String disputeId,
    bool accept,
    String? decisionNote,
  )?
  _onCloudDecidePaymentDispute;
  Future<AppResult<String>> Function(
    String roundId,
    String guardId,
    String reasonCategory,
    String explanation,
  )?
  _onCloudSubmitPatrolDispute;
  Future<AppResult<void>> Function(
    String disputeId,
    bool accept,
    String? decisionNote,
  )?
  _onCloudDecidePatrolDispute;
  Future<AppResult<String>> Function(
    String name,
    int monthlyAmountIdr,
    BillingMonth startMonth,
    int installmentMonths,
    List<String> targetStatuses,
  )?
  _onCloudCreateAdHocFee;
  Future<AppResult<void>> Function(Map<String, dynamic> entries)?
  _onCloudUpdateComplexConfig;
  Future<AppResult<void>> Function()? _onCloudLockInitialSetup;
  Future<AppResult<void>> Function(bool whatsappReminder)?
  _onCloudUpdateNotificationPrefs;
  Future<AppResult<void>> Function(bool enabled)? _onCloudSetAnnouncementPush;
  Future<AppResult<void>> Function(String announcementId)?
  _onCloudMarkAnnouncementRead;
  Future<AppResult<void>> Function(String assignmentId)?
  _onCloudAcknowledgeSchedule;
  Future<AppResult<String>> Function(
    int rating,
    String category,
    String message,
  )?
  _onCloudSubmitFeedback;
  Future<AppResult<void>> Function(String visitId)? _onCloudAllowGuestVisit;
  Future<AppResult<void>> Function(String packageId, String pickerName)?
  _onCloudMarkPackagePickedUp;
  Future<AppResult<String>> Function(
    String? guardId,
    String notes,
    String inventorySummary,
  )?
  _onCloudCreateLogbookEntry;
  Future<AppResult<void>> Function(String roundId, String note)?
  _onCloudRecordPaperFallback;
  Future<AppResult<String>> Function(
    String houseId,
    String note,
    Uint8List? photoBytes,
    bool suspicious,
    String clientOperationId,
  )?
  _onCloudMarkEntrustedChecked;
  Future<AppResult<String>> Function(
    String clientOperationId,
    String houseId,
    DateTime startDateWib,
    DateTime endDateWib,
    String notes,
    String emergencyContact,
  )?
  _onCloudSubmitHouseWatch;
  Future<AppResult<void>> Function(String watchId, String newStatus)?
  _onCloudCancelHouseWatch;
  void Function(AppException error)? _onCloudWriteFailure;
  Future<AppResult<int>> Function({bool forceOnline})? _offlineFlushScheduler;
  int _remoteHydrationEpoch = 0;
  final Map<String, Future<String>> _pendingBlobWrites =
      <String, Future<String>>{};
  final Random _uuidRandom = Random();

  void _reportCloudWriteFailure(AppException error) {
    _onCloudWriteFailure?.call(error);
  }

  String _generateOperationUuid() {
    final bytes = List<int>.generate(16, (_) => _uuidRandom.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
        '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }

  /// Jeda kirim ulang catatan uang saat sinyal putus.
  @visibleForTesting
  static List<Duration> moneyRetryDelays = const <Duration>[
    Duration(seconds: 2),
    Duration(seconds: 6),
  ];

  /// Nomor operasi catatan uang yang belum jelas sampai di server, per isi
  /// catatan. Mengetik ulang catatan yang sama memakai nomor yang sama, jadi
  /// server tidak mencatatnya dua kali.
  final Map<String, String> _unconfirmedMoneyOps = <String, String>{};

  /// Mengirim catatan uang; sinyal putus dicoba lagi dengan nomor yang sama.
  Future<AppResult<T>> _sendMoneyWrite<T>(
    String contentKey, {
    required bool alreadyRecorded,
    required Future<AppResult<T>> Function(String operationId) send,
  }) async {
    if (alreadyRecorded) _unconfirmedMoneyOps.remove(contentKey);
    final opId = _unconfirmedMoneyOps[contentKey] ??= _generateOperationUuid();
    bool unconfirmed(AppResult<T> r) =>
        r.isFailure && OfflineSyncQueue.isNetworkErrorCode(r.errorOrNull!.code);
    var res = await send(opId);
    for (final delay in moneyRetryDelays) {
      if (!unconfirmed(res)) break;
      await Future<void>.delayed(delay);
      res = await send(opId);
    }
    if (unconfirmed(res)) {
      return AppFailure<T>(
        AppException(
          code: res.errorOrNull!.code,
          message:
              'Sinyal terputus, catatan uang ini belum pasti tersimpan. '
              'Setelah sinyal kembali, cek daftar kas dulu. Kalau belum ada, '
              'catat ulang dengan isian yang sama.',
        ),
      );
    }
    if (_unconfirmedMoneyOps[contentKey] == opId) {
      _unconfirmedMoneyOps.remove(contentKey);
    }
    return res;
  }

  void _shiftAccountBalance(String accountId, int deltaIdr) {
    final idx = _bankAccounts.indexWhere((a) => a.id == accountId);
    if (idx == -1) return;
    _bankAccounts[idx] = _bankAccounts[idx].copyWith(
      balanceIdr: _bankAccounts[idx].balanceIdr + deltaIdr,
    );
  }

  bool _isRecentDay(DateTime wib) {
    final today = DateTime(nowWib.year, nowWib.month, nowWib.day);
    final day = DateTime(wib.year, wib.month, wib.day);
    return today.difference(day).inDays <= 1;
  }

  /// Catatan kas hari ini atau kemarin dengan rekening, jenis, dan nominal
  /// yang sama. Layar meminta konfirmasi sebelum mencatat yang kembar.
  TransactionEntry? findSimilarCashEntry({
    required String bankAccountId,
    required TransactionType type,
    required int amountIdr,
  }) {
    final reversed = <String?>{
      for (final t in _transactions) t.reversesTransactionId,
    };
    for (final t in _transactions) {
      if (t.amountIdr == amountIdr &&
          t.bankAccountId == bankAccountId &&
          t.type == type &&
          !t.isAccountTransfer &&
          t.reversesTransactionId == null &&
          !reversed.contains(t.id) &&
          _isRecentDay(t.txDateWib)) {
        return t;
      }
    }
    return null;
  }

  /// Transfer antar rekening hari ini atau kemarin dengan nominal dan
  /// rekening tujuan yang sama.
  TransactionEntry? findSimilarTransfer({
    required String toAccountId,
    required int amountIdr,
  }) {
    for (final t in _transactions) {
      if (t.isAccountTransfer &&
          t.type != TransactionType.expense &&
          t.amountIdr == amountIdr &&
          t.bankAccountId == toAccountId &&
          _isRecentDay(t.txDateWib)) {
        return t;
      }
    }
    return null;
  }

  /// Iuran rumah yang sama dengan nominal sama yang baru saja dicatat.
  PaymentSubmission? findSimilarCommitteePayment({
    required String houseId,
    required int amountIdr,
  }) {
    for (final p in _payments) {
      if (p.houseId == houseId &&
          p.totalTransferIdr == amountIdr &&
          p.isCommitteeRecorded &&
          (p.status == PaymentStatus.approved ||
              p.status == PaymentStatus.underpaid) &&
          _isRecentDay(p.submittedAtWib)) {
        return p;
      }
    }
    return null;
  }

  /// Connects live Supabase Storage + PostgREST/RPC callbacks to this
  /// repository instance (`F4.3`–`F4.9`, Gelombang 3 optimistic rollback).
  void attachCloudSync({
    OfflinePhotoBlobStore? offlinePhotoBlobStore,
    Future<AppResult<void>> Function(OfflineSyncItem item)? cloudOfflineFlusher,
    Future<AppResult<void>> Function(String? attendanceId)?
    onCloudUnauthorizedShiftReported,
    Future<AppResult<void>> Function(
      PaymentSubmission payment,
      bool approve,
      String? rejectionReason,
    )?
    onCloudVerifyPayment,
    Future<AppResult<void>> Function(
      String requestId,
      bool approve,
      String? rejectionNote,
    )?
    onCloudReviewRegistration,
    Future<AppResult<String>> Function(EmergencyAlert alert)?
    onCloudTriggerEmergency,
    Future<AppResult<void>> Function(
      String alertId,
      String status,
      String? resolutionNote,
    )?
    onCloudResolveEmergency,
    Future<AppResult<PublishedAnnouncement>> Function(
      Announcement announcement,
    )?
    onCloudPublishAnnouncement,
    Future<AppResult<AnnouncementUpdateResult>> Function(
      Announcement announcement, {
      required bool notifyAgain,
    })?
    onCloudUpdateAnnouncement,
    Future<AppResult<void>> Function(String announcementId)?
    onCloudDeleteAnnouncement,
    Future<AppResult<String>> Function(Complaint complaint)?
    onCloudSubmitComplaint,
    Future<AppResult<String>> Function(
      String clientOperationId,
      TransactionEntry expense,
    )?
    onCloudRecordExpense,
    Future<AppResult<void>> Function(String guardId, Uint8List? photoBytes)?
    onCloudSetGuardPhoto,
    Future<AppResult<void>> Function(
      String complaintId,
      String guardId,
      String? note,
    )?
    onCloudAssignComplaint,
    Future<AppResult<void>> Function(
      String complaintId,
      Uint8List? afterPhotoBytes,
      String? note,
    )?
    onCloudResolveComplaint,
    Future<AppResult<String>> Function(
      String clientOperationId,
      String guardId,
      String activityType,
      String notes,
      Uint8List? beforePhotoBytes,
      Uint8List? afterPhotoBytes,
    )?
    onCloudSubmitExtraActivity,
    Future<AppResult<void>> Function(
      String activityId,
      bool approve,
      String? note,
    )?
    onCloudDecideExtraActivity,
    Future<AppResult<void>> Function(String complaintId, String? reason)?
    onCloudReopenComplaint,
    Future<AppResult<String>> Function(
      String houseId,
      String plateNumber,
      String vehicleType,
      String label,
    )?
    onCloudAddVehicle,
    Future<AppResult<void>> Function(String vehicleId)? onCloudRemoveVehicle,
    Future<AppResult<String>> Function(
      String houseId,
      String tenantName,
      String tenantPhone,
      DateTime leaseEndDateWib,
      String? tenantEmail,
    )?
    onCloudRegisterTenant,
    Future<AppResult<void>> Function(
      String houseId,
      HouseStatus status,
      VacantFeeMode? vacantFeeMode,
      bool? heirProcess,
      String? agreementNote,
    )?
    onCloudUpdateHouseStatus,
    Future<AppResult<void>> Function(String childHouseId, String targetHouseId)?
    onCloudMergeHouses,
    Future<AppResult<int>> Function(List<Map<String, dynamic>> rows)?
    onCloudImportHouses,
    Future<AppResult<String>> Function(
      String guardId,
      BillingMonth month,
      Payslip payslip,
    )?
    onCloudRecordPayrollPaid,
    Future<AppResult<String>> Function(
      String guardId,
      int amountIdr,
      String reason,
    )?
    onCloudRequestCashAdvance,
    Future<AppResult<void>> Function(String cashAdvanceId)?
    onCloudApproveCashAdvance,
    Future<AppResult<void>> Function(String cashAdvanceId, String reason)?
    onCloudRejectCashAdvance,
    Future<AppResult<String>> Function(
      String guardId,
      String assignmentId,
      String requestType,
      String reason,
    )?
    onCloudRequestLeaveOrSwap,
    Future<AppResult<void>> Function(String offerId, String guardId)?
    onCloudClaimShiftOffer,
    Future<AppResult<void>> Function(String offerId)? onCloudApproveShiftOffer,
    Future<AppResult<int>> Function(
      BillingMonth month,
      List<Map<String, dynamic>> ratings,
    )?
    onCloudSubmitGuardRatings,
    Future<AppResult<void>> Function(
      String guardId,
      BillingMonth month,
      double stars,
    )?
    onCloudUpdateCoordinatorRating,
    Future<AppResult<void>> Function(BillingMonth month)?
    onCloudLockMonthlyGuardRatings,
    Future<AppResult<String>> Function(
      String houseId,
      BillingMonth month, {
      int? amountIdr,
      DateTime? paidAtDate,
      String? receiverLabel,
      String? notes,
      String? clientOperationId,
    })?
    onCloudRecordCashPayment,
    Future<AppResult<void>> Function(
      String paymentId,
      String reason,
      String clientOperationId,
    )?
    onCloudReverseCashPayment,
    Future<AppResult<({String storagePath, String sha256, String dhash})>>
    Function(String houseId, Uint8List bytes, String clientOperationId)?
    onCloudUploadCommitteePaymentProof,
    Future<
      AppResult<
        ({
          String paymentId,
          String status,
          String paymentChannel,
          String receiptNumber,
          int amountIdr,
          int allocatedIdr,
          int surplusIdr,
          String creditStatus,
          String? creditApprovalId,
          String bankAccountId,
          DateTime? paidAtDateWib,
          List<BillingMonth> billingMonths,
        })
      >
    >
    Function({
      required String houseId,
      required List<BillingMonth> billingMonths,
      required CommitteePaymentMethod method,
      String? bankAccountId,
      int? amountIdr,
      DateTime? paidAtDate,
      String? proofUrl,
      String? proofSha256,
      String? proofDhash,
      String? bankReference,
      String? senderName,
      String? receiverLabel,
      String? notes,
      required String clientOperationId,
    })?
    onCloudRecordCommitteePayment,
    Future<
      AppResult<
        ({
          bool pendingApproval,
          String? approvalId,
          String status,
          int reversedAmountIdr,
        })
      >
    >
    Function(String paymentId, String reason, String clientOperationId)?
    onCloudReverseCommitteePayment,
    Future<AppResult<List<PaymentSubmission>>> Function(String houseId)?
    onCloudFetchPaymentsForHouse,
    Future<void> Function()? onCloudRefreshCommitteePayments,
    Future<AppResult<String>> Function(
      String bankAccountId,
      String category,
      int amountIdr,
      String description,
      String clientOperationId,
    )?
    onCloudRecordOtherIncome,
    Future<AppResult<void>> Function(
      String fromAccountId,
      String toAccountId,
      int amountIdr,
      String note,
      String clientOperationId,
    )?
    onCloudCreateAccountTransfer,
    Future<AppResult<void>> Function(String txId)? onCloudApproveSecondExpense,
    Future<AppResult<void>> Function(String txId, String reason)?
    onCloudRejectSecondExpense,
    Future<AppResult<String>> Function(
      String accountId,
      int statementBalanceIdr,
      String? varianceNote,
      Uint8List? photoBytes,
    )?
    onCloudSubmitReconciliation,
    Future<AppResult<void>> Function(String recId)?
    onCloudMarkReconciliationAudited,
    Future<AppResult<String>> Function(BillingMonth month, String? notes)?
    onCloudCloseMonthlyBook,
    Future<AppResult<void>> Function(String reportId)? onCloudMarkReportAudited,
    Future<AppResult<String>> Function(String paymentId, String reason)?
    onCloudSubmitPaymentDispute,
    Future<AppResult<String>> Function(
      String roundId,
      String guardId,
      String reasonCategory,
      String explanation,
    )?
    onCloudSubmitPatrolDispute,
    Future<AppResult<void>> Function(
      String disputeId,
      bool accept,
      String? decisionNote,
    )?
    onCloudDecidePatrolDispute,
    Future<AppResult<void>> Function(
      String disputeId,
      bool accept,
      String? decisionNote,
    )?
    onCloudDecidePaymentDispute,
    Future<AppResult<String>> Function(
      String name,
      int monthlyAmountIdr,
      BillingMonth startMonth,
      int installmentMonths,
      List<String> targetStatuses,
    )?
    onCloudCreateAdHocFee,
    Future<AppResult<void>> Function(Map<String, dynamic> entries)?
    onCloudUpdateComplexConfig,
    Future<AppResult<void>> Function()? onCloudLockInitialSetup,
    Future<AppResult<void>> Function(bool whatsappReminder)?
    onCloudUpdateNotificationPrefs,
    Future<AppResult<void>> Function(bool enabled)? onCloudSetAnnouncementPush,
    Future<AppResult<void>> Function(String announcementId)?
    onCloudMarkAnnouncementRead,
    Future<AppResult<void>> Function(String assignmentId)?
    onCloudAcknowledgeSchedule,
    Future<AppResult<String>> Function(
      int rating,
      String category,
      String message,
    )?
    onCloudSubmitFeedback,
    Future<AppResult<void>> Function(String visitId)? onCloudAllowGuestVisit,
    Future<AppResult<void>> Function(String packageId, String pickerName)?
    onCloudMarkPackagePickedUp,
    Future<AppResult<String>> Function(
      String? guardId,
      String notes,
      String inventorySummary,
    )?
    onCloudCreateLogbookEntry,
    Future<AppResult<void>> Function(String roundId, String note)?
    onCloudRecordPaperFallback,
    Future<AppResult<String>> Function(
      String houseId,
      String note,
      Uint8List? photoBytes,
      bool suspicious,
      String clientOperationId,
    )?
    onCloudMarkEntrustedChecked,
    Future<AppResult<String>> Function(
      String clientOperationId,
      String houseId,
      DateTime startDateWib,
      DateTime endDateWib,
      String notes,
      String emergencyContact,
    )?
    onCloudSubmitHouseWatch,
    Future<AppResult<void>> Function(String watchId, String newStatus)?
    onCloudCancelHouseWatch,
    void Function(AppException error)? onCloudWriteFailure,
    Future<AppResult<int>> Function({bool forceOnline})? offlineFlushScheduler,
    String? boundGuardId,
    String? activeGuardId,
  }) {
    _offlinePhotoBlobStore = offlinePhotoBlobStore;
    _cloudOfflineFlusher = cloudOfflineFlusher;
    _onCloudUnauthorizedShiftReported = onCloudUnauthorizedShiftReported;
    _onCloudVerifyPayment = onCloudVerifyPayment;
    _onCloudReviewRegistration = onCloudReviewRegistration;
    _onCloudTriggerEmergency = onCloudTriggerEmergency;
    _onCloudResolveEmergency = onCloudResolveEmergency;
    _onCloudPublishAnnouncement = onCloudPublishAnnouncement;
    _onCloudUpdateAnnouncement = onCloudUpdateAnnouncement;
    _onCloudDeleteAnnouncement = onCloudDeleteAnnouncement;
    _onCloudSubmitComplaint = onCloudSubmitComplaint;
    _onCloudRecordExpense = onCloudRecordExpense;
    _onCloudSetGuardPhoto = onCloudSetGuardPhoto;
    _onCloudAssignComplaint = onCloudAssignComplaint;
    _onCloudResolveComplaint = onCloudResolveComplaint;
    _onCloudSubmitExtraActivity = onCloudSubmitExtraActivity;
    _onCloudDecideExtraActivity = onCloudDecideExtraActivity;
    _onCloudReopenComplaint = onCloudReopenComplaint;
    _onCloudAddVehicle = onCloudAddVehicle;
    _onCloudRemoveVehicle = onCloudRemoveVehicle;
    _onCloudRegisterTenant = onCloudRegisterTenant;
    _onCloudUpdateHouseStatus = onCloudUpdateHouseStatus;
    _onCloudMergeHouses = onCloudMergeHouses;
    _onCloudImportHouses = onCloudImportHouses;
    _onCloudRecordPayrollPaid = onCloudRecordPayrollPaid;
    _onCloudRequestCashAdvance = onCloudRequestCashAdvance;
    _onCloudApproveCashAdvance = onCloudApproveCashAdvance;
    _onCloudRejectCashAdvance = onCloudRejectCashAdvance;
    _onCloudRequestLeaveOrSwap = onCloudRequestLeaveOrSwap;
    _onCloudClaimShiftOffer = onCloudClaimShiftOffer;
    _onCloudApproveShiftOffer = onCloudApproveShiftOffer;
    _onCloudSubmitGuardRatings = onCloudSubmitGuardRatings;
    _onCloudUpdateCoordinatorRating = onCloudUpdateCoordinatorRating;
    _onCloudLockMonthlyGuardRatings = onCloudLockMonthlyGuardRatings;
    _onCloudRecordCashPayment = onCloudRecordCashPayment;
    _onCloudReverseCashPayment = onCloudReverseCashPayment;
    _onCloudUploadCommitteePaymentProof = onCloudUploadCommitteePaymentProof;
    _onCloudRecordCommitteePayment = onCloudRecordCommitteePayment;
    _onCloudReverseCommitteePayment = onCloudReverseCommitteePayment;
    _onCloudFetchPaymentsForHouse = onCloudFetchPaymentsForHouse;
    _onCloudRefreshCommitteePayments = onCloudRefreshCommitteePayments;
    _onCloudRecordOtherIncome = onCloudRecordOtherIncome;
    _onCloudCreateAccountTransfer = onCloudCreateAccountTransfer;
    _onCloudApproveSecondExpense = onCloudApproveSecondExpense;
    _onCloudRejectSecondExpense = onCloudRejectSecondExpense;
    _onCloudSubmitReconciliation = onCloudSubmitReconciliation;
    _onCloudMarkReconciliationAudited = onCloudMarkReconciliationAudited;
    _onCloudCloseMonthlyBook = onCloudCloseMonthlyBook;
    _onCloudMarkReportAudited = onCloudMarkReportAudited;
    _onCloudSubmitPaymentDispute = onCloudSubmitPaymentDispute;
    _onCloudSubmitPatrolDispute = onCloudSubmitPatrolDispute;
    _onCloudDecidePatrolDispute = onCloudDecidePatrolDispute;
    _onCloudDecidePaymentDispute = onCloudDecidePaymentDispute;
    _onCloudCreateAdHocFee = onCloudCreateAdHocFee;
    _onCloudUpdateComplexConfig = onCloudUpdateComplexConfig;
    _onCloudLockInitialSetup = onCloudLockInitialSetup;
    _onCloudUpdateNotificationPrefs = onCloudUpdateNotificationPrefs;
    _onCloudSetAnnouncementPush = onCloudSetAnnouncementPush;
    _onCloudMarkAnnouncementRead = onCloudMarkAnnouncementRead;
    _onCloudAcknowledgeSchedule = onCloudAcknowledgeSchedule;
    _onCloudSubmitFeedback = onCloudSubmitFeedback;
    _onCloudAllowGuestVisit = onCloudAllowGuestVisit;
    _onCloudMarkPackagePickedUp = onCloudMarkPackagePickedUp;
    _onCloudCreateLogbookEntry = onCloudCreateLogbookEntry;
    _onCloudRecordPaperFallback = onCloudRecordPaperFallback;
    _onCloudMarkEntrustedChecked = onCloudMarkEntrustedChecked;
    _onCloudSubmitHouseWatch = onCloudSubmitHouseWatch;
    _onCloudCancelHouseWatch = onCloudCancelHouseWatch;
    _onCloudWriteFailure = onCloudWriteFailure;
    _offlineFlushScheduler = offlineFlushScheduler;
    if (boundGuardId != null) _boundGuardId = boundGuardId;
    if (activeGuardId != null) _activeGuardId = activeGuardId;
  }

  /// Applies a freshly fetched remote complex snapshot IN-PLACE onto this
  /// repository instance (`F4.8`). Updating collections in-place lets Realtime
  /// events refresh dashboards, emergency alerts, and active-guard cards
  /// WITHOUT replacing the `KomplekRepository` object or resetting active
  /// navigation, backstack, or open user forms.
  void applyRemoteHydration(KomplekRepository fresh) {
    _remoteHydrationEpoch++;
    _config = fresh._config;
    _currentUser = fresh._currentUser;
    _joinCode = fresh._joinCode;
    _isGuardPostDevice = fresh._isGuardPostDevice;
    _demoAccounts
      ..clear()
      ..addAll(fresh._demoAccounts);
    _invites
      ..clear()
      ..addAll(fresh._invites);
    _serverReadiness = fresh._serverReadiness;
    _houses
      ..clear()
      ..addAll(fresh._houses);
    _vehicles
      ..clear()
      ..addAll(fresh._vehicles);
    _bankAccounts
      ..clear()
      ..addAll(fresh._bankAccounts);
    _feeComponents
      ..clear()
      ..addAll(fresh._feeComponents);
    _bills = List<BillItem>.of(fresh._bills);
    _payments
      ..clear()
      ..addAll(fresh._payments);
    _matchBankMutations();
    _guards
      ..clear()
      ..addAll(fresh._guards);
    _shiftConfigs
      ..clear()
      ..addAll(fresh._shiftConfigs);
    _shiftAssignments
      ..clear()
      ..addAll(fresh._shiftAssignments);
    _attendances
      ..clear()
      ..addAll(fresh._attendances);
    _shiftOffers
      ..clear()
      ..addAll(fresh._shiftOffers);
    _checkpoints
      ..clear()
      ..addAll(fresh._checkpoints);
    _patrolRounds
      ..clear()
      ..addAll(fresh._patrolRounds);
    _extraActivities
      ..clear()
      ..addAll(fresh._extraActivities);
    _pointLedger
      ..clear()
      ..addAll(fresh._pointLedger);
    _cashAdvances
      ..clear()
      ..addAll(fresh._cashAdvances);
    _guardRatings
      ..clear()
      ..addAll(fresh._guardRatings);
    _paidPayslipKeys
      ..clear()
      ..addAll(fresh._paidPayslipKeys);
    _recordedPayslips
      ..clear()
      ..addAll(fresh._recordedPayslips);
    _patrolDisputes
      ..clear()
      ..addAll(fresh._patrolDisputes);
    _paymentDisputes
      ..clear()
      ..addAll(fresh._paymentDisputes);
    _publishedReports
      ..clear()
      ..addAll(fresh._publishedReports);
    _reconciliations
      ..clear()
      ..addAll(fresh._reconciliations);
    _legacyDisputes
      ..clear()
      ..addAll(fresh._legacyDisputes);
    _legacySettings = fresh._legacySettings;
    _initialSetupLocked = fresh._initialSetupLocked;
    if (_initialSetupLocked && _setupCompletedSteps < 11) {
      _setupCompletedSteps = 11;
    }
    _lockedRatingMonths
      ..clear()
      ..addAll(fresh._lockedRatingMonths);
    // Tambah saja, jangan buang: penilaian yang baru dikirim dari HP ini
    // mungkin belum terbaca dari server.
    _ratedHouseMonthKeys.addAll(fresh._ratedHouseMonthKeys);
    _ratedHouseMonthAt.addAll(fresh._ratedHouseMonthAt);
    _transactions
      ..clear()
      ..addAll(fresh._transactions);
    _complaints
      ..clear()
      ..addAll(fresh._complaints);
    _replaceAnnouncements(fresh._announcements);
    _links
      ..clear()
      ..addAll(fresh._links);
    _auditLogs
      ..clear()
      ..addAll(fresh._auditLogs);
    _registrationRequests
      ..clear()
      ..addAll(fresh._registrationRequests);
    _entrustedHouses
      ..clear()
      ..addAll(fresh._entrustedHouses);
    activeEmergencyAlert = _keepUnsentEmergency(fresh.activeEmergencyAlert);
    if (fresh._boundGuardId != null) {
      _boundGuardId = fresh._boundGuardId;
    }
    _activeGuardId = fresh._activeGuardId;
    _overlayPendingOfflinePatrolPhotos();
    _overlayPendingOfflinePayments();
    notifyListeners();
  }

  /// Applies an incremental [SnapshotSlice] update IN-PLACE (`TA-02`),
  /// updating only the collections belonging to the changed slice without
  /// replacing the repository instance or disrupting open screens/forms.
  void applySlicePatch({
    ComplexConfig? config,
    List<UserAccount>? demoAccounts,
    List<ComplexInvite>? invites,
    ComplexReadiness? serverReadiness,
    bool updateServerReadiness = false,
    List<House>? houses,
    List<BankAccount>? bankAccounts,
    List<FeeComponent>? feeComponents,
    List<BillItem>? bills,
    List<PaymentSubmission>? payments,
    List<GuardProfile>? guards,
    List<ShiftConfig>? shiftConfigs,
    List<ShiftAssignment>? shiftAssignments,
    List<ShiftAttendance>? attendances,
    String? openAttendanceGuardId,
    bool updateActiveGuardFromAttendance = false,
    List<ShiftOffer>? shiftOffers,
    List<Checkpoint>? checkpoints,
    List<PatrolRound>? patrolRounds,
    List<ExtraActivitySubmission>? extraActivities,
    List<PointLedgerEntry>? pointLedger,
    List<PatrolDispute>? patrolDisputes,
    List<PaymentDispute>? paymentDisputes,
    List<PublishedFinancialReport>? publishedReports,
    List<AccountReconciliation>? reconciliations,
    List<CashAdvance>? cashAdvances,
    Map<String, Payslip>? recordedPayslips,
    List<GuardMonthlyRatingSummary>? guardRatings,
    Map<String, DateTime>? ratedHouseMonthAt,
    Set<String>? lockedRatingMonths,
    List<TransactionEntry>? transactions,
    List<Complaint>? complaints,
    List<Announcement>? announcements,
    List<ComplexLink>? links,
    List<ResidentRegistrationRequest>? registrationRequests,
    List<EntrustedHouseEntry>? entrustedHouses,
    EmergencyAlert? activeEmergencyAlert,
    bool updateEmergency = false,
    LegacyMigrationSettings? legacySettings,
    List<LegacyBillDispute>? legacyDisputes,
    bool? initialSetupLocked,
  }) {
    // Server data just landed: an optimistic change that fails after this
    // must not roll back to a copy taken before it, which would hide what the
    // server (or another phone) just saved. Failed writes trigger a full
    // reload instead (AppSession._handleCloudWriteFailure).
    _remoteHydrationEpoch++;
    if (legacySettings != null) _legacySettings = legacySettings;
    if (legacyDisputes != null) {
      _legacyDisputes
        ..clear()
        ..addAll(legacyDisputes);
    }
    if (initialSetupLocked != null) {
      _initialSetupLocked = initialSetupLocked;
      if (initialSetupLocked && _setupCompletedSteps < 11) {
        _setupCompletedSteps = 11;
      }
    }
    if (config != null) {
      _config = config;
      if (_currentUser.auditorCanManage != config.auditorCanManage) {
        _currentUser = _currentUser.copyWith(
          auditorCanManage: config.auditorCanManage,
        );
      }
    }
    if (demoAccounts != null) {
      _demoAccounts
        ..clear()
        ..addAll(demoAccounts);
    }
    if (invites != null) {
      _invites
        ..clear()
        ..addAll(invites);
    }
    if (updateServerReadiness) {
      _serverReadiness = serverReadiness;
    }
    if (houses != null) {
      _houses
        ..clear()
        ..addAll(houses);
    }
    if (bankAccounts != null) {
      _bankAccounts
        ..clear()
        ..addAll(bankAccounts);
    }
    if (feeComponents != null) {
      _feeComponents
        ..clear()
        ..addAll(feeComponents);
    }
    if (bills != null) {
      _bills = List<BillItem>.of(bills);
      _overlayPendingOfflinePayments();
    }
    if (payments != null) {
      _payments
        ..clear()
        ..addAll(payments);
      _matchBankMutations();
    }
    if (guards != null) {
      _guards
        ..clear()
        ..addAll(guards);
    }
    if (shiftConfigs != null && shiftConfigs.isNotEmpty) {
      _shiftConfigs
        ..clear()
        ..addAll(shiftConfigs);
    }
    if (shiftAssignments != null) {
      _shiftAssignments
        ..clear()
        ..addAll(shiftAssignments);
    }
    if (attendances != null) {
      _attendances
        ..clear()
        ..addAll(attendances);
    }
    if (updateActiveGuardFromAttendance) {
      if (_isGuardPostDevice) {
        _activeGuardId = openAttendanceGuardId;
      } else if (_boundGuardId != null) {
        _activeGuardId = openAttendanceGuardId == _boundGuardId
            ? openAttendanceGuardId
            : null;
      } else {
        _activeGuardId = null;
      }
    }
    if (shiftOffers != null) {
      _shiftOffers
        ..clear()
        ..addAll(shiftOffers);
    }
    if (checkpoints != null) {
      _checkpoints
        ..clear()
        ..addAll(checkpoints);
    }
    if (patrolRounds != null) {
      _patrolRounds
        ..clear()
        ..addAll(patrolRounds);
      _recountCompletedRounds();
      _overlayPendingOfflinePatrolPhotos();
    }
    if (extraActivities != null) {
      _extraActivities
        ..clear()
        ..addAll(extraActivities);
    }
    if (pointLedger != null) {
      _pointLedger
        ..clear()
        ..addAll(pointLedger);
    }
    if (patrolDisputes != null) {
      _patrolDisputes
        ..clear()
        ..addAll(patrolDisputes);
    }
    if (paymentDisputes != null) {
      _paymentDisputes
        ..clear()
        ..addAll(paymentDisputes);
    }
    if (publishedReports != null) {
      _publishedReports
        ..clear()
        ..addAll(publishedReports);
    }
    if (reconciliations != null) {
      _reconciliations
        ..clear()
        ..addAll(reconciliations);
    }
    if (cashAdvances != null) {
      _cashAdvances
        ..clear()
        ..addAll(cashAdvances);
    }
    if (guardRatings != null) {
      _guardRatings
        ..clear()
        ..addAll(guardRatings);
    }
    if (recordedPayslips != null) {
      _recordedPayslips
        ..clear()
        ..addAll(recordedPayslips);
      _paidPayslipKeys
        ..clear()
        ..addAll(recordedPayslips.keys);
    }
    if (ratedHouseMonthAt != null) {
      _ratedHouseMonthKeys.addAll(ratedHouseMonthAt.keys);
      _ratedHouseMonthAt.addAll(ratedHouseMonthAt);
    }
    if (lockedRatingMonths != null) {
      _lockedRatingMonths
        ..clear()
        ..addAll(lockedRatingMonths);
    }
    if (transactions != null) {
      _transactions
        ..clear()
        ..addAll(transactions);
    }
    if (complaints != null) {
      _complaints
        ..clear()
        ..addAll(complaints);
    }
    if (announcements != null) {
      _replaceAnnouncements(announcements);
    }
    if (links != null) {
      _links
        ..clear()
        ..addAll(links);
    }
    if (registrationRequests != null) {
      _registrationRequests
        ..clear()
        ..addAll(registrationRequests);
    }
    if (entrustedHouses != null) {
      _entrustedHouses
        ..clear()
        ..addAll(entrustedHouses);
    }
    if (updateEmergency) {
      this.activeEmergencyAlert = _keepUnsentEmergency(activeEmergencyAlert);
    }
    notifyListeners();
  }

  /// Keeps "ronde selesai" on each attendance equal to the rounds just loaded,
  /// because the attendance slice may be older than the patrol slice.
  void _recountCompletedRounds() {
    final counts = <String, int>{};
    for (final r in _patrolRounds) {
      if (r.status != PatrolRoundStatus.valid &&
          r.status != PatrolRoundStatus.flagged) {
        continue;
      }
      final key = '${r.assignmentId}|${r.guardId}';
      counts[key] = (counts[key] ?? 0) + 1;
    }
    for (var i = 0; i < _attendances.length; i++) {
      final att = _attendances[i];
      final count = counts['${att.assignmentId}|${att.guardId}'] ?? 0;
      if (count != att.completedRoundsCount) {
        _attendances[i] = att.copyWith(completedRoundsCount: count);
      }
    }
  }

  /// Re-applies every queued offline item over data freshly loaded from the
  /// server (a repository just built from a snapshot).
  void reapplyPendingOfflineItems() {
    _overlayPendingOfflinePatrolPhotos();
    _overlayPendingOfflinePayments();
  }

  /// Keeps bills "menunggu verifikasi" while their payment proof still waits
  /// in the offline queue. Without this, a sync from the server shows them as
  /// unpaid again before the proof is sent, and the resident may pay twice.
  void _overlayPendingOfflinePayments() {
    final pendingMonthsByHouse = <String, Set<BillingMonth>>{};
    for (final item in syncQueue.pendingItems) {
      if (item.type != SyncOperationType.paymentProof) continue;
      final houseId = item.payload['houseId'];
      final months = item.payload['billingMonthsIso'];
      if (houseId is! String || months is! List) continue;
      final set = pendingMonthsByHouse.putIfAbsent(
        houseId,
        () => <BillingMonth>{},
      );
      for (final raw in months) {
        if (raw is! String) continue;
        try {
          set.add(BillingMonth.fromIso(raw));
        } on FormatException {
          // A malformed month is skipped; the rest still apply.
        }
      }
    }
    if (pendingMonthsByHouse.isEmpty) return;
    _bills = _bills.map((bill) {
      final months = pendingMonthsByHouse[bill.houseId];
      if (months != null &&
          months.contains(bill.month) &&
          bill.status == BillStatus.unpaid) {
        return bill.copyWith(status: BillStatus.pendingVerification);
      }
      return bill;
    }).toList();
  }

  /// S-10: Re-applies queued offline patrol photos over hydrated rounds so a
  /// guard does not see 0 photos while a flush is still pending.
  void _overlayPendingOfflinePatrolPhotos() {
    for (final item in syncQueue.pendingItems) {
      if (item.type != SyncOperationType.patrolPhoto) continue;
      final p = item.payload;
      final roundId = p['roundId'] as String?;
      final assignmentId = p['assignmentId'] as String?;
      final roundNumber = (p['roundNumber'] as num?)?.toInt();
      final rIdx = _patrolRounds.indexWhere(
        (r) =>
            (roundId != null && r.id == roundId) ||
            (assignmentId != null &&
                roundNumber != null &&
                r.assignmentId == assignmentId &&
                r.window.roundNumber == roundNumber),
      );
      if (rIdx == -1) continue;
      final round = _patrolRounds[rIdx];
      final sha = (p['photoSha256'] as String?) ?? '';
      final alreadyPresent = round.photos.any(
        (photo) =>
            photo.clientOperationId == item.clientOperationId ||
            (sha.isNotEmpty && photo.photoSha256 == sha),
      );
      if (alreadyPresent) continue;
      final overlayPhoto = PatrolPhotoCapture(
        clientOperationId: item.clientOperationId,
        roundId: round.id,
        checkpointId: (p['checkpointId'] as String?) ?? '',
        guardId: (p['guardId'] as String?) ?? round.guardId,
        photoSha256: sha,
        photoPerceptualSig: (p['photoPerceptualSig'] as String?) ?? '',
        latitude: (p['latitude'] as num?)?.toDouble() ?? 0.0,
        longitude: (p['longitude'] as num?)?.toDouble() ?? 0.0,
        gpsAccuracyMeters: (p['gpsAccuracyMeters'] as num?)?.toDouble() ?? 0.0,
        isMockLocation: p['isMockLocation'] == true,
        clientCapturedAtWib: item.clientCapturedAtWib,
        deviceUptimeMs: item.deviceUptimeMs,
        isOfflineQueued: true,
        isFlagged: p['isFlagged'] == true,
      );
      _patrolRounds[rIdx] = round.copyWith(
        photos: <PatrolPhotoCapture>[...round.photos, overlayPhoto],
      );
    }
  }

  ComplexConfig get config => _config;
  UserAccount get currentUser => _currentUser;
  List<UserAccount> get demoAccounts =>
      UnmodifiableListView<UserAccount>(_demoAccounts);
  AppMode get activeMode => _activeMode;
  List<House> get houses => UnmodifiableListView<House>(_houses);
  List<BankAccount> get bankAccounts =>
      UnmodifiableListView<BankAccount>(_bankAccounts);

  /// Accounts money can still go in or out of, including the cash box.
  List<BankAccount> get activeBankAccounts =>
      _bankAccounts.where((a) => a.isActive).toList(growable: false);

  /// Accounts to show with their balance: an account that was switched off
  /// stays visible only while there is money left in it.
  List<BankAccount> get visibleBankAccounts => _bankAccounts
      .where((a) => a.isActive || a.balanceIdr != 0)
      .toList(growable: false);
  List<FeeComponent> get feeComponents =>
      UnmodifiableListView<FeeComponent>(_feeComponents);
  List<BillItem> get bills => UnmodifiableListView<BillItem>(_bills);
  List<PaymentSubmission> get payments =>
      UnmodifiableListView<PaymentSubmission>(_payments);
  List<BankMutationEntry> get bankMutations =>
      UnmodifiableListView<BankMutationEntry>(_bankMutations);
  List<GuardProfile> get guards => UnmodifiableListView<GuardProfile>(_guards);
  List<ShiftConfig> get shiftConfigs =>
      UnmodifiableListView<ShiftConfig>(_shiftConfigs);
  List<ShiftAssignment> get shiftAssignments =>
      UnmodifiableListView<ShiftAssignment>(_shiftAssignments);
  List<ShiftAttendance> get attendances =>
      UnmodifiableListView<ShiftAttendance>(_attendances);
  List<ShiftOffer> get shiftOffers =>
      UnmodifiableListView<ShiftOffer>(_shiftOffers);

  /// Patrol points. Until the coordinator saves real points ("Lengkapi
  /// nanti"), one virtual point covering the whole complex keeps patrol photos
  /// working from day one.
  List<Checkpoint> get checkpoints => UnmodifiableListView<Checkpoint>(
    _checkpoints.isEmpty
        ? <Checkpoint>[KomplekOnboarding.wholeComplexCheckpoint(_config)]
        : _checkpoints,
  );
  List<PatrolRound> get patrolRounds =>
      UnmodifiableListView<PatrolRound>(_patrolRounds);
  List<ExtraActivitySubmission> get extraActivities =>
      UnmodifiableListView<ExtraActivitySubmission>(_extraActivities);
  List<PointLedgerEntry> get pointLedger =>
      UnmodifiableListView<PointLedgerEntry>(_pointLedger);
  List<GuardMonthlyRatingSummary> get guardRatings =>
      UnmodifiableListView<GuardMonthlyRatingSummary>(_guardRatings);
  List<TransactionEntry> get transactions =>
      UnmodifiableListView<TransactionEntry>(_transactions);
  List<Complaint> get complaints =>
      UnmodifiableListView<Complaint>(_complaints);

  ContentSafetyState _contentSafety = const ContentSafetyState();
  String? _contentSafetyUserId;

  /// Persetujuan syarat dan daftar blokir milik akun yang sedang masuk (0134).
  ContentSafetyState get contentSafety =>
      _contentSafetyUserId == _currentUser.id
      ? _contentSafety
      : const ContentSafetyState();

  set contentSafety(ContentSafetyState value) {
    _contentSafety = value;
    _contentSafetyUserId = _currentUser.id;
    notifyListeners();
  }

  /// Server mengosongkan pengirim keluhan anonim, dan hanya mengirimnya ke
  /// pengirimnya sendiri dan pengurus.
  bool isOwnComplaint(Complaint c) => c.reporterUserId.isNotEmpty
      ? c.reporterUserId == _currentUser.id
      : c.isAnonymous && !isDemoMode && !_currentUser.hasCommitteeRole;

  /// Keluhan di halaman warga: tanpa kiriman yang disembunyikan pengurus dan
  /// tanpa pengirim yang diblokir, yang terbaru di atas. Pengurus melihat
  /// semuanya di halamannya.
  List<Complaint> get residentComplaints {
    final safety = contentSafety;
    return _complaints
        .where(
          (c) =>
              isOwnComplaint(c) ||
              c.isAnonymous ||
              (!c.isHidden && !safety.isBlocked(c.reporterUserId)),
        )
        .toList(growable: false)
      ..sort((a, b) {
        final byTime = b.createdAtWib.compareTo(a.createdAtWib);
        return byTime != 0 ? byTime : b.id.compareTo(a.id);
      });
  }

  /// Foto keluhan ditutup untuk akun ini sampai pengurus menampilkannya.
  bool isComplaintPhotoHeld(Complaint c) =>
      c.needsPhotoReview &&
      !isOwnComplaint(c) &&
      !_currentUser.hasCommitteeRole;

  void updateComplaintModeration(
    String complaintId, {
    PhotoModeration? photo,
    bool? hidden,
  }) {
    final i = _complaints.indexWhere((c) => c.id == complaintId);
    if (i == -1) return;
    _complaints[i] = photo == PhotoModeration.rejected
        ? _complaints[i].withRejectedPhoto()
        : _complaints[i].copyWith(
            beforePhotoModeration: photo,
            isHidden: hidden,
          );
    notifyListeners();
  }

  /// A read mark never goes back: one made on this phone a moment ago may not
  /// be in the server data yet. An edit sent to residents again has a new
  /// version, and that one starts unread.
  void _replaceAnnouncements(List<Announcement> incoming) {
    final readBefore = <(String, int), Set<String>>{
      for (final a in _announcements) (a.id, a.version): a.readHouseIds,
    };
    final merged = <Announcement>[
      for (final a in incoming)
        a.copyWith(
          readHouseIds: <String>{
            ...a.readHouseIds,
            ...?readBefore[(a.id, a.version)],
          },
        ),
    ];
    _announcements
      ..clear()
      ..addAll(merged);
  }

  void removeAnnouncement(String announcementId) {
    _announcements.removeWhere((a) => a.id == announcementId);
    notifyListeners();
  }

  List<Announcement> get announcements =>
      UnmodifiableListView<Announcement>(_announcements);

  /// Published announcements meant for the signed-in resident. The committee
  /// receives every block's announcements from the server, so the block is
  /// checked here too.
  List<Announcement> get residentAnnouncements {
    final houseIds = <String>{..._currentUser.houseIds, currentHouse.id};
    final blocks = <String>{
      currentHouse.block,
      for (final h in _houses)
        if (houseIds.contains(h.id)) h.block,
    };
    return _announcements
        .where((a) => !a.isHeld && a.isForAnyBlock(blocks))
        .toList();
  }

  /// Announcements on the resident's home: every unread one, or the newest
  /// when all are read. An event that is over is left out.
  List<Announcement> get homeAnnouncements {
    final now = nowWib;
    final open = residentAnnouncements.where((a) => !a.hasPassed(now)).toList()
      ..sort((a, b) => b.publishedAtWib.compareTo(a.publishedAtWib));
    final houseId = currentHouse.id;
    final unread = open
        .where((a) => !a.readHouseIds.contains(houseId))
        .toList();
    return unread.isNotEmpty ? unread : open.take(1).toList();
  }

  /// Block names of this complex, for choosing who gets an announcement.
  List<String> get houseBlocks => <String>{
    for (final h in _houses)
      if (h.block.trim().isNotEmpty) h.block,
  }.toList()..sort();
  List<ComplexLink> get links => UnmodifiableListView<ComplexLink>(_links);
  List<GuestVisit> get guestVisits =>
      UnmodifiableListView<GuestVisit>(_guestVisits);
  List<PackageItem> get packages =>
      UnmodifiableListView<PackageItem>(_packages);
  List<LogbookEntry> get logbookEntries =>
      UnmodifiableListView<LogbookEntry>(_logbookEntries);
  List<AuditLogEntry> get auditLogs =>
      UnmodifiableListView<AuditLogEntry>(_auditLogs);
  List<ResidentRegistrationRequest> get registrationRequests =>
      UnmodifiableListView<ResidentRegistrationRequest>(_registrationRequests);
  List<VehicleInfo> get vehicles =>
      UnmodifiableListView<VehicleInfo>(_vehicles);
  List<PaymentDispute> get paymentDisputes =>
      UnmodifiableListView<PaymentDispute>(_paymentDisputes);
  List<PublishedFinancialReport> get publishedReports =>
      UnmodifiableListView<PublishedFinancialReport>(_publishedReports);
  List<PatrolDispute> get patrolDisputes =>
      UnmodifiableListView<PatrolDispute>(_patrolDisputes);
  List<EntrustedHouseEntry> get entrustedHouses =>
      UnmodifiableListView<EntrustedHouseEntry>(_entrustedHouses);
  List<CashAdvance> get cashAdvances =>
      UnmodifiableListView<CashAdvance>(_cashAdvances);
  List<AppFeedbackItem> get feedbackItems =>
      UnmodifiableListView<AppFeedbackItem>(_feedbackItems);
  List<AccountReconciliation> get reconciliations =>
      UnmodifiableListView<AccountReconciliation>(_reconciliations);
  bool get initialSetupLocked => _initialSetupLocked;
  LegacyMigrationSettings get legacySettings => _legacySettings;
  List<LegacyBillDispute> get legacyDisputes =>
      UnmodifiableListView<LegacyBillDispute>(_legacyDisputes);
  int get setupCompletedSteps => _setupCompletedSteps;
  bool isRatingMonthLocked(BillingMonth m) =>
      _lockedRatingMonths.contains(m.isoMonth);
  bool isPayslipPaid(String guardId, BillingMonth m) =>
      _paidPayslipKeys.contains('${guardId}_${m.isoMonth}');

  /// The signed-in person's own house, if it is recorded in this complex.
  /// A committee member whose house is still waiting for approval has none.
  House? get ownHouse {
    for (final id in _currentUser.houseIds) {
      for (final h in _houses) {
        if (h.id == id) return h;
      }
    }
    return null;
  }

  /// The person's pending house request (a committee member's house waits
  /// for another committee member, 0018/0028).
  ResidentRegistrationRequest? get ownPendingHouseRequest {
    for (final r in _registrationRequests) {
      if (r.requesterUserId == _currentUser.id &&
          r.status == RegistrationStatus.pending) {
        return r;
      }
    }
    return null;
  }

  /// The person's newest house request, decided or not.
  ResidentRegistrationRequest? get ownLatestHouseRequest =>
      _registrationRequests
          .where((r) => r.requesterUserId == _currentUser.id)
          .fold<ResidentRegistrationRequest?>(
            null,
            (best, r) =>
                best == null || r.submittedAtWib.isAfter(best.submittedAtWib)
                ? r
                : best,
          );

  /// Only the owner of the house (or a committee member for their own house)
  /// may register a tenant; the server refuses everyone else. An unknown status
  /// is left for the server to decide.
  bool get canRegisterTenant {
    if (isDemoMode) return true;
    final own = ownHouse;
    if (own == null) return false;
    if (_currentUser.canManageCommitteeFeatures) return true;
    final type = own.residentTypes[_currentUser.fullName];
    return type == null || type == HouseMemberType.owner;
  }

  House get currentHouse {
    final own = ownHouse;
    if (own != null) return own;
    // Demo data only: show a sample house. Real accounts never borrow
    // someone else's house (that showed another house's bills as "yours").
    if (isDemoMode && _houses.isNotEmpty) {
      return _houses.firstWhere(
        (h) => h.id == 'house_A12',
        orElse: () => _houses.first,
      );
    }
    return House(
      id: 'house_unassigned',
      complexId: _config.complexId,
      block: '-',
      number: '-',
      gang: '-',
      uniqueCode: 0,
      status: HouseStatus.vacant,
    );
  }

  DateTime get nowWib => _clock();

  static AppFailure<T> _fail<T>(String code, String message) =>
      AppFailure<T>(AppException(code: code, message: message));

  GuardProfile? _guardById(String id) {
    for (final g in _guards) {
      if (g.id == id) return g;
    }
    return null;
  }

  House? _houseById(String id) {
    for (final h in _houses) {
      if (h.id == id) return h;
    }
    return null;
  }

  AppResult<void> _requireActiveCommitteeWriter() {
    if (_currentUser.isReadOnlyCommittee) {
      return const AppFailure(
        AppException(
          code: 'AUDITOR_READ_ONLY',
          message:
              'Pemeriksa kas memiliki akses baca saja dan tidak dapat mengubah data operasional.',
        ),
      );
    }
    if (!_currentUser.hasCommitteeRole) {
      return const AppFailure(
        AppException(
          code: 'UNAUTHORIZED',
          message: 'Aksi ini hanya tersedia untuk pengurus komplek.',
        ),
      );
    }
    return const AppSuccess<void>(null);
  }

  void _appendAudit({
    required String module,
    required String action,
    required String oldValue,
    required String newValue,
    String? actorOverride,
  }) {
    _auditLogs.insert(
      0,
      AuditLogEntry(
        id: 'aud_${DateTime.now().microsecondsSinceEpoch}',
        occurredAtWib: nowWib,
        actorName: actorOverride ?? _currentUser.fullName,
        module: module,
        action: action,
        oldValue: oldValue,
        newValue: newValue,
      ),
    );
  }

  /// Lets the onboarding part file notify listeners (notifyListeners is
  /// protected and cannot be called from an extension).
  void _notify() => notifyListeners();

  void switchDemoAccount(UserAccount user, {AppMode? mode}) {
    _currentUser = user.copyWith(auditorCanManage: _config.auditorCanManage);
    _activeGuardId = null;
    _activeMode = mode ?? AppMode.warga;
    notifyListeners();
  }

  void setAppMode(AppMode mode) {
    if (mode == AppMode.pengurus && !_currentUser.hasCommitteeRole) {
      return;
    }
    _activeMode = mode;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Resident Onboarding, Tenant, Vehicles, Notifications (W02, W03, W05, W06)
  // ---------------------------------------------------------------------------

  AppResult<ResidentRegistrationRequest> submitResidentRegistration({
    required String fullName,
    required String phone,
    required String houseId,
    required HouseMemberType memberType,
    String email = '',
    bool houseRented = false,
  }) {
    final nameError = AppInputValidators.validateFullName(fullName);
    if (nameError != null) {
      return AppFailure(
        AppException(code: 'INVALID_REGISTRATION', message: nameError),
      );
    }
    final phoneError = AppInputValidators.validateIndonesianPhone(
      phone,
      fieldName: 'Nomor WhatsApp',
    );
    if (phoneError != null) {
      return AppFailure(
        AppException(code: 'INVALID_PHONE', message: phoneError),
      );
    }
    final cleanEmail = email.trim();
    if (cleanEmail.isNotEmpty) {
      final emailError = AppInputValidators.validateEmail(cleanEmail);
      if (emailError != null) {
        return AppFailure(
          AppException(code: 'INVALID_EMAIL', message: emailError),
        );
      }
    }

    final cleanName = AppInputValidators.sanitizeText(
      fullName,
      maxLength: AppTextLimits.personName,
    );
    final cleanPhone = AppInputValidators.normalizeIndonesianPhone(phone);
    final house = _houseById(houseId);
    if (house == null) {
      return _fail(
        'HOUSE_NOT_FOUND',
        'Nomor rumah tidak ditemukan. Pilih rumah dari daftar.',
      );
    }
    final alreadyPending = _registrationRequests.any(
      (r) =>
          r.status == RegistrationStatus.pending &&
          r.houseId == house.id &&
          r.phone == cleanPhone,
    );
    if (alreadyPending) {
      return _fail(
        'DUPLICATE_REGISTRATION',
        'Pendaftaran dengan nomor ini untuk Rumah ${house.displayLabel} masih menunggu persetujuan pengurus.',
      );
    }
    final req = ResidentRegistrationRequest(
      id: 'reg_${DateTime.now().microsecondsSinceEpoch}',
      fullName: cleanName,
      phone: cleanPhone,
      email: cleanEmail.isEmpty ? _currentUser.email ?? '' : cleanEmail,
      houseId: house.id,
      houseLabel: house.displayLabel,
      memberType: memberType,
      submittedAtWib: nowWib,
      houseRented: houseRented || memberType == HouseMemberType.tenant,
    );
    _registrationRequests.insert(0, req);
    notifyListeners();
    return AppSuccess(req);
  }

  AppResult<ResidentRegistrationRequest> reviewResidentRegistration({
    required String requestId,
    required bool approve,
    String? rejectionNote,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final idx = _registrationRequests.indexWhere((r) => r.id == requestId);
    if (idx == -1) {
      return const AppFailure(
        AppException(
          code: 'NOT_FOUND',
          message: 'Pendaftaran tidak ditemukan.',
        ),
      );
    }
    final current = _registrationRequests[idx];
    if (current.requesterUserId != null &&
        current.requesterUserId == _currentUser.id) {
      return _fail(
        'SELF_APPROVAL',
        'Pendaftaran rumah Anda sendiri harus disetujui pengurus lain.',
      );
    }
    if (current.status != RegistrationStatus.pending) {
      return _fail(
        'ALREADY_REVIEWED',
        'Pendaftaran ${current.fullName} sudah diproses sebelumnya.',
      );
    }
    if (!approve && (rejectionNote ?? '').trim().length < 5) {
      return _fail(
        'REJECT_REASON_REQUIRED',
        'Tulis alasan penolakan supaya warga tahu yang harus diperbaiki.',
      );
    }
    final prevRequests = List<ResidentRegistrationRequest>.of(
      _registrationRequests,
    );
    final prevHouses = List<House>.of(_houses);
    final epoch = _remoteHydrationEpoch;

    final updated = current.copyWith(
      status: approve
          ? RegistrationStatus.approved
          : RegistrationStatus.rejected,
      reviewedByName: _currentUser.fullName,
      rejectionNote: rejectionNote,
    );
    _registrationRequests[idx] = updated;

    if (approve) {
      if (current.isNewHouse) _createHouseFromRegistration(current);
      final hIdx = _houses.indexWhere((h) => h.id == current.houseId);
      if (hIdx != -1) {
        final house = _houses[hIdx];
        final updatedNames = <String>{
          ...house.residentNames,
          current.fullName,
        }.toList();
        _houses[hIdx] = house.copyWith(
          residentNames: updatedNames,
          residentTypes: <String, HouseMemberType>{
            ...house.residentTypes,
            current.fullName: current.memberType,
          },
          isRegisteredInApp: house.isRegisteredInApp || !current.isOwnerInvited,
          status:
              current.memberType == HouseMemberType.tenant ||
                  current.houseRented
              ? HouseStatus.rented
              : house.status == HouseStatus.vacant
              ? HouseStatus.occupied
              : house.status,
          leaseEndDateWib: current.leaseEndDateWib,
        );
      }
    }

    _appendAudit(
      module: 'registrations',
      action:
          '${approve ? 'Setujui' : 'Tolak'} pendaftaran ${current.fullName} (${current.houseLabel})',
      oldValue: 'Menunggu',
      newValue: approve ? 'Disetujui' : 'Ditolak',
    );
    final cloudReview = _onCloudReviewRegistration;
    if (cloudReview != null) {
      unawaited(
        cloudReview(requestId, approve, rejectionNote).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _registrationRequests
                ..clear()
                ..addAll(prevRequests);
              _houses
                ..clear()
                ..addAll(prevHouses);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    notifyListeners();
    return AppSuccess(updated);
  }

  AppResult<ResidentRegistrationRequest> registerTenantByOwner({
    required String tenantName,
    required String tenantPhone,
    required DateTime leaseEndDateWib,
    String tenantEmail = '',
  }) {
    if (!canRegisterTenant) {
      return _fail(
        'FORBIDDEN',
        'Hanya pemilik rumah yang bisa mendaftarkan penyewa.',
      );
    }
    final house = currentHouse;
    final nameError = AppInputValidators.validateFullName(
      tenantName,
      fieldName: 'Nama penyewa',
    );
    if (nameError != null) {
      return AppFailure(
        AppException(code: 'INVALID_TENANT', message: nameError),
      );
    }
    final phoneError = AppInputValidators.validateIndonesianPhone(
      tenantPhone,
      fieldName: 'Nomor HP penyewa',
    );
    if (phoneError != null) {
      return AppFailure(
        AppException(code: 'INVALID_PHONE', message: phoneError),
      );
    }
    final today = DateTime(nowWib.year, nowWib.month, nowWib.day);
    if (leaseEndDateWib.isBefore(today)) {
      return _fail(
        'INVALID_LEASE_END',
        'Tanggal akhir sewa sudah lewat. Pilih tanggal hari ini atau setelahnya.',
      );
    }
    final cleanEmail = tenantEmail.trim();
    if (cleanEmail.isNotEmpty) {
      final emailError = AppInputValidators.validateEmail(cleanEmail);
      if (emailError != null) {
        return AppFailure(
          AppException(code: 'INVALID_EMAIL', message: emailError),
        );
      }
    }

    final cleanTenantName = AppInputValidators.sanitizeText(
      tenantName,
      maxLength: AppTextLimits.personName,
      singleLine: true,
    );
    final req = ResidentRegistrationRequest(
      id: 'reg_tenant_${DateTime.now().microsecondsSinceEpoch}',
      fullName: '$cleanTenantName (Penyewa)',
      phone: AppInputValidators.normalizeIndonesianPhone(tenantPhone),
      email: cleanEmail,
      houseId: house.id,
      houseLabel: house.displayLabel,
      memberType: HouseMemberType.tenant,
      isOwnerInvited: true,
      houseRented: true,
      leaseEndDateWib: leaseEndDateWib,
      submittedAtWib: nowWib,
    );
    _registrationRequests.insert(0, req);
    _appendAudit(
      module: 'houses',
      action: 'Pemilik ${house.displayLabel} ajukan penyewa $cleanTenantName',
      oldValue: 'Penghuni tetap',
      newValue: 'Menunggu verifikasi penyewa',
    );
    notifyListeners();

    final cloudFn = _onCloudRegisterTenant;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(
          house.id,
          cleanTenantName,
          req.phone,
          leaseEndDateWib,
          cleanEmail.isEmpty ? null : cleanEmail,
        ).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _registrationRequests.removeWhere((r) => r.id == req.id);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(req);
  }

  AppResult<VehicleInfo> addVehicle({
    required String plate,
    required String vehicleType,
    required String label,
  }) {
    final plateError = AppInputValidators.validateLicensePlate(plate);
    if (plateError != null) {
      return AppFailure(
        AppException(code: 'INVALID_PLATE', message: plateError),
      );
    }
    final labelError = AppInputValidators.validateRequiredText(
      label,
      fieldName: 'Merek / model kendaraan',
      minLength: 2,
    );
    if (labelError != null) {
      return AppFailure(
        AppException(code: 'INVALID_VEHICLE', message: labelError),
      );
    }
    final normalized = GuestVisit.normalizePlate(plate);
    if (_vehicles.any((v) => v.plateNormalized == normalized)) {
      return _fail('DUPLICATE_PLATE', 'Nomor polisi ini sudah terdaftar.');
    }
    final vehicle = VehicleInfo(
      id: 'veh_${DateTime.now().microsecondsSinceEpoch}',
      houseId: currentHouse.id,
      plateNormalized: normalized,
      vehicleType: vehicleType,
      label: AppInputValidators.sanitizeText(
        label,
        maxLength: AppTextLimits.shortText,
      ),
    );
    _vehicles.insert(0, vehicle);
    notifyListeners();

    final cloudFn = _onCloudAddVehicle;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(
          currentHouse.id,
          vehicle.plateNormalized,
          vehicle.vehicleType,
          vehicle.label,
        ).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _vehicles.removeWhere((v) => v.id == vehicle.id);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
            return;
          }
          if (_remoteHydrationEpoch != epoch) return;
          final serverId = res.valueOrNull;
          if (serverId != null && serverId.isNotEmpty) {
            final idx = _vehicles.indexWhere((v) => v.id == vehicle.id);
            if (idx != -1) {
              _vehicles[idx] = VehicleInfo(
                id: serverId,
                houseId: vehicle.houseId,
                plateNormalized: vehicle.plateNormalized,
                vehicleType: vehicle.vehicleType,
                label: vehicle.label,
              );
              notifyListeners();
            }
          }
        }),
      );
    }
    return AppSuccess(vehicle);
  }

  AppResult<void> removeVehicle(String vehicleId) {
    final idx = _vehicles.indexWhere((v) => v.id == vehicleId);
    if (idx == -1) {
      return _fail('NOT_FOUND', 'Kendaraan tidak ditemukan.');
    }
    final removed = _vehicles.removeAt(idx);
    notifyListeners();

    final cloudFn = _onCloudRemoveVehicle;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(vehicleId).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _vehicles.insert(idx.clamp(0, _vehicles.length), removed);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return const AppSuccess<void>(null);
  }

  // ---------------------------------------------------------------------------
  // Payments, Verification, Disputes, CSV Mutations, Ad-hoc & Tariffs
  // ---------------------------------------------------------------------------

  static const int maxPaymentRevisions = 3;

  /// AB-08: batas penolakan untuk satu rumah dari semua pengirim.
  static const int maxHousePaymentRevisions = 6;

  /// Number of prior rejected payment submissions for [houseId] covering
  /// [month]. With [submitterId], only counts that sender's proofs. Proofs
  /// the committee has re-opened are not counted.
  int rejectedPaymentCountForMonth(
    String houseId,
    BillingMonth month, {
    String? submitterId,
  }) {
    return _payments
        .where(
          (p) =>
              p.houseId == houseId &&
              p.status == PaymentStatus.rejected &&
              !p.revisionLimitReset &&
              p.months.contains(month) &&
              (submitterId == null || p.submittedByUserId == submitterId),
        )
        .length;
  }

  /// AB-08: true when the current sender (or the house as a whole) has used
  /// up the proof revisions for [month].
  bool paymentRevisionLimitReached(String houseId, BillingMonth month) {
    final me = _currentUser.id;
    return rejectedPaymentCountForMonth(houseId, month, submitterId: me) >=
            maxPaymentRevisions ||
        rejectedPaymentCountForMonth(houseId, month) >=
            maxHousePaymentRevisions;
  }

  /// AB-08: names of people whose proofs were rejected for [month].
  List<String> rejectedPaymentSenders(String houseId, BillingMonth month) {
    final names = <String>{};
    for (final p in _payments) {
      if (p.houseId == houseId &&
          p.status == PaymentStatus.rejected &&
          !p.revisionLimitReset &&
          p.months.contains(month)) {
        names.add(p.submittedByName);
      }
    }
    return names.toList();
  }

  /// Submits a citizen payment proof with OCR check, duplicate proof check,
  /// and sets affected bills to `pendingVerification`.
  /// Remaining dues of [house] for [months], minus the house credit balance.
  int _netDueForMonths(House house, Set<BillingMonth> months) {
    final subtotal = _bills
        .where(
          (b) =>
              b.houseId == house.id &&
              months.contains(b.month) &&
              b.status != BillStatus.paid &&
              b.status != BillStatus.exempt,
        )
        .fold<int>(0, (s, b) => s + b.remainingIdr);
    return (subtotal - house.creditBalanceIdr).clamp(0, subtotal);
  }

  AppResult<PaymentSubmission> submitPayment({
    required House house,
    required List<BillingMonth> selectedMonths,
    required String bankAccountId,
    required int totalTransferIdr,
    required String? rawOcrText,
    required Uint8List? proofImageBytes,
    String? note,
    ImageSignatures? proofSignatures,

    /// Dues portion of [totalTransferIdr]. Pass it when the resident may have
    /// transferred without the house unique code; defaults to
    /// `totalTransferIdr - uniqueCode`.
    int? baseAmountIdr,
    int? proofCheckScore,
    String? proofCheckVerdict,
    List<String>? proofCheckReasons,
  }) {
    if (_houseById(house.id) == null) {
      return _fail('HOUSE_NOT_FOUND', 'Rumah tidak ditemukan.');
    }
    if (proofCheckVerdict == 'not_receipt') {
      return _fail(
        'PROOF_NOT_RECEIPT',
        'Foto yang diunggah sepertinya bukan bukti transfer. Mohon unggah tangkapan layar/struk dari m-banking atau ATM.',
      );
    }
    if (selectedMonths.isEmpty) {
      return _fail(
        'NO_MONTH_SELECTED',
        'Pilih minimal satu bulan tagihan yang dibayar.',
      );
    }
    if (totalTransferIdr <= 0 ||
        totalTransferIdr > AppTextLimits.maxRupiahIdr) {
      return _fail('INVALID_AMOUNT', 'Nominal transfer tidak valid.');
    }
    if (!_bankAccounts.any((a) => a.id == bankAccountId)) {
      return _fail(
        'ACCOUNT_NOT_FOUND',
        'Rekening tujuan tidak ditemukan. Pilih ulang rekening.',
      );
    }
    // Cegah kirim ganda (tombol ditekan dua kali / bulan yang sudah dibayar).
    final blockedMonths = <BillingMonth>{
      for (final b in _bills)
        if (b.houseId == house.id &&
            selectedMonths.contains(b.month) &&
            (b.status == BillStatus.pendingVerification ||
                b.status == BillStatus.paid))
          b.month,
    };
    final payableMonths = <BillingMonth>{
      for (final b in _bills)
        if (b.houseId == house.id &&
            selectedMonths.contains(b.month) &&
            b.status == BillStatus.unpaid)
          b.month,
    };
    if (payableMonths.isEmpty) {
      return _fail(
        blockedMonths.isEmpty ? 'NO_UNPAID_BILL' : 'ALREADY_SUBMITTED',
        blockedMonths.isEmpty
            ? 'Tidak ada tagihan belum lunas pada bulan yang dipilih.'
            : 'Bukti untuk bulan ini sudah dikirim dan sedang/selesai diverifikasi.',
      );
    }
    for (final m in payableMonths) {
      if (paymentRevisionLimitReached(house.id, m)) {
        return _fail(
          'REVISION_LIMIT_REACHED',
          'Batas maksimal $maxPaymentRevisions kali perbaikan bukti untuk bulan ${m.shortLabel} telah tercapai. Hubungi bendahara atau ketua.',
        );
      }
    }
    final cleanNote = AppInputValidators.sanitizeText(
      note,
      maxLength: AppTextLimits.note,
    );
    final parsedOcr = rawOcrText != null
        ? BankOcrNormalizer.parse(rawOcrText)
        : null;
    final proofHashes =
        proofSignatures ??
        (proofImageBytes != null
            ? ImageHasher.computeSignaturesSync(proofImageBytes)
            : null);
    final sha256 = proofHashes?.sha256;
    final sig = proofHashes?.perceptualSig;

    // Kode unik hanya penanda: yang wajib hanya nominal tidak kurang dari
    // tagihan. Bagian kode unik dihitung dari nominal sebenarnya supaya
    // transfer tanpa kode unik tidak dianggap kurang bayar saat diverifikasi.
    final dueIdr = _netDueForMonths(house, payableMonths);
    final split = billingEngine.splitUniqueCode(
      totalTransferIdr: totalTransferIdr,
      dueIdr: dueIdr,
      uniqueCode: house.uniqueCode,
    );
    final baseAmount = (baseAmountIdr ?? split.baseAmountIdr).clamp(
      0,
      totalTransferIdr,
    );
    final uniqueCodePortion = totalTransferIdr - baseAmount;

    final hasRealProof = proofImageBytes != null;
    final ocrStatusLabel = switch (parsedOcr?.status) {
      OcrTransferStatus.succeeded => 'Berhasil',
      OcrTransferStatus.inProgress => 'Dalam proses',
      OcrTransferStatus.failed => 'Gagal',
      OcrTransferStatus.unknown ||
      null => hasRealProof ? 'Perlu cek manual' : 'Berhasil',
    };

    var submission = PaymentSubmission(
      id: 'pay_${DateTime.now().microsecondsSinceEpoch}',
      complexId: _config.complexId,
      houseId: house.id,
      houseLabel: house.displayLabel,
      submittedByUserId: _currentUser.id,
      submittedByName: _currentUser.fullName,
      bankAccountId: bankAccountId,
      months: selectedMonths,
      baseAmountIdr: baseAmount,
      uniqueCodeIdr: uniqueCodePortion,
      totalTransferIdr: totalTransferIdr,
      submittedAtWib: nowWib,
      proofSha256: sha256,
      proofPerceptualSig: sig,
      proofImageBytes: proofImageBytes,
      proofCheckScore: proofCheckScore,
      proofCheckVerdict: proofCheckVerdict,
      proofCheckReasons: proofCheckReasons,
      bankReference:
          parsedOcr?.referenceNumber ?? (hasRealProof ? null : '4482910'),
      ocrAmountIdr:
          parsedOcr?.amountIdr ?? (hasRealProof ? null : totalTransferIdr),
      ocrDateText:
          parsedOcr?.dateText ??
          (hasRealProof ? null : WibDateTime.formatDayMonthYear(nowWib)),
      ocrStatusLabel: ocrStatusLabel,
      note: cleanNote.isEmpty ? null : cleanNote,
    );

    final check = billingEngine.evaluateProofAndMutationMatch(
      candidate: submission,
      historicalSubmissions: _payments,
      bankMutations: _bankMutations,
    );
    final receiptReasons = hasRealProof
        ? _receiptSanityReasons(
            ocrDateText: parsedOcr?.dateText,
            ocrText: rawOcrText ?? '',
            months: selectedMonths,
            bankAccountId: bankAccountId,
          )
        : const <String>[];
    final allReasons = <String>[...check.reasons, ...receiptReasons];
    submission = submission.copyWith(
      isFlaggedSuspicious:
          check.isFlaggedSuspicious || receiptReasons.isNotEmpty,
      suspiciousReason: allReasons.isEmpty ? null : allReasons.join('; '),
      mutationMatched: check.mutationMatched,
    );

    _payments.insert(0, submission);
    _bills = _bills.map((bill) {
      if (bill.houseId == house.id &&
          selectedMonths.contains(bill.month) &&
          bill.status == BillStatus.unpaid) {
        return bill.copyWith(status: BillStatus.pendingVerification);
      }
      return bill;
    }).toList();

    if (_cloudOfflineFlusher != null || !syncQueue.isOnline) {
      final opId = _generateOperationUuid();
      String? blobRef;
      if (_offlinePhotoBlobStore != null &&
          proofImageBytes != null &&
          proofImageBytes.isNotEmpty) {
        blobRef = OfflinePhotoBlobStore.referenceForOperation(opId);
        _pendingBlobWrites[opId] = _offlinePhotoBlobStore!.writeBytes(
          opId,
          proofImageBytes,
        );
      }
      final payload = <String, dynamic>{
        'houseId': house.id,
        'submittedByUserId': _currentUser.id,
        'bankAccountId': bankAccountId,
        'billingMonthsIso': <String>[
          for (final m in selectedMonths)
            '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}-01',
        ],
        'baseAmountIdr': submission.baseAmountIdr,
        'uniqueCodeIdr': submission.uniqueCodeIdr,
        'totalTransferIdr': submission.totalTransferIdr,
        if (submission.proofSha256 != null)
          'proofSha256': submission.proofSha256,
        if (submission.proofPerceptualSig != null)
          'proofDhash': submission.proofPerceptualSig,
        if (submission.bankReference != null)
          'bankReference': submission.bankReference,
        if (submission.ocrAmountIdr != null)
          'ocrAmountIdr': submission.ocrAmountIdr,
        if (submission.ocrStatusLabel != null)
          'ocrStatusKeyword': submission.ocrStatusLabel,
        if (submission.proofCheckScore != null)
          'proofCheckScore': submission.proofCheckScore,
        if (submission.proofCheckVerdict != null)
          'proofCheckVerdict': submission.proofCheckVerdict,
        if (submission.proofCheckReasons != null &&
            submission.proofCheckReasons!.isNotEmpty)
          'proofCheckReasons': submission.proofCheckReasons,
      };
      if (blobRef != null) {
        payload['photoBlobRef'] = blobRef;
      }
      syncQueue.enqueue(
        OfflineSyncItem(
          clientOperationId: opId,
          type: SyncOperationType.paymentProof,
          payload: payload,
          clientCapturedAtWib: nowWib,
          deviceUptimeMs: 0,
          isOfflineQueued: !syncQueue.isOnline,
        ),
      );
      if (syncQueue.isOnline && _cloudOfflineFlusher != null) {
        unawaited(requestOfflineFlush());
      }
    }

    notifyListeners();
    return AppSuccess(submission);
  }

  /// Treasurer flags for a receipt whose OCR date or destination account
  /// does not fit the bills being paid (never blocks the resident).
  List<String> _receiptSanityReasons({
    required String? ocrDateText,
    required String ocrText,
    required List<BillingMonth> months,
    required String bankAccountId,
  }) {
    final reasons = <String>[];
    if (months.isNotEmpty) {
      final oldest = (List<BillingMonth>.from(months)..sort()).first;
      final issue = PaymentProofChecks.checkReceiptDate(
        receiptDate: PaymentProofChecks.parseReceiptDate(ocrDateText),
        now: nowWib,
        oldestBilledMonth: oldest,
      );
      switch (issue) {
        case ReceiptDateIssue.future:
          reasons.add('Tanggal struk ($ocrDateText) di masa depan');
        case ReceiptDateIssue.tooOld:
          reasons.add(
            'Tanggal struk ($ocrDateText) jauh sebelum tagihan ${oldest.shortLabel}',
          );
        case null:
          break;
      }
    }
    final selected = _bankAccounts.where((a) => a.id == bankAccountId);
    if (ocrText.trim().isNotEmpty && selected.isNotEmpty) {
      final other = PaymentProofChecks.otherAccountOnReceipt(
        ocrText: ocrText,
        selected: selected.first,
        accounts: _bankAccounts
            .where((a) => !a.isCashRegister && a.isActive)
            .toList(),
      );
      if (other != null) {
        reasons.add(
          'Struk sepertinya ke rekening ${other.bankName} ${other.accountNumberMasked}, bukan ${selected.first.bankName} ${selected.first.accountNumberMasked}',
        );
      }
    }
    return reasons;
  }

  /// Submits multiple transfer receipt photos in a single grouped verification
  /// packet (`#13`):
  /// - Deduplicates identical photos within the batch via SHA-256
  /// - Flags reused historical receipts or manual OCR nominal edits for admin review
  /// - Smart FIFO allocation across oldest unpaid months when [selectedMonths] is empty
  /// - Sends as ONE grouped submission so Bendahara approves the whole batch in 1 tap.
  AppResult<PaymentSubmission> submitBatchPayment({
    required House house,
    required String bankAccountId,
    required List<ReceiptProofItem> receipts,
    List<BillingMonth> selectedMonths = const <BillingMonth>[],
    String? note,
  }) {
    if (_houseById(house.id) == null) {
      return _fail('HOUSE_NOT_FOUND', 'Rumah tidak ditemukan.');
    }
    if (receipts.isEmpty) {
      return _fail(
        'EMPTY_BATCH',
        'Pilih minimal 1 foto struk pembayaran terlebih dahulu.',
      );
    }
    if (receipts.length > 10) {
      return _fail(
        'BATCH_TOO_LARGE',
        'Maksimal 10 foto struk dalam satu paket pengiriman.',
      );
    }
    if (!_bankAccounts.any((a) => a.id == bankAccountId)) {
      return _fail(
        'ACCOUNT_NOT_FOUND',
        'Rekening tujuan tidak ditemukan. Pilih ulang rekening.',
      );
    }

    // Check internal duplicate photos and invalid amounts.
    final seenHashes = <String>{};
    var combinedTotalIdr = 0;
    var manualEditCount = 0;
    for (final item in receipts) {
      if (item.userAmountIdr <= 0 ||
          item.userAmountIdr > AppTextLimits.maxRupiahIdr) {
        return _fail(
          'INVALID_RECEIPT_AMOUNT',
          'Setiap struk harus memiliki nominal valid (> Rp0).',
        );
      }
      if (!seenHashes.add(item.sha256)) {
        return _fail(
          'DUPLICATE_IN_BATCH',
          'Ada foto struk yang sama dipilih lebih dari sekali. Hapus duplikatnya terlebih dahulu.',
        );
      }
      combinedTotalIdr += item.userAmountIdr;
      if (item.wasManuallyEdited) {
        manualEditCount++;
      }
    }

    // Historical SHA-256 reuse check across single & previous batch items.
    final historicalHashes = <String>{
      for (final p in _payments) ...<String>[
        if (p.proofSha256 != null) p.proofSha256!,
        for (final r in p.receiptItems) r.sha256,
      ],
    };
    final reusedCount = receipts
        .where((r) => historicalHashes.contains(r.sha256))
        .length;

    // Determine payable months (explicit selection or FIFO oldest unpaid bills).
    final unpaidBills =
        _bills
            .where(
              (b) => b.houseId == house.id && b.status == BillStatus.unpaid,
            )
            .toList()
          ..sort((a, b) => a.month.compareTo(b.month));

    final targetMonths = <BillingMonth>[];
    if (selectedMonths.isNotEmpty) {
      for (final m in selectedMonths) {
        if (unpaidBills.any((b) => b.month == m) && !targetMonths.contains(m)) {
          targetMonths.add(m);
        }
      }
    } else {
      var remaining = combinedTotalIdr;
      for (final bill in unpaidBills) {
        if (targetMonths.isEmpty ||
            targetMonths.contains(bill.month) ||
            remaining >= bill.remainingIdr) {
          if (!targetMonths.contains(bill.month)) {
            targetMonths.add(bill.month);
          }
          remaining -= bill.remainingIdr;
          if (remaining <= 0) break;
        }
      }
    }

    if (targetMonths.isEmpty) {
      return _fail(
        'NO_UNPAID_BILL',
        'Tidak ada tagihan belum lunas yang bisa dipasangkan dengan paket struk ini.',
      );
    }
    for (final m in targetMonths) {
      if (paymentRevisionLimitReached(house.id, m)) {
        return _fail(
          'REVISION_LIMIT_REACHED',
          'Batas maksimal $maxPaymentRevisions kali perbaikan bukti untuk bulan ${m.shortLabel} telah tercapai. Hubungi bendahara atau ketua.',
        );
      }
    }

    final cleanNote = AppInputValidators.sanitizeText(
      note,
      maxLength: AppTextLimits.note,
    );
    final first = receipts.first;
    final combinedRefs = receipts
        .map((r) => r.bankReference)
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .toList();
    final combinedOcrTotal = receipts.every((r) => r.ocrAmountIdr != null)
        ? receipts.fold<int>(0, (sum, r) => sum + (r.ocrAmountIdr ?? 0))
        : null;

    final reasons = <String>[];
    if (reusedCount > 0) {
      reasons.add(
        '$reusedCount foto struk sudah pernah dikirim sebelumnya (cek duplikat)',
      );
    }
    if (manualEditCount > 0) {
      reasons.add(
        'Nominal OCR diubah manual pada $manualEditCount struk — mohon cocokan dengan foto',
      );
    }

    final split = billingEngine.splitUniqueCode(
      totalTransferIdr: combinedTotalIdr,
      dueIdr: _netDueForMonths(house, targetMonths.toSet()),
      uniqueCode: house.uniqueCode,
    );
    final baseAmount = split.baseAmountIdr;

    var submission = PaymentSubmission(
      id: 'pay_batch_${DateTime.now().microsecondsSinceEpoch}',
      complexId: _config.complexId,
      houseId: house.id,
      houseLabel: house.displayLabel,
      submittedByUserId: _currentUser.id,
      submittedByName: _currentUser.fullName,
      bankAccountId: bankAccountId,
      months: targetMonths,
      baseAmountIdr: baseAmount,
      uniqueCodeIdr: split.uniqueCodeIdr,
      totalTransferIdr: combinedTotalIdr,
      submittedAtWib: nowWib,
      proofSha256: first.sha256,
      proofPerceptualSig: ImageHasher.perceptualSignatureHex(first.imageBytes),
      proofImageBytes: first.imageBytes,
      bankReference: combinedRefs.isEmpty ? null : combinedRefs.join(', '),
      ocrAmountIdr: combinedOcrTotal,
      ocrDateText: first.ocrDateText,
      ocrStatusLabel: 'Paket ${receipts.length} struk',
      isFlaggedSuspicious: reasons.isNotEmpty,
      suspiciousReason: reasons.isEmpty ? null : reasons.join('; '),
      note: cleanNote.isEmpty
          ? 'Paket gabungan ${receipts.length} struk transfer'
          : cleanNote,
      receiptItems: List<ReceiptProofItem>.unmodifiable(receipts),
    );

    final check = billingEngine.evaluateProofAndMutationMatch(
      candidate: submission,
      historicalSubmissions: _payments,
      bankMutations: _bankMutations,
    );
    final mergedReasons = <String>{
      ...reasons,
      ...check.reasons.where((r) => !reasons.contains(r)),
      for (final r in receipts)
        ..._receiptSanityReasons(
          ocrDateText: r.ocrDateText,
          ocrText: '',
          months: targetMonths,
          bankAccountId: bankAccountId,
        ),
    }.toList();
    submission = submission.copyWith(
      isFlaggedSuspicious: mergedReasons.isNotEmpty,
      suspiciousReason: mergedReasons.isEmpty ? null : mergedReasons.join('; '),
      mutationMatched: check.mutationMatched,
    );

    _payments.insert(0, submission);
    _bills = _bills.map((bill) {
      if (bill.houseId == house.id &&
          targetMonths.contains(bill.month) &&
          bill.status == BillStatus.unpaid) {
        return bill.copyWith(status: BillStatus.pendingVerification);
      }
      return bill;
    }).toList();

    if (_cloudOfflineFlusher != null || !syncQueue.isOnline) {
      final opId = _generateOperationUuid();
      String? blobRef;
      if (_offlinePhotoBlobStore != null && first.imageBytes.isNotEmpty) {
        blobRef = OfflinePhotoBlobStore.referenceForOperation(opId);
        _pendingBlobWrites[opId] = _offlinePhotoBlobStore!.writeBytes(
          opId,
          first.imageBytes,
        );
      }
      // Struk kedua dan seterusnya ikut dikirim, supaya bendahara melihat
      // semua foto, bukan hanya yang pertama.
      final extraRefs = <String>[];
      final extraHashes = <String>[];
      if (_offlinePhotoBlobStore != null) {
        for (var i = 1; i < receipts.length; i++) {
          if (receipts[i].imageBytes.isEmpty) continue;
          final key = '${opId}_${i + 1}';
          extraRefs.add(OfflinePhotoBlobStore.referenceForOperation(key));
          extraHashes.add(receipts[i].sha256);
          _pendingBlobWrites[key] = _offlinePhotoBlobStore!.writeBytes(
            key,
            receipts[i].imageBytes,
          );
        }
      }
      final payload = <String, dynamic>{
        'houseId': house.id,
        'submittedByUserId': _currentUser.id,
        'bankAccountId': bankAccountId,
        'billingMonthsIso': <String>[
          for (final m in targetMonths)
            '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}-01',
        ],
        'baseAmountIdr': submission.baseAmountIdr,
        'uniqueCodeIdr': submission.uniqueCodeIdr,
        'totalTransferIdr': submission.totalTransferIdr,
        'receiptCount': receipts.length,
        'proofSha256': first.sha256,
        if (submission.bankReference != null)
          'bankReference': submission.bankReference,
        if (submission.ocrAmountIdr != null)
          'ocrAmountIdr': submission.ocrAmountIdr,
        'ocrStatusKeyword': submission.ocrStatusLabel,
        if (extraRefs.isNotEmpty) ...<String, dynamic>{
          OfflineSyncQueue.extraBlobRefsKey: extraRefs,
          'extraProofSha256': extraHashes,
        },
      };
      if (blobRef != null) {
        payload['photoBlobRef'] = blobRef;
      }
      syncQueue.enqueue(
        OfflineSyncItem(
          clientOperationId: opId,
          type: SyncOperationType.paymentProof,
          payload: payload,
          clientCapturedAtWib: nowWib,
          deviceUptimeMs: 0,
          isOfflineQueued: !syncQueue.isOnline,
        ),
      );
      if (syncQueue.isOnline && _cloudOfflineFlusher != null) {
        unawaited(requestOfflineFlush());
      }
    }

    notifyListeners();
    return AppSuccess(submission);
  }

  /// Generates an Excel-safe UTF-8 BOM CSV snapshot of the entire complex
  /// (houses/dues, cash ledger, and guard shift logs) as an instant offline
  /// disaster-recovery backup (`#2`, `#3`).
  String exportFullBackupCsv() {
    String csvCell(String raw) {
      var safe = raw.replaceAll('\r', ' ').replaceAll('\n', ' ').trim();
      if (safe.isNotEmpty &&
          (safe.startsWith('=') ||
              safe.startsWith('+') ||
              safe.startsWith('-') ||
              safe.startsWith('@'))) {
        safe = "'$safe";
      }
      return '"${safe.replaceAll('"', '""')}"';
    }

    final buf = StringBuffer('\uFEFF');
    buf.writeln(
      '${csvCell('BACKUP JAGA KOMPLEK')},${csvCell(_config.complexName)},${csvCell('Tanggal WIB')},${csvCell(WibDateTime.formatDayMonthYear(nowWib))}',
    );
    buf.writeln();

    // Section 1: Houses & Dues Status
    final currentMonth = BillingMonth.fromWib(nowWib);
    buf.writeln('SECTION,RUMAH_DAN_TAGIHAN');
    buf.writeln(
      'Rumah,Gang,Penghuni,Status Hunian,Status Bulan Ini,Saldo Deposit (Rp),Jumlah Bulan Belum Lunas',
    );
    for (final h in _houses) {
      final statusNow = houseStatusForMonth(h.id, currentMonth);
      final unpaidCount = _bills
          .where((b) => b.houseId == h.id && b.status == BillStatus.unpaid)
          .length;
      buf.writeln(
        <String>[
          csvCell(h.displayLabel),
          csvCell(h.gang),
          csvCell(h.residentNames.join('; ')),
          csvCell(h.status.label),
          csvCell(statusNow.name),
          csvCell(h.creditBalanceIdr.toString()),
          csvCell(unpaidCount.toString()),
        ].join(','),
      );
    }
    buf.writeln();

    // Section 2: Cash Transactions
    buf.writeln('SECTION,TRANSAKSI_KAS');
    buf.writeln(
      'Tanggal WIB,Rekening,Jenis,Kategori,Nominal (Rp),Keterangan,Dicatat Oleh',
    );
    final accNames = <String, String>{
      for (final a in _bankAccounts) a.id: a.bankName,
    };
    for (final tx in _transactions) {
      buf.writeln(
        <String>[
          csvCell(WibDateTime.formatDayMonthYear(tx.txDateWib)),
          csvCell(accNames[tx.bankAccountId] ?? tx.bankAccountId),
          csvCell(tx.type.name),
          csvCell(tx.category),
          csvCell(tx.amountIdr.toString()),
          csvCell(
            tx.isWaitingSecondApproval
                ? '${tx.description} (menunggu persetujuan kedua, belum mengurangi kas)'
                : tx.description,
          ),
          csvCell(tx.inputByName),
        ].join(','),
      );
    }
    buf.writeln();

    // Section 3: Guard Attendance & Patrol Summary
    buf.writeln('SECTION,ABSENSI_SATPAM');
    buf.writeln('ID Absensi,ID Satpam,Penugasan,Jam Masuk WIB,Status');
    for (final att in _attendances) {
      buf.writeln(
        <String>[
          csvCell(att.id),
          csvCell(att.guardId),
          csvCell(att.assignmentId),
          csvCell(
            '${WibDateTime.formatDayMonthYear(att.loginAtWib)} ${WibDateTime.formatClockWib(att.loginAtWib)}',
          ),
          csvCell(att.logoutAtWib == null ? 'Aktif' : 'Selesai'),
        ].join(','),
      );
    }

    return buf.toString();
  }

  /// Committee verification with non-self-approval guardrail + immutable audit entry.
  AppResult<PaymentSubmission> verifyPayment({
    required String paymentId,
    required bool approve,
    String? rejectionReason,
    String? overrideReason,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final idx = _payments.indexWhere((p) => p.id == paymentId);
    if (idx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Pembayaran tidak ditemukan'),
      );
    }

    final payment = _payments[idx];
    final cleanOverride = overrideReason?.trim() ?? '';
    if (approve && payment.needsDuplicateReview && cleanOverride.length < 5) {
      return _fail(
        'DUPLICATE_REVIEW_REQUIRED',
        'Bukti ini mirip bukti lama. Tulis alasan kenapa tetap disetujui.',
      );
    }
    final result = billingEngine.verifyPayment(
      payment: payment,
      verifier: _currentUser,
      approve: approve,
      rejectionReason: rejectionReason,
      nowWib: nowWib,
    );
    if (result.isFailure) return result;

    final house = _houseById(payment.houseId);
    if (house == null) {
      return _fail('HOUSE_NOT_FOUND', 'Rumah pembayaran tidak ditemukan.');
    }

    final prevPayment = payment;
    final prevHouse = house;
    final prevTouchedBills = <String, BillItem>{
      for (final b in _bills)
        if (b.houseId == payment.houseId) b.id: b,
    };
    final epoch = _remoteHydrationEpoch;
    String? createdTxId;

    final updated = result.valueOrNull!;
    _payments[idx] = updated;
    if (approve) {
      final allocation = billingEngine.allocateMultiMonthPayment(
        house: house,
        allBills: _bills,
        receivedTransferIdr: payment.totalTransferIdr,
        explicitMonthsOrder: payment.months,
      );
      _bills = allocation.updatedBills;

      final hIdx = _houses.indexWhere((h) => h.id == house.id);
      if (hIdx != -1) {
        _houses[hIdx] = _houses[hIdx].copyWith(
          creditBalanceIdr: allocation.remainingCreditBalanceIdr,
        );
      }

      final accIdx = _bankAccounts.indexWhere(
        (a) => a.id == payment.bankAccountId,
      );
      if (accIdx != -1) {
        _bankAccounts[accIdx] = _bankAccounts[accIdx].copyWith(
          balanceIdr:
              _bankAccounts[accIdx].balanceIdr + payment.totalTransferIdr,
        );
      }
      createdTxId = 'tx_${DateTime.now().microsecondsSinceEpoch}';
      _transactions.insert(
        0,
        TransactionEntry(
          id: createdTxId,
          complexId: _config.complexId,
          bankAccountId: payment.bankAccountId,
          type: TransactionType.income,
          category: 'Iuran warga',
          amountIdr: payment.totalTransferIdr,
          txDateWib: nowWib,
          description: 'Iuran ${house.displayLabel} · ${updated.receiptNumber}',
          inputByUserId: _currentUser.id,
          inputByName: _currentUser.fullName,
        ),
      );
    } else {
      _bills = _bills.map((bill) {
        if (bill.houseId == payment.houseId &&
            payment.months.contains(bill.month) &&
            bill.status == BillStatus.pendingVerification) {
          return bill.copyWith(status: BillStatus.unpaid);
        }
        return bill;
      }).toList();
    }

    _appendAudit(
      module: 'payments',
      action:
          '${approve ? 'Terima' : 'Tolak'} pembayaran ${payment.houseLabel}',
      oldValue: 'Menunggu',
      newValue: approve ? 'Lunas' : 'Ditolak',
    );
    final cloudVerify = _onCloudVerifyPayment;
    if (cloudVerify != null) {
      unawaited(
        cloudVerify(
          updated,
          approve,
          approve
              ? (cleanOverride.isEmpty ? null : cleanOverride)
              : rejectionReason,
        ).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final pIdx = _payments.indexWhere((p) => p.id == prevPayment.id);
              if (pIdx != -1) {
                _payments[pIdx] = prevPayment;
              }
              _bills = _bills.map((b) => prevTouchedBills[b.id] ?? b).toList();
              final hRollbackIdx = _houses.indexWhere(
                (h) => h.id == prevHouse.id,
              );
              if (hRollbackIdx != -1) {
                _houses[hRollbackIdx] = prevHouse;
              }
              if (approve) {
                _shiftAccountBalance(
                  payment.bankAccountId,
                  -payment.totalTransferIdr,
                );
              }
              if (createdTxId != null) {
                _transactions.removeWhere((t) => t.id == createdTxId);
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }

    notifyListeners();
    return AppSuccess(updated);
  }

  AppResult<PaymentDispute> submitPaymentDispute({
    required String paymentId,
    required String reason,
  }) {
    final cleanReason = AppInputValidators.sanitizeText(
      reason,
      maxLength: AppTextLimits.note,
    );
    if (cleanReason.length < 10) {
      return _fail(
        'EMPTY_REASON',
        'Jelaskan alasan sanggahan minimal 10 karakter.',
      );
    }
    PaymentSubmission? payment;
    for (final p in _payments) {
      if (p.id == paymentId) payment = p;
    }
    if (payment == null) {
      return _fail('NOT_FOUND', 'Pembayaran tidak ditemukan.');
    }
    if (payment.status != PaymentStatus.rejected) {
      return _fail(
        'NOT_REJECTED',
        'Sanggahan hanya untuk pembayaran yang ditolak.',
      );
    }
    if (_paymentDisputes.any((d) => d.paymentId == payment!.id)) {
      return _fail(
        'DUPLICATE_DISPUTE',
        'Sanggahan untuk pembayaran ini sudah dikirim. Tunggu jawaban bendahara.',
      );
    }
    final dispute = PaymentDispute(
      id: 'pdisp_${DateTime.now().microsecondsSinceEpoch}',
      paymentId: payment.id,
      houseId: payment.houseId,
      houseLabel: payment.houseLabel,
      reason: cleanReason,
      submittedAtWib: nowWib,
    );
    _paymentDisputes.insert(0, dispute);
    _appendAudit(
      module: 'payments',
      action: 'Warga ${payment.houseLabel} sanggah penolakan pembayaran',
      oldValue: 'Ditolak',
      newValue: 'Sanggahan diajukan',
    );
    notifyListeners();

    final cloudFn = _onCloudSubmitPaymentDispute;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(payment.id, cleanReason).then((res) {
          if (res.isSuccess) {
            final sIdx = _paymentDisputes.indexWhere((d) => d.id == dispute.id);
            final serverId = res.valueOrNull ?? '';
            if (sIdx != -1 && serverId.isNotEmpty) {
              _paymentDisputes[sIdx] = dispute.copyWith(id: serverId);
              notifyListeners();
            }
          }
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _paymentDisputes.removeWhere((d) => d.id == dispute.id);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(dispute);
  }

  /// Sanggahan warga atas penolakan bukti bayar ini, bila ada.
  PaymentDispute? paymentDisputeFor(String paymentId) =>
      _paymentDisputes.where((d) => d.paymentId == paymentId).firstOrNull;

  /// Pengurus menjawab sanggahan warga. Diterima: bukti kembali menunggu
  /// verifikasi. Ditolak: alasannya wajib, supaya warga tahu apa yang kurang.
  AppResult<PaymentDispute> decidePaymentDispute({
    required String disputeId,
    required bool accept,
    String? decisionNote,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final idx = _paymentDisputes.indexWhere((d) => d.id == disputeId);
    if (idx == -1) {
      return _fail('NOT_FOUND', 'Sanggahan tidak ditemukan.');
    }
    final current = _paymentDisputes[idx];
    if (current.status != DisputeStatus.pending) {
      return _fail('ALREADY_DECIDED', 'Sanggahan ini sudah dijawab.');
    }
    if (_currentUser.houseIds.contains(current.houseId)) {
      return _fail(
        'SELF_HOUSE',
        'Sanggahan rumah sendiri harus dijawab pengurus lain.',
      );
    }
    final cleanNote = AppInputValidators.sanitizeText(
      decisionNote ?? '',
      maxLength: AppTextLimits.note,
    );
    if (!accept && cleanNote.isEmpty) {
      return _fail(
        'EMPTY_REASON',
        'Tulis alasan supaya warga tahu apa yang harus diperbaiki.',
      );
    }
    final pIdx = _payments.indexWhere((p) => p.id == current.paymentId);
    final prevPayment = pIdx == -1 ? null : _payments[pIdx];
    final prevBills = _bills;
    if (accept && prevPayment != null) {
      if (prevPayment.status != PaymentStatus.rejected) {
        return _fail(
          'INVALID_STATE',
          'Pembayaran ini sudah tidak berstatus ditolak.',
        );
      }
      bool covered(BillItem b) =>
          b.houseId == prevPayment.houseId &&
          prevPayment.months.contains(b.month) &&
          b.status == BillStatus.unpaid;
      if (!_bills.any(covered)) {
        return _fail(
          'NOTHING_TO_PAY',
          'Tagihan bulan itu sudah lunas atau sedang diverifikasi lewat bukti lain. Tolak sanggahan ini dengan penjelasan.',
        );
      }
      _payments[pIdx] = prevPayment.copyWith(status: PaymentStatus.pending);
      _bills = <BillItem>[
        for (final b in _bills)
          covered(b) ? b.copyWith(status: BillStatus.pendingVerification) : b,
      ];
    }
    final updated = current.copyWith(
      status: accept ? DisputeStatus.accepted : DisputeStatus.rejected,
      decisionNote: cleanNote.isEmpty ? null : cleanNote,
      decidedByName: _currentUser.fullName,
    );
    _paymentDisputes[idx] = updated;
    _appendAudit(
      module: 'payments',
      action:
          '${accept ? 'Terima' : 'Tolak'} sanggahan pembayaran ${current.houseLabel}',
      oldValue: 'Sanggahan menunggu',
      newValue: accept ? 'Bukti diperiksa lagi' : cleanNote,
    );
    notifyListeners();

    final cloudFn = _onCloudDecidePaymentDispute;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(disputeId, accept, updated.decisionNote).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final dIdx = _paymentDisputes.indexWhere(
                (d) => d.id == disputeId,
              );
              if (dIdx != -1) _paymentDisputes[dIdx] = current;
              if (prevPayment != null) {
                final rIdx = _payments.indexWhere(
                  (p) => p.id == prevPayment.id,
                );
                if (rIdx != -1) _payments[rIdx] = prevPayment;
                _bills = prevBills;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  String buildWhatsappBillReminderText(House house, BillingMonth month) {
    final monthBills = _bills
        .where(
          (b) =>
              b.houseId == house.id &&
              b.month == month &&
              b.status != BillStatus.paid &&
              b.status != BillStatus.exempt,
        )
        .toList();
    final subtotal = monthBills.fold<int>(0, (s, b) => s + b.remainingIdr);
    final exactTransfer = billingEngine.computeUniqueTransferAmount(
      subtotalIdr: subtotal,
      house: house,
    );
    final primaryBank = _bankAccounts
        .where((a) => a.isActive && !a.isCashRegister)
        .firstOrNull;
    final destination = primaryBank != null
        ? 'ke ${primaryBank.bankName} ${primaryBank.accountNumberMasked} a.n. ${primaryBank.holderName}'
        : 'atau tunai ke pengurus';
    return 'Yth. Bapak/Ibu Rumah ${house.displayLabel} (${_config.complexName}), '
        'tagihan iuran ${month.label} sebesar ${RupiahFormatter.format(subtotal)}. '
        'Mohon transfer tepat ${RupiahFormatter.format(exactTransfer)} (sudah termasuk kode unik rumah ${house.uniqueCodeFormatted}) '
        '$destination sebelum tgl 10. Terima kasih.';
  }

  AppResult<House> updateHouseStatus({
    required String houseId,
    required HouseStatus status,
    VacantFeeMode? vacantFeeMode,
    bool? heirProcess,
    String? agreementNote,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final idx = _houses.indexWhere((h) => h.id == houseId);
    if (idx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Rumah tidak ditemukan.'),
      );
    }
    final oldHouse = _houses[idx];
    final cleanNote = agreementNote == null
        ? null
        : AppInputValidators.sanitizeText(
            agreementNote,
            maxLength: AppTextLimits.note,
          );
    final updated = oldHouse.copyWith(
      status: status,
      vacantFeeMode: vacantFeeMode,
      heirProcess: heirProcess,
      agreementNote: cleanNote,
    );
    _houses[idx] = updated;
    _appendAudit(
      module: 'houses',
      action: 'Ubah status rumah ${oldHouse.displayLabel}',
      oldValue: oldHouse.status.name,
      newValue: status.name,
    );
    notifyListeners();

    final cloudFn = _onCloudUpdateHouseStatus;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(houseId, status, vacantFeeMode, heirProcess, cleanNote).then((
          res,
        ) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final rIdx = _houses.indexWhere((h) => h.id == oldHouse.id);
              if (rIdx != -1) {
                _houses[rIdx] = oldHouse;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  /// Demo / offline counterpart of `update_house_details` (0027): fixes a
  /// mistyped block or number. Bills stay with the house id.
  AppResult<House> updateHouseAddress({
    required String houseId,
    required String block,
    required String number,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final idx = _houses.indexWhere((h) => h.id == houseId);
    if (idx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Rumah tidak ditemukan.'),
      );
    }
    final b = block.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
    var n = number.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    n = n.replaceFirst(RegExp(r'^0+(?=[0-9])'), '');
    if (b.isEmpty || n.isEmpty) {
      return const AppFailure(
        AppException(
          code: 'INVALID_ADDRESS',
          message: 'Isi blok dan nomor rumah.',
        ),
      );
    }
    if (_houses.any(
      (h) =>
          h.id != houseId &&
          h.block.toUpperCase() == b &&
          h.number.toUpperCase() == n,
    )) {
      return const AppFailure(
        AppException(
          code: 'HOUSE_EXISTS',
          message:
              'Rumah dengan blok dan nomor itu sudah ada. Gabungkan rumahnya bila memang sama.',
        ),
      );
    }
    final old = _houses[idx];
    final updated = old.copyWith(
      block: b,
      number: n,
      gang: old.gang == old.block ? b : null,
    );
    _houses[idx] = updated;
    _appendAudit(
      module: 'houses',
      action: 'Ubah alamat rumah ${old.displayLabel}',
      oldValue: old.displayLabel,
      newValue: updated.displayLabel,
    );
    notifyListeners();
    return AppSuccess(updated);
  }

  /// Demo / offline counterpart of `set_my_house` (0028): a committee
  /// member records or fixes their own house from the profile page.
  AppResult<House> setMyHouse({
    required String block,
    required String number,
    required bool rented,
    HouseMemberType memberType = HouseMemberType.owner,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final status = rented ? HouseStatus.rented : HouseStatus.occupied;
    final own = ownHouse;
    if (own != null) {
      final addr = updateHouseAddress(
        houseId: own.id,
        block: block,
        number: number,
      );
      if (addr.isFailure) return addr;
      final updated = updateHouseStatus(houseId: own.id, status: status);
      if (updated.isFailure) return updated;
      final at = _houses.indexWhere((h) => h.id == own.id);
      _houses[at] = _houses[at].copyWith(
        residentTypes: <String, HouseMemberType>{
          ..._houses[at].residentTypes,
          _currentUser.fullName: memberType,
        },
      );
      notifyListeners();
      return AppSuccess(_houses[at]);
    }
    final b = block.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
    var n = number.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    n = n.replaceFirst(RegExp(r'^0+(?=[0-9])'), '');
    if (b.isEmpty || n.isEmpty) {
      return const AppFailure(
        AppException(
          code: 'INVALID_ADDRESS',
          message: 'Isi blok dan nomor rumah.',
        ),
      );
    }
    var idx = _houses.indexWhere(
      (h) =>
          h.block.toUpperCase() == b &&
          h.number.replaceFirst(RegExp(r'^0+(?=[0-9])'), '').toUpperCase() == n,
    );
    if (idx == -1) {
      var code = 1;
      final used = _houses.map((h) => h.uniqueCode).toSet();
      while (used.contains(code)) {
        code++;
      }
      _houses.add(
        House(
          id: 'house_$b$n'.replaceAll(' ', ''),
          complexId: _config.complexId,
          block: b,
          number: n,
          gang: b,
          uniqueCode: code,
          status: status,
          residentNames: <String>[_currentUser.fullName],
          residentTypes: <String, HouseMemberType>{
            _currentUser.fullName: memberType,
          },
        ),
      );
      idx = _houses.length - 1;
    } else {
      final h = _houses[idx];
      _houses[idx] = h.copyWith(
        status: status,
        residentNames: <String>{
          ...h.residentNames,
          _currentUser.fullName,
        }.toList(),
        residentTypes: <String, HouseMemberType>{
          ...h.residentTypes,
          _currentUser.fullName: memberType,
        },
      );
    }
    final house = _houses[idx];
    _currentUser = _currentUser.copyWith(houseIds: <String>[house.id]);
    _appendAudit(
      module: 'houses',
      action: 'Isi rumah sendiri ${house.displayLabel}',
      oldValue: '-',
      newValue: house.displayLabel,
    );
    notifyListeners();
    return AppSuccess(house);
  }

  AppResult<House> mergeHouses({
    required String childHouseId,
    required String targetHouseId,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    if (childHouseId == targetHouseId) {
      return const AppFailure(
        AppException(
          code: 'SAME_HOUSE',
          message: 'Pilih dua rumah yang berbeda untuk digabung.',
        ),
      );
    }
    final childIdx = _houses.indexWhere((h) => h.id == childHouseId);
    final targetIdx = _houses.indexWhere((h) => h.id == targetHouseId);
    if (childIdx == -1 || targetIdx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Rumah tidak ditemukan.'),
      );
    }
    final child = _houses[childIdx];
    final target = _houses[targetIdx];
    if (child.isMergedChild || target.isMergedChild) {
      return const AppFailure(
        AppException(
          code: 'HOUSE_MERGED',
          message: 'Salah satu rumah sudah digabung ke rumah lain.',
        ),
      );
    }
    _houses[childIdx] = child.copyWith(
      mergedIntoHouseId: target.id,
      agreementNote: 'Digabung dengan ${target.displayLabel} (bayar 1 iuran)',
    );
    // AB-26: old unpaid bills stay; another committee member decides
    // whether to write them off when approving the merge.
    _appendAudit(
      module: 'houses',
      action: 'Gabungkan rumah ${child.displayLabel} ke ${target.displayLabel}',
      oldValue: 'Terpisah',
      newValue: 'Gabung (${target.displayLabel})',
    );
    notifyListeners();

    final cloudFn = _onCloudMergeHouses;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(childHouseId, targetHouseId).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final rollbackIdx = _houses.indexWhere((h) => h.id == child.id);
              if (rollbackIdx != -1) {
                _houses[rollbackIdx] = child;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(_houses[childIdx]);
  }

  AppResult<PaymentSubmission> recordCashPaymentByCommittee({
    required String houseId,
    required BillingMonth month,
    int? amountIdr,
    DateTime? paidAtWib,
    String? receiverLabel,
    String? notes,
    String? clientOperationId,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final house = _houseById(houseId);
    if (house == null) {
      return _fail('HOUSE_NOT_FOUND', 'Rumah tidak ditemukan.');
    }
    final unpaid = _bills
        .where(
          (b) =>
              b.houseId == house.id &&
              b.month == month &&
              b.status != BillStatus.paid &&
              b.status != BillStatus.exempt,
        )
        .toList();
    if (unpaid.isEmpty) {
      return const AppFailure(
        AppException(
          code: 'NO_UNPAID_BILL',
          message: 'Tidak ada tagihan belum lunas pada bulan tersebut.',
        ),
      );
    }
    final remainingDue = unpaid.fold<int>(0, (s, b) => s + b.remainingIdr);
    final cashAmount = amountIdr ?? remainingDue;
    if (cashAmount <= 0) {
      return _fail(
        'INVALID_AMOUNT',
        'Nominal pembayaran tunai harus lebih dari Rp0.',
      );
    }
    final todayWib = DateTime(nowWib.year, nowWib.month, nowWib.day);
    final effectivePaidDate = paidAtWib == null
        ? nowWib
        : DateTime(paidAtWib.year, paidAtWib.month, paidAtWib.day, 12);
    if (DateTime(
      effectivePaidDate.year,
      effectivePaidDate.month,
      effectivePaidDate.day,
    ).isAfter(todayWib)) {
      return _fail(
        'INVALID_DATE',
        'Tanggal terima bayar tunai tidak boleh di masa depan.',
      );
    }

    BankAccount? cashAcc;
    for (final a in _bankAccounts) {
      if (a.isCashRegister) {
        cashAcc = a;
        break;
      }
    }
    if (cashAcc == null) {
      return _fail(
        'NO_CASH_ACCOUNT',
        'Belum ada akun Kas tunai. Tambahkan di Pengaturan rekening dulu.',
      );
    }

    final sanitizedReceiver = AppInputValidators.sanitizeText(
      receiverLabel,
      maxLength: AppTextLimits.personName,
      singleLine: true,
    );
    final cleanReceiver = sanitizedReceiver.isEmpty
        ? _currentUser.fullName
        : sanitizedReceiver;
    final cleanNotes = AppInputValidators.sanitizeText(
      notes,
      maxLength: AppTextLimits.note,
    );
    final opId = clientOperationId ?? _generateOperationUuid();
    final status = cashAmount < remainingDue
        ? PaymentStatus.underpaid
        : PaymentStatus.approved;

    final prevHouse = house;
    final prevTouchedBills = <String, BillItem>{
      for (final b in _bills)
        if (b.houseId == house.id && b.month == month) b.id: b,
    };
    final prevCashAcc = cashAcc;
    final epoch = _remoteHydrationEpoch;

    final submission = PaymentSubmission(
      id: 'cash_${DateTime.now().microsecondsSinceEpoch}',
      complexId: _config.complexId,
      houseId: house.id,
      houseLabel: house.displayLabel,
      submittedByUserId: _currentUser.id,
      submittedByName: '$cleanReceiver (Tunai)',
      bankAccountId: cashAcc.id,
      months: <BillingMonth>[month],
      baseAmountIdr: cashAmount,
      uniqueCodeIdr: 0,
      totalTransferIdr: cashAmount,
      submittedAtWib: effectivePaidDate,
      status: status,
      verifiedByUserId: _currentUser.id,
      verifiedByName: cleanReceiver,
      verifiedAtWib: nowWib,
      receiptNumber:
          'TUNAI-${month.year}${month.month.toString().padLeft(2, '0')}-${house.displayLabel}-${DateTime.now().millisecondsSinceEpoch % 10000}',
      note: cleanNotes.isEmpty ? null : cleanNotes,
      paymentChannel: PaymentChannel.committeeCash,
      recordedByCommittee: true,
      paidAtDateWib: DateTime(
        effectivePaidDate.year,
        effectivePaidDate.month,
        effectivePaidDate.day,
      ),
      receiverLabel: cleanReceiver,
    );
    _payments.insert(0, submission);

    // Allocate cash amount directly across unpaid bills for that month (no unique code stripping).
    var remainingToAlloc = cashAmount;
    final updatedBills = <BillItem>[];
    for (final b in _bills) {
      if (b.houseId == house.id &&
          b.month == month &&
          b.status != BillStatus.paid &&
          b.status != BillStatus.exempt) {
        final needed = b.remainingIdr;
        final alloc = remainingToAlloc >= needed
            ? needed
            : (remainingToAlloc > 0 ? remainingToAlloc : 0);
        remainingToAlloc -= alloc;
        final nextPaid = b.paidAmountIdr + alloc;
        updatedBills.add(
          b.copyWith(
            paidAmountIdr: nextPaid,
            status: nextPaid >= b.amountIdr
                ? BillStatus.paid
                : BillStatus.unpaid,
          ),
        );
      } else {
        updatedBills.add(b);
      }
    }
    _bills = updatedBills;

    if (remainingToAlloc > 0) {
      final hIdx = _houses.indexWhere((h) => h.id == house.id);
      if (hIdx != -1) {
        _houses[hIdx] = _houses[hIdx].copyWith(
          creditBalanceIdr: _houses[hIdx].creditBalanceIdr + remainingToAlloc,
        );
      }
    }

    final accIdx = _bankAccounts.indexWhere((a) => a.id == cashAcc!.id);
    _bankAccounts[accIdx] = _bankAccounts[accIdx].copyWith(
      balanceIdr: _bankAccounts[accIdx].balanceIdr + cashAmount,
    );
    final createdTxId = 'tx_${DateTime.now().microsecondsSinceEpoch}';
    _transactions.insert(
      0,
      TransactionEntry(
        id: createdTxId,
        complexId: _config.complexId,
        bankAccountId: cashAcc.id,
        type: TransactionType.income,
        category: 'Iuran tunai',
        amountIdr: cashAmount,
        txDateWib: effectivePaidDate,
        description:
            'Bayar tunai ${house.displayLabel} (${month.shortLabel}) · $cleanReceiver'
            '${cleanNotes.isEmpty ? '' : ' · $cleanNotes'}',
        inputByUserId: _currentUser.id,
        inputByName: _currentUser.fullName,
      ),
    );
    _appendAudit(
      module: 'payments',
      action: 'Catat bayar tunai ${house.displayLabel} (${month.shortLabel})',
      oldValue: 'Sisa tagihan ${RupiahFormatter.format(remainingDue)}',
      newValue:
          '${status == PaymentStatus.underpaid ? 'Kurang bayar' : 'Lunas'} (${RupiahFormatter.format(cashAmount)})',
    );
    notifyListeners();

    final cloudFn = _onCloudRecordCashPayment;
    if (cloudFn != null && !isDemoMode) {
      unawaited(
        cloudFn(
          houseId,
          month,
          amountIdr: cashAmount,
          paidAtDate: effectivePaidDate,
          receiverLabel: cleanReceiver,
          notes: cleanNotes.isEmpty ? null : cleanNotes,
          clientOperationId: opId,
        ).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _payments.removeWhere((p) => p.id == submission.id);
              _bills = _bills.map((b) => prevTouchedBills[b.id] ?? b).toList();
              final hRollbackIdx = _houses.indexWhere(
                (h) => h.id == prevHouse.id,
              );
              if (hRollbackIdx != -1) {
                _houses[hRollbackIdx] = prevHouse;
              }
              final aRollbackIdx = _bankAccounts.indexWhere(
                (a) => a.id == prevCashAcc.id,
              );
              if (aRollbackIdx != -1) {
                _bankAccounts[aRollbackIdx] = prevCashAcc;
              }
              _transactions.removeWhere((t) => t.id == createdTxId);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          } else if (res.valueOrNull != null &&
              res.valueOrNull!.trim().isNotEmpty &&
              _remoteHydrationEpoch == epoch) {
            final idx = _payments.indexWhere((p) => p.id == submission.id);
            if (idx != -1) {
              _payments[idx] = PaymentSubmission(
                id: res.valueOrNull!.trim(),
                complexId: submission.complexId,
                houseId: submission.houseId,
                houseLabel: submission.houseLabel,
                submittedByUserId: submission.submittedByUserId,
                submittedByName: submission.submittedByName,
                bankAccountId: submission.bankAccountId,
                months: submission.months,
                baseAmountIdr: submission.baseAmountIdr,
                uniqueCodeIdr: submission.uniqueCodeIdr,
                totalTransferIdr: submission.totalTransferIdr,
                submittedAtWib: submission.submittedAtWib,
                status: submission.status,
                verifiedByUserId: submission.verifiedByUserId,
                verifiedByName: submission.verifiedByName,
                verifiedAtWib: submission.verifiedAtWib,
                receiptNumber: submission.receiptNumber,
                note: submission.note,
              );
              notifyListeners();
            }
          }
        }),
      );
    }
    return AppSuccess(submission);
  }

  AppResult<PaymentSubmission> reverseCashPaymentByCommittee({
    required String paymentId,
    required String reason,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final cleanReason = AppInputValidators.sanitizeText(
      reason,
      maxLength: AppTextLimits.note,
    );
    if (cleanReason.length < 3) {
      return _fail('REASON_REQUIRED', 'Isi alasan pembatalan minimal 3 huruf.');
    }

    final idx = _payments.indexWhere((p) => p.id == paymentId);
    if (idx == -1) {
      return _fail('PAYMENT_NOT_FOUND', 'Data pembayaran tidak ditemukan.');
    }
    final pay = _payments[idx];
    final isCash =
        (pay.receiptNumber ?? '').startsWith('TUNAI-') ||
        (pay.receiptNumber ?? '').startsWith('KWT-TUNAI-') ||
        pay.submittedByName.contains('(Tunai)');
    if (!isCash) {
      return _fail(
        'NOT_CASH_PAYMENT',
        'Hanya pencatatan bayar tunai yang dapat dibatalkan lewat menu ini.',
      );
    }
    if (pay.status == PaymentStatus.reversed) {
      return _fail(
        'ALREADY_REVERSED',
        'Pencatatan bayar tunai ini sudah dibatalkan sebelumnya.',
      );
    }
    final recordedAt = pay.verifiedAtWib ?? pay.submittedAtWib;
    if (nowWib.difference(recordedAt) > const Duration(hours: 24)) {
      return _fail(
        'REVERSAL_WINDOW_EXPIRED',
        'Pembatalan pencatatan tunai hanya bisa dilakukan dalam 24 jam setelah dicatat.',
      );
    }

    final prevTouchedBills = <String, BillItem>{
      for (final b in _bills)
        if (b.houseId == pay.houseId && pay.months.contains(b.month)) b.id: b,
    };
    final hIdx = _houses.indexWhere((h) => h.id == pay.houseId);
    final prevHouse = hIdx == -1 ? null : _houses[hIdx];
    final accIdx = _bankAccounts.indexWhere((a) => a.id == pay.bankAccountId);
    final prevAccount = accIdx == -1 ? null : _bankAccounts[accIdx];
    final epoch = _remoteHydrationEpoch;

    // Reverse bill allocations for the payment's months (newest/highest paid first).
    var toRestore = pay.totalTransferIdr;
    if (hIdx != -1 && _houses[hIdx].creditBalanceIdr > 0) {
      final monthTotal = _bills
          .where(
            (b) => b.houseId == pay.houseId && pay.months.contains(b.month),
          )
          .fold<int>(0, (s, b) => s + b.paidAmountIdr);
      if (toRestore > monthTotal) {
        final surplusUsed = toRestore - monthTotal;
        final deduct = surplusUsed.clamp(0, _houses[hIdx].creditBalanceIdr);
        _houses[hIdx] = _houses[hIdx].copyWith(
          creditBalanceIdr: _houses[hIdx].creditBalanceIdr - deduct,
        );
        toRestore -= deduct;
      }
    }

    final nextBills = <BillItem>[];
    for (final b in _bills) {
      if (b.houseId == pay.houseId &&
          pay.months.contains(b.month) &&
          b.paidAmountIdr > 0 &&
          toRestore > 0) {
        final deduct = toRestore >= b.paidAmountIdr
            ? b.paidAmountIdr
            : toRestore;
        toRestore -= deduct;
        final nextPaid = b.paidAmountIdr - deduct;
        nextBills.add(
          b.copyWith(
            paidAmountIdr: nextPaid,
            status: nextPaid >= b.amountIdr
                ? BillStatus.paid
                : BillStatus.unpaid,
          ),
        );
      } else {
        nextBills.add(b);
      }
    }
    _bills = nextBills;

    if (accIdx != -1) {
      _bankAccounts[accIdx] = _bankAccounts[accIdx].copyWith(
        balanceIdr: _bankAccounts[accIdx].balanceIdr - pay.totalTransferIdr,
      );
    }

    final reversed = pay.copyWith(
      status: PaymentStatus.reversed,
      rejectionReason: cleanReason,
      verifiedByUserId: _currentUser.id,
      verifiedByName: _currentUser.fullName,
      verifiedAtWib: nowWib,
    );
    _payments[idx] = reversed;

    final revTxId = 'tx_rev_${DateTime.now().microsecondsSinceEpoch}';
    _transactions.insert(
      0,
      TransactionEntry(
        id: revTxId,
        complexId: _config.complexId,
        bankAccountId: pay.bankAccountId,
        type: TransactionType.expense,
        category: 'Pembatalan Iuran Tunai',
        amountIdr: pay.totalTransferIdr,
        txDateWib: nowWib,
        description: 'Pembatalan bayar tunai ${pay.houseLabel} · $cleanReason',
        inputByUserId: _currentUser.id,
        inputByName: _currentUser.fullName,
      ),
    );
    _appendAudit(
      module: 'payments',
      action: 'Batalkan bayar tunai ${pay.houseLabel}',
      oldValue:
          '${pay.status.name} (${RupiahFormatter.format(pay.totalTransferIdr)})',
      newValue: 'Dibatalkan ($cleanReason)',
    );
    notifyListeners();

    final cloudFn = _onCloudReverseCashPayment;
    if (cloudFn != null && !isDemoMode) {
      final opId = _generateOperationUuid();
      unawaited(
        cloudFn(paymentId, cleanReason, opId).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final pRollbackIdx = _payments.indexWhere((p) => p.id == pay.id);
              if (pRollbackIdx != -1) {
                _payments[pRollbackIdx] = pay;
              }
              _bills = _bills.map((b) => prevTouchedBills[b.id] ?? b).toList();
              if (prevHouse != null) {
                final hRollbackIdx = _houses.indexWhere(
                  (h) => h.id == prevHouse.id,
                );
                if (hRollbackIdx != -1) {
                  _houses[hRollbackIdx] = prevHouse;
                }
              }
              if (prevAccount != null) {
                final aRollbackIdx = _bankAccounts.indexWhere(
                  (a) => a.id == prevAccount.id,
                );
                if (aRollbackIdx != -1) {
                  _bankAccounts[aRollbackIdx] = prevAccount;
                }
              }
              _transactions.removeWhere((t) => t.id == revTxId);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(reversed);
  }

  /// True when [houseId] belongs to the currently signed-in user (`SELF_HOUSE`).
  bool isCurrentUserHouse(String houseId) =>
      _currentUser.houseIds.contains(houseId);

  /// Count of distinct active executive committee accounts known locally
  /// (used for `AB-08` / `AB-26` guardrails in demo mode and UI hints).
  int get activeExecutiveCommitteeCount {
    final ids = <String>{};
    if (_currentUser.canManageCommitteeFeatures) {
      ids.add(_currentUser.id);
    }
    for (final acc in _demoAccounts) {
      if (acc.canManageCommitteeFeatures) {
        ids.add(acc.id);
      }
    }
    return ids.length;
  }

  static String? _normalizeBankRefForDedup(String? raw) {
    final cleaned = (raw ?? '')
        .replaceAll(RegExp(r'[^A-Za-z0-9]'), '')
        .toUpperCase();
    if (cleaned.length < 6 || !RegExp(r'[0-9]').hasMatch(cleaned)) {
      return null;
    }
    return cleaned;
  }

  static PaymentStatus _parsePaymentStatusCode(String raw) => switch (raw) {
    'approved' => PaymentStatus.approved,
    'rejected' => PaymentStatus.rejected,
    'underpaid' => PaymentStatus.underpaid,
    'reversed' => PaymentStatus.reversed,
    _ => PaymentStatus.pending,
  };

  /// Fetches payment history for a single [houseId] (`CI-08` / `CI-10`).
  ///
  /// In live cloud mode this queries `public.payments` filtered by `house_id`
  /// so large complexes with >500 total payments still show complete house
  /// history in `P04` and the 24-hour committee reversal list.
  Future<AppResult<List<PaymentSubmission>>> fetchPaymentsForHouse(
    String houseId,
  ) async {
    final cloudFetch = _onCloudFetchPaymentsForHouse;
    if (!isDemoMode && cloudFetch != null) {
      final res = await cloudFetch(houseId);
      if (res.isFailure) return AppFailure(res.errorOrNull!);
      final fetched = res.valueOrNull ?? const <PaymentSubmission>[];
      final existingBytesById = <String, Uint8List>{
        for (final p in _payments)
          if (p.houseId == houseId && p.proofImageBytes != null)
            p.id: p.proofImageBytes!,
      };
      final merged =
          fetched
              .map(
                (p) =>
                    existingBytesById.containsKey(p.id) &&
                        p.proofImageBytes == null
                    ? p.copyWith(proofImageBytes: existingBytesById[p.id])
                    : p,
              )
              .toList()
            ..sort((a, b) => b.submittedAtWib.compareTo(a.submittedAtWib));
      final fetchedIds = merged.map((p) => p.id).toSet();
      _payments
        ..removeWhere((p) => p.houseId == houseId && fetchedIds.contains(p.id))
        ..addAll(merged)
        ..sort((a, b) => b.submittedAtWib.compareTo(a.submittedAtWib));
      notifyListeners();
      return AppSuccess<List<PaymentSubmission>>(
        List<PaymentSubmission>.unmodifiable(merged),
      );
    }

    final local = _payments.where((p) => p.houseId == houseId).toList()
      ..sort((a, b) => b.submittedAtWib.compareTo(a.submittedAtWib));
    return AppSuccess<List<PaymentSubmission>>(
      List<PaymentSubmission>.unmodifiable(local),
    );
  }

  /// Unified committee payment recording for both WhatsApp bank transfers and
  /// cash payments (`CI-03` / `CI-10`).
  ///
  /// Supports multi-month selection, `KP-1` (photo OR bank reference for bank
  /// transfer), `SELF_HOUSE` guard, `BOOK_CLOSED`, `underpaid`, `house_credits`
  /// (`AB-08`), and full idempotency via [clientOperationId].
  Future<AppResult<CommitteePaymentOutcome>> recordCommitteePayment({
    required String houseId,
    required List<BillingMonth> billingMonths,
    required CommitteePaymentMethod method,
    String? bankAccountId,
    int? amountIdr,
    DateTime? paidAtWib,
    Uint8List? proofImageBytes,
    String? proofStoragePath,
    String? bankReference,
    String? senderName,
    String? receiverLabel,
    String? notes,
    String? clientOperationId,
  }) async {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final house = _houseById(houseId);
    if (house == null) {
      return _fail('CROSS_COMPLEX', 'Rumah tidak ditemukan di komplek ini.');
    }
    if (house.mergedIntoHouseId != null) {
      return _fail(
        'HOUSE_MERGED',
        'Rumah ini sudah digabungkan ke rumah lain.',
      );
    }
    if (isCurrentUserHouse(house.id)) {
      return _fail(
        'SELF_HOUSE',
        'Ini rumah Anda sendiri. Minta pengurus lain yang mencatat pembayarannya.',
      );
    }

    final uniqueMonths = billingMonths.toSet().toList()
      ..sort((a, b) {
        final y = a.year.compareTo(b.year);
        return y != 0 ? y : a.month.compareTo(b.month);
      });
    if (uniqueMonths.isEmpty) {
      return _fail('NO_MONTH_SELECTED', 'Pilih minimal satu bulan tagihan.');
    }
    if (uniqueMonths.length > 24) {
      return _fail(
        'TOO_MANY_MONTHS',
        'Maksimal 24 bulan dalam satu kali pencatatan.',
      );
    }

    final todayWib = DateTime(nowWib.year, nowWib.month, nowWib.day);
    final effectivePaidDateOnly = paidAtWib == null
        ? todayWib
        : DateTime(paidAtWib.year, paidAtWib.month, paidAtWib.day);
    if (effectivePaidDateOnly.isAfter(todayWib)) {
      return _fail(
        'INVALID_DATE',
        'Tanggal penerimaan dana tidak boleh di masa depan.',
      );
    }
    final paidMonth = BillingMonth(
      effectivePaidDateOnly.year,
      effectivePaidDateOnly.month,
    );
    if (_publishedReports.any(
      (r) => !r.isAnnual && r.periodMonth == paidMonth,
    )) {
      return _fail(
        'BOOK_CLOSED',
        'Buku kas bulan tersebut sudah ditutup. Catat pada bulan yang masih terbuka dan tuliskan tanggal mutasi asli di catatan.',
      );
    }

    BankAccount? targetAccount;
    if (method == CommitteePaymentMethod.transfer) {
      if (bankAccountId == null || bankAccountId.trim().isEmpty) {
        return _fail(
          'INVALID_BANK_ACCOUNT',
          'Pilih rekening bank tujuan transfer.',
        );
      }
      for (final a in _bankAccounts) {
        if (a.id == bankAccountId.trim() && a.isActive && !a.isCashRegister) {
          targetAccount = a;
          break;
        }
      }
      if (targetAccount == null) {
        return _fail(
          'INVALID_BANK_ACCOUNT',
          'Rekening tujuan tidak valid, tidak aktif, atau merupakan akun kas tunai.',
        );
      }
    } else {
      if (bankAccountId != null && bankAccountId.trim().isNotEmpty) {
        for (final a in _bankAccounts) {
          if (a.id == bankAccountId.trim() && a.isActive && a.isCashRegister) {
            targetAccount = a;
            break;
          }
        }
      } else {
        for (final a in _bankAccounts) {
          if (a.isActive && a.isCashRegister) {
            targetAccount = a;
            break;
          }
        }
      }
      if (targetAccount == null) {
        return _fail(
          'INVALID_BANK_ACCOUNT',
          'Akun kas tunai komplek tidak ditemukan atau sudah tidak aktif.',
        );
      }
    }

    final cleanRef = AppInputValidators.sanitizeText(
      bankReference,
      maxLength: 120,
      singleLine: true,
    );
    final cleanProofPath = (proofStoragePath ?? '').trim();
    final hasBytes = proofImageBytes != null && proofImageBytes.isNotEmpty;
    if (method == CommitteePaymentMethod.transfer &&
        !hasBytes &&
        cleanProofPath.isEmpty &&
        cleanRef.length < 3) {
      return _fail(
        'PROOF_OR_REF_REQUIRED',
        'Untuk transfer bank, lampirkan foto bukti transfer dari warga atau isi nomor referensi mutasi bank.',
      );
    }

    final cleanSender = AppInputValidators.sanitizeText(
      senderName,
      maxLength: AppTextLimits.personName,
      singleLine: true,
    );
    final cleanReceiverInput = AppInputValidators.sanitizeText(
      receiverLabel,
      maxLength: AppTextLimits.personName,
      singleLine: true,
    );
    final cleanReceiver = cleanReceiverInput.isEmpty
        ? _currentUser.fullName
        : cleanReceiverInput;
    final cleanNotes = AppInputValidators.sanitizeText(
      notes,
      maxLength: AppTextLimits.note,
    );
    final opId = clientOperationId ?? _generateOperationUuid();

    // -------------------------------------------------------------------------
    // Live cloud path: upload proof (if bytes given) -> RPC -> slice refresh.
    // -------------------------------------------------------------------------
    final cloudRecord = _onCloudRecordCommitteePayment;
    if (!isDemoMode && cloudRecord != null) {
      var uploadedPath = cleanProofPath;
      String? proofSha256;
      String? proofDhash;

      if (hasBytes) {
        if (uploadedPath.isEmpty) {
          final uploadFn = _onCloudUploadCommitteePaymentProof;
          if (uploadFn == null) {
            return _fail(
              'STORAGE_UNAVAILABLE',
              'Layanan unggah bukti belum siap. Muat ulang halaman lalu coba lagi.',
            );
          }
          final upRes = await uploadFn(house.id, proofImageBytes, opId);
          if (upRes.isFailure) return AppFailure(upRes.errorOrNull!);
          final uploaded = upRes.valueOrNull!;
          uploadedPath = uploaded.storagePath;
          proofSha256 = uploaded.sha256;
          proofDhash = uploaded.dhash;
        } else {
          final sigs = await ImageHasher.computeSignatures(proofImageBytes);
          proofSha256 = sigs.sha256;
          proofDhash = sigs.perceptualSig;
        }
      }

      final rpcRes = await cloudRecord(
        houseId: house.id,
        billingMonths: uniqueMonths,
        method: method,
        bankAccountId: targetAccount.id,
        amountIdr: amountIdr,
        paidAtDate: effectivePaidDateOnly,
        proofUrl: uploadedPath.isEmpty ? null : uploadedPath,
        proofSha256: proofSha256,
        proofDhash: proofDhash,
        bankReference: cleanRef.isEmpty ? null : cleanRef,
        senderName: cleanSender.isEmpty ? null : cleanSender,
        receiverLabel: cleanReceiver,
        notes: cleanNotes.isEmpty ? null : cleanNotes,
        clientOperationId: opId,
      );
      if (rpcRes.isFailure) return AppFailure(rpcRes.errorOrNull!);

      final data = rpcRes.valueOrNull!;
      final channel = PaymentChannel.fromApi(
        data.paymentChannel,
        isCashPayment: method == CommitteePaymentMethod.cash,
        recordedByCommittee: true,
        receiptNumber: data.receiptNumber,
      );
      final recordedPayment = PaymentSubmission(
        id: data.paymentId,
        complexId: _config.complexId,
        houseId: house.id,
        houseLabel: house.displayLabel,
        submittedByUserId: _currentUser.id,
        submittedByName: _currentUser.fullName,
        bankAccountId: data.bankAccountId.isNotEmpty
            ? data.bankAccountId
            : targetAccount.id,
        months: data.billingMonths.isNotEmpty
            ? data.billingMonths
            : uniqueMonths,
        baseAmountIdr: data.amountIdr,
        uniqueCodeIdr: 0,
        totalTransferIdr: data.amountIdr,
        submittedAtWib: nowWib,
        proofSha256: proofSha256,
        proofPerceptualSig: proofDhash,
        proofImageBytes: proofImageBytes,
        proofStoragePath: uploadedPath.isEmpty ? null : uploadedPath,
        bankReference: cleanRef.isEmpty ? null : cleanRef,
        status: _parsePaymentStatusCode(data.status),
        verifiedByUserId: _currentUser.id,
        verifiedByName: cleanReceiver,
        verifiedAtWib: nowWib,
        receiptNumber: data.receiptNumber,
        note: cleanNotes.isEmpty ? null : cleanNotes,
        paymentChannel: channel,
        recordedByCommittee: true,
        senderName: cleanSender.isEmpty ? null : cleanSender,
        paidAtDateWib: data.paidAtDateWib ?? effectivePaidDateOnly,
        receiverLabel: cleanReceiver,
      );

      _payments
        ..removeWhere((p) => p.id == recordedPayment.id)
        ..insert(0, recordedPayment);
      notifyListeners();
      await _onCloudRefreshCommitteePayments?.call();
      return AppSuccess<CommitteePaymentOutcome>(
        CommitteePaymentOutcome(
          payment: recordedPayment,
          allocatedIdr: data.allocatedIdr,
          surplusIdr: data.surplusIdr,
          creditStatus: data.creditStatus,
          creditApprovalId: data.creditApprovalId,
        ),
      );
    }

    // -------------------------------------------------------------------------
    // Demo / in-memory path (full parity with CI-03 server rules).
    // -------------------------------------------------------------------------
    final selectedSet = uniqueMonths.toSet();
    final hasOtherMonthPending = _payments.any(
      (p) =>
          p.houseId == house.id &&
          p.status == PaymentStatus.pending &&
          p.months.any(selectedSet.contains) &&
          p.months.any((m) => !selectedSet.contains(m)),
    );
    if (hasOtherMonthPending) {
      return _fail(
        'PENDING_TRANSFER_OTHER_MONTHS',
        'Warga sudah mengirim bukti transfer untuk beberapa bulan termasuk bulan ini. Periksa bukti di antrean verifikasi dulu.',
      );
    }

    String? proofSha256;
    String? proofDhash;
    if (hasBytes) {
      final sigs = await ImageHasher.computeSignatures(proofImageBytes);
      proofSha256 = sigs.sha256;
      proofDhash = sigs.perceptualSig;
    }

    bool isSupersededPending(PaymentSubmission p) =>
        p.houseId == house.id &&
        p.status == PaymentStatus.pending &&
        p.months.every(selectedSet.contains);

    final activePayments = _payments.where(
      (p) =>
          (p.status == PaymentStatus.pending ||
              p.status == PaymentStatus.approved ||
              p.status == PaymentStatus.underpaid) &&
          !isSupersededPending(p),
    );

    if (proofSha256 != null) {
      for (final other in activePayments) {
        if (other.proofSha256 == proofSha256) {
          return _fail(
            'DUPLICATE_PROOF',
            'Foto bukti ini sudah pernah dipakai di pembayaran lain.',
          );
        }
        if (proofDhash != null &&
            other.proofPerceptualSig != null &&
            other.proofPerceptualSig!.length == 16 &&
            proofDhash != '0000000000000000' &&
            ImageHasher.hammingDistance(
                  other.proofPerceptualSig!,
                  proofDhash,
                ) <=
                6) {
          return _fail(
            'DUPLICATE_PROOF',
            'Foto bukti mirip dengan bukti pembayaran Rumah ${other.houseLabel}.',
          );
        }
      }
    }

    final refNorm = _normalizeBankRefForDedup(cleanRef);
    if (refNorm != null) {
      final dupRef = activePayments.any(
        (p) =>
            p.bankAccountId == targetAccount!.id &&
            _normalizeBankRefForDedup(p.bankReference) == refNorm,
      );
      if (dupRef) {
        return _fail(
          'DUPLICATE_BANK_REFERENCE',
          'Nomor referensi transfer ini sudah pernah dicatat di rekening tersebut.',
        );
      }
    }

    final matchingBills = _bills
        .where((b) => b.houseId == house.id && selectedSet.contains(b.month))
        .toList();
    final unpaidBills = matchingBills
        .where(
          (b) =>
              (b.status == BillStatus.unpaid ||
                  b.status == BillStatus.pendingVerification) &&
              b.remainingIdr > 0,
        )
        .toList();
    final remainingDue = unpaidBills.fold<int>(0, (s, b) => s + b.remainingIdr);
    if (remainingDue <= 0) {
      if (matchingBills.any((b) => b.status == BillStatus.paid)) {
        return _fail(
          'ALREADY_PAID',
          'Seluruh tagihan pada bulan yang dipilih sudah lunas.',
        );
      }
      return _fail(
        'NO_UNPAID_BILLS',
        'Tidak ada tagihan belum lunas pada bulan yang dipilih.',
      );
    }

    final payAmount = amountIdr ?? remainingDue;
    if (payAmount <= 0 || payAmount > max(remainingDue, 100000) * 50) {
      return _fail(
        'INVALID_AMOUNT',
        'Nominal pembayaran harus lebih dari Rp0 dan dalam batas wajar.',
      );
    }

    final unpaidMonths = unpaidBills.map((b) => b.month).toSet().toList()
      ..sort((a, b) {
        final y = a.year.compareTo(b.year);
        return y != 0 ? y : a.month.compareTo(b.month);
      });

    // Supersede resident pending submissions covered by selected months.
    for (var i = 0; i < _payments.length; i++) {
      final p = _payments[i];
      if (p.houseId == house.id &&
          p.status == PaymentStatus.pending &&
          p.months.any(selectedSet.contains)) {
        _payments[i] = p.copyWith(
          status: PaymentStatus.rejected,
          rejectionReason: method == CommitteePaymentMethod.cash
              ? 'Digantikan pembayaran tunai oleh pengurus'
              : 'Digantikan pencatatan transfer oleh pengurus',
          verifiedByUserId: _currentUser.id,
          verifiedByName: cleanReceiver,
          verifiedAtWib: nowWib,
        );
      }
    }

    // Allocate chronologically (`oldest-first`) across unpaid bills.
    final sortedUnpaidIds =
        (List<BillItem>.from(unpaidBills)..sort((a, b) {
              final y = a.month.year.compareTo(b.month.year);
              if (y != 0) return y;
              final m = a.month.month.compareTo(b.month.month);
              if (m != 0) return m;
              return a.id.compareTo(b.id);
            }))
            .map((b) => b.id)
            .toList();

    var remainingAlloc = min(payAmount, remainingDue);
    final allocByBillId = <String, int>{};
    for (final billId in sortedUnpaidIds) {
      if (remainingAlloc <= 0) break;
      final b = unpaidBills.firstWhere((item) => item.id == billId);
      final alloc = min(b.remainingIdr, remainingAlloc);
      if (alloc > 0) {
        allocByBillId[billId] = alloc;
        remainingAlloc -= alloc;
      }
    }

    final nextBills = <BillItem>[];
    for (final b in _bills) {
      final alloc = allocByBillId[b.id];
      if (alloc != null) {
        final nextPaid = b.paidAmountIdr + alloc;
        nextBills.add(
          b.copyWith(
            paidAmountIdr: nextPaid,
            status: nextPaid >= b.amountIdr
                ? BillStatus.paid
                : BillStatus.unpaid,
          ),
        );
      } else if (b.houseId == house.id &&
          selectedSet.contains(b.month) &&
          b.status == BillStatus.pendingVerification) {
        nextBills.add(b.copyWith(status: BillStatus.unpaid));
      } else {
        nextBills.add(b);
      }
    }
    _bills = nextBills;

    final allocatedIdr = min(payAmount, remainingDue);
    final surplusIdr = max(payAmount - remainingDue, 0);
    var creditStatus = 'none';
    String? creditApprovalId;
    if (surplusIdr > 0) {
      final needsSecondApproval =
          activeExecutiveCommitteeCount > 1 &&
          (surplusIdr > 1000000 || surplusIdr > 3 * remainingDue);
      if (needsSecondApproval) {
        creditStatus = 'pending_approval';
        creditApprovalId = 'appr_cr_${DateTime.now().microsecondsSinceEpoch}';
      } else {
        creditStatus = 'applied';
        final hIdx = _houses.indexWhere((h) => h.id == house.id);
        if (hIdx != -1) {
          _houses[hIdx] = _houses[hIdx].copyWith(
            creditBalanceIdr: _houses[hIdx].creditBalanceIdr + surplusIdr,
          );
        }
      }
    }

    final channel = method == CommitteePaymentMethod.cash
        ? PaymentChannel.committeeCash
        : PaymentChannel.committeeTransfer;
    final status = payAmount < remainingDue
        ? PaymentStatus.underpaid
        : PaymentStatus.approved;
    final prefix = method == CommitteePaymentMethod.cash ? 'TUNAI' : 'TRF-MNL';
    final receiptNumber =
        '$prefix-${effectivePaidDateOnly.year}${effectivePaidDateOnly.month.toString().padLeft(2, '0')}${effectivePaidDateOnly.day.toString().padLeft(2, '0')}-${house.displayLabel}-${DateTime.now().millisecondsSinceEpoch % 10000}';

    final submission = PaymentSubmission(
      id: 'cm_${DateTime.now().microsecondsSinceEpoch}',
      complexId: _config.complexId,
      houseId: house.id,
      houseLabel: house.displayLabel,
      submittedByUserId: _currentUser.id,
      submittedByName: _currentUser.fullName,
      bankAccountId: targetAccount.id,
      months: unpaidMonths,
      baseAmountIdr: payAmount,
      uniqueCodeIdr: 0,
      totalTransferIdr: payAmount,
      submittedAtWib: nowWib,
      proofSha256: proofSha256,
      proofPerceptualSig: proofDhash,
      proofImageBytes: proofImageBytes,
      proofStoragePath: cleanProofPath.isEmpty ? null : cleanProofPath,
      bankReference: cleanRef.isEmpty ? null : cleanRef,
      status: status,
      verifiedByUserId: _currentUser.id,
      verifiedByName: cleanReceiver,
      verifiedAtWib: nowWib,
      receiptNumber: receiptNumber,
      note: cleanNotes.isEmpty ? null : cleanNotes,
      paymentChannel: channel,
      recordedByCommittee: true,
      senderName: cleanSender.isEmpty ? null : cleanSender,
      paidAtDateWib: effectivePaidDateOnly,
      receiverLabel: cleanReceiver,
    );
    _payments.insert(0, submission);

    final accIdx = _bankAccounts.indexWhere((a) => a.id == targetAccount!.id);
    if (accIdx != -1) {
      _bankAccounts[accIdx] = _bankAccounts[accIdx].copyWith(
        balanceIdr: _bankAccounts[accIdx].balanceIdr + payAmount,
      );
    }

    final monthsLabel = unpaidMonths.map((m) => m.shortLabel).join(', ');
    _transactions.insert(
      0,
      TransactionEntry(
        id: 'tx_cm_${DateTime.now().microsecondsSinceEpoch}',
        complexId: _config.complexId,
        bankAccountId: targetAccount.id,
        type: TransactionType.income,
        category: method == CommitteePaymentMethod.cash
            ? 'Iuran Tunai'
            : 'Iuran warga',
        amountIdr: payAmount,
        txDateWib: DateTime(
          effectivePaidDateOnly.year,
          effectivePaidDateOnly.month,
          effectivePaidDateOnly.day,
          12,
        ),
        description:
            '${method == CommitteePaymentMethod.cash ? 'Pembayaran tunai' : 'Transfer warga (dicatat pengurus)'} '
            'Rumah ${house.displayLabel} ($monthsLabel)'
            '${cleanSender.isNotEmpty ? ' · pengirim: $cleanSender' : ''}'
            '${cleanNotes.isNotEmpty ? ' · $cleanNotes' : ''}'
            ' · $receiptNumber',
        inputByUserId: _currentUser.id,
        inputByName: _currentUser.fullName,
      ),
    );
    _appendAudit(
      module: 'payments',
      action: method == CommitteePaymentMethod.cash
          ? 'Catat bayar tunai ${house.displayLabel} ($monthsLabel)'
          : 'Catat transfer warga ${house.displayLabel} ($monthsLabel)',
      oldValue: 'Sisa tagihan ${RupiahFormatter.format(remainingDue)}',
      newValue:
          '${status == PaymentStatus.underpaid ? 'Kurang bayar' : 'Lunas'} (${RupiahFormatter.format(payAmount)})',
    );
    notifyListeners();

    return AppSuccess<CommitteePaymentOutcome>(
      CommitteePaymentOutcome(
        payment: submission,
        allocatedIdr: allocatedIdr,
        surplusIdr: surplusIdr,
        creditStatus: creditStatus,
        creditApprovalId: creditApprovalId,
      ),
    );
  }

  /// Unified reversal for committee-recorded payments (both WhatsApp transfer
  /// and cash, `CI-04` / `CI-10`).
  ///
  /// Within 24 hours it reverses immediately; past 24 hours it queues an `AB-26`
  /// second-officer approval (or fails with `SECOND_OFFICER_REQUIRED` when the
  /// complex only has 1 executive officer).
  Future<AppResult<CommitteeReversalOutcome>> reverseCommitteePayment({
    required String paymentId,
    required String reason,
    String? clientOperationId,
  }) async {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final cleanReason = AppInputValidators.sanitizeText(
      reason,
      maxLength: AppTextLimits.note,
    );
    if (cleanReason.length < 3) {
      return _fail('REASON_REQUIRED', 'Isi alasan pembatalan minimal 3 huruf.');
    }

    final idx = _payments.indexWhere((p) => p.id == paymentId);
    final existing = idx == -1 ? null : _payments[idx];
    if (existing != null && isCurrentUserHouse(existing.houseId)) {
      return _fail(
        'SELF_HOUSE',
        'Ini rumah Anda sendiri. Minta pengurus lain yang membatalkannya.',
      );
    }

    final opId = clientOperationId ?? _generateOperationUuid();
    final cloudReverse = _onCloudReverseCommitteePayment;
    if (!isDemoMode && cloudReverse != null) {
      final rpcRes = await cloudReverse(paymentId, cleanReason, opId);
      if (rpcRes.isFailure) return AppFailure(rpcRes.errorOrNull!);
      final data = rpcRes.valueOrNull!;
      PaymentSubmission resultPayment;
      if (existing != null) {
        resultPayment = data.pendingApproval
            ? existing
            : existing.copyWith(
                status: PaymentStatus.reversed,
                reversalReason: cleanReason,
                rejectionReason: cleanReason,
                verifiedByUserId: _currentUser.id,
                verifiedByName: _currentUser.fullName,
                verifiedAtWib: nowWib,
              );
        if (!data.pendingApproval && idx != -1) {
          _payments[idx] = resultPayment;
          notifyListeners();
        }
      } else {
        resultPayment = PaymentSubmission(
          id: paymentId,
          complexId: _config.complexId,
          houseId: '',
          houseLabel: '-',
          submittedByUserId: _currentUser.id,
          submittedByName: _currentUser.fullName,
          bankAccountId: '',
          months: <BillingMonth>[BillingMonth.fromWib(nowWib)],
          baseAmountIdr: data.reversedAmountIdr,
          uniqueCodeIdr: 0,
          totalTransferIdr: data.reversedAmountIdr,
          submittedAtWib: nowWib,
          status: _parsePaymentStatusCode(data.status),
          recordedByCommittee: true,
          reversalReason: cleanReason,
        );
      }
      await _onCloudRefreshCommitteePayments?.call();
      return AppSuccess<CommitteeReversalOutcome>(
        CommitteeReversalOutcome(
          payment: resultPayment,
          pendingApproval: data.pendingApproval,
          approvalId: data.approvalId,
          reversedAmountIdr: data.reversedAmountIdr,
        ),
      );
    }

    // -------------------------------------------------------------------------
    // Demo / in-memory path (full parity with CI-04 server rules).
    // -------------------------------------------------------------------------
    if (existing == null) {
      return _fail('PAYMENT_NOT_FOUND', 'Data pembayaran tidak ditemukan.');
    }
    final isCommittee =
        existing.isCommitteeRecorded ||
        (existing.receiptNumber ?? '').startsWith('TUNAI-') ||
        (existing.receiptNumber ?? '').startsWith('KWT-TUNAI-') ||
        (existing.receiptNumber ?? '').startsWith('TRF-MNL-') ||
        existing.submittedByName.contains('(Tunai)');
    if (!isCommittee) {
      return _fail(
        'NOT_COMMITTEE_PAYMENT',
        'Hanya pembayaran yang dicatat oleh pengurus yang dapat dibatalkan lewat menu ini.',
      );
    }
    if (existing.status == PaymentStatus.reversed) {
      return _fail(
        'ALREADY_REVERSED',
        'Pencatatan pembayaran ini sudah dibatalkan sebelumnya.',
      );
    }
    if (existing.status != PaymentStatus.approved &&
        existing.status != PaymentStatus.underpaid) {
      return _fail(
        'INVALID_STATE',
        'Status pembayaran saat ini tidak dapat dibatalkan.',
      );
    }

    final origDate = existing.paidAtDateWib ?? existing.submittedAtWib;
    final origMonth = BillingMonth(origDate.year, origDate.month);
    final currentMonth = BillingMonth.fromWib(nowWib);
    if (_publishedReports.any(
      (r) =>
          !r.isAnnual &&
          (r.periodMonth == origMonth || r.periodMonth == currentMonth),
    )) {
      return _fail(
        'BOOK_CLOSED',
        'Buku kas bulan transaksi sudah ditutup sehingga pembayaran tidak dapat dibatalkan.',
      );
    }

    final recordedAt = existing.verifiedAtWib ?? existing.submittedAtWib;
    final isOver24h = nowWib.difference(recordedAt) > const Duration(hours: 24);
    if (isOver24h) {
      if (activeExecutiveCommitteeCount <= 1) {
        return _fail(
          'SECOND_OFFICER_REQUIRED',
          'Pembatalan lewat 24 jam butuh persetujuan pengurus inti kedua. Undang satu pengurus lagi terlebih dahulu.',
        );
      }
      final approvalId = 'appr_rev_${DateTime.now().microsecondsSinceEpoch}';
      _appendAudit(
        module: 'approvals',
        action:
            'Ajukan persetujuan: Batalkan pencatatan pembayaran ${existing.houseLabel}',
        oldValue:
            '${existing.status.name} (${RupiahFormatter.format(existing.totalTransferIdr)})',
        newValue: 'Menunggu persetujuan pengurus kedua ($cleanReason)',
      );
      notifyListeners();
      return AppSuccess<CommitteeReversalOutcome>(
        CommitteeReversalOutcome(
          payment: existing,
          pendingApproval: true,
          approvalId: approvalId,
          reversedAmountIdr: 0,
        ),
      );
    }

    final hIdx = _houses.indexWhere((h) => h.id == existing.houseId);
    var toRestore = existing.totalTransferIdr;
    final paidBillsTotal = _bills
        .where(
          (b) =>
              b.houseId == existing.houseId &&
              existing.months.contains(b.month),
        )
        .fold<int>(0, (s, b) => s + b.paidAmountIdr);
    if (toRestore > paidBillsTotal) {
      final expectedCredit = toRestore - paidBillsTotal;
      if (hIdx != -1) {
        if (_houses[hIdx].creditBalanceIdr < expectedCredit) {
          return _fail(
            'CREDIT_ALREADY_USED',
            'Sebagian saldo kredit dari pembayaran ini sudah terpakai untuk tagihan lain sehingga tidak dapat dibatalkan otomatis.',
          );
        }
        _houses[hIdx] = _houses[hIdx].copyWith(
          creditBalanceIdr: _houses[hIdx].creditBalanceIdr - expectedCredit,
        );
      }
      toRestore -= expectedCredit;
    }

    final nextBills = <BillItem>[];
    for (final b in _bills) {
      if (b.houseId == existing.houseId &&
          existing.months.contains(b.month) &&
          b.paidAmountIdr > 0 &&
          toRestore > 0) {
        final deduct = min(toRestore, b.paidAmountIdr);
        toRestore -= deduct;
        final nextPaid = b.paidAmountIdr - deduct;
        nextBills.add(
          b.copyWith(
            paidAmountIdr: nextPaid,
            status: nextPaid >= b.amountIdr
                ? BillStatus.paid
                : BillStatus.unpaid,
          ),
        );
      } else {
        nextBills.add(b);
      }
    }
    _bills = nextBills;

    final accIdx = _bankAccounts.indexWhere(
      (a) => a.id == existing.bankAccountId,
    );
    if (accIdx != -1) {
      _bankAccounts[accIdx] = _bankAccounts[accIdx].copyWith(
        balanceIdr:
            _bankAccounts[accIdx].balanceIdr - existing.totalTransferIdr,
      );
    }

    final reversed = existing.copyWith(
      status: PaymentStatus.reversed,
      reversalReason: cleanReason,
      rejectionReason: cleanReason,
      verifiedByUserId: _currentUser.id,
      verifiedByName: _currentUser.fullName,
      verifiedAtWib: nowWib,
    );
    _payments[idx] = reversed;

    _transactions.insert(
      0,
      TransactionEntry(
        id: 'tx_rev_cm_${DateTime.now().microsecondsSinceEpoch}',
        complexId: _config.complexId,
        bankAccountId: existing.bankAccountId,
        type: TransactionType.expense,
        category: existing.isCommitteeCash
            ? 'Pembatalan Iuran Tunai'
            : 'Pembatalan Iuran Transfer',
        amountIdr: existing.totalTransferIdr,
        txDateWib: nowWib,
        description:
            'Pembatalan ${existing.isCommitteeCash ? 'bayar tunai' : 'transfer warga'} '
            '${existing.houseLabel} · $cleanReason',
        inputByUserId: _currentUser.id,
        inputByName: _currentUser.fullName,
      ),
    );
    _appendAudit(
      module: 'payments',
      action: existing.isCommitteeCash
          ? 'Batalkan pencatatan bayar tunai ${existing.houseLabel}'
          : 'Batalkan pencatatan pembayaran ${existing.houseLabel}',
      oldValue:
          '${existing.status.name} (${RupiahFormatter.format(existing.totalTransferIdr)})',
      newValue: 'Dibatalkan ($cleanReason)',
    );
    notifyListeners();

    return AppSuccess<CommitteeReversalOutcome>(
      CommitteeReversalOutcome(
        payment: reversed,
        pendingApproval: false,
        reversedAmountIdr: existing.totalTransferIdr,
      ),
    );
  }

  /// Reads a Rupiah amount from one CSV cell, ignoring cents: `1.250.000,00`,
  /// `1,250,000.00`, `Rp 150.123` and `150123` all become whole Rupiah.
  /// Returns `null` when no digits or the value is unrealistically large.
  static int? parseMutationAmount(String cell) {
    var text = cell.trim().replaceAll(
      RegExp(r'rp|idr|\s|cr|db', caseSensitive: false),
      '',
    );
    // Drop a trailing 2-digit decimal part (",00" / ".00").
    text = text.replaceFirst(RegExp(r'[.,]\d{2}$'), '');
    final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty || digits.length > AppTextLimits.rupiahDigits) {
      return null;
    }
    return int.tryParse(digits);
  }

  /// Imports CSV lines (`nominal;keterangan` or `nominal,keterangan`), appends mutations,
  /// and automatically flags & matches pending submissions.
  AppResult<({int importedCount, int matchedCount})> importBankMutationsCsv({
    required String bankAccountId,
    required String csvText,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final lines = csvText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      return const AppFailure(
        AppException(
          code: 'EMPTY_CSV',
          message: 'Tempelkan minimal 1 baris mutasi rekening.',
        ),
      );
    }

    if (!_bankAccounts.any((a) => a.id == bankAccountId)) {
      return _fail('ACCOUNT_NOT_FOUND', 'Rekening mutasi tidak ditemukan.');
    }
    if (csvText.length > AppTextLimits.csvPaste) {
      return _fail(
        'CSV_TOO_LARGE',
        'Data terlalu besar. Tempel paling banyak sekitar 1.000 baris sekali impor.',
      );
    }

    final rows = <({int amountIdr, String description})>[];
    for (final line in lines) {
      final parts = line.contains(';') ? line.split(';') : line.split(',');
      final amount = parseMutationAmount(parts.first);
      if (amount == null || amount <= 0) continue;
      rows.add((
        amountIdr: amount,
        description: parts.length > 1
            ? AppInputValidators.sanitizeText(
                parts.sublist(1).join(' '),
                maxLength: AppTextLimits.note,
              )
            : 'Mutasi CSV',
      ));
    }
    if (rows.isEmpty) {
      return _fail(
        'NO_VALID_ROW',
        'Tidak ada baris dengan nominal yang terbaca. Contoh format: 150.123;TRSF DARI BUDI',
      );
    }

    // Baris yang sama dari impor sebelumnya dilewati: satu transfer tidak
    // boleh dipakai mencocokkan dua pembayaran.
    final known = <({int amountIdr, String description}), int>{};
    for (final m in _bankMutations) {
      if (m.bankAccountId != bankAccountId) continue;
      final key = (amountIdr: m.amountIdr, description: m.description);
      known[key] = (known[key] ?? 0) + 1;
    }
    var imported = 0;
    for (final row in rows) {
      final seen = known[row] ?? 0;
      if (seen > 0) {
        known[row] = seen - 1;
        continue;
      }
      _bankMutations.insert(
        0,
        BankMutationEntry(
          id: 'mut_${DateTime.now().microsecondsSinceEpoch}_$imported',
          bankAccountId: bankAccountId,
          amountIdr: row.amountIdr,
          mutationDateWib: nowWib,
          description: row.description,
        ),
      );
      imported++;
    }
    if (imported == 0) {
      return _fail(
        'ALREADY_IMPORTED',
        'Semua baris mutasi ini sudah pernah diimpor.',
      );
    }

    final matched = _matchBankMutations();

    _appendAudit(
      module: 'mutations',
      action: 'Impor mutasi bank ($imported baris)',
      oldValue: '-',
      newValue: '$matched pembayaran cocok otomatis',
    );
    notifyListeners();
    return AppSuccess((importedCount: imported, matchedCount: matched));
  }

  /// Memasangkan mutasi yang diimpor dengan pembayaran yang menunggu, satu
  /// mutasi untuk satu pembayaran, dan mengembalikan jumlah pasangan baru.
  ///
  /// Mutasi hanya tersimpan di HP ini, jadi pencocokan diulang setiap kali
  /// daftar pembayaran dimuat ulang dari server. Tanggal transfer tidak ada di
  /// baris yang ditempel, jadi yang dibandingkan adalah rekening dan nominal.
  int _matchBankMutations() {
    if (_bankMutations.isEmpty) return 0;
    var added = 0;
    final byId = <String, int>{
      for (var i = 0; i < _payments.length; i++) _payments[i].id: i,
    };
    for (var i = 0; i < _bankMutations.length; i++) {
      final paymentIdx = byId[_bankMutations[i].matchedPaymentId];
      if (paymentIdx == null) continue;
      final p = _payments[paymentIdx];
      if (p.status == PaymentStatus.rejected ||
          p.status == PaymentStatus.reversed) {
        // Transfernya bisa dipakai lagi oleh bukti yang dikirim ulang.
        _bankMutations[i] = _bankMutations[i].withMatch(null);
      } else if (!p.mutationMatched) {
        _payments[paymentIdx] = p.copyWith(mutationMatched: true);
      }
    }

    final open = <({String accountId, int amountIdr}), List<int>>{};
    for (var i = 0; i < _bankMutations.length; i++) {
      final m = _bankMutations[i];
      if (m.matchedPaymentId != null) continue;
      (open[(accountId: m.bankAccountId, amountIdr: m.amountIdr)] ??= <int>[])
          .add(i);
    }
    for (final entry in open.entries) {
      final waiting = <int>[
        for (var i = 0; i < _payments.length; i++)
          if (_payments[i].status == PaymentStatus.pending &&
              !_payments[i].mutationMatched &&
              _payments[i].bankAccountId == entry.key.accountId &&
              _payments[i].totalTransferIdr == entry.key.amountIdr)
            i,
      ];
      // Lebih banyak pembayaran daripada transfer: hanya yang rumahnya disebut
      // di keterangan mutasi yang boleh dianggap cocok.
      final needsLabel = waiting.length > entry.value.length;
      for (final mutationIdx in entry.value) {
        final m = _bankMutations[mutationIdx];
        final named = waiting.indexWhere(
          (i) => _mentionsHouse(m.description, _payments[i].houseLabel),
        );
        final pick = named != -1 ? named : (needsLabel ? -1 : 0);
        if (pick == -1 || waiting.isEmpty) continue;
        final paymentIdx = waiting.removeAt(pick);
        _payments[paymentIdx] = _payments[paymentIdx].copyWith(
          mutationMatched: true,
        );
        _bankMutations[mutationIdx] = m.withMatch(_payments[paymentIdx].id);
        added++;
      }
    }
    return added;
  }

  /// True bila [description] menyebut rumah [houseLabel], misalnya "A12",
  /// "A-12", atau "A 12" untuk rumah A-12.
  static bool _mentionsHouse(String description, String houseLabel) {
    final dash = houseLabel.lastIndexOf('-');
    if (dash <= 0) return false;
    final block = RegExp.escape(houseLabel.substring(0, dash).trim());
    final number = houseLabel.substring(dash + 1).trim();
    final digits = number.replaceFirst(RegExp('^0+(?=.)'), '');
    return RegExp(
      '(^|[^A-Z0-9])$block[ ./-]*0*${RegExp.escape(digits)}([^A-Z0-9]|\$)',
      caseSensitive: false,
    ).hasMatch(description);
  }

  /// Bulan terakhir yang tagihan IPL rutinnya sudah terbit (0031), atau null
  /// bila belum ada tagihan sama sekali.
  BillingMonth? get duesIssuedUntil {
    final routine = <String>{
      for (final c in _feeComponents)
        if (c.isRoutine) c.id,
    };
    BillingMonth? last;
    for (final b in _billStore) {
      if (b.isRateHikeDiff || !routine.contains(b.componentId)) continue;
      if (last == null || b.month.isAfter(last)) last = b.month;
    }
    return last;
  }

  /// Demo / offline counterpart of `set_dues_period` (0031): bills every
  /// billable house from this month up to [untilMonth]. A shorter period
  /// drops the later unpaid bills, unless a later month is already paid.
  AppResult<BillingMonth> setDuesPeriod(BillingMonth untilMonth) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final thisMonth = BillingMonth.fromWib(nowWib);
    final current = duesIssuedUntil;
    if (untilMonth.isBefore(thisMonth)) {
      return _fail(
        'DUES_PERIOD_INVALID',
        'Pilih bulan terakhir mulai bulan ini.',
      );
    }
    if (untilMonth.isAfter(thisMonth.addMonths(23))) {
      return _fail(
        'DUES_PERIOD_TOO_LONG',
        'Masa berlaku iuran paling lama 24 bulan.',
      );
    }
    var bills = _bills;
    if (current != null && untilMonth.isBefore(current)) {
      // Cicilan iuran khusus punya jadwal sendiri, jadi tidak ikut dihapus.
      final adHocIds = <String>{
        for (final c in _feeComponents)
          if (!c.isRoutine) c.id,
      };
      bool isBeyond(BillItem b) =>
          b.month.isAfter(untilMonth) && !adHocIds.contains(b.componentId);
      final touched = bills.any(
        (b) =>
            isBeyond(b) &&
            (b.status != BillStatus.unpaid || b.paidAmountIdr > 0),
      );
      if (touched) {
        return _fail(
          'DUES_PERIOD_SHORTER',
          'Sudah ada warga yang membayar bulan sesudahnya. Masa berlaku tidak bisa dipendekkan.',
        );
      }
      bills = <BillItem>[
        for (final b in bills)
          if (!isBeyond(b)) b,
      ];
    }
    for (var m = thisMonth; !m.isAfter(untilMonth); m = m.addMonths(1)) {
      bills = billingEngine.generateBillsForMonth(
        houses: _houses,
        components: _feeComponents,
        month: m,
        existingBills: bills,
      );
    }
    _bills = bills;
    _appendAudit(
      module: 'tariffs',
      action: 'Ubah masa berlaku iuran',
      oldValue: current?.label ?? '-',
      newValue: untilMonth.label,
    );
    notifyListeners();
    return AppSuccess(untilMonth);
  }

  AppResult<FeeComponent> applyRateChangeProposal({
    required String componentId,
    required int newAmountIdr,
    required BillingMonth effectiveMonth,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final idx = _feeComponents.indexWhere((c) => c.id == componentId);
    if (idx == -1 ||
        newAmountIdr <= 0 ||
        newAmountIdr > AppTextLimits.maxRupiahIdr) {
      return const AppFailure(
        AppException(
          code: 'INVALID_RATE',
          message: 'Komponen iuran atau nominal tarif tidak valid.',
        ),
      );
    }
    // Kenaikan iuran tidak boleh mundur (0031 set_fee_rate): paling cepat
    // berlaku bulan depan.
    if (!effectiveMonth.isAfter(BillingMonth.fromWib(nowWib))) {
      return const AppFailure(
        AppException(
          code: 'RATE_BACKDATE',
          message:
              'Tarif baru hanya bisa berlaku mulai bulan depan, tidak bisa untuk bulan ini atau bulan lalu.',
        ),
      );
    }
    final current = _feeComponents[idx];
    final newRate = FeeRate(
      id: 'rate_${DateTime.now().microsecondsSinceEpoch}',
      componentId: current.id,
      amountIdr: newAmountIdr,
      effectiveMonth: effectiveMonth,
    );
    final updated = current.copyWith(
      rates: <FeeRate>[...current.rates, newRate],
    );
    _feeComponents[idx] = updated;

    // Tagihan belum dibayar mulai bulan itu ikut tarif baru.
    _bills = <BillItem>[
      for (final b in _bills)
        if (b.componentId == current.id &&
            !b.isRateHikeDiff &&
            b.status == BillStatus.unpaid &&
            b.paidAmountIdr == 0 &&
            !b.month.isBefore(effectiveMonth))
          b.copyWith(amountIdr: updated.rateForMonth(b.month) ?? b.amountIdr)
        else
          b,
    ];

    // Bulan yang sudah dibayar di muka: selisihnya ditagih terpisah.
    for (final h in _houses) {
      _bills = billingEngine.generateRateHikeDiffBills(
        house: h,
        component: updated,
        effectiveMonth: effectiveMonth,
        newRateIdr: newAmountIdr,
        // Tagihan terbit sampai 24 bulan ke depan, jadi selisih ikut ditagih.
        currentYear: nowWib.year + 2,
        existingBills: _bills,
      );
    }

    _appendAudit(
      module: 'tariffs',
      action: 'Ubah tarif ${current.name} berlaku ${effectiveMonth.label}',
      oldValue: current.rates.isEmpty
          ? 'Rp0'
          : RupiahFormatter.format(current.rates.last.amountIdr),
      newValue: RupiahFormatter.format(newAmountIdr),
    );
    notifyListeners();
    return AppSuccess(updated);
  }

  AppResult<FeeComponent> createAdHocFee({
    required String name,
    required int monthlyAmountIdr,
    required BillingMonth startMonth,
    required int installmentMonths,
    required Set<HouseStatus> targetStatuses,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final cleanName = AppInputValidators.sanitizeText(
      name,
      maxLength: AppTextLimits.shortText,
      singleLine: true,
    );
    if (cleanName.isEmpty || monthlyAmountIdr <= 0 || installmentMonths <= 0) {
      return const AppFailure(
        AppException(
          code: 'INVALID_ADHOC',
          message: 'Nama, nominal per bulan, dan durasi cicilan wajib diisi.',
        ),
      );
    }
    if (installmentMonths > maxAdHocInstallmentMonths) {
      return _fail(
        'INVALID_ADHOC',
        'Durasi cicilan maksimal $maxAdHocInstallmentMonths bulan.',
      );
    }
    if (monthlyAmountIdr > AppTextLimits.maxRupiahIdr) {
      return _fail('INVALID_ADHOC', 'Nominal per bulan terlalu besar.');
    }

    final compId = 'comp_${DateTime.now().microsecondsSinceEpoch}';
    final comp = FeeComponent(
      id: compId,
      complexId: _config.complexId,
      name: cleanName,
      isRoutine: false,
      billableStatuses: targetStatuses.isEmpty
          ? <HouseStatus>{HouseStatus.occupied, HouseStatus.rented}
          : targetStatuses,
      startMonth: startMonth,
      installmentMonths: installmentMonths,
      rates: <FeeRate>[
        FeeRate(
          id: 'rate_$compId',
          componentId: compId,
          amountIdr: monthlyAmountIdr,
          effectiveMonth: startMonth,
        ),
      ],
    );
    _feeComponents.add(comp);

    for (var i = 0; i < installmentMonths; i++) {
      _bills = billingEngine.generateBillsForMonth(
        houses: _houses,
        components: _feeComponents,
        month: startMonth.addMonths(i),
        existingBills: _bills,
      );
    }

    _appendAudit(
      module: 'tariffs',
      action: 'Buat iuran tambahan ${comp.name} ($installmentMonths bln)',
      oldValue: '-',
      newValue: RupiahFormatter.format(monthlyAmountIdr),
    );
    notifyListeners();

    final cloudFn = _onCloudCreateAdHocFee;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(
          comp.name,
          monthlyAmountIdr,
          startMonth,
          installmentMonths,
          targetStatuses.map((s) => s.name).toList(),
        ).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _feeComponents.removeWhere((c) => c.id == comp.id);
              _bills = <BillItem>[
                for (final b in _bills)
                  if (b.componentId != comp.id) b,
              ];
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(comp);
  }

  // ---------------------------------------------------------------------------

  AppResult<TransactionEntry> recordExpense({
    required String bankAccountId,
    required String category,
    required int amountIdr,
    required String description,
    required bool hasReceiptPhoto,
    Uint8List? receiptPhotoBytes,
    String? linkedFeeComponentId,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    if (amountIdr <= 0 ||
        amountIdr > AppTextLimits.maxRupiahIdr ||
        description.trim().isEmpty) {
      return const AppFailure(
        AppException(
          code: 'INVALID_EXPENSE',
          message: 'Nominal dan keterangan pengeluaran wajib diisi.',
        ),
      );
    }
    final accIdx = _bankAccounts.indexWhere((a) => a.id == bankAccountId);
    if (accIdx == -1) {
      return _fail(
        'ACCOUNT_NOT_FOUND',
        'Rekening pengeluaran tidak ditemukan.',
      );
    }
    if (!_bankAccounts[accIdx].isActive) {
      return _fail(
        'ACCOUNT_INACTIVE',
        'Rekening pengeluaran sudah tidak aktif.',
      );
    }

    final raw = TransactionEntry(
      id: 'tx_${DateTime.now().microsecondsSinceEpoch}',
      complexId: _config.complexId,
      bankAccountId: bankAccountId,
      type: TransactionType.expense,
      category: category,
      amountIdr: amountIdr,
      txDateWib: nowWib,
      description: AppInputValidators.sanitizeText(
        description,
        maxLength: AppTextLimits.note,
      ),
      inputByUserId: _currentUser.id,
      inputByName: _currentUser.fullName,
      hasReceiptPhoto: hasReceiptPhoto || receiptPhotoBytes != null,
      receiptPhotoBytes: receiptPhotoBytes,
      linkedFeeComponentId: linkedFeeComponentId,
    );

    final validated = financeEngine.createExpense(entry: raw, config: _config);
    if (validated.isFailure) return validated;
    final saved = validated.valueOrNull!;

    final epoch = _remoteHydrationEpoch;
    final alreadyRecorded =
        findSimilarCashEntry(
          bankAccountId: bankAccountId,
          type: TransactionType.expense,
          amountIdr: amountIdr,
        ) !=
        null;

    _transactions.insert(0, saved);
    if (!saved.requiresSecondApproval) {
      _shiftAccountBalance(bankAccountId, -amountIdr);
    }
    _appendAudit(
      module: 'transactions',
      action: 'Input pengeluaran ${saved.description}',
      oldValue: '-',
      newValue: RupiahFormatter.format(amountIdr),
    );
    final cloudExpense = _onCloudRecordExpense;
    if (cloudExpense != null) {
      unawaited(
        _sendMoneyWrite<String>(
          'expense|$bankAccountId|$category|$amountIdr|'
          '${saved.description.toLowerCase()}',
          alreadyRecorded: alreadyRecorded,
          send: (opId) => cloudExpense(opId, saved),
        ).then((res) {
          if (res.isSuccess) {
            final serverId = res.valueOrNull!;
            final txIdx = _transactions.indexWhere((t) => t.id == saved.id);
            if (txIdx != -1) {
              _transactions[txIdx] = _transactions[txIdx].copyWith(
                id: serverId,
              );
              notifyListeners();
            }
          } else {
            if (_remoteHydrationEpoch == epoch) {
              _transactions.removeWhere((t) => t.id == saved.id);
              if (!saved.requiresSecondApproval) {
                _shiftAccountBalance(bankAccountId, amountIdr);
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    notifyListeners();
    return AppSuccess(saved);
  }

  AppResult<TransactionEntry> recordOtherIncome({
    required String bankAccountId,
    required String category,
    required int amountIdr,
    required String description,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final cleanDesc = AppInputValidators.sanitizeText(
      description,
      maxLength: AppTextLimits.note,
    );
    if (amountIdr <= 0 ||
        amountIdr > AppTextLimits.maxRupiahIdr ||
        cleanDesc.isEmpty) {
      return const AppFailure(
        AppException(
          code: 'INVALID_INCOME',
          message: 'Nominal dan keterangan pemasukan wajib diisi.',
        ),
      );
    }
    final accIdx = _bankAccounts.indexWhere((a) => a.id == bankAccountId);
    if (accIdx == -1) {
      return _fail('ACCOUNT_NOT_FOUND', 'Rekening pemasukan tidak ditemukan.');
    }
    final entry = TransactionEntry(
      id: 'tx_${DateTime.now().microsecondsSinceEpoch}',
      complexId: _config.complexId,
      bankAccountId: bankAccountId,
      type: TransactionType.income,
      category: category,
      amountIdr: amountIdr,
      txDateWib: nowWib,
      description: cleanDesc,
      inputByUserId: _currentUser.id,
      inputByName: _currentUser.fullName,
    );
    final alreadyRecorded =
        findSimilarCashEntry(
          bankAccountId: bankAccountId,
          type: TransactionType.income,
          amountIdr: amountIdr,
        ) !=
        null;
    _transactions.insert(0, entry);
    _bankAccounts[accIdx] = _bankAccounts[accIdx].copyWith(
      balanceIdr: _bankAccounts[accIdx].balanceIdr + amountIdr,
    );
    _appendAudit(
      module: 'transactions',
      action: 'Input pemasukan $category (${entry.description})',
      oldValue: '-',
      newValue: RupiahFormatter.format(amountIdr),
    );
    notifyListeners();

    final cloudFn = _onCloudRecordOtherIncome;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        _sendMoneyWrite<String>(
          'income|$bankAccountId|$category|$amountIdr|'
          '${cleanDesc.toLowerCase()}',
          alreadyRecorded: alreadyRecorded,
          send: (opId) =>
              cloudFn(bankAccountId, category, amountIdr, cleanDesc, opId),
        ).then((res) {
          if (res.isFailure) {
            final err = res.errorOrNull!;
            if (_remoteHydrationEpoch == epoch) {
              _transactions.removeWhere((t) => t.id == entry.id);
              _shiftAccountBalance(bankAccountId, -amountIdr);
              notifyListeners();
            }
            _reportCloudWriteFailure(err);
          }
        }),
      );
    }
    return AppSuccess(entry);
  }

  AppResult<void> createAccountTransfer({
    required String fromAccountId,
    required String toAccountId,
    required int amountIdr,
    required String note,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    if (fromAccountId == toAccountId || amountIdr <= 0) {
      return const AppFailure(
        AppException(
          code: 'INVALID_TRANSFER',
          message:
              'Pilih rekening asal dan tujuan yang berbeda dengan nominal > 0.',
        ),
      );
    }
    final fromIdx = _bankAccounts.indexWhere((a) => a.id == fromAccountId);
    final toIdx = _bankAccounts.indexWhere((a) => a.id == toAccountId);
    if (fromIdx == -1 || toIdx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Rekening tidak ditemukan.'),
      );
    }
    final fromAcc = _bankAccounts[fromIdx];
    final toAcc = _bankAccounts[toIdx];
    if (amountIdr > fromAcc.balanceIdr) {
      return _fail(
        'INSUFFICIENT_BALANCE',
        'Saldo ${fromAcc.bankName} hanya ${RupiahFormatter.format(fromAcc.balanceIdr)}. Nominal transfer melebihi saldo.',
      );
    }
    _bankAccounts[fromIdx] = fromAcc.copyWith(
      balanceIdr: fromAcc.balanceIdr - amountIdr,
    );
    _bankAccounts[toIdx] = toAcc.copyWith(
      balanceIdr: toAcc.balanceIdr + amountIdr,
    );

    final cleanNote = AppInputValidators.sanitizeText(
      note,
      maxLength: AppTextLimits.note,
    );
    final alreadyRecorded =
        findSimilarTransfer(toAccountId: toAccountId, amountIdr: amountIdr) !=
        null;
    final transferTxId = 'tx_trf_${DateTime.now().microsecondsSinceEpoch}';
    _transactions.insert(
      0,
      TransactionEntry(
        id: transferTxId,
        complexId: _config.complexId,
        bankAccountId: toAcc.id,
        type: TransactionType.adjustment,
        category: 'Transfer antar rekening',
        amountIdr: amountIdr,
        txDateWib: nowWib,
        description:
            'Transfer ${fromAcc.bankName} -> ${toAcc.bankName}: ${cleanNote.isEmpty ? 'Setoran kas' : cleanNote}',
        inputByUserId: _currentUser.id,
        inputByName: _currentUser.fullName,
      ),
    );
    _appendAudit(
      module: 'transactions',
      action: 'Transfer ${fromAcc.bankName} ke ${toAcc.bankName}',
      oldValue:
          '${fromAcc.bankName}: ${RupiahFormatter.format(fromAcc.balanceIdr)}',
      newValue: RupiahFormatter.format(amountIdr),
    );
    notifyListeners();

    final cloudFn = _onCloudCreateAccountTransfer;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        _sendMoneyWrite<void>(
          'transfer|$fromAccountId|$toAccountId|$amountIdr|'
          '${cleanNote.toLowerCase()}',
          alreadyRecorded: alreadyRecorded,
          send: (opId) => cloudFn(
            fromAccountId,
            toAccountId,
            amountIdr,
            cleanNote.isEmpty ? 'Setoran kas' : cleanNote,
            opId,
          ),
        ).then((res) {
          if (res.isFailure) {
            final err = res.errorOrNull!;
            if (_remoteHydrationEpoch == epoch) {
              _transactions.removeWhere((t) => t.id == transferTxId);
              _shiftAccountBalance(fromAccountId, amountIdr);
              _shiftAccountBalance(toAccountId, -amountIdr);
              notifyListeners();
            }
            _reportCloudWriteFailure(err);
          }
        }),
      );
    }
    return const AppSuccess<void>(null);
  }

  AppResult<TransactionEntry> approveSecondExpense(String txId) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final idx = _transactions.indexWhere((t) => t.id == txId);
    if (idx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Transaksi tidak ditemukan'),
      );
    }
    final res = financeEngine.approveExpenseSecond(
      expense: _transactions[idx],
      approver: _currentUser,
    );
    if (res.isFailure) return res;
    final prevTx = _transactions[idx];
    _transactions[idx] = res.valueOrNull!;
    final accIdx = _bankAccounts.indexWhere(
      (a) => a.id == prevTx.bankAccountId,
    );
    final takesCash =
        accIdx != -1 &&
        prevTx.requiresSecondApproval &&
        prevTx.secondApprovedByUserId == null;
    if (takesCash) {
      _bankAccounts[accIdx] = _bankAccounts[accIdx].copyWith(
        balanceIdr: _bankAccounts[accIdx].balanceIdr - prevTx.amountIdr,
      );
    }
    _appendAudit(
      module: 'transactions',
      action: 'Persetujuan kedua pengeluaran ${_transactions[idx].description}',
      oldValue: 'Menunggu pengurus kedua',
      newValue: 'Disetujui',
    );
    notifyListeners();

    final cloudFn = _onCloudApproveSecondExpense;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(txId).then((r) {
          if (r.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final rTxIdx = _transactions.indexWhere((t) => t.id == prevTx.id);
              if (rTxIdx != -1) {
                _transactions[rTxIdx] = prevTx;
              }
              if (takesCash) {
                _shiftAccountBalance(prevTx.bankAccountId, prevTx.amountIdr);
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(r.errorOrNull!);
          }
        }),
      );
    }
    return res;
  }

  /// Pengurus lain menolak, atau pencatatnya membatalkan, pengeluaran yang
  /// masih menunggu persetujuan kedua. Kas belum berkurang, jadi catatannya
  /// cukup hilang dari daftar; alasannya ada di riwayat perubahan.
  AppResult<void> rejectSecondExpense(String txId, {required String reason}) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final idx = _transactions.indexWhere((t) => t.id == txId);
    if (idx == -1) {
      return _fail('NOT_FOUND', 'Transaksi tidak ditemukan.');
    }
    final tx = _transactions[idx];
    if (!tx.isWaitingSecondApproval) {
      return _fail(
        'ALREADY_APPROVED',
        'Pengeluaran ini sudah masuk kas, jadi tidak bisa ditolak.',
      );
    }
    final cleanReason = AppInputValidators.sanitizeText(
      reason,
      maxLength: AppTextLimits.note,
    );
    if (cleanReason.length < 3) {
      return _fail('REASON_REQUIRED', 'Isi alasannya minimal 3 huruf.');
    }
    final isOwn = tx.inputByUserId == _currentUser.id;
    _transactions.removeAt(idx);
    _appendAudit(
      module: 'transactions',
      action:
          '${isOwn ? 'Batalkan' : 'Tolak'} pengeluaran ${tx.description}: $cleanReason',
      oldValue: 'Menunggu pengurus kedua',
      newValue: isOwn ? 'Dibatalkan' : 'Ditolak',
    );
    notifyListeners();

    final cloudFn = _onCloudRejectSecondExpense;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(txId, cleanReason).then((r) {
          if (r.isFailure) {
            if (_remoteHydrationEpoch == epoch &&
                !_transactions.any((t) => t.id == tx.id)) {
              _transactions.insert(idx.clamp(0, _transactions.length), tx);
              notifyListeners();
            }
            _reportCloudWriteFailure(r.errorOrNull!);
          }
        }),
      );
    }
    return const AppSuccess<void>(null);
  }

  AppResult<AccountReconciliation> submitReconciliation({
    required String accountId,
    required int bankStatementBalanceIdr,
    required bool hasPhysicalCashPhoto,
    Uint8List? cashPhotoBytes,
    String? varianceNote,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    BankAccount? acc;
    for (final a in _bankAccounts) {
      if (a.id == accountId) acc = a;
    }
    if (acc == null) {
      return _fail('ACCOUNT_NOT_FOUND', 'Rekening tidak ditemukan.');
    }
    if (bankStatementBalanceIdr < 0 ||
        bankStatementBalanceIdr > AppTextLimits.maxRupiahIdr) {
      return _fail('INVALID_AMOUNT', 'Saldo mutasi/hitung fisik tidak valid.');
    }
    final rec = AccountReconciliation(
      id: 'rec_${DateTime.now().microsecondsSinceEpoch}',
      periodMonth: BillingMonth.fromWib(nowWib),
      accountId: acc.id,
      accountLabel: '${acc.bankName} (${acc.holderName})',
      bankStatementBalanceIdr: bankStatementBalanceIdr,
      appBalanceIdr: acc.balanceIdr,
      hasPhysicalCashPhoto: hasPhysicalCashPhoto || cashPhotoBytes != null,
      cashPhotoBytes: cashPhotoBytes,
      varianceNote: varianceNote == null
          ? null
          : AppInputValidators.sanitizeText(
              varianceNote,
              maxLength: AppTextLimits.note,
            ),
    );
    final prevRecs = _reconciliations
        .where((r) => r.accountId == accountId)
        .toList(growable: false);
    _reconciliations.removeWhere((r) => r.accountId == accountId);
    _reconciliations.insert(0, rec);
    _appendAudit(
      module: 'reconciliation',
      action: 'Rekonsiliasi ${acc.bankName}',
      oldValue: RupiahFormatter.format(acc.balanceIdr),
      newValue: 'Selisih ${RupiahFormatter.format(rec.varianceIdr)}',
    );
    notifyListeners();

    final cloudFn = _onCloudSubmitReconciliation;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(
          accountId,
          bankStatementBalanceIdr,
          rec.varianceNote,
          cashPhotoBytes,
        ).then((res) {
          if (res.isSuccess) {
            final sIdx = _reconciliations.indexWhere((r) => r.id == rec.id);
            final serverId = res.valueOrNull ?? '';
            if (sIdx != -1 && serverId.isNotEmpty) {
              _reconciliations[sIdx] = _reconciliations[sIdx].copyWith(
                id: serverId,
              );
              notifyListeners();
            }
          }
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _reconciliations.removeWhere((r) => r.id == rec.id);
              for (final prev in prevRecs.reversed) {
                if (!_reconciliations.any((r) => r.id == prev.id)) {
                  _reconciliations.insert(0, prev);
                }
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(rec);
  }

  AppResult<AccountReconciliation> markReconciliationAudited(String recId) {
    if (!_currentUser.committeePositions.contains(
          CommitteePosition.pemeriksaKas,
        ) &&
        !_currentUser.canManageCommitteeFeatures) {
      return const AppFailure(
        AppException(
          code: 'AUDITOR_REQUIRED',
          message:
              'Hanya Pemeriksa Kas atau Pengurus yang dapat menandai pemeriksaan.',
        ),
      );
    }
    final idx = _reconciliations.indexWhere((r) => r.id == recId);
    if (idx == -1) {
      return const AppFailure(
        AppException(
          code: 'NOT_FOUND',
          message: 'Rekonsiliasi tidak ditemukan.',
        ),
      );
    }
    final prevRec = _reconciliations[idx];
    final updated = prevRec.copyWith(
      auditorCheckedBy: _currentUser.fullName,
      checkedAtWib: nowWib,
    );
    _reconciliations[idx] = updated;
    _appendAudit(
      module: 'reconciliation',
      action: 'Pemeriksa kas menandai periksa ${updated.accountLabel}',
      oldValue: 'Belum diperiksa',
      newValue: 'Sudah diperiksa',
    );
    notifyListeners();

    final cloudFn = _onCloudMarkReconciliationAudited;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(recId).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final rIdx = _reconciliations.indexWhere(
                (r) => r.id == prevRec.id,
              );
              if (rIdx != -1) {
                _reconciliations[rIdx] = prevRec;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  /// Income, expense and end-of-month balance of [month], with the same rules
  /// as the server's `month_cash_totals`: transfers between own accounts,
  /// reversed entries and unapproved expenses are left out.
  ({int incomeIdr, int expenseIdr, int endingBalanceIdr}) monthCashTotals(
    BillingMonth month,
  ) {
    final summary = financeEngine.summarizeFinances(
      accounts: _bankAccounts,
      transactions: _transactions,
      periodMonth: month,
      prepaidFutureDuesIdr: 0,
      config: _config,
    );
    // Saldo akhir bulan itu, bukan saldo hari ini.
    final monthEnd = month.addMonths(1);
    final endingBalance = _transactions
        .where(
          (t) =>
              BillingMonth.fromWib(t.txDateWib).compareTo(monthEnd) >= 0 &&
              (!t.requiresSecondApproval || t.secondApprovedByUserId != null),
        )
        .fold<int>(
          summary.totalBalanceIdr,
          (sum, t) => t.type == TransactionType.expense
              ? sum + t.amountIdr
              : sum - t.amountIdr,
        );
    return (
      incomeIdr: summary.incomeInPeriodIdr,
      expenseIdr: summary.expenseInPeriodIdr,
      endingBalanceIdr: endingBalance,
    );
  }

  AppResult<PublishedFinancialReport> closeMonthlyBookAndPublish({
    required BillingMonth month,
    String? notes,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    if (month.compareTo(BillingMonth.fromWib(nowWib)) >= 0) {
      return _fail(
        'MONTH_NOT_ENDED',
        'Buku ${month.label} baru bisa ditutup setelah bulannya selesai.',
      );
    }
    final waiting = _transactions
        .where(
          (t) =>
              t.txDateWib.year == month.year &&
              t.txDateWib.month == month.month &&
              t.requiresSecondApproval &&
              t.secondApprovedByUserId == null,
        )
        .length;
    if (waiting > 0) {
      return _fail(
        'PENDING_APPROVALS',
        'Masih ada $waiting pengeluaran ${month.label} yang menunggu persetujuan kedua. Selesaikan dulu sebelum tutup buku.',
      );
    }

    final cleanNotes = notes == null
        ? null
        : AppInputValidators.sanitizeText(notes, maxLength: AppTextLimits.note);
    final totals = monthCashTotals(month);
    final report = PublishedFinancialReport(
      id: 'rep_${month.isoMonth}',
      periodMonth: month,
      isAnnual: false,
      totalIncomeIdr: totals.incomeIdr,
      totalExpenseIdr: totals.expenseIdr,
      endingBalanceIdr: totals.endingBalanceIdr,
      publishedAtWib: nowWib,
      publishedByName: _currentUser.fullName,
      notes: cleanNotes == null || cleanNotes.isEmpty ? null : cleanNotes,
    );
    final prevReports = _publishedReports
        .where((r) => !r.isAnnual && r.periodMonth == month)
        .toList(growable: false);
    _publishedReports.removeWhere((r) => !r.isAnnual && r.periodMonth == month);
    _publishedReports.insert(0, report);
    _appendAudit(
      module: 'reports',
      action: 'Tutup buku & terbitkan laporan ${month.label}',
      oldValue: 'Draft',
      newValue:
          'Diterbitkan (${RupiahFormatter.format(totals.endingBalanceIdr)})',
    );
    notifyListeners();

    final cloudFn = _onCloudCloseMonthlyBook;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(month, report.notes).then((res) {
          if (res.isSuccess) {
            final sIdx = _publishedReports.indexWhere((r) => r.id == report.id);
            final serverId = res.valueOrNull ?? '';
            if (sIdx != -1 && serverId.isNotEmpty) {
              _publishedReports[sIdx] = _publishedReports[sIdx].copyWith(
                id: serverId,
              );
              notifyListeners();
            }
          }
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _publishedReports.removeWhere((r) => r.id == report.id);
              for (final prev in prevReports.reversed) {
                if (!_publishedReports.any((r) => r.id == prev.id)) {
                  _publishedReports.insert(0, prev);
                }
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(report);
  }

  AppResult<PublishedFinancialReport> markReportAudited(String reportId) {
    if (!_currentUser.committeePositions.contains(
          CommitteePosition.pemeriksaKas,
        ) &&
        !_currentUser.canManageCommitteeFeatures) {
      return const AppFailure(
        AppException(
          code: 'AUDITOR_REQUIRED',
          message:
              'Hanya Pemeriksa Kas atau Pengurus yang dapat menandai laporan.',
        ),
      );
    }
    final idx = _publishedReports.indexWhere((r) => r.id == reportId);
    if (idx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Laporan tidak ditemukan.'),
      );
    }
    final current = _publishedReports[idx];
    final updated = current.copyWith(
      auditorCheckedBy: <String>{
        ...current.auditorCheckedBy,
        _currentUser.fullName,
      }.toList(),
    );
    _publishedReports[idx] = updated;
    _appendAudit(
      module: 'reports',
      action: 'Pemeriksa kas menandai laporan ${current.periodMonth.label}',
      oldValue: '${current.auditorCheckedBy.length} pemeriksa',
      newValue: '${updated.auditorCheckedBy.length} pemeriksa',
    );
    notifyListeners();

    final cloudFn = _onCloudMarkReportAudited;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(reportId).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final rIdx = _publishedReports.indexWhere(
                (r) => r.id == current.id,
              );
              if (rIdx != -1) {
                _publishedReports[rIdx] = current;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  // ---------------------------------------------------------------------------
  // Patrol, Guards, Schedule, Kasbon, Disputes, Ratings (S01..S19, P09..P14, P27)
  // ---------------------------------------------------------------------------

  /// Guard captures a patrol photo; queues offline when offline or appends directly.
  AppResult<PatrolPhotoCapture> capturePatrolPhoto({
    required String roundId,
    required Checkpoint checkpoint,
    required String guardId,
    required Uint8List imageBytes,
    required double latitude,
    required double longitude,
    required double gpsAccuracyMeters,
    required DateTime capturedAtWib,
    String? filePath,
    bool isMockLocation = false,
    int deviceUptimeMs = 500000,
    ImageSignatures? signatures,
    String? qrToken,
  }) {
    // Pemindai QR patroli: bila pengurus mewajibkan scan QR, foto di pos
    // butuh isi QR atau kode cadangan pos itu. Server memeriksa ulang.
    final qrCode = PatrolQrCode.parse(qrToken);
    if (_config.featureFlags.qrCheckpoint &&
        !Checkpoint.isWholeComplexId(checkpoint.id)) {
      if (qrCode == null) {
        return const AppFailure(
          AppException(
            code: 'QR_REQUIRED',
            message: 'Scan QR di pos dulu, lalu ambil foto.',
          ),
        );
      }
      if (!qrCode.isManualCode && qrCode.checkpointId != checkpoint.id) {
        return const AppFailure(
          AppException(
            code: 'QR_INVALID',
            message:
                'QR ini milik pos lain. Scan QR yang tertempel di pos ini.',
          ),
        );
      }
    }
    final roundIdx = _patrolRounds.indexWhere((r) => r.id == roundId);
    if (roundIdx == -1) {
      return const AppFailure(
        AppException(
          code: 'ROUND_NOT_FOUND',
          message: 'Ronde patroli tidak ditemukan',
        ),
      );
    }

    final round = _patrolRounds[roundIdx];
    // Caller may hash off the UI thread first (ImageHasher.computeSignatures).
    final hashes = signatures ?? ImageHasher.computeSignaturesSync(imageBytes);
    final sha = hashes.sha256;
    final sig = hashes.perceptualSig;
    final opId = _generateOperationUuid();

    final candidate = PatrolPhotoCapture(
      clientOperationId: opId,
      roundId: roundId,
      checkpointId: checkpoint.id,
      guardId: guardId,
      photoSha256: sha,
      photoPerceptualSig: sig,
      latitude: latitude,
      longitude: longitude,
      gpsAccuracyMeters: gpsAccuracyMeters,
      isMockLocation: isMockLocation,
      clientCapturedAtWib: capturedAtWib,
      deviceUptimeMs: deviceUptimeMs,
      isOfflineQueued: !syncQueue.isOnline,
      imageBytes: imageBytes,
      filePath: filePath,
    );

    final validation = scheduleEngine.validatePatrolPhoto(
      candidate: candidate,
      checkpoint: checkpoint,
      existingPhotosInRound: round.photos,
      config: _config,
    );

    if (!validation.accepted) {
      return AppFailure(
        AppException(
          code: 'PHOTO_REJECTED',
          message: validation.rejectionMessage ?? 'Foto ditolak',
        ),
      );
    }

    final saved = PatrolPhotoCapture(
      clientOperationId: candidate.clientOperationId,
      roundId: candidate.roundId,
      checkpointId: candidate.checkpointId,
      guardId: candidate.guardId,
      photoSha256: candidate.photoSha256,
      photoPerceptualSig: candidate.photoPerceptualSig,
      latitude: candidate.latitude,
      longitude: candidate.longitude,
      gpsAccuracyMeters: candidate.gpsAccuracyMeters,
      isMockLocation: candidate.isMockLocation,
      clientCapturedAtWib: candidate.clientCapturedAtWib,
      deviceUptimeMs: candidate.deviceUptimeMs,
      isOfflineQueued: !syncQueue.isOnline,
      isFlagged: validation.isFlagged,
      flagReason: validation.flagReasons.isEmpty
          ? null
          : validation.flagReasons.join('; '),
      imageBytes: imageBytes,
      filePath: filePath,
    );

    final updatedPhotos = <PatrolPhotoCapture>[...round.photos, saved];
    final allCheckpointsDone = checkpoints.every(
      (cp) =>
          updatedPhotos.where((p) => p.checkpointId == cp.id).length >=
          _config.patrolMinPhotosPerCheckpoint,
    );

    _patrolRounds[roundIdx] = PatrolRound(
      id: round.id,
      assignmentId: round.assignmentId,
      guardId: round.guardId,
      window: round.window,
      status: allCheckpointsDone
          ? (updatedPhotos.any((p) => p.isFlagged)
                ? PatrolRoundStatus.flagged
                : PatrolRoundStatus.valid)
          : round.status,
      photos: updatedPhotos,
      flagReason: round.flagReason,
    );
    if (allCheckpointsDone && round.status == PatrolRoundStatus.open) {
      _creditCompletedRound(round);
    }

    if (_cloudOfflineFlusher != null || !syncQueue.isOnline) {
      String? blobRef;
      if (_offlinePhotoBlobStore != null && imageBytes.isNotEmpty) {
        blobRef = OfflinePhotoBlobStore.referenceForOperation(opId);
        _pendingBlobWrites[opId] = _offlinePhotoBlobStore!.writeBytes(
          opId,
          imageBytes,
        );
      }
      final clockSnap = ClockIntegrityMonitor.instance.capture();
      final payload = <String, dynamic>{
        'roundId': roundId,
        'assignmentId': round.assignmentId,
        'roundNumber': round.window.roundNumber,
        'checkpointId': checkpoint.id,
        'guardId': guardId,
        'photoSha256': saved.photoSha256,
        'photoPerceptualSig': saved.photoPerceptualSig,
        'photoDhash': saved.photoPerceptualSig,
        'latitude': latitude,
        'longitude': longitude,
        'gpsAccuracyMeters': gpsAccuracyMeters,
        'isMockLocation': isMockLocation,
        'isFlagged': saved.isFlagged,
        'clockDriftSuspected': clockSnap.clockDriftSuspected,
        'monotonicUptimeMs': clockSnap.monotonicUptimeMs,
      };
      if (blobRef != null) {
        payload['photoBlobRef'] = blobRef;
      }
      if (qrCode != null) {
        payload['qrToken'] = qrCode.value;
      }
      syncQueue.enqueue(
        OfflineSyncItem(
          clientOperationId: opId,
          type: SyncOperationType.patrolPhoto,
          // Self-contained record so it can be sent after an app restart.
          payload: payload,
          clientCapturedAtWib: capturedAtWib,
          deviceUptimeMs: deviceUptimeMs,
          isOfflineQueued: !syncQueue.isOnline,
        ),
      );
      if (syncQueue.isOnline && _cloudOfflineFlusher != null) {
        unawaited(requestOfflineFlush());
      }
    }

    notifyListeners();
    return AppSuccess(saved);
  }

  static final RegExp _weatherDispute = RegExp(
    '(hujan|cuaca|banjir)',
    caseSensitive: false,
  );

  AppResult<PatrolDispute> submitPatrolDispute({
    required String roundId,
    required String guardId,
    required String reasonCategory,
    required String explanation,
  }) {
    if (explanation.trim().isEmpty) {
      return const AppFailure(
        AppException(
          code: 'EMPTY_EXPLANATION',
          message: 'Penjelasan sanggahan wajib diisi.',
        ),
      );
    }
    final guard = _guardById(guardId);
    if (guard == null) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final hasOpenDispute = _patrolDisputes.any(
      (d) => d.roundId == roundId && d.isApproved == null,
    );
    if (hasOpenDispute) {
      return _fail(
        'DUPLICATE_DISPUTE',
        'Sanggahan untuk ronde ini sudah dikirim dan menunggu keputusan koordinator.',
      );
    }
    final rIdx = _patrolRounds.indexWhere((r) => r.id == roundId);
    final prevRound = rIdx == -1 ? null : _patrolRounds[rIdx];
    if (prevRound != null &&
        prevRound.status != PatrolRoundStatus.missed &&
        prevRound.status != PatrolRoundStatus.flagged) {
      return _fail(
        'INVALID_STATE',
        'Hanya ronde yang terlewat atau ditandai yang bisa disanggah.',
      );
    }
    if (rIdx != -1) {
      _patrolRounds[rIdx] = _patrolRounds[rIdx].copyWith(
        status: PatrolRoundStatus.disputed,
      );
    }
    final dispute = PatrolDispute(
      id: 'disp_${DateTime.now().microsecondsSinceEpoch}',
      roundId: roundId,
      guardId: guardId,
      guardName: guard.fullName,
      reasonCategory: reasonCategory,
      explanation: AppInputValidators.sanitizeText(
        explanation,
        maxLength: AppTextLimits.note,
      ),
      submittedAtWib: nowWib,
    );
    _patrolDisputes.insert(0, dispute);
    _appendAudit(
      module: 'patrol',
      action: '${guard.fullName} mengajukan sanggahan ronde $roundId',
      oldValue: 'Ditandai/terlewat',
      newValue: 'Menunggu keputusan koordinator',
      actorOverride: guard.fullName,
    );
    notifyListeners();

    final cloudFn = _onCloudSubmitPatrolDispute;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(roundId, guardId, reasonCategory, dispute.explanation).then((
          res,
        ) {
          if (res.isSuccess) {
            final sIdx = _patrolDisputes.indexWhere((d) => d.id == dispute.id);
            final serverId = res.valueOrNull ?? '';
            if (sIdx != -1 && serverId.isNotEmpty) {
              _patrolDisputes[sIdx] = _patrolDisputes[sIdx].copyWith(
                id: serverId,
              );
              notifyListeners();
            }
          }
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _patrolDisputes.removeWhere((d) => d.id == dispute.id);
              if (prevRound != null) {
                final bIdx = _patrolRounds.indexWhere(
                  (r) => r.id == prevRound.id,
                );
                if (bIdx != -1) _patrolRounds[bIdx] = prevRound;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(dispute);
  }

  AppResult<PatrolDispute> decidePatrolDispute({
    required String disputeId,
    required bool accept,
    String? decisionNote,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final idx = _patrolDisputes.indexWhere((d) => d.id == disputeId);
    if (idx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Sanggahan tidak ditemukan.'),
      );
    }
    final current = _patrolDisputes[idx];
    if (current.isApproved != null) {
      return _fail(
        'ALREADY_DECIDED',
        'Sanggahan ini sudah diputuskan sebelumnya.',
      );
    }
    final cleanNote = decisionNote == null
        ? null
        : AppInputValidators.sanitizeText(
            decisionNote,
            maxLength: AppTextLimits.note,
          );
    final updated = current.copyWith(
      isApproved: accept,
      decidedByName: _currentUser.fullName,
      decisionNote: cleanNote,
    );
    _patrolDisputes[idx] = updated;

    final rIdx = _patrolRounds.indexWhere((r) => r.id == current.roundId);
    final prevRound = rIdx == -1 ? null : _patrolRounds[rIdx];
    if (rIdx != -1) {
      _patrolRounds[rIdx] = _patrolRounds[rIdx].copyWith(
        status: accept
            ? (_weatherDispute.hasMatch(current.reasonCategory)
                  ? PatrolRoundStatus.excusedWeather
                  : PatrolRoundStatus.excusedIncident)
            // Ditolak: ronde kembali ke hasil fotonya, bukan selalu terlewat.
            : (prevRound!.photos.any((p) => p.isFlagged)
                  ? PatrolRoundStatus.flagged
                  : PatrolRoundStatus.missed),
      );
    }
    _appendAudit(
      module: 'patrol',
      action:
          '${accept ? 'Terima' : 'Tolak'} sanggahan patroli ${current.guardName}',
      oldValue: 'Sanggahan menunggu',
      newValue: accept ? 'Potongan dibatalkan' : 'Potongan tetap berlaku',
    );
    notifyListeners();

    final cloudFn = _onCloudDecidePatrolDispute;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(disputeId, accept, cleanNote).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final dRollbackIdx = _patrolDisputes.indexWhere(
                (d) => d.id == current.id,
              );
              if (dRollbackIdx != -1) {
                _patrolDisputes[dRollbackIdx] = current;
              }
              if (prevRound != null) {
                final rRollbackIdx = _patrolRounds.indexWhere(
                  (r) => r.id == prevRound.id,
                );
                if (rRollbackIdx != -1) {
                  _patrolRounds[rRollbackIdx] = prevRound;
                }
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  AppResult<PatrolRound> recordPaperLogbookFallback({
    required String roundId,
    required String note,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final cleanNote = AppInputValidators.sanitizeText(
      note,
      maxLength: AppTextLimits.note,
    );
    if (cleanNote.length < 5) {
      return _fail(
        'EMPTY_NOTE',
        'Tulis catatan buku patroli kertas (minimal 5 karakter), misalnya jam dan paraf.',
      );
    }
    final rIdx = _patrolRounds.indexWhere((r) => r.id == roundId);
    if (rIdx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Ronde tidak ditemukan.'),
      );
    }
    final before = _patrolRounds[rIdx];
    final credited = before.status != PatrolRoundStatus.valid;
    if (credited) {
      _creditCompletedRound(before);
    }
    final updated = _patrolRounds[rIdx].copyWith(
      status: PatrolRoundStatus.valid,
      isPaperFallback: true,
      flagReason: 'Input susulan buku patroli kertas: $cleanNote',
    );
    _patrolRounds[rIdx] = updated;
    _appendAudit(
      module: 'patrol',
      action: 'Input susulan buku patroli kertas ($roundId)',
      oldValue: 'Terlewat',
      newValue: 'Valid (buku kertas)',
    );
    notifyListeners();

    final cloudFn = _onCloudRecordPaperFallback;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(roundId, cleanNote).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final rRollbackIdx = _patrolRounds.indexWhere(
                (r) => r.id == before.id,
              );
              if (rRollbackIdx != -1) {
                _patrolRounds[rRollbackIdx] = before;
              }
              if (credited) {
                _uncreditCompletedRound(before);
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  AppResult<ScheduleGenerationReport> generateAndPublishMonthlySchedule({
    required BillingMonth month,
    bool autoFillOpenSlotsWithReserve = true,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final activeGuards = _guards.where((g) => g.isActive).toList();
    if (activeGuards.isEmpty) {
      return _fail('NO_GUARDS', 'Tambah satpam dulu sebelum membuat jadwal.');
    }
    _autoScheduleActive = false;

    final report = scheduleEngine.generateMonthlySchedule(
      complexId: _config.complexId,
      month: month,
      permanentGuards: activeGuards,
      shiftConfigs: _shiftConfigs,
    );
    final reserve = activeGuards.firstWhere(
      (g) => g.guardType == GuardType.reserve,
      orElse: () => activeGuards.last,
    );
    final prepared = report.assignments.map((a) {
      if (a.guardId == null && autoFillOpenSlotsWithReserve) {
        return a.copyWith(
          guardId: reserve.id,
          isPublished: true,
          note: 'Diisi cadangan (${reserve.fullName})',
        );
      }
      return a.copyWith(isPublished: true);
    }).toList();

    final validCheck = scheduleEngine.validateBeforePublish(
      assignments: prepared,
      coordinatorApprovedEmptySlotIds: const <String>{},
    );
    if (validCheck.isFailure) return AppFailure(validCheck.errorOrNull!);

    _shiftAssignments
      ..removeWhere(
        (a) =>
            a.shiftDateWib.year == month.year &&
            a.shiftDateWib.month == month.month &&
            a.shiftDateWib.day > 9,
      )
      ..addAll(prepared.where((a) => a.shiftDateWib.day > 9));

    _appendAudit(
      module: 'schedules',
      action: 'Generate & terbitkan jadwal ${month.label}',
      oldValue: 'Draft',
      newValue:
          '${prepared.length} shift (selisih malam ${report.nightShiftDiff}, weekend ${report.weekendShiftDiff})',
    );
    notifyListeners();
    return AppSuccess(report);
  }

  void acknowledgeScheduleChange(String assignmentId) {
    final idx = _shiftAssignments.indexWhere((a) => a.id == assignmentId);
    if (idx == -1) return;
    _shiftAssignments[idx] = _shiftAssignments[idx].copyWith(
      acknowledged: true,
    );
    notifyListeners();

    final cloudFn = _onCloudAcknowledgeSchedule;
    if (cloudFn != null && !isDemoMode) {
      unawaited(
        cloudFn(assignmentId).then((res) {
          if (res.isFailure) {
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
  }

  AppResult<ShiftOffer> claimShiftOffer({
    required String offerId,
    required String guardId,
  }) {
    final idx = _shiftOffers.indexWhere((o) => o.id == offerId);
    if (idx == -1) {
      return const AppFailure(
        AppException(
          code: 'NOT_FOUND',
          message: 'Tawaran shift tidak ditemukan.',
        ),
      );
    }
    final offer = _shiftOffers[idx];
    final assignment = _shiftAssignments
        .where((a) => a.id == offer.assignmentId)
        .firstOrNull;
    final claimantAssignments = _shiftAssignments
        .where((a) => a.guardId == guardId)
        .toList();
    final res = scheduleEngine.claimShiftOfferAtomic(
      offer: offer,
      guardId: guardId,
      nowWib: nowWib,
      assignment: assignment,
      claimantAssignments: claimantAssignments,
    );
    if (res.isFailure) return res;
    final guard = _guardById(guardId);
    if (guard == null) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final prevOffer = _shiftOffers[idx];
    _shiftOffers[idx] = res.valueOrNull!;
    _appendAudit(
      module: 'shift_offers',
      action: '${guard.fullName} mengambil tawaran shift',
      oldValue: 'Tersedia',
      newValue: 'Menunggu koordinator',
      actorOverride: guard.fullName,
    );
    notifyListeners();

    final cloudFn = _onCloudClaimShiftOffer;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(offerId, guardId).then((r) {
          if (r.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final oIdx = _shiftOffers.indexWhere((o) => o.id == prevOffer.id);
              if (oIdx != -1) {
                _shiftOffers[oIdx] = prevOffer;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(r.errorOrNull!);
          }
        }),
      );
    }
    return res;
  }

  AppResult<ShiftOffer> approveShiftOffer(String offerId) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);

    final idx = _shiftOffers.indexWhere((o) => o.id == offerId);
    if (idx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Tawaran tidak ditemukan'),
      );
    }
    if (!_currentUser.canManageGuards) {
      return const AppFailure(
        AppException(
          code: 'UNAUTHORIZED',
          message:
              'Hanya Koordinator Keamanan atau Ketua yang dapat menyetujui.',
        ),
      );
    }
    if (_shiftOffers[idx].status != ShiftOfferStatus.claimed) {
      return _fail(
        'NOT_CLAIMED',
        _shiftOffers[idx].status == ShiftOfferStatus.approved
            ? 'Pengganti shift ini sudah disetujui.'
            : 'Belum ada satpam yang mengambil tawaran shift ini.',
      );
    }
    final prevOffer = _shiftOffers[idx];
    final updated = prevOffer.copyWith(
      status: ShiftOfferStatus.approved,
      approvedByUserId: _currentUser.id,
    );
    _shiftOffers[idx] = updated;
    final aIdx = _shiftAssignments.indexWhere(
      (a) => a.id == prevOffer.assignmentId,
    );
    final prevAssignment = aIdx == -1 ? null : _shiftAssignments[aIdx];
    final substituteId = prevOffer.claimedByGuardId;
    if (prevAssignment != null && substituteId != null) {
      _shiftAssignments[aIdx] = prevAssignment.reassignedTo(substituteId);
    }
    _appendAudit(
      module: 'shift_offers',
      action: 'Setujui pengganti shift (${updated.reason})',
      oldValue: 'Menunggu persetujuan',
      newValue: 'Disetujui',
    );
    notifyListeners();

    final cloudFn = _onCloudApproveShiftOffer;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(offerId).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final oIdx = _shiftOffers.indexWhere((o) => o.id == prevOffer.id);
              if (oIdx != -1) {
                _shiftOffers[oIdx] = prevOffer;
              }
              if (prevAssignment != null) {
                final bIdx = _shiftAssignments.indexWhere(
                  (a) => a.id == prevAssignment.id,
                );
                if (bIdx != -1) _shiftAssignments[bIdx] = prevAssignment;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  AppResult<CashAdvance> requestCashAdvance({
    required String guardId,
    required int amountIdr,
    required String reason,
  }) {
    final guard = _guardById(guardId);
    if (guard == null) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final check = financeEngine.validateCashAdvanceRequest(
      guard: guard,
      requestedAmountIdr: amountIdr,
      existingAdvances: _cashAdvances,
      salaryKnown: isDemoMode || guard.baseSalaryIdr > 0,
    );
    if (check.isFailure) return AppFailure(check.errorOrNull!);
    if (reason.trim().isEmpty) {
      return const AppFailure(
        AppException(
          code: 'EMPTY_REASON',
          message: 'Alasan kasbon wajib diisi.',
        ),
      );
    }
    final adv = CashAdvance(
      id: 'kasbon_${DateTime.now().microsecondsSinceEpoch}',
      guardId: guardId,
      amountIdr: amountIdr,
      remainingIdr: amountIdr,
      reason: AppInputValidators.sanitizeText(
        reason,
        maxLength: AppTextLimits.note,
      ),
      isActive: false,
    );
    _cashAdvances.insert(0, adv);
    _appendAudit(
      module: 'cash_advances',
      action:
          '${guard.fullName} ajukan kasbon ${RupiahFormatter.format(amountIdr)}',
      oldValue: '-',
      newValue: 'Menunggu persetujuan',
      actorOverride: guard.fullName,
    );
    notifyListeners();

    final cloudFn = _onCloudRequestCashAdvance;
    if (cloudFn != null && !isDemoMode) {
      unawaited(
        cloudFn(guardId, amountIdr, adv.reason).then((res) {
          final idx = _cashAdvances.indexWhere((a) => a.id == adv.id);
          if (res.isFailure) {
            if (idx != -1) {
              _cashAdvances.removeAt(idx);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
            return;
          }
          final serverId = res.valueOrNull ?? '';
          if (idx == -1 || serverId.isEmpty) return;
          if (_cashAdvances.any((a) => a.id == serverId)) {
            _cashAdvances.removeAt(idx);
          } else {
            _cashAdvances[idx] = adv.copyWith(id: serverId);
          }
          notifyListeners();
        }),
      );
    }
    return AppSuccess(adv);
  }

  /// Committee turns down a pending cash advance and tells the guard why.
  AppResult<void> rejectCashAdvance(String cashAdvanceId, String reason) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    if (!_currentUser.canVerifyPayments) {
      return _fail(
        'FORBIDDEN',
        'Hanya bendahara atau ketua yang dapat menolak kasbon.',
      );
    }
    final cleanReason = AppInputValidators.sanitizeText(
      reason,
      maxLength: AppTextLimits.note,
    );
    if (cleanReason.isEmpty) {
      return _fail('EMPTY_REASON', 'Tulis alasan kasbon ditolak.');
    }
    final idx = _cashAdvances.indexWhere((a) => a.id == cashAdvanceId);
    if (idx == -1) {
      return _fail('NOT_FOUND', 'Pengajuan kasbon tidak ditemukan.');
    }
    final previous = _cashAdvances[idx];
    if (previous.isActive || previous.approvedByUserId != null) {
      return _fail('ALREADY_APPROVED', 'Kasbon ini sudah disetujui.');
    }
    _cashAdvances.removeAt(idx);
    _appendAudit(
      module: 'cash_advances',
      action: 'Tolak kasbon ${RupiahFormatter.format(previous.amountIdr)}',
      oldValue: 'Menunggu',
      newValue: 'Ditolak: $cleanReason',
    );
    notifyListeners();

    final cloudFn = _onCloudRejectCashAdvance;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(cashAdvanceId, cleanReason).then((res) {
          if (res.isSuccess) return;
          if (_remoteHydrationEpoch == epoch &&
              !_cashAdvances.any((a) => a.id == previous.id)) {
            _cashAdvances.insert(0, previous);
            notifyListeners();
          }
          _reportCloudWriteFailure(res.errorOrNull!);
        }),
      );
    }
    return const AppSuccess<void>(null);
  }

  AppResult<CashAdvance> approveCashAdvance(String cashAdvanceId) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    if (!_currentUser.canVerifyPayments) {
      return _fail(
        'FORBIDDEN',
        'Hanya bendahara atau ketua yang dapat menyetujui kasbon.',
      );
    }
    final idx = _cashAdvances.indexWhere((a) => a.id == cashAdvanceId);
    if (idx == -1) {
      return const AppFailure(
        AppException(
          code: 'NOT_FOUND',
          message: 'Pengajuan kasbon tidak ditemukan.',
        ),
      );
    }
    if (_cashAdvances[idx].isActive ||
        _cashAdvances[idx].approvedByUserId != null) {
      return _fail('ALREADY_APPROVED', 'Kasbon ini sudah disetujui.');
    }
    final prevAdv = _cashAdvances[idx];
    final guard = _guardById(prevAdv.guardId);
    if (guard == null) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    if (guard.userId == _currentUser.id) {
      return _fail(
        'SELF_APPROVAL_FORBIDDEN',
        'Tidak boleh menyetujui kasbon milik sendiri.',
      );
    }
    final recheck = financeEngine.validateCashAdvanceRequest(
      guard: guard,
      requestedAmountIdr: prevAdv.amountIdr,
      existingAdvances: _cashAdvances,
      excludeAdvanceId: prevAdv.id,
    );
    if (recheck.isFailure) return AppFailure(recheck.errorOrNull!);
    final updated = prevAdv.copyWith(
      isActive: true,
      approvedByUserId: _currentUser.id,
    );
    _cashAdvances[idx] = updated;
    _appendAudit(
      module: 'cash_advances',
      action: 'Setujui kasbon ${RupiahFormatter.format(updated.amountIdr)}',
      oldValue: 'Menunggu',
      newValue: 'Aktif (potong slip gaji)',
    );
    notifyListeners();

    final cloudFn = _onCloudApproveCashAdvance;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(cashAdvanceId).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final rIdx = _cashAdvances.indexWhere((a) => a.id == prevAdv.id);
              if (rIdx != -1) {
                _cashAdvances[rIdx] = prevAdv;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  AppResult<ExtraActivitySubmission> decideExtraActivity({
    required String activityId,
    required bool approve,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final idx = _extraActivities.indexWhere((e) => e.id == activityId);
    if (idx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Aktivitas tidak ditemukan.'),
      );
    }
    final current = _extraActivities[idx];
    if (current.status == ApprovalStatus.approved ||
        current.status == ApprovalStatus.rejected) {
      return _fail(
        'ALREADY_DECIDED',
        'Aktivitas ini sudah diputuskan, poin tidak dihitung dua kali.',
      );
    }
    final updated = current.copyWith(
      status: approve ? ApprovalStatus.approved : ApprovalStatus.rejected,
      approvedByUserId: _currentUser.id,
    );
    _extraActivities[idx] = updated;
    PointLedgerEntry? addedPointEntry;
    if (approve) {
      addedPointEntry = PointLedgerEntry(
        id: 'pt_${DateTime.now().microsecondsSinceEpoch}',
        guardId: current.guardId,
        periodMonth: BillingMonth.fromWib(nowWib),
        entryType: PointEntryType.extraActivity,
        pointsDelta: current.pointsAwarded,
        deductionIdr: 0,
        occurredAtWib: nowWib,
        description: '${current.activityType} (+${current.pointsAwarded} poin)',
      );
      _pointLedger.insert(0, addedPointEntry);
    }
    _appendAudit(
      module: 'points',
      action:
          '${approve ? 'Setujui' : 'Tolak'} aktivitas tambahan ${current.activityType}',
      oldValue: 'Menunggu',
      newValue: approve ? '+${current.pointsAwarded} poin' : 'Ditolak',
    );
    notifyListeners();

    final cloudFn = _onCloudDecideExtraActivity;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(activityId, approve, null).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final rIdx = _extraActivities.indexWhere(
                (e) => e.id == current.id,
              );
              if (rIdx != -1) {
                _extraActivities[rIdx] = current;
              }
              if (addedPointEntry != null) {
                _pointLedger.removeWhere((p) => p.id == addedPointEntry!.id);
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  AppResult<void> updateCoordinatorRating({
    required String guardId,
    required BillingMonth month,
    required double stars,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    if (stars.isNaN || stars < 1 || stars > 5) {
      return _fail('INVALID_STARS', 'Nilai bintang harus 1 sampai 5.');
    }
    if (isRatingMonthLocked(month)) {
      return _fail(
        'RATING_LOCKED',
        'Nilai ${month.label} sudah dikunci untuk slip gaji.',
      );
    }
    if (_guardById(guardId) == null) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final idx = _guardRatings.indexWhere(
      (r) => r.guardId == guardId && r.periodMonth == month,
    );
    final prevRatings = List<GuardMonthlyRatingSummary>.from(_guardRatings);
    if (idx == -1) {
      _guardRatings.add(
        GuardMonthlyRatingSummary(
          guardId: guardId,
          periodMonth: month,
          citizenStars: const <int>[],
          coordinatorStars: stars,
        ),
      );
    } else {
      _guardRatings[idx] = _guardRatings[idx].copyWith(coordinatorStars: stars);
    }
    notifyListeners();

    final cloudFn = _onCloudUpdateCoordinatorRating;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(guardId, month, stars).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _guardRatings
                ..clear()
                ..addAll(prevRatings);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return const AppSuccess<void>(null);
  }

  AppResult<void> lockMonthlyGuardRatings(BillingMonth month) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    _lockedRatingMonths.add(month.isoMonth);
    _appendAudit(
      module: 'ratings',
      action: 'Kunci nilai satpam ${month.label}',
      oldValue: 'Terbuka',
      newValue: 'Terkunci untuk slip gaji',
    );
    notifyListeners();

    final cloudFn = _onCloudLockMonthlyGuardRatings;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(month).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _lockedRatingMonths.remove(month.isoMonth);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return const AppSuccess<void>(null);
  }

  AppResult<void> recordPayrollPaid(String guardId, BillingMonth month) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final guard = _guardById(guardId);
    if (guard == null) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final key = '${guardId}_${month.isoMonth}';
    if (!_paidPayslipKeys.add(key)) {
      return _fail(
        'ALREADY_PAID',
        'Gaji ${guard.fullName} ${month.label} sudah tercatat dibayar.',
      );
    }
    final slip = payslipFor(guardId, month);
    _appendAudit(
      module: 'payroll',
      action: 'Catat pembayaran gaji ${guard.fullName} (${month.label})',
      oldValue: 'Menunggu bayar',
      newValue: 'Sudah dibayar',
    );
    notifyListeners();

    final cloudFn = _onCloudRecordPayrollPaid;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(guardId, month, slip).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _paidPayslipKeys.remove(key);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return const AppSuccess<void>(null);
  }

  /// Sets (or clears, with null) a guard's face photo shown to residents.
  /// Pengurus may change any guard; a guard may change only their own photo.
  AppResult<GuardProfile> setGuardPhoto({
    required String guardId,
    required Uint8List? photoBytes,
  }) {
    final isSelf = currentGuard?.id == guardId;
    if (!isSelf) {
      final guardCheck = _requireActiveCommitteeWriter();
      if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    }
    final index = _guards.indexWhere((g) => g.id == guardId);
    if (index < 0) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final old = _guards[index];
    final updated = old.withPhoto(
      photoBytes,
      clearPhotoUrl: photoBytes == null,
    );
    _guards[index] = updated;
    _appendAudit(
      module: 'guards',
      action: 'Foto satpam ${old.fullName}',
      oldValue: old.photoBytes == null ? 'Belum ada foto' : 'Ada foto',
      newValue: photoBytes == null ? 'Foto dihapus' : 'Foto diperbarui',
      actorOverride: isSelf ? old.fullName : null,
    );
    notifyListeners();

    final cloudFn = _onCloudSetGuardPhoto;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(() async {
        final res = await cloudFn(guardId, photoBytes);
        if (res.isFailure) {
          if (_remoteHydrationEpoch == epoch) {
            final rIdx = _guards.indexWhere((g) => g.id == old.id);
            if (rIdx != -1) {
              _guards[rIdx] = old;
            }
            notifyListeners();
          }
          _reportCloudWriteFailure(res.errorOrNull!);
        }
      }());
    }
    return AppSuccess(updated);
  }

  AppResult<GuardProfile> addGuardProfile({
    required String fullName,
    required String phone,
    required GuardType guardType,
    required int baseSalaryIdr,
    required int reserveShiftRateIdr,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final nameError = AppInputValidators.validateFullName(
      fullName,
      fieldName: 'Nama satpam',
    );
    if (nameError != null) {
      return AppFailure(
        AppException(code: 'INVALID_GUARD', message: nameError),
      );
    }
    final phoneError = AppInputValidators.validateIndonesianPhone(
      phone,
      fieldName: 'Nomor HP satpam',
    );
    if (phoneError != null) {
      return AppFailure(
        AppException(code: 'INVALID_PHONE', message: phoneError),
      );
    }
    if (baseSalaryIdr < 0 ||
        reserveShiftRateIdr < 0 ||
        baseSalaryIdr > AppTextLimits.maxRupiahIdr ||
        reserveShiftRateIdr > AppTextLimits.maxRupiahIdr) {
      return _fail('INVALID_SALARY', 'Gaji atau tarif shift tidak valid.');
    }
    final cleanName = AppInputValidators.sanitizeText(
      fullName,
      maxLength: AppTextLimits.personName,
    );
    final cleanPhone = AppInputValidators.normalizeIndonesianPhone(phone);
    if (_guards.any(
      (g) =>
          g.isActive &&
          AppInputValidators.normalizeIndonesianPhone(g.phone) == cleanPhone,
    )) {
      return _fail(
        'DUPLICATE_PHONE',
        'Nomor HP ini sudah dipakai satpam lain.',
      );
    }
    final parts = cleanName.split(' ').where((p) => p.isNotEmpty).toList();
    final initials = parts.length >= 2
        ? '${parts[0][0]}${parts[1][0]}'.toUpperCase()
        : cleanName.substring(0, cleanName.length >= 2 ? 2 : 1).toUpperCase();
    final id = 'guard_${DateTime.now().microsecondsSinceEpoch}';
    final guard = GuardProfile(
      id: id,
      complexId: _config.complexId,
      userId: 'user_$id',
      fullName: cleanName,
      initials: initials,
      phone: cleanPhone,
      guardType: guardType,
      phoneMode: guardType == GuardType.permanent
          ? GuardPhoneMode.postShared
          : GuardPhoneMode.personal,
      baseSalaryIdr: baseSalaryIdr,
      reserveShiftRateIdr: reserveShiftRateIdr,
      joinDateWib: nowWib,
    );
    _guards.add(guard);
    pinAuthService.registerGuardPin(guardId: id, initialPin: '123456');
    _appendAudit(
      module: 'guards',
      action: 'Tambah satpam $cleanName',
      oldValue: '-',
      newValue: '${guardType.name} (PIN awal 123456)',
    );
    notifyListeners();
    return AppSuccess(guard);
  }

  List<EntrustedHouseEntry> get activeEntrustedHouses {
    final today = DateTime(nowWib.year, nowWib.month, nowWib.day);
    final list = _entrustedHouses
        .where(
          (e) =>
              e.status == HouseWatchStatus.active &&
              !DateTime(
                e.endDateWib.year,
                e.endDateWib.month,
                e.endDateWib.day,
              ).isBefore(today),
        )
        .toList();
    list.sort((a, b) => a.startDateWib.compareTo(b.startDateWib));
    return list;
  }

  List<EntrustedHouseEntry> entrustedHousesForHouse(String houseId) {
    final list = _entrustedHouses.where((e) => e.houseId == houseId).toList();
    list.sort((a, b) => b.startDateWib.compareTo(a.startDateWib));
    return list;
  }

  AppResult<EntrustedHouseEntry> submitEntrustedHouse({
    required String houseId,
    required DateTime startDateWib,
    required DateTime endDateWib,
    String notes = '',
    String emergencyContact = '',
  }) {
    final house = _houseById(houseId);
    if (house == null) {
      return _fail('HOUSE_NOT_FOUND', 'Data rumah tidak ditemukan.');
    }
    final isOwnHouse = _currentUser.houseIds.contains(houseId);
    if (!_currentUser.canManageCommitteeFeatures && !isOwnHouse) {
      return _fail(
        'FORBIDDEN',
        'Anda hanya dapat menitipkan rumah yang Anda huni atau melalui pengurus.',
      );
    }
    final startDate = DateTime(
      startDateWib.year,
      startDateWib.month,
      startDateWib.day,
    );
    final endDate = DateTime(endDateWib.year, endDateWib.month, endDateWib.day);
    final today = DateTime(nowWib.year, nowWib.month, nowWib.day);
    if (endDate.isBefore(startDate)) {
      return _fail(
        'INVALID_DATES',
        'Tanggal kembali harus sama atau setelah tanggal berangkat.',
      );
    }
    if (endDate.isBefore(today)) {
      return _fail('INVALID_DATES', 'Tanggal kembali tidak boleh sudah lewat.');
    }
    if (startDate.isBefore(today.subtract(const Duration(days: 1)))) {
      return _fail('INVALID_DATES', 'Tanggal berangkat paling awal kemarin.');
    }
    if (endDate.difference(startDate).inDays > maxHouseWatchDays) {
      return _fail(
        'DURATION_TOO_LONG',
        'Titip rumah paling lama $maxHouseWatchDays hari. Kirim titipan baru untuk sisa harinya.',
      );
    }
    final hasOverlap = _entrustedHouses.any((e) {
      if (e.houseId != houseId || e.status != HouseWatchStatus.active) {
        return false;
      }
      final existingStart = DateTime(
        e.startDateWib.year,
        e.startDateWib.month,
        e.startDateWib.day,
      );
      final existingEnd = DateTime(
        e.endDateWib.year,
        e.endDateWib.month,
        e.endDateWib.day,
      );
      return !existingStart.isAfter(endDate) &&
          !existingEnd.isBefore(startDate);
    });
    if (hasOverlap) {
      return _fail(
        'WATCH_OVERLAP',
        'Sudah ada titip rumah aktif untuk rumah ini pada tanggal tersebut.',
      );
    }

    final cleanNotes = AppInputValidators.sanitizeText(
      notes,
      maxLength: AppTextLimits.note,
    );
    final cleanContact = AppInputValidators.sanitizeText(
      emergencyContact,
      maxLength: 60,
    );
    final tempId =
        'watch_${DateTime.now().microsecondsSinceEpoch}_${KomplekOnboarding._idCounter++}';
    final entry = EntrustedHouseEntry(
      id: tempId,
      houseId: houseId,
      houseLabel: house.displayLabel,
      ownerName: house.residentNames.isNotEmpty
          ? house.residentNames.join(', ')
          : _currentUser.fullName,
      startDateWib: WibDateTime.wib(
        startDate.year,
        startDate.month,
        startDate.day,
      ),
      endDateWib: WibDateTime.wib(endDate.year, endDate.month, endDate.day),
      emergencyContact: cleanContact,
      submittedByUserId: _currentUser.id,
      notes: cleanNotes.isEmpty ? null : cleanNotes,
    );
    _entrustedHouses.insert(0, entry);
    _appendAudit(
      module: 'house_watches',
      action: 'Titip rumah ${house.displayLabel}',
      oldValue: '-',
      newValue:
          '${WibDateTime.formatDayMonthYear(startDate)} s.d. ${WibDateTime.formatDayMonthYear(endDate)}',
    );
    notifyListeners();

    final cloudFn = _onCloudSubmitHouseWatch;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      final clientOpId = _generateOperationUuid();
      unawaited(
        cloudFn(
          clientOpId,
          houseId,
          entry.startDateWib,
          entry.endDateWib,
          cleanNotes,
          cleanContact,
        ).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _entrustedHouses.removeWhere((e) => e.id == tempId);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          } else if (_remoteHydrationEpoch == epoch) {
            final serverId = res.valueOrNull;
            if (serverId != null && serverId.isNotEmpty) {
              final idx = _entrustedHouses.indexWhere((e) => e.id == tempId);
              if (idx != -1) {
                final cur = _entrustedHouses[idx];
                _entrustedHouses[idx] = EntrustedHouseEntry(
                  id: serverId,
                  houseId: cur.houseId,
                  houseLabel: cur.houseLabel,
                  ownerName: cur.ownerName,
                  startDateWib: cur.startDateWib,
                  endDateWib: cur.endDateWib,
                  status: cur.status,
                  emergencyContact: cur.emergencyContact,
                  submittedByUserId: cur.submittedByUserId,
                  lastCheckedAtWib: cur.lastCheckedAtWib,
                  lastCheckedByGuardName: cur.lastCheckedByGuardName,
                  notes: cur.notes,
                  lastCheckPhotoBytes: cur.lastCheckPhotoBytes,
                  lastCheckPhotoUrl: cur.lastCheckPhotoUrl,
                  checkCount: cur.checkCount,
                  completedAtWib: cur.completedAtWib,
                );
                notifyListeners();
              }
            }
          }
        }),
      );
    }
    return AppSuccess(entry);
  }

  AppResult<EntrustedHouseEntry> updateEntrustedHouseStatus({
    required String watchId,
    required HouseWatchStatus newStatus,
  }) {
    if (newStatus != HouseWatchStatus.completed &&
        newStatus != HouseWatchStatus.cancelled) {
      return _fail(
        'INVALID_STATUS',
        'Status akhir titip rumah hanya selesai atau dibatalkan.',
      );
    }
    final idx = _entrustedHouses.indexWhere((e) => e.id == watchId);
    if (idx == -1) {
      return _fail('NOT_FOUND', 'Data titip rumah tidak ditemukan.');
    }
    final prev = _entrustedHouses[idx];
    final isOwn =
        prev.submittedByUserId == _currentUser.id ||
        _currentUser.houseIds.contains(prev.houseId);
    if (!_currentUser.canManageCommitteeFeatures && !isOwn) {
      return _fail(
        'FORBIDDEN',
        'Anda tidak berhak mengubah status titip rumah ini.',
      );
    }
    if (prev.status != HouseWatchStatus.active) {
      return AppSuccess(prev);
    }
    final updated = prev.copyWith(
      status: newStatus,
      completedAtWib: newStatus == HouseWatchStatus.completed ? nowWib : null,
    );
    _entrustedHouses[idx] = updated;
    _appendAudit(
      module: 'house_watches',
      action: newStatus == HouseWatchStatus.completed
          ? 'Selesaikan titip rumah ${prev.houseLabel}'
          : 'Batalkan titip rumah ${prev.houseLabel}',
      oldValue: prev.status.label,
      newValue: newStatus.label,
    );
    notifyListeners();

    final cloudFn = _onCloudCancelHouseWatch;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(watchId, newStatus.serverValue).then((res) {
          if (res.isFailure) {
            final restoreIdx = _entrustedHouses.indexWhere(
              (e) => e.id == watchId,
            );
            if (_remoteHydrationEpoch == epoch && restoreIdx != -1) {
              _entrustedHouses[restoreIdx] = prev;
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  /// Catat cek rumah titipan oleh satpam (F-10). [suspicious] = "ada
  /// kejanggalan" dan wajib dengan catatan minimal 5 huruf. Future selesai
  /// setelah server menyimpan (atau langsung di mode demo), supaya layar bisa
  /// membuka kontak darurat sesudah kejanggalan tercatat.
  Future<AppResult<String>> markEntrustedHouseChecked({
    required String entryId,
    required String guardName,
    Uint8List? photoBytes,
    String? notes,
    bool suspicious = false,
  }) async {
    final idx = _entrustedHouses.indexWhere((e) => e.id == entryId);
    if (idx == -1) {
      return _fail('NOT_FOUND', 'Data titip rumah tidak ditemukan.');
    }
    final cleanNotes = notes == null
        ? ''
        : AppInputValidators.sanitizeText(notes, maxLength: AppTextLimits.note);
    if (suspicious && cleanNotes.length < 5) {
      return _fail('NOTE_REQUIRED', 'Tulis apa yang janggal, minimal 5 huruf.');
    }
    final prevEntry = _entrustedHouses[idx];
    final last = prevEntry.lastCheckedAtWib;
    final isRepeatSafe =
        !suspicious &&
        last != null &&
        nowWib.difference(last) < houseWatchRecheckInterval;
    _entrustedHouses[idx] = prevEntry.copyWith(
      lastCheckedAtWib: nowWib,
      lastCheckedByGuardName: guardName,
      lastCheckPhotoBytes: photoBytes,
      checkCount: isRepeatSafe
          ? prevEntry.checkCount
          : prevEntry.checkCount + 1,
      lastCheckSuspicious: suspicious,
      lastCheckNote: cleanNotes,
    );
    notifyListeners();

    final cloudFn = _onCloudMarkEntrustedChecked;
    if (cloudFn == null || isDemoMode) {
      return AppSuccess<String>(prevEntry.id);
    }
    final epoch = _remoteHydrationEpoch;
    final res = await cloudFn(
      prevEntry.houseId,
      cleanNotes,
      photoBytes,
      suspicious,
      _generateOperationUuid(),
    );
    if (res.isFailure) {
      if (_remoteHydrationEpoch == epoch) {
        final now = _entrustedHouses.indexWhere((e) => e.id == entryId);
        if (now != -1) _entrustedHouses[now] = prevEntry;
        notifyListeners();
      }
      _reportCloudWriteFailure(res.errorOrNull!);
    }
    return res;
  }

  /// Cek "aman" berulang dalam selang ini tidak menambah hitungan (`0070`).
  static const Duration houseWatchRecheckInterval = Duration(minutes: 30);

  /// Lama maksimal satu titipan rumah (`0070`).
  static const int maxHouseWatchDays = 60;

  // ---------------------------------------------------------------------------
  // Complaints, Emergency, Announcements, Gate, Config, Feedback, Setup
  // ---------------------------------------------------------------------------

  /// Submits a resident complaint enforcing anonymous max 2/month limit and
  /// stripping location when anonymous.
  /// Server failure of a complaint, worded for the complaint form so the
  /// resident never sees a generic or payment-related message.
  static AppException _complaintFailure(AppException error) {
    final reason = switch (error.code) {
      // Keep the debug-only detail line the mapper adds in debug builds.
      'SERVER_ERROR' =>
        'Server sedang bermasalah. Coba kirim lagi beberapa saat lagi.'
            '${error.message.contains('\n') ? error.message.substring(error.message.indexOf('\n')) : ''}',
      _ => error.message,
    };
    return AppException(
      code: error.code,
      message: 'Keluhan belum terkirim ke pengurus. $reason',
    );
  }

  AppResult<Complaint> submitComplaint({
    required ComplaintCategory category,
    required String description,
    required bool isAnonymous,
    Uint8List? beforePhotoBytes,
  }) {
    final cleanDescription = AppInputValidators.sanitizeText(
      description,
      maxLength: AppTextLimits.longText,
    );
    if (cleanDescription.length < 10) {
      return _fail(
        'INVALID_COMPLAINT',
        'Ceritakan keluhan minimal 10 karakter supaya petugas paham masalahnya.',
      );
    }
    final unclear = AppInputValidators.validateComplaint(cleanDescription);
    if (unclear != null) return _fail('UNCLEAR_COMPLAINT', unclear);
    final house = currentHouse;
    if (isAnonymous) {
      final anonCount = _complaints
          .where(
            (c) =>
                c.houseId == house.id &&
                c.isAnonymous &&
                c.createdAtWib.year == nowWib.year &&
                c.createdAtWib.month == nowWib.month,
          )
          .length;
      if (anonCount >= _config.maxAnonymousComplaintsPerMonth) {
        return AppFailure(
          AppException(
            code: 'ANON_LIMIT_REACHED',
            message:
                'Batas keluhan tanpa nama (${_config.maxAnonymousComplaintsPerMonth} kali/bulan) sudah tercapai.',
          ),
        );
      }
    }

    final created = Complaint(
      id: 'comp_${DateTime.now().microsecondsSinceEpoch}',
      complexId: _config.complexId,
      houseId: house.id,
      houseLabel: house.displayLabel,
      reporterUserId: _currentUser.id,
      category: category,
      description: cleanDescription,
      isAnonymous: isAnonymous,
      status: ComplaintStatus.received,
      createdAtWib: nowWib,
      locationLabel: isAnonymous ? null : house.gang,
      hasBeforePhoto: beforePhotoBytes != null,
      beforePhotoBytes: beforePhotoBytes,
      beforePhotoModeration: beforePhotoBytes == null
          ? PhotoModeration.none
          : _currentUser.canManageCommitteeFeatures || isAnonymous
          // Foto keluhan anonim memang hanya terlihat pengurus.
          ? PhotoModeration.approved
          : PhotoModeration.pending,
      history: <ComplaintHistoryItem>[
        ComplaintHistoryItem(
          status: ComplaintStatus.received,
          actorName: 'Sistem',
          atWib: nowWib,
          note: 'Laporan diterima',
        ),
      ],
    );

    final epoch = _remoteHydrationEpoch;
    _complaints.insert(0, created);
    final cloudComplaint = _onCloudSubmitComplaint;
    if (cloudComplaint != null) {
      unawaited(
        cloudComplaint(created).then((res) {
          if (res.isSuccess) {
            final serverId = res.valueOrNull!;
            // AB-15: server menggabungkan keluhan serupa dalam 24 jam dan
            // mengembalikan id keluhan lama. Buang salinan lokal yang baru.
            final merged = _complaints.any(
              (c) => c.id == serverId && c.id != created.id,
            );
            if (merged) {
              _complaints.removeWhere((c) => c.id == created.id);
              if (selectedComplaintId == created.id) {
                selectedComplaintId = serverId;
              }
              notifyListeners();
              _reportCloudWriteFailure(
                const AppException(
                  code: 'COMPLAINT_MERGED',
                  message:
                      'Keluhan serupa sudah Anda kirim hari ini, jadi kami gabungkan ke keluhan itu.',
                ),
              );
              return;
            }
            final cIdx = _complaints.indexWhere((c) => c.id == created.id);
            if (cIdx != -1) {
              _complaints[cIdx] = _complaints[cIdx].copyWith(id: serverId);
              if (selectedComplaintId == created.id) {
                selectedComplaintId = serverId;
              }
              notifyListeners();
            }
          } else {
            if (_remoteHydrationEpoch == epoch) {
              _complaints.removeWhere((c) => c.id == created.id);
              if (selectedComplaintId == created.id) {
                selectedComplaintId = null;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(_complaintFailure(res.errorOrNull!));
          }
        }),
      );
    }
    notifyListeners();
    return AppSuccess(created);
  }

  AppResult<Complaint> assignComplaintToGuard({
    required String complaintId,
    required String guardId,
    String? note,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final idx = _complaints.indexWhere((c) => c.id == complaintId);
    if (idx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Keluhan tidak ditemukan.'),
      );
    }
    final guard = _guardById(guardId);
    if (guard == null) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final current = _complaints[idx];
    if (current.status == ComplaintStatus.resolved ||
        current.status == ComplaintStatus.rejected) {
      return _fail('COMPLAINT_CLOSED', 'Keluhan ini sudah ditutup.');
    }
    final cleanNote = AppInputValidators.sanitizeText(
      note,
      maxLength: AppTextLimits.note,
    );
    final updated = current.copyWith(
      status: ComplaintStatus.inProgress,
      assignedGuardId: guard.id,
      assignedGuardName: guard.fullName,
      history: <ComplaintHistoryItem>[
        ...current.history,
        ComplaintHistoryItem(
          status: ComplaintStatus.inProgress,
          actorName: _currentUser.fullName,
          atWib: nowWib,
          note: cleanNote.isNotEmpty
              ? cleanNote
              : 'Ditugaskan ke ${guard.fullName}',
        ),
      ],
    );
    _complaints[idx] = updated;
    _appendAudit(
      module: 'complaints',
      action: 'Tugaskan keluhan ${current.id} ke ${guard.fullName}',
      oldValue: current.status.name,
      newValue: 'Diproses (${guard.fullName})',
    );
    notifyListeners();

    final cloudFn = _onCloudAssignComplaint;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(complaintId, guardId, cleanNote).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final cIdx = _complaints.indexWhere((c) => c.id == current.id);
              if (cIdx != -1) {
                _complaints[cIdx] = current;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  AppResult<Complaint> completeComplaintTask({
    required String complaintId,
    required String actorName,
    required String resolutionNote,
    required bool hasAfterPhoto,
    Uint8List? afterPhotoBytes,
  }) {
    if (!hasAfterPhoto && afterPhotoBytes == null) {
      return const AppFailure(
        AppException(
          code: 'AFTER_PHOTO_REQUIRED',
          message: 'Foto sesudah (after) wajib diambil untuk menutup keluhan.',
        ),
      );
    }
    final idx = _complaints.indexWhere((c) => c.id == complaintId);
    if (idx == -1) {
      return const AppFailure(
        AppException(code: 'NOT_FOUND', message: 'Keluhan tidak ditemukan.'),
      );
    }
    final current = _complaints[idx];
    if (current.status == ComplaintStatus.resolved ||
        current.status == ComplaintStatus.rejected) {
      return _fail('COMPLAINT_CLOSED', 'Keluhan ini sudah ditutup.');
    }
    final cleanResolution = AppInputValidators.sanitizeText(
      resolutionNote,
      maxLength: AppTextLimits.note,
    );
    final updated = current.copyWith(
      status: ComplaintStatus.resolved,
      hasAfterPhoto: true,
      afterPhotoBytes: afterPhotoBytes,
      history: <ComplaintHistoryItem>[
        ...current.history,
        ComplaintHistoryItem(
          status: ComplaintStatus.resolved,
          actorName: actorName,
          atWib: nowWib,
          note: cleanResolution.isEmpty
              ? 'Diselesaikan dengan foto after'
              : cleanResolution,
        ),
      ],
    );
    _complaints[idx] = updated;
    _appendAudit(
      module: 'complaints',
      action: 'Selesaikan keluhan ${current.id}',
      oldValue: current.status.name,
      newValue: 'Selesai',
      actorOverride: actorName,
    );
    notifyListeners();

    final cloudFn = _onCloudResolveComplaint;
    // Tanpa sinyal, atau sinyal putus saat mengirim: foto disimpan di HP dan
    // dikirim ulang otomatis supaya bukti tidak perlu difoto lagi.
    void queueForLater() {
      final opId = _generateOperationUuid();
      String? afterRef;
      if (_offlinePhotoBlobStore != null &&
          afterPhotoBytes != null &&
          afterPhotoBytes.isNotEmpty) {
        afterRef = OfflinePhotoBlobStore.referenceForOperation(opId);
        _pendingBlobWrites[opId] = _offlinePhotoBlobStore!.writeBytes(
          opId,
          afterPhotoBytes,
        );
      }
      syncQueue.enqueue(
        OfflineSyncItem(
          clientOperationId: opId,
          type: SyncOperationType.complaintResolve,
          payload: <String, dynamic>{
            'complaintId': complaintId,
            'note': cleanResolution,
            'afterPhotoBlobRef': ?afterRef,
          },
          clientCapturedAtWib: nowWib,
          deviceUptimeMs: DateTime.now().millisecondsSinceEpoch,
          isOfflineQueued: true,
        ),
      );
    }

    if (!isDemoMode && !syncQueue.isOnline) {
      queueForLater();
    } else if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(complaintId, afterPhotoBytes, cleanResolution).then((res) {
          if (res.isFailure) {
            if (_cloudOfflineFlusher != null &&
                OfflineSyncQueue.isNetworkErrorCode(res.errorOrNull!.code)) {
              queueForLater();
              notifyListeners();
              _reportCloudWriteFailure(
                const AppException(
                  code: 'NETWORK_OFFLINE',
                  message:
                      'Sinyal terputus. Foto tersimpan di HP ini dan akan terkirim otomatis.',
                ),
              );
              return;
            }
            if (_remoteHydrationEpoch == epoch) {
              final cIdx = _complaints.indexWhere((c) => c.id == current.id);
              if (cIdx != -1) {
                _complaints[cIdx] = current;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(updated);
  }

  void reopenComplaint(String complaintId, String reason) {
    final idx = _complaints.indexWhere((c) => c.id == complaintId);
    if (idx == -1) return;
    final current = _complaints[idx];
    final cleanReason = AppInputValidators.sanitizeText(
      reason,
      maxLength: AppTextLimits.note,
    );
    _complaints[idx] = current.copyWith(
      status: ComplaintStatus.inProgress,
      history: <ComplaintHistoryItem>[
        ...current.history,
        ComplaintHistoryItem(
          status: ComplaintStatus.inProgress,
          actorName: _currentUser.fullName,
          atWib: nowWib,
          note:
              'Dibuka ulang oleh warga: ${cleanReason.isEmpty ? 'Belum tuntas' : cleanReason}',
        ),
      ],
    );
    notifyListeners();

    final cloudFn = _onCloudReopenComplaint;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(complaintId, cleanReason.isEmpty ? null : cleanReason).then((
          res,
        ) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final cIdx = _complaints.indexWhere((c) => c.id == current.id);
              if (cIdx != -1) {
                _complaints[cIdx] = current;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
  }

  String _activeEmergencyGuardName() {
    final active = currentGuardDisplayState().guardName;
    if (active != null && active.isNotEmpty) return active;
    final current = currentGuard;
    if (current != null) return current.fullName;
    if (_guards.isNotEmpty) return _guards.first.fullName;
    return 'Petugas jaga';
  }

  /// Alarms cancelled before the server answered, with the status to send once
  /// the server id is known.
  final Map<String, ({String status, String note})>
  _emergenciesClosedWhileSending = <String, ({String status, String note})>{};

  /// The server reuses a house's alarm for this long (0129); after that a new
  /// press rings the post again, even when nobody closed the old one.
  static const Duration emergencyReuseWindow = Duration(minutes: 10);

  /// The alarm of this person's own house. [activeEmergencyAlert] can also be
  /// a neighbour's, because residents may read every alarm of the complex.
  EmergencyAlert? get ownEmergencyAlert {
    final alert = activeEmergencyAlert;
    return alert != null && alert.houseId == currentHouse.id ? alert : null;
  }

  /// A refresh must not wipe an alarm that is still being sent or that failed:
  /// the server does not have it, and the person has to see that.
  EmergencyAlert? _keepUnsentEmergency(EmergencyAlert? incoming) {
    final own = ownEmergencyAlert;
    final unsent =
        own != null &&
        (own.status == EmergencyStatus.sending ||
            own.status == EmergencyStatus.failed);
    return unsent && incoming?.houseId != own.houseId ? own : incoming;
  }

  EmergencyAlert triggerEmergency({EmergencyType? type}) {
    final existing = ownEmergencyAlert;
    if (existing != null &&
        (existing.status == EmergencyStatus.sending ||
            ((existing.status == EmergencyStatus.sent ||
                    existing.status == EmergencyStatus.guardResponding) &&
                nowWib.difference(existing.triggeredAtWib) <
                    emergencyReuseWindow))) {
      return existing;
    }

    final cloudTrigger = _onCloudTriggerEmergency;
    final isCloud = cloudTrigger != null;
    final alert = EmergencyAlert(
      id: 'emg_${DateTime.now().microsecondsSinceEpoch}',
      houseId: currentHouse.id,
      houseLabel: currentHouse.displayLabel,
      triggeredAtWib: nowWib,
      status: isCloud
          ? EmergencyStatus.sending
          : EmergencyStatus.guardResponding,
      incidentType: type ?? EmergencyType.medis,
      respondingGuardName: isCloud ? null : _activeEmergencyGuardName(),
      respondedAtWib: isCloud ? null : nowWib,
    );
    activeEmergencyAlert = alert;
    if (cloudTrigger != null) {
      unawaited(
        cloudTrigger(alert).then((res) {
          if (res.isSuccess) {
            final serverId = res.valueOrNull!;
            if (activeEmergencyAlert?.id == alert.id) {
              activeEmergencyAlert = activeEmergencyAlert!.copyWith(
                id: serverId,
                status: EmergencyStatus.sent,
              );
              notifyListeners();
            } else if (_emergenciesClosedWhileSending.remove(alert.id)
                case final closed?) {
              // Dibatalkan sebelum server menjawab: tutup juga di server,
              // kalau tidak satpam tetap menerima alarm.
              final cloudResolve = _onCloudResolveEmergency;
              if (cloudResolve != null) {
                unawaited(
                  cloudResolve(serverId, closed.status, closed.note).then((r) {
                    if (r.isFailure) _reportCloudWriteFailure(r.errorOrNull!);
                  }),
                );
              }
            }
          } else {
            _emergenciesClosedWhileSending.remove(alert.id);
            if (activeEmergencyAlert?.id == alert.id) {
              activeEmergencyAlert = activeEmergencyAlert!.copyWith(
                status: EmergencyStatus.failed,
              );
              notifyListeners();
            }
            // Keep the local emergency panel visible so the resident can tap
            // direct Phone/WhatsApp buttons immediately even if cloud failed.
            _reportCloudWriteFailure(
              AppException(
                code: res.errorOrNull!.code,
                message:
                    '${res.errorOrNull!.message} Gunakan tombol telepon/WA langsung di layar darurat.',
              ),
            );
          }
        }),
      );
    }
    notifyListeners();
    return alert;
  }

  void resolveEmergencyIncident({
    required EmergencyType category,
    required String notes,
  }) {
    if (activeEmergencyAlert == null) return;
    final alert = activeEmergencyAlert!;
    final epoch = _remoteHydrationEpoch;
    final responder = alert.respondingGuardName ?? _activeEmergencyGuardName();
    final cleanNotes = AppInputValidators.sanitizeText(
      notes,
      maxLength: AppTextLimits.note,
    );
    _appendAudit(
      module: 'emergency',
      action: 'Darurat Rumah ${alert.houseLabel} (${category.name}) ditangani',
      oldValue: 'Aktif',
      newValue: cleanNotes.isEmpty ? 'Selesai ditangani' : cleanNotes,
      actorOverride: responder,
    );
    _logbookEntries.insert(
      0,
      LogbookEntry(
        id: 'log_emg_${DateTime.now().microsecondsSinceEpoch}',
        guardName: responder,
        entryType: 'darurat',
        notes:
            'Penanganan darurat Rumah ${alert.houseLabel} (${category.name}): ${cleanNotes.isEmpty ? 'Situasi aman terkendali' : cleanNotes}',
        occurredAtWib: nowWib,
      ),
    );
    activeEmergencyAlert = null;
    final cloudResolve = _onCloudResolveEmergency;
    if (cloudResolve != null && alert.status == EmergencyStatus.sending) {
      _emergenciesClosedWhileSending[alert.id] = (
        status: 'resolved',
        note: cleanNotes,
      );
    } else if (cloudResolve != null && !alert.id.startsWith('emg_')) {
      unawaited(
        cloudResolve(alert.id, 'resolved', cleanNotes).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch &&
                activeEmergencyAlert == null) {
              activeEmergencyAlert = alert;
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    notifyListeners();
  }

  void cancelEmergencyFalseAlarm() {
    if (activeEmergencyAlert == null) return;
    final alert = activeEmergencyAlert!;
    final epoch = _remoteHydrationEpoch;
    _appendAudit(
      module: 'emergency',
      action: 'Batalkan panggilan darurat (${currentHouse.displayLabel})',
      oldValue: 'Aktif',
      newValue: 'Dibatalkan (salah tekan)',
    );
    activeEmergencyAlert = null;
    final cloudResolve = _onCloudResolveEmergency;
    if (cloudResolve != null && alert.status == EmergencyStatus.sending) {
      _emergenciesClosedWhileSending[alert.id] = (
        status: 'false_alarm_cancelled',
        note: 'Salah tekan',
      );
    } else if (cloudResolve != null && !alert.id.startsWith('emg_')) {
      unawaited(
        cloudResolve(alert.id, 'false_alarm_cancelled', 'Salah tekan').then((
          res,
        ) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch &&
                activeEmergencyAlert == null) {
              activeEmergencyAlert = alert;
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    notifyListeners();
  }

  AppResult<Announcement> publishAnnouncement({
    required String title,
    required String body,
    bool isImportant = false,
    DateTime? eventAtWib,
    List<String> targetBlocks = const <String>[],
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    if (title.trim().isEmpty || body.trim().isEmpty) {
      return const AppFailure(
        AppException(
          code: 'EMPTY_ANNOUNCEMENT',
          message: 'Judul dan isi pengumuman wajib diisi.',
        ),
      );
    }
    if (title.trim().length > AppTextLimits.shortText) {
      return _fail(
        'INVALID_ANNOUNCEMENT',
        'Judul pengumuman maksimal ${AppTextLimits.shortText} karakter.',
      );
    }
    if (eventAtWib != null && !eventAtWib.isAfter(nowWib)) {
      return _fail(
        'ANNOUNCEMENT_TIME_PAST',
        'Waktu acara sudah lewat. Pilih waktu yang akan datang.',
      );
    }
    final epoch = _remoteHydrationEpoch;
    final item = Announcement(
      id: 'ann_${DateTime.now().microsecondsSinceEpoch}',
      complexId: _config.complexId,
      title: AppInputValidators.sanitizeText(title),
      body: AppInputValidators.sanitizeText(
        body,
        maxLength: AppTextLimits.longText,
      ),
      targetBlocks: List<String>.unmodifiable(targetBlocks),
      eventAtWib: eventAtWib,
      publishedAtWib: nowWib,
      publishedByName: _currentUser.fullName,
      isImportant: isImportant,
      hasSensitiveContent: AppInputValidators.hasLinkOrLongNumber(
        '$title\n$body',
      ),
    );
    _announcements.insert(0, item);
    _appendAudit(
      module: 'announcements',
      action: 'Terbitkan pengumuman "${item.title}"',
      oldValue: '-',
      newValue: targetBlocks.isEmpty
          ? 'Seluruh warga'
          : 'Blok ${targetBlocks.join(', ')}',
    );
    final cloudPublish = _onCloudPublishAnnouncement;
    if (cloudPublish != null) {
      unawaited(
        cloudPublish(item).then((res) {
          if (res.isSuccess) {
            final published = res.valueOrNull!;
            final aIdx = _announcements.indexWhere((a) => a.id == item.id);
            if (aIdx != -1) {
              _announcements[aIdx] = _announcements[aIdx].copyWith(
                id: published.id,
                isHeld: published.needsApproval,
              );
              notifyListeners();
            }
          } else {
            if (_remoteHydrationEpoch == epoch) {
              _announcements.removeWhere((a) => a.id == item.id);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    notifyListeners();
    return AppSuccess(item);
  }

  /// Changes an announcement that already exists. The server decides first;
  /// this phone changes only after it accepts.
  Future<AppResult<AnnouncementUpdateResult>> updateAnnouncement({
    required String announcementId,
    required String title,
    required String body,
    bool isImportant = false,
    DateTime? eventAtWib,
    List<String> targetBlocks = const <String>[],
    bool notifyAgain = false,
  }) async {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final before = _announcements
        .where((a) => a.id == announcementId)
        .firstOrNull;
    if (before == null) return _announcementGone();
    if (title.trim().isEmpty || body.trim().isEmpty) {
      return _fail(
        'EMPTY_ANNOUNCEMENT',
        'Judul dan isi pengumuman wajib diisi.',
      );
    }
    if (title.trim().length > AppTextLimits.shortText) {
      return _fail(
        'INVALID_ANNOUNCEMENT',
        'Judul pengumuman maksimal ${AppTextLimits.shortText} karakter.',
      );
    }
    // The text of an event that is over may be fixed; a new time may not be in
    // the past.
    if (eventAtWib != null &&
        eventAtWib != before.eventAtWib &&
        !eventAtWib.isAfter(nowWib)) {
      return _fail(
        'ANNOUNCEMENT_TIME_PAST',
        'Waktu acara sudah lewat. Pilih waktu yang akan datang.',
      );
    }
    final cloudUpdate = _onCloudUpdateAnnouncement;
    if (cloudUpdate != null && _isUnsentAnnouncement(before)) {
      return _announcementStillSending();
    }
    final cleanTitle = AppInputValidators.sanitizeText(title);
    final cleanBody = AppInputValidators.sanitizeText(
      body,
      maxLength: AppTextLimits.longText,
    );
    final sendAgain = notifyAgain && !before.isHeld;
    Announcement edited({bool isHeld = false}) => Announcement(
      id: before.id,
      complexId: before.complexId,
      title: cleanTitle,
      body: cleanBody,
      targetBlocks: List<String>.unmodifiable(targetBlocks),
      eventAtWib: eventAtWib,
      publishedAtWib: sendAgain ? nowWib : before.publishedAtWib,
      publishedByName: before.publishedByName,
      isImportant: isImportant,
      hasSensitiveContent: AppInputValidators.hasLinkOrLongNumber(
        '$cleanTitle\n$cleanBody',
      ),
      isHeld: isHeld,
      readHouseIds: sendAgain ? const <String>{} : before.readHouseIds,
      version: sendAgain ? before.version + 1 : before.version,
    );

    var result = AnnouncementUpdateResult(pushSent: sendAgain);
    if (cloudUpdate != null) {
      final res = await cloudUpdate(edited(), notifyAgain: sendAgain);
      if (res.isFailure) return AppFailure(res.errorOrNull!);
      result = res.valueOrNull!;
    }
    // While an edit waits for approval residents keep the old text. One that
    // was never published just waits with the new text.
    if (!result.needsApproval || before.isHeld) {
      final idx = _announcements.indexWhere((a) => a.id == announcementId);
      if (idx != -1) {
        _announcements[idx] = edited(isHeld: result.needsApproval);
      }
    }
    _appendAudit(
      module: 'announcements',
      action: result.needsApproval
          ? 'Ajukan perubahan pengumuman (perlu persetujuan)'
          : 'Ubah pengumuman',
      oldValue: before.title,
      newValue: cleanTitle,
    );
    notifyListeners();
    return AppSuccess<AnnouncementUpdateResult>(result);
  }

  /// Removes an announcement for every resident, once the server accepts.
  Future<AppResult<void>> deleteAnnouncement(String announcementId) async {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final item = _announcements
        .where((a) => a.id == announcementId)
        .firstOrNull;
    if (item == null) return _announcementGone();
    final cloudDelete = _onCloudDeleteAnnouncement;
    if (cloudDelete != null) {
      if (_isUnsentAnnouncement(item)) return _announcementStillSending();
      final res = await cloudDelete(announcementId);
      if (res.isFailure) return AppFailure(res.errorOrNull!);
    }
    _appendAudit(
      module: 'announcements',
      action: 'Hapus pengumuman',
      oldValue: item.title,
      newValue: '-',
    );
    removeAnnouncement(announcementId);
    return const AppSuccess<void>(null);
  }

  /// Published a moment ago and still without the server's id.
  static bool _isUnsentAnnouncement(Announcement a) => a.id.startsWith('ann_');

  AppFailure<T> _announcementGone<T>() => const AppFailure(
    AppException(
      code: 'ANNOUNCEMENT_GONE',
      message: 'Pengumuman ini sudah tidak ada.',
    ),
  );

  AppFailure<T> _announcementStillSending<T>() => const AppFailure(
    AppException(
      code: 'ANNOUNCEMENT_SENDING',
      message: 'Pengumuman ini masih dikirim. Coba lagi sebentar lagi.',
    ),
  );

  AppResult<AppFeedbackItem> submitAppFeedback({
    required String category,
    required int satisfactionScore,
    required String description,
  }) {
    if (description.trim().isEmpty) {
      return const AppFailure(
        AppException(
          code: 'EMPTY_FEEDBACK',
          message: 'Tuliskan saran atau laporan masalah aplikasi.',
        ),
      );
    }
    final item = AppFeedbackItem(
      id: 'fb_${DateTime.now().microsecondsSinceEpoch}',
      houseLabel: currentHouse.displayLabel,
      category: category,
      satisfactionScore: satisfactionScore.clamp(1, 5),
      description: AppInputValidators.sanitizeText(
        description,
        maxLength: AppTextLimits.longText,
      ),
      submittedAtWib: nowWib,
    );
    _feedbackItems.insert(0, item);
    notifyListeners();

    final cloudFn = _onCloudSubmitFeedback;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(item.satisfactionScore, item.category, item.description).then((
          res,
        ) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _feedbackItems.removeWhere((f) => f.id == item.id);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(item);
  }

  AppResult<void> updateComplexConfig(ComplexConfig updated) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return guardCheck;
    final prevConfig = _config;
    _config = updated;
    _appendAudit(
      module: 'settings',
      action: 'Perbarui pengaturan komplek',
      oldValue: 'Konfigurasi sebelumnya',
      newValue:
          'Interval ${updated.patrolIntervalHours}j · Bonus maks ${RupiahFormatter.format(updated.maxMonthlyBonusIdr)}',
    );
    notifyListeners();

    final cloudFn = _onCloudUpdateComplexConfig;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(updated.toJson()).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _config = prevConfig;
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return const AppSuccess<void>(null);
  }

  /// Renames the housing complex (0125 `rename_complex`). Cloud complexes
  /// go through the RPC first; this keeps the local copy in step and covers
  /// demo mode.
  AppResult<String> renameComplex(String name) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final clean = AppInputValidators.sanitizeText(
      name,
      maxLength: AppTextLimits.shortText,
      singleLine: true,
    );
    if (clean.length < 3 || clean.length > 80) {
      return const AppFailure(
        AppException(
          code: 'INVALID_COMPLEX_NAME',
          message: 'Nama perumahan 3 sampai 80 huruf.',
        ),
      );
    }
    final old = _config.complexName;
    if (old == clean) return AppSuccess<String>(clean);
    _config = _config.copyWith(complexName: clean);
    _appendAudit(
      module: 'settings',
      action: 'Ubah nama perumahan → $clean',
      oldValue: old,
      newValue: clean,
    );
    notifyListeners();
    return AppSuccess<String>(clean);
  }

  /// Updates the signed-in user's own name and WhatsApp number on this
  /// device (demo mode, or right after the server accepted the change).
  /// The new name also replaces the old one on the user's houses.
  AppResult<void> updateOwnProfile({String? fullName, String? phone}) {
    final name = fullName == null
        ? null
        : AppInputValidators.sanitizeText(
            fullName,
            maxLength: AppTextLimits.personName,
            singleLine: true,
          );
    if (name != null && name.length < 3) {
      return const AppFailure(
        AppException(code: 'INVALID_NAME', message: 'Isi nama lengkap.'),
      );
    }
    final oldName = _currentUser.fullName;
    _currentUser = _currentUser.copyWith(
      fullName: name ?? _currentUser.fullName,
      phone: phone ?? _currentUser.phone,
    );
    if (name != null && name != oldName) {
      for (var i = 0; i < _houses.length; i++) {
        final h = _houses[i];
        if (!_currentUser.houseIds.contains(h.id)) continue;
        if (!h.residentNames.contains(oldName)) continue;
        _houses[i] = h.copyWith(
          residentNames: <String>[
            for (final n in h.residentNames) n == oldName ? name : n,
          ],
          residentTypes: <String, HouseMemberType>{
            for (final e in h.residentTypes.entries)
              e.key == oldName ? name : e.key: e.value,
          },
        );
      }
    }
    notifyListeners();
    return const AppSuccess<void>(null);
  }

  AppResult<void> updateFeatureFlags(FeatureFlags updatedFlags) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return guardCheck;
    final prevConfig = _config;
    _config = _config.copyWith(featureFlags: updatedFlags);
    _appendAudit(
      module: 'settings',
      action: 'Ubah modul fitur opsional (Task 6.10)',
      oldValue: 'Flag lama',
      newValue: updatedFlags.hasAnyCommunityModuleEnabled
          ? 'Ada modul pelengkap diaktifkan'
          : 'Mode pilot standar',
    );
    notifyListeners();

    final cloudFn = _onCloudUpdateComplexConfig;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(<String, dynamic>{'featureFlags': updatedFlags.toJson()}).then((
          res,
        ) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _config = prevConfig;
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return const AppSuccess<void>(null);
  }

  AppResult<int> importHousesFromCsvSetup(String csvText) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    final rows = csvText
        .split(RegExp(r'\r?\n'))
        .map((r) => r.trim())
        .where((r) => r.isNotEmpty)
        .toList();
    if (rows.isEmpty) {
      return const AppFailure(
        AppException(
          code: 'EMPTY_IMPORT',
          message: 'Data Excel/CSV rumah masih kosong.',
        ),
      );
    }
    if (csvText.length > AppTextLimits.csvPaste) {
      return _fail(
        'CSV_TOO_LARGE',
        'Data terlalu besar. Impor paling banyak sekitar 1.000 rumah sekali jalan.',
      );
    }
    var validCount = 0;
    final seen = <String>{};
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final lineNo = i + 1;
      final cols = (row.contains(';') ? row.split(';') : row.split(','))
          .map((c) => c.trim())
          .toList();
      if (lineNo == 1 && cols.first.toLowerCase() == 'blok') {
        continue; // baris judul template Excel
      }
      if (cols.length < 3 || cols.take(3).any((c) => c.isEmpty)) {
        return _fail(
          'INVALID_ROW',
          'Baris $lineNo salah: "$row". Isi lengkap Blok,Nomor,Gang.',
        );
      }
      if (!RegExp(r'^[0-9]{1,4}[A-Za-z]?$').hasMatch(cols[1])) {
        return _fail(
          'INVALID_ROW',
          'Baris $lineNo: nomor rumah "${cols[1]}" harus angka (contoh 15 atau 15A).',
        );
      }
      final normalized = KomplekOnboarding.normalizeAddress(cols[0], cols[1]);
      if (normalized == null) {
        return _fail(
          'INVALID_ROW',
          'Baris $lineNo: blok atau nomor rumah "${cols[0]}-${cols[1]}" tidak valid.',
        );
      }
      final key = '${normalized.block}-${normalized.number}';
      if (!seen.add(key)) {
        return _fail(
          'DUPLICATE_ROW',
          'Baris $lineNo: rumah $key tertulis dua kali.',
        );
      }
      validCount++;
    }
    if (validCount == 0) {
      return _fail(
        'EMPTY_IMPORT',
        'Belum ada baris data rumah di bawah judul.',
      );
    }
    // Every row is valid: add the houses that are not in the list yet.
    var added = 0;
    final importPayload = <Map<String, dynamic>>[];
    final prevHouses = List<House>.from(_houses);
    for (var i = 0; i < rows.length; i++) {
      final cols =
          (rows[i].contains(';') ? rows[i].split(';') : rows[i].split(','))
              .map((c) => c.trim())
              .toList();
      if (i == 0 && cols.first.toLowerCase() == 'blok') continue;
      final address = KomplekOnboarding.normalizeAddress(cols[0], cols[1]);
      if (address == null ||
          findHouseByAddress(address.block, address.number) != null) {
        continue;
      }
      final gang = AppInputValidators.sanitizeText(
        cols[2],
        maxLength: AppTextLimits.shortText,
      );
      _addHouse(
        id: KomplekOnboarding.houseIdFor(address.block, address.number),
        block: address.block,
        number: address.number,
        gang: gang,
        status: HouseStatus.occupied,
      );
      importPayload.add(<String, dynamic>{
        'block': address.block,
        'number': address.number,
        'gang': gang,
        'status': 'occupied',
      });
      added++;
    }
    _setupCompletedSteps = 10;
    _dismissedReadiness.add(ReadinessItem.imporExcel);
    _appendAudit(
      module: 'setup',
      action: 'Impor template Excel rumah ($validCount baris)',
      oldValue: '-',
      newValue: '$added rumah baru ditambahkan',
    );
    notifyListeners();

    final cloudFn = _onCloudImportHouses;
    if (cloudFn != null && !isDemoMode && importPayload.isNotEmpty) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(importPayload).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _houses
                ..clear()
                ..addAll(prevHouses);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(validCount);
  }

  /// Imports structured house rows (e.g. from Excel) without losing commas in
  /// gang names or house occupancy status (`Kosong` / `Kontrak` / `Dihuni`).
  AppResult<int> importStructuredHouses(
    List<({String block, String number, String gang, HouseStatus status})> rows,
  ) {
    final guard = _requireActiveCommitteeWriter();
    if (guard.isFailure) return AppFailure<int>(guard.errorOrNull!);
    if (rows.isEmpty) {
      return _fail('EMPTY_IMPORT', 'Belum ada baris data rumah untuk diimpor.');
    }

    final seen = <String>{};
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final lineNo = i + 1;
      final normalized = KomplekOnboarding.normalizeAddress(
        row.block,
        row.number,
      );
      if (normalized == null) {
        return _fail(
          'INVALID_ROW',
          'Baris $lineNo: blok atau nomor rumah "${row.block}-${row.number}" tidak valid.',
        );
      }
      final key = '${normalized.block}-${normalized.number}';
      if (!seen.add(key)) {
        return _fail(
          'DUPLICATE_ROW',
          'Baris $lineNo: rumah $key tertulis dua kali.',
        );
      }
    }

    var added = 0;
    final importPayload = <Map<String, dynamic>>[];
    final prevHouses = List<House>.from(_houses);
    for (final row in rows) {
      final address = KomplekOnboarding.normalizeAddress(row.block, row.number);
      if (address == null ||
          findHouseByAddress(address.block, address.number) != null) {
        continue;
      }
      final gang = AppInputValidators.sanitizeText(
        row.gang,
        maxLength: AppTextLimits.shortText,
      );
      final statusStr = switch (row.status) {
        HouseStatus.vacant => 'vacant',
        HouseStatus.rented => 'rented',
        HouseStatus.occupied => 'occupied',
      };
      _addHouse(
        id: KomplekOnboarding.houseIdFor(address.block, address.number),
        block: address.block,
        number: address.number,
        gang: gang.isEmpty ? 'Gang Utama' : gang,
        status: row.status,
      );
      importPayload.add(<String, dynamic>{
        'block': address.block,
        'number': address.number,
        'gang': gang.isEmpty ? 'Gang Utama' : gang,
        'status': statusStr,
      });
      added++;
    }
    _setupCompletedSteps = 10;
    _dismissedReadiness.add(ReadinessItem.imporExcel);
    _appendAudit(
      module: 'setup',
      action: 'Impor $added rumah dari Excel',
      oldValue: '-',
      newValue: '${_houses.length} rumah',
    );
    notifyListeners();

    final cloudFn = _onCloudImportHouses;
    if (cloudFn != null && !isDemoMode && importPayload.isNotEmpty) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(importPayload).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _houses
                ..clear()
                ..addAll(prevHouses);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess<int>(added);
  }

  AppResult<void> lockInitialSetupAndOpen() {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return guardCheck;
    if (_legacyDisputes.any((d) => d.isPending)) {
      return _fail(
        'PENDING_LEGACY_DISPUTES',
        'Masih ada sanggahan tunggakan lama yang belum dijawab. Selesaikan dulu sebelum mengunci data awal.',
      );
    }
    final prevSteps = _setupCompletedSteps;
    final prevLocked = _initialSetupLocked;
    final prevLegacy = _legacySettings;
    _setupCompletedSteps = 11;
    _initialSetupLocked = true;
    _legacySettings = _legacySettings.copyWith(
      isLocked: true,
      lockedAtUtc: DateTime.now().toUtc(),
      appStartMonth: _legacySettings.appStartMonth ?? appStartMonth,
    );
    _appendAudit(
      module: 'setup',
      action: 'Kunci setup awal komplek & buka untuk warga',
      oldValue: 'Persiapan',
      newValue: 'Terkunci & Aktif (${_houses.length} rumah)',
    );
    notifyListeners();

    final cloudFn = _onCloudLockInitialSetup;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn().then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _setupCompletedSteps = prevSteps;
              _initialSetupLocked = prevLocked;
              _legacySettings = prevLegacy;
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return const AppSuccess<void>(null);
  }

  AppResult<String> exportComplexSnapshotJson() {
    final allowed = _currentUser.canManageCommitteeFeatures;
    if (!allowed) {
      return const AppFailure(
        AppException(
          code: 'UNAUTHORIZED',
          message: 'Ekspor & pulihkan data hanya untuk pengurus eksekutif.',
        ),
      );
    }
    final payload = <String, dynamic>{
      'exportedAtWib': nowWib.toIso8601String(),
      'config': _config.toJson(),
      'housesCount': _houses.length,
      'guardsCount': _guards.length,
      'accountsCount': _bankAccounts.length,
      'transactionsCount': _transactions.length,
    };
    return AppSuccess(const JsonEncoder.withIndent('  ').convert(payload));
  }

  void allowGuestVisit(String visitId) {
    final idx = _guestVisits.indexWhere((g) => g.id == visitId);
    if (idx == -1) return;
    final current = _guestVisits[idx];
    _guestVisits[idx] = GuestVisit(
      id: current.id,
      guestName: current.guestName,
      targetHouseId: current.targetHouseId,
      targetHouseLabel: current.targetHouseLabel,
      purpose: current.purpose,
      visitorCount: current.visitorCount,
      plateNormalized: current.plateNormalized,
      status: GuestVisitStatus.allowed,
      createdAtWib: current.createdAtWib,
      isOvernight: current.isOvernight,
    );
    notifyListeners();

    final cloudFn = _onCloudAllowGuestVisit;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(visitId).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final rIdx = _guestVisits.indexWhere((g) => g.id == current.id);
              if (rIdx != -1) {
                _guestVisits[rIdx] = current;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
  }

  void markPackagePickedUp(String packageId, String pickerName) {
    final idx = _packages.indexWhere((p) => p.id == packageId);
    if (idx == -1) return;
    final current = _packages[idx];
    final cleanPicker = AppInputValidators.sanitizeText(
      pickerName,
      maxLength: AppTextLimits.personName,
      singleLine: true,
    );
    final effectivePicker = cleanPicker.isEmpty
        ? current.recipientName
        : cleanPicker;
    _packages[idx] = PackageItem(
      id: current.id,
      houseId: current.houseId,
      houseLabel: current.houseLabel,
      recipientName: '$effectivePicker (diambil)',
      pickupCode: current.pickupCode,
      status: PackageStatus.pickedUp,
      receivedAtWib: current.receivedAtWib,
      isPerishable: current.isPerishable,
      isDamaged: current.isDamaged,
    );
    notifyListeners();

    final cloudFn = _onCloudMarkPackagePickedUp;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(packageId, effectivePicker).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final rIdx = _packages.indexWhere((p) => p.id == current.id);
              if (rIdx != -1) {
                _packages[rIdx] = current;
              }
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
  }

  static String? _ratingNote(String? raw) {
    final note = AppInputValidators.sanitizeText(
      raw ?? '',
      maxLength: AppTextLimits.note,
    );
    return note.isEmpty ? null : note;
  }

  AppResult<void> submitGuardRatings({
    required Map<String, int> starsByGuardId,
    String? comment,
    Map<String, String>? commentsByGuardId,
  }) {
    final month = guardRatingMonth;
    if (!isGuardRatingOpen) {
      return _fail(
        'RATING_NOT_OPEN',
        'Penilaian satpam ${month.label} dibuka tanggal $guardRatingOpenDay sampai $guardRatingLastDay ${month.fullName}.',
      );
    }
    if (isRatingMonthLocked(month)) {
      return _fail(
        'RATING_LOCKED',
        'Penilaian ${month.label} sudah ditutup pengurus.',
      );
    }
    final ratingKey = '${currentHouse.id}_${month.isoMonth}';
    if (_ratedHouseMonthKeys.contains(ratingKey)) {
      return _fail(
        'ALREADY_RATED',
        'Rumah ${currentHouse.displayLabel} sudah memberi nilai untuk ${month.label}. Terima kasih!',
      );
    }
    if (starsByGuardId.isEmpty ||
        starsByGuardId.values.any((v) => v < 1 || v > 5)) {
      return _fail(
        'INVALID_STARS',
        'Beri 1 sampai 5 bintang untuk tiap satpam.',
      );
    }
    final prevRatings = List<GuardMonthlyRatingSummary>.from(_guardRatings);
    _ratedHouseMonthKeys.add(ratingKey);
    _ratedHouseMonthAt[ratingKey] = nowWib;
    for (final entry in starsByGuardId.entries) {
      final note = AppInputValidators.sanitizeText(
        commentsByGuardId?[entry.key] ?? '',
      );
      final notes = note.isEmpty ? const <String>[] : <String>[note];
      final idx = _guardRatings.indexWhere(
        (r) => r.guardId == entry.key && r.periodMonth == month,
      );
      if (idx != -1) {
        final existing = _guardRatings[idx];
        _guardRatings[idx] = GuardMonthlyRatingSummary(
          guardId: existing.guardId,
          periodMonth: existing.periodMonth,
          citizenStars: <int>[...existing.citizenStars, entry.value],
          coordinatorStars: existing.coordinatorStars,
          isLocked: existing.isLocked,
          citizenComments: <String>[...existing.citizenComments, ...notes],
        );
      } else if (_guardById(entry.key) != null) {
        _guardRatings.add(
          GuardMonthlyRatingSummary(
            guardId: entry.key,
            periodMonth: month,
            citizenStars: <int>[entry.value],
            coordinatorStars: 4.0,
            citizenComments: notes,
          ),
        );
      }
    }
    notifyListeners();

    final cloudFn = _onCloudSubmitGuardRatings;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      final payload = <Map<String, dynamic>>[
        for (final entry in starsByGuardId.entries)
          <String, dynamic>{
            'guard_id': entry.key,
            'stars': entry.value,
            'comment': ?_ratingNote(commentsByGuardId?[entry.key]),
          },
      ];
      unawaited(
        cloudFn(month, payload).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _ratedHouseMonthKeys.remove(ratingKey);
              _ratedHouseMonthAt.remove(ratingKey);
              _guardRatings
                ..clear()
                ..addAll(prevRatings);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return const AppSuccess<void>(null);
  }

  /// Whether the active house already rated guards for the open rating month.
  bool get hasRatedGuardsThisPeriod => _ratedHouseMonthKeys.contains(
    '${currentHouse.id}_${guardRatingMonth.isoMonth}',
  );

  /// AB-22: warga menilai satpam untuk bulan berjalan (WIB), dan hanya dari
  /// tanggal [guardRatingOpenDay] sampai akhir bulan. Server memeriksa hal
  /// yang sama di `submit_guard_ratings`.
  static const int guardRatingOpenDay = 20;

  /// Bulan yang dinilai warga: bulan berjalan menurut jam WIB.
  BillingMonth get guardRatingMonth {
    final now = nowWib;
    return BillingMonth(now.year, now.month);
  }

  /// Tanggal terakhir bulan berjalan (28 sampai 31).
  int get guardRatingLastDay {
    final now = nowWib;
    return DateTime(now.year, now.month + 1, 0).day;
  }

  /// True dari tanggal 20 sampai akhir bulan berjalan.
  bool get isGuardRatingOpen => nowWib.day >= guardRatingOpenDay;

  /// Kapan rumah aktif mengirim penilaian satpam bulan berjalan (WIB), atau
  /// null bila belum.
  DateTime? get guardRatingCompletedAtWib =>
      _ratedHouseMonthAt['${currentHouse.id}_${guardRatingMonth.isoMonth}'];

  /// Poin keaktifan: penilaian dikirim dalam 24 jam pertama sejak dibuka,
  /// yaitu sebelum tanggal 21 pukul 00.00 WIB.
  bool get ratedGuardsWithinFirst24Hours {
    final at = guardRatingCompletedAtWib;
    if (at == null) return false;
    final month = guardRatingMonth;
    // Jam WIB disimpan sebagai jam dinding; bandingkan dengan jenis DateTime
    // yang sama supaya zona waktu HP tidak berpengaruh.
    final deadline = at.isUtc
        ? DateTime.utc(month.year, month.month, guardRatingOpenDay + 1)
        : DateTime(month.year, month.month, guardRatingOpenDay + 1);
    return at.isBefore(deadline);
  }

  /// Skor warga aktif rumah aktif untuk bulan berjalan. Hanya menghitung yang
  /// benar-benar tercatat; kehadiran kegiatan belum dicatat aplikasi, jadi
  /// belum memberi poin.
  CitizenActivenessScore get currentHouseActiveness {
    final house = currentHouse;
    final period = BillingMonth.fromWib(nowWib);
    return financeEngine.calculateCitizenActiveness(
      house: house,
      periodMonth: period,
      ratedAllGuardsInWindow: hasRatedGuardsThisPeriod,
      ratedWithinFirst24Hours: ratedGuardsWithinFirst24Hours,
      ratingCompletedAtWib: guardRatingCompletedAtWib,
      houseComplaintsInMonth: <Complaint>[
        for (final c in _complaints)
          if (c.houseId == house.id &&
              c.createdAtWib.year == period.year &&
              c.createdAtWib.month == period.month)
            c,
      ],
      paidDuesByTenth: _paidByTenth(house.id, period),
      attendedEventsCount: 0,
      isCommitteeHouse: _currentUser.hasCommitteeRole,
      recentWonMonths: const <BillingMonth>[],
      config: _config,
    );
  }

  /// Tagihan [month] lunas dengan pembayaran paling lambat tanggal 10. Lunas
  /// tanpa pembayaran yang tercatat (misalnya dari saldo) dianggap tepat waktu.
  bool _paidByTenth(String houseId, BillingMonth month) {
    if (houseStatusForMonth(houseId, month) != BillStatus.paid) return false;
    final lastDay = DateTime.utc(month.year, month.month, 10);
    for (final p in _payments) {
      if (p.houseId != houseId ||
          p.status != PaymentStatus.approved ||
          !p.months.contains(month)) {
        continue;
      }
      final at = p.paidAtDateWib ?? p.submittedAtWib;
      if (DateTime.utc(at.year, at.month, at.day).isAfter(lastDay)) {
        return false;
      }
    }
    return true;
  }

  /// Resolves aggregate status for a house in a specific [month].
  ///
  /// O(1) after the first call per month: statuses for all houses are indexed
  /// in a single pass over the bills (was O(houses × bills) per screen).
  BillStatus houseStatusForMonth(String houseId, BillingMonth month) {
    final index = _houseStatusIndex.putIfAbsent(
      month.isoMonth,
      () => _buildHouseStatusIndex(month),
    );
    return index[houseId] ?? BillStatus.exempt;
  }

  Map<String, BillStatus> _buildHouseStatusIndex(BillingMonth month) {
    final allPaid = <String, bool>{};
    final anyPending = <String, bool>{};
    for (final b in _billStore) {
      if (b.month != month || b.status == BillStatus.exempt) continue;
      allPaid[b.houseId] =
          (allPaid[b.houseId] ?? true) && b.status == BillStatus.paid;
      if (b.status == BillStatus.pendingVerification) {
        anyPending[b.houseId] = true;
      }
    }
    return <String, BillStatus>{
      for (final houseId in allPaid.keys)
        houseId: allPaid[houseId]!
            ? BillStatus.paid
            : (anyPending[houseId] ?? false)
            ? BillStatus.pendingVerification
            : BillStatus.unpaid,
    };
  }

  ({int paidCount, int pendingCount, int unpaidCount, int activeHouseCount})
  collectionProgressForMonth(BillingMonth month) {
    var paid = 0;
    var pending = 0;
    var unpaid = 0;
    for (final house in _houses) {
      if (house.isMergedChild ||
          (house.status == HouseStatus.vacant &&
              house.vacantFeeMode == VacantFeeMode.exempt)) {
        continue;
      }
      final status = houseStatusForMonth(house.id, month);
      switch (status) {
        case BillStatus.paid:
          paid++;
        case BillStatus.pendingVerification:
          pending++;
        case BillStatus.unpaid:
          unpaid++;
        case BillStatus.exempt:
          break;
      }
    }
    return (
      paidCount: paid,
      pendingCount: pending,
      unpaidCount: unpaid,
      activeHouseCount: paid + pending + unpaid,
    );
  }

  /// Guard shift check-in with 6-digit PIN verification & mandatory selfie.
  // ---------------------------------------------------------------------------
  // Active guard identity, check-in & monthly attendance recap (S01, S16, P12)
  // ---------------------------------------------------------------------------

  String? _activeGuardId;

  /// The guard operating this device: the one who checked in on the post phone,
  /// otherwise the guard profile linked to the logged-in account.
  GuardProfile? get currentGuard {
    final id = _activeGuardId;
    if (id != null && !_guardSessionExpired(id)) {
      for (final g in _guards) {
        if (g.id == id) return g;
      }
    }
    for (final g in _guards) {
      if (g.userId == _currentUser.id) return g;
    }
    return null;
  }

  /// The guard's latest attendance belongs to a shift that ended more than
  /// [guardAutoEndGrace] ago, so the post phone no longer shows them on duty.
  bool _guardSessionExpired(String guardId) {
    ShiftAttendance? latest;
    for (final a in _attendances) {
      if (a.guardId == guardId) latest = a;
    }
    if (latest == null) return false;
    return latest.logoutAtWib != null || _attendanceExpired(latest);
  }

  ShiftAssignment? _assignmentById(String id) {
    for (final a in _shiftAssignments) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// The guard's own shift that can be checked into right now (from
  /// `shiftCheckInEarlyMinutes` before start until shift end).
  ShiftAssignment? checkInAssignmentFor(String guardId) {
    final now = nowWib;
    final early = Duration(minutes: _config.shiftCheckInEarlyMinutes);
    ShiftAssignment? best;
    for (final a in _shiftAssignments) {
      if (a.guardId != guardId || a.isWeeklyOffSlot || !a.isPublished) continue;
      if (now.isBefore(a.startWib.subtract(early)) || !now.isBefore(a.endWib)) {
        continue;
      }
      // Dua shift berurutan: menjelang serah terima, yang dimaksud adalah
      // shift yang akan mulai, sama seperti di server.
      if (best == null || a.startWib.isAfter(best.startWib)) best = a;
    }
    return best;
  }

  /// Open (not logged-out) attendance whose shift has not ended yet.
  ShiftAttendance? activeAttendanceFor(String guardId) {
    final now = nowWib;
    for (final att in _attendances.reversed) {
      if (att.guardId != guardId || att.logoutAtWib != null) continue;
      final assign = _assignmentById(att.assignmentId);
      if (assign != null && now.isBefore(assign.endWib)) return att;
    }
    return null;
  }

  /// Patrol round the guard should be photographing now. Creates the round for
  /// the current window when the guard is on duty and it does not exist yet.
  PatrolRound? activeRoundFor(String guardId) {
    final att = activeAttendanceFor(guardId);
    if (att == null) return null;
    final assign = _assignmentById(att.assignmentId);
    if (assign == null) return null;
    final now = nowWib;
    final windows = scheduleEngine.generatePatrolWindows(
      assignment: assign,
      config: _config,
    );
    PatrolRound? existing(PatrolWindow w) {
      for (final r in _patrolRounds) {
        if (r.assignmentId == assign.id &&
            r.guardId == guardId &&
            r.window.roundNumber == w.roundNumber) {
          return r;
        }
      }
      return null;
    }

    // Selama toleransi, dua ronde bisa berlaku sekaligus: ronde lama yang
    // belum selesai didahulukan. Kalau sudah selesai, langsung ronde baru.
    PatrolWindow? current;
    for (final w in windows) {
      if (now.isBefore(w.windowStartWib) || now.isAfter(w.toleranceEndWib)) {
        continue;
      }
      current = w;
      final status = existing(w)?.status;
      if (status == null ||
          status == PatrolRoundStatus.open ||
          status == PatrolRoundStatus.missed) {
        break;
      }
    }
    if (current == null) return null;
    final found = existing(current);
    if (found != null) return found;
    final round = PatrolRound(
      id: 'round_${assign.id}_${current.roundNumber}',
      assignmentId: assign.id,
      guardId: guardId,
      window: current,
      status: PatrolRoundStatus.open,
      photos: const <PatrolPhotoCapture>[],
    );
    _patrolRounds.insert(0, round);
    return round;
  }

  /// Id [round] has now. A data refresh replaces the local id of a round with
  /// the server's while the camera or GPS is still busy.
  String currentRoundId(PatrolRound round) {
    if (_patrolRounds.any((r) => r.id == round.id)) return round.id;
    for (final r in _patrolRounds) {
      if (r.assignmentId == round.assignmentId &&
          r.window.roundNumber == round.window.roundNumber) {
        return r.id;
      }
    }
    // The refresh dropped a round the server does not know yet.
    _patrolRounds.insert(0, round);
    return round.id;
  }

  /// Latest round of a guard (active one first) for read-only displays.
  PatrolRound? latestRoundFor(String guardId) {
    final active = activeRoundFor(guardId);
    if (active != null) return active;
    PatrolRound? latest;
    for (final r in _patrolRounds) {
      if (r.guardId != guardId) continue;
      if (latest == null ||
          r.window.windowStartWib.isAfter(latest.window.windowStartWib)) {
        latest = r;
      }
    }
    return latest;
  }

  AppResult<ShiftAttendance> startGuardShift({
    required String guardId,
    required String enteredPin,
    required bool selfieCaptured,
    Uint8List? selfieBytes,
    bool skipLocalPinCheck = false,
    String? serverAttendanceId,
    String? serverAssignmentId,
  }) {
    GuardProfile? guard;
    for (final g in _guards) {
      if (g.id == guardId) guard = g;
    }
    if (guard == null || !guard.isActive) {
      return const AppFailure(
        AppException(
          code: 'GUARD_NOT_FOUND',
          message: 'Data satpam tidak ditemukan atau sudah tidak aktif.',
        ),
      );
    }
    if (!skipLocalPinCheck) {
      final pinCheck = pinAuthService.verifyPin(
        guardId: guardId,
        enteredPin: enteredPin,
      );
      if (pinCheck.isFailure) {
        return AppFailure(pinCheck.errorOrNull!);
      }
    }
    if (!selfieCaptured) {
      return const AppFailure(
        AppException(
          code: 'SELFIE_REQUIRED',
          message: 'Selfie awal shift wajib diambil di pos.',
        ),
      );
    }

    // Server sudah menerima absen ini untuk shift tertentu; layar mengikutinya.
    final assignment =
        (serverAssignmentId == null
            ? null
            : _assignmentById(serverAssignmentId)) ??
        checkInAssignmentFor(guardId);
    if (assignment == null && !hasGuardSchedule) {
      return const AppFailure(
        AppException(
          code: 'NO_SCHEDULE',
          message:
              'Jadwal satpam belum diterbitkan. Minta ketua atau koordinator '
              'keamanan menerbitkan jadwal di Persiapan komplek.',
        ),
      );
    }
    if (assignment == null) {
      return AppFailure(
        AppException(
          code: 'NO_SHIFT_NOW',
          message:
              'Tidak ada jadwal shift ${guard.fullName} saat ini. Masuk shift paling cepat ${_config.shiftCheckInEarlyMinutes} menit sebelum jam mulai.',
        ),
      );
    }

    // Resume: same guard already checked in for this shift.
    for (final att in _attendances) {
      if (att.guardId == guardId &&
          att.assignmentId == assignment.id &&
          att.logoutAtWib == null) {
        _activeGuardId = guardId;
        notifyListeners();
        return AppSuccess(att);
      }
    }

    // One post, one active guard. Overlap is only allowed for a normal handover
    // (the other guard's shift ends by the time this shift starts).
    for (final att in _attendances) {
      if (serverAttendanceId != null) break;
      if (att.guardId == guardId || att.logoutAtWib != null) continue;
      final other = _assignmentById(att.assignmentId);
      if (other == null || !nowWib.isBefore(other.endWib)) continue;
      if (other.endWib.isAfter(assignment.startWib)) {
        final otherName = _guards
            .firstWhere((g) => g.id == att.guardId, orElse: () => guard!)
            .fullName;
        return AppFailure(
          AppException(
            code: 'POST_OCCUPIED',
            message:
                'Pos masih dipegang $otherName sampai ${WibDateTime.formatClockZone(other.endWib)}. Lakukan serah terima dengan koordinator dulu.',
          ),
        );
      }
    }

    final attendance = ShiftAttendance(
      id: (serverAttendanceId != null && serverAttendanceId.trim().isNotEmpty)
          ? serverAttendanceId.trim()
          : 'att_${DateTime.now().microsecondsSinceEpoch}',
      assignmentId: assignment.id,
      guardId: guardId,
      loginAtWib: nowWib,
      selfieCaptured: true,
      selfieBytes: selfieBytes,
    );
    _attendances.add(attendance);
    _activeGuardId = guardId;
    _appendAudit(
      module: 'attendance',
      action: 'Mulai shift ${assignment.shiftConfig.label}',
      oldValue: 'Belum masuk',
      newValue: 'Aktif di pos',
      actorOverride: guard.fullName,
    );
    notifyListeners();
    return AppSuccess(attendance);
  }

  /// How long after a shift ends the post phone still shows that guard as
  /// on duty. After this the guard is signed out automatically (S01).
  static const Duration guardAutoEndGrace = Duration(minutes: 30);

  /// True when [att] belongs to a shift that ended more than
  /// [guardAutoEndGrace] ago.
  bool _attendanceExpired(ShiftAttendance att) {
    final assign = _assignmentById(att.assignmentId);
    if (assign == null) {
      return !nowWib.isBefore(att.loginAtWib.add(const Duration(hours: 24)));
    }
    return !nowWib.isBefore(assign.endWib.add(guardAutoEndGrace));
  }

  /// Ends the guard's open shift on this phone (the server call, when there
  /// is one, is made by the screen first).
  AppResult<int> endGuardShift(String guardId) {
    final guard = _guardById(guardId);
    if (guard == null) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    var closed = 0;
    for (var i = 0; i < _attendances.length; i++) {
      final att = _attendances[i];
      if (att.guardId == guardId && att.logoutAtWib == null) {
        _attendances[i] = att.copyWith(logoutAtWib: nowWib);
        closed++;
      }
    }
    if (_activeGuardId == guardId) _activeGuardId = null;
    _appendAudit(
      module: 'attendance',
      action: 'Akhiri shift',
      oldValue: 'Aktif di pos',
      newValue: 'Selesai',
      actorOverride: guard.fullName,
    );
    notifyListeners();
    return AppSuccess(closed);
  }

  /// Sets a guard's monthly salary (permanent) and per-shift rate (reserve).
  AppResult<GuardProfile> setGuardRates({
    required String guardId,
    required int baseSalaryIdr,
    required int reserveShiftRateIdr,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    if (!_currentUser.canManageGuards && !_currentUser.canVerifyPayments) {
      return _fail(
        'FORBIDDEN',
        'Hanya ketua, koordinator keamanan, atau bendahara yang bisa mengatur gaji satpam.',
      );
    }
    if (baseSalaryIdr < 0 ||
        baseSalaryIdr > 50000000 ||
        reserveShiftRateIdr < 0 ||
        reserveShiftRateIdr > 5000000) {
      return _fail(
        'INVALID_AMOUNT',
        'Isi gaji dan tarif per shift dengan angka yang wajar.',
      );
    }
    final index = _guards.indexWhere((g) => g.id == guardId);
    if (index < 0) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final old = _guards[index];
    final updated = old.withRates(
      baseSalaryIdr: baseSalaryIdr,
      reserveShiftRateIdr: reserveShiftRateIdr,
      effectiveMonth: BillingMonth.fromWib(nowWib),
    );
    _guards[index] = updated;
    _appendAudit(
      module: 'payroll',
      action: 'Atur gaji ${old.fullName}',
      oldValue: old.guardType == GuardType.permanent
          ? RupiahFormatter.format(old.baseSalaryIdr)
          : '${RupiahFormatter.format(old.reserveShiftRateIdr)}/shift',
      newValue: old.guardType == GuardType.permanent
          ? RupiahFormatter.format(baseSalaryIdr)
          : '${RupiahFormatter.format(reserveShiftRateIdr)}/shift',
    );
    notifyListeners();
    return AppSuccess(updated);
  }

  /// Checks if a guard has any active/published schedule or attendance.
  bool hasActiveGuardSchedule(String guardId) {
    final now = nowWib;
    final hasPublishedAssignment = _shiftAssignments.any(
      (a) => a.guardId == guardId && a.isPublished && a.endWib.isAfter(now),
    );
    if (hasPublishedAssignment) return true;
    final hasAttendance = _attendances.any((a) => a.guardId == guardId);
    if (hasAttendance) return true;
    return false;
  }

  /// Updates an existing guard's profile info (name, phone, phoneMode, guardType, rates).
  AppResult<GuardProfile> updateGuardProfile({
    required String guardId,
    required String fullName,
    required String phone,
    required GuardPhoneMode phoneMode,
    required GuardType guardType,
    int? baseSalaryIdr,
    int? reserveShiftRateIdr,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    if (!_currentUser.canManageGuards) {
      return _fail(
        'FORBIDDEN',
        'Hanya pengurus yang bisa mengubah data satpam.',
      );
    }
    final index = _guards.indexWhere((g) => g.id == guardId);
    if (index < 0) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final nameError = AppInputValidators.validateFullName(
      fullName,
      fieldName: 'Nama satpam',
    );
    if (nameError != null) {
      return _fail('INVALID_GUARD', nameError);
    }
    final phoneError =
        phoneMode == GuardPhoneMode.personal && phone.trim().isNotEmpty
        ? AppInputValidators.validateIndonesianPhone(
            phone,
            fieldName: 'Nomor HP satpam',
            required: false,
          )
        : null;
    if (phoneError != null) {
      return _fail('INVALID_PHONE', phoneError);
    }
    final cleanName = AppInputValidators.sanitizeText(
      fullName,
      maxLength: AppTextLimits.personName,
    );
    final old = _guards[index];
    final cleanPhone = phone.trim().isEmpty
        ? ''
        : AppInputValidators.normalizeIndonesianPhone(phone);
    if (cleanPhone.isNotEmpty &&
        cleanPhone != AppInputValidators.normalizeIndonesianPhone(old.phone) &&
        _guards.any(
          (g) =>
              g.id != guardId &&
              g.isActive &&
              g.phone.isNotEmpty &&
              AppInputValidators.normalizeIndonesianPhone(g.phone) ==
                  cleanPhone,
        )) {
      return _fail(
        'DUPLICATE_PHONE',
        'Nomor HP ini sudah dipakai satpam lain.',
      );
    }
    final parts = cleanName.split(' ').where((p) => p.isNotEmpty).toList();
    final initials = parts.length >= 2
        ? '${parts[0][0]}${parts[1][0]}'.toUpperCase()
        : cleanName.substring(0, cleanName.length >= 2 ? 2 : 1).toUpperCase();
    final updated = old.copyWith(
      fullName: cleanName,
      initials: initials,
      phone: cleanPhone,
      guardType: guardType,
      phoneMode: phoneMode,
      baseSalaryIdr: baseSalaryIdr ?? old.baseSalaryIdr,
      reserveShiftRateIdr: reserveShiftRateIdr ?? old.reserveShiftRateIdr,
    );
    _guards[index] = updated;
    _appendAudit(
      module: 'guards',
      action: 'Ubah satpam $cleanName',
      oldValue: '${old.fullName} (${old.guardType.name})',
      newValue: '$cleanName (${guardType.name})',
    );
    notifyListeners();
    return AppSuccess(updated);
  }

  /// Deletes a guard profile permanently if they have no active schedule.
  AppResult<void> deleteGuard(String guardId) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    if (!_currentUser.canManageGuards) {
      return _fail('FORBIDDEN', 'Hanya pengurus yang bisa menghapus satpam.');
    }
    final index = _guards.indexWhere((g) => g.id == guardId);
    if (index < 0) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final g = _guards[index];
    if (hasActiveGuardSchedule(guardId)) {
      return _fail(
        'ACTIVE_SCHEDULE',
        'Satpam ${g.fullName} memiliki jadwal aktif atau riwayat tugas. Nonaktifkan satpam jika sudah tidak bekerja.',
      );
    }
    _guards.removeAt(index);
    _appendAudit(
      module: 'guards',
      action: 'Hapus satpam ${g.fullName}',
      oldValue: g.fullName,
      newValue: 'Dihapus',
    );
    notifyListeners();
    return const AppSuccess(null);
  }

  /// Deactivates a guard profile ("sudah tidak bekerja").
  AppResult<GuardProfile> deactivateGuard(String guardId) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    if (!_currentUser.canManageGuards) {
      return _fail(
        'FORBIDDEN',
        'Hanya pengurus yang bisa menonaktifkan satpam.',
      );
    }
    final index = _guards.indexWhere((g) => g.id == guardId);
    if (index < 0) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final old = _guards[index];
    if (!old.isActive) {
      return _fail(
        'ALREADY_INACTIVE',
        'Satpam ${old.fullName} sudah nonaktif.',
      );
    }
    final updated = old.copyWith(isActive: false, endDateWib: nowWib);
    _guards[index] = updated;
    if (_autoScheduleActive) {
      if (_guards.any((g) => g.isActive)) {
        _regenerateStarterSchedule();
      } else {
        _shiftAssignments.removeWhere(
          (a) => a.guardId == guardId && a.startWib.isAfter(nowWib),
        );
      }
    }
    _appendAudit(
      module: 'guards',
      action: 'Nonaktifkan satpam ${old.fullName}',
      oldValue: 'Aktif',
      newValue: 'Nonaktif',
    );
    notifyListeners();
    return AppSuccess(updated);
  }

  /// Reactivates an inactive guard profile.
  AppResult<GuardProfile> reactivateGuard(String guardId) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    if (!_currentUser.canManageGuards) {
      return _fail(
        'FORBIDDEN',
        'Hanya pengurus yang bisa mengaktifkan satpam.',
      );
    }
    final index = _guards.indexWhere((g) => g.id == guardId);
    if (index < 0) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final old = _guards[index];
    final updated = old.copyWith(isActive: true, clearEndDateWib: true);
    _guards[index] = updated;
    _appendAudit(
      module: 'guards',
      action: 'Aktifkan kembali satpam ${old.fullName}',
      oldValue: 'Nonaktif',
      newValue: 'Aktif',
    );
    notifyListeners();
    return AppSuccess(updated);
  }

  /// Why [slot] cannot be given to another guard now, or null when it can.
  String? shiftReassignBlocker(ShiftAssignment slot) {
    if (!nowWib.isBefore(slot.endWib)) {
      return 'Shift ini sudah selesai.';
    }
    if (_attendances.any((a) => a.assignmentId == slot.id)) {
      return 'Satpam sudah masuk di shift ini.';
    }
    return null;
  }

  /// Puts [guardId] on one shift (a stand-in). Saved on the server first by
  /// the screen when there is one.
  AppResult<ShiftAssignment> assignShiftGuard({
    required String assignmentId,
    required String guardId,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) return AppFailure(guardCheck.errorOrNull!);
    if (!_currentUser.canManageGuards) {
      return _fail(
        'FORBIDDEN',
        'Hanya ketua atau koordinator keamanan yang bisa mengubah jadwal.',
      );
    }
    final idx = _shiftAssignments.indexWhere((a) => a.id == assignmentId);
    if (idx < 0) {
      return _fail('NOT_FOUND', 'Shift ini tidak ada di jadwal.');
    }
    final guard = _guardById(guardId);
    if (guard == null || !guard.isActive) {
      return _fail('INVALID_GUARD', 'Satpam ini sudah tidak aktif.');
    }
    final slot = _shiftAssignments[idx];
    final blocker = shiftReassignBlocker(slot);
    if (blocker != null) return _fail('SHIFT_LOCKED', blocker);
    if (slot.guardId == guardId) return AppSuccess(slot);
    final oldName = slot.guardId == null
        ? 'kosong'
        : (_guardById(slot.guardId!)?.fullName ?? 'Satpam');
    final updated = slot.copyWith(
      guardId: guardId,
      isWeeklyOffSlot: false,
      isPublished: true,
      acknowledged: false,
    );
    _shiftAssignments[idx] = updated;
    _appendAudit(
      module: 'schedules',
      action:
          'Tunjuk ${guard.fullName} untuk shift ${slot.shiftConfig.label} '
          '${WibDateTime.formatDayMonthYear(slot.shiftDateWib)}',
      oldValue: oldName,
      newValue: guard.fullName,
    );
    notifyListeners();
    return AppSuccess(updated);
  }

  /// "Bukan saya" shift hijack protection (`F3.7` / `1.8`): immediately ends
  /// the disputed attendance, locks the guard's PIN so it cannot be reused
  /// until coordinator reset, logs an immutable audit entry, and alerts the
  /// backend if connected.
  AppResult<ShiftAttendance> reportUnauthorizedShiftCheckIn({
    String? attendanceId,
    bool notifyCloud = true,
  }) {
    final me = currentGuard;
    var targetIdx = -1;

    if (attendanceId != null && attendanceId.trim().isNotEmpty) {
      targetIdx = _attendances.lastIndexWhere(
        (a) => a.id == attendanceId.trim(),
      );
    }
    if (targetIdx == -1 && me != null) {
      targetIdx = _attendances.lastIndexWhere(
        (a) => a.guardId == me.id && a.logoutAtWib == null,
      );
      if (targetIdx == -1) {
        targetIdx = _attendances.lastIndexWhere((a) => a.guardId == me.id);
      }
    }
    if (targetIdx == -1) {
      targetIdx = _attendances.lastIndexWhere((a) => a.logoutAtWib == null);
    }

    if (targetIdx == -1) {
      return const AppFailure(
        AppException(
          code: 'NO_ACTIVE_ATTENDANCE',
          message: 'Tidak ada sesi masuk shift aktif yang dapat disanggah.',
        ),
      );
    }

    final target = _attendances[targetIdx];
    // AB-23: hanya absen yang masih berjalan atau selesai < 12 jam lalu.
    final endedAt = target.logoutAtWib;
    if (endedAt != null &&
        nowWib.difference(endedAt) > const Duration(hours: 12)) {
      return const AppFailure(
        AppException(
          code: 'ATTENDANCE_TOO_OLD',
          message:
              '"Bukan saya" hanya untuk absen yang masih berjalan atau selesai kurang dari 12 jam lalu. Hubungi koordinator keamanan.',
        ),
      );
    }
    final guard = _guardById(target.guardId);
    final prevActiveGuardId = _activeGuardId;
    final prevPinRecord = pinAuthService.recordFor(target.guardId);
    final epoch = _remoteHydrationEpoch;

    final updated = target.copyWith(
      logoutAtWib: target.logoutAtWib ?? nowWib,
      shiftFraction: 0,
    );
    _attendances[targetIdx] = updated;
    if (_activeGuardId == target.guardId) {
      _activeGuardId = null;
    }
    pinAuthService.lockGuardPin(target.guardId);
    _appendAudit(
      module: 'satpam',
      action: 'Sanggah masuk shift (Bukan saya) — PIN dikunci otomatis',
      oldValue: 'Aktif di pos',
      newValue: 'Disanggah & PIN terkunci',
      actorOverride: guard?.fullName ?? _currentUser.fullName,
    );
    final cloudHijack = _onCloudUnauthorizedShiftReported;
    if (notifyCloud && cloudHijack != null) {
      unawaited(
        cloudHijack(target.id).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              final aIdx = _attendances.indexWhere((a) => a.id == target.id);
              if (aIdx != -1) {
                _attendances[aIdx] = target;
              }
              _activeGuardId = prevActiveGuardId;
              pinAuthService.restoreRecord(target.guardId, prevPinRecord);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    notifyListeners();
    return AppSuccess(updated);
  }

  /// Adds a completed round to the guard's attendance for that shift, so the
  /// shift counts as attended and feeds points/deductions.
  void _creditCompletedRound(PatrolRound round) {
    for (var i = _attendances.length - 1; i >= 0; i--) {
      final att = _attendances[i];
      if (att.guardId == round.guardId &&
          att.assignmentId == round.assignmentId) {
        _attendances[i] = att.copyWith(
          completedRoundsCount: att.completedRoundsCount + 1,
        );
        return;
      }
    }
  }

  void _uncreditCompletedRound(PatrolRound round) {
    for (var i = _attendances.length - 1; i >= 0; i--) {
      final att = _attendances[i];
      if (att.guardId == round.guardId &&
          att.assignmentId == round.assignmentId) {
        final nextCount = att.completedRoundsCount - 1;
        _attendances[i] = att.copyWith(
          completedRoundsCount: nextCount < 0 ? 0 : nextCount,
        );
        return;
      }
    }
  }

  /// Monthly recap derived from schedule + check-ins + patrol rounds.
  GuardAttendanceRecap attendanceRecapFor(String guardId, BillingMonth month) {
    final now = nowWib;
    bool inMonth(DateTime d) => d.year == month.year && d.month == month.month;

    // Shift yang digantikan tetap milik satpam semula: ia izin, sedangkan
    // penggantinya mendapat shift tambahan.
    final ownAssignments = _shiftAssignments
        .where(
          (a) =>
              a.scheduledGuardId == guardId &&
              !a.isWeeklyOffSlot &&
              a.isPublished &&
              inMonth(a.shiftDateWib),
        )
        .toList();
    final ownIds = ownAssignments.map((a) => a.id).toSet();

    // Masuk lagi setelah keluar tetap satu kehadiran untuk shift itu.
    final sessions = <String, List<ShiftAttendance>>{};
    for (final att in _attendances) {
      if (att.guardId != guardId) continue;
      sessions
          .putIfAbsent(att.assignmentId, () => <ShiftAttendance>[])
          .add(att);
    }

    var attended = 0.0;
    var extra = 0.0;
    var validRounds = 0;
    var missedRounds = 0;
    final attendedAssignmentIds = <String>{};
    for (final entry in sessions.entries) {
      final assign = _assignmentById(entry.key);
      if (assign == null || !inMonth(assign.shiftDateWib)) continue;
      var fraction = 0.0;
      var completed = 0;
      var hasSelfie = false;
      var counts = false;
      for (final att in entry.value) {
        fraction = max(fraction, att.shiftFraction);
        completed = max(completed, att.completedRoundsCount);
        hasSelfie = hasSelfie || att.selfieCaptured;
        counts = counts || att.countsAsAttended;
      }
      validRounds += completed;
      // Ronde yang dimaklumi atau masih disanggah tidak memotong gaji.
      var excused = 0;
      var disputed = 0;
      for (final r in _patrolRounds) {
        if (r.assignmentId != assign.id || r.guardId != guardId) continue;
        if (r.status == PatrolRoundStatus.excusedIncident ||
            r.status == PatrolRoundStatus.excusedWeather) {
          excused++;
        } else if (r.status == PatrolRoundStatus.disputed) {
          disputed++;
        }
      }
      if (!counts && !(hasSelfie && excused + disputed > 0)) continue;
      if (fraction <= 0) continue;
      if (ownIds.contains(assign.id)) {
        attended += fraction;
        attendedAssignmentIds.add(assign.id);
      } else {
        extra += fraction;
      }
      // Only rounds whose deadline already passed can be counted as missed.
      final windows = scheduleEngine.generatePatrolWindows(
        assignment: assign,
        config: _config,
      );
      final dueRounds = windows
          .where((w) => now.isAfter(w.toleranceEndWib))
          .length;
      final expected = (dueRounds * fraction).round();
      final missed = expected - completed - excused - disputed;
      if (missed > 0) missedRounds += missed;
    }

    final absent = ownAssignments
        .where(
          (a) =>
              !now.isBefore(a.endWib) && !attendedAssignmentIds.contains(a.id),
        )
        .length;

    return GuardAttendanceRecap(
      guardId: guardId,
      scheduledShifts: ownAssignments.length.toDouble(),
      attendedShifts: attended,
      extraShifts: extra,
      absentShifts: absent.toDouble(),
      validPatrolRounds: validRounds,
      missedPatrolRounds: missedRounds,
    );
  }

  /// Guards who actually worked at least one shift (regular or substitute/extra)
  /// during [month], sorted by total shifts worked descending (P1.5 / 5.7).
  List<({GuardProfile guard, GuardAttendanceRecap recap})>
  guardsEligibleForRating(BillingMonth month) {
    final eligible = <({GuardProfile guard, GuardAttendanceRecap recap})>[];
    for (final guard in _guards) {
      final recap = attendanceRecapFor(guard.id, month);
      if (recap.attendedShifts + recap.extraShifts > 0) {
        eligible.add((guard: guard, recap: recap));
      }
    }
    eligible.sort((a, b) {
      final totalA = a.recap.attendedShifts + a.recap.extraShifts;
      final totalB = b.recap.attendedShifts + b.recap.extraShifts;
      final cmp = totalB.compareTo(totalA);
      if (cmp != 0) return cmp;
      return a.guard.fullName.compareTo(b.guard.fullName);
    });
    return eligible;
  }

  /// Payslip computed from the real recap (no hand-typed shift counts).
  Payslip payslipFor(String guardId, BillingMonth month) {
    final guard = _guards
        .firstWhere((g) => g.id == guardId)
        .withRatesFor(month);
    final recap = attendanceRecapFor(guardId, month);
    final activities = _extraActivities
        .where(
          (e) =>
              e.guardId == guardId &&
              e.activityDateWib.year == month.year &&
              e.activityDateWib.month == month.month,
        )
        .toList();
    final points = financeEngine.calculateGuardPointsAndDeductions(
      baseSalaryIdr: guard.baseSalaryIdr,
      validPatrolRoundsCount: recap.validPatrolRounds,
      missedPatrolRoundsOnAttendedShifts: recap.missedPatrolRounds,
      approvedActivities: activities,
      config: _config,
    );
    final rating = _guardRatings.firstWhere(
      (r) =>
          r.guardId == guardId &&
          r.periodMonth.year == month.year &&
          r.periodMonth.month == month.month,
      // Belum dinilai bulan itu: pengali netral 1x, bukan nilai bulan lain.
      orElse: () => GuardMonthlyRatingSummary(
        guardId: guardId,
        periodMonth: month,
        citizenStars: const <int>[],
        coordinatorStars: 0,
      ),
    );
    CashAdvance? advance;
    for (final a in _cashAdvances) {
      if (a.guardId == guardId && a.isActive) advance = a;
    }
    String shiftLabel = guard.guardType == GuardType.reserve
        ? 'Cadangan'
        : 'Tetap';
    final labels = <String, int>{};
    for (final a in _shiftAssignments) {
      if (a.guardId == guardId &&
          a.shiftDateWib.year == month.year &&
          a.shiftDateWib.month == month.month) {
        labels[a.shiftConfig.label] = (labels[a.shiftConfig.label] ?? 0) + 1;
      }
    }
    if (labels.length == 1) shiftLabel = labels.keys.first;
    if (labels.length > 1) shiftLabel = 'Bergilir';

    final estimate = financeEngine.calculateMonthlyPayslip(
      guard: guard,
      shiftLabel: shiftLabel,
      periodMonth: month,
      scheduledShifts: recap.scheduledShifts,
      attendedShifts: recap.attendedShifts,
      extraShiftsCount: recap.extraShifts,
      pointsSummary: points,
      ratingSummary: rating,
      activeCashAdvance: advance,
      config: _config,
    );
    // Sudah dibayar: tampilkan angka yang benar-benar dicatat, bukan hitungan
    // ulang yang bisa berubah karena data baru.
    final paid = _recordedPayslips['${guardId}_${month.isoMonth}'];
    return paid == null
        ? estimate
        : paid.withDetailsFrom(estimate, carryOverIdr: advance?.remainingIdr);
  }

  /// Whether residents or the coordinator rated this guard for [month].
  bool hasGuardRating(String guardId, BillingMonth month) => _guardRatings.any(
    (r) =>
        r.guardId == guardId &&
        r.periodMonth == month &&
        (r.coordinatorStars > 0 || r.citizenStars.isNotEmpty),
  );

  /// Last fully closed payroll month relative to the app clock.
  BillingMonth get lastClosedPayrollMonth {
    final now = nowWib;
    return now.month == 1
        ? BillingMonth(now.year - 1, 12)
        : BillingMonth(now.year, now.month - 1);
  }

  /// Guard submits an extra activity (+5 pts, capped at 2/day).
  AppResult<ExtraActivitySubmission> submitExtraActivity({
    required String guardId,
    required String activityType,
    required String notes,
    Uint8List? beforePhotoBytes,
    Uint8List? afterPhotoBytes,
  }) {
    final todayCount = _extraActivities
        .where(
          (e) =>
              e.guardId == guardId &&
              e.status != ApprovalStatus.rejected &&
              e.activityDateWib.year == nowWib.year &&
              e.activityDateWib.month == nowWib.month &&
              e.activityDateWib.day == nowWib.day,
        )
        .length;
    if (todayCount >= _config.maxExtraActivitiesPerDay) {
      return AppFailure(
        AppException(
          code: 'MAX_EXTRA_ACTIVITY_DAY',
          message:
              'Batas maksimal ${_config.maxExtraActivitiesPerDay} aktivitas tambahan per hari sudah tercapai.',
        ),
      );
    }

    final guard = _guardById(guardId);
    if (guard == null) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final cleanActivityType = AppInputValidators.sanitizeText(
      activityType,
      maxLength: AppTextLimits.shortText,
    );
    final cleanNotes = AppInputValidators.sanitizeText(
      notes,
      maxLength: AppTextLimits.note,
    );

    final submission = ExtraActivitySubmission(
      id: 'act_${DateTime.now().microsecondsSinceEpoch}',
      guardId: guardId,
      activityType: cleanActivityType.isEmpty
          ? activityType
          : cleanActivityType,
      activityDateWib: nowWib,
      pointsAwarded: _config.pointsPerExtraActivity,
      notes: cleanNotes,
      hasBeforeAndAfterPhotos:
          beforePhotoBytes != null && afterPhotoBytes != null,
      beforePhotoBytes: beforePhotoBytes,
      afterPhotoBytes: afterPhotoBytes,
      // Di server poinnya baru masuk setelah koordinator menyetujui.
      status: isDemoMode ? ApprovalStatus.approved : ApprovalStatus.pending,
    );
    _extraActivities.insert(0, submission);
    final ledgerEntryId = 'pt_${DateTime.now().microsecondsSinceEpoch}';
    if (isDemoMode) {
      _pointLedger.insert(
        0,
        PointLedgerEntry(
          id: ledgerEntryId,
          guardId: guardId,
          periodMonth: BillingMonth.fromWib(nowWib),
          entryType: PointEntryType.extraActivity,
          pointsDelta: _config.pointsPerExtraActivity,
          deductionIdr: 0,
          occurredAtWib: nowWib,
          description:
              '${submission.activityType} (+${_config.pointsPerExtraActivity} poin)',
        ),
      );
    }
    notifyListeners();

    final cloudFn = _onCloudSubmitExtraActivity;
    final opId = _generateOperationUuid();
    // Tanpa sinyal, atau sinyal putus saat mengirim: foto disimpan di HP dan
    // dikirim ulang otomatis. Id operasinya sama, jadi server tidak mencatat
    // kegiatan dua kali.
    void queueForLater() {
      final beforeKey = '${opId}_before';
      final afterKey = '${opId}_after';
      String? beforeRef;
      String? afterRef;
      if (_offlinePhotoBlobStore != null) {
        if (beforePhotoBytes != null && beforePhotoBytes.isNotEmpty) {
          beforeRef = OfflinePhotoBlobStore.referenceForOperation(beforeKey);
          _pendingBlobWrites[beforeKey] = _offlinePhotoBlobStore!.writeBytes(
            beforeKey,
            beforePhotoBytes,
          );
        }
        if (afterPhotoBytes != null && afterPhotoBytes.isNotEmpty) {
          afterRef = OfflinePhotoBlobStore.referenceForOperation(afterKey);
          _pendingBlobWrites[afterKey] = _offlinePhotoBlobStore!.writeBytes(
            afterKey,
            afterPhotoBytes,
          );
        }
      }
      syncQueue.enqueue(
        OfflineSyncItem(
          clientOperationId: opId,
          type: SyncOperationType.extraActivity,
          payload: <String, dynamic>{
            'guardId': guardId,
            'activityType': submission.activityType,
            'notes': cleanNotes,
            'beforePhotoBlobRef': ?beforeRef,
            'afterPhotoBlobRef': ?afterRef,
          },
          clientCapturedAtWib: nowWib,
          deviceUptimeMs: DateTime.now().millisecondsSinceEpoch,
          isOfflineQueued: true,
        ),
      );
    }

    if (!isDemoMode && !syncQueue.isOnline) {
      queueForLater();
    } else if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(
          opId,
          guardId,
          submission.activityType,
          cleanNotes,
          beforePhotoBytes,
          afterPhotoBytes,
        ).then((res) {
          if (res.isSuccess) {
            // Pakai id server supaya pengurus di HP yang sama bisa memutuskan.
            final serverId = res.valueOrNull!;
            final localIdx = _extraActivities.indexWhere(
              (e) => e.id == submission.id,
            );
            if (serverId.isEmpty || localIdx == -1) return;
            if (_extraActivities.any((e) => e.id == serverId)) {
              _extraActivities.removeAt(localIdx);
            } else {
              _extraActivities[localIdx] = submission.copyWith(id: serverId);
            }
            notifyListeners();
          } else {
            if (_cloudOfflineFlusher != null &&
                OfflineSyncQueue.isNetworkErrorCode(res.errorOrNull!.code)) {
              queueForLater();
              notifyListeners();
              _reportCloudWriteFailure(
                const AppException(
                  code: 'NETWORK_OFFLINE',
                  message:
                      'Sinyal terputus. Foto tersimpan di HP ini dan akan terkirim otomatis.',
                ),
              );
              return;
            }
            if (_remoteHydrationEpoch == epoch) {
              _extraActivities.removeWhere((e) => e.id == submission.id);
              _pointLedger.removeWhere((p) => p.id == ledgerEntryId);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(submission);
  }

  /// The guard's next published shift that has no open leave or swap request.
  ShiftAssignment? nextShiftForLeave(String guardId) {
    final requested = <String>{
      for (final o in _shiftOffers)
        if (o.status == ShiftOfferStatus.open ||
            o.status == ShiftOfferStatus.claimed)
          o.assignmentId,
    };
    ShiftAssignment? next;
    for (final a in _shiftAssignments) {
      if (a.guardId != guardId ||
          a.isWeeklyOffSlot ||
          !a.isPublished ||
          !a.startWib.isAfter(nowWib) ||
          requested.contains(a.id)) {
        continue;
      }
      if (next == null || a.startWib.isBefore(next.startWib)) next = a;
    }
    return next;
  }

  /// Guard requests leave, sick cover, or shift swap (creates an open offer).
  AppResult<ShiftOffer> requestLeaveOrSwap({
    required String guardId,
    required String requestType,
    required String reason,
    String? targetGuardId,
  }) {
    final cleanReason = AppInputValidators.sanitizeText(
      reason,
      maxLength: AppTextLimits.note,
    );
    if (cleanReason.isEmpty) {
      return const AppFailure(
        AppException(
          code: 'EMPTY_REASON',
          message: 'Alasan pengajuan wajib diisi.',
        ),
      );
    }

    final guard = _guardById(guardId);
    if (guard == null) {
      return _fail('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan.');
    }
    final tomorrowAssign = nextShiftForLeave(guardId);
    if (tomorrowAssign == null) {
      return _fail(
        'NO_ASSIGNMENT',
        'Tidak ada shift berikutnya yang bisa diajukan izin atau tukar.',
      );
    }

    // Server hanya mengenal tawaran terbuka: pengganti yang dipilih dicatat
    // sebagai usulan di alasan, lalu ia sendiri yang mengambil shift itu.
    final target = targetGuardId == null ? null : _guardById(targetGuardId);
    final claimsNow = isDemoMode && targetGuardId != null;
    final sentReason = !isDemoMode && target != null
        ? AppInputValidators.sanitizeText(
            'Diusulkan diganti ${target.fullName}. $cleanReason',
            maxLength: AppTextLimits.note,
          )
        : cleanReason;

    final offer = ShiftOffer(
      id: 'offer_${DateTime.now().microsecondsSinceEpoch}',
      assignmentId: tomorrowAssign.id,
      shiftDateWib: tomorrowAssign.shiftDateWib,
      shiftConfig: tomorrowAssign.shiftConfig,
      reason: '$requestType · ${guard.fullName}: $sentReason',
      status: claimsNow ? ShiftOfferStatus.claimed : ShiftOfferStatus.open,
      claimedByGuardId: claimsNow ? targetGuardId : null,
      claimedAtWib: claimsNow ? nowWib : null,
    );
    _shiftOffers.insert(0, offer);
    _appendAudit(
      module: 'shift_offers',
      action: 'Ajukan $requestType shift ${tomorrowAssign.shiftConfig.label}',
      oldValue: 'Jadwal tetap',
      newValue: claimsNow ? 'Menunggu koordinator' : 'Ditawarkan ke cadangan',
      actorOverride: guard.fullName,
    );
    notifyListeners();

    final cloudFn = _onCloudRequestLeaveOrSwap;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(guardId, tomorrowAssign.id, requestType, sentReason).then((
          res,
        ) {
          final serverId = res.valueOrNull ?? '';
          if (res.isSuccess && serverId.isNotEmpty) {
            final oIdx = _shiftOffers.indexWhere((o) => o.id == offer.id);
            if (oIdx != -1) {
              if (_shiftOffers.any((o) => o.id == serverId)) {
                _shiftOffers.removeAt(oIdx);
              } else {
                _shiftOffers[oIdx] = offer.copyWith(id: serverId);
              }
              notifyListeners();
            }
          }
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _shiftOffers.removeWhere((o) => o.id == offer.id);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
    return AppSuccess(offer);
  }

  void createLogbookEntry({
    required String guardName,
    required String notes,
    String inventorySummary = '',
  }) {
    final entry = LogbookEntry(
      id: 'log_${DateTime.now().microsecondsSinceEpoch}',
      guardName: guardName,
      entryType: 'catatan',
      notes: AppInputValidators.sanitizeText(
        notes,
        maxLength: AppTextLimits.note,
      ),
      occurredAtWib: nowWib,
      inventorySummary: AppInputValidators.sanitizeText(
        inventorySummary,
        maxLength: AppTextLimits.note,
      ),
    );
    _logbookEntries.insert(0, entry);
    notifyListeners();

    final cloudFn = _onCloudCreateLogbookEntry;
    if (cloudFn != null && !isDemoMode) {
      final epoch = _remoteHydrationEpoch;
      unawaited(
        cloudFn(
          currentGuard?.id,
          entry.notes,
          entry.inventorySummary ?? '',
        ).then((res) {
          if (res.isFailure) {
            if (_remoteHydrationEpoch == epoch) {
              _logbookEntries.removeWhere((e) => e.id == entry.id);
              notifyListeners();
            }
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
  }

  void markAnnouncementRead(String announcementId) {
    final idx = _announcements.indexWhere((a) => a.id == announcementId);
    if (idx == -1) return;
    final houseId = currentHouse.id;
    final existing = _announcements[idx];
    if (existing.readHouseIds.contains(houseId)) return;
    _announcements[idx] = existing.copyWith(
      readHouseIds: <String>{...existing.readHouseIds, houseId},
    );
    notifyListeners();

    final cloudFn = _onCloudMarkAnnouncementRead;
    if (cloudFn != null && !isDemoMode) {
      unawaited(
        cloudFn(announcementId).then((res) {
          if (res.isFailure) {
            _reportCloudWriteFailure(res.errorOrNull!);
          }
        }),
      );
    }
  }

  void toggleWhatsappReminder(bool enabled) {
    _saveOwnPreference(
      (user, value) => user.copyWith(whatsappReminderEnabled: value),
      _onCloudUpdateNotificationPrefs,
      enabled,
    );
  }

  /// Mengatur apakah pengumuman pengurus dikirim ke HP warga ini.
  void setAnnouncementPush(bool enabled) {
    _saveOwnPreference(
      (user, value) => user.copyWith(announcementPushEnabled: value),
      _onCloudSetAnnouncementPush,
      enabled,
    );
  }

  /// Shows the switch right away and puts it back when saving fails, so the
  /// screen never claims a choice the server does not have.
  void _saveOwnPreference(
    UserAccount Function(UserAccount user, bool value) apply,
    Future<AppResult<void>> Function(bool enabled)? cloudFn,
    bool enabled,
  ) {
    final userId = _currentUser.id;
    _currentUser = apply(_currentUser, enabled);
    notifyListeners();
    if (cloudFn == null || isDemoMode) return;
    final epoch = _remoteHydrationEpoch;
    unawaited(
      cloudFn(enabled).then((res) {
        if (res.isSuccess) return;
        if (_remoteHydrationEpoch == epoch && _currentUser.id == userId) {
          _currentUser = apply(_currentUser, !enabled);
          notifyListeners();
        }
        _reportCloudWriteFailure(res.errorOrNull!);
      }),
    );
  }

  /// Sends the queue through the session, which retries later when sending
  /// fails. Calling [flushOfflineSync] directly would leave the item waiting
  /// until the app is reopened.
  Future<AppResult<int>> requestOfflineFlush({bool forceOnline = false}) {
    final scheduler = _offlineFlushScheduler;
    return scheduler != null
        ? scheduler(forceOnline: forceOnline)
        : flushOfflineSync(forceOnline: forceOnline);
  }

  /// Menunggu foto selesai disimpan di HP. Foto yang gagal disimpan (memori
  /// penuh) tidak menghentikan kiriman lain; pengirim melaporkannya hilang.
  /// Entri baru dilepas setelah selesai, supaya pengiriman lain yang berjalan
  /// bersamaan ikut menunggu dan tidak menganggap fotonya hilang.
  Future<void> _finishPendingBlobWrites() async {
    final writes = Map<String, Future<String>>.of(_pendingBlobWrites);
    for (final entry in writes.entries) {
      try {
        await entry.value;
      } catch (err) {
        final safe = SensitiveRedactor.redact('$err', singleLine: true);
        debugPrint('Offline photo write failed: $safe');
      }
      if (identical(_pendingBlobWrites[entry.key], entry.value)) {
        unawaited(_pendingBlobWrites.remove(entry.key));
      }
    }
  }

  Future<AppResult<int>> flushOfflineSync({bool forceOnline = true}) async {
    await _finishPendingBlobWrites();
    if (!isDemoMode && _cloudOfflineFlusher == null) {
      if (syncQueue.pendingCount == 0) {
        return const AppSuccess<int>(0);
      }
      return const AppFailure<int>(
        AppException(
          code: 'AUTH_REQUIRED',
          message:
              'Sesi cloud belum siap. Pastikan Anda sudah masuk lalu coba lagi.',
        ),
      );
    }
    if (forceOnline) {
      syncQueue.setOnline(true);
    }
    final failedBefore = <String>{
      for (final item in syncQueue.failedItems) item.clientOperationId,
    };
    final res = await syncQueue.flush(
      sendFn:
          _cloudOfflineFlusher ?? ((_) async => const AppSuccess<void>(null)),
      nowWib: nowWib,
    );
    notifyListeners();
    // Server menolak kiriman ini: beri tahu pengguna dan muat ulang data, supaya
    // pembayaran atau foto yang ditolak tidak terus tampil seolah terkirim.
    for (final item in syncQueue.failedItems) {
      if (failedBefore.contains(item.clientOperationId)) continue;
      _reportCloudWriteFailure(
        AppException(
          code: item.lastErrorCode ?? 'SYNC_REJECTED',
          message:
              item.lastErrorMessage ??
              'Ada data yang ditolak server. Periksa daftar gagal kirim.',
        ),
      );
    }
    return res;
  }

  Future<void> _deleteItemBlobs(OfflineSyncItem item) async {
    final store = _offlinePhotoBlobStore;
    if (store == null) return;
    for (final ref in OfflineSyncQueue.blobRefsOf(item)) {
      await store.delete(ref);
    }
  }

  Future<bool> discardFailedSyncItem(String clientOperationId) async {
    final removed = syncQueue.discardFailedItem(clientOperationId);
    if (removed == null) return false;
    await _deleteItemBlobs(removed);
    notifyListeners();
    return true;
  }

  Future<int> discardAllFailedSyncItems() async {
    final removed = syncQueue.discardAllFailedItems();
    for (final item in removed) {
      await _deleteItemBlobs(item);
    }
    if (removed.isNotEmpty) {
      notifyListeners();
    }
    return removed.length;
  }

  String _resolveCoordinatorPhone() {
    for (final link in _links) {
      final t = '${link.title} ${link.subtitle ?? ''}'.toLowerCase();
      if ((link.category == 'darurat' ||
              link.category == 'kontak' ||
              link.category == 'whatsapp') &&
          (t.contains('koordinator') ||
              t.contains('keamanan') ||
              t.contains('ketua'))) {
        final v = link.targetValue.trim();
        if (v.isNotEmpty) return v;
      }
    }
    for (final user in _demoAccounts) {
      if (user.committeePositions.contains(
            CommitteePosition.koordinatorKeamanan,
          ) &&
          user.phone.trim().isNotEmpty) {
        return user.phone.trim();
      }
    }
    for (final user in _demoAccounts) {
      if (user.committeePositions.contains(CommitteePosition.ketua) &&
          user.phone.trim().isNotEmpty) {
        return user.phone.trim();
      }
    }
    if (isDemoMode) return '081200000003';
    return _currentUser.phone.trim().isNotEmpty
        ? _currentUser.phone.trim()
        : '112';
  }

  String _resolvePostPhone() {
    for (final link in _links) {
      final t = '${link.title} ${link.subtitle ?? ''}'.toLowerCase();
      if (t.contains('pos') || t.contains('satpam')) {
        final v = link.targetValue.trim();
        if (v.isNotEmpty) return v;
      }
    }
    for (final g in _guards) {
      if (g.isActive &&
          g.phoneMode == GuardPhoneMode.postShared &&
          g.phone.trim().isNotEmpty) {
        return g.phone.trim();
      }
    }
    for (final g in _guards) {
      if (g.isActive && g.phone.trim().isNotEmpty) {
        return g.phone.trim();
      }
    }
    if (isDemoMode) return '081200001111';
    return _resolveCoordinatorPhone();
  }

  /// Resolves the live `"Satpam bertugas sekarang"` state strictly from attendance.
  GuardCurrentDisplayState currentGuardDisplayState() {
    final activeAtt = _attendances.reversed
        .where((att) => att.logoutAtWib == null && !_attendanceExpired(att))
        .firstOrNull;
    final assign = activeAtt != null
        ? _assignmentById(activeAtt.assignmentId)
        : null;
    final guard = activeAtt != null ? _guardById(activeAtt.guardId) : null;
    return scheduleEngine.resolveCurrentGuardCard(
      currentAssignment: assign,
      activeAttendance: activeAtt,
      activeGuard: guard,
      holdingPreviousGuard: null,
      coordinatorPhone: _resolveCoordinatorPhone(),
      postPhone: _resolvePostPhone(),
      emergencyNumber: '112',
      offlineUpdatedAtLabel: syncQueue.isOnline
          ? null
          : WibDateTime.formatClock(syncQueue.lastSyncedAtWib ?? nowWib),
    );
  }

  /// The turns around now. The previous guard comes from attendance, or from
  /// the published schedule when nobody checked in for the latest shift.
  GuardDutyOutlook guardDutyOutlook() {
    final now = nowWib;
    GuardProfile? guardOf(String? id) => id == null ? null : _guardById(id);

    final slots =
        _shiftAssignments
            .where((a) => a.isPublished && a.guardId != null)
            .toList()
          ..sort((a, b) => a.startWib.compareTo(b.startWib));
    final current = slots
        .where((a) => !now.isBefore(a.startWib) && now.isBefore(a.endWib))
        .firstOrNull;
    final lastSlot = slots.where((a) => !a.endWib.isAfter(now)).lastOrNull;

    // Someone who left the current shift early is still its expected guard.
    final left = _attendances.reversed
        .where(
          (att) =>
              att.assignmentId != current?.id &&
              // 0: reported by the guard as someone else's check-in.
              att.shiftFraction > 0 &&
              (att.logoutAtWib != null || _attendanceExpired(att)),
        )
        .firstOrNull;
    final leftBeforeLastSlot =
        left != null &&
        lastSlot != null &&
        left.assignmentId != lastSlot.id &&
        left.loginAtWib.isBefore(
          lastSlot.startWib.subtract(
            Duration(minutes: _config.shiftCheckInEarlyMinutes),
          ),
        );
    return GuardDutyOutlook(
      previous:
          (leftBeforeLastSlot ? null : guardOf(left?.guardId)) ??
          guardOf(lastSlot?.guardId),
      expected: guardOf(current?.guardId),
      expectedSlot: current,
      next: guardOf(
        slots.where((a) => a.startWib.isAfter(now)).firstOrNull?.guardId,
      ),
    );
  }
}

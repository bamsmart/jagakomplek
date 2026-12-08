import 'dart:typed_data';

import 'package:jaga_komplek/core/config/complex_config.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Module 1: Self-serve onboarding, invites, post phone, & setup tasks (F4.1).
abstract interface class OnboardingRepository {
  String get joinCode;
  String get joinLink;
  bool get isGuardPostDevice;
  String? get boundGuardId;
  List<ComplexInvite> get invites;
  List<ComplexInvite> get activeInvites;
  List<SetupTask> get setupTasks;
  List<SetupTask> get pendingSetupTasks;
  bool get isOnboardingComplete;

  bool isOnboardingStepDone(OnboardingStep step);
  void dismissSetupTask(SetupTaskId id);
  ComplexInvite? findInvite(String codeOrLink);
  AppResult<ComplexInvite> createCommitteeInvite(CommitteePosition position);
  AppResult<void> revokeInvite(String code);
  AppResult<UserAccount> acceptCommitteeInvite({
    required String code,
    required String fullName,
    String phone = '',
    String email = '',
  });
  AppResult<void> setGuardPostDevice(bool isPost);
  AppResult<BankAccount> addBankAccount({
    required String bankName,
    required String accountNumber,
    required String holderName,
  });
  AppResult<GuardEnrollment> addGuardQuick({
    required String fullName,
    String phone = '',
    GuardPhoneMode phoneMode = GuardPhoneMode.postShared,
    GuardType guardType = GuardType.permanent,
  });
  AppResult<Checkpoint> saveCheckpointHere({
    required String name,
    required double latitude,
    required double longitude,
  });
  AppResult<String> regenerateGuardPin(String guardId);
  AppResult<GuardProfile> acceptGuardInvite({
    required String code,
    required String newPin,
  });
  AppResult<ResidentRegistrationRequest> submitResidentRegistrationByAddress({
    required String fullName,
    required String phone,
    required String block,
    required String number,
    required HouseMemberType memberType,
    String email = '',
  });
}

/// Module 2: Houses, residents, registrations, & vehicles (F4.1).
abstract interface class RumahWargaRepository {
  List<House> get houses;
  List<ResidentRegistrationRequest> get registrationRequests;
  House? findHouseByAddress(String block, String number);

  AppResult<ResidentRegistrationRequest> submitResidentRegistration({
    required String fullName,
    required String phone,
    required String houseId,
    required HouseMemberType memberType,
    String email = '',
  });
  AppResult<ResidentRegistrationRequest> reviewResidentRegistration({
    required String requestId,
    required bool approve,
    String? rejectionNote,
  });
  AppResult<House> updateHouseStatus({
    required String houseId,
    required HouseStatus status,
    VacantFeeMode? vacantFeeMode,
    bool? heirProcess,
    String? agreementNote,
  });
  AppResult<House> mergeHouses({
    required String childHouseId,
    required String targetHouseId,
  });
}

/// Module 3: Dues billing, payments, verification, & bank mutations (F4.1).
abstract interface class IuranRepository {
  List<BillItem> get bills;
  List<PaymentSubmission> get payments;
  List<BankAccount> get bankAccounts;
  List<FeeComponent> get feeComponents;

  BillStatus houseStatusForMonth(String houseId, BillingMonth month);
  AppResult<PaymentSubmission> submitPayment({
    required House house,
    required List<BillingMonth> selectedMonths,
    required String bankAccountId,
    required int totalTransferIdr,
    required String? rawOcrText,
    required Uint8List? proofImageBytes,
    String? note,
    ImageSignatures? proofSignatures,
  });
  AppResult<PaymentSubmission> verifyPayment({
    required String paymentId,
    required bool approve,
    String? rejectionReason,
  });
}

/// Module 4: Guards, schedules, attendance, patrol rounds, & payroll (F4.1).
abstract interface class SatpamRepository {
  List<GuardProfile> get guards;
  List<ShiftAssignment> get shiftAssignments;
  List<ShiftOffer> get shiftOffers;
  List<PatrolRound> get patrolRounds;
  List<Checkpoint> get checkpoints;
  BillingMonth get lastClosedPayrollMonth;

  AppResult<ShiftAttendance> startGuardShift({
    required String guardId,
    required String enteredPin,
    required bool selfieCaptured,
    Uint8List? selfieBytes,
  });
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
  });
  GuardAttendanceRecap attendanceRecapFor(String guardId, BillingMonth month);
  List<({GuardProfile guard, GuardAttendanceRecap recap})>
  guardsEligibleForRating(BillingMonth month);
  Payslip payslipFor(String guardId, BillingMonth month);
  AppResult<void> submitGuardRatings({
    required Map<String, int> starsByGuardId,
    String? comment,
    Map<String, String>? commentsByGuardId,
  });
  AppResult<ShiftAttendance> reportUnauthorizedShiftCheckIn({
    String? attendanceId,
  });
  Future<AppResult<int>> flushOfflineSync();
}

/// Module 5: Cashbook, expenses, transfers, reconciliation, & exports (F4.1).
abstract interface class KeuanganRepository {
  List<TransactionEntry> get transactions;
  List<PublishedFinancialReport> get publishedReports;

  AppResult<TransactionEntry> recordExpense({
    required String bankAccountId,
    required String category,
    required int amountIdr,
    required String description,
    required bool hasReceiptPhoto,
    Uint8List? receiptPhotoBytes,
    String? linkedFeeComponentId,
  });
  AppResult<TransactionEntry> recordOtherIncome({
    required String bankAccountId,
    required String category,
    required int amountIdr,
    required String description,
  });
  AppResult<String> exportComplexSnapshotJson();
}

/// Module 6: Complaints, announcements, links, & feature flags (F4.1).
abstract interface class KomunitasRepository {
  List<Complaint> get complaints;
  List<Announcement> get announcements;
  List<ComplexLink> get links;
  ComplexConfig get config;

  AppResult<Complaint> submitComplaint({
    required ComplaintCategory category,
    required String description,
    required bool isAnonymous,
    Uint8List? beforePhotoBytes,
  });
  AppResult<Announcement> publishAnnouncement({
    required String title,
    required String body,
    required String audienceLabel,
    bool isImportant = false,
  });
  AppResult<void> updateFeatureFlags(FeatureFlags updatedFlags);
}

/// Bundled modular repository facade (F4.1).
///
/// Allows each feature module to depend only on its narrow interface while
/// keeping [InMemory] (pilot demo/tests) and upcoming [Supabase] adapters
/// independently swappable module by module.
class KomplekRepositoryModules {
  const KomplekRepositoryModules({
    required this.onboarding,
    required this.rumahWarga,
    required this.iuran,
    required this.satpam,
    required this.keuangan,
    required this.komunitas,
  });

  factory KomplekRepositoryModules.inMemory(KomplekRepository repository) {
    return KomplekRepositoryModules(
      onboarding: _InMemoryOnboardingRepository(repository),
      rumahWarga: _InMemoryRumahWargaRepository(repository),
      iuran: _InMemoryIuranRepository(repository),
      satpam: _InMemorySatpamRepository(repository),
      keuangan: _InMemoryKeuanganRepository(repository),
      komunitas: _InMemoryKomunitasRepository(repository),
    );
  }

  final OnboardingRepository onboarding;
  final RumahWargaRepository rumahWarga;
  final IuranRepository iuran;
  final SatpamRepository satpam;
  final KeuanganRepository keuangan;
  final KomunitasRepository komunitas;
}

final class _InMemoryOnboardingRepository implements OnboardingRepository {
  const _InMemoryOnboardingRepository(this._repo);
  final KomplekRepository _repo;

  @override
  String get joinCode => _repo.joinCode;
  @override
  String get joinLink => _repo.joinLink;
  @override
  bool get isGuardPostDevice => _repo.isGuardPostDevice;
  @override
  String? get boundGuardId => _repo.boundGuardId;
  @override
  List<ComplexInvite> get invites => _repo.invites;
  @override
  List<ComplexInvite> get activeInvites => _repo.activeInvites;
  @override
  List<SetupTask> get setupTasks => _repo.setupTasks;
  @override
  List<SetupTask> get pendingSetupTasks => _repo.pendingSetupTasks;
  @override
  bool get isOnboardingComplete => _repo.isOnboardingComplete;
  @override
  bool isOnboardingStepDone(OnboardingStep step) =>
      _repo.isOnboardingStepDone(step);
  @override
  void dismissSetupTask(SetupTaskId id) => _repo.dismissSetupTask(id);
  @override
  ComplexInvite? findInvite(String codeOrLink) => _repo.findInvite(codeOrLink);
  @override
  AppResult<ComplexInvite> createCommitteeInvite(CommitteePosition position) =>
      _repo.createCommitteeInvite(position);
  @override
  AppResult<void> revokeInvite(String code) => _repo.revokeInvite(code);
  @override
  AppResult<UserAccount> acceptCommitteeInvite({
    required String code,
    required String fullName,
    String phone = '',
    String email = '',
  }) => _repo.acceptCommitteeInvite(
    code: code,
    fullName: fullName,
    phone: phone,
    email: email,
  );
  @override
  AppResult<void> setGuardPostDevice(bool isPost) =>
      _repo.setGuardPostDevice(isPost);
  @override
  AppResult<BankAccount> addBankAccount({
    required String bankName,
    required String accountNumber,
    required String holderName,
  }) => _repo.addBankAccount(
    bankName: bankName,
    accountNumber: accountNumber,
    holderName: holderName,
  );
  @override
  AppResult<GuardEnrollment> addGuardQuick({
    required String fullName,
    String phone = '',
    GuardPhoneMode phoneMode = GuardPhoneMode.postShared,
    GuardType guardType = GuardType.permanent,
  }) => _repo.addGuardQuick(
    fullName: fullName,
    phone: phone,
    phoneMode: phoneMode,
    guardType: guardType,
  );
  @override
  AppResult<Checkpoint> saveCheckpointHere({
    required String name,
    required double latitude,
    required double longitude,
  }) => _repo.saveCheckpointHere(
    name: name,
    latitude: latitude,
    longitude: longitude,
  );
  @override
  AppResult<String> regenerateGuardPin(String guardId) =>
      _repo.regenerateGuardPin(guardId);
  @override
  AppResult<GuardProfile> acceptGuardInvite({
    required String code,
    required String newPin,
  }) => _repo.acceptGuardInvite(code: code, newPin: newPin);
  @override
  AppResult<ResidentRegistrationRequest> submitResidentRegistrationByAddress({
    required String fullName,
    required String phone,
    required String block,
    required String number,
    required HouseMemberType memberType,
    String email = '',
  }) => _repo.submitResidentRegistrationByAddress(
    fullName: fullName,
    phone: phone,
    block: block,
    number: number,
    memberType: memberType,
    email: email,
  );
}

final class _InMemoryRumahWargaRepository implements RumahWargaRepository {
  const _InMemoryRumahWargaRepository(this._repo);
  final KomplekRepository _repo;

  @override
  List<House> get houses => _repo.houses;
  @override
  List<ResidentRegistrationRequest> get registrationRequests =>
      _repo.registrationRequests;
  @override
  House? findHouseByAddress(String block, String number) =>
      _repo.findHouseByAddress(block, number);
  @override
  AppResult<ResidentRegistrationRequest> submitResidentRegistration({
    required String fullName,
    required String phone,
    required String houseId,
    required HouseMemberType memberType,
    String email = '',
  }) => _repo.submitResidentRegistration(
    fullName: fullName,
    phone: phone,
    houseId: houseId,
    memberType: memberType,
    email: email,
  );
  @override
  AppResult<ResidentRegistrationRequest> reviewResidentRegistration({
    required String requestId,
    required bool approve,
    String? rejectionNote,
  }) => _repo.reviewResidentRegistration(
    requestId: requestId,
    approve: approve,
    rejectionNote: rejectionNote,
  );
  @override
  AppResult<House> updateHouseStatus({
    required String houseId,
    required HouseStatus status,
    VacantFeeMode? vacantFeeMode,
    bool? heirProcess,
    String? agreementNote,
  }) => _repo.updateHouseStatus(
    houseId: houseId,
    status: status,
    vacantFeeMode: vacantFeeMode,
    heirProcess: heirProcess,
    agreementNote: agreementNote,
  );
  @override
  AppResult<House> mergeHouses({
    required String childHouseId,
    required String targetHouseId,
  }) => _repo.mergeHouses(
    childHouseId: childHouseId,
    targetHouseId: targetHouseId,
  );
}

final class _InMemoryIuranRepository implements IuranRepository {
  const _InMemoryIuranRepository(this._repo);
  final KomplekRepository _repo;

  @override
  List<BillItem> get bills => _repo.bills;
  @override
  List<PaymentSubmission> get payments => _repo.payments;
  @override
  List<BankAccount> get bankAccounts => _repo.bankAccounts;
  @override
  List<FeeComponent> get feeComponents => _repo.feeComponents;
  @override
  BillStatus houseStatusForMonth(String houseId, BillingMonth month) =>
      _repo.houseStatusForMonth(houseId, month);
  @override
  AppResult<PaymentSubmission> submitPayment({
    required House house,
    required List<BillingMonth> selectedMonths,
    required String bankAccountId,
    required int totalTransferIdr,
    required String? rawOcrText,
    required Uint8List? proofImageBytes,
    String? note,
    ImageSignatures? proofSignatures,
  }) => _repo.submitPayment(
    house: house,
    selectedMonths: selectedMonths,
    bankAccountId: bankAccountId,
    totalTransferIdr: totalTransferIdr,
    rawOcrText: rawOcrText,
    proofImageBytes: proofImageBytes,
    note: note,
    proofSignatures: proofSignatures,
  );
  @override
  AppResult<PaymentSubmission> verifyPayment({
    required String paymentId,
    required bool approve,
    String? rejectionReason,
  }) => _repo.verifyPayment(
    paymentId: paymentId,
    approve: approve,
    rejectionReason: rejectionReason,
  );
}

final class _InMemorySatpamRepository implements SatpamRepository {
  const _InMemorySatpamRepository(this._repo);
  final KomplekRepository _repo;

  @override
  List<GuardProfile> get guards => _repo.guards;
  @override
  List<ShiftAssignment> get shiftAssignments => _repo.shiftAssignments;
  @override
  List<ShiftOffer> get shiftOffers => _repo.shiftOffers;
  @override
  List<PatrolRound> get patrolRounds => _repo.patrolRounds;
  @override
  List<Checkpoint> get checkpoints => _repo.checkpoints;
  @override
  BillingMonth get lastClosedPayrollMonth => _repo.lastClosedPayrollMonth;
  @override
  AppResult<ShiftAttendance> startGuardShift({
    required String guardId,
    required String enteredPin,
    required bool selfieCaptured,
    Uint8List? selfieBytes,
  }) => _repo.startGuardShift(
    guardId: guardId,
    enteredPin: enteredPin,
    selfieCaptured: selfieCaptured,
    selfieBytes: selfieBytes,
  );
  @override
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
  }) => _repo.capturePatrolPhoto(
    roundId: roundId,
    checkpoint: checkpoint,
    guardId: guardId,
    imageBytes: imageBytes,
    latitude: latitude,
    longitude: longitude,
    gpsAccuracyMeters: gpsAccuracyMeters,
    capturedAtWib: capturedAtWib,
    filePath: filePath,
    isMockLocation: isMockLocation,
    deviceUptimeMs: deviceUptimeMs,
    signatures: signatures,
  );
  @override
  GuardAttendanceRecap attendanceRecapFor(String guardId, BillingMonth month) =>
      _repo.attendanceRecapFor(guardId, month);
  @override
  List<({GuardProfile guard, GuardAttendanceRecap recap})>
  guardsEligibleForRating(BillingMonth month) =>
      _repo.guardsEligibleForRating(month);
  @override
  Payslip payslipFor(String guardId, BillingMonth month) =>
      _repo.payslipFor(guardId, month);
  @override
  AppResult<void> submitGuardRatings({
    required Map<String, int> starsByGuardId,
    String? comment,
    Map<String, String>? commentsByGuardId,
  }) => _repo.submitGuardRatings(
    starsByGuardId: starsByGuardId,
    comment: comment,
    commentsByGuardId: commentsByGuardId,
  );
  @override
  AppResult<ShiftAttendance> reportUnauthorizedShiftCheckIn({
    String? attendanceId,
  }) => _repo.reportUnauthorizedShiftCheckIn(attendanceId: attendanceId);
  @override
  Future<AppResult<int>> flushOfflineSync() => _repo.flushOfflineSync();
}

final class _InMemoryKeuanganRepository implements KeuanganRepository {
  const _InMemoryKeuanganRepository(this._repo);
  final KomplekRepository _repo;

  @override
  List<TransactionEntry> get transactions => _repo.transactions;
  @override
  List<PublishedFinancialReport> get publishedReports => _repo.publishedReports;
  @override
  AppResult<TransactionEntry> recordExpense({
    required String bankAccountId,
    required String category,
    required int amountIdr,
    required String description,
    required bool hasReceiptPhoto,
    Uint8List? receiptPhotoBytes,
    String? linkedFeeComponentId,
  }) => _repo.recordExpense(
    bankAccountId: bankAccountId,
    category: category,
    amountIdr: amountIdr,
    description: description,
    hasReceiptPhoto: hasReceiptPhoto,
    receiptPhotoBytes: receiptPhotoBytes,
    linkedFeeComponentId: linkedFeeComponentId,
  );
  @override
  AppResult<TransactionEntry> recordOtherIncome({
    required String bankAccountId,
    required String category,
    required int amountIdr,
    required String description,
  }) => _repo.recordOtherIncome(
    bankAccountId: bankAccountId,
    category: category,
    amountIdr: amountIdr,
    description: description,
  );
  @override
  AppResult<String> exportComplexSnapshotJson() =>
      _repo.exportComplexSnapshotJson();
}

final class _InMemoryKomunitasRepository implements KomunitasRepository {
  const _InMemoryKomunitasRepository(this._repo);
  final KomplekRepository _repo;

  @override
  List<Complaint> get complaints => _repo.complaints;
  @override
  List<Announcement> get announcements => _repo.announcements;
  @override
  List<ComplexLink> get links => _repo.links;
  @override
  ComplexConfig get config => _repo.config;
  @override
  AppResult<Complaint> submitComplaint({
    required ComplaintCategory category,
    required String description,
    required bool isAnonymous,
    Uint8List? beforePhotoBytes,
  }) => _repo.submitComplaint(
    category: category,
    description: description,
    isAnonymous: isAnonymous,
    beforePhotoBytes: beforePhotoBytes,
  );
  @override
  AppResult<Announcement> publishAnnouncement({
    required String title,
    required String body,
    required String audienceLabel,
    bool isImportant = false,
  }) => _repo.publishAnnouncement(
    title: title,
    body: body,
    audienceLabel: audienceLabel,
    isImportant: isImportant,
  );
  @override
  AppResult<void> updateFeatureFlags(FeatureFlags updatedFlags) =>
      _repo.updateFeatureFlags(updatedFlags);
}

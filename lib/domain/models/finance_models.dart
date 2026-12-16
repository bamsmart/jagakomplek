import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';

enum TransactionType { income, expense, adjustment }

enum ApprovalStatus { pending, pendingSecondApproval, approved, rejected }

enum PointEntryType { patrolComplete, extraActivity, missedRound, adjustment }

@immutable
class TransactionEntry {
  const TransactionEntry({
    required this.id,
    required this.complexId,
    required this.bankAccountId,
    required this.type,
    required this.category,
    required this.amountIdr,
    required this.txDateWib,
    required this.description,
    required this.inputByUserId,
    required this.inputByName,
    this.hasReceiptPhoto = true,
    this.receiptPhotoBytes,
    this.requiresSecondApproval = false,
    this.secondApprovedByUserId,
    this.secondApprovedByName,
    this.linkedFeeComponentId,
    this.reversesTransactionId,
  });

  final String id;
  final String complexId;
  final String bankAccountId;
  final TransactionType type;
  final String category;
  final int amountIdr;
  final DateTime txDateWib;
  final String description;
  final String inputByUserId;
  final String inputByName;
  final bool hasReceiptPhoto;
  final Uint8List? receiptPhotoBytes;
  final bool requiresSecondApproval;
  final String? secondApprovedByUserId;
  final String? secondApprovedByName;
  final String? linkedFeeComponentId;
  final String? reversesTransactionId;

  bool get isWaitingSecondApproval =>
      requiresSecondApproval && secondApprovedByUserId == null;

  /// Kategori yang dipakai server dan aplikasi untuk memindahkan uang antar
  /// rekening komplek sendiri (0054, 0078). Uangnya tidak masuk atau keluar
  /// dari kas komplek, jadi tidak dihitung sebagai penerimaan/pengeluaran.
  static const Set<String> accountTransferCategories = <String>{
    'Transfer Keluar',
    'Transfer Masuk',
    'Transfer antar rekening',
  };

  bool get isAccountTransfer => accountTransferCategories.contains(category);

  TransactionEntry copyWith({String? id}) {
    return TransactionEntry(
      id: id ?? this.id,
      complexId: complexId,
      bankAccountId: bankAccountId,
      type: type,
      category: category,
      amountIdr: amountIdr,
      txDateWib: txDateWib,
      description: description,
      inputByUserId: inputByUserId,
      inputByName: inputByName,
      hasReceiptPhoto: hasReceiptPhoto,
      receiptPhotoBytes: receiptPhotoBytes,
      requiresSecondApproval: requiresSecondApproval,
      secondApprovedByUserId: secondApprovedByUserId,
      secondApprovedByName: secondApprovedByName,
      linkedFeeComponentId: linkedFeeComponentId,
      reversesTransactionId: reversesTransactionId,
    );
  }
}

@immutable
class ExtraActivitySubmission {
  const ExtraActivitySubmission({
    required this.id,
    required this.guardId,
    required this.activityType,
    required this.activityDateWib,
    required this.pointsAwarded,
    required this.notes,
    this.hasBeforeAndAfterPhotos = true,
    this.beforePhotoBytes,
    this.afterPhotoBytes,
    this.beforePhotoPath,
    this.afterPhotoPath,
    this.sameLocationVerified = true,
    this.status = ApprovalStatus.pending,
    this.approvedByUserId,
  });

  final String id;
  final String guardId;
  final String activityType;
  final DateTime activityDateWib;
  final int pointsAwarded;
  final String notes;
  final bool hasBeforeAndAfterPhotos;
  final Uint8List? beforePhotoBytes;
  final Uint8List? afterPhotoBytes;
  final String? beforePhotoPath;
  final String? afterPhotoPath;
  final bool sameLocationVerified;
  final ApprovalStatus status;
  final String? approvedByUserId;

  ExtraActivitySubmission copyWith({
    ApprovalStatus? status,
    String? approvedByUserId,
  }) {
    return ExtraActivitySubmission(
      id: id,
      guardId: guardId,
      activityType: activityType,
      activityDateWib: activityDateWib,
      pointsAwarded: pointsAwarded,
      notes: notes,
      hasBeforeAndAfterPhotos: hasBeforeAndAfterPhotos,
      beforePhotoBytes: beforePhotoBytes,
      afterPhotoBytes: afterPhotoBytes,
      beforePhotoPath: beforePhotoPath,
      afterPhotoPath: afterPhotoPath,
      sameLocationVerified: sameLocationVerified,
      status: status ?? this.status,
      approvedByUserId: approvedByUserId ?? this.approvedByUserId,
    );
  }
}

@immutable
class PointLedgerEntry {
  const PointLedgerEntry({
    required this.id,
    required this.guardId,
    required this.periodMonth,
    required this.entryType,
    required this.pointsDelta,
    required this.deductionIdr,
    required this.occurredAtWib,
    required this.description,
  });

  final String id;
  final String guardId;
  final BillingMonth periodMonth;
  final PointEntryType entryType;
  final int pointsDelta;
  final int deductionIdr;
  final DateTime occurredAtWib;
  final String description;
}

@immutable
class CashAdvance {
  const CashAdvance({
    required this.id,
    required this.guardId,
    required this.amountIdr,
    required this.remainingIdr,
    required this.reason,
    required this.isActive,
    this.approvedByUserId,
    this.secondApprovedByUserId,
  });

  final String id;
  final String guardId;
  final int amountIdr;
  final int remainingIdr;
  final String reason;
  final bool isActive;
  final String? approvedByUserId;
  final String? secondApprovedByUserId;

  CashAdvance copyWith({
    int? remainingIdr,
    bool? isActive,
    String? approvedByUserId,
    String? secondApprovedByUserId,
  }) {
    return CashAdvance(
      id: id,
      guardId: guardId,
      amountIdr: amountIdr,
      remainingIdr: remainingIdr ?? this.remainingIdr,
      reason: reason,
      isActive: isActive ?? this.isActive,
      approvedByUserId: approvedByUserId ?? this.approvedByUserId,
      secondApprovedByUserId:
          secondApprovedByUserId ?? this.secondApprovedByUserId,
    );
  }
}

@immutable
class GuardMonthlyRatingSummary {
  const GuardMonthlyRatingSummary({
    required this.guardId,
    required this.periodMonth,
    required this.citizenStars,
    required this.coordinatorStars,
    this.isLocked = false,
    this.citizenComments = const <String>[],
  });

  final String guardId;
  final BillingMonth periodMonth;
  final List<int> citizenStars;
  final double coordinatorStars;
  final bool isLocked;

  /// Optional notes residents wrote for this guard (anonymous, per month).
  final List<String> citizenComments;

  GuardMonthlyRatingSummary copyWith({
    List<int>? citizenStars,
    double? coordinatorStars,
    bool? isLocked,
    List<String>? citizenComments,
  }) {
    return GuardMonthlyRatingSummary(
      guardId: guardId,
      periodMonth: periodMonth,
      citizenStars: citizenStars ?? this.citizenStars,
      coordinatorStars: coordinatorStars ?? this.coordinatorStars,
      isLocked: isLocked ?? this.isLocked,
      citizenComments: citizenComments ?? this.citizenComments,
    );
  }
}

@immutable
class Payslip {
  const Payslip({
    required this.guardId,
    required this.guardName,
    required this.shiftLabel,
    required this.periodMonth,
    required this.baseSalaryIdr,
    required this.scheduledShifts,
    required this.attendedShifts,
    required this.proratedBaseIdr,
    required this.extraShiftsCount,
    required this.extraShiftsIdr,
    required this.rawPoints,
    required this.ratingScore,
    required this.ratingMultiplier,
    required this.bonusIdr,
    required this.patrolDeductionAppliedIdr,
    required this.cashAdvanceDeductionIdr,
    required this.carryOverCashAdvanceIdr,
    required this.netPayIdr,
    this.carryOverDeficitIdr = 0,
    this.paidNote,
  });

  final String guardId;
  final String guardName;
  final String shiftLabel;
  final BillingMonth periodMonth;
  final int baseSalaryIdr;
  final double scheduledShifts;
  final double attendedShifts;
  final int proratedBaseIdr;
  final double extraShiftsCount;
  final int extraShiftsIdr;
  final int rawPoints;
  final double ratingScore;
  final double ratingMultiplier;
  final int bonusIdr;

  /// Already capped silently per complex policy (`missedRoundDeductionCapPercent`).
  /// Do NOT expose raw uncapped cap-rule metadata in guard UI.
  final int patrolDeductionAppliedIdr;
  final int cashAdvanceDeductionIdr;
  final int carryOverCashAdvanceIdr;
  final int netPayIdr;
  final int carryOverDeficitIdr;
  final String? paidNote;
}

@immutable
class CitizenActivenessScore {
  const CitizenActivenessScore({
    required this.houseId,
    required this.houseLabel,
    required this.periodMonth,
    required this.totalPoints,
    required this.ratingCompletedAtWib,
    required this.isEligibleForWin,
  });

  final String houseId;
  final String houseLabel;
  final BillingMonth periodMonth;
  final int totalPoints;
  final DateTime? ratingCompletedAtWib;
  final bool isEligibleForWin;
}

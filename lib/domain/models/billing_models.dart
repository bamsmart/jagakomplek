import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

enum BillStatus { unpaid, pendingVerification, paid, exempt }

enum PaymentStatus { pending, approved, rejected, underpaid, reversed }

/// Origin channel of a payment record (`CI-01` / `CI-07`).
enum PaymentChannel {
  residentApp('resident_app'),
  committeeTransfer('committee_transfer'),
  committeeCash('committee_cash');

  const PaymentChannel(this.apiValue);

  final String apiValue;

  String toApi() => apiValue;

  static PaymentChannel fromApi(
    String? raw, {
    bool isCashPayment = false,
    bool recordedByCommittee = false,
    String? receiptNumber,
  }) {
    switch (raw?.trim().toLowerCase()) {
      case 'committee_transfer':
        return PaymentChannel.committeeTransfer;
      case 'committee_cash':
        return PaymentChannel.committeeCash;
      case 'resident_app':
        return PaymentChannel.residentApp;
    }
    final receipt = receiptNumber?.trim() ?? '';
    if (isCashPayment ||
        receipt.startsWith('TUNAI-') ||
        receipt.startsWith('KWT-TUNAI-')) {
      return PaymentChannel.committeeCash;
    }
    if (recordedByCommittee || receipt.startsWith('TRF-MNL-')) {
      return PaymentChannel.committeeTransfer;
    }
    return PaymentChannel.residentApp;
  }
}

/// Payment method selected by committee in the unified recording dialog (`CI-03`/`CI-10`).
enum CommitteePaymentMethod {
  transfer('transfer'),
  cash('cash');

  const CommitteePaymentMethod(this.apiValue);

  final String apiValue;
}

/// Outcome of recording a resident payment by committee (`CI-10`).
@immutable
class CommitteePaymentOutcome {
  const CommitteePaymentOutcome({
    required this.payment,
    required this.allocatedIdr,
    required this.surplusIdr,
    required this.creditStatus,
    this.creditApprovalId,
  });

  final PaymentSubmission payment;
  final int allocatedIdr;
  final int surplusIdr;

  /// `'none'`, `'applied'`, or `'pending_approval'` (`AB-08`).
  final String creditStatus;
  final String? creditApprovalId;

  bool get isCreditPendingApproval => creditStatus == 'pending_approval';
}

/// Outcome of reversing a committee-recorded payment (`CI-04`/`CI-10`).
@immutable
class CommitteeReversalOutcome {
  const CommitteeReversalOutcome({
    required this.payment,
    required this.pendingApproval,
    this.approvalId,
    required this.reversedAmountIdr,
  });

  final PaymentSubmission payment;
  final bool pendingApproval;
  final String? approvalId;
  final int reversedAmountIdr;
}

enum DisputeStatus { pending, accepted, rejected }

@immutable
class FeeRate {
  const FeeRate({
    required this.id,
    required this.componentId,
    required this.amountIdr,
    required this.effectiveMonth,
  });

  final String id;
  final String componentId;
  final int amountIdr;
  final BillingMonth effectiveMonth;
}

@immutable
class FeeComponent {
  const FeeComponent({
    required this.id,
    required this.complexId,
    required this.name,
    required this.isRoutine,
    required this.billableStatuses,
    required this.rates,
    this.startMonth,
    this.installmentMonths,
    this.isSecurityComponent = false,
    this.isActive = true,
  });

  final String id;
  final String complexId;
  final String name;
  final bool isRoutine;
  final Set<HouseStatus> billableStatuses;
  final List<FeeRate> rates;
  final BillingMonth? startMonth;
  final int? installmentMonths;
  final bool isSecurityComponent;
  final bool isActive;

  /// Resolves the latest versioned rate active on or before [month].
  int? rateForMonth(BillingMonth month) {
    if (!isActive) return null;
    if (!isRoutine && startMonth != null && installmentMonths != null) {
      final endExclusive = startMonth!.addMonths(installmentMonths!);
      if (month.isBefore(startMonth!) || !month.isBefore(endExclusive)) {
        return null;
      }
    }

    FeeRate? activeRate;
    for (final rate in rates) {
      if (!rate.effectiveMonth.isAfter(month)) {
        if (activeRate == null ||
            rate.effectiveMonth.isAfter(activeRate.effectiveMonth)) {
          activeRate = rate;
        }
      }
    }
    return activeRate?.amountIdr;
  }

  /// Returns 1-based installment index for ad-hoc fees (e.g., `"cicilan 2 dari 6"`).
  int? installmentIndexFor(BillingMonth month) {
    if (isRoutine || startMonth == null || installmentMonths == null) {
      return null;
    }
    final diff =
        (month.year - startMonth!.year) * 12 +
        (month.month - startMonth!.month);
    if (diff < 0 || diff >= installmentMonths!) return null;
    return diff + 1;
  }

  FeeComponent copyWith({List<FeeRate>? rates, bool? isActive}) {
    return FeeComponent(
      id: id,
      complexId: complexId,
      name: name,
      isRoutine: isRoutine,
      billableStatuses: billableStatuses,
      rates: rates ?? this.rates,
      startMonth: startMonth,
      installmentMonths: installmentMonths,
      isSecurityComponent: isSecurityComponent,
      isActive: isActive ?? this.isActive,
    );
  }
}

/// Where a bill came from (`ML-09`). Routine bills are issued by the app;
/// the `legacy*` ones were entered from the records kept before the app.
enum BillOrigin {
  routine('routine'),
  legacyArrears('legacy_arrears'),
  legacyLumpsum('legacy_lumpsum'),
  legacyPrepaid('legacy_prepaid');

  const BillOrigin(this.apiValue);

  final String apiValue;

  bool get isLegacy => this != BillOrigin.routine;

  /// Arrears from before the app (per month or one lump sum).
  bool get isLegacyDebt =>
      this == BillOrigin.legacyArrears || this == BillOrigin.legacyLumpsum;

  static BillOrigin fromApi(String? raw) => switch (raw?.trim().toLowerCase()) {
    'legacy_arrears' => BillOrigin.legacyArrears,
    'legacy_lumpsum' => BillOrigin.legacyLumpsum,
    'legacy_prepaid' => BillOrigin.legacyPrepaid,
    _ => BillOrigin.routine,
  };
}

@immutable
class BillItem {
  const BillItem({
    required this.id,
    required this.complexId,
    required this.houseId,
    required this.month,
    required this.componentId,
    required this.label,
    required this.amountIdr,
    this.paidAmountIdr = 0,
    this.status = BillStatus.unpaid,
    this.isRateHikeDiff = false,
    this.installmentNote,
    this.origin = BillOrigin.routine,
    this.legacyNote,
    this.createdBy,
  });

  final String id;
  final String complexId;
  final String houseId;
  final BillingMonth month;
  final String componentId;
  final String label;
  final int amountIdr;
  final int paidAmountIdr;
  final BillStatus status;
  final bool isRateHikeDiff;
  final String? installmentNote;
  final BillOrigin origin;
  final String? legacyNote;
  final String? createdBy;

  int get remainingIdr =>
      status == BillStatus.paid || status == BillStatus.exempt
      ? 0
      : (amountIdr - paidAmountIdr).clamp(0, amountIdr);

  /// Still owed: unpaid (fully or partly) and not waiting for verification.
  bool get isOpen => status == BillStatus.unpaid && remainingIdr > 0;

  bool get isLegacy => origin.isLegacy;

  BillItem copyWith({
    int? paidAmountIdr,
    BillStatus? status,
    int? amountIdr,
    String? legacyNote,
  }) {
    return BillItem(
      id: id,
      complexId: complexId,
      houseId: houseId,
      month: month,
      componentId: componentId,
      label: label,
      amountIdr: amountIdr ?? this.amountIdr,
      paidAmountIdr: paidAmountIdr ?? this.paidAmountIdr,
      status: status ?? this.status,
      isRateHikeDiff: isRateHikeDiff,
      installmentNote: installmentNote,
      origin: origin,
      legacyNote: legacyNote ?? this.legacyNote,
      createdBy: createdBy,
    );
  }
}

@immutable
class PaymentSubmission {
  const PaymentSubmission({
    required this.id,
    required this.complexId,
    required this.houseId,
    required this.houseLabel,
    required this.submittedByUserId,
    required this.submittedByName,
    required this.bankAccountId,
    required this.months,
    required this.baseAmountIdr,
    required this.uniqueCodeIdr,
    required this.totalTransferIdr,
    required this.submittedAtWib,
    this.proofSha256,
    this.proofPerceptualSig,
    this.bankReference,
    this.ocrAmountIdr,
    this.ocrDateText,
    this.ocrStatusLabel,
    this.isFlaggedSuspicious = false,
    this.suspiciousReason,
    this.mutationMatched = false,
    this.status = PaymentStatus.pending,
    this.rejectionReason,
    this.verifiedByUserId,
    this.verifiedByName,
    this.verifiedAtWib,
    this.receiptNumber,
    this.note,
    this.paymentChannel = PaymentChannel.residentApp,
    this.recordedByCommittee = false,
    this.senderName,
    this.paidAtDateWib,
    this.receiverLabel,
    this.reversalReason,
    this.proofImageBytes,
    this.proofStoragePath,
    this.proofCheckScore,
    this.proofCheckVerdict,
    this.proofCheckReasons,
    this.receiptItems = const <ReceiptProofItem>[],
    this.extraProofStoragePaths = const <String>[],
    this.duplicateReviewNote,
    this.duplicateOfPaymentId,
    this.revisionLimitReset = false,
  });

  final String id;
  final String complexId;
  final String houseId;
  final String houseLabel;
  final String submittedByUserId;
  final String submittedByName;
  final String bankAccountId;
  final List<BillingMonth> months;
  final int baseAmountIdr;
  final int uniqueCodeIdr;
  final int totalTransferIdr;
  final DateTime submittedAtWib;
  final String? proofSha256;
  final String? proofPerceptualSig;
  final Uint8List? proofImageBytes;

  /// Path in the private `payment-proofs` bucket (cloud mode). The photo
  /// bytes only live on the phone that sent it, so other phones download it
  /// from here when the bendahara opens the proof.
  final String? proofStoragePath;
  final int? proofCheckScore;
  final String? proofCheckVerdict;
  final List<String>? proofCheckReasons;
  final String? bankReference;
  final int? ocrAmountIdr;
  final String? ocrDateText;
  final String? ocrStatusLabel;
  final bool isFlaggedSuspicious;
  final String? suspiciousReason;
  final bool mutationMatched;
  final PaymentStatus status;
  final String? rejectionReason;
  final String? verifiedByUserId;
  final String? verifiedByName;
  final DateTime? verifiedAtWib;
  final String? receiptNumber;
  final String? note;

  /// Channel and metadata for payments recorded directly by committee (`CI-07`).
  final PaymentChannel paymentChannel;
  final bool recordedByCommittee;
  final String? senderName;
  final DateTime? paidAtDateWib;
  final String? receiverLabel;
  final String? reversalReason;

  /// Individual receipt items when a citizen uploads multiple transfer receipts
  /// in a single grouped verification packet (`#13`).
  final List<ReceiptProofItem> receiptItems;

  /// Receipts after the first one, as stored on the server.
  final List<String> extraProofStoragePaths;

  /// AB-07: server menandai bukti yang mirip bukti lama. Menyetujuinya wajib
  /// dengan alasan.
  final String? duplicateReviewNote;
  final String? duplicateOfPaymentId;

  /// AB-08: pengurus sudah membuka batas perbaikan untuk bukti ini.
  final bool revisionLimitReset;

  String? get notes => note;
  bool get isCommitteeRecorded =>
      recordedByCommittee || paymentChannel != PaymentChannel.residentApp;
  bool get isCommitteeTransfer =>
      paymentChannel == PaymentChannel.committeeTransfer;
  bool get isCommitteeCash => paymentChannel == PaymentChannel.committeeCash;

  bool get needsDuplicateReview =>
      status == PaymentStatus.pending &&
      (duplicateReviewNote?.trim().isNotEmpty ?? false);

  bool get isMultiReceipt => receiptCount > 1;
  int get receiptCount => receiptItems.isEmpty
      ? 1 + extraProofStoragePaths.length
      : receiptItems.length;
  bool get hasManualOcrEdits =>
      receiptItems.any((item) => item.wasManuallyEdited);

  PaymentSubmission copyWith({
    PaymentStatus? status,
    String? rejectionReason,
    String? verifiedByUserId,
    String? verifiedByName,
    DateTime? verifiedAtWib,
    String? receiptNumber,
    String? note,
    PaymentChannel? paymentChannel,
    bool? recordedByCommittee,
    String? senderName,
    DateTime? paidAtDateWib,
    String? receiverLabel,
    String? reversalReason,
    String? proofStoragePath,
    String? proofSha256,
    String? proofPerceptualSig,
    String? bankReference,
    bool? mutationMatched,
    bool? isFlaggedSuspicious,
    String? suspiciousReason,
    Uint8List? proofImageBytes,
    List<ReceiptProofItem>? receiptItems,
  }) {
    return PaymentSubmission(
      id: id,
      complexId: complexId,
      houseId: houseId,
      houseLabel: houseLabel,
      submittedByUserId: submittedByUserId,
      submittedByName: submittedByName,
      bankAccountId: bankAccountId,
      months: months,
      baseAmountIdr: baseAmountIdr,
      uniqueCodeIdr: uniqueCodeIdr,
      totalTransferIdr: totalTransferIdr,
      submittedAtWib: submittedAtWib,
      proofSha256: proofSha256 ?? this.proofSha256,
      proofPerceptualSig: proofPerceptualSig ?? this.proofPerceptualSig,
      proofImageBytes: proofImageBytes ?? this.proofImageBytes,
      proofStoragePath: proofStoragePath ?? this.proofStoragePath,
      bankReference: bankReference ?? this.bankReference,
      ocrAmountIdr: ocrAmountIdr,
      ocrDateText: ocrDateText,
      ocrStatusLabel: ocrStatusLabel,
      isFlaggedSuspicious: isFlaggedSuspicious ?? this.isFlaggedSuspicious,
      suspiciousReason: suspiciousReason ?? this.suspiciousReason,
      mutationMatched: mutationMatched ?? this.mutationMatched,
      status: status ?? this.status,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      verifiedByUserId: verifiedByUserId ?? this.verifiedByUserId,
      verifiedByName: verifiedByName ?? this.verifiedByName,
      verifiedAtWib: verifiedAtWib ?? this.verifiedAtWib,
      receiptNumber: receiptNumber ?? this.receiptNumber,
      note: note ?? this.note,
      paymentChannel: paymentChannel ?? this.paymentChannel,
      recordedByCommittee: recordedByCommittee ?? this.recordedByCommittee,
      senderName: senderName ?? this.senderName,
      paidAtDateWib: paidAtDateWib ?? this.paidAtDateWib,
      receiverLabel: receiverLabel ?? this.receiverLabel,
      reversalReason: reversalReason ?? this.reversalReason,
      proofCheckScore: proofCheckScore,
      proofCheckVerdict: proofCheckVerdict,
      proofCheckReasons: proofCheckReasons,
      receiptItems: receiptItems ?? this.receiptItems,
      extraProofStoragePaths: extraProofStoragePaths,
      duplicateReviewNote: duplicateReviewNote,
      duplicateOfPaymentId: duplicateOfPaymentId,
      revisionLimitReset: revisionLimitReset,
    );
  }
}

/// One receipt photo inside a multi-receipt batch payment submission (`#13`).
@immutable
class ReceiptProofItem {
  const ReceiptProofItem({
    required this.id,
    required this.imageBytes,
    required this.sha256,
    required this.userAmountIdr,
    this.ocrAmountIdr,
    this.ocrDateText,
    this.bankReference,
    this.ocrStatusLabel = 'Perlu cek manual',
  });

  final String id;
  final Uint8List imageBytes;
  final String sha256;
  final int? ocrAmountIdr;
  final int userAmountIdr;
  final String? ocrDateText;
  final String? bankReference;
  final String ocrStatusLabel;

  /// True when the citizen changed the OCR-detected nominal before submitting.
  bool get wasManuallyEdited =>
      ocrAmountIdr != null && ocrAmountIdr != userAmountIdr;

  ReceiptProofItem copyWith({int? userAmountIdr}) {
    return ReceiptProofItem(
      id: id,
      imageBytes: imageBytes,
      sha256: sha256,
      ocrAmountIdr: ocrAmountIdr,
      userAmountIdr: userAmountIdr ?? this.userAmountIdr,
      ocrDateText: ocrDateText,
      bankReference: bankReference,
      ocrStatusLabel: ocrStatusLabel,
    );
  }
}

@immutable
class BankMutationEntry {
  const BankMutationEntry({
    required this.id,
    required this.bankAccountId,
    required this.amountIdr,
    required this.mutationDateWib,
    required this.description,
    this.matchedPaymentId,
  });

  final String id;
  final String bankAccountId;
  final int amountIdr;
  final DateTime mutationDateWib;
  final String description;
  final String? matchedPaymentId;

  BankMutationEntry withMatch(String? paymentId) => BankMutationEntry(
    id: id,
    bankAccountId: bankAccountId,
    amountIdr: amountIdr,
    mutationDateWib: mutationDateWib,
    description: description,
    matchedPaymentId: paymentId,
  );
}

@immutable
class PaymentDispute {
  const PaymentDispute({
    required this.id,
    required this.paymentId,
    required this.houseId,
    required this.houseLabel,
    required this.reason,
    required this.submittedAtWib,
    this.status = DisputeStatus.pending,
    this.decisionNote,
    this.decidedByName,
  });

  final String id;
  final String paymentId;
  final String houseId;
  final String houseLabel;
  final String reason;
  final DateTime submittedAtWib;
  final DisputeStatus status;
  final String? decisionNote;
  final String? decidedByName;

  PaymentDispute copyWith({
    String? id,
    DisputeStatus? status,
    String? decisionNote,
    String? decidedByName,
  }) => PaymentDispute(
    id: id ?? this.id,
    paymentId: paymentId,
    houseId: houseId,
    houseLabel: houseLabel,
    reason: reason,
    submittedAtWib: submittedAtWib,
    status: status ?? this.status,
    decisionNote: decisionNote ?? this.decisionNote,
    decidedByName: decidedByName ?? this.decidedByName,
  );
}

@immutable
class PublishedFinancialReport {
  const PublishedFinancialReport({
    required this.id,
    required this.periodMonth,
    required this.isAnnual,
    required this.totalIncomeIdr,
    required this.totalExpenseIdr,
    required this.endingBalanceIdr,
    required this.publishedAtWib,
    required this.publishedByName,
    this.auditorCheckedBy = const <String>[],
    this.notes,
  });

  final String id;
  final BillingMonth periodMonth;
  final bool isAnnual;
  final int totalIncomeIdr;
  final int totalExpenseIdr;
  final int endingBalanceIdr;
  final DateTime publishedAtWib;
  final String publishedByName;
  final List<String> auditorCheckedBy;
  final String? notes;

  PublishedFinancialReport copyWith({
    String? id,
    List<String>? auditorCheckedBy,
  }) {
    return PublishedFinancialReport(
      id: id ?? this.id,
      periodMonth: periodMonth,
      isAnnual: isAnnual,
      totalIncomeIdr: totalIncomeIdr,
      totalExpenseIdr: totalExpenseIdr,
      endingBalanceIdr: endingBalanceIdr,
      publishedAtWib: publishedAtWib,
      publishedByName: publishedByName,
      auditorCheckedBy: auditorCheckedBy ?? this.auditorCheckedBy,
      notes: notes,
    );
  }
}

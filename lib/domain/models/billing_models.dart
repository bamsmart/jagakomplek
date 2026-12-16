import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

enum BillStatus { unpaid, pendingVerification, paid, exempt }

enum PaymentStatus { pending, approved, rejected, underpaid, reversed }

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

  int get remainingIdr =>
      status == BillStatus.paid || status == BillStatus.exempt
      ? 0
      : (amountIdr - paidAmountIdr).clamp(0, amountIdr);

  BillItem copyWith({int? paidAmountIdr, BillStatus? status, int? amountIdr}) {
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
    this.proofImageBytes,
    this.proofStoragePath,
    this.proofCheckScore,
    this.proofCheckVerdict,
    this.proofCheckReasons,
    this.receiptItems = const <ReceiptProofItem>[],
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

  /// Individual receipt items when a citizen uploads multiple transfer receipts
  /// in a single grouped verification packet (`#13`).
  final List<ReceiptProofItem> receiptItems;

  /// AB-07: server menandai bukti yang mirip bukti lama. Menyetujuinya wajib
  /// dengan alasan.
  final String? duplicateReviewNote;
  final String? duplicateOfPaymentId;

  /// AB-08: pengurus sudah membuka batas perbaikan untuk bukti ini.
  final bool revisionLimitReset;

  bool get needsDuplicateReview =>
      status == PaymentStatus.pending &&
      (duplicateReviewNote?.trim().isNotEmpty ?? false);

  bool get isMultiReceipt => receiptItems.length > 1;
  int get receiptCount => receiptItems.isEmpty ? 1 : receiptItems.length;
  bool get hasManualOcrEdits =>
      receiptItems.any((item) => item.wasManuallyEdited);

  PaymentSubmission copyWith({
    PaymentStatus? status,
    String? rejectionReason,
    String? verifiedByUserId,
    String? verifiedByName,
    DateTime? verifiedAtWib,
    String? receiptNumber,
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
      proofSha256: proofSha256,
      proofPerceptualSig: proofPerceptualSig,
      proofImageBytes: proofImageBytes ?? this.proofImageBytes,
      proofStoragePath: proofStoragePath,
      bankReference: bankReference,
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
      note: note,
      proofCheckScore: proofCheckScore,
      proofCheckVerdict: proofCheckVerdict,
      proofCheckReasons: proofCheckReasons,
      receiptItems: receiptItems ?? this.receiptItems,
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

  PublishedFinancialReport copyWith({List<String>? auditorCheckedBy}) {
    return PublishedFinancialReport(
      id: id,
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

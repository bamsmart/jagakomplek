import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

@immutable
class PaymentAllocationResult {
  const PaymentAllocationResult({
    required this.updatedBills,
    required this.paidBillIds,
    required this.paidMonths,
    required this.remainingCreditBalanceIdr,
    required this.uniqueCodeIncomeIdr,
    required this.isUnderpaid,
    required this.shortfallIdr,
  });

  final List<BillItem> updatedBills;
  final List<String> paidBillIds;
  final List<BillingMonth> paidMonths;
  final int remainingCreditBalanceIdr;
  final int uniqueCodeIncomeIdr;
  final bool isUnderpaid;
  final int shortfallIdr;
}

@immutable
class ProofCheckResult {
  const ProofCheckResult({
    required this.isFlaggedSuspicious,
    required this.reasons,
    required this.mutationMatched,
  });

  final bool isFlaggedSuspicious;
  final List<String> reasons;
  final bool mutationMatched;
}

/// Pure business engine for all dues, billing, cross-year payments, rate hikes,
/// and proof/mutation verification rules (Task 3.1–3.18).
final class BillingEngine {
  const BillingEngine();

  /// Generates idempotent monthly [BillItem]s for [houses] at [month].
  ///
  /// Merged child houses (`house.isMergedChild`) are skipped so merged properties
  /// receive exactly one bill on the primary house.
  List<BillItem> generateBillsForMonth({
    required List<House> houses,
    required List<FeeComponent> components,
    required BillingMonth month,
    required List<BillItem> existingBills,
    Map<String, HouseStatus> statusOnFirstOfMonthOverrides =
        const <String, HouseStatus>{},
  }) {
    final generated = <BillItem>[...existingBills];

    for (final house in houses) {
      if (house.isMergedChild) continue;
      final effectiveStatus =
          statusOnFirstOfMonthOverrides[house.id] ?? house.status;

      for (final comp in components) {
        final rate = comp.rateForMonth(month);
        if (rate == null) continue;

        final shouldBill = switch (effectiveStatus) {
          HouseStatus.vacant => switch (house.vacantFeeMode) {
            VacantFeeMode.exempt => false,
            VacantFeeMode.securityOnly => comp.isSecurityComponent,
            VacantFeeMode.full => comp.billableStatuses.contains(
              HouseStatus.occupied,
            ),
          },
          HouseStatus.occupied ||
          HouseStatus.rented => comp.billableStatuses.contains(effectiveStatus),
        };
        if (!shouldBill) continue;

        final alreadyExists = generated.any(
          (b) =>
              b.houseId == house.id &&
              b.month == month &&
              b.componentId == comp.id &&
              !b.isRateHikeDiff,
        );
        if (alreadyExists) continue;

        final installmentIdx = comp.installmentIndexFor(month);
        final note = installmentIdx != null && comp.installmentMonths != null
            ? 'cicilan $installmentIdx dari ${comp.installmentMonths}'
            : null;

        generated.add(
          BillItem(
            id: 'bill_${house.id}_${month.isoMonth}_${comp.id}',
            complexId: house.complexId,
            houseId: house.id,
            month: month,
            componentId: comp.id,
            label: comp.name,
            amountIdr: rate,
            installmentNote: note,
          ),
        );
      }
    }

    return generated;
  }

  /// Generates `"Selisih kenaikan tarif"` difference bills for months that were
  /// already paid in advance before a routine rate increase took effect.
  ///
  /// Rule from spec:
  /// - Rate hike applies starting [effectiveMonth].
  /// - Already-paid months in the **same year** as [effectiveMonth] (from
  ///   [effectiveMonth] through December of that year) get a diff bill on
  ///   [effectiveMonth] without mutating old paid records.
  /// - Prepaid months in **subsequent years** wait until that future year starts
  ///   ([currentYear]), so they are not billed prematurely.
  List<BillItem> generateRateHikeDiffBills({
    required House house,
    required FeeComponent component,
    required BillingMonth effectiveMonth,
    required int newRateIdr,
    required int currentYear,
    required List<BillItem> existingBills,
  }) {
    if (house.isMergedChild) return existingBills;
    final updated = <BillItem>[...existingBills];

    final prepaidBills = existingBills.where(
      (b) =>
          b.houseId == house.id &&
          b.componentId == component.id &&
          !b.isRateHikeDiff &&
          b.status == BillStatus.paid &&
          !b.month.isBefore(effectiveMonth) &&
          b.month.year <= currentYear,
    );

    for (final paidBill in prepaidBills) {
      final componentRate = component.rateForMonth(paidBill.month);
      final targetRate = componentRate != null && componentRate > newRateIdr
          ? componentRate
          : newRateIdr;
      final existingDiffTotal = updated
          .where(
            (b) =>
                b.houseId == house.id &&
                b.componentId == component.id &&
                b.isRateHikeDiff &&
                b.month == paidBill.month,
          )
          .fold<int>(0, (sum, b) => sum + b.amountIdr);
      final diffAmount = targetRate - (paidBill.amountIdr + existingDiffTotal);
      if (diffAmount <= 0) continue;

      final diffId =
          'diff_${house.id}_${paidBill.month.isoMonth}_${component.id}_$targetRate';
      if (updated.any((b) => b.id == diffId)) continue;

      updated.add(
        BillItem(
          id: diffId,
          complexId: house.complexId,
          houseId: house.id,
          month: paidBill.month,
          componentId: component.id,
          label: 'Selisih kenaikan tarif (${paidBill.month.shortLabel})',
          amountIdr: diffAmount,
          isRateHikeDiff: true,
        ),
      );
    }

    return updated;
  }

  /// Computes exact unique transfer nominal = `max(0, subtotal - house.creditBalanceIdr) + house.uniqueCode`.
  int computeUniqueTransferAmount({
    required int subtotalIdr,
    required House house,
    bool applyCreditBalance = true,
  }) {
    final netDue = applyCreditBalance
        ? (subtotalIdr - house.creditBalanceIdr).clamp(0, subtotalIdr)
        : subtotalIdr;
    if (netDue == 0) return 0;
    return RupiahFormatter.withUniqueCode(netDue, house.uniqueCode);
  }

  /// Splits a resident transfer into the dues portion and the unique-code
  /// portion. The unique code is only a marker that helps the treasurer match
  /// bank mutations: it is never required. The code is counted only when the
  /// transfer still covers [dueIdr] after taking it out, so a transfer of
  /// exactly the bill (without the code) is never turned into an underpayment.
  ({int baseAmountIdr, int uniqueCodeIdr}) splitUniqueCode({
    required int totalTransferIdr,
    required int dueIdr,
    required int uniqueCode,
  }) {
    if (uniqueCode > 0 && totalTransferIdr - uniqueCode >= dueIdr) {
      return (
        baseAmountIdr: totalTransferIdr - uniqueCode,
        uniqueCodeIdr: uniqueCode,
      );
    }
    return (baseAmountIdr: totalTransferIdr, uniqueCodeIdr: 0);
  }

  /// Allocates a verified payment amount across unpaid bills for [house],
  /// filling the oldest arrears first (including cross-year arrears).
  ///
  /// Handles:
  /// - Exact match (`subtotal + uniqueCode`) -> unique code goes to `uniqueCodeIncomeIdr`.
  /// - Overpayment -> stored as `remainingCreditBalanceIdr` (`saldo_titipan`).
  /// - Underpayment -> marks partial paidAmount on oldest bill, leaves status `unpaid` (`isUnderpaid: true`).
  PaymentAllocationResult allocateMultiMonthPayment({
    required House house,
    required List<BillItem> allBills,
    required int receivedTransferIdr,
    List<BillingMonth>? explicitMonthsOrder,
  }) {
    final houseBills = allBills.where((b) => b.houseId == house.id).toList();
    final otherBills = allBills.where((b) => b.houseId != house.id).toList();

    final unpaid =
        houseBills
            .where(
              (b) =>
                  b.status != BillStatus.paid && b.status != BillStatus.exempt,
            )
            .toList()
          ..sort((a, b) => a.month.compareTo(b.month));

    if (explicitMonthsOrder != null && explicitMonthsOrder.isNotEmpty) {
      unpaid.sort((a, b) {
        final aIdx = explicitMonthsOrder.indexOf(a.month);
        final bIdx = explicitMonthsOrder.indexOf(b.month);
        if (aIdx != -1 && bIdx != -1) return aIdx.compareTo(bIdx);
        if (aIdx != -1) return -1;
        if (bIdx != -1) return 1;
        return a.month.compareTo(b.month);
      });
    }

    final totalDue = unpaid.fold<int>(0, (sum, b) => sum + b.remainingIdr);
    var uniqueCodeIncomeIdr = 0;
    var availableFunds = receivedTransferIdr + house.creditBalanceIdr;

    // Strip unique code when transfer matches exact (netDue + uniqueCode) or
    // ends with the house unique code suffix (T-16).
    final netDue = (totalDue - house.creditBalanceIdr).clamp(0, totalDue);
    final exactWithCode = netDue + house.uniqueCode;
    final matchesExactCode =
        house.uniqueCode > 0 && receivedTransferIdr == exactWithCode;
    final matchesSuffix =
        house.uniqueCode > 0 &&
        receivedTransferIdr >= house.uniqueCode &&
        (receivedTransferIdr % 1000) == house.uniqueCode;
    // The unique code is only a marker: never strip it when that would turn a
    // transfer that covers the bill into an underpayment.
    final strippingCausesShortfall =
        availableFunds >= totalDue &&
        availableFunds - house.uniqueCode < totalDue;
    if ((matchesExactCode || matchesSuffix) && !strippingCausesShortfall) {
      uniqueCodeIncomeIdr = house.uniqueCode;
      availableFunds -= house.uniqueCode;
    }

    final updatedHouseBills = <BillItem>[];
    final paidBillIds = <String>[];
    final paidMonthsSet = <BillingMonth>{};

    // Keep already settled bills untouched
    for (final bill in houseBills) {
      if (bill.status == BillStatus.paid || bill.status == BillStatus.exempt) {
        updatedHouseBills.add(bill);
      }
    }

    for (final bill in unpaid) {
      final needed = bill.remainingIdr;
      if (availableFunds >= needed) {
        availableFunds -= needed;
        updatedHouseBills.add(
          bill.copyWith(paidAmountIdr: bill.amountIdr, status: BillStatus.paid),
        );
        paidBillIds.add(bill.id);
        paidMonthsSet.add(bill.month);
      } else if (availableFunds > 0) {
        updatedHouseBills.add(
          bill.copyWith(
            paidAmountIdr: bill.paidAmountIdr + availableFunds,
            status: BillStatus.unpaid,
          ),
        );
        availableFunds = 0;
      } else {
        updatedHouseBills.add(bill);
      }
    }

    final remainingDueAfter = updatedHouseBills
        .where(
          (b) => b.status != BillStatus.paid && b.status != BillStatus.exempt,
        )
        .fold<int>(0, (sum, b) => sum + b.remainingIdr);

    final isUnderpaid =
        receivedTransferIdr > 0 && totalDue > 0 && remainingDueAfter > 0;

    return PaymentAllocationResult(
      updatedBills: <BillItem>[...otherBills, ...updatedHouseBills],
      paidBillIds: paidBillIds,
      paidMonths: paidMonthsSet.toList()..sort(),
      remainingCreditBalanceIdr: availableFunds,
      uniqueCodeIncomeIdr: uniqueCodeIncomeIdr,
      isUnderpaid: isUnderpaid,
      shortfallIdr: isUnderpaid ? remainingDueAfter : 0,
    );
  }

  /// Evaluates uploaded proof metadata, duplicate image/reference checks, OCR status,
  /// and bank mutation matching. Never auto-approves from OCR alone.
  ProofCheckResult evaluateProofAndMutationMatch({
    required PaymentSubmission candidate,
    required List<PaymentSubmission> historicalSubmissions,
    required List<BankMutationEntry> bankMutations,
  }) {
    final reasons = <String>[];

    // 1. Check duplicate image (exact SHA-256 or perceptual similarity) or reference
    final candidateRef = candidate.bankReference?.trim().toUpperCase();
    var refDupFound = false;
    var imgDupFound = false;
    for (final old in historicalSubmissions) {
      if (old.id == candidate.id) continue;
      final oldRef = old.bankReference?.trim().toUpperCase();
      if (!refDupFound &&
          candidateRef != null &&
          candidateRef.isNotEmpty &&
          oldRef == candidateRef) {
        reasons.add('Nomor referensi pernah dipakai (${old.houseLabel})');
        refDupFound = true;
      }
      if (!imgDupFound &&
          candidate.proofSha256 != null &&
          candidate.proofPerceptualSig != null &&
          old.proofSha256 != null &&
          old.proofPerceptualSig != null) {
        final isDup = ImageHasher.isNearDuplicate(
          shaA: candidate.proofSha256!,
          sigA: candidate.proofPerceptualSig!,
          shaB: old.proofSha256!,
          sigB: old.proofPerceptualSig!,
        );
        if (isDup) {
          if (old.houseId == candidate.houseId &&
              old.status == PaymentStatus.rejected) {
            reasons.add(
              'Revisi bukti dari rumah yang sama (sebelumnya ditolak)',
            );
          } else {
            reasons.add(
              'Gambar bukti identik/mirip dengan kiriman ${old.houseLabel}',
            );
          }
          imgDupFound = true;
        }
      }
      if (refDupFound && imgDupFound) break;
    }

    // 2. Check OCR status & amount consistency
    final lowerOcrStatus = candidate.ocrStatusLabel?.toLowerCase() ?? '';
    if (lowerOcrStatus.contains('proses')) {
      reasons.add('Bukti masih berstatus "dalam proses"');
    } else if (lowerOcrStatus.contains('gagal') ||
        lowerOcrStatus.contains('batal') ||
        lowerOcrStatus.contains('failed')) {
      reasons.add('Bukti berstatus "gagal" atau dibatalkan');
    }
    if (candidate.ocrAmountIdr != null &&
        candidate.ocrAmountIdr != candidate.totalTransferIdr) {
      reasons.add(
        'Nominal OCR (${RupiahFormatter.format(candidate.ocrAmountIdr!)}) berbeda dengan tagihan (${RupiahFormatter.format(candidate.totalTransferIdr)})',
      );
    }

    // 3. Match against bank mutations on destination account within [-7d, +1d]
    //    of submission, excluding mutations already matched to another payment.
    final minDate = candidate.submittedAtWib.subtract(const Duration(days: 7));
    final maxDate = candidate.submittedAtWib.add(const Duration(days: 1));
    final mutationMatched = bankMutations.any(
      (m) =>
          m.matchedPaymentId == null &&
          m.bankAccountId == candidate.bankAccountId &&
          m.amountIdr == candidate.totalTransferIdr &&
          !m.mutationDateWib.isBefore(minDate) &&
          !m.mutationDateWib.isAfter(maxDate),
    );

    // A transfer without the house unique code is fine (the code is only a
    // marker for matching mutations), so it is not flagged as suspicious.

    return ProofCheckResult(
      isFlaggedSuspicious: reasons.isNotEmpty,
      reasons: reasons,
      mutationMatched: mutationMatched,
    );
  }

  /// Verifies a payment submission with strict non-self-approval guardrail.
  AppResult<PaymentSubmission> verifyPayment({
    required PaymentSubmission payment,
    required UserAccount verifier,
    required bool approve,
    String? rejectionReason,
    required DateTime nowWib,
  }) {
    if (!verifier.canVerifyPayments) {
      return const AppFailure(
        AppException(
          code: 'UNAUTHORIZED_VERIFIER',
          message:
              'Hanya Bendahara atau Ketua yang dapat memverifikasi pembayaran.',
        ),
      );
    }

    if (verifier.houseIds.contains(payment.houseId)) {
      return const AppFailure(
        AppException(
          code: 'SELF_APPROVAL_BLOCKED',
          message:
              'Pengurus tidak dapat memverifikasi pembayaran rumahnya sendiri. Minta pengurus lain.',
        ),
      );
    }

    if (payment.status != PaymentStatus.pending) {
      return const AppFailure(
        AppException(
          code: 'ALREADY_PROCESSED',
          message: 'Pembayaran ini sudah diproses sebelumnya.',
        ),
      );
    }

    if (approve) {
      final shortId =
          (payment.id.length >= 6
                  ? payment.id.substring(payment.id.length - 6)
                  : payment.id.padLeft(6, '0'))
              .toUpperCase();
      final safeHouse = payment.houseLabel
          .replaceAll(RegExp(r'[^A-Za-z0-9]'), '')
          .toUpperCase();
      final receipt =
          'KWT-${nowWib.year}${nowWib.month.toString().padLeft(2, '0')}-$safeHouse-$shortId';
      return AppSuccess(
        payment.copyWith(
          status: PaymentStatus.approved,
          verifiedByUserId: verifier.id,
          verifiedByName: verifier.fullName,
          verifiedAtWib: nowWib,
          receiptNumber: receipt,
        ),
      );
    }

    return AppSuccess(
      payment.copyWith(
        status: PaymentStatus.rejected,
        rejectionReason:
            (rejectionReason == null || rejectionReason.trim().isEmpty)
            ? 'Mutasi rekening belum ditemukan'
            : rejectionReason.trim(),
        verifiedByUserId: verifier.id,
        verifiedByName: verifier.fullName,
        verifiedAtWib: nowWib,
      ),
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/config/complex_config.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

@immutable
class FinancialCashSummary {
  const FinancialCashSummary({
    required this.totalBalanceIdr,
    required this.incomeInPeriodIdr,
    required this.expenseInPeriodIdr,
    required this.prepaidFutureDuesIdr,
    required this.cashRegisterOverLimitWarning,
  });

  final int totalBalanceIdr;
  final int incomeInPeriodIdr;
  final int expenseInPeriodIdr;

  /// Prepaid dues for upcoming months, separated so cash is not overstated.
  final int prepaidFutureDuesIdr;
  final bool cashRegisterOverLimitWarning;
}

@immutable
class PointsAndDeductionsSummary {
  const PointsAndDeductionsSummary({
    required this.patrolPoints,
    required this.activityPoints,
    required this.totalPoints,
    required this.uncappedMissedRoundDeductionIdr,
    required this.cappedMissedRoundDeductionIdr,
  });

  final int patrolPoints;
  final int activityPoints;
  final int totalPoints;
  final int uncappedMissedRoundDeductionIdr;
  final int cappedMissedRoundDeductionIdr;
}

@immutable
class ThrAllocationSummary {
  const ThrAllocationSummary({
    required this.totalThrIdr,
    required this.eligibleHouseCount,
    required this.perHouseTotalIdr,
    required this.perHouseMonthlyInstallmentIdr,
    required this.installmentMonths,
  });

  final int totalThrIdr;
  final int eligibleHouseCount;
  final int perHouseTotalIdr;
  final int perHouseMonthlyInstallmentIdr;
  final int installmentMonths;
}

/// Pure business engine for expenses, cash registers, guard points, silent 20%
/// deduction cap, weighted ratings, payslips, THR, cash advances, and citizen
/// activeness leaderboard (Tasks 5.1–5.11, 6.8).
final class FinanceAndPayrollEngine {
  const FinanceAndPayrollEngine();

  /// Validates expense entry: mandatory photo receipt, dual-approval threshold,
  /// and strict non-self second approval.
  AppResult<TransactionEntry> createExpense({
    required TransactionEntry entry,
    required ComplexConfig config,
  }) {
    if (!entry.hasReceiptPhoto) {
      return const AppFailure(
        AppException(
          code: 'MISSING_RECEIPT_PHOTO',
          message:
              'Pengeluaran wajib melampirkan foto nota atau bukti transfer.',
        ),
      );
    }

    final needsDual = entry.amountIdr > config.expenseDualApprovalThresholdIdr;
    return AppSuccess(
      TransactionEntry(
        id: entry.id,
        complexId: entry.complexId,
        bankAccountId: entry.bankAccountId,
        type: entry.type,
        category: entry.category,
        amountIdr: entry.amountIdr,
        txDateWib: entry.txDateWib,
        description: entry.description,
        inputByUserId: entry.inputByUserId,
        inputByName: entry.inputByName,
        hasReceiptPhoto: entry.hasReceiptPhoto,
        receiptPhotoBytes: entry.receiptPhotoBytes,
        receiptStoragePath: entry.receiptStoragePath,
        requiresSecondApproval: needsDual,
        secondApprovedByUserId: entry.secondApprovedByUserId,
        secondApprovedByName: entry.secondApprovedByName,
        linkedFeeComponentId: entry.linkedFeeComponentId,
        reversesTransactionId: entry.reversesTransactionId,
      ),
    );
  }

  AppResult<TransactionEntry> approveExpenseSecond({
    required TransactionEntry expense,
    required UserAccount approver,
  }) {
    if (!approver.hasCommitteeRole || approver.isReadOnlyCommittee) {
      return const AppFailure(
        AppException(
          code: 'UNAUTHORIZED_APPROVER',
          message: 'Hanya pengurus aktif yang dapat menyetujui pengeluaran.',
        ),
      );
    }
    if (approver.id == expense.inputByUserId) {
      return const AppFailure(
        AppException(
          code: 'SELF_APPROVAL_BLOCKED',
          message:
              'Pengurus tidak dapat menjadi penyetuju kedua untuk pengeluaran yang ia input sendiri.',
        ),
      );
    }
    return AppSuccess(
      TransactionEntry(
        id: expense.id,
        complexId: expense.complexId,
        bankAccountId: expense.bankAccountId,
        type: expense.type,
        category: expense.category,
        amountIdr: expense.amountIdr,
        txDateWib: expense.txDateWib,
        description: expense.description,
        inputByUserId: expense.inputByUserId,
        inputByName: expense.inputByName,
        hasReceiptPhoto: expense.hasReceiptPhoto,
        receiptPhotoBytes: expense.receiptPhotoBytes,
        receiptStoragePath: expense.receiptStoragePath,
        requiresSecondApproval: expense.requiresSecondApproval,
        secondApprovedByUserId: approver.id,
        secondApprovedByName: approver.fullName,
        linkedFeeComponentId: expense.linkedFeeComponentId,
        reversesTransactionId: expense.reversesTransactionId,
      ),
    );
  }

  FinancialCashSummary summarizeFinances({
    required List<BankAccount> accounts,
    required List<TransactionEntry> transactions,
    required BillingMonth periodMonth,
    required int prepaidFutureDuesIdr,
    required ComplexConfig config,
  }) {
    final totalBalance = accounts.fold<int>(0, (s, a) => s + a.balanceIdr);
    final cashRegisterBalance = accounts
        .where((a) => a.isCashRegister && a.isActive)
        .fold<int>(0, (s, a) => s + a.balanceIdr);

    final reversedIds = <String>{
      for (final tx in transactions)
        if (tx.reversesTransactionId != null) tx.reversesTransactionId!,
    };
    var income = 0;
    var expense = 0;
    for (final tx in transactions) {
      if (tx.reversesTransactionId != null ||
          reversedIds.contains(tx.id) ||
          tx.isAccountTransfer ||
          (tx.requiresSecondApproval && tx.secondApprovedByUserId == null)) {
        continue;
      }
      if (tx.txDateWib.year == periodMonth.year &&
          tx.txDateWib.month == periodMonth.month) {
        if (tx.type == TransactionType.income) {
          income += tx.amountIdr;
        } else if (tx.type == TransactionType.expense) {
          expense += tx.amountIdr;
        }
      }
    }

    return FinancialCashSummary(
      totalBalanceIdr: totalBalance,
      incomeInPeriodIdr: income,
      expenseInPeriodIdr: expense,
      prepaidFutureDuesIdr: prepaidFutureDuesIdr,
      cashRegisterOverLimitWarning:
          cashRegisterBalance > config.cashRegisterMaxIdr,
    );
  }

  /// Calculates guard points (+1 patrol, +5 activity max 2/day) and missed
  /// round deductions (-Rp10.000/round) silently capped at 20% of [baseSalaryIdr].
  ///
  /// Shifts the guard did not attend (izin/sakit/alpha) do not generate missed
  /// round deductions (no double penalty).
  PointsAndDeductionsSummary calculateGuardPointsAndDeductions({
    required int baseSalaryIdr,
    required int validPatrolRoundsCount,
    required int missedPatrolRoundsOnAttendedShifts,
    required List<ExtraActivitySubmission> approvedActivities,
    required ComplexConfig config,
  }) {
    final patrolPoints = validPatrolRoundsCount * config.pointsPerPatrolRound;

    // Enforce max extra activities per day (default 2/day = max 10 pts/day)
    final countByDate = <String, int>{};
    var activityPoints = 0;
    for (final act in approvedActivities) {
      if (act.status != ApprovalStatus.approved) continue;
      final dateKey =
          '${act.activityDateWib.year}-${act.activityDateWib.month}-${act.activityDateWib.day}';
      final currentCount = countByDate[dateKey] ?? 0;
      if (currentCount >= config.maxExtraActivitiesPerDay) continue;
      countByDate[dateKey] = currentCount + 1;
      activityPoints += act.pointsAwarded;
    }

    final uncappedDeduction =
        missedPatrolRoundsOnAttendedShifts * config.missedRoundDeductionIdr;
    final capIdr =
        (baseSalaryIdr * config.missedRoundDeductionCapPercent) ~/ 100;
    final cappedDeduction = math.min(uncappedDeduction, capIdr);

    return PointsAndDeductionsSummary(
      patrolPoints: patrolPoints,
      activityPoints: activityPoints,
      totalPoints: patrolPoints + activityPoints,
      uncappedMissedRoundDeductionIdr: uncappedDeduction,
      cappedMissedRoundDeductionIdr: cappedDeduction,
    );
  }

  /// Weighted score: 50% citizen average + 50% coordinator rating.
  /// Falls back to 100% coordinator rating when citizen votes < 5.
  ({double finalScore, double multiplier}) calculateRatingMultiplier({
    required GuardMonthlyRatingSummary rating,
    required ComplexConfig config,
  }) {
    final hasCoordinator = rating.coordinatorStars > 0;
    if (!hasCoordinator && rating.citizenStars.isEmpty) {
      // S-24: Neutral 1.0x fallback when neither coordinator nor citizens rated.
      return (finalScore: 4.0, multiplier: 1.0);
    }

    final double finalScore;
    if (!hasCoordinator) {
      finalScore =
          rating.citizenStars.reduce((a, b) => a + b) /
          rating.citizenStars.length;
    } else if (rating.citizenStars.isEmpty ||
        rating.citizenStars.length < config.minCitizenVotesForWeightedRating) {
      finalScore = rating.coordinatorStars;
    } else {
      final citizenAvg =
          rating.citizenStars.reduce((a, b) => a + b) /
          rating.citizenStars.length;
      finalScore = (citizenAvg * 0.5) + (rating.coordinatorStars * 0.5);
    }

    final roundedScore = double.parse(finalScore.toStringAsFixed(2));
    final double multiplier;
    if (roundedScore >= 4.5) {
      multiplier = 1.2;
    } else if (roundedScore >= 3.5) {
      multiplier = 1.0;
    } else if (roundedScore >= 2.5) {
      multiplier = 0.8;
    } else {
      multiplier = 0.5;
    }
    return (finalScore: roundedScore, multiplier: multiplier);
  }

  /// Validates cash advance request (max 50% base salary, max 1 active/pending).
  AppResult<void> validateCashAdvanceRequest({
    required GuardProfile guard,
    required int requestedAmountIdr,
    required List<CashAdvance> existingAdvances,
    String? excludeAdvanceId,
    bool salaryKnown = true,
  }) {
    final hasBlocking = existingAdvances.any(
      (a) =>
          a.id != excludeAdvanceId &&
          a.guardId == guard.id &&
          a.remainingIdr > 0 &&
          (a.isActive || a.approvedByUserId == null),
    );
    if (hasBlocking) {
      return const AppFailure(
        AppException(
          code: 'ACTIVE_CASH_ADVANCE_EXISTS',
          message:
              'Masih ada kasbon aktif atau menunggu persetujuan. Selesaikan dulu sebelum mengajukan kasbon baru.',
        ),
      );
    }

    if (requestedAmountIdr <= 0) {
      return const AppFailure(
        AppException(
          code: 'INVALID_AMOUNT',
          message: 'Isi nominal kasbon lebih dari Rp0.',
        ),
      );
    }
    // Gaji belum termuat di HP ini (mis. HP Pos): batasnya diperiksa server.
    if (!salaryKnown) return const AppSuccess<void>(null);

    final maxAllowed = guard.baseSalaryIdr ~/ 2;
    if (requestedAmountIdr > maxAllowed) {
      return AppFailure(
        AppException(
          code: 'CASH_ADVANCE_EXCEEDS_LIMIT',
          message:
              'Maksimal kasbon 50% gaji pokok (${RupiahFormatter.format(maxAllowed)}).',
        ),
      );
    }
    return const AppSuccess<void>(null);
  }

  /// Computes complete monthly payslip using integer Rupiah arithmetic.
  Payslip calculateMonthlyPayslip({
    required GuardProfile guard,
    required String shiftLabel,
    required BillingMonth periodMonth,
    required double scheduledShifts,
    required double attendedShifts,
    required double extraShiftsCount,
    required PointsAndDeductionsSummary pointsSummary,
    required GuardMonthlyRatingSummary ratingSummary,
    required CashAdvance? activeCashAdvance,
    required ComplexConfig config,
    int carryOverAdjustmentIdr = 0,
  }) {
    final int proratedBase;
    final int perShiftRate;

    if (guard.guardType == GuardType.reserve) {
      perShiftRate = guard.reserveShiftRateIdr;
      proratedBase = (attendedShifts * perShiftRate).round();
    } else {
      perShiftRate = scheduledShifts <= 0
          ? 0
          : (guard.baseSalaryIdr / scheduledShifts).round();
      proratedBase = scheduledShifts <= 0
          ? 0
          : ((guard.baseSalaryIdr * attendedShifts) / scheduledShifts).round();
    }

    final extraShiftsIdr = (extraShiftsCount * perShiftRate).round();
    final rating = calculateRatingMultiplier(
      rating: ratingSummary,
      config: config,
    );

    final rawBonus =
        (pointsSummary.totalPoints * config.idrPerPoint * rating.multiplier)
            .round();
    final cappedBonus = math.min(rawBonus, config.maxMonthlyBonusIdr);

    final appliedPatrolDeduction = math.min(
      pointsSummary.cappedMissedRoundDeductionIdr,
      proratedBase,
    );

    final grossBeforeAdvance =
        proratedBase +
        extraShiftsIdr +
        cappedBonus -
        appliedPatrolDeduction +
        carryOverAdjustmentIdr;

    final carryOverDeficit = grossBeforeAdvance < 0 ? -grossBeforeAdvance : 0;

    var advanceDeduction = 0;
    var carryOverAdvance = 0;
    if (activeCashAdvance != null &&
        activeCashAdvance.isActive &&
        activeCashAdvance.remainingIdr > 0) {
      if (grossBeforeAdvance <= 0) {
        advanceDeduction = 0;
        carryOverAdvance = activeCashAdvance.remainingIdr;
      } else if (grossBeforeAdvance >= activeCashAdvance.remainingIdr) {
        advanceDeduction = activeCashAdvance.remainingIdr;
        carryOverAdvance = 0;
      } else {
        advanceDeduction = grossBeforeAdvance;
        carryOverAdvance = activeCashAdvance.remainingIdr - advanceDeduction;
      }
    }

    final netPay = math.max(0, grossBeforeAdvance - advanceDeduction);

    return Payslip(
      guardId: guard.id,
      guardName: guard.fullName,
      shiftLabel: shiftLabel,
      periodMonth: periodMonth,
      baseSalaryIdr: guard.baseSalaryIdr,
      scheduledShifts: scheduledShifts,
      attendedShifts: attendedShifts,
      proratedBaseIdr: proratedBase,
      extraShiftsCount: extraShiftsCount,
      extraShiftsIdr: extraShiftsIdr,
      rawPoints: pointsSummary.totalPoints,
      ratingScore: rating.finalScore,
      ratingMultiplier: rating.multiplier,
      bonusIdr: cappedBonus,
      patrolDeductionAppliedIdr: appliedPatrolDeduction,
      cashAdvanceDeductionIdr: advanceDeduction,
      carryOverCashAdvanceIdr: carryOverAdvance,
      netPayIdr: netPay,
      carryOverDeficitIdr: carryOverDeficit,
    );
  }

  /// Calculates THR per guard (1x base if >=12 months, proportional otherwise;
  /// reserve excluded by default) and splits across houses paying security dues.
  ThrAllocationSummary calculateThrAllocation({
    required List<GuardProfile> guards,
    required DateTime lebaranDateWib,
    required int eligibleHouseCount,
    int installmentMonths = 3,
    bool includeReserveGuards = false,
  }) {
    var totalThr = 0;
    for (final guard in guards) {
      if (!guard.isActive) continue;
      if (guard.guardType == GuardType.reserve && !includeReserveGuards) {
        continue;
      }

      var monthsWorked =
          (lebaranDateWib.year - guard.joinDateWib.year) * 12 +
          (lebaranDateWib.month - guard.joinDateWib.month);
      if (lebaranDateWib.day < guard.joinDateWib.day) {
        monthsWorked--;
      }
      if (monthsWorked < 0) {
        monthsWorked = 0;
      }
      if (monthsWorked >= 12) {
        totalThr += guard.baseSalaryIdr;
      } else if (monthsWorked > 0) {
        totalThr += (guard.baseSalaryIdr * monthsWorked) ~/ 12;
      }
    }

    final perHouseTotal = eligibleHouseCount <= 0
        ? 0
        : (totalThr / eligibleHouseCount).ceil();
    final perHouseMonthly = installmentMonths <= 0
        ? perHouseTotal
        : perHouseTotal ~/ installmentMonths;

    return ThrAllocationSummary(
      totalThrIdr: totalThr,
      eligibleHouseCount: eligibleHouseCount,
      perHouseTotalIdr: perHouseTotal,
      perHouseMonthlyInstallmentIdr: perHouseMonthly,
      installmentMonths: installmentMonths,
    );
  }

  /// Computes monthly citizen activeness score (max 45 pts):
  /// - Rated all guards in window (day 20 to end of month, WIB): +10
  /// - Completed rating within first 24 hours after it opens (day 20): +5
  /// - Valid non-anonymous complaints (resolved/inProgress, non-merged): +5 each (max 15)
  /// - Paid current month dues on or before the 10th: +5
  /// - Event attendance: +5 each (max 10)
  CitizenActivenessScore calculateCitizenActiveness({
    required House house,
    required BillingMonth periodMonth,
    required bool ratedAllGuardsInWindow,
    required bool ratedWithinFirst24Hours,
    required DateTime? ratingCompletedAtWib,
    required List<Complaint> houseComplaintsInMonth,
    required bool paidDuesByTenth,
    required int attendedEventsCount,
    required bool isCommitteeHouse,
    required List<BillingMonth> recentWonMonths,
    required ComplexConfig config,
  }) {
    var score = 0;
    if (ratedAllGuardsInWindow) {
      score += 10;
      if (ratedWithinFirst24Hours) score += 5;
    }

    // Anonymous & rejected/duplicate complaints never count
    final validComplaintsCount = houseComplaintsInMonth
        .where(
          (c) =>
              !c.isAnonymous &&
              (c.status == ComplaintStatus.inProgress ||
                  c.status == ComplaintStatus.resolved),
        )
        .length;
    score += math.min(3, validComplaintsCount) * 5;

    if (paidDuesByTenth) score += 5;
    score += math.min(2, attendedEventsCount) * 5;

    final inCooldown = recentWonMonths.any((won) {
      final monthsDiff =
          (periodMonth.year - won.year) * 12 + (periodMonth.month - won.month);
      return monthsDiff > 0 && monthsDiff < config.citizenWinnerCooldownMonths;
    });

    final eligible =
        !isCommitteeHouse && house.status != HouseStatus.vacant && !inCooldown;

    return CitizenActivenessScore(
      houseId: house.id,
      houseLabel: house.displayLabel,
      periodMonth: periodMonth,
      totalPoints: math.min(45, score),
      ratingCompletedAtWib: ratingCompletedAtWib,
      isEligibleForWin: eligible,
    );
  }

  /// Picks winner among eligible scores: highest score, tie-broken by earliest
  /// rating completion timestamp.
  CitizenActivenessScore? pickMonthlyCitizenWinner(
    List<CitizenActivenessScore> scores,
  ) {
    final eligible = scores.where((s) => s.isEligibleForWin).toList();
    if (eligible.isEmpty) return null;

    eligible.sort((a, b) {
      final scoreCmp = b.totalPoints.compareTo(a.totalPoints);
      if (scoreCmp != 0) return scoreCmp;
      final aTime = a.ratingCompletedAtWib;
      final bTime = b.ratingCompletedAtWib;
      if (aTime != null && bTime != null) return aTime.compareTo(bTime);
      if (aTime != null) return -1;
      if (bTime != null) return 1;
      return a.houseLabel.compareTo(b.houseLabel);
    });
    return eligible.first;
  }
}

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

enum CashflowAnomalyType {
  expenseSpike,
  monthlyDeficit,
  unapprovedOrNoReceiptExpense,
  collectionDrop,
}

enum CashflowAnomalySeverity { warning, critical }

@immutable
class CashflowMonthPoint {
  const CashflowMonthPoint({
    required this.month,
    required this.incomeIdr,
    required this.expenseIdr,
    required this.endingBalanceIdr,
  });

  final BillingMonth month;
  final int incomeIdr;
  final int expenseIdr;
  final int endingBalanceIdr;

  int get netFlowIdr => incomeIdr - expenseIdr;
}

@immutable
class CashflowAnomaly {
  const CashflowAnomaly({
    required this.type,
    required this.severity,
    required this.title,
    required this.detail,
  });

  final CashflowAnomalyType type;
  final CashflowAnomalySeverity severity;
  final String title;
  final String detail;
}

@immutable
class CashflowReport {
  const CashflowReport({
    required this.points,
    required this.anomalies,
    required this.currentBalanceIdr,
  });

  final List<CashflowMonthPoint> points;
  final List<CashflowAnomaly> anomalies;
  final int currentBalanceIdr;

  bool get hasAnomalies => anomalies.isNotEmpty;
}

/// Computes a multi-month cash flow series (Penerimaan, Pengeluaran, Saldo Kas)
/// and flags potential cash-flow anomalies so citizens & committee members can
/// immediately spot irregular spending, deficits, missing receipts, or low dues collection (`#7`).
class CashflowAnalyticsEngine {
  const CashflowAnalyticsEngine();

  CashflowReport analyze({
    required List<BankAccount> accounts,
    required List<TransactionEntry> transactions,
    required List<BillItem> bills,
    required DateTime nowWib,
    int monthCount = 6,
  }) {
    final safeMonthCount = monthCount.clamp(1, 24);
    final currentMonth = BillingMonth.fromWib(nowWib);
    final months = <BillingMonth>[
      for (var i = safeMonthCount - 1; i >= 0; i--) currentMonth.addMonths(-i),
    ];

    // Exclude both reversal entries AND the original transactions they reversed
    // so cancelled entries never create phantom spikes, deficits, or alerts.
    final reversedIds = <String>{
      for (final tx in transactions)
        if (tx.reversesTransactionId != null) tx.reversesTransactionId!,
    };

    final incomeByKey = <String, int>{};
    final expenseByKey = <String, int>{};
    for (final tx in transactions) {
      if (tx.reversesTransactionId != null ||
          reversedIds.contains(tx.id) ||
          tx.isAccountTransfer ||
          (tx.requiresSecondApproval && tx.secondApprovedByUserId == null)) {
        continue;
      }
      final key = BillingMonth.fromWib(tx.txDateWib).isoMonth;
      if (tx.type == TransactionType.income) {
        incomeByKey[key] = (incomeByKey[key] ?? 0) + tx.amountIdr;
      } else if (tx.type == TransactionType.expense) {
        expenseByKey[key] = (expenseByKey[key] ?? 0) + tx.amountIdr;
      }
    }

    final currentBalanceIdr = accounts.fold<int>(
      0,
      (sum, a) => sum + a.balanceIdr,
    );

    // Reconstruct ending balances backwards from current real balance so the
    // cash curve always lands accurately on today's verified account balance.
    // Avoid `1 << 60` bit-shifts which overflow 32-bit JS ints on Flutter Web.
    final endingBalances = List<int>.filled(months.length, currentBalanceIdr);
    var runningBalance = currentBalanceIdr;
    for (var i = months.length - 1; i >= 0; i--) {
      // Hanya tampilannya yang dibatasi nol; hitungan mundurnya tetap utuh
      // supaya bulan-bulan sebelumnya tidak ikut salah.
      endingBalances[i] = i == months.length - 1 || runningBalance > 0
          ? runningBalance
          : 0;
      final key = months[i].isoMonth;
      runningBalance -= (incomeByKey[key] ?? 0) - (expenseByKey[key] ?? 0);
    }

    final points = <CashflowMonthPoint>[
      for (var i = 0; i < months.length; i++)
        CashflowMonthPoint(
          month: months[i],
          incomeIdr: incomeByKey[months[i].isoMonth] ?? 0,
          expenseIdr: expenseByKey[months[i].isoMonth] ?? 0,
          endingBalanceIdr: endingBalances[i],
        ),
    ];

    final anomalies = <CashflowAnomaly>[];
    final latest = points.last;

    // 1. Expense spike (>150% of previous 3 months average)
    final priorExpenses = points
        .sublist(0, points.length - 1)
        .reversed
        .take(3)
        .map((p) => p.expenseIdr)
        .where((e) => e > 0)
        .toList();
    if (priorExpenses.isNotEmpty && latest.expenseIdr > 0) {
      final avgPrior =
          priorExpenses.reduce((a, b) => a + b) ~/ priorExpenses.length;
      if (avgPrior > 0 && latest.expenseIdr * 100 >= avgPrior * 150) {
        final pct = ((latest.expenseIdr - avgPrior) * 100) ~/ avgPrior;
        anomalies.add(
          CashflowAnomaly(
            type: CashflowAnomalyType.expenseSpike,
            severity: pct >= 100
                ? CashflowAnomalySeverity.critical
                : CashflowAnomalySeverity.warning,
            title: 'Lonjakan pengeluaran +$pct%',
            detail:
                'Pengeluaran ${latest.month.shortName} (${RupiahFormatter.format(latest.expenseIdr)}) jauh di atas rata-rata 3 bulan sebelumnya (${RupiahFormatter.format(avgPrior)}).',
          ),
        );
      }
    }

    // 2. Monthly deficit (expense exceeds income)
    if (latest.expenseIdr > latest.incomeIdr && latest.expenseIdr > 0) {
      final deficit = latest.expenseIdr - latest.incomeIdr;
      anomalies.add(
        CashflowAnomaly(
          type: CashflowAnomalyType.monthlyDeficit,
          severity: CashflowAnomalySeverity.warning,
          title: 'Defisit arus kas bulan ini',
          detail:
              'Pengeluaran lebih besar ${RupiahFormatter.format(deficit)} dibanding penerimaan ${latest.month.shortName}.',
        ),
      );
    }

    // 3. Unapproved large expense or expense missing receipt photo
    final flaggedExpenses = transactions
        .where(
          (tx) =>
              tx.type == TransactionType.expense &&
              !tx.isAccountTransfer &&
              tx.reversesTransactionId == null &&
              !reversedIds.contains(tx.id) &&
              (tx.isWaitingSecondApproval || !tx.hasReceiptPhoto),
        )
        .toList();
    if (flaggedExpenses.isNotEmpty) {
      final missingReceiptCount = flaggedExpenses
          .where((tx) => !tx.hasReceiptPhoto)
          .length;
      final waitingApprovalCount = flaggedExpenses
          .where((tx) => tx.isWaitingSecondApproval)
          .length;
      final parts = <String>[];
      if (missingReceiptCount > 0) {
        parts.add('$missingReceiptCount tanpa foto nota');
      }
      if (waitingApprovalCount > 0) {
        parts.add('$waitingApprovalCount menunggu persetujuan pengurus ke-2');
      }
      anomalies.add(
        CashflowAnomaly(
          type: CashflowAnomalyType.unapprovedOrNoReceiptExpense,
          severity: missingReceiptCount > 0
              ? CashflowAnomalySeverity.critical
              : CashflowAnomalySeverity.warning,
          title: 'Pengeluaran perlu pemeriksaan',
          detail: 'Ditemukan ${parts.join(' dan ')}.',
        ),
      );
    }

    // 4. Collection drop after day 10
    final currentMonthBills = bills
        .where((b) => b.month == currentMonth && b.status != BillStatus.exempt)
        .toList();
    if (nowWib.day >= 10 && currentMonthBills.isNotEmpty) {
      final paidCount = currentMonthBills
          .where((b) => b.status == BillStatus.paid)
          .length;
      final ratioPct = (paidCount * 100) ~/ currentMonthBills.length;
      if (ratioPct < 60) {
        anomalies.add(
          CashflowAnomaly(
            type: CashflowAnomalyType.collectionDrop,
            severity: CashflowAnomalySeverity.warning,
            title: 'Kolektibilitas iuran rendah ($ratioPct%)',
            detail:
                'Baru $paidCount dari ${currentMonthBills.length} tagihan lunas setelah tanggal 10 ${currentMonth.shortName}.',
          ),
        );
      }
    }

    return CashflowReport(
      points: points,
      anomalies: anomalies,
      currentBalanceIdr: currentBalanceIdr,
    );
  }
}

import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Why a receipt date looks wrong for the bills being paid.
enum ReceiptDateIssue {
  /// Dated after today (OCR misread or an edited screenshot).
  future,

  /// Dated long before the oldest bill was issued (likely an old receipt).
  tooOld,
}

/// Pure, side-effect-free checks on an OCR-read transfer receipt. They only
/// *warn* (resident) and *flag* (treasurer); they never block a submission,
/// because on-device OCR can misread.
abstract final class PaymentProofChecks {
  /// A receipt older than this before the oldest billed month is suspicious.
  static const Duration maxDaysBeforeBill = Duration(days: 60);

  static const Map<String, int> _monthNames = <String, int>{
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'mei': 5,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'agu': 8,
    'agt': 8,
    'aug': 8,
    'sep': 9,
    'okt': 10,
    'oct': 10,
    'nov': 11,
    'des': 12,
    'dec': 12,
  };

  /// Parses the OCR `dateText` formats produced by `BankOcrNormalizer`:
  /// `7 Des 2026`, `07/12/2026`, `07-12-26`, `2026-12-07`.
  static DateTime? parseReceiptDate(String? text) {
    final raw = text?.trim().toLowerCase();
    if (raw == null || raw.isEmpty) return null;

    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(raw);
    if (iso != null) {
      return _date(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
      );
    }

    final numeric = RegExp(
      r'^(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})$',
    ).firstMatch(raw);
    if (numeric != null) {
      var year = int.parse(numeric.group(3)!);
      if (year < 100) year += 2000;
      return _date(
        year,
        int.parse(numeric.group(2)!),
        int.parse(numeric.group(1)!),
      );
    }

    final named = RegExp(r'^(\d{1,2})\s+([a-z]+)\s+(\d{4})$').firstMatch(raw);
    if (named != null) {
      final name = named.group(2)!;
      final month = _monthNames[name.length >= 3 ? name.substring(0, 3) : name];
      if (month == null) return null;
      return _date(
        int.parse(named.group(3)!),
        month,
        int.parse(named.group(1)!),
      );
    }
    return null;
  }

  static DateTime? _date(int year, int month, int day) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final d = DateTime(year, month, day);
    // Reject overflow such as 31/02 rolling into March.
    if (d.month != month || d.day != day) return null;
    return d;
  }

  /// Checks a receipt date against today and the oldest billed month.
  static ReceiptDateIssue? checkReceiptDate({
    required DateTime? receiptDate,
    required DateTime now,
    required BillingMonth oldestBilledMonth,
  }) {
    if (receiptDate == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    if (receiptDate.isAfter(today)) return ReceiptDateIssue.future;
    final billStart = DateTime(oldestBilledMonth.year, oldestBilledMonth.month);
    if (receiptDate.isBefore(billStart.subtract(maxDaysBeforeBill))) {
      return ReceiptDateIssue.tooOld;
    }
    return null;
  }

  /// Last 4 digits shown in a masked account number (`···· 4821`).
  static String? lastFourDigits(BankAccount account) {
    final digits = account.accountNumberMasked.replaceAll(RegExp(r'\D'), '');
    return digits.length >= 4 ? digits.substring(digits.length - 4) : null;
  }

  /// Whether the receipt text names [account]: its last 4 digits (masked
  /// `****4821` or at the end of a full number of 8+ digits) or the full
  /// holder name.
  static bool receiptMentionsAccount(String ocrText, BankAccount account) {
    final last4 = lastFourDigits(account);
    if (last4 != null) {
      for (final m in RegExp(
        r'[*xX•·]{2,}[\s-]*(\d{4})(?!\d)',
      ).allMatches(ocrText)) {
        if (m.group(1) == last4) return true;
      }
      for (final m in RegExp(r'\d[\d\s-]{6,}\d').allMatches(ocrText)) {
        final digits = m.group(0)!.replaceAll(RegExp(r'\D'), '');
        if (digits.length >= 8 && digits.endsWith(last4)) return true;
      }
    }
    final holder = account.holderName.trim().toUpperCase();
    if (holder.length >= 5 && !holder.endsWith('.')) {
      final normalized = ocrText.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
      if (normalized.contains(holder)) return true;
    }
    return false;
  }

  /// The one *other* complex account the receipt seems to be sent to, when
  /// it does not mention [selected]. `null` when the receipt has no account
  /// info, mentions the selected account, or is ambiguous.
  static BankAccount? otherAccountOnReceipt({
    required String ocrText,
    required BankAccount selected,
    required List<BankAccount> accounts,
  }) {
    if (ocrText.trim().isEmpty) return null;
    if (receiptMentionsAccount(ocrText, selected)) return null;
    final others = accounts
        .where((a) => a.id != selected.id)
        .where((a) => receiptMentionsAccount(ocrText, a))
        .toList();
    return others.length == 1 ? others.first : null;
  }
}

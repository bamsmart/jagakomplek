import 'package:flutter/foundation.dart';

/// Deterministic integer Rupiah formatter & Indonesian bank OCR text parser.
///
/// All monetary calculations in Jaga Komplek use integer Rupiah (`int`)
/// to guarantee zero floating-point rounding drift.
final class RupiahFormatter {
  const RupiahFormatter._();

  /// Formats [amountIdr] with thousand dot separators (`10000` -> `Rp10.000`,
  /// or `Rp 10.000` when [withSpace] is `true`, and `−Rp10.000` for negatives).
  static String format(
    int amountIdr, {
    bool includePlusSign = false,
    bool withSpace = false,
  }) {
    final space = withSpace ? ' ' : '';
    if (amountIdr == 0) return 'Rp${space}0';
    final isNegative = amountIdr < 0;
    final grouped = _groupThousands(amountIdr.abs());
    if (isNegative) return '−Rp$space$grouped';
    if (includePlusSign) return '+Rp$space$grouped';
    return 'Rp$space$grouped';
  }

  /// Formats [amountIdr] with thousand dot separators without `Rp` prefix:
  /// e.g. `10000` -> `10.000`, `1250000` -> `1.250.000`, `0` -> `0`.
  static String formatDigits(int amountIdr) {
    if (amountIdr == 0) return '0';
    final grouped = _groupThousands(amountIdr.abs());
    return amountIdr < 0 ? '−$grouped' : grouped;
  }

  static String _groupThousands(int absAmount) {
    final digits = absAmount.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      final remaining = digits.length - i;
      if (i > 0 && remaining % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  /// Parses formatted Rupiah digit strings (`"10.000"`, `"Rp10.000"`, `"Rp 150.000,00"`) into [int?].
  /// Strips trailing 1-2 decimal digits (`,00` / `.00`) and rejects negative or
  /// abbreviated strings (`"-50.000"`, `"1,5 jt"`).
  static int? tryParseDigits(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.contains('-')) return null;
    // Reject unexpected letters (e.g. "1,5jt") other than currency prefix Rp/IDR.
    final withoutCurrency = trimmed.replaceAll(
      RegExp(r'\b(?:rp\.?|idr)(?=\b|\d|\s)', caseSensitive: false),
      '',
    );
    if (RegExp(r'[A-Za-z]').hasMatch(withoutCurrency)) return null;
    final withoutDecimals = withoutCurrency.replaceFirst(
      RegExp(r'[.,]\d{1,2}$'),
      '',
    );
    final digitsOnly = withoutDecimals.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) return null;
    return int.tryParse(digitsOnly);
  }

  /// Parses formatted Rupiah digit strings (`"10.000"`) into [int], defaulting to `0`.
  static int parseDigits(String raw) => tryParseDigits(raw) ?? 0;

  /// Compact display matching design cards: `7,2 jt`, `10 jt`, `400 rb`.
  static String formatCompact(int amountIdr) {
    final abs = amountIdr.abs();
    final prefix = amountIdr < 0 ? '−' : '';
    if (abs >= 1000000) {
      final millions = abs / 1000000.0;
      var formatted = millions.toStringAsFixed(2).replaceAll('.', ',');
      formatted = formatted
          .replaceFirst(RegExp(r'0+$'), '')
          .replaceFirst(RegExp(r',$'), '');
      return '$prefix$formatted jt';
    }
    if (abs >= 1000) {
      final thousands = (abs / 1000).round();
      if (thousands >= 1000) {
        final millions = abs / 1000000.0;
        var formatted = millions.toStringAsFixed(2).replaceAll('.', ',');
        formatted = formatted
            .replaceFirst(RegExp(r'0+$'), '')
            .replaceFirst(RegExp(r',$'), '');
        return '$prefix$formatted jt';
      }
      return '$prefix$thousands rb';
    }
    return '$prefix$abs';
  }

  /// Computes transfer nominal with 3-digit unique house code:
  /// e.g. `200000 + 12 = 200012` (`Rp200.012`).
  static int withUniqueCode(int subtotalIdr, int houseUniqueCode) {
    if (subtotalIdr < 0 || houseUniqueCode < 0 || houseUniqueCode > 999) {
      throw ArgumentError.value(
        houseUniqueCode,
        'houseUniqueCode',
        'Kode unik rumah harus di antara 0–999',
      );
    }
    return subtotalIdr + houseUniqueCode;
  }

  /// Parses Indonesian or international bank transfer nominal strings into integer Rupiah.
  /// Handles `"Rp 200.012,00"`, `"Rp. 200.012"`, `"IDR 200,012.00"`, `"Rp200.012"`, `"200012"`.
  static int? parseBankAmount(String raw) {
    var cleaned = raw.trim();
    if (cleaned.isEmpty) return null;

    // Strip currency prefix (`Rp`, `Rp.`, `IDR`) & whitespace
    cleaned = cleaned.replaceAll(
      RegExp(r'(rp\.?|idr|\s)', caseSensitive: false),
      '',
    );
    if (cleaned.isEmpty) return null;

    // Detect decimal suffix `,00` or `.00` at the end
    final decimalMatch = RegExp(r'[.,](\d{2})$').firstMatch(cleaned);
    if (decimalMatch != null) {
      cleaned = cleaned.substring(0, decimalMatch.start);
    }

    // Remove remaining thousand separators
    cleaned = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleaned.isEmpty) return null;
    return int.tryParse(cleaned);
  }
}

enum OcrTransferStatus { succeeded, inProgress, failed, unknown }

@immutable
class ParsedOcrTransfer {
  const ParsedOcrTransfer({
    required this.amountIdr,
    required this.referenceNumber,
    required this.dateText,
    required this.status,
  });

  final int? amountIdr;
  final String? referenceNumber;
  final String? dateText;
  final OcrTransferStatus status;
}

/// Pure text normalizer for on-device ML Kit OCR output across Indonesian banks
/// (BCA, Mandiri, BRI, BNI, BSI, Flip, DANA, GoPay, OVO, ShopeePay, QRIS).
final class BankOcrNormalizer {
  const BankOcrNormalizer._();

  static final RegExp _currencyAmountPattern = RegExp(
    r'(?:rp\.?|idr)\s*[0-9][0-9.,]*',
    caseSensitive: false,
  );

  static final RegExp _priorityAmountContext = RegExp(
    r'(?:total(?:\s+bayar|\s+transfer|\s+transaksi)?|nominal(?:\s+transfer)?|jumlah(?:\s+transfer)?)[:\s\n]*(?:rp\.?|idr)?\s*([0-9][0-9.,]{3,})',
    caseSensitive: false,
  );

  /// Fees and balances: never the transferred amount while another exists.
  static final RegExp _feeOrBalance = RegExp(
    r'biaya|admin|saldo',
    caseSensitive: false,
  );

  /// Savings, promo and limit slogans printed near the real amount, such as
  /// Flip's "Singkat, padat, hemat / Rp6.500".
  static final RegExp _promo = RegExp(
    r'hemat|cashback|promo|diskon|potongan|voucher|kupon|bonus|hadiah|\bpoin\b|\blimit\b',
    caseSensitive: false,
  );

  static final RegExp _successHeadline = RegExp(
    r'berhasil|sukses|success|completed|transaksi selesai',
    caseSensitive: false,
  );

  /// "berhasil diproses" means done, unlike a bare "diproses".
  static final RegExp _processedSuccessfully = RegExp(
    r'(?:berhasil|sukses)\s+diproses',
  );

  /// Picks the transferred amount from `Rp`/`IDR` lines when the receipt has
  /// no labeled total.
  ///
  /// Fee, balance and promo amounts are set aside, including an amount whose
  /// label sits on the line above. From the rest, the first amount on the
  /// receipt competes with the first one below the success headline and the
  /// larger wins: that skips an unknown slogan above the headline without
  /// picking a stray fee below it.
  static int? _pickCurrencyAmount(String ocrRawText) {
    final lines = <String>[
      for (final line in ocrRawText.split(RegExp(r'\r?\n')))
        if (line.trim().isNotEmpty) line,
    ];
    bool hasAmount(int i) =>
        i >= 0 && i < lines.length && _currencyAmountPattern.hasMatch(lines[i]);

    int? first;
    int? firstAfterSuccess;
    int? labeledAbove;
    int? secondary;
    var seenSuccess = false;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_successHeadline.hasMatch(line)) seenSuccess = true;
      final isSecondary = _feeOrBalance.hasMatch(line) || _promo.hasMatch(line);
      final hasSecondaryLabelAbove =
          i > 0 &&
          !hasAmount(i - 1) &&
          (_feeOrBalance.hasMatch(lines[i - 1]) ||
              _promo.hasMatch(lines[i - 1]));
      // With several amounts stacked under the label it is unclear which one
      // it describes, so only a lone amount is set aside.
      final isStacked = hasAmount(i + 1);
      final isLabeledAbove = hasSecondaryLabelAbove && !isStacked;
      final stackedBelow = hasSecondaryLabelAbove && isStacked
          ? RupiahFormatter.parseBankAmount(
                  _currencyAmountPattern.firstMatch(lines[i + 1])!.group(0)!,
                ) ??
                0
          : 0;

      for (final match in _currencyAmountPattern.allMatches(line)) {
        var amount = RupiahFormatter.parseBankAmount(match.group(0)!);
        if (amount == null) continue;
        // The fee is the smaller of the two, whichever order they come in.
        if (stackedBelow > amount) amount = stackedBelow;
        if (amount < 1000) continue;
        if (isSecondary) {
          secondary ??= amount;
        } else if (isLabeledAbove) {
          labeledAbove ??= amount;
        } else {
          first ??= amount;
          if (seenSuccess) firstAfterSuccess ??= amount;
        }
      }
    }

    if (first != null && firstAfterSuccess != null) {
      return firstAfterSuccess > first ? firstAfterSuccess : first;
    }
    return first ?? labeledAbove ?? secondary;
  }

  static ParsedOcrTransfer parse(String ocrRawText) {
    final lower = ocrRawText.toLowerCase().replaceAll(
      _processedSuccessfully,
      'berhasil',
    );

    final status = switch (lower) {
      final s
          when s.contains('tidak berhasil') ||
              s.contains('belum berhasil') ||
              s.contains('gagal') ||
              s.contains('dibatalkan') ||
              s.contains('failed') =>
        OcrTransferStatus.failed,
      final s
          when s.contains('dalam proses') ||
              s.contains('diproses') ||
              s.contains('terjadwal') ||
              s.contains('pending') =>
        OcrTransferStatus.inProgress,
      final s
          when s.contains('berhasil') ||
              s.contains('sukses') ||
              s.contains('transaksi selesai') ||
              s.contains('success') ||
              s.contains('completed') ||
              s.contains('lunas') =>
        OcrTransferStatus.succeeded,
      _ => OcrTransferStatus.unknown,
    };

    int? parsedAmount;

    // 1. Prefer explicitly labeled transfer total/nominal amounts over admin fees or balance lines.
    for (final match in _priorityAmountContext.allMatches(ocrRawText)) {
      final candidate = RupiahFormatter.parseBankAmount(match.group(1)!);
      if (candidate != null && candidate >= 1000) {
        parsedAmount = candidate;
        break;
      }
    }

    // 2. Otherwise pick from the Rp/IDR lines.
    parsedAmount ??= _pickCurrencyAmount(ocrRawText);

    final refMatch = RegExp(
      r'(?:no\.?[ \t]*referensi|nomor[ \t]*referensi|referensi|id[ \t]*transaksi|no\.?[ \t]*ref|ref\.?)[ \t:#-]*(?:\r?\n[ \t]*)?([A-Z0-9-]{5,28})',
      caseSensitive: false,
    ).firstMatch(ocrRawText);
    final rawRef = refMatch?.group(1);
    final digitCount = rawRef == null
        ? 0
        : RegExp(r'\d').allMatches(rawRef).length;
    final referenceNumber = digitCount >= 4 ? rawRef : null;

    final dateMatch = RegExp(
      r'\b(?:\d{1,2}\s+(?:Jan|Feb|Mar|Apr|Mei|May|Jun|Jul|Agu|Aug|Sep|Okt|Oct|Nov|Des|Dec)[a-z]*\s+\d{4}|\d{1,2}[/-]\d{1,2}[/-]\d{2,4}|\d{4}-\d{2}-\d{2})\b',
      caseSensitive: false,
    ).firstMatch(ocrRawText);

    return ParsedOcrTransfer(
      amountIdr: parsedAmount,
      referenceNumber: referenceNumber,
      dateText: dateMatch?.group(0),
      status: status,
    );
  }
}

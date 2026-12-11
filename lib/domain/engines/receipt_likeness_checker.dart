import 'package:jaga_komplek/domain/engines/payment_proof_checks.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

enum ReceiptVerdict {
  /// Confirmed or highly likely to be a transfer receipt/screenshot (score >= 50).
  likelyReceipt,

  /// Inconclusive / missing details (score 25..49). User can confirm and submit.
  unknown,

  /// Likely not a receipt / selfie / random text (score < 25 or text < 15 chars).
  notReceipt;

  String get label => switch (this) {
    ReceiptVerdict.likelyReceipt => 'Bukti Transfer Sesuai',
    ReceiptVerdict.unknown => 'Perlu Konfirmasi',
    ReceiptVerdict.notReceipt => 'Bukan Bukti Transfer',
  };
}

class ReceiptLikenessResult {
  const ReceiptLikenessResult({
    required this.score,
    required this.verdict,
    required this.reasons,
  });

  final int score;
  final ReceiptVerdict verdict;
  final List<String> reasons;

  bool get isRejected => verdict == ReceiptVerdict.notReceipt;
  bool get needsConfirmation => verdict == ReceiptVerdict.unknown;
}

abstract final class ReceiptLikenessChecker {
  static ReceiptLikenessResult check({
    required String? ocrText,
    required int expectedAmountIdr,
    required List<BankAccount> complexAccounts,
    BankAccount? selectedAccount,
  }) {
    final raw = ocrText?.trim() ?? '';
    final reasons = <String>[];
    int score = 0;

    if (raw.length < 15) {
      return const ReceiptLikenessResult(
        score: 0,
        verdict: ReceiptVerdict.notReceipt,
        reasons: <String>['Teks pada foto tidak terbaca sebagai bukti transfer.'],
      );
    }

    final lower = raw.toLowerCase();

    // 1. Transfer keywords (+35 pts max)
    final transferKeywords = <String>[
      'transfer',
      'berhasil',
      'sukses',
      'successful',
      'rekening',
      'tujuan',
      'penerima',
      'no. ref',
      'referensi',
      'id transaksi',
      'm-banking',
      'bi-fast',
      'qris',
      'pembayaran',
      'transaksi',
      'struk',
      'nominal',
      'sumber dana',
      'no. resi',
      'jenis transaksi',
    ];

    int keywordCount = 0;
    for (final kw in transferKeywords) {
      if (lower.contains(kw)) {
        keywordCount++;
      }
    }
    if (keywordCount >= 3) {
      score += 35;
      reasons.add('Ditemukan $keywordCount kata kunci transaksi.');
    } else if (keywordCount >= 1) {
      score += 20;
      reasons.add('Ditemukan kata kunci transaksi ($keywordCount).');
    } else {
      reasons.add('Tidak ditemukan kata kunci bukti transfer.');
    }

    // 2. Bank mention (+20 pts)
    final bankNames = <String>[
      'bca',
      'bri',
      'bni',
      'mandiri',
      'bsi',
      'btn',
      'cimb',
      'danamon',
      'permata',
      'maybank',
      'ocbc',
      'panin',
      'jago',
      'seabank',
      'blu',
      'dana',
      'ovo',
      'gopay',
      'shopeepay',
      'linkaja',
      'qris',
    ];
    bool foundBank = false;
    for (final b in bankNames) {
      if (lower.contains(b)) {
        foundBank = true;
        break;
      }
    }
    if (foundBank) {
      score += 20;
      reasons.add('Ditemukan nama bank / e-wallet.');
    } else {
      reasons.add('Tidak ada nama bank / e-wallet.');
    }

    // 3. Amount match or Rupiah format (+25 pts)
    final expectedStr = expectedAmountIdr.toString();
    final hasExactAmount = lower.contains(expectedStr);
    final hasRupiahPattern = RegExp(r'(rp|idr)\s*[\d.,]+').hasMatch(lower) ||
        RegExp(r'\d{2,3}[.,]\d{3}').hasMatch(lower);

    if (hasExactAmount) {
      score += 25;
      reasons.add('Nominal tagihan sesuai.');
    } else if (hasRupiahPattern) {
      score += 15;
      reasons.add('Ditemukan format nominal Rupiah.');
    } else {
      reasons.add('Nominal tidak ditemukan pada foto.');
    }

    // 4. Date match (+10 pts)
    final date = PaymentProofChecks.parseReceiptDate(raw);
    if (date != null) {
      score += 10;
      reasons.add('Ditemukan tanggal transaksi.');
    }

    // 5. Complex account match (+10 pts)
    if (selectedAccount != null &&
        PaymentProofChecks.receiptMentionsAccount(raw, selectedAccount)) {
      score += 10;
      reasons.add('Nomor rekening / pemilik rekening komplek cocok.');
    } else {
      for (final acc in complexAccounts) {
        if (PaymentProofChecks.receiptMentionsAccount(raw, acc)) {
          score += 10;
          reasons.add('Rekening komplek (${acc.bankName}) tercantum.');
          break;
        }
      }
    }

    final ReceiptVerdict verdict = switch (score) {
      >= 50 => ReceiptVerdict.likelyReceipt,
      >= 25 => ReceiptVerdict.unknown,
      _ => ReceiptVerdict.notReceipt,
    };

    return ReceiptLikenessResult(
      score: score,
      verdict: verdict,
      reasons: reasons,
    );
  }
}

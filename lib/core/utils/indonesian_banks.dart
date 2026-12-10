import 'package:flutter/services.dart';

/// Names of banks in Indonesia, offered as suggestions while typing the bank
/// of a transfer account. Typing a bank that is not listed is still allowed.
abstract final class IndonesianBanks {
  /// Canonical name and the patterns people commonly type for it. A pattern
  /// is matched against the input in lower case with "bank", "pt", "tbk",
  /// dots and extra spaces removed.
  static final List<(String, RegExp)> _banks = <(String, RegExp)>[
    ('BCA', RegExp(r'^(bca|central asia)$')),
    ('BCA Syariah', RegExp(r'^(bca ?syariah|bcas)$')),
    ('BRI', RegExp(r'^(bri|rakyat indonesia)$')),
    ('BNI', RegExp(r'^(bni|negara indonesia|bni ?46)$')),
    ('Mandiri', RegExp(r'^(mandiri|bmri)$')),
    ('BSI (Bank Syariah Indonesia)', RegExp(r'^(bsi|syariah indonesia)$')),
    ('BTN', RegExp(r'^(btn|tabungan negara)$')),
    ('CIMB Niaga', RegExp(r'^(cimb|cimb ?niaga|niaga)$')),
    ('Danamon', RegExp(r'^danamon$')),
    ('Permata', RegExp(r'^(permata|permatabank)$')),
    ('Maybank', RegExp(r'^(maybank|bii|maybank indonesia)$')),
    ('OCBC', RegExp(r'^(ocbc|ocbc ?nisp|nisp)$')),
    ('Panin', RegExp(r'^(panin|panin ?bank)$')),
    ('BTPN', RegExp(r'^btpn$')),
    ('Jenius', RegExp(r'^jenius$')),
    ('Bank Jago', RegExp(r'^jago$')),
    ('SeaBank', RegExp(r'^(sea ?bank)$')),
    ('blu by BCA Digital', RegExp(r'^(blu|bca ?digital)$')),
    ('Allo Bank', RegExp(r'^allo$')),
    ('Bank Neo Commerce', RegExp(r'^(neo|neo ?commerce|bnc)$')),
    ('Line Bank', RegExp(r'^(line|line ?bank)$')),
    ('Krom', RegExp(r'^krom$')),
    ('Superbank', RegExp(r'^super ?bank$')),
    ('Bank Mega', RegExp(r'^mega$')),
    ('Bank Sinarmas', RegExp(r'^sinarmas$')),
    ('Bukopin (KB Bank)', RegExp(r'^(bukopin|kb ?bukopin|kb ?bank)$')),
    ('Muamalat', RegExp(r'^muamalat$')),
    ('Bank DKI', RegExp(r'^dki$')),
    ('bank bjb', RegExp(r'^(bjb|jabar|jabar banten)$')),
    ('Bank Jateng', RegExp(r'^jateng$')),
    ('Bank Jatim', RegExp(r'^jatim$')),
    ('BPD DIY', RegExp(r'^(bpd ?diy|diy|jogja)$')),
    ('Bank Sumut', RegExp(r'^sumut$')),
    ('Bank Nagari', RegExp(r'^nagari$')),
    ('Bank Kalbar', RegExp(r'^kalbar$')),
    ('Bank Kaltimtara', RegExp(r'^(kaltimtara|kaltim)$')),
    ('Bank Sulselbar', RegExp(r'^sulselbar$')),
    ('Bank BPD Bali', RegExp(r'^(bpd ?bali|bali)$')),
    ('Bank NTB Syariah', RegExp(r'^(ntb|ntb ?syariah)$')),
    ('Bank Papua', RegExp(r'^papua$')),
    ('Bank Aceh Syariah', RegExp(r'^(aceh|aceh ?syariah)$')),
    ('Bank Riau Kepri Syariah', RegExp(r'^(riau|riau ?kepri|brk)$')),
    ('Bank Sumsel Babel', RegExp(r'^(sumsel|sumsel ?babel)$')),
    ('Bank Lampung', RegExp(r'^lampung$')),
    ('Bank Banten', RegExp(r'^banten$')),
    ('UOB Indonesia', RegExp(r'^uob$')),
    ('HSBC', RegExp(r'^hsbc$')),
    ('Citibank', RegExp(r'^(citi|citibank)$')),
    ('Commonwealth', RegExp(r'^commonwealth$')),
    ('Bank Artha Graha', RegExp(r'^artha ?graha$')),
    ('Bank Mayapada', RegExp(r'^mayapada$')),
    ('Bank Raya', RegExp(r'^raya$')),
  ];

  /// Every canonical name, in the order shown when nothing is typed yet.
  static List<String> get names =>
      List<String>.unmodifiable(_banks.map((b) => b.$1));

  static String _simplify(String input) => input
      .toLowerCase()
      .replaceAll(RegExp(r'[.,()]'), ' ')
      .replaceAll(RegExp(r'\b(pt|tbk|persero|bank)\b'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// The standard name for [input] when it is a known bank ("bank bca",
  /// "Bank Central Asia", "bca" all become "BCA"); otherwise the input as
  /// typed, trimmed, so an unlisted bank can still be saved.
  static String canonicalName(String input) {
    final typed = input.trim().replaceAll(RegExp(r'\s+'), ' ');
    final simple = _simplify(typed);
    if (simple.isEmpty) return typed;
    for (final (name, pattern) in _banks) {
      if (pattern.hasMatch(simple) || _simplify(name) == simple) return name;
    }
    return typed;
  }

  /// Up to [limit] suggestions for what has been typed so far.
  static List<String> suggestionsFor(String input, {int limit = 8}) {
    final simple = _simplify(input);
    if (simple.isEmpty) return names.take(limit).toList();
    final starts = <String>[];
    final contains = <String>[];
    for (final (name, pattern) in _banks) {
      final n = _simplify(name);
      if (pattern.hasMatch(simple) || n.startsWith(simple)) {
        starts.add(name);
      } else if (n.contains(simple) ||
          pattern.pattern.toLowerCase().contains(simple)) {
        contains.add(name);
      }
    }
    return <String>[...starts, ...contains].take(limit).toList();
  }
}

/// Account numbers shown in groups of four separated by dots
/// ("1234.5678.90"), so they are easy to read back and compare. Only the
/// digits are saved.
abstract final class BankAccountNumber {
  static String digitsOf(String input) => input.replaceAll(RegExp(r'\D'), '');

  /// Groups a full account number; masked values ("****1234") stay as is.
  static String display(String value) {
    final v = value.trim();
    if (v.isEmpty || !RegExp(r'^[0-9 .\-]+$').hasMatch(v)) return v;
    final digits = digitsOf(v);
    final out = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && i % 4 == 0) out.write('.');
      out.write(digits[i]);
    }
    return out.toString();
  }
}

/// Types the account number with a dot after every four digits, at most
/// [maxDigits] digits.
class BankAccountNumberInputFormatter extends TextInputFormatter {
  const BankAccountNumberInputFormatter({this.maxDigits = 20});

  final int maxDigits;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = BankAccountNumber.digitsOf(newValue.text);
    if (digits.length > maxDigits) digits = digits.substring(0, maxDigits);
    // Keep the cursor after the same number of digits it was after.
    final cursor = newValue.selection.baseOffset.clamp(0, newValue.text.length);
    final digitsBeforeCursor = BankAccountNumber.digitsOf(
      newValue.text.substring(0, cursor),
    ).length.clamp(0, digits.length);
    final formatted = BankAccountNumber.display(digits);
    var offset = 0;
    var seen = 0;
    while (offset < formatted.length && seen < digitsBeforeCursor) {
      if (formatted[offset] != '.') seen++;
      offset++;
    }
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

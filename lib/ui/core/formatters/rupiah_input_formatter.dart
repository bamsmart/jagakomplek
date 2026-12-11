import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';

/// Formats integer Rupiah text fields live with `.` thousand separators
/// (e.g. `10000` -> `10.000`, `1250000` -> `1.250.000`) while preserving
/// the cursor position across insertions, deletions, and pasted strings.
class RupiahInputFormatter extends TextInputFormatter {
  const RupiahInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final rawText = newValue.text;
    if (rawText.contains('-')) {
      return oldValue;
    }
    var sanitizedText = rawText.replaceFirst(RegExp(r',\d{1,2}$'), '');
    final isPasteOrMultiDotDecimal =
        (rawText.length - oldValue.text.length).abs() > 1 ||
        RegExp(r'\.\d{3}\.\d{1,2}$').hasMatch(rawText);
    if (isPasteOrMultiDotDecimal) {
      sanitizedText = sanitizedText.replaceFirst(RegExp(r'\.\d{1,2}$'), '');
    }
    final rawDigits = sanitizedText.replaceAll(RegExp(r'[^0-9]'), '');
    if (rawDigits.isEmpty) {
      return const TextEditingValue();
    }

    // Tolak ketikan/tempelan yang melewati 12 digit (Rp999 miliar) supaya
    // nominal tidak meluap dan salah ketik "000" berlebih langsung terlihat.
    final significant = rawDigits.replaceFirst(RegExp(r'^0+'), '');
    if (significant.length > AppTextLimits.rupiahDigits) {
      return oldValue;
    }
    final parsed = int.tryParse(rawDigits);
    if (parsed == null) {
      return oldValue;
    }

    final formatted = RupiahFormatter.formatDigits(parsed);
    final normalizedDigits = parsed.toString();
    final leadingZerosStripped = rawDigits.length - normalizedDigits.length;

    final rawCursor = newValue.selection.extentOffset.clamp(0, rawText.length);
    final digitsBeforeRawCursor = rawText
        .substring(0, rawCursor)
        .replaceAll(RegExp(r'[^0-9]'), '')
        .length;
    final targetDigitIndex = (digitsBeforeRawCursor - leadingZerosStripped)
        .clamp(0, normalizedDigits.length);

    var digitsSeen = 0;
    var formattedOffset = 0;
    while (formattedOffset < formatted.length &&
        digitsSeen < targetDigitIndex) {
      if (RegExp(r'[0-9]').hasMatch(formatted[formattedOffset])) {
        digitsSeen++;
      }
      formattedOffset++;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formattedOffset),
    );
  }
}

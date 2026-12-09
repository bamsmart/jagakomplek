import 'package:flutter/services.dart';

/// Formats Indonesian vehicle license plates live as `B 1026 EZP`
/// (1–2 prefix letters, 1–4 digits, 1–3 suffix letters, uppercase).
class PlateNumberInputFormatter extends TextInputFormatter {
  const PlateNumberInputFormatter();

  static String format(String raw) {
    final cleaned = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (cleaned.isEmpty) return '';

    final prefix = StringBuffer();
    final digits = StringBuffer();
    final suffix = StringBuffer();

    var stage = 0; // 0: prefix letters, 1: digits, 2: suffix letters
    for (var i = 0; i < cleaned.length; i++) {
      final ch = cleaned[i];
      final isLetter = ch.codeUnitAt(0) >= 65 && ch.codeUnitAt(0) <= 90;
      final isDigit = ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57;

      if (stage == 0) {
        if (isLetter && prefix.length < 2) {
          prefix.write(ch);
        } else if (isDigit && prefix.isNotEmpty) {
          stage = 1;
          digits.write(ch);
        }
      } else if (stage == 1) {
        if (isDigit && digits.length < 4) {
          digits.write(ch);
        } else if (isLetter && digits.isNotEmpty) {
          stage = 2;
          suffix.write(ch);
        }
      } else {
        if (isLetter && suffix.length < 3) {
          suffix.write(ch);
        }
      }
    }

    final parts = <String>[
      if (prefix.isNotEmpty) prefix.toString(),
      if (digits.isNotEmpty) digits.toString(),
      if (suffix.isNotEmpty) suffix.toString(),
    ];
    return parts.join(' ');
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final formatted = format(newValue.text);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

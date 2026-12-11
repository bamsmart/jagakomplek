import 'package:flutter/services.dart';

/// Formats Indonesian mobile/phone numbers live with hyphens every 4 digits
/// (e.g. `081288998737` -> `0812-8899-8737`, `+62 812 8899 8737` -> `0812-8899-8737`)
/// while preserving cursor position during typing, deletion, and paste.
class PhoneInputFormatter extends TextInputFormatter {
  const PhoneInputFormatter();

  static const int _maxDigits = 14;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final rawText = newValue.text;
    final trimmedStart = rawText.trimLeft();
    if (trimmedStart.isEmpty) {
      return const TextEditingValue();
    }

    // Allow users who start typing `+`, `+6`, or `+62` before the subscriber
    // digits arrive so international prefix entry feels natural.
    final compact = rawText.replaceAll(RegExp(r'[\s\-().]'), '');
    if (compact == '+' || compact == '+6' || compact == '+62') {
      return TextEditingValue(
        text: compact,
        selection: TextSelection.collapsed(offset: compact.length),
      );
    }

    final rawCursor = newValue.selection.extentOffset.clamp(0, rawText.length);
    final digitsOnly = rawText.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) {
      return const TextEditingValue();
    }

    var digitsBeforeCursor = rawText
        .substring(0, rawCursor)
        .replaceAll(RegExp(r'[^0-9]'), '')
        .length;

    var normalized = digitsOnly;
    final hadIntlPrefix =
        compact.startsWith('+62') ||
        (compact.startsWith('62') && digitsOnly.length >= 10);
    if (hadIntlPrefix && normalized.startsWith('62') && normalized.length > 2) {
      if (normalized.startsWith('620')) {
        normalized = normalized.substring(2);
        if (digitsBeforeCursor >= 2) {
          digitsBeforeCursor -= 2;
        } else {
          digitsBeforeCursor = 0;
        }
      } else {
        normalized = '0${normalized.substring(2)}';
        if (digitsBeforeCursor >= 2) {
          digitsBeforeCursor -= 1;
        } else if (digitsBeforeCursor == 1) {
          digitsBeforeCursor = 1;
        }
      }
    }

    if (normalized.length > _maxDigits) {
      normalized = normalized.substring(0, _maxDigits);
    }

    final buffer = StringBuffer();
    for (var i = 0; i < normalized.length; i++) {
      if (i > 0 && i % 4 == 0) {
        buffer.write('-');
      }
      buffer.write(normalized[i]);
    }
    final formatted = buffer.toString();

    final targetDigits = digitsBeforeCursor.clamp(0, normalized.length);
    var seen = 0;
    var offset = 0;
    while (offset < formatted.length && seen < targetDigits) {
      if (formatted.codeUnitAt(offset) >= 48 &&
          formatted.codeUnitAt(offset) <= 57) {
        seen++;
      }
      offset++;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

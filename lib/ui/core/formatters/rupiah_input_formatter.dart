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
    newValue = _deleteDigitAcrossSeparator(oldValue, newValue);
    final rawText = newValue.text;
    if (rawText.contains('-')) {
      return oldValue;
    }
    var sanitizedText = rawText.replaceFirst(RegExp(r',\d{1,2}$'), '');
    // Hitung huruf yang benar-benar diketik/ditempel, bukan selisih panjang:
    // memilih "000" lalu mengetik "5" bukan tempelan, jadi angka 5 tidak
    // boleh ikut terbuang sebagai "desimal".
    final oldSelection = oldValue.selection;
    final replacedLength = oldSelection.isValid
        ? (oldSelection.end - oldSelection.start).clamp(0, oldValue.text.length)
        : 0;
    final insertedLength =
        rawText.length - (oldValue.text.length - replacedLength);
    final isPasteOrMultiDotDecimal =
        insertedLength > 1 || RegExp(r'\.\d{3}\.\d{1,2}$').hasMatch(rawText);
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

  /// Menghapus satu titik pemisah ribuan saja tidak mengubah angka, jadi
  /// tombol hapus terasa tidak bekerja. Kalau yang terhapus hanya titik,
  /// hapus juga digit di sebelahnya: di depan titik untuk Backspace, di
  /// belakang titik untuk Delete.
  static TextEditingValue _deleteDigitAcrossSeparator(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final oldText = oldValue.text;
    final newText = newValue.text;
    if (oldText.length - newText.length != 1 ||
        !newValue.selection.isCollapsed ||
        !oldValue.selection.isCollapsed) {
      return newValue;
    }
    final at = newValue.selection.extentOffset;
    if (at < 0 ||
        at >= oldText.length ||
        oldText[at] != '.' ||
        oldText.substring(0, at) + oldText.substring(at + 1) != newText) {
      return newValue;
    }
    final isBackspace = oldValue.selection.extentOffset == at + 1;
    final digit = RegExp(r'[0-9]');
    if (isBackspace) {
      var i = at - 1;
      while (i >= 0 && !digit.hasMatch(newText[i])) {
        i--;
      }
      if (i < 0) return newValue;
      return TextEditingValue(
        text: newText.substring(0, i) + newText.substring(i + 1),
        selection: TextSelection.collapsed(offset: i),
      );
    }
    var i = at;
    while (i < newText.length && !digit.hasMatch(newText[i])) {
      i++;
    }
    if (i >= newText.length) return newValue;
    return TextEditingValue(
      text: newText.substring(0, i) + newText.substring(i + 1),
      selection: TextSelection.collapsed(offset: at),
    );
  }
}

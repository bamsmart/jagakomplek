import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';

/// Centralized, deterministic Indonesian form & domain validators for Jaga Komplek.
///
/// Each `validate*` method returns `null` when valid, or an actionable Indonesian
/// error message suitable for `TextFormField.validator` and repository guards.
final class AppInputValidators {
  const AppInputValidators._();

  static final RegExp _emailRegex = RegExp(
    r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)*\.[a-zA-Z]{2,}$',
  );

  static final RegExp _indonesianPlateRegex = RegExp(
    r'^[A-Z]{1,2}\d{1,4}[A-Z]{0,3}$',
  );

  static final RegExp _sixDigitPinRegex = RegExp(r'^\d{6}$');

  /// Normalizes Indonesian phone input (`+62 812-3456-7890` -> `081234567890`).
  static String normalizeIndonesianPhone(String raw) {
    final compact = raw.trim().replaceAll(RegExp(r'[\s\-().]'), '');
    if (compact.startsWith('+62')) {
      return '0${compact.substring(3)}';
    }
    if (compact.startsWith('62') && compact.length >= 10) {
      return '0${compact.substring(2)}';
    }
    return compact;
  }

  /// Validates Indonesian mobile/landline phone numbers:
  /// accepts `08...`, `+628...`, `628...`, or `02x...`–`09x...` with 10–14 digits.
  static String? validateIndonesianPhone(
    String? raw, {
    String fieldName = 'Nomor telepon',
    bool required = true,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? '$fieldName wajib diisi.' : null;
    }

    if (RegExp(r'[^0-9+\s\-().]').hasMatch(trimmed)) {
      return '$fieldName hanya boleh berisi angka, spasi, +, atau tanda hubung.';
    }

    final normalized = normalizeIndonesianPhone(trimmed);
    if (!RegExp(r'^0[2-9]\d{8,12}$').hasMatch(normalized)) {
      return 'Format $fieldName tidak valid (gunakan 08... atau +628..., 10–14 digit).';
    }
    return null;
  }

  /// Validates standard email format (e.g. `nama@email.com`).
  static String? validateEmail(
    String? raw, {
    String fieldName = 'Email',
    bool required = false,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? '$fieldName wajib diisi.' : null;
    }
    if (trimmed.contains('..') || !_emailRegex.hasMatch(trimmed)) {
      return 'Format $fieldName tidak valid (contoh: nama@email.com).';
    }
    return null;
  }

  /// Validates a person's full name (minimum [minLength] chars, must contain letters).
  static String? validateFullName(
    String? raw, {
    String fieldName = 'Nama lengkap',
    int minLength = 3,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return '$fieldName wajib diisi.';
    }
    if (trimmed.length < minLength) {
      return '$fieldName minimal $minLength karakter.';
    }
    if (!RegExp(r'[a-zA-Z]').hasMatch(trimmed)) {
      return '$fieldName harus mengandung huruf.';
    }
    return null;
  }

  /// Validates Indonesian vehicle registration plate (`B 1234 ABC`, `AB 99 CD`).
  static String? validateLicensePlate(String? raw) {
    final normalized = (raw ?? '').toUpperCase().replaceAll(
      RegExp(r'[^A-Z0-9]'),
      '',
    );
    if (normalized.isEmpty) {
      return 'Nomor polisi wajib diisi.';
    }
    if (!_indonesianPlateRegex.hasMatch(normalized)) {
      return 'Format nomor polisi tidak valid (contoh: B 1234 ABC).';
    }
    return null;
  }

  /// Validates exact 6-digit numeric PIN.
  static String? validatePin(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'PIN 6 digit wajib diisi.';
    }
    if (!_sixDigitPinRegex.hasMatch(trimmed)) {
      return 'PIN harus 6 digit angka.';
    }
    return null;
  }

  /// Validates integer Rupiah amounts (supports `10.000`, `Rp 10.000`, `10000`).
  static String? validateRupiahAmount(
    String? raw, {
    String fieldName = 'Nominal',
    int minIdr = 1,
    int? maxIdr,
    bool allowZero = false,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return '$fieldName wajib diisi.';
    }
    final amount = RupiahFormatter.tryParseDigits(trimmed);
    if (amount == null) {
      return '$fieldName harus berupa angka yang valid.';
    }
    final effectiveMin = allowZero ? 0 : minIdr;
    if (amount < effectiveMin) {
      if (effectiveMin <= 1) {
        return '$fieldName harus lebih dari Rp0.';
      }
      return '$fieldName minimal ${RupiahFormatter.format(effectiveMin)}.';
    }
    if (maxIdr != null && amount > maxIdr) {
      return '$fieldName maksimal ${RupiahFormatter.format(maxIdr)}.';
    }
    return null;
  }

  /// Validates a general required text field with optional minimum length.
  static String? validateRequiredText(
    String? raw, {
    required String fieldName,
    int minLength = 1,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return '$fieldName wajib diisi.';
    }
    if (trimmed.length < minLength) {
      return '$fieldName minimal $minLength karakter.';
    }
    return null;
  }
}

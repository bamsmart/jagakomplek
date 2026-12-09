import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';

/// Batas panjang input teks yang dipakai bersama oleh form (UI) dan
/// repository, supaya data tetap ringkas di HP murah dan di database gratis.
final class AppTextLimits {
  const AppTextLimits._();

  /// Nama orang (warga, penyewa, satpam, pengurus).
  static const int personName = 60;

  /// Judul / label pendek (nama iuran, judul pengumuman, jenis kendaraan).
  static const int shortText = 80;

  /// Catatan singkat (alasan, keterangan transaksi, catatan jaga).
  static const int note = 300;

  /// Teks panjang (isi keluhan, isi pengumuman, saran aplikasi).
  static const int longText = 1000;

  /// Nomor HP (dengan spasi/tanda hubung) dan email.
  static const int phone = 20;
  static const int email = 80;

  /// Tempelan CSV (mutasi bank / data rumah), kira-kira 1.000 baris.
  static const int csvPaste = 60000;

  /// Rupiah: 12 digit = maksimal Rp999 miliar, jauh dari batas `int`.
  static const int rupiahDigits = 12;
  static const int maxRupiahIdr = 999999999999;
}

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

  static final RegExp _controlChars = RegExp(
    r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F\u200B-\u200F\uFEFF]',
  );
  static final RegExp _horizontalSpaces = RegExp(r'[ \t]+');
  static final RegExp _manyNewlines = RegExp(r'\n{3,}');

  /// Membersihkan teks bebas sebelum disimpan: buang karakter kontrol /
  /// tak terlihat, rapikan spasi ganda, maksimal 1 baris kosong berturut-turut,
  /// trim, lalu potong ke [maxLength] karakter.
  static String sanitizeText(String? raw, {int? maxLength}) {
    var text = (raw ?? '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(_controlChars, '')
        .split('\n')
        .map((line) => line.replaceAll(_horizontalSpaces, ' ').trim())
        .join('\n')
        .replaceAll(_manyNewlines, '\n\n')
        .trim();
    if (maxLength != null && text.length > maxLength) {
      text = text.substring(0, maxLength).trimRight();
    }
    return text;
  }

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

  /// Formats an Indonesian phone number for readable display (`0812-8899-8737`).
  ///
  /// Short emergency codes (e.g. `112`, `110`) and non-numeric strings are
  /// returned as-is.
  static String formatIndonesianPhone(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final normalized = normalizeIndonesianPhone(trimmed);
    if (!RegExp(r'^\d+$').hasMatch(normalized) || normalized.length <= 6) {
      return trimmed;
    }
    final buffer = StringBuffer();
    for (var i = 0; i < normalized.length; i++) {
      if (i > 0 && i % 4 == 0) {
        buffer.write('-');
      }
      buffer.write(normalized[i]);
    }
    return buffer.toString();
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
    if (trimmed.length > AppTextLimits.email ||
        trimmed.contains('..') ||
        !_emailRegex.hasMatch(trimmed)) {
      return 'Format $fieldName tidak valid (contoh: nama@email.com).';
    }
    return null;
  }

  /// Validates a person's full name (minimum [minLength] chars, must contain letters).
  static String? validateFullName(
    String? raw, {
    String fieldName = 'Nama lengkap',
    int minLength = 3,
    int maxLength = AppTextLimits.personName,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return '$fieldName wajib diisi.';
    }
    if (trimmed.length < minLength) {
      return '$fieldName minimal $minLength karakter.';
    }
    if (trimmed.length > maxLength) {
      return '$fieldName maksimal $maxLength karakter.';
    }
    if (!RegExp(r'[a-zA-Z]').hasMatch(trimmed)) {
      return '$fieldName harus mengandung huruf.';
    }
    if (RegExp(r'[0-9<>{}\[\]@#$%^*=_|\\~`]').hasMatch(trimmed)) {
      return '$fieldName hanya boleh berisi huruf, spasi, titik, koma, atau tanda petik.';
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
    final digitCount = trimmed.replaceAll(RegExp(r'[^0-9]'), '').length;
    if (digitCount > AppTextLimits.rupiahDigits) {
      return '$fieldName terlalu besar (maksimal ${RupiahFormatter.format(AppTextLimits.maxRupiahIdr)}).';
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
    int? maxLength,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return '$fieldName wajib diisi.';
    }
    if (trimmed.length < minLength) {
      return '$fieldName minimal $minLength karakter.';
    }
    if (maxLength != null && trimmed.length > maxLength) {
      return '$fieldName maksimal $maxLength karakter.';
    }
    return null;
  }

  /// Validates optional free text: empty is fine, but not longer than [maxLength].
  static String? validateOptionalText(
    String? raw, {
    required String fieldName,
    required int maxLength,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.length > maxLength) {
      return '$fieldName maksimal $maxLength karakter.';
    }
    return null;
  }
}

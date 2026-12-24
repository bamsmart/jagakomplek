import 'package:jaga_komplek/core/l10n/app_locale_controller.dart';
import 'package:jaga_komplek/core/utils/meaningful_text.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';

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

/// Centralized, deterministic multi-language form & domain validators for Jaga Komplek.
///
/// Each `validate*` method returns `null` when valid, or an actionable localized
/// error message (ID, EN, JV, SU) suitable for `TextFormField.validator` and
/// repository guards.
final class AppInputValidators {
  const AppInputValidators._();

  static AppLocalizations get _l10n =>
      lookupAppLocalizations(AppLocaleController.instance.locale);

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

  static final RegExp _linkRegex = RegExp(
    r'(https?://|www\.|wa\.me/|\b[a-z0-9-]+\.(com|id|net|org|co|ly|me|io|xyz|site|online|info|link|app|biz|top|click|shop|store|cc|gl|to|tk|ml|ga|cf|gq)(/|\b))',
    caseSensitive: false,
  );
  static final RegExp _digitGroupRegex = RegExp(r'[0-9]{3,}(?:[ -][0-9]{3,})*');
  static final RegExp _nonDigit = RegExp(r'[^0-9]');

  /// AB-24: sama dengan `app.has_sensitive_content` di server. Benar bila teks
  /// berisi link atau nomor panjang (8 digit atau lebih, mis. rekening atau
  /// nomor HP). Tanggal `15-12-2026` dan nominal `1.500.000` tidak dihitung.
  static bool hasLinkOrLongNumber(String? raw) {
    final text = raw ?? '';
    if (_linkRegex.hasMatch(text)) return true;
    for (final m in _digitGroupRegex.allMatches(text)) {
      if (m.group(0)!.replaceAll(_nonDigit, '').length >= 8) return true;
    }
    return false;
  }

  /// Membersihkan teks bebas sebelum disimpan: buang karakter kontrol /
  /// tak terlihat, rapikan spasi ganda, maksimal 1 baris kosong berturut-turut,
  /// trim, lalu potong ke [maxLength] karakter. Bila [singleLine] bernilai
  /// `true`, semua baris baru dilipat menjadi satu spasi.
  static String sanitizeText(
    String? raw, {
    int? maxLength,
    bool singleLine = false,
  }) {
    var text = (raw ?? '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(_controlChars, '')
        .split('\n')
        .map((line) => line.replaceAll(_horizontalSpaces, ' ').trim())
        .join(singleLine ? ' ' : '\n')
        .replaceAll(
          singleLine ? _horizontalSpaces : _manyNewlines,
          singleLine ? ' ' : '\n\n',
        )
        .trim();
    if (maxLength != null && text.runes.length > maxLength) {
      text = String.fromCharCodes(text.runes.take(maxLength)).trimRight();
    }
    return text;
  }

  /// Normalizes Indonesian phone input (`+62 812-3456-7890` or `+62 0812...` -> `081234567890`).
  static String normalizeIndonesianPhone(String raw) {
    final compact = raw.trim().replaceAll(RegExp(r'[\s\-().]'), '');
    if (compact.startsWith('+620')) {
      return compact.substring(3);
    }
    if (compact.startsWith('+62')) {
      return '0${compact.substring(3)}';
    }
    if (compact.startsWith('620') && compact.length >= 11) {
      return compact.substring(2);
    }
    if (compact.startsWith('62') && compact.length >= 10) {
      return '0${compact.substring(2)}';
    }
    return compact;
  }

  /// Turns an Indonesian mobile number into WhatsApp's `62...` form
  /// (`0812-3456-7890` -> `6281234567890`), or null when it is not a valid
  /// mobile number.
  static String? toWhatsAppNumber(String raw) {
    var digits = normalizeIndonesianPhone(raw).replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('8')) digits = '0$digits';
    if (!RegExp(r'^08\d{8,12}$').hasMatch(digits)) return null;
    return '62${digits.substring(1)}';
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
      return required ? _l10n.valRequired(fieldName) : null;
    }

    if (RegExp(r'[^0-9+\s\-().]').hasMatch(trimmed)) {
      return _l10n.valPhoneChars(fieldName);
    }

    final normalized = normalizeIndonesianPhone(trimmed);
    if (!RegExp(r'^0[2-9]\d{8,12}$').hasMatch(normalized)) {
      return _l10n.valPhoneInvalid(fieldName);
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
      return required ? _l10n.valRequired(fieldName) : null;
    }
    if (trimmed.length > AppTextLimits.email ||
        trimmed.contains('..') ||
        !_emailRegex.hasMatch(trimmed)) {
      return _l10n.valEmailInvalid(fieldName);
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
      return _l10n.valRequired(fieldName);
    }
    if (trimmed.length < minLength) {
      return _l10n.valMinChars(fieldName, minLength);
    }
    if (trimmed.length > maxLength) {
      return _l10n.valMaxChars(fieldName, maxLength);
    }
    if (!RegExp(r'[a-zA-Z]').hasMatch(trimmed)) {
      return _l10n.valNameNeedLetter(fieldName);
    }
    if (RegExp(r'[0-9<>{}\[\]@#$%^*=_|\\~`]').hasMatch(trimmed)) {
      return _l10n.valNameChars(fieldName);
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
      return _l10n.valPlateRequired;
    }
    if (!_indonesianPlateRegex.hasMatch(normalized)) {
      return _l10n.valPlateInvalid;
    }
    return null;
  }

  /// Validates exact 6-digit numeric PIN.
  static String? validatePin(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return _l10n.valPinRequired;
    }
    if (!_sixDigitPinRegex.hasMatch(trimmed)) {
      return _l10n.valPinSixDigits;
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
      return _l10n.valRequired(fieldName);
    }
    final digitCount = trimmed.replaceAll(RegExp(r'[^0-9]'), '').length;
    if (digitCount > AppTextLimits.rupiahDigits) {
      return _l10n.valAmountTooBig(
        fieldName,
        RupiahFormatter.format(AppTextLimits.maxRupiahIdr),
      );
    }
    final amount = RupiahFormatter.tryParseDigits(trimmed);
    if (amount == null) {
      return _l10n.valAmountInvalid(fieldName);
    }
    final effectiveMin = allowZero ? 0 : minIdr;
    if (amount < effectiveMin) {
      if (effectiveMin <= 1) {
        return _l10n.valAmountPositive(fieldName);
      }
      return _l10n.valAmountMin(
        fieldName,
        RupiahFormatter.format(effectiveMin),
      );
    }
    if (maxIdr != null && amount > maxIdr) {
      return _l10n.valAmountMax(fieldName, RupiahFormatter.format(maxIdr));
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
      return _l10n.valRequired(fieldName);
    }
    if (trimmed.length < minLength) {
      return _l10n.valMinChars(fieldName, minLength);
    }
    if (maxLength != null && trimmed.length > maxLength) {
      return _l10n.valMaxChars(fieldName, maxLength);
    }
    return null;
  }

  /// Isi keluhan: minimal [minComplaintLength] karakter dan bukan teks asal
  /// ketik. Hanya diperiksa di aplikasi, bukan di server, supaya laporan yang
  /// sudah tersimpan di HP saat offline tidak hilang karena ditolak belakangan.
  static String? validateComplaint(String? raw) {
    final lengthError = validateRequiredText(
      raw,
      fieldName: 'Deskripsi keluhan',
      minLength: minComplaintLength,
    );
    if (lengthError != null) return lengthError;
    return MeaningfulText.isGibberish(raw) ? _l10n.valTextUnclear : null;
  }

  static const int minComplaintLength = 10;

  /// Validates optional free text: empty is fine, but not longer than [maxLength].
  static String? validateOptionalText(
    String? raw, {
    required String fieldName,
    required int maxLength,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.length > maxLength) {
      return _l10n.valMaxChars(fieldName, maxLength);
    }
    return null;
  }
}

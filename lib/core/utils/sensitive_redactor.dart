/// Redacts credentials, tokens, PII, and control characters from diagnostic
/// error strings before printing to logs or reporting to `client_errors`.
final class SensitiveRedactor {
  const SensitiveRedactor._();

  static final RegExp _bearer = RegExp(
    r'Bearer\s+[A-Za-z0-9._~+/=-]+',
    caseSensitive: false,
  );
  static final RegExp _jwt = RegExp(
    r'eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]*',
  );
  static final RegExp _googleApiKey = RegExp(r'AIza[0-9A-Za-z_-]{20,}');
  static final RegExp _supabaseKey = RegExp(
    r'\b(?:sb_secret|sb_publishable|sbp)_[A-Za-z0-9_-]{10,}',
  );
  static final RegExp _urlCredentials = RegExp(
    r'([a-zA-Z][a-zA-Z0-9+.-]*://)[^\s/@:]+:[^\s/@]+@',
  );
  static final RegExp _secretField = RegExp(
    r'\b(apikey|api_key|token|secret|password|pin_hash|p_pin|new_pin|old_pin|pin|passcode)\s*([:=])\s*(?!\[)([^\s,;]+)',
    caseSensitive: false,
  );
  static final RegExp _email = RegExp(
    r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
  );
  static final RegExp _phone = RegExp(r'(?<!\d)(\+?62|0)\d{8,13}(?!\d)');
  static final RegExp _bankAccountDigits = RegExp(r'(?<!\d)\d{10,20}(?!\d)');
  static final RegExp _controlChars = RegExp(
    r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F\u200B-\u200F\uFEFF]',
  );
  static final RegExp _lineBreaks = RegExp(r'[\r\n]+');

  /// Masks tokens, API keys, URL passwords, emails, and Indonesian phone numbers.
  static String redact(String input, {bool singleLine = false}) {
    var out = input
        .replaceAll(_controlChars, '')
        .replaceAll(_bearer, 'Bearer [REDACTED]')
        .replaceAll(_jwt, '[JWT_REDACTED]')
        .replaceAll(_googleApiKey, '[API_KEY_REDACTED]')
        .replaceAll(_supabaseKey, '[KEY_REDACTED]')
        .replaceAllMapped(_urlCredentials, (m) => '${m[1]}[CREDENTIALS]@')
        .replaceAllMapped(_secretField, (m) => '${m[1]}${m[2]}[REDACTED]')
        .replaceAll(_email, '[EMAIL_REDACTED]')
        .replaceAll(_phone, '[PHONE_REDACTED]')
        .replaceAll(_bankAccountDigits, '[ACCOUNT_REDACTED]');
    if (singleLine) {
      out = out.replaceAll(_lineBreaks, ' ').trim();
    }
    return out;
  }
}

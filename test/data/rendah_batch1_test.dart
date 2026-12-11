import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/ui/core/formatters/phone_input_formatter.dart';

void main() {
  test(
    'R-06: sanitizeText truncates by Unicode scalar without splitting emoji',
    () {
      final sanitized = AppInputValidators.sanitizeText(
        '😀😁😂😃😄',
        maxLength: 3,
      );
      expect(sanitized, '😀😁😂');
      expect(sanitized.runes.length, 3);
    },
  );

  test(
    'R-07: SensitiveRedactor masks PIN fields and 10-20 digit account numbers',
    () {
      final out = SensitiveRedactor.redact(
        'p_pin=123456 new_pin:654321 rekening=123456789012',
      );
      expect(out.contains('123456'), isFalse);
      expect(out.contains('654321'), isFalse);
      expect(out.contains('123456789012'), isFalse);
      expect(out.contains('[ACCOUNT_REDACTED]'), isTrue);
    },
  );

  test(
    'R-09: formatCompact(999500) formats as "1 jt" instead of "1000 rb"',
    () {
      expect(RupiahFormatter.formatCompact(999500), '1 jt');
      expect(RupiahFormatter.formatCompact(999000), '999 rb');
    },
  );

  test('R-10: PhoneInputFormatter normalizes "+62 0812..." to "0812..."', () {
    const formatter = PhoneInputFormatter();
    final res = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: '+62 08123456789',
        selection: TextSelection.collapsed(offset: 15),
      ),
    );
    expect(res.text, '0812-3456-789');
  });
}

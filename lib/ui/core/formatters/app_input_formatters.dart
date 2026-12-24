import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/ui/core/formatters/phone_input_formatter.dart';
import 'package:jaga_komplek/ui/core/formatters/plate_input_formatter.dart';

/// Shared keyboard-level guards for form fields: stop over-long or
/// wrong-type input while typing/pasting, before validators run.
abstract final class AppInputFormatters {
  /// Person names (warga, penyewa, satpam, pengurus).
  static final List<TextInputFormatter> personName = <TextInputFormatter>[
    LengthLimitingTextInputFormatter(AppTextLimits.personName),
  ];

  /// Indonesian phone numbers formatted live as `0812-8899-8737`.
  static final List<TextInputFormatter> phone = <TextInputFormatter>[
    const PhoneInputFormatter(),
    LengthLimitingTextInputFormatter(AppTextLimits.phone),
  ];

  /// Email: no spaces, bounded length.
  static final List<TextInputFormatter> email = <TextInputFormatter>[
    FilteringTextInputFormatter.deny(RegExp(r'\s')),
    LengthLimitingTextInputFormatter(AppTextLimits.email),
  ];

  /// Vehicle plate formatted live as `B 1026 EZP`.
  static final List<TextInputFormatter> plate = <TextInputFormatter>[
    const PlateNumberInputFormatter(),
    LengthLimitingTextInputFormatter(12),
  ];

  /// Short titles/labels.
  static final List<TextInputFormatter> shortText = <TextInputFormatter>[
    LengthLimitingTextInputFormatter(AppTextLimits.shortText),
  ];

  /// House block and number, always shown in capitals (`f` becomes `F`,
  /// `12a` becomes `12A`), as they are stored.
  static List<TextInputFormatter> houseAddress(int maxLength) =>
      <TextInputFormatter>[
        TextInputFormatter.withFunction(
          (oldValue, newValue) =>
              newValue.copyWith(text: newValue.text.toUpperCase()),
        ),
        LengthLimitingTextInputFormatter(maxLength),
      ];

  /// Notes and reasons.
  static final List<TextInputFormatter> note = <TextInputFormatter>[
    LengthLimitingTextInputFormatter(AppTextLimits.note),
  ];

  /// Long free text (complaints, announcements, feedback).
  static final List<TextInputFormatter> longText = <TextInputFormatter>[
    LengthLimitingTextInputFormatter(AppTextLimits.longText),
  ];

  /// Pasted CSV blocks.
  static final List<TextInputFormatter> csv = <TextInputFormatter>[
    LengthLimitingTextInputFormatter(AppTextLimits.csvPaste),
  ];
}

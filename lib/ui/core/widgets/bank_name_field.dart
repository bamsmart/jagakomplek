import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/indonesian_banks.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';

/// Bank name with suggestions of Indonesian banks while typing. Any name can
/// still be typed by hand; when leaving the field a known bank is written in
/// its standard form ("bank bca" becomes "BCA").
class BankNameField extends StatefulWidget {
  const BankNameField({
    super.key,
    required this.controller,
    required this.decoration,
    this.fieldKey,
    this.validator,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final Key? fieldKey;
  final FormFieldValidator<String>? validator;

  @override
  State<BankNameField> createState() => _BankNameFieldState();
}

class _BankNameFieldState extends State<BankNameField> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_normalizeOnBlur);
  }

  void _normalizeOnBlur() {
    if (_focus.hasFocus) return;
    final text = widget.controller.text;
    final canonical = IndonesianBanks.canonicalName(text);
    if (canonical != text) {
      widget.controller.value = TextEditingValue(
        text: canonical,
        selection: TextSelection.collapsed(offset: canonical.length),
      );
    }
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_normalizeOnBlur)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: _focus,
      optionsBuilder: (value) {
        final typed = value.text.trim();
        if (typed.isEmpty) return const Iterable<String>.empty();
        final options = IndonesianBanks.suggestionsFor(typed);
        // Nothing to suggest when the text already is the bank's name.
        if (options.length == 1 && options.first == typed) {
          return const Iterable<String>.empty();
        }
        return options;
      },
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
          TextFormField(
            key: widget.fieldKey,
            controller: controller,
            focusNode: focusNode,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            inputFormatters: AppInputFormatters.shortText,
            validator: widget.validator,
            decoration: widget.decoration,
            onFieldSubmitted: (_) => onSubmitted(),
          ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260, maxWidth: 420),
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 4),
              shrinkWrap: true,
              children: <Widget>[
                for (final name in options)
                  ListTile(
                    key: ValueKey<String>('bank_option_$name'),
                    dense: true,
                    leading: Icon(
                      Icons.account_balance_rounded,
                      size: 20,
                      color: AppColors.primary,
                    ),
                    title: Text(name, style: const TextStyle(fontSize: 15)),
                    onTap: () => onSelected(name),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

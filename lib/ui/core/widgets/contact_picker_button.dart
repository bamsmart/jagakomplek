import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';

/// Suffix icon button that opens the phone's native address book (`#5`),
/// formats the picked Indonesian number into [phoneController], and optionally
/// fills [nameController] when still empty.
class ContactPickerIconButton extends StatelessWidget {
  const ContactPickerIconButton({
    super.key,
    required this.mediaService,
    required this.phoneController,
    this.nameController,
    this.onPicked,
  });

  final DeviceMediaOcrService mediaService;
  final TextEditingController phoneController;
  final TextEditingController? nameController;
  final ValueChanged<PickedContact>? onPicked;

  Future<void> _pick(BuildContext context) async {
    unawaited(HapticFeedback.selectionClick());
    try {
      final contact = await mediaService.pickContact();
      if (contact == null || !context.mounted) return;
      final formattedPhone = AppInputValidators.formatIndonesianPhone(
        contact.phone,
      );
      phoneController.value = TextEditingValue(
        text: formattedPhone,
        selection: TextSelection.collapsed(offset: formattedPhone.length),
      );
      final nameCtrl = nameController;
      if (nameCtrl != null &&
          nameCtrl.text.trim().isEmpty &&
          contact.name.trim().isNotEmpty) {
        final name = contact.name.trim();
        nameCtrl.value = TextEditingValue(
          text: name,
          selection: TextSelection.collapsed(offset: name.length),
        );
      }
      onPicked?.call(contact);
    } on MediaOcrException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.l10n.pickFromContactsTooltip,
      icon: Icon(Icons.contacts_rounded, color: AppColors.primary),
      onPressed: () => _pick(context),
    );
  }
}

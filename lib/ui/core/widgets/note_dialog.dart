import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';

/// Asks for a short written note (a reason, a remark). Returns null when the
/// dialog is closed; the confirm button stays off until [minLength] letters.
Future<String?> askNote(
  BuildContext context, {
  required String title,
  required String label,
  required String confirmLabel,
  String? message,
  String? helperText,
  int minLength = 5,
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => DisposeOnUnmount(
      notifiers: <ChangeNotifier>[controller],
      child: StatefulBuilder(
        builder: (ctx, setState) {
          final ok = controller.text.trim().length >= minLength;
          return AlertDialog(
            scrollable: true,
            title: AppDialogTitle(title: title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (message != null) ...<Widget>[
                  Text(message),
                  const SizedBox(height: 12),
                ],
                TextField(
                  key: const ValueKey<String>('note_dialog_field'),
                  controller: controller,
                  autofocus: true,
                  maxLines: 3,
                  inputFormatters: AppInputFormatters.note,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: label,
                    helperText: helperText,
                    helperMaxLines: 3,
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(ctx.l10n.cancel),
              ),
              FilledButton(
                key: const ValueKey<String>('note_dialog_confirm'),
                onPressed: ok
                    ? () => Navigator.of(ctx).pop(controller.text.trim())
                    : null,
                child: Text(confirmLabel),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Asks to confirm an action that moves money or cannot be undone.
Future<bool> askConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: AppDialogTitle(title: title),
      content: Text(message),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(ctx.l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('confirm_dialog_ok'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok ?? false;
}

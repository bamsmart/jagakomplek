import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';

/// 0118: one house, one officer. Shown when a committee request names a
/// house that another officer (or another waiting candidate) already uses.
/// [message] is the server's explanation, which names the house.
Future<void> showHouseHasCommitteeDialog(
  BuildContext context, {
  required String message,
}) {
  final l10n = context.l10n;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey<String>('house_has_committee_dialog'),
      title: AppDialogTitle(title: l10n.houseHasCommitteeTitle),
      content: Text(message),
      actions: <Widget>[
        FilledButton(
          key: const ValueKey<String>('house_has_committee_ok'),
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(l10n.houseHasCommitteeOk),
        ),
      ],
    ),
  );
}

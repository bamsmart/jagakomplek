import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/services/legacy_migration_backend.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';

/// "Sudah bayar? Sanggah" (ML-21): the resident explains a pre-app month
/// the committee recorded as unpaid. Returns `true` once the dispute is sent.
Future<bool> showLegacyDisputeDialog({
  required BuildContext context,
  required BillItem bill,
  required LegacyMigrationBackend backend,
}) async {
  final sent = await showDialog<bool>(
    context: context,
    builder: (_) => _LegacyDisputeDialog(bill: bill, backend: backend),
  );
  return sent ?? false;
}

class _LegacyDisputeDialog extends StatefulWidget {
  const _LegacyDisputeDialog({required this.bill, required this.backend});

  final BillItem bill;
  final LegacyMigrationBackend backend;

  @override
  State<_LegacyDisputeDialog> createState() => _LegacyDisputeDialogState();
}

class _LegacyDisputeDialogState extends State<_LegacyDisputeDialog> {
  /// Same bounds as `submit_legacy_dispute` (5..500 letters).
  static const int _minReason = 5;
  static const int _maxReason = 500;

  final TextEditingController _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  bool get _valid => _reason.text.trim().length >= _minReason;

  Future<void> _send() async {
    if (!_valid || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final res = await widget.backend.submitDispute(
      billId: widget.bill.id,
      reason: _reason.text.trim(),
    );
    if (!mounted) return;
    switch (res) {
      case AppSuccess():
        Navigator.of(context).pop(true);
      case AppFailure(:final error):
        setState(() {
          _busy = false;
          _error = error.message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      key: const ValueKey<String>('legacy_dispute_dialog'),
      title: AppDialogTitle(
        title: l10n.lmDisputeDialogTitle(widget.bill.month.label),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l10n.lmDisputeDialogBody),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey<String>('legacy_dispute_reason_field'),
              controller: _reason,
              maxLines: 4,
              minLines: 2,
              maxLength: _maxReason,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: l10n.lmDisputeReasonLabel,
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('legacy_dispute_send_btn'),
          onPressed: _valid && !_busy ? _send : null,
          child: Text(l10n.lmDisputeSend),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// AB-27: on a shared post phone, a cash advance, leave request or ending
/// the shift needs the PIN of the guard it is for. Returns true when the
/// action may go ahead: right away on a guard's own phone, in demo mode or
/// for a committee account, or after the guard typed a correct PIN here.
Future<bool> confirmGuardPinIfPostPhone(
  BuildContext context, {
  required KomplekRepository repository,
  required String guardId,
  required String guardName,
}) async {
  if (repository.isDemoMode || !repository.isGuardPostDevice) return true;
  final rpc = AppSessionScope.maybeOf(context)?.effectiveRpcGateway;
  if (rpc == null) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) =>
        _GuardPinDialog(rpc: rpc, guardId: guardId, guardName: guardName),
  );
  return ok == true;
}

class _GuardPinDialog extends StatefulWidget {
  const _GuardPinDialog({
    required this.rpc,
    required this.guardId,
    required this.guardName,
  });

  final SupabaseRpcGateway rpc;
  final String guardId;
  final String guardName;

  @override
  State<_GuardPinDialog> createState() => _GuardPinDialogState();
}

class _GuardPinDialogState extends State<_GuardPinDialog> {
  final TextEditingController _pin = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final pin = _pin.text.trim();
    if (pin.length != 6) {
      setState(() => _error = context.l10n.valPinSixDigits);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final res = await widget.rpc.confirmGuardPin(
      guardId: widget.guardId,
      pin: pin,
    );
    if (!mounted) return;
    if (res.isSuccess) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = res.errorOrNull!.message;
      _pin.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: AppDialogTitle(
        title: l10n.guardPinConfirmTitle(widget.guardName),
        closeResult: false,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(l10n.guardPinConfirmBody),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey<String>('guard_action_pin_field'),
            controller: _pin,
            autofocus: true,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: l10n.hintEnterSixDigitPin,
              errorText: _error,
              errorMaxLines: 3,
              counterText: '',
              prefixIcon: const Icon(Icons.lock_outline, size: 20),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('guard_action_pin_confirm_btn'),
          onPressed: _busy ? null : _submit,
          child: Text(l10n.guardPinConfirmAction),
        ),
      ],
    );
  }
}

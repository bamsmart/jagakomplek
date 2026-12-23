import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';

/// Asks for the email and password of an account made by the app team, for
/// example the Play Store reviewer account. Returns null when closed.
Future<({String email, String password})?> showEmailSignInDialog(
  BuildContext context, {
  String email = '',
}) {
  final emailCtrl = TextEditingController(text: email);
  final passwordCtrl = TextEditingController();
  return showDialog<({String email, String password})>(
    context: context,
    builder: (ctx) => DisposeOnUnmount(
      notifiers: <ChangeNotifier>[emailCtrl, passwordCtrl],
      child: StatefulBuilder(
        builder: (ctx, setState) {
          final l10n = ctx.l10n;
          final ok =
              emailCtrl.text.trim().isNotEmpty &&
              AppInputValidators.validateEmail(emailCtrl.text) == null &&
              passwordCtrl.text.isNotEmpty;
          void submit() {
            if (!ok) return;
            Navigator.of(
              ctx,
            ).pop((email: emailCtrl.text.trim(), password: passwordCtrl.text));
          }

          return AlertDialog(
            scrollable: true,
            title: AppDialogTitle(title: l10n.emailSignInTitle),
            content: AutofillGroup(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(l10n.emailSignInBody),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey<String>('email_sign_in_email'),
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const <String>[AutofillHints.username],
                    inputFormatters: AppInputFormatters.email,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: l10n.emailSignInEmailLabel,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey<String>('email_sign_in_password'),
                    controller: passwordCtrl,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    textInputAction: TextInputAction.done,
                    autofillHints: const <String>[AutofillHints.password],
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => submit(),
                    decoration: InputDecoration(
                      labelText: l10n.emailSignInPasswordLabel,
                    ),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const ValueKey<String>('email_sign_in_submit'),
                onPressed: ok ? submit : null,
                child: Text(l10n.emailSignInSubmit),
              ),
            ],
          );
        },
      ),
    ),
  );
}

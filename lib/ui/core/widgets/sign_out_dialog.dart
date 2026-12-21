import 'dart:async';

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Asks "Yakin Anda keluar?" before signing out. When offline data has not
/// reached the server yet, the same dialog warns that it will be deleted.
Future<bool> confirmSignOut(BuildContext context, {int unsyncedCount = 0}) {
  return showDialog<bool>(
    context: context,
    builder: (dCtx) {
      final l10n = dCtx.l10n;
      final hasUnsynced = unsyncedCount > 0;
      return AlertDialog(
        key: const ValueKey<String>('sign_out_confirm_dialog'),
        scrollable: true,
        title: AppDialogTitle(
          title: hasUnsynced
              ? l10n.unsyncedQueueLogoutTitle
              : l10n.logoutConfirmTitle,
          closeResult: false,
        ),
        content: Text(
          hasUnsynced
              ? '${l10n.unsyncedQueueLogoutBody(unsyncedCount)}\n\n'
                    '${l10n.logoutConfirmBody}'
              : l10n.logoutConfirmBody,
        ),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('sign_out_cancel_btn'),
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey<String>('sign_out_confirm_btn'),
            style: AppButtonStyles.destructiveFilled(),
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: Text(
              hasUnsynced
                  ? l10n.unsyncedQueueLogoutConfirm
                  : l10n.logoutConfirmAction,
            ),
          ),
        ],
      );
    },
  ).then((value) => value == true);
}

/// Confirms, then signs out and deletes every session value this account
/// left on the phone, and finally opens the login page.
///
/// Returns false when the person cancelled.
Future<bool> confirmAndSignOut(
  BuildContext context, {
  required AppNavigationController nav,
  KomplekRepository? repository,
  bool keepPendingInvite = false,
}) async {
  final session = AppSessionScope.maybeOf(context);
  final repo = repository ?? session?.repository;
  int countUnsynced() => repo == null
      ? 0
      : repo.syncQueue.pendingCount + repo.syncQueue.deadLetterCount;
  if (countUnsynced() > 0 && session != null && repo!.syncQueue.isOnline) {
    // Try to send what is still queued before asking, so a guard signing
    // out at the end of a shift leaves as little as possible behind.
    try {
      await session.flushOfflineQueueWithBackoff().timeout(
        const Duration(seconds: 10),
      );
    } on TimeoutException {
      // Still sending: whatever is left stays queued for this account.
    }
    if (!context.mounted) return false;
  }
  final unsynced = countUnsynced();
  final ok = await confirmSignOut(context, unsyncedCount: unsynced);
  if (!ok || !context.mounted) return false;
  await signOutWithoutAsking(
    session: session,
    nav: nav,
    keepPendingInvite: keepPendingInvite,
  );
  return true;
}

/// Signs out and wipes the session with no question asked (the caller has
/// already confirmed, e.g. after resigning from the committee).
Future<void> signOutWithoutAsking({
  required AppSession? session,
  required AppNavigationController nav,
  bool keepPendingInvite = false,
}) async {
  if (session != null) {
    await session.signOutAndWipeSession(keepPendingInvite: keepPendingInvite);
  }
  nav.go(AppRoute.login);
}

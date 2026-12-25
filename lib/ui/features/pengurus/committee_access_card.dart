import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/committee_access_backend.dart';
import 'package:jaga_komplek/domain/models/committee_access.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/sign_out_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// F-11: "Akses pengurus". Shows who can manage what, the "pemeriksa kas ikut
/// mengatur" switch, and lets a pengurus propose stopping another pengurus
/// (approved by a second one) or step down themselves.
class CommitteeAccessCard extends StatefulWidget {
  const CommitteeAccessCard({
    super.key,
    required this.repository,
    this.backend,
    this.nav,
    this.onResigned,
  });

  final KomplekRepository repository;

  /// Used to open the login page after resigning (the session is wiped).
  final AppNavigationController? nav;

  /// Test hook replacing the sign-out that follows a successful resignation.
  final Future<void> Function()? onResigned;

  /// Injected in tests. When null the card picks the live backend in cloud
  /// mode and the demo backend otherwise.
  final CommitteeAccessBackend? backend;

  @override
  State<CommitteeAccessCard> createState() => _CommitteeAccessCardState();
}

class _CommitteeAccessCardState extends State<CommitteeAccessCard> {
  CommitteeAccessBackend? _backend;
  List<CommitteeAccessMember> _members = const <CommitteeAccessMember>[];
  List<CommitteeRemovalRequest> _requests = const <CommitteeRemovalRequest>[];
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_backend != null) return;
    _backend = widget.backend ?? _pickBackend();
    _load();
  }

  CommitteeAccessBackend _pickBackend() {
    final repo = widget.repository;
    final session = AppSessionScope.maybeOf(context);
    final gateway = session?.effectiveRpcGateway;
    if (!repo.isDemoMode && gateway != null) {
      return LiveCommitteeAccessBackend(
        gateway: gateway,
        repository: repo,
        onChanged: () =>
            session?.refreshOnScreenOpen(minInterval: Duration.zero),
      );
    }
    return DemoCommitteeAccessBackend(repo);
  }

  Future<void> _load() async {
    final backend = _backend!;
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    final members = await backend.listMembers();
    final requests = await backend.listRemovalRequests();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadFailed = members.isFailure;
      _members = members.valueOrNull ?? const <CommitteeAccessMember>[];
      _requests = requests.valueOrNull ?? const <CommitteeRemovalRequest>[];
    });
  }

  void _show(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: isError ? AppColors.dangerCard : null,
          content: Text(msg),
        ),
      );
  }

  Future<void> _run(
    Future<AppResult<Object?>> Function() action,
    String successMessage,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    final res = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.isFailure) {
      _show(res.errorOrNull!.message, isError: true);
      return;
    }
    _show(successMessage);
    await _load();
  }

  Future<void> _toggleAuditor(bool enabled) {
    final l10n = context.l10n;
    return _run(
      () => _backend!.setAuditorCanManage(enabled),
      enabled ? l10n.caAuditorOn : l10n.caAuditorOff,
    );
  }

  Future<void> _proposeRemoval(CommitteeAccessMember member) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _RemovalReasonDialog(name: member.fullName),
    );
    if (reason == null || !mounted) return;
    await _run(
      () =>
          _backend!.requestRemoval(targetUserId: member.userId, reason: reason),
      context.l10n.caProposalSent,
    );
  }

  String? _requestStatus(AppLocalizations l10n, CommitteeRemovalRequest r) {
    final effective = r.effectiveAtUtc;
    if (effective != null) {
      final wib = WibDateTime.toWib(effective);
      return l10n.caEffectiveAt(
        '${WibDateTime.formatMomentDate(wib)} ${WibDateTime.formatClockZone(wib)}',
      );
    }
    if (r.approvalsRequired > 1) {
      return l10n.caApprovalProgress(r.approvalsCount, r.approvalsRequired);
    }
    return null;
  }

  Future<void> _keepRole(CommitteeRemovalRequest request) async {
    final l10n = context.l10n;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _RemovalReasonDialog(
        name: request.targetName,
        title: l10n.caKeepRoleTitle,
        body: l10n.caKeepRoleBody,
        sendLabel: l10n.caKeepRoleSend,
      ),
    );
    if (reason == null || !mounted) return;
    await _run(
      () => _backend!.cancelRemoval(request.id, reason: reason),
      l10n.caCancelled,
    );
  }

  Future<void> _resign() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        key: const ValueKey<String>('committee_resign_dialog'),
        scrollable: true,
        title: AppDialogTitle(
          title: dCtx.l10n.caResignAskTitle,
          closeResult: false,
        ),
        content: Text(
          '${dCtx.l10n.caResignBody}\n\n${dCtx.l10n.caResignSignOutNote}',
        ),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('committee_resign_cancel'),
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: Text(dCtx.l10n.caResignCancel),
          ),
          FilledButton(
            key: const ValueKey<String>('committee_resign_confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.dangerText,
            ),
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: Text(dCtx.l10n.caResignConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    final l10n = context.l10n;
    final session = AppSessionScope.maybeOf(context);
    setState(() => _busy = true);
    final res = await _backend!.resign();
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.isFailure) {
      _show(res.errorOrNull!.message, isError: true);
      return;
    }
    _show(l10n.caResignDone);
    final onResigned = widget.onResigned;
    if (onResigned != null) {
      await onResigned();
      return;
    }
    // Berhenti jadi pengurus = keluar dari aplikasi & hapus seluruh sesi.
    final nav = widget.nav;
    if (nav != null) {
      await signOutWithoutAsking(session: session, nav: nav);
    } else if (session != null) {
      await session.signOutAndWipeSession();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final repo = widget.repository;
    final me = repo.currentUser;
    final canManage = me.canManageCommitteeFeatures;
    final supportsRemoval = _backend?.supportsRemoval ?? false;
    final hasAuditor = _members.any(
      (m) =>
          m.positions.length == 1 && m.positions.first.name == 'pemeriksaKas',
    );

    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.caTitle,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.caInfo,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_loadFailed)
            Row(
              children: <Widget>[
                Expanded(child: Text(l10n.caLoadFailed)),
                TextButton(onPressed: _load, child: Text(l10n.caRetry)),
              ],
            )
          else
            for (final m in _members)
              _MemberRow(
                member: m,
                youLabel: l10n.caYou,
                statusLabel: m.canManage ? l10n.caCanManage : l10n.caReadOnly,
                onRemove: supportsRemoval && canManage && !m.isMe && !_busy
                    ? () => _proposeRemoval(m)
                    : null,
                removeLabel: l10n.caRemoveAction,
              ),
          if (hasAuditor || repo.config.auditorCanManage) ...<Widget>[
            const Divider(height: 20),
            SwitchListTile.adaptive(
              key: const ValueKey<String>('auditor_can_manage_switch'),
              contentPadding: EdgeInsets.zero,
              value: repo.config.auditorCanManage,
              onChanged: canManage && !_busy ? _toggleAuditor : null,
              title: Text(l10n.caAuditorToggle),
              subtitle: Text(l10n.caAuditorToggleHelp),
            ),
          ],
          if (_requests.isNotEmpty) ...<Widget>[
            const Divider(height: 20),
            Text(
              l10n.caPendingTitle,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            for (final r in _requests)
              _RequestRow(
                request: r,
                text: l10n.caPendingItem(
                  r.requestedByName,
                  r.targetName,
                  r.reason,
                ),
                statusText: _requestStatus(l10n, r),
                approveLabel: l10n.caApprove,
                cancelLabel: r.targetUserId == me.id
                    ? l10n.caKeepRoleAction
                    : l10n.caCancelProposal,
                // The server also blocks these; hiding them keeps it clear.
                onApprove:
                    canManage &&
                        !_busy &&
                        !r.approvedByMe &&
                        !r.isWaitingPeriod &&
                        r.requestedByUserId != me.id &&
                        r.targetUserId != me.id
                    ? () => _run(
                        () => _backend!.approveRemoval(r.id),
                        r.targetIsKetua || !r.isLastApprovalNeeded
                            ? l10n.caApprovalRecorded
                            : l10n.caApproved,
                      )
                    : null,
                onCancel: _busy
                    ? null
                    : r.targetUserId == me.id
                    // AB-21: the ketua may cancel during the waiting period.
                    ? (r.targetIsKetua && r.isWaitingPeriod
                          ? () => _keepRole(r)
                          : null)
                    : canManage
                    ? () => _run(
                        () => _backend!.cancelRemoval(r.id),
                        l10n.caCancelled,
                      )
                    : null,
              ),
          ],
          const SizedBox(height: 8),
          if (supportsRemoval && me.hasCommitteeRole)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey<String>('committee_resign_btn'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.dangerText,
                ),
                onPressed: _busy ? null : _resign,
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: Text(l10n.caResignAction),
              ),
            )
          else if (!supportsRemoval)
            Text(
              l10n.caDemoOnly,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.youLabel,
    required this.statusLabel,
    required this.removeLabel,
    this.onRemove,
  });

  final CommitteeAccessMember member;
  final String youLabel;
  final String statusLabel;
  final String removeLabel;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  member.isMe
                      ? '${member.fullName} ($youLabel)'
                      : member.fullName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  member.positionsLabel,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                StatusPill(
                  label: statusLabel,
                  tone: member.canManage
                      ? SemanticTone.success
                      : SemanticTone.neutral,
                ),
              ],
            ),
          ),
          if (onRemove != null)
            TextButton(
              key: ValueKey<String>('committee_remove_${member.userId}'),
              onPressed: onRemove,
              child: Text(removeLabel),
            ),
        ],
      ),
    );
  }
}

class _RequestRow extends StatelessWidget {
  const _RequestRow({
    required this.request,
    required this.text,
    this.statusText,
    required this.approveLabel,
    required this.cancelLabel,
    this.onApprove,
    this.onCancel,
  });

  final CommitteeRemovalRequest request;
  final String text;
  final String? statusText;
  final String approveLabel;
  final String cancelLabel;
  final VoidCallback? onApprove;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(text),
          if (statusText != null)
            Text(
              statusText!,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          Wrap(
            spacing: 8,
            children: <Widget>[
              if (onApprove != null)
                FilledButton(
                  key: ValueKey<String>('removal_approve_${request.id}'),
                  onPressed: onApprove,
                  child: Text(approveLabel),
                ),
              if (onCancel != null)
                TextButton(
                  key: ValueKey<String>('removal_cancel_${request.id}'),
                  onPressed: onCancel,
                  child: Text(cancelLabel),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RemovalReasonDialog extends StatefulWidget {
  const _RemovalReasonDialog({
    required this.name,
    this.title,
    this.body,
    this.sendLabel,
  });

  final String name;
  final String? title;
  final String? body;
  final String? sendLabel;

  @override
  State<_RemovalReasonDialog> createState() => _RemovalReasonDialogState();
}

class _RemovalReasonDialogState extends State<_RemovalReasonDialog> {
  final TextEditingController _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final reason = _ctrl.text.trim();
    if (reason.length < 5) {
      setState(() => _error = context.l10n.caReasonTooShort);
      return;
    }
    Navigator.of(context).pop(reason);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: AppDialogTitle(
        title: widget.title ?? l10n.caRemoveTitle(widget.name),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(widget.body ?? l10n.caRemoveBody(widget.name)),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey<String>('committee_removal_reason'),
            controller: _ctrl,
            maxLength: 300,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: l10n.caReasonLabel,
              hintMaxLines: 2,
              hintText: l10n.caReasonHint,
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: <Widget>[
        FilledButton(
          key: const ValueKey<String>('committee_removal_send'),
          onPressed: _submit,
          child: Text(widget.sendLabel ?? l10n.caSendProposal),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/committee_handover_backend.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/committee_handover.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Serah terima jabatan pengurus (use case Pergantian_pengurus, migrasi 0078).
///
/// Untuk pengurus: tombol "Serahkan" per jabatan dan daftar serah terima
/// yang berjalan. Dengan [successorOnly], kartu hanya muncul bila ada
/// tawaran atau langkah yang menunggu pengguna sebagai penerus (beranda warga).
class CommitteeHandoverCard extends StatefulWidget {
  const CommitteeHandoverCard({
    super.key,
    required this.repository,
    this.backend,
    this.successorOnly = false,
  });

  final KomplekRepository repository;

  /// Diisi di tes. Bila null, kartu memilih versi live di mode cloud dan
  /// versi demo di mode demo.
  final CommitteeHandoverBackend? backend;

  final bool successorOnly;

  @override
  State<CommitteeHandoverCard> createState() => _CommitteeHandoverCardState();
}

class _CommitteeHandoverCardState extends State<CommitteeHandoverCard> {
  CommitteeHandoverBackend? _backend;
  List<CommitteeHandover> _items = const <CommitteeHandover>[];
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

  CommitteeHandoverBackend _pickBackend() {
    final repo = widget.repository;
    final session = AppSessionScope.maybeOf(context);
    final gateway = session?.effectiveRpcGateway;
    if (!repo.isDemoMode && gateway != null) {
      return LiveCommitteeHandoverBackend(
        gateway: gateway,
        uploadProof: (bytes) async {
          final storage = session?.cloudAuth?.storageService;
          if (storage == null) {
            return const AppFailure<String>(
              AppException(
                code: 'UPLOAD_UNAVAILABLE',
                message: 'Foto bukti belum bisa diunggah. Coba lagi nanti.',
              ),
            );
          }
          return storage.uploadJpeg(
            bucket: StorageBuckets.expenseReceipts,
            complexId: repo.config.complexId,
            objectName:
                'handover/${repo.currentUser.id}_${DateTime.now().millisecondsSinceEpoch}.jpg',
            bytes: bytes,
          );
        },
        onChanged: () =>
            session?.refreshOnScreenOpen(minInterval: Duration.zero),
      );
    }
    return DemoCommitteeHandoverBackend(repo);
  }

  Future<void> _load() async {
    final backend = _backend!;
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    final res = await backend.listHandovers();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadFailed = res.isFailure;
      _items = res.valueOrNull ?? const <CommitteeHandover>[];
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

  Future<AppResult<T>?> _run<T>(
    Future<AppResult<T>> Function() action,
    String Function(T value) successMessage,
  ) async {
    if (_busy) return null;
    setState(() => _busy = true);
    final res = await action();
    if (!mounted) return res;
    setState(() => _busy = false);
    final value = res.valueOrNull;
    if (res.isFailure) {
      _show(res.errorOrNull!.message, isError: true);
    } else {
      _show(successMessage(value as T));
    }
    await _load();
    return res;
  }

  // ---------------------------------------------------------------- actions

  Future<void> _startHandover(CommitteePosition position) async {
    final l10n = context.l10n;
    final picked = await showDialog<_InitiateResult>(
      context: context,
      builder: (_) => _InitiateDialog(backend: _backend!, position: position),
    );
    if (picked == null || !mounted) return;
    await _run<String>(
      () => _backend!.initiate(
        position: position,
        toUserId: picked.candidate.userId,
        note: picked.note,
      ),
      (_) => l10n.hoSent(picked.candidate.fullName),
    );
  }

  Future<void> _accept(CommitteeHandover h) async {
    final l10n = context.l10n;
    await _run<String>(
      () => _backend!.respond(handoverId: h.id, accept: true),
      (status) => HandoverStatus.fromServer(status).isDone
          ? l10n.hoAcceptedDone
          : l10n.hoAccepted,
    );
  }

  Future<void> _reject(CommitteeHandover h) async {
    final l10n = context.l10n;
    final reason = await _askText(
      title: l10n.hoRejectTitle,
      label: l10n.hoReasonLabel,
      confirm: l10n.hoReject,
      requiredText: false,
      danger: true,
      key: 'handover_reject',
    );
    if (reason == null || !mounted) return;
    await _run<String>(
      () => _backend!.respond(
        handoverId: h.id,
        accept: false,
        reason: reason.isEmpty ? null : reason,
      ),
      (_) => l10n.hoRejected,
    );
  }

  Future<void> _cancel(CommitteeHandover h) async {
    final l10n = context.l10n;
    final reason = await _askText(
      title: l10n.hoCancelTitle,
      label: l10n.hoReasonLabel,
      confirm: l10n.hoCancel,
      requiredText: false,
      danger: true,
      key: 'handover_cancel',
    );
    if (reason == null || !mounted) return;
    await _run<void>(
      () => _backend!.cancel(h.id, reason: reason.isEmpty ? null : reason),
      (_) => l10n.hoCancelled,
    );
  }

  Future<void> _addAccount(CommitteeHandover h) async {
    final l10n = context.l10n;
    final input = await showDialog<_AccountInput>(
      context: context,
      builder: (_) => const _AccountDialog(),
    );
    if (input == null || !mounted) return;
    await _run<String>(
      () => _backend!.addSuccessorAccount(
        handoverId: h.id,
        bankName: input.bankName,
        accountNumber: input.accountNumber,
        holderName: input.holderName,
      ),
      (_) => l10n.hoAccountAdded,
    );
  }

  Future<void> _record(CommitteeHandover h, HandoverAccountLine line) async {
    final l10n = context.l10n;
    final input = await showDialog<_TransferInput>(
      context: context,
      builder: (_) => _TransferDialog(
        repository: widget.repository,
        handover: h,
        line: line,
      ),
    );
    if (input == null || !mounted) return;
    await _run<String>(
      () => _backend!.recordTransfer(
        handoverId: h.id,
        fromAccountId: line.accountId,
        toAccountId: input.toAccountId,
        amountIdr: input.amountIdr,
        proofBytes: input.proofBytes,
      ),
      (_) => l10n.hoRecorded,
    );
  }

  Future<void> _confirm(CommitteeHandover h, HandoverAccountLine line) async {
    final l10n = context.l10n;
    final amount = await showDialog<int>(
      context: context,
      builder: (_) => _AmountDialog(
        title: l10n.hoConfirmTitle(line.toLabel ?? line.label),
        initial: line.transferredIdr ?? 0,
      ),
    );
    if (amount == null || !mounted) return;
    await _run<String>(
      () => _backend!.confirmBalance(
        handoverId: h.id,
        accountId: line.accountId,
        receivedIdr: amount,
      ),
      (_) => l10n.hoConfirmed,
    );
  }

  Future<void> _explain(CommitteeHandover h, HandoverAccountLine line) async {
    final l10n = context.l10n;
    final note = await _askText(
      title: l10n.hoExplainTitle,
      label: l10n.hoExplainLabel,
      confirm: l10n.hoSave,
      requiredText: true,
      key: 'handover_explain',
    );
    if (note == null || !mounted) return;
    await _run<String>(
      () => _backend!.explainVariance(
        handoverId: h.id,
        accountId: line.accountId,
        note: note,
      ),
      (_) => l10n.hoExplained,
    );
  }

  Future<void> _complete(CommitteeHandover h) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: AppDialogTitle(title: dCtx.l10n.hoComplete, closeResult: false),
        content: Text(dCtx.l10n.hoCompleteBody(h.roleLabel, h.toName)),
        actions: <Widget>[
          FilledButton(
            key: const ValueKey<String>('handover_complete_confirm'),
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: Text(dCtx.l10n.hoComplete),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run<void>(() => _backend!.complete(h.id), (_) => l10n.hoCompleted);
  }

  Future<String?> _askText({
    required String title,
    required String label,
    required String confirm,
    required bool requiredText,
    required String key,
    bool danger = false,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => _TextDialog(
        title: title,
        label: label,
        confirm: confirm,
        requiredText: requiredText,
        danger: danger,
        fieldKey: key,
      ),
    );
  }

  // ------------------------------------------------------------------- view

  List<CommitteeHandover> get _visible {
    if (widget.successorOnly) {
      return _items
          .where((h) => h.side == HandoverSide.to && h.status.isActive)
          .toList();
    }
    final active = _items.where((h) => h.status.isActive).toList();
    final done = _items.where((h) => !h.status.isActive).take(3).toList();
    return <CommitteeHandover>[...active, ...done];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final me = widget.repository.currentUser;
    final visible = _visible;

    if (widget.successorOnly) {
      if (_loading || _loadFailed || visible.isEmpty) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppSurfaceCard(
          key: const ValueKey<String>('handover_successor_card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                l10n.hoOfferHeader,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              for (final h in visible) _tile(h),
            ],
          ),
        ),
      );
    }

    final busyRoles = _items
        .where((h) => h.status.isActive && h.side == HandoverSide.from)
        .map((h) => h.position)
        .toSet();

    return AppSurfaceCard(
      key: const ValueKey<String>('handover_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.hoTitle,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.hoInfo,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          if (_backend != null && !_backend!.isLive) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              l10n.hoDemoNote,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final p in me.committeePositions)
                OutlinedButton.icon(
                  key: ValueKey<String>('handover_start_${p.serverCode}'),
                  onPressed: _busy || _loading || busyRoles.contains(p)
                      ? null
                      : () => _startHandover(p),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: Text(l10n.hoHandOverRole(p.label)),
                ),
            ],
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
                Expanded(child: Text(l10n.hoLoadFailed)),
                TextButton(onPressed: _load, child: Text(l10n.caRetry)),
              ],
            )
          else if (visible.isEmpty)
            Text(
              l10n.hoEmpty,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            )
          else
            for (final h in visible) _tile(h),
        ],
      ),
    );
  }

  Widget _tile(CommitteeHandover h) {
    final l10n = context.l10n;
    final from = h.side == HandoverSide.from;
    final to = h.side == HandoverSide.to;
    final s = h.status;
    final balanceStep = s.isBalanceStep || s == HandoverStatus.diterima;

    final actions = <Widget>[];
    void add(
      String key,
      String label,
      VoidCallback onTap, {
      bool main = false,
    }) {
      final onPressed = _busy ? null : onTap;
      actions.add(
        main
            ? FilledButton(
                key: ValueKey<String>('${key}_${h.id}'),
                onPressed: onPressed,
                child: Text(label),
              )
            : OutlinedButton(
                key: ValueKey<String>('${key}_${h.id}'),
                onPressed: onPressed,
                child: Text(label),
              ),
      );
    }

    if (s == HandoverStatus.menungguPenerus && to) {
      add('handover_accept', l10n.hoAccept, () => _accept(h), main: true);
      add('handover_reject', l10n.hoReject, () => _reject(h));
    }
    if (balanceStep && to && h.hasBankLines) {
      add(
        'handover_add_account',
        l10n.hoAddAccount,
        () => _addAccount(h),
        main: h.successorAccounts.isEmpty,
      );
    }
    if (s == HandoverStatus.siapSelesai) {
      add('handover_complete', l10n.hoComplete, () => _complete(h), main: true);
    }
    if (s.isActive && !to && !h.balanceMoved) {
      add('handover_cancel', l10n.hoCancel, () => _cancel(h));
    }

    final lines = <Widget>[];
    if (h.hasMoney && (s.isActive || s.isDone)) {
      for (final line in h.accounts) {
        lines.add(
          _LineRow(
            line: line,
            onRecord:
                from &&
                    balanceStep &&
                    !line.isRecorded &&
                    !line.isConfirmed &&
                    !(h.needsSuccessorAccount && !line.isCash) &&
                    !_busy
                ? () => _record(h, line)
                : null,
            onConfirm:
                to &&
                    s.isBalanceStep &&
                    line.isRecorded &&
                    !line.isConfirmed &&
                    !_busy
                ? () => _confirm(h, line)
                : null,
            onExplain:
                from &&
                    s == HandoverStatus.menungguPenjelasan &&
                    line.awaitsExplanation &&
                    !_busy
                ? () => _explain(h, line)
                : null,
          ),
        );
      }
    }

    return Padding(
      key: ValueKey<String>('handover_tile_${h.id}'),
      padding: const EdgeInsets.only(top: 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                to && s == HandoverStatus.menungguPenerus
                    ? l10n.hoOfferTitle(h.fromName, h.roleLabel)
                    : l10n.hoFromTo(h.roleLabel, h.fromName, h.toName),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: StatusPill(
                  label: _statusLabel(l10n, s),
                  tone: s.isDone ? SemanticTone.success : SemanticTone.neutral,
                ),
              ),
              if (h.note != null) ...<Widget>[
                const SizedBox(height: 4),
                Text(l10n.hoNote(h.note!), style: _small),
              ],
              if (s == HandoverStatus.menungguPenerus &&
                  h.expiresAt != null) ...<Widget>[
                const SizedBox(height: 4),
                Text(l10n.hoExpires(_date(h.expiresAt!)), style: _small),
              ],
              if (to &&
                  h.willEndAuditor &&
                  s == HandoverStatus.menungguPenerus) ...<Widget>[
                const SizedBox(height: 4),
                Text(l10n.hoWillEndAuditor, style: _small),
              ],
              if (h.responseReason != null ||
                  h.cancelReason != null) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  l10n.hoReason(h.cancelReason ?? h.responseReason!),
                  style: _small,
                ),
              ],
              if (to && s == HandoverStatus.menungguPenerus) _report(h.report),
              if (h.needsSuccessorAccount) ...<Widget>[
                const SizedBox(height: 6),
                Text(l10n.hoNeedsAccount, style: _small),
              ],
              ...lines,
              if (actions.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _report(HandoverReport r) {
    final l10n = context.l10n;
    final rows = <String>[
      l10n.hoReportBalance(RupiahFormatter.format(r.totalBalanceIdr)),
      if (r.pendingPaymentsCount > 0)
        l10n.hoReportPendingPayments(r.pendingPaymentsCount),
      if (r.pendingExpensesCount > 0)
        l10n.hoReportPendingExpenses(r.pendingExpensesCount),
      if (r.pendingCashAdvancesCount > 0)
        l10n.hoReportCashAdvances(r.pendingCashAdvancesCount),
      if (r.openComplaintsAssignedCount > 0)
        l10n.hoReportComplaints(r.openComplaintsAssignedCount),
      if (r.housesInArrearsCount > 0)
        l10n.hoReportArrears(r.housesInArrearsCount),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.hoReportTitle,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          for (final row in rows) Text(row, style: _small),
        ],
      ),
    );
  }

  TextStyle get _small =>
      TextStyle(fontSize: 14, color: AppColors.textSecondary);

  static String _date(DateTime utc) {
    final wib = utc.add(const Duration(hours: 7));
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(wib.day)}/${two(wib.month)}/${wib.year}';
  }
}

String _statusLabel(AppLocalizations l10n, HandoverStatus s) => switch (s) {
  HandoverStatus.menungguPenerus => l10n.hoStatusWaitingSuccessor,
  HandoverStatus.ditolak => l10n.hoStatusRejected,
  HandoverStatus.diterima => l10n.hoStatusAccepted,
  HandoverStatus.menungguSaldo => l10n.hoStatusWaitingBalance,
  HandoverStatus.menungguKonfirmasiSaldo => l10n.hoStatusWaitingConfirm,
  HandoverStatus.menungguPenjelasan => l10n.hoStatusWaitingExplanation,
  HandoverStatus.siapSelesai => l10n.hoStatusReady,
  HandoverStatus.selesai => l10n.hoStatusDone,
  HandoverStatus.selesaiPaksa => l10n.hoStatusDoneForced,
  HandoverStatus.dibatalkan => l10n.hoStatusCancelled,
  HandoverStatus.kedaluwarsa => l10n.hoStatusExpired,
};

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.line,
    this.onRecord,
    this.onConfirm,
    this.onExplain,
  });

  final HandoverAccountLine line;
  final VoidCallback? onRecord;
  final VoidCallback? onConfirm;
  final VoidCallback? onExplain;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final small = TextStyle(fontSize: 14, color: AppColors.textSecondary);
    final variance = line.varianceIdr ?? 0;
    return Padding(
      key: ValueKey<String>('handover_line_${line.accountId}'),
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.hoLineApp(
              line.label,
              RupiahFormatter.format(line.appBalanceIdr),
            ),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          if (line.transferredIdr != null)
            Text(
              l10n.hoLineRecorded(RupiahFormatter.format(line.transferredIdr!)),
              style: small,
            ),
          if (line.receivedIdr != null)
            Text(
              l10n.hoLineConfirmed(RupiahFormatter.format(line.receivedIdr!)),
              style: small,
            ),
          if (variance != 0)
            Text(
              l10n.hoLineVariance(RupiahFormatter.format(variance)),
              style: TextStyle(
                fontSize: 14,
                color: line.awaitsExplanation
                    ? AppColors.dangerText
                    : AppColors.textSecondary,
              ),
            ),
          if (line.varianceNote != null)
            Text(l10n.hoNote(line.varianceNote!), style: small),
          if (onRecord != null || onConfirm != null || onExplain != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  if (onRecord != null)
                    FilledButton.tonal(
                      key: ValueKey<String>(
                        'handover_record_${line.accountId}',
                      ),
                      onPressed: onRecord,
                      child: Text(l10n.hoRecordTransfer),
                    ),
                  if (onConfirm != null)
                    FilledButton.tonal(
                      key: ValueKey<String>(
                        'handover_confirm_${line.accountId}',
                      ),
                      onPressed: onConfirm,
                      child: Text(l10n.hoConfirm),
                    ),
                  if (onExplain != null)
                    FilledButton.tonal(
                      key: ValueKey<String>(
                        'handover_explain_${line.accountId}',
                      ),
                      onPressed: onExplain,
                      child: Text(l10n.hoExplain),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ dialogs

class _InitiateResult {
  const _InitiateResult(this.candidate, this.note);

  final HandoverCandidate candidate;
  final String? note;
}

class _InitiateDialog extends StatefulWidget {
  const _InitiateDialog({required this.backend, required this.position});

  final CommitteeHandoverBackend backend;
  final CommitteePosition position;

  @override
  State<_InitiateDialog> createState() => _InitiateDialogState();
}

class _InitiateDialogState extends State<_InitiateDialog> {
  final _searchCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  List<HandoverCandidate> _candidates = const <HandoverCandidate>[];
  HandoverCandidate? _picked;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final res = await widget.backend.listCandidates(widget.position);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = res.errorOrNull?.message;
      _candidates = res.valueOrNull ?? const <HandoverCandidate>[];
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final q = _searchCtrl.text.trim().toLowerCase();
    final shown = _candidates
        .where(
          (c) =>
              q.isEmpty ||
              c.fullName.toLowerCase().contains(q) ||
              (c.houseLabel ?? '').toLowerCase().contains(q),
        )
        .toList();
    return AlertDialog(
      title: AppDialogTitle(title: l10n.hoHandOverRole(widget.position.label)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(l10n.hoPickInfo),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey<String>('handover_search'),
                controller: _searchCtrl,
                inputFormatters: AppInputFormatters.shortText,
                decoration: InputDecoration(
                  labelText: l10n.hoSearchHint,
                  prefixIcon: const Icon(Icons.search_rounded),
                ),
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Text(_error!, style: TextStyle(color: AppColors.dangerText))
              else if (shown.isEmpty)
                Text(l10n.hoNoCandidates)
              else
                for (final c in shown)
                  ListTile(
                    key: ValueKey<String>('handover_candidate_${c.userId}'),
                    contentPadding: EdgeInsets.zero,
                    enabled: !c.auditorConflict,
                    selected: _picked?.userId == c.userId,
                    leading: Icon(
                      _picked?.userId == c.userId
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                    ),
                    onTap: c.auditorConflict
                        ? null
                        : () => setState(() => _picked = c),
                    title: Text(c.fullName),
                    subtitle: _candidateNote(l10n, c),
                  ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey<String>('handover_note'),
                controller: _noteCtrl,
                maxLines: 3,
                inputFormatters: AppInputFormatters.note,
                decoration: InputDecoration(labelText: l10n.hoNoteLabel),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        FilledButton(
          key: const ValueKey<String>('handover_send'),
          onPressed: _picked == null
              ? null
              : () => Navigator.of(context).pop(
                  _InitiateResult(
                    _picked!,
                    _noteCtrl.text.trim().isEmpty
                        ? null
                        : _noteCtrl.text.trim(),
                  ),
                ),
          child: Text(l10n.hoSend),
        ),
      ],
    );
  }

  Widget? _candidateNote(AppLocalizations l10n, HandoverCandidate c) {
    final parts = <String>[
      if (c.houseLabel != null) c.houseLabel!,
      if (c.positions.isNotEmpty) c.positions.map((p) => p.label).join(', '),
      if (c.auditorConflict) l10n.hoAuditorConflict,
      if (c.willEndAuditor) l10n.hoWillEndAuditor,
    ];
    return parts.isEmpty ? null : Text(parts.join(' · '));
  }
}

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.label,
    required this.confirm,
    required this.requiredText,
    required this.danger,
    required this.fieldKey,
  });

  final String title;
  final String label;
  final String confirm;
  final bool requiredText;
  final bool danger;
  final String fieldKey;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  final _ctrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _ctrl.text.trim();
    final valid = !widget.requiredText || text.length >= 5;
    return AlertDialog(
      title: AppDialogTitle(title: widget.title),
      content: TextField(
        key: ValueKey<String>('${widget.fieldKey}_field'),
        controller: _ctrl,
        maxLines: 3,
        inputFormatters: AppInputFormatters.note,
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: widget.requiredText ? context.l10n.hoMinFive : null,
        ),
      ),
      actions: <Widget>[
        FilledButton(
          key: ValueKey<String>('${widget.fieldKey}_confirm'),
          style: widget.danger
              ? FilledButton.styleFrom(backgroundColor: AppColors.dangerText)
              : null,
          onPressed: valid
              ? () => Navigator.of(context).pop(_ctrl.text.trim())
              : null,
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}

class _AccountInput {
  const _AccountInput(this.bankName, this.accountNumber, this.holderName);

  final String bankName;
  final String accountNumber;
  final String holderName;
}

class _AccountDialog extends StatefulWidget {
  const _AccountDialog();

  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  final _bank = TextEditingController();
  final _number = TextEditingController();
  final _holder = TextEditingController();

  @override
  void initState() {
    super.initState();
    for (final c in <TextEditingController>[_bank, _number, _holder]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _bank.dispose();
    _number.dispose();
    _holder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final valid =
        _bank.text.trim().isNotEmpty &&
        _number.text.trim().length >= 5 &&
        _holder.text.trim().isNotEmpty;
    return AlertDialog(
      title: AppDialogTitle(title: l10n.hoAddAccount),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('handover_bank_name'),
              controller: _bank,
              inputFormatters: AppInputFormatters.shortText,
              decoration: InputDecoration(labelText: l10n.hoBankName),
            ),
            TextField(
              key: const ValueKey<String>('handover_account_number'),
              controller: _number,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(20),
              ],
              decoration: InputDecoration(labelText: l10n.hoAccountNumber),
            ),
            TextField(
              key: const ValueKey<String>('handover_holder_name'),
              controller: _holder,
              inputFormatters: AppInputFormatters.personName,
              decoration: InputDecoration(labelText: l10n.hoHolderName),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        FilledButton(
          key: const ValueKey<String>('handover_account_save'),
          onPressed: valid
              ? () => Navigator.of(context).pop(
                  _AccountInput(
                    _bank.text.trim(),
                    _number.text.trim(),
                    _holder.text.trim(),
                  ),
                )
              : null,
          child: Text(l10n.hoSave),
        ),
      ],
    );
  }
}

class _TransferInput {
  const _TransferInput(this.toAccountId, this.amountIdr, this.proofBytes);

  final String? toAccountId;
  final int amountIdr;
  final Uint8List proofBytes;
}

class _TransferDialog extends StatefulWidget {
  const _TransferDialog({
    required this.repository,
    required this.handover,
    required this.line,
  });

  final KomplekRepository repository;
  final CommitteeHandover handover;
  final HandoverAccountLine line;

  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.line.appBalanceIdr.toString(),
  );
  String? _toAccountId;
  Uint8List? _proof;

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
    final options = widget.handover.successorAccounts;
    if (!widget.line.isCash && options.length == 1) {
      _toAccountId = options.first.accountId;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final repo = widget.repository;
    final amount = int.tryParse(_amount.text.trim());
    final valid =
        amount != null &&
        amount >= 0 &&
        amount <= widget.line.appBalanceIdr &&
        _proof != null &&
        (widget.line.isCash || _toAccountId != null);
    return AlertDialog(
      title: AppDialogTitle(title: l10n.hoRecordTitle(widget.line.label)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                widget.line.isCash ? l10n.hoCashInfo : l10n.hoBankInfo,
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              if (!widget.line.isCash)
                DropdownButtonFormField<String>(
                  key: const ValueKey<String>('handover_to_account'),
                  initialValue: _toAccountId,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: l10n.hoToAccount),
                  items: <DropdownMenuItem<String>>[
                    for (final a in widget.handover.successorAccounts)
                      DropdownMenuItem<String>(
                        value: a.accountId,
                        child: Text(a.label, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => _toAccountId = v),
                ),
              TextField(
                key: const ValueKey<String>('handover_amount'),
                controller: _amount,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(13),
                ],
                decoration: InputDecoration(
                  labelText: l10n.hoAmountLabel,
                  helperText: l10n.hoAmountMax(
                    RupiahFormatter.format(widget.line.appBalanceIdr),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              AppPhotoPickerCard(
                title: l10n.hoProofTitle,
                mediaOcrService: repo.mediaOcrService,
                isDemoMode: repo.isDemoMode,
                photoBytes: _proof,
                requiredPhoto: true,
                demoSeedTag: 'handover',
                onPhotoChanged: (b) => setState(() => _proof = b),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        FilledButton(
          key: const ValueKey<String>('handover_record_save'),
          onPressed: valid
              ? () => Navigator.of(context).pop(
                  _TransferInput(
                    widget.line.isCash ? null : _toAccountId,
                    int.tryParse(_amount.text.trim()) ?? amount,
                    _proof!,
                  ),
                )
              : null,
          child: Text(l10n.hoSave),
        ),
      ],
    );
  }
}

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.title, required this.initial});

  final String title;
  final int initial;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initial.toString(),
  );

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final amount = int.tryParse(_ctrl.text.trim());
    return AlertDialog(
      title: AppDialogTitle(title: widget.title),
      content: TextField(
        key: const ValueKey<String>('handover_received'),
        controller: _ctrl,
        keyboardType: TextInputType.number,
        inputFormatters: <TextInputFormatter>[
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(13),
        ],
        decoration: InputDecoration(
          labelText: l10n.hoReceivedLabel,
          helperText: l10n.hoReceivedHelp,
        ),
      ),
      actions: <Widget>[
        FilledButton(
          key: const ValueKey<String>('handover_received_save'),
          onPressed: amount == null || amount < 0
              ? null
              : () => Navigator.of(
                  context,
                ).pop(int.tryParse(_ctrl.text.trim()) ?? amount),
          child: Text(l10n.hoConfirm),
        ),
      ],
    );
  }
}

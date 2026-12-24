import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/payment_proof_viewer.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/push_activation_card.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_finance_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_governance_setup_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_guards_patrol_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_legacy_migration_view.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_residents_billing_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/audit_log_format.dart';
import 'package:jaga_komplek/ui/features/pengurus/check_in_point_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_payment_dialogs.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_request_cards.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Admin.dc.html: Complete Pengurus operations console (`P01..P31`) with responsive
/// sidebar (`>= 840px`), 1-tap payment verification (`Terima yang cocok`),
/// dual-approval expense control, schedule/patrol/payroll management,
/// read-only `Pemeriksa Kas` mode, and mode switch back to Warga.
class AdminDashboardView extends StatefulWidget {
  const AdminDashboardView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<AdminDashboardView> createState() => _AdminDashboardViewState();
}

class _AdminDashboardViewState extends State<AdminDashboardView> {
  static const List<String> _sections = <String>[
    'Perlu tindakan',
    'Rumah & warga',
    'Iuran & mutasi',
    'Jadwal & patroli',
    'Keuangan & laporan',
    'Keluhan & pengumuman',
    'Pengurus & pengaturan',
    'Sistem & setup',
  ];

  String get _section => widget.nav.currentAdminSection;

  final ScrollController _sectionStrip = ScrollController();
  final GlobalKey _selectedSectionKey = GlobalKey();
  String? _shownSection;

  /// Keeps the open section's chip in view when it was opened from elsewhere.
  void _revealSection() {
    if (_shownSection == _section) return;
    _shownSection = _section;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _selectedSectionKey.currentContext?.findRenderObject();
      if (!mounted || chip == null || !_sectionStrip.hasClients) return;
      unawaited(
        _sectionStrip.position.ensureVisible(
          chip,
          alignment: 0.5,
          duration: AppMotion.reduced(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    widget.nav.addListener(_onNavChanged);
  }

  @override
  void didUpdateWidget(covariant AdminDashboardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nav != widget.nav) {
      oldWidget.nav.removeListener(_onNavChanged);
      widget.nav.addListener(_onNavChanged);
    }
  }

  @override
  void dispose() {
    widget.nav.removeListener(_onNavChanged);
    _sectionStrip.dispose();
    super.dispose();
  }

  void _onNavChanged() {
    if (mounted) setState(() {});
  }

  void _verifyOne(
    String paymentId,
    bool approve, {
    String? rejectionReason,
    String? overrideReason,
  }) {
    HapticFeedback.lightImpact();
    final res = widget.repository.verifyPayment(
      paymentId: paymentId,
      approve: approve,
      overrideReason: approve ? overrideReason : null,
      rejectionReason: approve
          ? null
          : (rejectionReason?.trim().isNotEmpty ?? false)
          ? rejectionReason!.trim()
          : 'Mutasi rekening belum cocok',
    );
    if (res.isFailure) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            backgroundColor: AppColors.dangerCard,
            content: Text(res.errorOrNull!.message),
          ),
        );
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? 'Pembayaran diterima & kuitansi diterbitkan.'
                : 'Pembayaran ditolak.',
          ),
        ),
      );
  }

  /// AB-07: bukti yang mirip bukti lama hanya bisa disetujui dengan alasan.
  void _openDuplicateApproveDialog(PaymentSubmission payment) {
    final reasonCtrl = TextEditingController();
    final older = payment.duplicateOfPaymentId == null
        ? null
        : widget.repository.payments
              .where((p) => p.id == payment.duplicateOfPaymentId)
              .firstOrNull;
    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[reasonCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            key: ValueKey<String>('duplicate_approve_dialog_${payment.id}'),
            title: AppDialogTitle(title: ctx.l10n.duplicateProofTitle),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    payment.duplicateReviewNote ?? '',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.dangerText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ctx.l10n.duplicateProofHint,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                  if (older != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        key: ValueKey<String>('view_older_proof_${payment.id}'),
                        icon: const Icon(Icons.compare_outlined, size: 16),
                        label: Text(ctx.l10n.duplicateProofViewOld),
                        onPressed: () => showPaymentProof(
                          ctx,
                          older,
                          (bytes) => <PhotoGalleryItem>[
                            PhotoGalleryItem(
                              title: ctx.l10n.duplicateProofOldTitle(
                                older.houseLabel,
                              ),
                              subtitle:
                                  '${RupiahFormatter.format(older.totalTransferIdr)} · ${older.months.map((m) => m.shortLabel).join(', ')}',
                              imageBytes: bytes,
                              accentIcon: Icons.receipt_long_rounded,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    key: ValueKey<String>(
                      'duplicate_override_reason_${payment.id}',
                    ),
                    controller: reasonCtrl,
                    inputFormatters: AppInputFormatters.note,
                    maxLines: 2,
                    onChanged: (_) => setModalState(() {}),
                    decoration: InputDecoration(
                      labelText: ctx.l10n.duplicateProofReasonLabel,
                    ),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(ctx.l10n.cancel),
              ),
              FilledButton(
                key: ValueKey<String>('duplicate_approve_btn_${payment.id}'),
                onPressed: reasonCtrl.text.trim().length < 5
                    ? null
                    : () {
                        final reason = reasonCtrl.text.trim();
                        Navigator.of(ctx).pop();
                        _verifyOne(payment.id, true, overrideReason: reason);
                      },
                child: Text(ctx.l10n.duplicateProofApprove),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openRejectPaymentDialog(PaymentSubmission payment) {
    const presets = <String>[
      'Mutasi rekening belum cocok',
      'Nominal transfer berbeda',
      'Bukti buram / terpotong',
      'Bukti sudah pernah dipakai',
    ];
    var selectedReason = presets.first;
    final noteCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[noteCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            title: AppDialogTitle(
              title: 'Tolak bukti Rumah ${payment.houseLabel}?',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Alasan penolakan akan ditampilkan ke warga agar dapat mengirim ulang atau menyanggah.',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: presets.map((reason) {
                      return ChoiceChip(
                        label: Text(reason),
                        selected: selectedReason == reason,
                        onSelected: (_) =>
                            setModalState(() => selectedReason = reason),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    inputFormatters: AppInputFormatters.note,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldAdditionalNoteOptional,
                      hintMaxLines: 2,
                      hintText: ctx.l10n.hintUniqueCodeShortfall,
                    ),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                style: AppButtonStyles.destructiveFilled(),
                onPressed: () {
                  final extra = noteCtrl.text.trim();
                  final finalReason = extra.isEmpty
                      ? selectedReason
                      : '$selectedReason · $extra';
                  Navigator.of(ctx).pop();
                  _verifyOne(payment.id, false, rejectionReason: finalReason);
                },
                child: const Text('Ya, tolak'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _acceptAllMatched(List<PaymentSubmission> pending) {
    HapticFeedback.lightImpact();
    var accepted = 0;
    for (final p in pending) {
      if (p.mutationMatched && !p.isFlaggedSuspicious) {
        final res = widget.repository.verifyPayment(
          paymentId: p.id,
          approve: true,
        );
        if (res.isSuccess) accepted++;
      }
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '$accepted pembayaran yang cocok mutasi berhasil diterima.',
          ),
        ),
      );
  }

  Widget _buildActionCenterSection({
    required bool isAuditor,
    required List<PaymentSubmission> pendingPayments,
    required List<ShiftOffer> claimedOffers,
    required List<PatrolRound> flaggedRounds,
    required List<dynamic> waitingSecondApprovalTx,
  }) {
    final pendingRegistrations = widget.repository.registrationRequests
        .where((r) => r.status == RegistrationStatus.pending)
        .toList();

    final repo = widget.repository;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const PushOptInBanner(
          description:
              'Aktifkan notifikasi supaya alarm darurat, persetujuan pengurus, bukti bayar, dan pendaftaran warga langsung masuk.',
          successMessage:
              'Notifikasi perangkat aktif! Alarm darurat & notifikasi pengurus akan langsung masuk.',
          margin: EdgeInsets.only(bottom: 14),
        ),
        if (repo.currentUser.hasCommitteeRole &&
            pendingRegistrations.any(
              (r) => r.requesterUserId == repo.currentUser.id,
            )) ...<Widget>[
          AppSurfaceCard(
            key: const ValueKey<String>('own_house_pending_card'),
            child: Row(
              children: <Widget>[
                Icon(Icons.home_work_outlined, color: AppColors.warningText),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Rumah Anda menunggu persetujuan pengurus lain (menu ${AppStrings.current.adminSectionLabel('Rumah & warga')} → Menunggu). '
                    'Menu pengurus tetap bisa dipakai; tagihan iuran rumah Anda muncul setelah disetujui.',
                    style: const TextStyle(fontSize: 14, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (ComplexReadinessCard.shouldShowOnHome(repo)) ...<Widget>[
          ComplexReadinessCard(repository: repo, nav: widget.nav),
          const SizedBox(height: 18),
        ],
        if (CommitteeJoinRequestsCard.canReview(repo))
          CommitteeJoinRequestsCard(repository: repo),
        if (SharedCommitteeHousesCard.canReview(repo))
          SharedCommitteeHousesCard(
            repository: repo,
            onOpenCommittee: () =>
                widget.nav.selectAdminSection('Pengurus & pengaturan'),
          ),
        if (GuardLinkRequestsCard.canReview(repo))
          GuardLinkRequestsCard(repository: repo),
        if (CheckInPermitRequestsCard.canReview(repo))
          CheckInPermitRequestsCard(repository: repo),
        if (FinanceApprovalsCard.canReview(repo))
          FinanceApprovalsCard(repository: repo),
        if (repo.pendingLegacyDisputes.isNotEmpty)
          LegacyDisputeQueueCard(
            repository: repo,
            backend: legacyBackendFor(context, repo),
          ),
        if (PhoneChangeRequestsCard.canReview(repo))
          PhoneChangeRequestsCard(repository: repo),
        AppSectionHeader(
          title: AppStrings.current.adminVerifyTitle,
          subtitle: AppStrings.current.adminVerifySubtitle,
        ),
        if (!isAuditor) ...<Widget>[
          const SizedBox(height: 10),
          _VerifyActions(
            children: <Widget>[
              if (pendingPayments.any(
                (p) => p.mutationMatched && !p.isFlaggedSuspicious,
              ))
                FilledButton.icon(
                  key: const ValueKey<String>('accept_matched_btn'),
                  onPressed: () => _acceptAllMatched(pendingPayments),
                  icon: const Icon(Icons.done_all_rounded, size: 18),
                  label: Text(AppStrings.current.acceptMatchedBtn),
                ),
              OutlinedButton.icon(
                key: const ValueKey<String>(
                  'verify_record_committee_payment_btn',
                ),
                onPressed: (!repo.isDemoMode && !repo.syncQueue.isOnline)
                    ? null
                    : () async {
                        final result = await showRecordCommitteePaymentSheet(
                          context: context,
                          repository: repo,
                          allowHouseSelection: true,
                          allowSaveAndNext: true,
                        );
                        if (result == null || !result.anyRecorded || !mounted) {
                          return;
                        }
                        final msg = result.recordedCount == 1
                            ? 'Pembayaran Rumah ${result.lastHouseLabel ?? '-'} dicatat.'
                            : '${result.recordedCount} pembayaran warga berhasil dicatat.';
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(SnackBar(content: Text(msg)));
                      },
                icon: const Icon(Icons.receipt_long_rounded, size: 18),
                label: Text(context.l10n.cpQuickEntryBtn),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (pendingPayments.isEmpty)
          AppSurfaceCard(
            child: Text(
              'Semua pembayaran masuk sudah diverifikasi.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          )
        else
          for (final p in pendingPayments) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppSurfaceCard(
                borderColor: p.isFlaggedSuspicious
                    ? AppColors.dangerBorder
                    : AppColors.border,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(
                              AppSpacing.r(10),
                            ),
                          ),
                          child: Text(
                            p.houseLabel,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            p.submittedByName,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusPill(
                          label: p.isFlaggedSuspicious
                              ? 'Cek manual'
                              : p.mutationMatched
                              ? 'Cocok mutasi'
                              : 'Menunggu',
                          tone: p.isFlaggedSuspicious
                              ? SemanticTone.danger
                              : p.mutationMatched
                              ? SemanticTone.success
                              : SemanticTone.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Text(
                          RupiahFormatter.format(p.totalTransferIdr),
                          style: AppTypography.amount(fontSize: 17),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            p.months.map((m) => m.shortLabel).join(', '),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    ...() {
                      final paying = p.months.toSet();
                      final unpaidPrior = repo
                          .arrearsForHouse(p.houseId)
                          .priorMonths
                          .where((m) => !paying.contains(m))
                          .length;
                      if (unpaidPrior == 0) return const <Widget>[];
                      return <Widget>[
                        const SizedBox(height: 8),
                        StatusPill(
                          key: ValueKey<String>('prior_arrears_verify_${p.id}'),
                          label: context.l10n.lmPriorArrearsVerify(unpaidPrior),
                          tone: SemanticTone.warning,
                          icon: Icons.history_rounded,
                        ),
                      ];
                    }(),
                    if (p.isMultiReceipt) ...<Widget>[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          StatusPill(
                            label: 'Paket ${p.receiptCount} Struk',
                            tone: SemanticTone.neutral,
                            icon: Icons.collections_outlined,
                          ),
                          if (p.hasManualOcrEdits)
                            const StatusPill(
                              label: 'Ada nominal diubah manual',
                              tone: SemanticTone.warning,
                              icon: Icons.edit_note_rounded,
                            ),
                        ],
                      ),
                    ],
                    if (p.proofCheckVerdict == 'unknown' ||
                        p.proofCheckVerdict == 'not_receipt') ...<Widget>[
                      const SizedBox(height: 8),
                      const StatusPill(
                        label: 'Perkiraan aplikasi: diduga bukan struk',
                        tone: SemanticTone.danger,
                        icon: Icons.warning_amber_rounded,
                      ),
                    ] else if (p.proofCheckVerdict == 'likely') ...<Widget>[
                      const SizedBox(height: 8),
                      const StatusPill(
                        label: 'Perkiraan aplikasi (belum terverifikasi bank)',
                        tone: SemanticTone.neutral,
                        icon: Icons.info_outline_rounded,
                      ),
                    ],
                    if (p.suspiciousReason != null ||
                        (p.proofCheckReasons != null &&
                            p.proofCheckReasons!.isNotEmpty))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          p.suspiciousReason ?? p.proofCheckReasons!.join('; '),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.dangerText,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        key: ValueKey<String>('view_payment_proof_${p.id}'),
                        onPressed: () => showPaymentProof(
                          context,
                          p,
                          (proofBytes) => p.receiptItems.isNotEmpty
                              ? <PhotoGalleryItem>[
                                  for (
                                    var i = 0;
                                    i < p.receiptItems.length;
                                    i++
                                  )
                                    PhotoGalleryItem(
                                      title:
                                          'Struk #${i + 1}/${p.receiptItems.length} · Rumah ${p.houseLabel}',
                                      subtitle:
                                          'Nominal: ${RupiahFormatter.format(p.receiptItems[i].userAmountIdr)}${p.receiptItems[i].wasManuallyEdited ? ' (OCR: ${RupiahFormatter.format(p.receiptItems[i].ocrAmountIdr!)})' : ''}',
                                      metaLine:
                                          'Tanggal: ${p.receiptItems[i].ocrDateText ?? '-'} · Ref: ${p.receiptItems[i].bankReference ?? '-'}',
                                      imageBytes: p.receiptItems[i].imageBytes,
                                      badgeLabel:
                                          p.receiptItems[i].wasManuallyEdited
                                          ? 'Diedit manual'
                                          : p.receiptItems[i].ocrStatusLabel,
                                      badgeTone:
                                          p.receiptItems[i].wasManuallyEdited
                                          ? SemanticTone.warning
                                          : SemanticTone.success,
                                      accentIcon: Icons.receipt_long_rounded,
                                    ),
                                ]
                              : <PhotoGalleryItem>[
                                  PhotoGalleryItem(
                                    title:
                                        'Bukti transfer · Rumah ${p.houseLabel}',
                                    subtitle:
                                        '${RupiahFormatter.format(p.totalTransferIdr)} · ${p.months.map((m) => m.shortLabel).join(', ')}',
                                    metaLine:
                                        'Pengirim: ${p.submittedByName} · Ref: ${p.bankReference ?? '-'} · OCR: ${p.ocrStatusLabel ?? '-'}',
                                    imageBytes: proofBytes,
                                    badgeLabel: p.mutationMatched
                                        ? 'Cocok mutasi'
                                        : 'Cek manual',
                                    badgeTone: p.isFlaggedSuspicious
                                        ? SemanticTone.danger
                                        : (p.mutationMatched
                                              ? SemanticTone.success
                                              : SemanticTone.warning),
                                    accentIcon: Icons.receipt_long_rounded,
                                  ),
                                ],
                        ),
                        icon: const Icon(Icons.receipt_long_outlined, size: 16),
                        label: Text(
                          p.isMultiReceipt
                              ? 'Lihat ${p.receiptCount} struk'
                              : 'Lihat bukti transfer',
                        ),
                      ),
                    ),
                    if (!isAuditor) ...<Widget>[
                      const SizedBox(height: 12),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton(
                              key: ValueKey<String>('reject_payment_${p.id}'),
                              style: AppButtonStyles.destructiveOutlined(),
                              onPressed: () => _openRejectPaymentDialog(p),
                              child: const Text('Tolak'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              key: ValueKey<String>('approve_payment_${p.id}'),
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.action,
                              ),
                              onPressed: () => p.needsDuplicateReview
                                  ? _openDuplicateApproveDialog(p)
                                  : _verifyOne(p.id, true),
                              child: Text(
                                p.isMultiReceipt ? 'Setujui Paket' : 'Terima',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        for (final d in CommitteeRequests.paymentDisputes(widget.repository))
          PaymentDisputeCard(repository: widget.repository, dispute: d),
        if (pendingRegistrations.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          AppSurfaceCard(
            child: Row(
              children: <Widget>[
                const AppTintedIcon(
                  icon: Icons.how_to_reg_rounded,
                  size: 36,
                  iconSize: 18,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${pendingRegistrations.length} pendaftaran warga menunggu persetujuan',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () =>
                      widget.nav.selectAdminSection('Rumah & warga'),
                  child: const Text('Buka'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        AppSectionHeader(title: context.l10n.adminShiftPatrolApprovalTitle),
        const SizedBox(height: 10),
        for (final offer in claimedOffers)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppSurfaceCard(
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Pengganti ${offer.shiftConfig.label} · ${WibDateTime.formatDayMonthYear(offer.shiftDateWib)}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          offer.reason,
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!isAuditor)
                    FilledButton(
                      onPressed: () {
                        final res = widget.repository.approveShiftOffer(
                          offer.id,
                        );
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(
                                res.isFailure
                                    ? res.errorOrNull!.message
                                    : 'Pengganti shift disetujui.',
                              ),
                            ),
                          );
                      },
                      child: const Text('Setujui'),
                    ),
                ],
              ),
            ),
          ),
        for (final d in CommitteeRequests.patrolDisputes(widget.repository))
          PatrolDisputeCard(repository: widget.repository, dispute: d),
        for (final adv in CommitteeRequests.cashAdvances(widget.repository))
          CashAdvanceRequestCard(repository: widget.repository, advance: adv),
        for (final act in CommitteeRequests.extraActivities(widget.repository))
          ExtraActivityRequestCard(
            repository: widget.repository,
            activity: act,
          ),
        for (final r in flaggedRounds)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppSurfaceCard(
              borderColor: AppColors.warningBorder,
              backgroundColor: AppColors.warningBg,
              child: Row(
                children: <Widget>[
                  Icon(Icons.gps_off_rounded, color: AppColors.warningText),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${CommitteeRequests.guardName(widget.repository, r.guardId)} · Ronde ${r.window.roundNumber}, '
                      '${WibDateTime.formatDayMonthYear(r.window.windowStartWib)}: '
                      '${r.flagReason ?? 'Perlu pemeriksaan GPS'}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.warningText,
                      ),
                    ),
                  ),
                  if (r.photos.isNotEmpty)
                    TextButton(
                      onPressed: () => AppPhotoViewerDialog.show(
                        context,
                        items: buildPatrolGalleryItems(
                          photos: r.photos,
                          checkpoints: widget.repository.checkpoints,
                        ),
                      ),
                      child: Text('Lihat (${r.photos.length})'),
                    ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 16),
        AppSectionHeader(title: context.l10n.adminDualApprovalExpenseTitle),
        const SizedBox(height: 10),
        if (waitingSecondApprovalTx.isEmpty)
          AppSurfaceCard(
            child: Text(
              'Tidak ada pengeluaran menunggu persetujuan kedua.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          )
        else
          for (final tx in widget.repository.transactions.where(
            (t) => t.isWaitingSecondApproval,
          ))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppSurfaceCard(
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${tx.description} · ${RupiahFormatter.format(tx.amountIdr)}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            'Diinput oleh ${tx.inputByName}',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (tx.receiptStoragePath != null ||
                        tx.receiptPhotoBytes != null)
                      IconButton(
                        key: ValueKey<String>(
                          'second_approval_receipt_${tx.id}',
                        ),
                        tooltip: 'Lihat nota',
                        onPressed: () => AppPhotoViewerDialog.show(
                          context,
                          items: <PhotoGalleryItem>[
                            PhotoGalleryItem(
                              title: 'Nota · ${tx.description}',
                              subtitle: RupiahFormatter.format(tx.amountIdr),
                              metaLine: 'Diinput oleh ${tx.inputByName}',
                              imageBytes: tx.receiptPhotoBytes,
                              storageBucket: StorageBuckets.expenseReceipts,
                              storagePath: tx.receiptStoragePath,
                              accentIcon: Icons.receipt_long_rounded,
                            ),
                          ],
                        ),
                        icon: const Icon(Icons.receipt_long_outlined),
                      ),
                    const SizedBox(width: 10),
                    if (!isAuditor)
                      FilledButton(
                        onPressed: () {
                          final res = widget.repository.approveSecondExpense(
                            tx.id,
                          );
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(
                                  res.isFailure
                                      ? res.errorOrNull!.message
                                      : 'Pengeluaran disetujui pengurus kedua.',
                                ),
                              ),
                            );
                        },
                        child: const Text('Setujui'),
                      ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _revealSection();
    final user = widget.repository.currentUser;
    final isAuditor = user.isReadOnlyCommittee;
    final period = BillingMonth.fromWib(widget.repository.nowWib);
    final progress = widget.repository.collectionProgressForMonth(period);
    final pendingPayments =
        widget.repository.payments
            .where((p) => p.status == PaymentStatus.pending)
            .toList()
          ..sort((a, b) {
            final aSusp =
                a.isFlaggedSuspicious ||
                a.proofCheckVerdict == 'unknown' ||
                a.proofCheckVerdict == 'not_receipt';
            final bSusp =
                b.isFlaggedSuspicious ||
                b.proofCheckVerdict == 'unknown' ||
                b.proofCheckVerdict == 'not_receipt';
            if (aSusp != bSusp) return aSusp ? -1 : 1;
            return b.submittedAtWib.compareTo(a.submittedAtWib);
          });
    final flaggedRounds = widget.repository.patrolRounds
        .where(
          (r) =>
              r.status == PatrolRoundStatus.flagged &&
              widget.repository.nowWib
                      .difference(r.window.windowStartWib)
                      .inDays <
                  7,
        )
        .toList();
    final claimedOffers = CommitteeRequests.shiftOffers(
      widget.repository,
    ).where((o) => o.status == ShiftOfferStatus.claimed).toList();
    final waitingSecondApprovalTx = widget.repository.transactions
        .where((t) => t.isWaitingSecondApproval)
        .toList();
    final actionNeededCount =
        pendingPayments.length +
        claimedOffers.length +
        waitingSecondApprovalTx.length +
        CommitteeRequests.paymentDisputes(widget.repository).length +
        CommitteeRequests.patrolDisputes(widget.repository).length +
        CommitteeRequests.cashAdvances(widget.repository).length +
        CommitteeRequests.extraActivities(widget.repository).length +
        (widget.repository.currentUser.canManageCommitteeFeatures
            ? widget.repository.onboardingApprovalsWaiting
            : 0);
    final totalBalance = widget.repository.bankAccounts.fold<int>(
      0,
      (s, a) => s + a.balanceIdr,
    );

    final activeSectionWidget = switch (_section) {
      'Rumah & warga' => AdminHousesResidentsSection(
        repository: widget.repository,
      ),
      'Iuran & mutasi' => AdminDuesAndMutationsSection(
        repository: widget.repository,
      ),
      'Jadwal & patroli' => AdminGuardsAndPatrolSection(
        repository: widget.repository,
        nav: widget.nav,
        initialSubTab: widget.nav.adminGuardSubTab,
      ),
      'Keuangan & laporan' => AdminFinanceReportsSection(
        repository: widget.repository,
      ),
      'Keluhan & pengumuman' => AdminComplaintsAnnouncementsSection(
        repository: widget.repository,
      ),
      'Pengurus & pengaturan' => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.repository.currentUser.hasCommitteeRole) ...<Widget>[
            ComplexReadinessCard(
              repository: widget.repository,
              nav: widget.nav,
            ),
            const SizedBox(height: 18),
          ],
          if (!widget.repository.isDemoMode &&
              AppSessionScope.maybeOf(context)?.cloudAuth != null) ...<Widget>[
            PushActivationCard(
              session: AppSessionScope.maybeOf(context)!,
              description:
                  'Aktifkan notifikasi di perangkat ini supaya alarm darurat, bukti bayar iuran, sanggahan shift, dan pendaftaran warga langsung masuk.',
              successMessage:
                  'Notifikasi perangkat aktif! Alarm darurat & notifikasi pengurus akan langsung masuk.',
            ),
            const SizedBox(height: 18),
          ],
          AdminGovernanceSettingsSection(
            repository: widget.repository,
            nav: widget.nav,
          ),
        ],
      ),
      'Sistem & setup' => AdminSystemAndSetupSection(
        repository: widget.repository,
      ),
      _ => _buildActionCenterSection(
        isAuditor: isAuditor,
        pendingPayments: pendingPayments,
        claimedOffers: claimedOffers,
        flaggedRounds: flaggedRounds,
        waitingSecondApprovalTx: waitingSecondApprovalTx,
      ),
    };

    return Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= AppSpacing.wideBreakpoint;
          final mainBody = SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: isWide ? 32 : 16,
              vertical: isWide ? 26 : 14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${AppStrings.current.adminPanelTitle} · ${widget.repository.config.complexName}',
                            style: isWide
                                ? Theme.of(context).textTheme.headlineMedium
                                : Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            <String>[
                              user.fullName,
                              ...user.committeePositions.map((p) => p.label),
                            ].join(' · '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (!isWide)
                      OutlinedButton.icon(
                        key: const ValueKey<String>(
                          'admin_to_warga_mobile_btn',
                        ),
                        onPressed: () {
                          widget.repository.setAppMode(AppMode.warga);
                          widget.nav.go(AppRoute.wargaHome);
                        },
                        icon: const Icon(Icons.home_outlined, size: 16),
                        label: Text(AppStrings.current.switchToResident),
                      ),
                  ],
                ),
                if (isAuditor) ...<Widget>[
                  const SizedBox(height: 10),
                  const StatusPill(
                    label:
                        'Mode Baca Saja (Pemeriksa Kas) · Dapat menandai pemeriksaan laporan & rekonsiliasi',
                    tone: SemanticTone.neutral,
                    icon: Icons.visibility_outlined,
                  ),
                ],
                if (!isWide) ...<Widget>[
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    controller: _sectionStrip,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        for (final s in _sections) ...<Widget>[
                          ChoiceChip(
                            key: _section == s ? _selectedSectionKey : null,
                            label: Text(
                              AppStrings.current.adminSectionLabel(s),
                            ),
                            selected: _section == s,
                            onSelected: (_) {
                              HapticFeedback.selectionClick();
                              widget.nav.selectAdminSection(s);
                            },
                          ),
                          const SizedBox(width: 8),
                        ],
                        ActionChip(
                          label: const Text('Log Audit'),
                          onPressed: () =>
                              widget.nav.push(AppRoute.pengurusAudit),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                _KpiStrip(
                  isWide: isWide,
                  children: <Widget>[
                    _KpiBox(
                      title: context.l10n.adminSectionActionCenter,
                      value: '$actionNeededCount',
                      subtitle: context.l10n.adminPendingTransfers(
                        pendingPayments.length,
                      ),
                      highlighted: actionNeededCount > 0,
                    ),
                    _KpiBox(
                      title: context.l10n.duesForMonth(period.shortName),
                      value:
                          '${progress.paidCount}/${progress.activeHouseCount}',
                      subtitle: context.l10n.adminUnpaidCount(
                        progress.unpaidCount,
                      ),
                    ),
                    _KpiBox(
                      title: context.l10n.adminTotalCash,
                      value: RupiahFormatter.formatCompact(totalBalance),
                      subtitle: RupiahFormatter.format(totalBalance),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                activeSectionWidget,
              ],
            ),
          );

          if (!isWide) {
            return SafeArea(child: mainBody);
          }

          return Row(
            children: <Widget>[
              Material(
                color: AppColors.darkInk,
                child: Container(
                  width: 260,
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                  child: SafeArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: AppColors.primary,
                                borderRadius: BorderRadius.circular(
                                  AppSpacing.r(11),
                                ),
                              ),
                              child: const Icon(
                                Icons.home_work_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  const Text(
                                    'Jaga Komplek',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    widget.repository.config.complexName,
                                    style: TextStyle(
                                      color: AppColors.textOnDarkMuted,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Expanded(
                          child: ListView(
                            children: <Widget>[
                              for (final s in _sections)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Material(
                                    color: _section == s
                                        ? AppColors.darkSurfaceSecondary
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(
                                      AppSpacing.r(11),
                                    ),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(
                                        AppSpacing.r(11),
                                      ),
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        widget.nav.selectAdminSection(s);
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 10,
                                        ),
                                        child: Row(
                                          children: <Widget>[
                                            Expanded(
                                              child: Text(
                                                AppStrings.current
                                                    .adminSectionLabel(s),
                                                style: TextStyle(
                                                  color: _section == s
                                                      ? Colors.white
                                                      : AppColors
                                                            .textOnDarkMuted,
                                                  fontSize: 14,
                                                  fontWeight: _section == s
                                                      ? FontWeight.w800
                                                      : FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            if (s == 'Perlu tindakan' &&
                                                actionNeededCount > 0)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: AppColors.accent,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        999,
                                                      ),
                                                ),
                                                child: Text(
                                                  '$actionNeededCount',
                                                  style: TextStyle(
                                                    color: AppColors.accentInk,
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w800,
                                                    fontFeatures:
                                                        AppTypography.tabular,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              ListTile(
                                dense: true,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.r(11),
                                  ),
                                ),
                                leading: Icon(
                                  Icons.history_edu_rounded,
                                  size: 18,
                                  color: AppColors.textOnDarkMuted,
                                ),
                                title: Text(
                                  'Log Audit',
                                  style: TextStyle(
                                    color: AppColors.textOnDarkMuted,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                onTap: () =>
                                    widget.nav.push(AppRoute.pengurusAudit),
                              ),
                            ],
                          ),
                        ),
                        Divider(color: AppColors.darkBorder),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          key: const ValueKey<String>('admin_to_warga_btn'),
                          onPressed: () {
                            widget.repository.setAppMode(AppMode.warga);
                            widget.nav.go(AppRoute.wargaHome);
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            backgroundColor: Colors.transparent,
                            side: BorderSide(color: AppColors.darkBorder),
                          ),
                          icon: const Icon(Icons.home_outlined, size: 18),
                          label: const Text('Beralih ke mode warga'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSpacing.adminMaxContentWidth,
                      ),
                      child: mainBody,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Stacked full-width buttons on phones, natural width side by side on
/// tablets and desktop.
class _VerifyActions extends StatelessWidget {
  const _VerifyActions({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width >= AppSpacing.tabletBreakpoint) {
      return Wrap(spacing: 8, runSpacing: 8, children: children);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: children,
    );
  }
}

/// Mobile: three equal tiles in one row so all key numbers are visible at a
/// glance without scrolling. Wide: fixed-width tiles that wrap.
class _KpiStrip extends StatelessWidget {
  const _KpiStrip({required this.isWide, required this.children});

  final bool isWide;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (isWide) {
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: <Widget>[
          for (final c in children) SizedBox(width: 196, child: c),
        ],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < children.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: AppFadeSlideIn(index: i, child: children[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _KpiBox extends StatelessWidget {
  const _KpiBox({
    required this.title,
    required this.value,
    required this.subtitle,
    this.highlighted = false,
  });

  final String title;
  final String value;
  final String subtitle;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final fg = highlighted ? AppColors.onActionCard : AppColors.textPrimary;
    final muted = highlighted
        ? AppColors.onActionCardMuted
        : AppColors.textSecondary;
    final subtitleStyle = TextStyle(
      fontSize: 14,
      color: muted,
      height: 1.25,
      fontFeatures: AppTypography.tabular,
    );
    return AppSurfaceCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
      backgroundColor: highlighted ? AppColors.action : AppColors.surface,
      borderColor: highlighted ? AppColors.primary : AppColors.border,
      shadows: highlighted ? AppShadows.heroPrimary : AppShadows.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              title,
              maxLines: 1,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: AppTypography.kpiValue(color: fg)),
          ),
          const SizedBox(height: 2),
          // A full Rupiah figure has no space to wrap at: scale it instead.
          if (subtitle.contains(' '))
            Text(subtitle, style: subtitleStyle)
          else
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(subtitle, maxLines: 1, style: subtitleStyle),
            ),
        ],
      ),
    );
  }
}

/// P26-Audit-log: Append-only audit trail for payments, patrol, transactions & config.
class AuditLogView extends StatelessWidget {
  const AuditLogView({super.key, required this.repository, required this.nav});

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final logs = AuditLogFormat.visible(repository.auditLogs);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.adminAuditLogTitle),
        leading: AppRoundBackButton(
          onPressed: () {
            if (!nav.pop()) {
              nav.go(AppRoute.pengurusDashboard);
            }
          },
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSpacing.adminMaxContentWidth,
            ),
            child: logs.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(20),
                    child: AppSurfaceCard(
                      child: Text(
                        l10n.auditEmpty,
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(18),
                    itemCount: logs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final entry = logs[index];
                      final changes = AuditLogFormat.changeLines(l10n, entry);
                      return AppSurfaceCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                StatusPill(
                                  label: AuditLogFormat.moduleLabel(
                                    l10n,
                                    entry.module,
                                  ),
                                  tone: SemanticTone.neutral,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${entry.actorName} · ${WibDateTime.formatDayMonthYear(entry.occurredAtWib)} ${WibDateTime.formatClock(entry.occurredAtWib)} WIB',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textSecondary,
                                      fontFeatures: AppTypography.tabular,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              AuditLogFormat.title(l10n, entry),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            for (final line in changes) ...<Widget>[
                              const SizedBox(height: 6),
                              Text(
                                line,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                  fontFeatures: AppTypography.tabular,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

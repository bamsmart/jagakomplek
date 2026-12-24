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
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/content_safety.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/announcement_safety_note.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/content_safety_actions.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/payment_proof_viewer.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// W08/W09-Riwayat-bayar + W10-Kuitansi + W12-Sanggah-penolakan.
class PaymentHistoryView extends StatefulWidget {
  const PaymentHistoryView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<PaymentHistoryView> createState() => _PaymentHistoryViewState();
}

class _PaymentHistoryViewState extends State<PaymentHistoryView> {
  @override
  void initState() {
    super.initState();
    // Ensure house payment history is complete even in large complexes (>500
    // payments in global snapshot, CI-08 / CI-14).
    unawaited(
      widget.repository.fetchPaymentsForHouse(
        widget.repository.currentHouse.id,
      ),
    );
  }

  void _openDisputeDialog(BuildContext context, PaymentSubmission payment) {
    final controller = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[controller],
        child: AlertDialog(
          scrollable: true,
          title: AppDialogTitle(
            title: 'Sanggah penolakan (${payment.houseLabel})',
          ),
          content: TextField(
            controller: controller,
            inputFormatters: AppInputFormatters.note,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: ctx.l10n.fieldExplainProof,
              hintMaxLines: 2,
              hintText: ctx.l10n.hintExplainProof,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final res = widget.repository.submitPaymentDispute(
                  paymentId: payment.id,
                  reason: controller.text,
                );
                // Alasan yang terlalu pendek tidak menutup dialog, supaya
                // tulisannya tidak hilang.
                if (res.isSuccess) Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      res.isFailure
                          ? res.errorOrNull!.message
                          : 'Sanggahan dikirim ke Bendahara & Ketua.',
                    ),
                  ),
                );
              },
              child: const Text('Kirim sanggahan'),
            ),
          ],
        ),
      ),
    );
  }

  static bool _isCashPayment(PaymentSubmission p) {
    if (p.isCommitteeCash) return true;
    final receipt = p.receiptNumber ?? '';
    return receipt.startsWith('TUNAI-') ||
        receipt.startsWith('KWT-TUNAI-') ||
        p.submittedByName.contains('(Tunai)');
  }

  static bool _isCommitteeRecorded(PaymentSubmission p) {
    if (p.isCommitteeRecorded) return true;
    final receipt = p.receiptNumber ?? '';
    return _isCashPayment(p) || receipt.startsWith('TRF-MNL-');
  }

  static String _recorderDisplayName(PaymentSubmission p) {
    final verifier = p.verifiedByName?.trim() ?? '';
    if (verifier.isNotEmpty) return verifier;
    final receiver = p.receiverLabel?.trim() ?? '';
    if (receiver.isNotEmpty) return receiver;
    return p.submittedByName;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final house = widget.repository.currentHouse;
        final list = widget.repository.payments
            .where((p) => p.houseId == house.id)
            .toList();

        return WargaShell(
          nav: widget.nav,
          title: context.l10n.paymentHistoryTitle,
          titleBadge: house.displayLabel,
          showBackButton: true,
          body: list.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: AppSurfaceCard(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.receipt_long_outlined,
                            size: 36,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Belum ada riwayat pembayaran',
                            style: AppTypography.title(
                              16,
                              weight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Bukti transfer atau pembayaran tunai rumah Anda akan muncul di sini.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final p = list[index];
                    final (
                      String label,
                      SemanticTone tone,
                    ) = switch (p.status) {
                      PaymentStatus.approved => ('Lunas', SemanticTone.success),
                      PaymentStatus.pending => (
                        'Menunggu',
                        SemanticTone.warning,
                      ),
                      PaymentStatus.rejected => (
                        'Ditolak',
                        SemanticTone.danger,
                      ),
                      PaymentStatus.underpaid => (
                        'Kurang bayar',
                        SemanticTone.warning,
                      ),
                      PaymentStatus.reversed => (
                        'Dibatalkan',
                        SemanticTone.neutral,
                      ),
                    };
                    final l10n = context.l10n;
                    final isCash = _isCashPayment(p);
                    final isCommittee = _isCommitteeRecorded(p);
                    final methodLabel = isCash
                        ? l10n.cpMethodCash
                        : l10n.cpChannelTransferBank;
                    final effectiveDate = p.paidAtDateWib ?? p.submittedAtWib;
                    final recorder = _recorderDisplayName(p);
                    final hasProof =
                        (p.proofImageBytes != null &&
                            p.proofImageBytes!.isNotEmpty) ||
                        (p.proofStoragePath?.trim().isNotEmpty ?? false) ||
                        (p.proofSha256?.trim().isNotEmpty ?? false);
                    final cleanBankRef = p.bankReference?.trim() ?? '';
                    final cleanSender = p.senderName?.trim() ?? '';
                    final cleanNote = p.note?.trim() ?? '';
                    final reversalReason =
                        (p.reversalReason?.trim().isNotEmpty ?? false)
                        ? p.reversalReason!.trim()
                        : (p.rejectionReason?.trim() ?? '');

                    return AppSurfaceCard(
                      key: ValueKey<String>('w08_payment_card_${p.id}'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  p.months.map((m) => m.shortLabel).join(', '),
                                  style: AppTypography.title(
                                    16,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              StatusPill(label: label, tone: tone),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '$methodLabel · ${RupiahFormatter.format(p.totalTransferIdr)} · ${WibDateTime.formatDayMonthYear(effectiveDate)}',
                            key: ValueKey<String>('w08_payment_method_${p.id}'),
                            style: AppTypography.amount(
                              fontSize: 14,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          if (isCommittee) ...<Widget>[
                            const SizedBox(height: 6),
                            StatusPill(
                              key: ValueKey<String>(
                                'w08_committee_badge_${p.id}',
                              ),
                              label: isCash
                                  ? l10n.cpRecordedByCashBadge(recorder)
                                  : l10n.cpRecordedByWaBadge(recorder),
                              tone: isCash
                                  ? SemanticTone.success
                                  : SemanticTone.neutral,
                              icon: isCash
                                  ? Icons.payments_outlined
                                  : Icons.verified_user_outlined,
                            ),
                          ],
                          if (p.receiptNumber != null &&
                              p.receiptNumber!.trim().isNotEmpty) ...<Widget>[
                            const SizedBox(height: 6),
                            Text(
                              isCommittee
                                  ? 'Kuitansi: ${p.receiptNumber}'
                                  : 'Kuitansi: ${p.receiptNumber} · Verifikator: ${p.verifiedByName ?? '-'}',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                          if (cleanBankRef.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 3),
                            Text(
                              l10n.cpBankRefPrefix(cleanBankRef),
                              key: ValueKey<String>('w08_bank_ref_${p.id}'),
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                          if (cleanSender.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 3),
                            Text(
                              l10n.cpSenderPrefix(cleanSender),
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                          if (cleanNote.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 3),
                            Text(
                              l10n.cpNotePrefix(cleanNote),
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                          if (hasProof) ...<Widget>[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: OutlinedButton.icon(
                                key: ValueKey<String>(
                                  'w08_view_proof_btn_${p.id}',
                                ),
                                onPressed: () => showPaymentProof(
                                  context,
                                  p,
                                  (proofBytes) => <PhotoGalleryItem>[
                                    PhotoGalleryItem(
                                      title: isCash
                                          ? 'Bukti pembayaran ${p.houseLabel}'
                                          : 'Bukti transfer ${p.houseLabel}',
                                      subtitle:
                                          '${p.months.map((m) => m.shortLabel).join(', ')} · ${RupiahFormatter.format(p.totalTransferIdr)}',
                                      metaLine: isCommittee
                                          ? '${l10n.cpRecordedByLabel(recorder)} · ${WibDateTime.formatDayMonthYear(effectiveDate)}'
                                                '${cleanBankRef.isEmpty ? '' : ' · Ref $cleanBankRef'}'
                                          : 'Dikirim ${WibDateTime.formatDayMonthYear(p.submittedAtWib)}'
                                                '${cleanBankRef.isEmpty ? '' : ' · Ref $cleanBankRef'}',
                                      imageBytes: proofBytes,
                                      badgeLabel: label,
                                      badgeTone: tone,
                                      accentIcon: Icons.receipt_long_rounded,
                                    ),
                                  ],
                                ),
                                icon: const Icon(
                                  Icons.receipt_long_outlined,
                                  size: 16,
                                ),
                                label: Text(l10n.cpViewTransferProofBtn),
                              ),
                            ),
                          ],
                          if (p.status == PaymentStatus.reversed &&
                              reversalReason.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 6),
                            Text(
                              l10n.cpReversalReasonPrefix(reversalReason),
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ] else if (p.status == PaymentStatus.rejected &&
                              p.rejectionReason != null) ...<Widget>[
                            const SizedBox(height: 6),
                            Text(
                              'Alasan tolak: ${p.rejectionReason}',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.dangerText,
                              ),
                            ),
                            const SizedBox(height: 6),
                            _PaymentDisputeStatus(
                              dispute: widget.repository.paymentDisputeFor(
                                p.id,
                              ),
                              onDispute: () => _openDisputeDialog(context, p),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

/// The dispute button, or the state of the dispute that was already sent.
class _PaymentDisputeStatus extends StatelessWidget {
  const _PaymentDisputeStatus({required this.dispute, required this.onDispute});

  final PaymentDispute? dispute;
  final VoidCallback onDispute;

  @override
  Widget build(BuildContext context) {
    final sent = dispute;
    if (sent == null) {
      return OutlinedButton(
        onPressed: onDispute,
        child: Text(context.l10n.paymentDisputeBtn),
      );
    }
    final note = sent.decisionNote;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        StatusPill(
          label: switch (sent.status) {
            DisputeStatus.pending => 'Sanggahan menunggu jawaban pengurus',
            DisputeStatus.accepted => 'Sanggahan diterima',
            DisputeStatus.rejected => 'Sanggahan ditolak',
          },
          tone: switch (sent.status) {
            DisputeStatus.pending => SemanticTone.warning,
            DisputeStatus.accepted => SemanticTone.success,
            DisputeStatus.rejected => SemanticTone.danger,
          },
        ),
        if (note != null && note.isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            context.l10n.reqCommitteeAnswer(note),
            style: const TextStyle(fontSize: 14),
          ),
        ],
      ],
    );
  }
}

/// W14-Laporan-bulanan + W15-Laporan-tahunan + W16-Iuran-tambahan.
class FinancialReportsView extends StatefulWidget {
  const FinancialReportsView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<FinancialReportsView> createState() => _FinancialReportsViewState();
}

class _FinancialReportsViewState extends State<FinancialReportsView> {
  String _tab = 'Bulanan';

  @override
  Widget build(BuildContext context) {
    final period = BillingMonth.fromWib(widget.repository.nowWib);
    final annualLabel = 'Tahunan ${period.year}';
    final reports = widget.repository.publishedReports;
    final adHocComponents = widget.repository.feeComponents
        .where((c) => !c.isRoutine)
        .toList();
    // Aturan yang sama dengan laporan bulanan: tanpa pindah rekening,
    // transaksi yang dibatalkan, dan pengeluaran yang belum disetujui.
    var yearlyIncomeIdr = 0;
    var yearlyExpenseIdr = 0;
    for (var m = 1; m <= 12; m++) {
      final totals = widget.repository.monthCashTotals(
        BillingMonth(period.year, m),
      );
      yearlyIncomeIdr += totals.incomeIdr;
      yearlyExpenseIdr += totals.expenseIdr;
    }
    final currentBalanceIdr = widget.repository.bankAccounts.fold<int>(
      0,
      (s, a) => s + a.balanceIdr,
    );
    final auditors = reports
        .where((r) => r.periodMonth.year == period.year)
        .expand((r) => r.auditorCheckedBy)
        .toSet()
        .toList();

    return WargaShell(
      nav: widget.nav,
      title: context.l10n.financeAndSpecialDuesTitle,
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 8,
              children: <String>['Bulanan', annualLabel, 'Iuran tambahan'].map((
                t,
              ) {
                return ChoiceChip(
                  label: Text(t),
                  selected: _tab == t,
                  onSelected: (_) => setState(() => _tab = t),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            if (_tab == 'Bulanan') ...<Widget>[
              if (reports.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: AppEmptyState(
                    icon: Icons.summarize_outlined,
                    title: context.l10n.noMonthlyReportsTitle,
                    message:
                        'Laporan tutup buku bulanan dari bendahara akan muncul di sini setelah diterbitkan.',
                  ),
                )
              else
                for (final rep in reports)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  'Laporan ${rep.periodMonth.label}',
                                  style: AppTypography.title(
                                    17,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (rep.auditorCheckedBy.isNotEmpty)
                                const StatusPill(
                                  label: 'Diperiksa kas',
                                  tone: SemanticTone.success,
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Masuk: ${RupiahFormatter.format(rep.totalIncomeIdr)} · Keluar: ${RupiahFormatter.format(rep.totalExpenseIdr)}',
                          ),
                          Text(
                            'Saldo akhir: ${RupiahFormatter.format(rep.endingBalanceIdr)}',
                            style: AppTypography.amount(
                              fontSize: 14,
                              color: AppColors.primary,
                            ),
                          ),
                          if (rep.notes != null) ...<Widget>[
                            const SizedBox(height: 4),
                            Text(
                              rep.notes!,
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
            ] else if (_tab == annualLabel) ...<Widget>[
              AppSurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Ringkasan Tahunan ${period.year}',
                      style: AppTypography.title(17, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Total penerimaan tercatat: ${RupiahFormatter.format(yearlyIncomeIdr)}\n'
                      'Total pengeluaran & gaji tercatat: ${RupiahFormatter.format(yearlyExpenseIdr)}\n'
                      'Saldo kas komplek saat ini: ${RupiahFormatter.format(currentBalanceIdr)}',
                      style: const TextStyle(fontSize: 14, height: 1.5),
                    ),
                    const SizedBox(height: 10),
                    StatusPill(
                      label: auditors.isEmpty
                          ? 'Menunggu pemeriksaan Pemeriksa Kas'
                          : 'Diaudit ${auditors.length} Pemeriksa Kas · ${auditors.join(', ')}',
                      tone: auditors.isEmpty
                          ? SemanticTone.warning
                          : SemanticTone.success,
                    ),
                  ],
                ),
              ),
            ] else ...<Widget>[
              if (adHocComponents.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: AppEmptyState(
                    icon: Icons.savings_outlined,
                    title: context.l10n.noSpecialDuesTitle,
                    message:
                        'Iuran non-rutin seperti perbaikan jalan atau acara komplek akan tampil di sini.',
                  ),
                )
              else
                for (final comp in adHocComponents)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            comp.name,
                            style: AppTypography.title(
                              16,
                              weight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Cicilan ${comp.installmentMonths ?? 1} bulan × ${RupiahFormatter.format(comp.rates.isEmpty ? 0 : comp.rates.last.amountIdr)} / bulan',
                            style: const TextStyle(fontSize: 14),
                          ),
                          Text(
                            'Mulai ${comp.startMonth?.label ?? '-'}',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ],
        ),
      ),
    );
  }
}

/// W19-Detail-keluhan: Full complaint timeline, before/after photo indicator, & reopen.
class ComplaintDetailView extends StatelessWidget {
  const ComplaintDetailView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final visible = repository.residentComplaints;
    final targetId = repository.selectedComplaintId;
    final c = targetId == null
        ? visible.firstOrNull
        : visible.where((item) => item.id == targetId).firstOrNull;
    if (c == null) {
      return WargaShell(
        nav: nav,
        title: context.l10n.complaintDetailTitle,
        showBackButton: true,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AppSurfaceCard(
              padding: const EdgeInsets.all(20),
              child: Text(
                'Belum ada keluhan yang tercatat.',
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
            ),
          ),
        ),
      );
    }
    final l10n = context.l10n;
    final own = repository.isOwnComplaint(c);
    final photoHeld = repository.isComplaintPhotoHeld(c);

    return WargaShell(
      nav: nav,
      title: context.l10n.complaintDetailTitle,
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppSurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          c.visibleHouseLabel,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(
                        label: c.status.label,
                        tone: c.status == ComplaintStatus.resolved
                            ? SemanticTone.success
                            : SemanticTone.warning,
                      ),
                      if (!own && !c.isAnonymous)
                        ComplaintSafetyMenu(
                          repository: repository,
                          complaint: c,
                          onBlocked: nav.pop,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    c.description,
                    style: AppTypography.title(17, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: <Widget>[
                      StatusPill(
                        label: c.hasBeforePhoto
                            ? 'Foto before ada'
                            : 'Tanpa before',
                        tone: SemanticTone.neutral,
                      ),
                      StatusPill(
                        label: c.hasAfterPhoto
                            ? 'Foto after ada'
                            : 'Menunggu foto after',
                        tone: c.hasAfterPhoto
                            ? SemanticTone.success
                            : SemanticTone.warning,
                      ),
                    ],
                  ),
                  if (c.hasBeforePhoto ||
                      c.hasAfterPhoto ||
                      c.beforePhotoBytes != null ||
                      c.afterPhotoBytes != null ||
                      (c.beforePhotoPath != null &&
                          c.beforePhotoPath!.isNotEmpty) ||
                      (c.afterPhotoPath != null &&
                          c.afterPhotoPath!.isNotEmpty)) ...<Widget>[
                    const SizedBox(height: 12),
                    Builder(
                      builder: (context) {
                        final hasBefore =
                            c.hasBeforePhoto ||
                            c.beforePhotoBytes != null ||
                            (c.beforePhotoPath != null &&
                                c.beforePhotoPath!.isNotEmpty);
                        final hasAfter =
                            c.hasAfterPhoto ||
                            c.afterPhotoBytes != null ||
                            (c.afterPhotoPath != null &&
                                c.afterPhotoPath!.isNotEmpty);
                        final galleryItems = <PhotoGalleryItem>[
                          if (hasBefore && !photoHeld)
                            PhotoGalleryItem(
                              title: 'Foto sebelum · ${c.category.label}',
                              subtitle: c.description,
                              imageBytes: c.beforePhotoBytes,
                              storageBucket: StorageBuckets.complaints,
                              storagePath: c.beforePhotoPath,
                              badgeLabel: 'Sebelum',
                              badgeTone: SemanticTone.neutral,
                            ),
                          if (hasAfter)
                            PhotoGalleryItem(
                              title: 'Foto sesudah · ${c.category.label}',
                              subtitle: c.description,
                              imageBytes: c.afterPhotoBytes,
                              storageBucket: StorageBuckets.complaints,
                              storagePath: c.afterPhotoPath,
                              badgeLabel: 'Sesudah',
                            ),
                        ];
                        return Row(
                          children: <Widget>[
                            if (hasBefore && photoHeld)
                              const Expanded(child: HeldPhotoTile()),
                            if (hasBefore && !photoHeld)
                              Expanded(
                                child: AppPhotoThumbnail(
                                  height: 112,
                                  imageBytes: c.beforePhotoBytes,
                                  storageBucket: StorageBuckets.complaints,
                                  storagePath: c.beforePhotoPath,
                                  label: 'Sebelum',
                                  badgeLabel: 'Sebelum',
                                  badgeTone: SemanticTone.neutral,
                                  onTap: () => AppPhotoViewerDialog.show(
                                    context,
                                    items: galleryItems,
                                  ),
                                ),
                              ),
                            if (hasBefore && hasAfter) const SizedBox(width: 8),
                            if (hasAfter)
                              Expanded(
                                child: AppPhotoThumbnail(
                                  height: 112,
                                  imageBytes: c.afterPhotoBytes,
                                  storageBucket: StorageBuckets.complaints,
                                  storagePath: c.afterPhotoPath,
                                  label: 'Sesudah',
                                  badgeLabel: 'Sesudah',
                                  onTap: () => AppPhotoViewerDialog.show(
                                    context,
                                    items: galleryItems,
                                    initialIndex: hasBefore && !photoHeld
                                        ? 1
                                        : 0,
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                  if (own && c.needsPhotoReview)
                    ModerationNote(l10n.photoOwnPending),
                  if (own &&
                      c.beforePhotoModeration == PhotoModeration.rejected)
                    ModerationNote(l10n.photoOwnRejected),
                  if (c.isHidden) ModerationNote(l10n.complaintHiddenNote),
                  if (c.assignedGuardName != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      'Petugas ditugaskan: ${c.assignedGuardName}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Riwayat penanganan',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            for (final h in c.history)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppSurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${h.actorName} · ${WibDateTime.formatDayMonthYear(h.atWib)} ${WibDateTime.formatClock(h.atWib)} WIB',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(h.note),
                    ],
                  ),
                ),
              ),
            if (c.status == ComplaintStatus.resolved) ...<Widget>[
              const SizedBox(height: 8),
              AppSecondaryButton(
                label: context.l10n.reopenComplaintBtn,
                icon: Icons.refresh,
                onPressed: () {
                  repository.reopenComplaint(
                    c.id,
                    'Masih perlu pengecekan ulang',
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Keluhan dibuka ulang dan dikirim ke pengurus.',
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// W22-Pengumuman: Dedicated announcements list with read tracking & WhatsApp share text.
class AnnouncementsView extends StatefulWidget {
  const AnnouncementsView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<AnnouncementsView> createState() => _AnnouncementsViewState();
}

/// Filter for the announcement list: null = Semua, true = Baru, false = Dibaca.
class _AnnouncementsViewState extends State<AnnouncementsView> {
  bool? _unreadOnly;

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    final nav = widget.nav;
    final houseId = repository.currentHouse.id;
    final all = repository.announcements;
    bool isRead(Announcement a) => a.readHouseIds.contains(houseId);
    final unread = all.where((a) => !isRead(a)).length;
    final list = switch (_unreadOnly) {
      null => all,
      true => all.where((a) => !isRead(a)).toList(),
      false => all.where(isRead).toList(),
    };

    return WargaShell(
      nav: nav,
      title: context.l10n.announcementsTitle,
      showBackButton: true,
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: list.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: AppFilterChips<bool?>(
                selected: _unreadOnly,
                onSelected: (v) => setState(() => _unreadOnly = v),
                options: <AppFilterOption<bool?>>[
                  AppFilterOption<bool?>(null, 'Semua (${all.length})'),
                  AppFilterOption<bool?>(true, 'Baru ($unread)'),
                  AppFilterOption<bool?>(
                    false,
                    'Dibaca (${all.length - unread})',
                  ),
                ],
              ),
            );
          }
          final a = list[index - 1];
          final read = a.readHouseIds.contains(houseId);
          return AppSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    AppTintedIcon(
                      icon: _iconFor(a.title),
                      size: 40,
                      borderRadius: AppSpacing.r(8),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        a.title,
                        style: AppTypography.title(17, weight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: read ? 'Dibaca' : 'Baru',
                      tone: read ? SemanticTone.neutral : SemanticTone.success,
                      icon: read
                          ? Icons.info_outline_rounded
                          : Icons.check_circle_outline_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  a.body,
                  style: const TextStyle(fontSize: 14, height: 1.45),
                ),
                AnnouncementSafetyNote(announcement: a),
                const SizedBox(height: 8),
                Text(
                  'Oleh ${a.publishedByName} · ${a.readHouseIds.length} rumah sudah baca',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    if (!read)
                      FilledButton.icon(
                        style: _pillButton(
                          AppColors.primary,
                          AppColors.onPrimary,
                        ),
                        onPressed: () => repository.markAnnouncementRead(a.id),
                        icon: const Icon(Icons.check_rounded, size: 16),
                        label: const Text('Tandai dibaca'),
                      ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.surfaceSubtle,
                        foregroundColor: AppColors.textPrimary,
                        side: BorderSide(color: AppColors.border),
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppSpacing.buttonRadius,
                          ),
                        ),
                        textStyle: AppButtonStyles.buttonText(fontSize: 14),
                      ),
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(
                            text:
                                '*${a.title}*\n\n${a.body}\n\n— ${a.publishedByName}',
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Teks pengumuman disalin untuk WhatsApp.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('Salin WA'),
                    ),
                    if (a.publishedByName != repository.currentUser.fullName)
                      TextButton.icon(
                        key: ValueKey<String>('report_announcement_${a.id}'),
                        onPressed: () => reportContent(
                          context,
                          repository: repository,
                          target: ContentReportTarget.announcement,
                          targetId: a.id,
                        ),
                        icon: const Icon(Icons.flag_outlined, size: 16),
                        label: Text(context.l10n.reportAnnouncement),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static IconData _iconFor(String title) {
    final t = title.toLowerCase();
    if (t.contains('iuran') || t.contains('bayar')) {
      return Icons.payments_outlined;
    }
    if (t.contains('keamanan') || t.contains('satpam')) {
      return Icons.shield_outlined;
    }
    return Icons.campaign_outlined;
  }
}

/// W24-Skor-keaktifan: Citizen activeness breakdown & cooldown visibility.
class CitizenActivenessView extends StatelessWidget {
  const CitizenActivenessView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final house = repository.currentHouse;
    final period = BillingMonth.fromWib(repository.nowWib);
    final isPaidCurrentMonth =
        repository.houseStatusForMonth(house.id, period) == BillStatus.paid;
    final rated = repository.hasRatedGuardsThisPeriod;
    final score = repository.financeEngine.calculateCitizenActiveness(
      house: house,
      periodMonth: period,
      ratedAllGuardsInWindow: rated,
      ratedWithinFirst24Hours: repository.ratedGuardsWithinFirst24Hours,
      ratingCompletedAtWib: repository.guardRatingCompletedAtWib,
      houseComplaintsInMonth: repository.complaints
          .where((c) => c.houseId == house.id)
          .toList(),
      paidDuesByTenth: isPaidCurrentMonth,
      attendedEventsCount: 1,
      isCommitteeHouse: repository.currentUser.hasCommitteeRole,
      recentWonMonths: const <BillingMonth>[],
      config: repository.config,
    );

    return WargaShell(
      nav: nav,
      title: context.l10n.activeResidentScoreTitle,
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppDarkHero(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  HeroOverline('Rumah ${house.displayLabel} · ${period.label}'),
                  const SizedBox(height: 6),
                  Text(
                    '${score.totalPoints} / 45 poin',
                    style: AppTypography.displayAmount(
                      color: AppColors.amountOnDark,
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppProgressBar(value: score.totalPoints / 45),
                  const SizedBox(height: 12),
                  Text(
                    score.isEligibleForWin
                        ? 'Memenuhi syarat program apresiasi warga aktif'
                        : 'Rumah pengurus / dalam jeda pemenang tidak ikut undian',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textOnDarkMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            AppSurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Cara menghitung poin bulanan',
                    style: AppTypography.title(16, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '• Rating semua satpam tgl 20–akhir bulan: +10 poin (+5 jika di 24 jam pertama)\n'
                    '• Bayar iuran maksimal tgl 10: +5 poin\n'
                    '• Laporan keluhan valid non-anonim: +5 poin (maks 15)\n'
                    '• Hadir kegiatan warga (kerja bakti): +5 poin (maks 10)',
                    style: TextStyle(fontSize: 14, height: 1.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// W40-Saran: App bug report and quarterly resident satisfaction survey.
class AppFeedbackView extends StatefulWidget {
  const AppFeedbackView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<AppFeedbackView> createState() => _AppFeedbackViewState();
}

class _AppFeedbackViewState extends State<AppFeedbackView> {
  String _category = 'Masalah aplikasi';
  int _score = 5;
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WargaShell(
      nav: widget.nav,
      title: context.l10n.feedbackTitle,
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 8,
              children:
                  <String>[
                    'Masalah aplikasi',
                    'Saran fitur',
                    'Survei kepuasan',
                  ].map((c) {
                    return ChoiceChip(
                      label: Text(c),
                      selected: _category == c,
                      onSelected: (_) => setState(() => _category = c),
                    );
                  }).toList(),
            ),
            const SizedBox(height: 12),
            const Text(
              'Seberapa puas Anda dengan aplikasi Jaga Komplek?',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            Row(
              children: List<Widget>.generate(5, (i) {
                final val = i + 1;
                return IconButton(
                  onPressed: () => setState(() => _score = val),
                  icon: Icon(
                    val <= _score
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    color: AppColors.rating,
                    size: 32,
                  ),
                );
              }),
            ),
            TextField(
              controller: _controller,
              inputFormatters: AppInputFormatters.longText,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: context.l10n.fieldDescribeIssueOrFeedback,
                hintMaxLines: 2,
                hintText: context.l10n.hintAppFeedbackExample,
              ),
            ),
            const SizedBox(height: 16),
            AppPrimaryButton(
              label: context.l10n.sendToDevAndAdminBtn,
              icon: Icons.send_outlined,
              onPressed: () {
                final res = widget.repository.submitAppFeedback(
                  category: _category,
                  satisfactionScore: _score,
                  description: _controller.text,
                );
                if (res.isFailure) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(res.errorOrNull!.message)),
                  );
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Terima kasih! Masukan Anda tersimpan.'),
                  ),
                );
                widget.nav.pop();
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Task 6.10 gated modules hub: respects `FeatureFlags` configured by Pengurus in P25.
class WargaCommunityHubView extends StatelessWidget {
  const WargaCommunityHubView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final flags = repository.config.featureFlags;
    final enabledModules = <(String, String, VoidCallback?)>[
      if (flags.kegiatanVoting)
        ('Kegiatan & Voting Warga', 'Ikut voting agenda komplek', null),
      if (flags.lombaGang)
        (
          'Lomba Kebersihan Gang',
          'Skor antar gang Melati, Mawar, Kenanga',
          null,
        ),
      if (flags.tolongMenolong)
        (
          'Tolong-Menolong Warga',
          'Bantu tetangga dalam keadaan mendesak',
          null,
        ),
      if (flags.pinjamBarang)
        ('Pinjam Barang Komplek', 'Inventaris tenda, kursi, & peralatan', null),
      if (flags.usahaWarga)
        ('Direktori Usaha Warga', 'UMKM dan jasa tetangga sekitar', null),
      if (flags.rondaWarga)
        ('Jadwal Ronda Warga', 'Koordinasi ronda akhir pekan', null),
      if (flags.titipRumah)
        (
          'Lapor Titip Rumah Kosong',
          'Beritahu satpam saat mudik atau bepergian',
          () => nav.push(AppRoute.wargaTitipRumah),
        ),
      if (flags.kabarWarga)
        (
          'Kabar Duka & Bahagia',
          'Informasi warga sakit, lahiran, dan duka',
          null,
        ),
    ];

    return WargaShell(
      nav: nav,
      title: context.l10n.communityModulesTitle,
      showBackButton: true,
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: enabledModules.isEmpty
            ? const AppSurfaceCard(
                padding: EdgeInsets.all(18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    StatusPill(
                      label: 'Mode Pilot Inti Aktif',
                      tone: SemanticTone.neutral,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Modul tambahan warga (Voting, Lomba Gang, Pinjam Barang, Usaha Warga, Ronda, Titip Rumah) saat ini belum diaktifkan oleh pengurus selama masa pilot.',
                      style: TextStyle(fontSize: 14, height: 1.5),
                    ),
                  ],
                ),
              )
            : SingleChildScrollView(
                child: AppSurfaceCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: <Widget>[
                      for (final (i, mod)
                          in enabledModules.indexed) ...<Widget>[
                        if (i > 0) const Divider(height: 1, indent: 58),
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 2,
                          ),
                          leading: Icon(
                            Icons.groups_outlined,
                            color: AppColors.primary,
                          ),
                          title: Text(
                            mod.$1,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(mod.$2),
                          trailing: mod.$3 != null
                              ? const Icon(Icons.chevron_right_rounded)
                              : null,
                          onTap: mod.$3,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

/// Compact pill action used on announcement cards.
ButtonStyle _pillButton(Color bg, Color fg) => FilledButton.styleFrom(
  backgroundColor: bg,
  foregroundColor: fg,
  minimumSize: const Size(0, 38),
  padding: const EdgeInsets.symmetric(horizontal: 14),
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
  ),
  textStyle: AppButtonStyles.buttonText(fontSize: 14),
);

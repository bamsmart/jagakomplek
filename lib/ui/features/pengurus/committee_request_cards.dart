import 'dart:async';

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/note_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/payment_proof_viewer.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';

/// Requests from guards and residents that wait for a committee answer.
/// Shown both on the action center and on the section they belong to.
abstract final class CommitteeRequests {
  static List<PatrolDispute> patrolDisputes(KomplekRepository repo) => repo
      .patrolDisputes
      .where((d) => d.isApproved == null)
      .toList(growable: false);

  static List<PaymentDispute> paymentDisputes(KomplekRepository repo) => repo
      .paymentDisputes
      .where((d) => d.status == DisputeStatus.pending)
      .toList(growable: false);

  static List<CashAdvance> cashAdvances(KomplekRepository repo) => repo
      .cashAdvances
      .where(
        (a) => !a.isActive && a.approvedByUserId == null && a.remainingIdr > 0,
      )
      .toList(growable: false);

  static List<ExtraActivitySubmission> extraActivities(
    KomplekRepository repo,
  ) => repo.extraActivities
      .where((a) => a.status == ApprovalStatus.pending)
      .toList(growable: false);

  /// Leave and swap offers for shifts that have not started yet.
  static List<ShiftOffer> shiftOffers(KomplekRepository repo) {
    final now = repo.nowWib;
    final today = DateTime.utc(now.year, now.month, now.day);
    return repo.shiftOffers
        .where(
          (o) =>
              (o.status == ShiftOfferStatus.open ||
                  o.status == ShiftOfferStatus.claimed) &&
              !o.shiftDateWib.isBefore(today),
        )
        .toList()
      ..sort((a, b) => a.shiftDateWib.compareTo(b.shiftDateWib));
  }

  static String guardName(KomplekRepository repo, String? guardId) =>
      repo.guards.where((g) => g.id == guardId).firstOrNull?.fullName ??
      'Satpam';
}

void _showResult(
  ScaffoldMessengerState messenger,
  AppResult<Object?> result,
  String success,
) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(result.isFailure ? result.errorOrNull!.message : success),
      ),
    );
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    super.key,
    required this.title,
    required this.lines,
    this.actions = const <Widget>[],
    this.status,
  });

  final String title;
  final List<String> lines;
  final List<Widget> actions;
  final Widget? status;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          for (final line in lines)
            if (line.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  line,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
          if (status != null) ...<Widget>[const SizedBox(height: 8), status!],
          if (actions.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ],
      ),
    ),
  );
}

/// A guard contests a round marked missed or flagged.
class PatrolDisputeCard extends StatelessWidget {
  const PatrolDisputeCard({
    super.key,
    required this.repository,
    required this.dispute,
  });

  final KomplekRepository repository;
  final PatrolDispute dispute;

  Future<void> _decide(BuildContext context, {required bool accept}) async {
    final messenger = ScaffoldMessenger.of(context);
    String? note;
    if (!accept) {
      note = await askNote(
        context,
        title: 'Tolak sanggahan ${dispute.guardName}?',
        label: 'Alasan untuk satpam',
        confirmLabel: 'Tolak sanggahan',
      );
      if (note == null) return;
    }
    final res = repository.decidePatrolDispute(
      disputeId: dispute.id,
      accept: accept,
      decisionNote: note,
    );
    _showResult(
      messenger,
      res,
      accept
          ? 'Sanggahan diterima, ronde ini tidak memotong gaji.'
          : 'Sanggahan ditolak.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final round = repository.patrolRounds
        .where((r) => r.id == dispute.roundId)
        .firstOrNull;
    final when = round == null
        ? ''
        : 'Ronde ${round.window.roundNumber}, '
              '${WibDateTime.formatDayMonthYear(round.window.windowStartWib)} '
              '${WibDateTime.formatClock(round.window.windowStartWib)} WIB';
    final decided = dispute.isApproved;
    return _RequestCard(
      key: ValueKey<String>('patrol_dispute_${dispute.id}'),
      title: 'Sanggahan ${dispute.guardName}: ${dispute.reasonCategory}',
      lines: <String>[
        when,
        dispute.explanation,
        if (dispute.decisionNote != null) 'Jawaban: ${dispute.decisionNote}',
      ],
      status: decided == null
          ? null
          : StatusPill(
              label:
                  '${decided ? 'Diterima' : 'Ditolak'}'
                  '${dispute.decidedByName == null ? '' : ' (${dispute.decidedByName})'}',
              tone: decided ? SemanticTone.success : SemanticTone.danger,
            ),
      actions: decided != null || repository.currentUser.isReadOnlyCommittee
          ? const <Widget>[]
          : <Widget>[
              if (round != null && round.photos.isNotEmpty)
                TextButton(
                  onPressed: () => AppPhotoViewerDialog.show(
                    context,
                    items: buildPatrolGalleryItems(
                      photos: round.photos,
                      checkpoints: repository.checkpoints,
                    ),
                  ),
                  child: Text(context.l10n.reqViewPhotos(round.photos.length)),
                ),
              OutlinedButton(
                style: AppButtonStyles.destructiveOutlined(),
                onPressed: () => unawaited(_decide(context, accept: false)),
                child: Text(context.l10n.reqKeepDeduction),
              ),
              FilledButton(
                onPressed: () => unawaited(_decide(context, accept: true)),
                child: Text(context.l10n.reqAcceptDispute),
              ),
            ],
    );
  }
}

/// A resident contests a rejected transfer proof (W12).
class PaymentDisputeCard extends StatelessWidget {
  const PaymentDisputeCard({
    super.key,
    required this.repository,
    required this.dispute,
  });

  final KomplekRepository repository;
  final PaymentDispute dispute;

  Future<void> _decide(BuildContext context, {required bool accept}) async {
    final messenger = ScaffoldMessenger.of(context);
    String? note;
    if (accept) {
      final ok = await askConfirm(
        context,
        title: 'Terima sanggahan Rumah ${dispute.houseLabel}?',
        message:
            'Bukti bayar ini kembali ke antrean verifikasi untuk diperiksa ulang. Tagihan belum menjadi lunas.',
        confirmLabel: 'Periksa ulang',
      );
      if (!ok) return;
    } else {
      note = await askNote(
        context,
        title: 'Tolak sanggahan Rumah ${dispute.houseLabel}?',
        label: 'Alasan untuk warga',
        helperText: 'Contoh: uang belum masuk di mutasi sampai hari ini.',
        confirmLabel: 'Tolak sanggahan',
      );
      if (note == null) return;
    }
    final res = repository.decidePaymentDispute(
      disputeId: dispute.id,
      accept: accept,
      decisionNote: note,
    );
    _showResult(
      messenger,
      res,
      accept
          ? 'Bukti kembali ke antrean verifikasi.'
          : 'Jawaban dikirim ke warga.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final payment = repository.payments
        .where((p) => p.id == dispute.paymentId)
        .firstOrNull;
    return _RequestCard(
      key: ValueKey<String>('payment_dispute_${dispute.id}'),
      title: 'Sanggahan bukti bayar · Rumah ${dispute.houseLabel}',
      lines: <String>[
        if (payment != null)
          '${RupiahFormatter.format(payment.totalTransferIdr)} · '
              '${payment.months.map((m) => m.shortLabel).join(', ')}',
        if (payment?.rejectionReason != null)
          'Ditolak karena: ${payment!.rejectionReason}',
        'Kata warga: ${dispute.reason}',
      ],
      actions: <Widget>[
        if (payment != null &&
            (payment.proofStoragePath != null ||
                payment.proofImageBytes != null))
          TextButton(
            onPressed: () => unawaited(
              showPaymentProof(
                context,
                payment,
                (bytes) => <PhotoGalleryItem>[
                  PhotoGalleryItem(
                    title: 'Bukti transfer · Rumah ${dispute.houseLabel}',
                    imageBytes: bytes,
                    accentIcon: Icons.receipt_long_rounded,
                  ),
                ],
              ),
            ),
            child: Text(context.l10n.reqViewProof),
          ),
        if (!repository.currentUser.isReadOnlyCommittee) ...<Widget>[
          OutlinedButton(
            style: AppButtonStyles.destructiveOutlined(),
            onPressed: () => unawaited(_decide(context, accept: false)),
            child: Text(context.l10n.reqReject),
          ),
          FilledButton(
            onPressed: () => unawaited(_decide(context, accept: true)),
            child: Text(context.l10n.reqRecheckProof),
          ),
        ],
      ],
    );
  }
}

/// A guard's leave or swap request.
class ShiftOfferCard extends StatelessWidget {
  const ShiftOfferCard({
    super.key,
    required this.repository,
    required this.offer,
    this.onPickStandIn,
  });

  final KomplekRepository repository;
  final ShiftOffer offer;

  /// Opens the stand-in picker for a request nobody has taken yet.
  final void Function(ShiftAssignment slot)? onPickStandIn;

  @override
  Widget build(BuildContext context) {
    final claimed = offer.status == ShiftOfferStatus.claimed;
    final canDecide =
        repository.currentUser.canManageGuards &&
        !repository.currentUser.isReadOnlyCommittee;
    final slot = repository.shiftAssignments
        .where((a) => a.id == offer.assignmentId)
        .firstOrNull;
    return _RequestCard(
      key: ValueKey<String>('shift_offer_${offer.id}'),
      title:
          '${offer.shiftConfig.label} · ${WibDateTime.formatDayMonthYear(offer.shiftDateWib)}',
      lines: <String>[
        offer.reason,
        if (claimed)
          'Pengganti: ${CommitteeRequests.guardName(repository, offer.claimedByGuardId)}',
      ],
      status: claimed
          ? null
          : const StatusPill(
              label: 'Belum ada pengganti',
              tone: SemanticTone.warning,
            ),
      actions: !canDecide
          ? const <Widget>[]
          : <Widget>[
              if (claimed)
                FilledButton(
                  onPressed: () => _showResult(
                    ScaffoldMessenger.of(context),
                    repository.approveShiftOffer(offer.id),
                    'Pengganti shift disetujui.',
                  ),
                  child: Text(context.l10n.reqApprove),
                )
              else if (slot != null && onPickStandIn != null)
                OutlinedButton(
                  onPressed: () => onPickStandIn!(slot),
                  child: Text(context.l10n.reqAssignStandIn),
                ),
            ],
    );
  }
}

/// A guard's cash advance request.
class CashAdvanceRequestCard extends StatelessWidget {
  const CashAdvanceRequestCard({
    super.key,
    required this.repository,
    required this.advance,
  });

  final KomplekRepository repository;
  final CashAdvance advance;

  Future<void> _approve(BuildContext context, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await askConfirm(
      context,
      title: 'Setujui kasbon $name?',
      message:
          '${RupiahFormatter.format(advance.amountIdr)} dicatat sebagai uang keluar dari kas dan dipotong dari gaji berikutnya.',
      confirmLabel: 'Setujui kasbon',
    );
    if (!ok) return;
    _showResult(
      messenger,
      repository.approveCashAdvance(advance.id),
      'Kasbon $name disetujui.',
    );
  }

  Future<void> _reject(BuildContext context, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    final reason = await askNote(
      context,
      title: 'Tolak kasbon $name?',
      label: 'Alasan untuk satpam',
      confirmLabel: 'Tolak kasbon',
    );
    if (reason == null) return;
    _showResult(
      messenger,
      repository.rejectCashAdvance(advance.id, reason),
      'Kasbon $name ditolak.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = CommitteeRequests.guardName(repository, advance.guardId);
    final canDecide =
        repository.currentUser.canVerifyPayments &&
        !repository.currentUser.isReadOnlyCommittee;
    return _RequestCard(
      key: ValueKey<String>('cash_advance_${advance.id}'),
      title: 'Kasbon $name: ${RupiahFormatter.format(advance.amountIdr)}',
      lines: <String>[
        advance.reason,
        if (!canDecide) 'Menunggu keputusan bendahara atau ketua.',
      ],
      actions: !canDecide
          ? const <Widget>[]
          : <Widget>[
              OutlinedButton(
                style: AppButtonStyles.destructiveOutlined(),
                onPressed: () => unawaited(_reject(context, name)),
                child: Text(context.l10n.reqReject),
              ),
              FilledButton(
                onPressed: () => unawaited(_approve(context, name)),
                child: Text(context.l10n.reqApproveCashAdvance),
              ),
            ],
    );
  }
}

/// A guard's extra activity with its before and after photos.
class ExtraActivityRequestCard extends StatelessWidget {
  const ExtraActivityRequestCard({
    super.key,
    required this.repository,
    required this.activity,
  });

  final KomplekRepository repository;
  final ExtraActivitySubmission activity;

  void _decide(BuildContext context, {required bool approve}) => _showResult(
    ScaffoldMessenger.of(context),
    repository.decideExtraActivity(activityId: activity.id, approve: approve),
    approve
        ? 'Disetujui, +${activity.pointsAwarded} poin.'
        : 'Aktivitas ditolak.',
  );

  @override
  Widget build(BuildContext context) {
    final photos = <PhotoGalleryItem>[
      if (activity.beforePhotoBytes != null || activity.beforePhotoPath != null)
        PhotoGalleryItem(
          title: 'Sebelum · ${activity.activityType}',
          imageBytes: activity.beforePhotoBytes,
          storageBucket: StorageBuckets.patrolPhotos,
          storagePath: activity.beforePhotoPath,
          badgeLabel: 'Sebelum',
          badgeTone: SemanticTone.neutral,
        ),
      if (activity.afterPhotoBytes != null || activity.afterPhotoPath != null)
        PhotoGalleryItem(
          title: 'Sesudah · ${activity.activityType}',
          imageBytes: activity.afterPhotoBytes,
          storageBucket: StorageBuckets.patrolPhotos,
          storagePath: activity.afterPhotoPath,
          badgeLabel: 'Sesudah',
        ),
    ];
    return _RequestCard(
      key: ValueKey<String>('extra_activity_${activity.id}'),
      title: 'Aktivitas tambahan: ${activity.activityType}',
      lines: <String>[
        '${CommitteeRequests.guardName(repository, activity.guardId)} · '
            '${WibDateTime.formatDayMonthYear(activity.activityDateWib)}',
        activity.notes,
      ],
      actions: <Widget>[
        if (photos.isNotEmpty)
          TextButton(
            onPressed: () => AppPhotoViewerDialog.show(context, items: photos),
            child: Text(context.l10n.reqViewPhotos(photos.length)),
          ),
        if (!repository.currentUser.isReadOnlyCommittee) ...<Widget>[
          OutlinedButton(
            style: AppButtonStyles.destructiveOutlined(),
            onPressed: () => _decide(context, approve: false),
            child: Text(context.l10n.reqReject),
          ),
          FilledButton(
            onPressed: () => _decide(context, approve: true),
            child: Text(context.l10n.reqApprovePoints(activity.pointsAwarded)),
          ),
        ],
      ],
    );
  }
}

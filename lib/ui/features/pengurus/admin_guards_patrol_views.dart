import 'dart:async';

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_portrait.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_schedule_days.dart';
import 'package:jaga_komplek/ui/core/widgets/note_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/check_in_point_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_request_cards.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_analytics_view.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_management_pages.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_readiness_actions.dart';
import 'package:jaga_komplek/ui/features/pengurus/patrol_qr_stickers_view.dart';
import 'package:jaga_komplek/ui/features/pengurus/recent_check_in_selfies.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// P09-Jadwal-shift + P10-Monitoring-patroli + P11-Detail-patroli + P12..P14 + P27.
class AdminGuardsAndPatrolSection extends StatefulWidget {
  const AdminGuardsAndPatrolSection({
    super.key,
    required this.repository,
    this.nav,
    this.initialSubTab,
  });

  final KomplekRepository repository;
  final AppNavigationController? nav;
  final String? initialSubTab;

  @override
  State<AdminGuardsAndPatrolSection> createState() =>
      _AdminGuardsAndPatrolSectionState();
}

class _AdminGuardsAndPatrolSectionState
    extends State<AdminGuardsAndPatrolSection> {
  late _GuardSubTab _subTab;

  @override
  void initState() {
    super.initState();
    _subTab = _parseSubTab(
      widget.initialSubTab ?? widget.nav?.adminGuardSubTab,
    );
  }

  @override
  void didUpdateWidget(AdminGuardsAndPatrolSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final requested = widget.initialSubTab ?? widget.nav?.adminGuardSubTab;
    if (requested != null) {
      final parsed = _parseSubTab(requested);
      if (parsed != _subTab) {
        setState(() => _subTab = parsed);
      }
    }
  }

  static _GuardSubTab _parseSubTab(String? raw) {
    return switch (raw) {
      'satpam' => _GuardSubTab.satpam,
      'jadwal' => _GuardSubTab.jadwal,
      'patroli' => _GuardSubTab.patroli,
      'analitik' => _GuardSubTab.analitik,
      'penilaian' => _GuardSubTab.penilaian,
      _ => _GuardSubTab.patroli,
    };
  }

  Future<void> _changeGuardPhoto(BuildContext context, GuardProfile g) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await pickGuardFacePhoto(
        context,
        mediaOcrService: widget.repository.mediaOcrService,
        hasPhoto:
            g.photoBytes != null ||
            (g.photoUrl != null && g.photoUrl!.isNotEmpty),
      );
      if (bytes == null || !mounted) return;
      final res = widget.repository.setGuardPhoto(
        guardId: g.id,
        photoBytes: bytes.isEmpty ? null : bytes,
      );
      final isCloud = !widget.repository.isDemoMode;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            res.isFailure
                ? res.errorOrNull!.message
                : bytes.isEmpty
                ? (isCloud
                      ? 'Menghapus foto ${g.fullName} di server…'
                      : 'Foto ${g.fullName} dihapus.')
                : (isCloud
                      ? 'Menyimpan foto ${g.fullName} ke server…'
                      : 'Foto ${g.fullName} tampil di beranda warga saat bertugas.'),
          ),
        ),
      );
    } on MediaOcrException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Rounds shown at once; older ones appear on request so the page stays
  /// light on a phone.
  static const int _roundPageSize = 20;
  int _visibleRounds = _roundPageSize;

  Future<void> _recordPaperLogbook(
    BuildContext context,
    PatrolRound round,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final note = await askNote(
      context,
      title: 'Catat dari buku kertas?',
      message:
          'Ronde ${round.window.roundNumber} akan dihitung lengkap. Pastikan ada paraf satpam di buku patroli.',
      label: 'Catatan buku patroli',
      helperText: 'Contoh: keliling jam 22.10, paraf Pak Budi.',
      confirmLabel: 'Simpan',
    );
    if (note == null) return;
    final res = widget.repository.recordPaperLogbookFallback(
      roundId: round.id,
      note: note,
    );
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          res.isFailure
              ? res.errorOrNull!.message
              : 'Input buku patroli kertas tersimpan.',
        ),
      ),
    );
  }

  Future<void> _recordPayroll(
    BuildContext context,
    GuardProfile guard,
    BillingMonth period,
  ) async {
    final repo = widget.repository;
    final messenger = ScaffoldMessenger.of(context);
    final slip = repo.payslipFor(guard.id, period);
    String rupiah(int v) => RupiahFormatter.format(v);
    final ok = await askConfirm(
      context,
      title: 'Catat gaji ${guard.fullName}?',
      message: <String>[
        'Gaji ${period.fullName}: ${rupiah(slip.netPayIdr)}',
        '',
        'Pokok (masuk ${_fmtShifts(slip.attendedShifts)}/${_fmtShifts(slip.scheduledShifts)} shift): ${rupiah(slip.proratedBaseIdr)}',
        if (slip.extraShiftsIdr > 0)
          'Shift pengganti: ${rupiah(slip.extraShiftsIdr)}',
        if (slip.bonusIdr > 0) 'Bonus poin: ${rupiah(slip.bonusIdr)}',
        if (slip.patrolDeductionAppliedIdr > 0)
          'Potongan ronde: -${rupiah(slip.patrolDeductionAppliedIdr)}',
        if (slip.cashAdvanceDeductionIdr > 0)
          'Potongan kasbon: -${rupiah(slip.cashAdvanceDeductionIdr)}',
        '',
        'Uang keluar ini langsung tercatat di kas komplek dan tidak bisa dicatat dua kali.',
      ].join('\n'),
      confirmLabel: 'Catat sudah dibayar',
    );
    if (!ok) return;
    final res = repo.recordPayrollPaid(guard.id, period);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          res.isFailure
              ? res.errorOrNull!.message
              : 'Gaji ${guard.fullName} dicatat sudah dibayar.',
        ),
      ),
    );
  }

  Future<void> _newPin(BuildContext context, GuardProfile g) async {
    final messenger = ScaffoldMessenger.of(context);
    final res = await showSetGuardPinDialog(
      context,
      repository: widget.repository,
      guard: g,
    );
    if (!context.mounted || res == null) return;
    if (res.isFailure) {
      messenger.showSnackBar(SnackBar(content: Text(res.errorOrNull!.message)));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: AppDialogTitle(title: 'PIN baru ${g.fullName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SelectableText(
              res.valueOrNull!,
              key: const ValueKey<String>('admin_new_pin_text'),
              style: AppTypography.mono(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Berikan langsung ke satpam. PIN ini hanya tampil sekali; PIN lama tidak berlaku lagi.',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Sudah dicatat'),
          ),
        ],
      ),
    );
  }

  /// Tap on a schedule slot: pick who guards that shift (a stand-in).
  Future<void> _pickStandIn(BuildContext context, ShiftAssignment slot) async {
    final repo = widget.repository;
    final messenger = ScaffoldMessenger.of(context);
    final session = AppSessionScope.maybeOf(context);
    final blocker = repo.shiftReassignBlocker(slot);
    if (blocker != null) {
      messenger.showSnackBar(SnackBar(content: Text(blocker)));
      return;
    }
    final guards = repo.guards.where((g) => g.isActive).toList()
      ..sort((a, b) {
        // Cadangan first: they are the usual stand-ins.
        final t = b.guardType.index.compareTo(a.guardType.index);
        return t != 0 ? t : a.fullName.compareTo(b.fullName);
      });
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: <Widget>[
            Text(
              'Siapa yang jaga ${slot.shiftConfig.label}, '
              '${GuardScheduleDays.formatDay(slot.shiftDateWib)}?',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Satpam yang dipilih bisa langsung masuk shift ini di HP pos.',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            for (final g in guards)
              ListTile(
                key: ValueKey<String>('stand_in_option_${g.id}'),
                contentPadding: EdgeInsets.zero,
                leading: GuardPortrait(
                  initials: g.initials,
                  photoBytes: g.photoBytes,
                  photoUrl: g.photoUrl,
                  size: 40,
                  viewerTitle: g.fullName,
                ),
                title: Text(g.fullName),
                subtitle: Text(
                  g.guardType == GuardType.permanent ? 'Tetap' : 'Cadangan',
                ),
                trailing: g.id == slot.guardId
                    ? const StatusPill(
                        label: 'Terjadwal',
                        tone: SemanticTone.success,
                      )
                    : null,
                onTap: () => Navigator.of(ctx).pop(g.id),
              ),
          ],
        ),
      ),
    );
    if (picked == null || picked == slot.guardId || !context.mounted) return;
    final res = await assignShiftStandIn(
      repository: repo,
      session: session,
      slot: slot,
      guardId: picked,
    );
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          res.isFailure
              ? res.errorOrNull!.message
              : '${_guardName(repo, picked)} jaga ${slot.shiftConfig.label}, '
                    '${GuardScheduleDays.formatDay(slot.shiftDateWib)}.',
        ),
      ),
    );
  }

  String _guardName(KomplekRepository repo, String guardId) {
    for (final g in repo.guards) {
      if (g.id == guardId) return g.fullName;
    }
    return 'Satpam';
  }

  /// Weeks away from the current one in the schedule card (0 = this week).
  int _weekOffset = 0;

  Widget _weekScheduleCard(KomplekRepository repo) {
    final now = repo.nowWib;
    final today = DateTime.utc(now.year, now.month, now.day);
    final monday = today
        .subtract(Duration(days: today.weekday - 1))
        .add(Duration(days: 7 * _weekOffset));
    final sunday = monday.add(const Duration(days: 6));
    final hasAny = repo.shiftAssignments.any((a) => a.isPublished);
    return AppSurfaceCard(
      key: const ValueKey<String>('admin_week_schedule_card'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'Jadwal satpam per minggu',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                key: const ValueKey<String>('schedule_prev_week_btn'),
                tooltip: 'Minggu sebelumnya',
                onPressed: () => setState(() => _weekOffset--),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              IconButton(
                key: const ValueKey<String>('schedule_next_week_btn'),
                tooltip: 'Minggu berikutnya',
                onPressed: () => setState(() => _weekOffset++),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          Text(
            '${GuardScheduleDays.formatDay(monday)} sampai '
            '${GuardScheduleDays.formatDay(sunday)}'
            '${_weekOffset == 0 ? ' (minggu ini)' : ''}. '
            'Ketuk nama untuk menunjuk pengganti.',
            key: const ValueKey<String>('schedule_week_label'),
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          if (!hasAny)
            Text(
              'Jadwal belum diterbitkan. Buka halaman Terbitkan Jadwal untuk membuat jadwal shift.',
              key: const ValueKey<String>('schedule_empty_text'),
              style: TextStyle(fontSize: 14, color: AppColors.warningText),
            )
          else
            GuardScheduleDays(
              repository: repo,
              firstDay: monday,
              dayCount: 7,
              onSlotTap: (slot) => unawaited(_pickStandIn(context, slot)),
              dayLabel: (d) => d == today
                  ? 'Hari ini, ${GuardScheduleDays.formatDay(d)}'
                  : GuardScheduleDays.formatDay(d),
            ),
        ],
      ),
    );
  }

  Future<void> _lockRatings(BuildContext context, BillingMonth period) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await askConfirm(
      context,
      title: 'Kunci nilai ${period.label}?',
      message:
          'Setelah dikunci, nilai bulan ini tidak bisa diubah lagi dan dipakai untuk slip gaji.',
      confirmLabel: 'Kunci nilai',
    );
    if (!ok) return;
    final res = widget.repository.lockMonthlyGuardRatings(period);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          res.isFailure
              ? res.errorOrNull!.message
              : 'Nilai ${period.label} dikunci untuk slip gaji.',
        ),
      ),
    );
  }

  /// Coordinator's stars for one guard, next to what the residents gave.
  Widget _ratingCard(
    KomplekRepository repo,
    GuardProfile g,
    BillingMonth period, {
    required bool readOnly,
  }) {
    final rating = repo.guardRatings
        .where((r) => r.guardId == g.id && r.periodMonth == period)
        .firstOrNull;
    final coordinator = rating?.coordinatorStars ?? 0;
    final rated = repo.hasGuardRating(g.id, period);
    final calc = rated && rating != null
        ? repo.financeEngine.calculateRatingMultiplier(
            rating: rating,
            config: repo.config,
          )
        : null;
    final locked = repo.isRatingMonthLocked(period);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppSurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              calc == null
                  ? '${g.fullName} · Belum dinilai'
                  : '${g.fullName} · Nilai akhir ${calc.finalScore} ★ (${calc.multiplier}x)',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            Text(
              '${rating?.citizenStars.length ?? 0} suara warga · '
              '${coordinator > 0 ? 'Koordinator $coordinator ★' : 'Koordinator belum menilai'}',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            // Latest resident comments for this guard.
            for (final c
                in (rating?.citizenComments ?? const <String>[]).reversed.take(
                  3,
                ))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '“$c”',
                  style: TextStyle(
                    fontSize: 14,
                    fontStyle: FontStyle.italic,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            if (!readOnly && !locked) ...<Widget>[
              const SizedBox(height: 8),
              DropdownButtonFormField<double>(
                key: ValueKey<String>('coordinator_rating_${g.id}'),
                initialValue: _starChoices.contains(coordinator)
                    ? coordinator
                    : null,
                decoration: InputDecoration(
                  labelText: context.l10n.coordinatorRatingLabel,
                ),
                items: <DropdownMenuItem<double>>[
                  for (final stars in _starChoices)
                    DropdownMenuItem<double>(
                      value: stars,
                      child: Text('$stars ★'),
                    ),
                ],
                onChanged: (stars) {
                  if (stars == null) return;
                  final res = repo.updateCoordinatorRating(
                    guardId: g.id,
                    month: period,
                    stars: stars,
                  );
                  if (res.isFailure) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(res.errorOrNull!.message)),
                    );
                  }
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  static const List<double> _starChoices = <double>[
    5,
    4.5,
    4,
    3.5,
    3,
    2.5,
    2,
    1.5,
    1,
  ];

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final period = repo.lastClosedPayrollMonth;
    final isReadOnly = repo.currentUser.isReadOnlyCommittee;
    final canPayGuards = repo.currentUser.canVerifyPayments && !isReadOnly;
    final offers = CommitteeRequests.shiftOffers(repo);
    final advances = CommitteeRequests.cashAdvances(repo);
    // Ronde yang belum waktunya tidak perlu diperiksa.
    final rounds =
        repo.patrolRounds
            .where(
              (r) =>
                  r.photos.isNotEmpty ||
                  !r.window.windowStartWib.isAfter(repo.nowWib),
            )
            .toList()
          ..sort(
            (a, b) =>
                b.window.windowStartWib.compareTo(a.window.windowStartWib),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children:
              <_GuardSubTab>[
                _GuardSubTab.patroli,
                _GuardSubTab.jadwal,
                _GuardSubTab.satpam,
                _GuardSubTab.analitik,
                _GuardSubTab.penilaian,
              ].map((t) {
                return ChoiceChip(
                  label: Text(t.label),
                  selected: _subTab == t,
                  onSelected: (_) => setState(() => _subTab = t),
                );
              }).toList(),
        ),
        const SizedBox(height: 12),
        if (_subTab == _GuardSubTab.patroli) ...<Widget>[
          const Text(
            'Monitoring patroli gang & sanggahan (P10 / P11)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (final d in CommitteeRequests.patrolDisputes(repo))
            PatrolDisputeCard(repository: repo, dispute: d),
          if (rounds.isEmpty)
            AppSurfaceCard(
              child: Text(
                'Belum ada ronde patroli yang tercatat.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final r in rounds.take(_visibleRounds))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppSurfaceCard(
                borderColor:
                    r.status == PatrolRoundStatus.flagged ||
                        r.status == PatrolRoundStatus.missed
                    ? AppColors.warningBorder
                    : AppColors.border,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'Ronde ${r.window.roundNumber} · ${_guardName(repo, r.guardId)}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusPill(
                          label: r.status.label,
                          tone:
                              r.status == PatrolRoundStatus.valid ||
                                  r.status == PatrolRoundStatus.excusedIncident
                              ? SemanticTone.success
                              : SemanticTone.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${WibDateTime.formatDayMonthYear(r.window.windowStartWib)} · ${r.photos.length} foto · ${WibDateTime.formatClock(r.window.windowStartWib)}–${WibDateTime.formatClock(r.window.toleranceEndWib)} WIB',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (r.flagReason != null)
                      Text(
                        r.flagReason!,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.dangerText,
                        ),
                      ),
                    if (r.photos.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 10),
                      Builder(
                        builder: (context) {
                          final galleryItems = buildPatrolGalleryItems(
                            photos: r.photos,
                            checkpoints: repo.checkpoints,
                          );
                          final cpNames = <String, String>{
                            for (final cp in repo.checkpoints) cp.id: cp.name,
                          };
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              SizedBox(
                                height: 90,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: r.photos.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 8),
                                  itemBuilder: (_, idx) {
                                    final p = r.photos[idx];
                                    return AppPhotoThumbnail(
                                      width: 106,
                                      height: 90,
                                      imageBytes: p.imageBytes,
                                      storageBucket:
                                          StorageBuckets.patrolPhotos,
                                      storagePath: p.storagePath,
                                      label:
                                          cpNames[p.checkpointId] ??
                                          p.checkpointId,
                                      subtitle:
                                          '${WibDateTime.formatClock(p.clientCapturedAtWib)} WIB',
                                      badgeLabel: '#${idx + 1}',
                                      badgeTone: p.isFlagged
                                          ? SemanticTone.warning
                                          : SemanticTone.success,
                                      showZoomHint: false,
                                      onTap: () => AppPhotoViewerDialog.show(
                                        context,
                                        items: galleryItems,
                                        initialIndex: idx,
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 6),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: () => AppPhotoViewerDialog.show(
                                    context,
                                    items: galleryItems,
                                  ),
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    'Lihat semua foto (${r.photos.length})',
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                    if (!isReadOnly &&
                        (r.status == PatrolRoundStatus.missed ||
                            r.status == PatrolRoundStatus.flagged)) ...<Widget>[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: ValueKey<String>('paper_logbook_btn_${r.id}'),
                        onPressed: () =>
                            unawaited(_recordPaperLogbook(context, r)),
                        icon: const Icon(Icons.menu_book_outlined, size: 16),
                        label: Text(context.l10n.paperLogbookBtn),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (rounds.length > _visibleRounds)
            TextButton(
              key: const ValueKey<String>('show_older_rounds_btn'),
              onPressed: () => setState(() => _visibleRounds += _roundPageSize),
              child: Text(context.l10n.showOlderRoundsBtn),
            ),
          for (final d
              in repo.patrolDisputes
                  .where((d) => d.isApproved != null)
                  .take(_roundPageSize))
            PatrolDisputeCard(repository: repo, dispute: d),
        ] else if (_subTab == _GuardSubTab.jadwal) ...<Widget>[
          _weekScheduleCard(repo),
          const SizedBox(height: 12),
          if (repo.currentUser.canManageGuards)
            AppSurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Text(
                    'Atur & terbitkan jadwal shift',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Susun urutan satpam, pilih tanggal mulai berlaku, dan terbitkan jadwal di halaman khusus.',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  AppPrimaryButton(
                    key: const ValueKey<String>(
                      'open_publish_schedule_page_btn',
                    ),
                    label: 'Terbitkan jadwal',
                    icon: Icons.calendar_month_rounded,
                    onPressed: () {
                      final nav = widget.nav;
                      if (nav != null) {
                        nav.push(AppRoute.pengurusTerbitkanJadwal);
                        return;
                      }
                      unawaited(
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => AdminPublishScheduleView(
                              repository: repo,
                              nav: AppNavigationController(
                                initialRoute: AppRoute.pengurusTerbitkanJadwal,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          const Text(
            'Izin, tukar shift & pengajuan kasbon (P14)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (offers.isEmpty && advances.isEmpty)
            AppSurfaceCard(
              child: Text(
                'Tidak ada pengajuan yang menunggu.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final o in offers)
            ShiftOfferCard(
              repository: repo,
              offer: o,
              onPickStandIn: (slot) => unawaited(_pickStandIn(context, slot)),
            ),
          for (final adv in advances)
            CashAdvanceRequestCard(repository: repo, advance: adv),
        ] else if (_subTab == _GuardSubTab.satpam) ...<Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Daftar satpam & slip gaji ${period.fullName} (P12/P13)',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (repo.currentUser.canManageGuards) ...<Widget>[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('admin_add_guard_btn'),
                  onPressed: () {
                    final nav = widget.nav;
                    if (nav != null) {
                      nav.push(AppRoute.pengurusTambahSatpam);
                      return;
                    }
                    unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => AdminAddGuardView(
                            repository: repo,
                            nav: AppNavigationController(
                              initialRoute: AppRoute.pengurusTambahSatpam,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.person_add_outlined, size: 16),
                  label: const Text('Tambah satpam'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('admin_pos_qr_btn'),
                  onPressed: () {
                    final nav = widget.nav;
                    if (nav != null) {
                      nav.push(AppRoute.pengurusQrHpPos);
                      return;
                    }
                    unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => AdminPosQrView(
                            repository: repo,
                            nav: AppNavigationController(
                              initialRoute: AppRoute.pengurusQrHpPos,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                  label: const Text('Buat QR HP Pos'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('admin_check_in_point_btn'),
                  onPressed: () =>
                      unawaited(showCheckInPointSheet(context, repo)),
                  icon: const Icon(Icons.place_rounded, size: 16),
                  label: Text(context.l10n.apRulesTitle),
                ),
                if (repo.config.featureFlags.qrCheckpoint)
                  OutlinedButton.icon(
                    key: const ValueKey<String>('admin_patrol_qr_btn'),
                    onPressed: () =>
                        unawaited(PatrolQrStickersView.open(context, repo)),
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                    label: Text(context.l10n.qrStickersTitle),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Catatan internal pengurus: potongan ronde terlewat dibatasi maks ${repo.config.missedRoundDeductionCapPercent}% gaji pokok.',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          RecentCheckInSelfies(repository: repo),
          for (final g in repo.guards)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Builder(
                builder: (context) {
                  // Computed from schedule + check-ins + patrol rounds.
                  final slip = repo.payslipFor(g.id, period);
                  final recap = repo.attendanceRecapFor(g.id, period);
                  final paid = repo.isPayslipPaid(g.id, period);

                  return AppSurfaceCard(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            GuardPortrait(
                              initials: g.initials,
                              photoBytes: g.photoBytes,
                              photoUrl: g.photoUrl,
                              size: 48,
                              viewerTitle: g.fullName,
                            ),
                            TextButton(
                              key: Key('guard_photo_edit_${g.id}'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 32),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                textStyle: AppButtonStyles.buttonText(
                                  fontSize: 14,
                                  weight: FontWeight.w600,
                                ),
                              ),
                              onPressed: () => _changeGuardPhoto(context, g),
                              child: Text(
                                g.photoBytes == null ? 'Tambah foto' : 'Ubah',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                g.fullName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '${guardTypeAndPayLabel(g)} · '
                                '${g.phoneMode == GuardPhoneMode.personal ? 'HP pribadi' : 'HP pos'}',
                                key: ValueKey<String>(
                                  'guard_pay_label_${g.id}',
                                ),
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              Text(
                                'Masuk ${_fmtShifts(recap.attendedShifts)}/${_fmtShifts(recap.scheduledShifts)} shift'
                                '${recap.extraShifts > 0 ? ' +${_fmtShifts(recap.extraShifts)} pengganti' : ''}'
                                ' · Ronde ${recap.validPatrolRounds} valid, ${recap.missedPatrolRounds} terlewat'
                                '${recap.absentShifts > 0 ? ' · ${_fmtShifts(recap.absentShifts)} tidak masuk' : ''}',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              Text(
                                'Bersih: ${RupiahFormatter.format(slip.netPayIdr)} · Bonus ${RupiahFormatter.format(slip.bonusIdr)} · Potongan ${RupiahFormatter.format(slip.patrolDeductionAppliedIdr)}',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: <Widget>[
                                  if (repo
                                      .currentUser
                                      .canManageGuards) ...<Widget>[
                                    OutlinedButton(
                                      key: ValueKey<String>(
                                        'admin_guard_edit_btn_${g.id}',
                                      ),
                                      onPressed: () => unawaited(
                                        showEditGuardDialog(context, repo, g),
                                      ),
                                      child: const Text('Ubah'),
                                    ),
                                    OutlinedButton(
                                      key: ValueKey<String>(
                                        'admin_guard_delete_btn_${g.id}',
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppColors.dangerText,
                                      ),
                                      onPressed: () => unawaited(
                                        showDeleteOrDeactivateGuardDialog(
                                          context,
                                          repo,
                                          g,
                                        ),
                                      ),
                                      child: Text(
                                        !g.isActive
                                            ? 'Kelola'
                                            : (repo.hasActiveGuardSchedule(g.id)
                                                  ? 'Nonaktifkan'
                                                  : 'Hapus'),
                                      ),
                                    ),
                                  ],
                                  if (repo.currentUser.canManageGuards ||
                                      repo.currentUser.canVerifyPayments)
                                    OutlinedButton(
                                      key: ValueKey<String>(
                                        'admin_guard_rate_btn_${g.id}',
                                      ),
                                      onPressed: () => unawaited(
                                        showGuardRateDialog(context, repo, g),
                                      ),
                                      child: const Text('Gaji'),
                                    ),
                                  if (repo.currentUser.canManageGuards &&
                                      !repo.isDemoMode &&
                                      g.isActive &&
                                      g.phoneMode == GuardPhoneMode.personal)
                                    OutlinedButton(
                                      key: ValueKey<String>(
                                        'admin_guard_new_link_btn_${g.id}',
                                      ),
                                      onPressed: () => unawaited(
                                        showRenewGuardLinkDialog(
                                          context,
                                          repo,
                                          g,
                                        ),
                                      ),
                                      child: Text(
                                        context.l10n.guardNewLinkButton,
                                      ),
                                    ),
                                  if (repo.currentUser.canManageGuards &&
                                      g.phoneMode == GuardPhoneMode.postShared)
                                    OutlinedButton(
                                      key: ValueKey<String>(
                                        'admin_guard_pin_btn_${g.id}',
                                      ),
                                      onPressed: () =>
                                          unawaited(_newPin(context, g)),
                                      child: const Text('Atur PIN'),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              if (paid)
                                const StatusPill(
                                  label: 'Sudah dibayar',
                                  tone: SemanticTone.success,
                                )
                              else if (canPayGuards)
                                OutlinedButton(
                                  key: ValueKey<String>(
                                    'admin_guard_pay_btn_${g.id}',
                                  ),
                                  onPressed: () => unawaited(
                                    _recordPayroll(context, g, period),
                                  ),
                                  child: Text(context.l10n.markPaidBtn),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ] else if (_subTab == _GuardSubTab.penilaian) ...<Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'Penilaian koordinator & aktivitas (P27)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              FilledButton(
                key: const ValueKey<String>('lock_ratings_btn'),
                onPressed: isReadOnly || repo.isRatingMonthLocked(period)
                    ? null
                    : () => unawaited(_lockRatings(context, period)),
                child: Text(
                  repo.isRatingMonthLocked(period) ? 'Terkunci' : 'Kunci nilai',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Nilai bulan ${period.fullName} menentukan pengali bonus di slip gaji.',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          for (final g in repo.guards.where((g) => g.isActive))
            _ratingCard(repo, g, period, readOnly: isReadOnly),
          for (final act in CommitteeRequests.extraActivities(repo))
            ExtraActivityRequestCard(repository: repo, activity: act),
        ] else if (_subTab == _GuardSubTab.analitik) ...<Widget>[
          GuardAnalyticsView(repository: repo),
        ],
      ],
    );
  }
}

String _fmtShifts(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// D-08: sub-tab Satpam & Patroli memakai enum, bukan string.
enum _GuardSubTab {
  patroli('Patroli'),
  jadwal('Jadwal'),
  satpam('Satpam & Slip gaji'),
  analitik('Analitik'),
  penilaian('Penilaian');

  const _GuardSubTab(this.label);

  final String label;
}

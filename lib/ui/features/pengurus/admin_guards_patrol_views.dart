import 'dart:async';

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_portrait.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_schedule_days.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_analytics_view.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_management_pages.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_readiness_actions.dart';
import 'package:jaga_komplek/ui/features/pengurus/patrol_qr_stickers_view.dart';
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

  /// Local-only features (izin/tukar, kasbon, sanggahan, penilaian, catat
  /// bayar) are not saved on the server yet, so production hides them for
  /// now instead of showing buttons whose result disappears on reload.
  bool get _showLocalOnlyTools => widget.repository.isDemoMode;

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

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final period = repo.lastClosedPayrollMonth;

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
                if (_showLocalOnlyTools) _GuardSubTab.penilaian,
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
          for (final r in repo.patrolRounds)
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
                      '${r.photos.length} foto · ${WibDateTime.formatClock(r.window.windowStartWib)}–${WibDateTime.formatClock(r.window.toleranceEndWib)} WIB',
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
                    if (_showLocalOnlyTools &&
                        (r.status == PatrolRoundStatus.missed ||
                            r.status == PatrolRoundStatus.flagged)) ...<Widget>[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          final res = repo.recordPaperLogbookFallback(
                            roundId: r.id,
                            note: 'Ditandatangani di buku patroli pos',
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                res.isFailure
                                    ? res.errorOrNull!.message
                                    : 'Input buku patroli kertas tersimpan.',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.menu_book_outlined, size: 16),
                        label: const Text('Catat dari buku kertas (Task 4.27)'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          for (final d in repo.patrolDisputes)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Sanggahan ${d.guardName}: ${d.reasonCategory}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(d.explanation, style: const TextStyle(fontSize: 14)),
                    const SizedBox(height: 8),
                    if (d.isApproved == null)
                      Row(
                        children: <Widget>[
                          OutlinedButton(
                            style: AppButtonStyles.destructiveOutlined(),
                            onPressed: () {
                              repo.decidePatrolDispute(
                                disputeId: d.id,
                                accept: false,
                              );
                            },
                            child: const Text('Tetap dipotong'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () {
                              repo.decidePatrolDispute(
                                disputeId: d.id,
                                accept: true,
                              );
                            },
                            child: const Text('Terima sanggahan'),
                          ),
                        ],
                      )
                    else
                      StatusPill(
                        label: d.isApproved!
                            ? 'Diterima (${d.decidedByName})'
                            : 'Ditolak (${d.decidedByName})',
                        tone: d.isApproved!
                            ? SemanticTone.success
                            : SemanticTone.danger,
                      ),
                  ],
                ),
              ),
            ),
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
          if (_showLocalOnlyTools) ...<Widget>[
            const Text(
              'Izin, tukar shift & pengajuan kasbon (P14)',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            for (final o in repo.shiftOffers)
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
                              '${o.shiftConfig.label} · ${WibDateTime.formatDayMonthYear(o.shiftDateWib)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              o.reason,
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (o.status == ShiftOfferStatus.claimed)
                        FilledButton(
                          onPressed: () => repo.approveShiftOffer(o.id),
                          child: const Text('Setujui'),
                        )
                      else
                        StatusPill(
                          label: o.status == ShiftOfferStatus.approved
                              ? 'Disetujui'
                              : 'Terbuka',
                          tone: o.status == ShiftOfferStatus.approved
                              ? SemanticTone.success
                              : SemanticTone.warning,
                        ),
                    ],
                  ),
                ),
              ),
            for (final adv in repo.cashAdvances.where(
              (a) =>
                  !a.isActive &&
                  a.approvedByUserId == null &&
                  a.remainingIdr > 0,
            ))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppSurfaceCard(
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Kasbon ${_guardName(repo, adv.guardId)}: ${RupiahFormatter.format(adv.amountIdr)} (${adv.reason})',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      FilledButton(
                        onPressed: () {
                          final res = repo.approveCashAdvance(adv.id);
                          if (res.isFailure) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(res.errorOrNull!.message)),
                            );
                          }
                        },
                        child: const Text('Setujui kasbon'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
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
                              if (!_showLocalOnlyTools)
                                const SizedBox.shrink()
                              else if (paid)
                                const StatusPill(
                                  label: 'Sudah dibayar',
                                  tone: SemanticTone.success,
                                )
                              else
                                OutlinedButton(
                                  onPressed: () {
                                    final res = repo.recordPayrollPaid(
                                      g.id,
                                      period,
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          res.isFailure
                                              ? res.errorOrNull!.message
                                              : 'Gaji ${g.fullName} dicatat sudah dibayar.',
                                        ),
                                      ),
                                    );
                                  },
                                  child: const Text('Catat bayar'),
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
                onPressed: () {
                  final res = repo.lockMonthlyGuardRatings(period);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        res.isFailure
                            ? res.errorOrNull!.message
                            : 'Nilai ${period.label} dikunci untuk slip gaji.',
                      ),
                    ),
                  );
                },
                child: Text(
                  repo.isRatingMonthLocked(period) ? 'Terkunci' : 'Kunci nilai',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final r in repo.guardRatings)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppSurfaceCard(
                child: Builder(
                  builder: (context) {
                    final g = repo.guards
                        .where((e) => e.id == r.guardId)
                        .firstOrNull;
                    if (g == null) return const SizedBox.shrink();
                    final calc = repo.financeEngine.calculateRatingMultiplier(
                      rating: r,
                      config: repo.config,
                    );
                    return Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '${g.fullName} · Nilai akhir ${calc.finalScore} ★ (${calc.multiplier}x)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '${r.citizenStars.length} suara warga · Koordinator ${r.coordinatorStars} ★',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              // Latest resident comments for this guard.
                              for (final c in r.citizenComments.reversed.take(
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
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Naikkan nilai koordinator',
                          onPressed: repo.isRatingMonthLocked(period)
                              ? null
                              : () {
                                  final next = (r.coordinatorStars + 0.1).clamp(
                                    1.0,
                                    5.0,
                                  );
                                  repo.updateCoordinatorRating(
                                    guardId: g.id,
                                    month: period,
                                    stars: double.parse(
                                      next.toStringAsFixed(1),
                                    ),
                                  );
                                },
                          icon: const Icon(Icons.star_rate_outlined),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          for (final act in repo.extraActivities.where(
            (a) => a.status == ApprovalStatus.pending,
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
                            'Aktivitas tambahan: ${act.activityType}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            act.notes,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton(
                      onPressed: () {
                        repo.decideExtraActivity(
                          activityId: act.id,
                          approve: true,
                        );
                      },
                      child: const Text('Setujui +5'),
                    ),
                  ],
                ),
              ),
            ),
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

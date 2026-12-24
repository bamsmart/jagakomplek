import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/clock_integrity.dart';
import 'package:jaga_komplek/core/utils/geo_math.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/patrol_qr_code.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_portrait.dart';
import 'package:jaga_komplek/ui/core/widgets/language_picker.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/privacy_policy_link.dart';
import 'package:jaga_komplek/ui/core/widgets/push_activation_card.dart';
import 'package:jaga_komplek/ui/core/widgets/sign_out_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_picker.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_readiness_actions.dart';
import 'package:jaga_komplek/ui/features/satpam/guard_pin_confirm.dart';
import 'package:jaga_komplek/ui/features/satpam/patrol_qr_scan_page.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Satpam.dc.html: Dark shift header with live window countdown, online/offline
/// sync status pill, gang patrol progress (2/3), large 76px green primary CTA
/// (`Foto Gang Kenanga`), points/rating summary, and quick operation tiles.
class SatpamHomeView extends StatelessWidget {
  const SatpamHomeView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final guard = repository.currentGuard;
    if (guard == null) {
      return _NoActiveGuardScaffold(nav: nav);
    }
    final activeRound = repository.latestRoundFor(guard.id);
    final roundPhotos = activeRound?.photos ?? const <PatrolPhotoCapture>[];
    final roundLabel = activeRound == null
        ? l10n.noRoundYet
        : l10n.patrolRoundLabel(activeRound.window.roundNumber);
    final attendance = repository.activeAttendanceFor(guard.id);
    ShiftAssignment? assignment;
    for (final a in repository.shiftAssignments) {
      if (a.id == attendance?.assignmentId) assignment = a;
    }
    final shiftLabel = assignment == null
        ? l10n.notCheckedInShift
        : '${assignment.shiftConfig.label} (${WibDateTime.formatClock(assignment.startWib)}–${WibDateTime.formatClock(assignment.endWib)})';
    final remaining = assignment?.endWib.difference(repository.nowWib);
    final remainingLabel = remaining == null || remaining.isNegative
        ? l10n.notOnDuty
        : '${remaining.inHours} jam ${remaining.inMinutes % 60} mnt tersisa';
    final checkpoints = repository.checkpoints;
    final minPhotos = repository.config.patrolMinPhotosPerCheckpoint;

    final completedCheckpoints = checkpoints.where((cp) {
      final count = roundPhotos.where((p) => p.checkpointId == cp.id).length;
      return count >= minPhotos;
    }).toList();

    final Checkpoint? nextCheckpoint = checkpoints.isEmpty
        ? null
        : checkpoints.firstWhere(
            (cp) => !completedCheckpoints.any((done) => done.id == cp.id),
            orElse: () => checkpoints.last,
          );

    final isOnline = repository.syncQueue.isOnline;
    final pendingSync = repository.syncQueue.pendingCount;

    final totalPoints = repository.pointLedger
        .where((p) => p.guardId == guard.id)
        .fold<int>(0, (s, p) => s + p.pointsDelta);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: AppBarTitle(l10n.guardPostTitle),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: ActionChip(
              key: const ValueKey<String>('satpam_sync_pill'),
              avatar: Icon(
                isOnline ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                size: 16,
                color: isOnline ? AppColors.successText : AppColors.warningText,
              ),
              backgroundColor: isOnline
                  ? AppColors.successBg
                  : AppColors.warningBg,
              side: BorderSide(
                color:
                    (isOnline ? AppColors.successText : AppColors.warningText)
                        .withAlpha(45),
              ),
              label: Text(
                isOnline
                    ? (pendingSync > 0 ? 'Sinkronkan ($pendingSync)' : 'Online')
                    : 'Offline · $pendingSync antre',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: isOnline
                      ? AppColors.successText
                      : AppColors.warningText,
                  fontFeatures: AppTypography.tabular,
                ),
              ),
              onPressed: () {
                HapticFeedback.selectionClick();
                if (isOnline) {
                  repository.syncQueue.setOnline(false);
                } else {
                  unawaited(repository.requestOfflineFlush(forceOnline: true));
                }
              },
            ),
          ),
        ],
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[
                      AppColors.darkInk,
                      AppColors.darkInkElevated,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
                  border: Border.all(color: AppColors.darkBorder),
                  boxShadow: AppShadows.heroDark,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${guard.fullName} · $shiftLabel',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textOnDarkMuted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.darkSurfaceSecondary,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.pill,
                              ),
                              border: Border.all(color: AppColors.darkBorder),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: AppColors.onlineDot,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    remainingLabel,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.accent,
                                      fontFeatures: AppTypography.tabular,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      roundLabel,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${completedCheckpoints.length} dari ${checkpoints.length} gang selesai (min $minPhotos foto/gang)',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textOnDarkMuted,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (final cp in checkpoints) ...<Widget>[
                      Builder(
                        builder: (context) {
                          final cpPhotos = roundPhotos
                              .where((p) => p.checkpointId == cp.id)
                              .toList();
                          final photoCount = cpPhotos.length;
                          final done = photoCount >= minPhotos;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Material(
                              color: AppColors.darkSurfaceSecondary,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.r(12),
                              ),
                              child: InkWell(
                                key: ValueKey<String>('gang_row_${cp.id}'),
                                borderRadius: BorderRadius.circular(
                                  AppSpacing.r(12),
                                ),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  if (cpPhotos.isEmpty) {
                                    nav.openPatrolCamera(checkpointId: cp.id);
                                  } else {
                                    _showGangPhotosSheet(
                                      context: context,
                                      checkpoint: cp,
                                      photos: cpPhotos,
                                      minPhotos: minPhotos,
                                      onTakeMore: () {
                                        Navigator.of(context).pop();
                                        nav.openPatrolCamera(
                                          checkpointId: cp.id,
                                        );
                                      },
                                    );
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                      AppSpacing.r(12),
                                    ),
                                    border: Border.all(
                                      color: done
                                          ? AppColors.onlineDot.withAlpha(64)
                                          : AppColors.darkBorder,
                                    ),
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      Container(
                                        width: 24,
                                        height: 24,
                                        decoration: BoxDecoration(
                                          color: done
                                              ? AppColors.onlineDot.withAlpha(
                                                  36,
                                                )
                                              : Colors.transparent,
                                          shape: BoxShape.circle,
                                          border: done
                                              ? null
                                              : Border.all(
                                                  color: AppColors.accent,
                                                  width: 1.5,
                                                ),
                                        ),
                                        child: Icon(
                                          done
                                              ? Icons.check_rounded
                                              : Icons.camera_alt_outlined,
                                          size: 14,
                                          color: done
                                              ? AppColors.onlineDot
                                              : AppColors.accent,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Text(
                                              cp.name,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              photoCount > 0
                                                  ? 'Ketuk untuk lihat foto'
                                                  : 'Ketuk untuk ambil foto',
                                              style: TextStyle(
                                                color:
                                                    AppColors.textOnDarkMuted,
                                                fontSize: 14,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (photoCount > 0) ...<Widget>[
                                        Icon(
                                          Icons.photo_library_outlined,
                                          size: 15,
                                          color: AppColors.onlineDot,
                                        ),
                                        const SizedBox(width: 4),
                                      ],
                                      Text(
                                        '$photoCount/$minPhotos foto',
                                        style: TextStyle(
                                          color: done
                                              ? AppColors.onlineDot
                                              : AppColors.accent,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: AppTypography.tabular,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        size: 18,
                                        color: AppColors.textOnDarkMuted,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
                  boxShadow: AppShadows.heroPrimary,
                ),
                child: Material(
                  color: nextCheckpoint == null
                      ? AppColors.border
                      : AppColors.primary,
                  borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
                  child: InkWell(
                    key: const ValueKey<String>('satpam_foto_patroli_btn'),
                    borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
                    onTap: nextCheckpoint == null
                        ? null
                        : () {
                            HapticFeedback.lightImpact();
                            nav.openPatrolCamera(
                              checkpointId: nextCheckpoint.id,
                            );
                          },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 76),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: Colors.white.withAlpha(32),
                                borderRadius: BorderRadius.circular(
                                  AppSpacing.r(13),
                                ),
                              ),
                              child: const Icon(
                                Icons.camera_alt_rounded,
                                color: Colors.white,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Flexible(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    nextCheckpoint == null
                                        ? l10n.noCheckpointsYet
                                        : completedCheckpoints.length ==
                                              checkpoints.length
                                        ? l10n.roundCompleteLabel(roundLabel)
                                        : l10n.photoCheckpointBtn(
                                            nextCheckpoint.name,
                                          ),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    nextCheckpoint == null
                                        ? l10n.askAdminAddCheckpoint
                                        : 'Min. $minPhotos foto · jam dan lokasi otomatis',
                                    style: TextStyle(
                                      color: AppColors.primaryTint,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              if (repository.activeEmergencyAlert != null) ...<Widget>[
                AppPressable(
                  onTap: () {
                    HapticFeedback.heavyImpact();
                    nav.push(AppRoute.satpamDarurat);
                  },
                  borderRadius: BorderRadius.circular(AppSpacing.r(18)),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.dangerCard,
                      borderRadius: BorderRadius.circular(AppSpacing.r(18)),
                      boxShadow: AppShadows.heroCrimson,
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                l10n.activeEmergencyAlarmBadge,
                                style: TextStyle(
                                  color: AppColors.dangerOnCardMuted,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                ),
                              ),
                              Text(
                                'Rumah ${repository.activeEmergencyAlert!.houseLabel} · Ketuk untuk tangani',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right, color: Colors.white),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              Row(
                children: <Widget>[
                  Expanded(
                    child: AppPressable(
                      onTap: () => nav.push(AppRoute.satpamPoin),
                      borderRadius: BorderRadius.circular(AppSpacing.r(18)),
                      child: AppSurfaceCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Poin bulan ini',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$totalPoints poin',
                              style: AppTypography.kpiValue(
                                color: AppColors.primary,
                                fontSize: 22,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppPressable(
                      onTap: () => nav.push(AppRoute.satpamPoin),
                      borderRadius: BorderRadius.circular(AppSpacing.r(18)),
                      child: AppSurfaceCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Rating warga',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '4,6 ★ (1,2x)',
                              style: AppTypography.kpiValue(fontSize: 20),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _ShiftEndCard(
                repository: repository,
                nav: nav,
                guard: guard,
                assignment: attendance == null ? null : assignment,
              ),
              const SizedBox(height: 14),
              AppSurfaceCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Column(
                  children: <Widget>[
                    _SatpamMenuRow(
                      icon: Icons.calendar_month_rounded,
                      title: l10n.guardMenuShiftSchedule,
                      onTap: () => nav.push(AppRoute.satpamJadwal),
                    ),
                    const Divider(),
                    _SatpamMenuRow(
                      icon: Icons.history_rounded,
                      title: l10n.guardMenuPatrolHistory,
                      onTap: () => nav.push(AppRoute.satpamRiwayatPatroli),
                    ),
                    const Divider(),
                    _SatpamMenuRow(
                      icon: Icons.home_outlined,
                      title: l10n.guardMenuEntrustedHouses,
                      onTap: () => nav.push(AppRoute.satpamRumahTitipan),
                    ),
                    const Divider(),
                    _SatpamMenuRow(
                      icon: Icons.build_circle_outlined,
                      title: l10n.guardMenuComplaints,
                      onTap: () => nav.push(AppRoute.satpamTugasKeluhan),
                    ),
                    const Divider(),
                    _SatpamMenuRow(
                      key: const ValueKey<String>('satpam_menu_aktivitas'),
                      icon: Icons.add_task_rounded,
                      title: l10n.guardMenuExtraActivity,
                      onTap: () => nav.push(AppRoute.satpamAktivitas),
                    ),
                    const Divider(),
                    _SatpamMenuRow(
                      key: const ValueKey<String>('satpam_menu_izin'),
                      icon: Icons.swap_horiz_rounded,
                      title: l10n.guardMenuShiftSwap,
                      onTap: () => nav.push(AppRoute.satpamIzin),
                    ),
                    const Divider(),
                    _SatpamMenuRow(
                      key: const ValueKey<String>('satpam_menu_slip'),
                      icon: Icons.payments_outlined,
                      title: l10n.guardMenuPayslip,
                      onTap: () => nav.push(AppRoute.satpamSlip),
                    ),
                    const Divider(),
                    _SatpamMenuRow(
                      key: const ValueKey<String>('satpam_menu_kasbon'),
                      icon: Icons.request_quote_outlined,
                      title: l10n.guardMenuCashAdvance,
                      onTap: () => nav.push(AppRoute.satpamKasbon),
                    ),
                    const Divider(),
                    _SatpamMenuRow(
                      key: const ValueKey<String>('satpam_menu_pos'),
                      icon: Icons.qr_code_scanner_rounded,
                      title: repository.config.featureFlags.bukuTamu
                          ? 'Pos gerbang: Buku tamu, Paket & Mutasi jaga'
                          : 'Pos gerbang: Paket & Mutasi jaga',
                      onTap: () => nav.push(AppRoute.satpamPos),
                    ),
                    const Divider(),
                    _SatpamMenuRow(
                      icon: Icons.local_hospital_outlined,
                      iconColor: AppColors.dangerText,
                      iconBg: AppColors.dangerSurface,
                      title: l10n.guardMenuEmergency,
                      onTap: () => nav.push(AppRoute.satpamDarurat),
                    ),
                    const Divider(),
                    _SatpamMenuRow(
                      icon: Icons.rule_rounded,
                      title: l10n.guardMenuRules,
                      onTap: () => nav.push(AppRoute.satpamAturan),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _GuardFacePhotoCard(repository: repository, guard: guard),
              if (!repository.isDemoMode &&
                  AppSessionScope.maybeOf(context)?.cloudAuth !=
                      null) ...<Widget>[
                const SizedBox(height: 12),
                PushActivationCard(
                  session: AppSessionScope.maybeOf(context)!,
                  description:
                      'Aktifkan notifikasi di HP pos/pribadi supaya alarm darurat warga, penunjukan shift, dan pengingat patroli langsung berbunyi.',
                  successMessage:
                      'Notifikasi perangkat aktif! Alarm darurat & jadwal shift akan langsung masuk.',
                ),
              ],
              const SizedBox(height: 12),
              const LanguagePickerCard(),
              const SizedBox(height: 12),
              const ThemePickerCard(),
              const SizedBox(height: 12),
              AppDangerButton(
                key: const ValueKey<String>('satpam_sign_out_btn'),
                label: l10n.guardSwitchAccountBtn,
                icon: Icons.logout_rounded,
                onPressed: () => confirmAndSignOut(
                  context,
                  nav: nav,
                  repository: repository,
                ),
              ),
              const PrivacyPolicyLink(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Akhiri shift (S01: keluar otomatis 30 menit setelah shift berakhir).
/// On duty: a button to end the shift. Off duty: a way back to check-in.
class _ShiftEndCard extends StatefulWidget {
  const _ShiftEndCard({
    required this.repository,
    required this.nav,
    required this.guard,
    required this.assignment,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;
  final GuardProfile guard;

  /// The shift the guard is on now, or null when not on duty.
  final ShiftAssignment? assignment;

  @override
  State<_ShiftEndCard> createState() => _ShiftEndCardState();
}

class _ShiftEndCardState extends State<_ShiftEndCard> {
  bool _busy = false;

  Future<void> _endShift() async {
    if (_busy) return;
    final repo = widget.repository;
    final round = repo.latestRoundFor(widget.guard.id);
    final earlyBy = widget.assignment?.endWib.difference(repo.nowWib);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: AppDialogTitle(
          title: ctx.l10n.guardEndShiftConfirmTitle,
          closeResult: false,
        ),
        content: Text(
          earlyBy != null && earlyBy.inMinutes > 15
              ? 'Shift masih ${earlyBy.inHours} jam ${earlyBy.inMinutes % 60} '
                    'menit lagi. Akhiri hanya saat serah terima dengan satpam '
                    'berikutnya atau atas izin koordinator.'
              : 'Satpam berikutnya bisa masuk shift di HP ini setelahnya.'
                    '${round == null ? '' : ' Foto patroli yang sudah diambil tetap tersimpan.'}',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const ValueKey<String>('end_shift_confirm_btn'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Akhiri shift'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    // AB-27: di HP Pos, akhir shift perlu PIN satpam itu.
    final pinOk = await confirmGuardPinIfPostPhone(
      context,
      repository: repo,
      guardId: widget.guard.id,
      guardName: widget.guard.fullName,
    );
    if (!pinOk || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final res = await endGuardShiftEverywhere(
      repository: repo,
      session: AppSessionScope.maybeOf(context),
      guardId: widget.guard.id,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          res.isFailure
              ? res.errorOrNull!.message
              : 'Shift ${widget.guard.fullName} selesai. Terima kasih.',
        ),
      ),
    );
    if (res.isSuccess && repo.currentGuard == null) {
      widget.nav.go(AppRoute.satpamMasukShift);
    }
  }

  @override
  Widget build(BuildContext context) {
    final assignment = widget.assignment;
    if (assignment == null) {
      return AppSecondaryButton(
        key: const ValueKey<String>('satpam_start_shift_btn'),
        label: 'Masuk shift',
        icon: Icons.badge_outlined,
        onPressed: () => widget.nav.push(AppRoute.satpamMasukShift),
      );
    }
    return AppSurfaceCard(
      key: const ValueKey<String>('satpam_end_shift_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Selesai jaga pukul ${WibDateTime.formatClock(assignment.endWib)} WIB',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Ketuk Akhiri shift saat serah terima. Kalau lupa, HP keluar '
            'sendiri ${KomplekRepository.guardAutoEndGrace.inMinutes} menit '
            'setelah shift berakhir.',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          AppSecondaryButton(
            key: const ValueKey<String>('satpam_end_shift_btn'),
            label: _busy ? 'Mengakhiri shift...' : 'Akhiri shift',
            icon: Icons.logout_rounded,
            onPressed: _busy ? null : () => unawaited(_endShift()),
          ),
        ],
      ),
    );
  }
}

/// S02-Kamera-patroli: Direct camera capture per checkpoint (no gallery),
/// 5-second interval & perceptual duplicate enforcement, GPS ±8m accuracy, and offline queue.
class PatrolCameraView extends StatefulWidget {
  const PatrolCameraView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<PatrolCameraView> createState() => _PatrolCameraViewState();
}

class _PatrolCameraViewState extends State<PatrolCameraView> {
  int _captureCounter = 0;
  DateTime? _lastAttemptTime;
  String? _statusMessage;
  bool _isError = false;
  bool _isCapturing = false;
  Uint8List? _lastPhotoBytes;
  String? _selectedCheckpointId;

  /// Pemindai QR patroli: isi QR / kode cadangan yang terakhir dipindai,
  /// berlaku untuk satu pos selama [_qrValidFor].
  PatrolQrCode? _qr;
  String? _qrCheckpointId;
  DateTime? _qrScannedAt;
  static const Duration _qrValidFor = Duration(minutes: 15);

  bool _qrRequiredFor(Checkpoint cp) =>
      widget.repository.config.featureFlags.qrCheckpoint &&
      !Checkpoint.isWholeComplexId(cp.id);

  /// QR yang masih berlaku untuk [cp], atau null bila perlu scan.
  PatrolQrCode? _qrFor(Checkpoint cp) {
    final at = _qrScannedAt;
    if (_qr == null || _qrCheckpointId != cp.id || at == null) return null;
    if (DateTime.now().difference(at) > _qrValidFor) return null;
    return _qr;
  }

  Future<void> _scanQr(Checkpoint target) async {
    final l10n = context.l10n;
    final raw = await PatrolQrScanPage.open(context);
    if (!mounted || raw == null) return;
    final parsed = PatrolQrCode.parse(raw);
    if (parsed == null) {
      setState(() {
        _isError = true;
        _statusMessage = l10n.patrolQrUnknown;
      });
      return;
    }
    var cp = target;
    if (!parsed.isManualCode) {
      Checkpoint? match;
      for (final c in widget.repository.checkpoints) {
        if (c.id == parsed.checkpointId) match = c;
      }
      if (match == null) {
        setState(() {
          _isError = true;
          _statusMessage = l10n.patrolQrOtherComplex;
        });
        return;
      }
      cp = match;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _qr = parsed;
      _qrCheckpointId = cp.id;
      _qrScannedAt = DateTime.now();
      if (cp.id != target.id) {
        _selectedCheckpointId = cp.id;
        _lastPhotoBytes = null;
      }
      _isError = false;
      _statusMessage = parsed.isManualCode
          ? l10n.patrolQrCodeReady(cp.name)
          : l10n.patrolQrReady(cp.name);
    });
  }

  @override
  void initState() {
    super.initState();
    _selectedCheckpointId = widget.nav.selectedPatrolCheckpointId;
    unawaited(_recoverLostPatrolPhoto());
  }

  Future<void> _recoverLostPatrolPhoto() async {
    final lost = await widget.repository.mediaOcrService.recoverLostPhoto();
    if (!mounted || lost == null || lost.bytes.isEmpty) return;
    setState(() {
      _isCapturing = true;
      _statusMessage = 'Memulihkan foto patroli terakhir...';
    });
    await _submitPatrolBytes(
      bytes: lost.bytes,
      filePath: lost.filePath,
      simulateFastTap: false,
      usedRealCamera: true,
    );
  }

  Future<void> _captureFromDeviceCamera() async {
    if (_isCapturing) return;
    setState(() {
      _isCapturing = true;
      _statusMessage = null;
    });

    try {
      final captured = await widget.repository.mediaOcrService.capturePhoto(
        maxDimension: DeviceMediaOcrService.patrolMaxDimension,
        jpegQuality: DeviceMediaOcrService.patrolJpegQuality,
      );
      if (!mounted) return;
      if (captured == null) {
        setState(() {
          _isCapturing = false;
          _isError = false;
          _statusMessage = 'Pengambilan foto dibatalkan.';
        });
        return;
      }
      await _submitPatrolBytes(
        bytes: captured.bytes,
        filePath: captured.filePath,
        simulateFastTap: false,
        usedRealCamera: true,
      );
    } on MediaOcrException catch (e) {
      if (!mounted) return;
      if (e.isPluginUnavailable && widget.repository.isDemoMode) {
        // Demo only: no native camera (web/desktop) -> simulated photo.
        // Lepas kunci dulu; _captureSimulated berhenti bila masih terkunci.
        _isCapturing = false;
        _captureSimulated(simulateDuplicate: false, simulateFastTap: false);
        return;
      }
      if (e.isPluginUnavailable) {
        setState(() {
          _isCapturing = false;
          _isError = true;
          _statusMessage =
              'Kamera tidak tersedia di perangkat ini. Gunakan HP pos (Android) atau hubungi koordinator.';
        });
        return;
      }
      setState(() {
        _isCapturing = false;
        _isError = true;
        _statusMessage = e.message;
      });
    }
  }

  PatrolRound? _activeRound() {
    final guard = widget.repository.currentGuard;
    if (guard == null) return null;
    return widget.repository.activeRoundFor(guard.id);
  }

  Checkpoint? _resolveTargetCheckpoint(PatrolRound round) {
    final checkpoints = widget.repository.checkpoints;
    if (checkpoints.isEmpty) return null;
    final minPhotos = widget.repository.config.patrolMinPhotosPerCheckpoint;
    if (_selectedCheckpointId != null) {
      for (final cp in checkpoints) {
        if (cp.id == _selectedCheckpointId) return cp;
      }
    }
    return checkpoints.firstWhere(
      (cp) =>
          round.photos.where((p) => p.checkpointId == cp.id).length < minPhotos,
      orElse: () => checkpoints.last,
    );
  }

  void _captureSimulated({
    required bool simulateDuplicate,
    required bool simulateFastTap,
  }) {
    if (_isCapturing) return;
    final round = _activeRound();
    if (round == null) {
      setState(() {
        _isCapturing = false;
        _isError = true;
        _statusMessage = 'Tidak ada ronde patroli aktif untuk Anda saat ini.';
      });
      return;
    }
    setState(() {
      _isCapturing = true;
      _statusMessage = null;
    });
    _captureCounter++;
    final Uint8List bytes;
    if (simulateDuplicate && round.photos.isNotEmpty) {
      bytes = Uint8List.fromList(utf8.encode('cp_melati-0'));
    } else {
      bytes = Uint8List.fromList(
        List<int>.generate(64, (i) => ((_captureCounter * 53 + i * 17) % 256)),
      );
    }
    unawaited(
      _submitPatrolBytes(
        bytes: bytes,
        simulateFastTap: simulateFastTap,
        usedRealCamera: false,
      ),
    );
  }

  Future<void> _submitPatrolBytes({
    required Uint8List bytes,
    String? filePath,
    required bool simulateFastTap,
    required bool usedRealCamera,
  }) async {
    final round = _activeRound();
    if (round == null) {
      setState(() {
        _isCapturing = false;
        _isError = true;
        _statusMessage = 'Tidak ada ronde patroli aktif untuk Anda saat ini.';
      });
      return;
    }
    final checkpoints = widget.repository.checkpoints;
    final minPhotos = widget.repository.config.patrolMinPhotosPerCheckpoint;

    // Real app clock at shutter time; the "fast tap" anti-cheat demo replays
    // a 2 s gap.
    final now = widget.repository.nowWib;
    final last = _lastAttemptTime;
    final captureTime = simulateFastTap && last != null
        ? last.add(const Duration(seconds: 2))
        : now;

    // Device GPS fix stamps the photo; the engine flags fixes outside the
    // checkpoint radius, low accuracy and mock locations.
    LocationFix? fix;
    try {
      fix = await widget.repository.locationService.currentFix();
    } on LocationException catch (e) {
      if (!(e.isPluginUnavailable && widget.repository.isDemoMode)) {
        if (!mounted) return;
        setState(() {
          _isCapturing = false;
          _isError = true;
          _statusMessage = e.message;
        });
        return;
      }
    }
    if (!mounted) return;
    if (fix != null && widget.repository.isDemoMode) {
      // Demo complex is fictional: ignore a real fix far away from it.
      final gpsFix = fix;
      final nearComplex = checkpoints.any(
        (cp) =>
            GeoMath.distanceMeters(
              lat1: gpsFix.latitude,
              lon1: gpsFix.longitude,
              lat2: cp.latitude,
              lon2: cp.longitude,
            ) <
            1000,
      );
      if (!nearComplex) fix = null;
    }

    var targetCheckpoint = _resolveTargetCheckpoint(round);
    if (targetCheckpoint == null) {
      setState(() {
        _isCapturing = false;
        _isError = true;
        _statusMessage =
            'Belum ada titik pos patroli. Minta pengurus menambahkannya terlebih dahulu.';
      });
      return;
    }
    final unfinished = checkpoints
        .where(
          (cp) =>
              round.photos.where((p) => p.checkpointId == cp.id).length <
              minPhotos,
        )
        .toList();
    if (_selectedCheckpointId == null && fix != null && unfinished.isNotEmpty) {
      // Prefer the unfinished gang the guard is actually standing in.
      final gpsFix = fix;
      double dist(Checkpoint cp) => GeoMath.distanceMeters(
        lat1: gpsFix.latitude,
        lon1: gpsFix.longitude,
        lat2: cp.latitude,
        lon2: cp.longitude,
      );
      final nearest = unfinished.reduce((a, b) => dist(a) <= dist(b) ? a : b);
      if (dist(nearest) <= nearest.radiusMeters) targetCheckpoint = nearest;
    }

    final resolvedCheckpoint = targetCheckpoint;
    // Audit #19: hash foto di isolate agar animasi kamera tidak patah-patah.
    final signatures = await ImageHasher.computeSignatures(bytes);
    if (!mounted) return;
    final clockSnap = ClockIntegrityMonitor.instance.capture();
    final result = widget.repository.capturePatrolPhoto(
      // Id ronde bisa berganti ke id server selama menunggu GPS.
      roundId: widget.repository.currentRoundId(round),
      checkpoint: resolvedCheckpoint,
      guardId: round.guardId,
      imageBytes: bytes,
      filePath: filePath,
      // Demo without GPS hardware only: fall back to the checkpoint position.
      latitude: fix?.latitude ?? resolvedCheckpoint.latitude,
      longitude: fix?.longitude ?? resolvedCheckpoint.longitude,
      gpsAccuracyMeters: fix?.accuracyMeters ?? 8.0,
      isMockLocation: fix?.isMocked ?? false,
      capturedAtWib: captureTime,
      deviceUptimeMs: clockSnap.monotonicUptimeMs,
      signatures: signatures,
      qrToken: _qrFor(resolvedCheckpoint)?.value,
    );

    setState(() {
      _isCapturing = false;
      if (result.isFailure) {
        _isError = true;
        _statusMessage = result.errorOrNull!.message;
      } else {
        _lastAttemptTime = captureTime;
        if (usedRealCamera) {
          _lastPhotoBytes = bytes;
        }
        _isError = false;
        final saved = result.valueOrNull!;
        _statusMessage = saved.isOfflineQueued
            ? 'Foto ${resolvedCheckpoint.name} disimpan offline (antre kirim).'
            : 'Foto ${resolvedCheckpoint.name} tersimpan (${WibDateTime.formatClock(captureTime)} WIB).';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final round = _activeRound();
    if (round == null) {
      return _NoActiveGuardScaffold(
        nav: widget.nav,
        message: widget.repository.currentGuard == null
            ? null
            : 'Tidak ada ronde patroli yang sedang buka. Ronde dibuka otomatis setiap ${widget.repository.config.patrolIntervalHours} jam selama shift Anda.',
      );
    }
    final checkpoints = widget.repository.checkpoints;
    final minPhotos = widget.repository.config.patrolMinPhotosPerCheckpoint;
    final targetCheckpoint = _resolveTargetCheckpoint(round);
    if (targetCheckpoint == null) {
      return _NoActiveGuardScaffold(
        nav: widget.nav,
        message:
            'Belum ada titik pos patroli yang diatur. Minta pengurus menambahkan minimal 1 pos patroli terlebih dahulu.',
      );
    }
    final gangPhotos = round.photos
        .where((p) => p.checkpointId == targetCheckpoint.id)
        .toList();
    final count = gangPhotos.length;
    final latestGangBytes =
        (gangPhotos.isNotEmpty ? gangPhotos.last.imageBytes : null) ??
        _lastPhotoBytes;
    final galleryItems = buildPatrolGalleryItems(
      photos: gangPhotos,
      checkpoints: checkpoints,
    );
    final needsQrScan =
        _qrRequiredFor(targetCheckpoint) && _qrFor(targetCheckpoint) == null;

    return Scaffold(
      backgroundColor: AppColors.darkInk,
      appBar: AppBar(
        backgroundColor: AppColors.darkInk,
        foregroundColor: Colors.white,
        title: AppBarTitle(
          context.l10n.patrolCameraTitle(targetCheckpoint.name),
          style: const TextStyle(color: Colors.white),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () {
            if (!widget.nav.pop()) {
              widget.nav.go(AppRoute.satpamHome);
            }
          },
        ),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Gang selector chips so satpam can jump to any gang & view its photos.
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: checkpoints.map((cp) {
                    final cpCount = round.photos
                        .where((p) => p.checkpointId == cp.id)
                        .length;
                    final cpDone = cpCount >= minPhotos;
                    final selected = cp.id == targetCheckpoint.id;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: ValueKey<String>('patrol_cp_chip_${cp.id}'),
                        selected: selected,
                        backgroundColor: AppColors.darkSurfaceSecondary,
                        selectedColor: AppColors.primary,
                        side: BorderSide(
                          color: selected
                              ? AppColors.onlineDot
                              : AppColors.darkBorder,
                        ),
                        label: Text(
                          '${cp.name} ($cpCount/$minPhotos)',
                          style: TextStyle(
                            color: selected
                                ? AppColors.onPrimary
                                : (cpDone
                                      ? AppColors.onlineDot
                                      : AppColors.textOnDarkMuted),
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onSelected: (_) {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _selectedCheckpointId = cp.id;
                            _lastPhotoBytes = null;
                          });
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                height: 220,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: AppColors.darkSurfaceSecondary,
                  borderRadius: BorderRadius.circular(AppSpacing.r(20)),
                  border: Border.all(color: AppColors.darkBorder),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    if (isDecodableImageBytes(latestGangBytes))
                      Image.memory(
                        latestGangBytes!,
                        // Decode at preview size, not 1600 px: ~0.5 MB RAM instead of ~7 MB.
                        cacheWidth: 720,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    Container(
                      color: isDecodableImageBytes(latestGangBytes)
                          ? Colors.black.withAlpha(115)
                          : Colors.transparent,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            count >= minPhotos
                                ? Icons.check_circle_rounded
                                : Icons.camera_enhance_outlined,
                            size: 48,
                            color: AppColors.onlineDot,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '${targetCheckpoint.name} ($count/$minPhotos foto)',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.repository.syncQueue.isOnline
                                ? 'GPS akurat ±8 m · Kamera langsung (tanpa galeri)'
                                : 'Mode offline aktif · Foto diantrekan aman',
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
              ),
              const SizedBox(height: 14),
              if (_statusMessage != null) ...<Widget>[
                StatusPill(
                  label: _statusMessage!,
                  tone: _isError ? SemanticTone.danger : SemanticTone.success,
                ),
                const SizedBox(height: 12),
              ],
              if (needsQrScan) ...<Widget>[
                Text(
                  context.l10n.patrolQrNeeded(targetCheckpoint.name),
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
                const SizedBox(height: 10),
                AppPrimaryButton(
                  key: const ValueKey<String>('patrol_scan_qr_btn'),
                  height: 64,
                  icon: Icons.qr_code_scanner_rounded,
                  label: context.l10n.patrolQrScanButton,
                  onPressed: _isCapturing
                      ? null
                      : () => unawaited(_scanQr(targetCheckpoint)),
                ),
              ] else ...<Widget>[
                AppPrimaryButton(
                  key: const ValueKey<String>('patrol_shutter_btn'),
                  height: 64,
                  icon: Icons.camera_alt,
                  label: _isCapturing
                      ? 'Membuka kamera...'
                      : 'Ambil foto patroli',
                  onPressed: _isCapturing ? null : _captureFromDeviceCamera,
                ),
                if (_qrRequiredFor(targetCheckpoint))
                  TextButton.icon(
                    key: const ValueKey<String>('patrol_rescan_qr_btn'),
                    onPressed: _isCapturing
                        ? null
                        : () => unawaited(_scanQr(targetCheckpoint)),
                    icon: Icon(
                      Icons.qr_code_scanner_rounded,
                      color: AppColors.onlineDot,
                    ),
                    label: Text(
                      context.l10n.patrolQrRescan,
                      style: TextStyle(color: AppColors.onlineDot),
                    ),
                  ),
              ],
              if (gangPhotos.isNotEmpty) ...<Widget>[
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Foto tersimpan di ${targetCheckpoint.name} (${gangPhotos.length})',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => AppPhotoViewerDialog.show(
                        context,
                        items: galleryItems,
                      ),
                      child: Text(
                        'Lihat semua',
                        style: TextStyle(color: AppColors.onlineDot),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 120,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: gangPhotos.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, idx) {
                      final p = gangPhotos[idx];
                      return AppPhotoThumbnail(
                        key: ValueKey<String>(
                          'patrol_thumb_${p.clientOperationId}',
                        ),
                        width: 132,
                        height: 120,
                        imageBytes: p.imageBytes,
                        storageBucket: StorageBuckets.patrolPhotos,
                        storagePath: p.storagePath,
                        label: '${targetCheckpoint.name} #${idx + 1}',
                        subtitle:
                            '${WibDateTime.formatClock(p.clientCapturedAtWib)} WIB',
                        badgeLabel: '#${idx + 1}',
                        badgeTone: p.isFlagged
                            ? SemanticTone.warning
                            : SemanticTone.success,
                        onTap: () => AppPhotoViewerDialog.show(
                          context,
                          items: galleryItems,
                          initialIndex: idx,
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (widget.repository.isDemoMode) ...<Widget>[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _isCapturing
                      ? null
                      : () => _captureSimulated(
                          simulateDuplicate: false,
                          simulateFastTap: true,
                        ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textOnDarkMuted,
                    side: BorderSide(color: AppColors.darkBorder),
                  ),
                  icon: const Icon(Icons.timer_off_outlined, size: 16),
                  label: const Text('Uji anti-cheat: Foto jeda < 5 detik'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    if (widget.repository.syncQueue.isOnline) {
                      widget.repository.syncQueue.setOnline(false);
                    } else {
                      unawaited(
                        widget.repository.requestOfflineFlush(
                          forceOnline: true,
                        ),
                      );
                    }
                    setState(() {});
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textOnDarkMuted,
                    side: BorderSide(color: AppColors.darkBorder),
                  ),
                  icon: const Icon(Icons.wifi_off_outlined, size: 16),
                  label: Text(
                    widget.repository.syncQueue.isOnline
                        ? 'Simulasikan sinyal hilang (Offline)'
                        : 'Sambungkan sinyal & sinkronkan (${widget.repository.syncQueue.pendingCount})',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// S10-Lapor-aktivitas: Submit extra guard activity (+5 pts, max 2/day).
class ExtraActivityView extends StatefulWidget {
  const ExtraActivityView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<ExtraActivityView> createState() => _ExtraActivityViewState();
}

class _ExtraActivityViewState extends State<ExtraActivityView> {
  String _activityType = 'Perbaiki lampu gerbang';
  final TextEditingController _notesController = TextEditingController();
  Uint8List? _beforePhotoBytes;
  Uint8List? _afterPhotoBytes;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const types = <String>[
      'Perbaiki lampu gerbang',
      'Bantu warga darurat',
      'Bersihkan pos & saluran',
      'Pengawalan tamu malam',
    ];
    final guardId = widget.repository.currentGuard?.id;
    final recentActivities = widget.repository.extraActivities
        .where((e) => guardId == null || e.guardId == guardId)
        .take(3)
        .toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: AppBarTitle(context.l10n.extraActivityTitle),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => widget.nav.pop(),
        ),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Setiap aktivitas dengan foto sebelum & sesudah mendapat +5 poin (maks 2 kali/hari).',
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: types.map((t) {
                  return ChoiceChip(
                    label: Text(t),
                    selected: _activityType == t,
                    onSelected: (_) => setState(() => _activityType = t),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _notesController,
                inputFormatters: AppInputFormatters.note,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: context.l10n.fieldShortNotes,
                  hintMaxLines: 2,
                  hintText: context.l10n.hintGateBulbExample,
                ),
              ),
              const SizedBox(height: 14),
              AppPhotoPickerCard(
                title: 'Foto sebelum aktivitas',
                subtitle: 'Ambil kondisi sebelum pengerjaan.',
                mediaOcrService: widget.repository.mediaOcrService,
                isDemoMode: widget.repository.isDemoMode,
                photoBytes: _beforePhotoBytes,
                requiredPhoto: true,
                cameraButtonKey: const ValueKey<String>(
                  'extra_activity_before_camera_btn',
                ),
                galleryButtonKey: const ValueKey<String>(
                  'extra_activity_before_gallery_btn',
                ),
                demoSeedTag: 'activity_before',
                onPhotoChanged: (bytes) =>
                    setState(() => _beforePhotoBytes = bytes),
              ),
              const SizedBox(height: 12),
              AppPhotoPickerCard(
                title: 'Foto sesudah aktivitas',
                subtitle: 'Ambil bukti hasil setelah selesai.',
                mediaOcrService: widget.repository.mediaOcrService,
                isDemoMode: widget.repository.isDemoMode,
                photoBytes: _afterPhotoBytes,
                requiredPhoto: true,
                cameraButtonKey: const ValueKey<String>(
                  'extra_activity_after_camera_btn',
                ),
                galleryButtonKey: const ValueKey<String>(
                  'extra_activity_after_gallery_btn',
                ),
                demoSeedTag: 'activity_after',
                onPhotoChanged: (bytes) =>
                    setState(() => _afterPhotoBytes = bytes),
              ),
              const SizedBox(height: 16),
              AppPrimaryButton(
                key: const ValueKey<String>('extra_activity_submit_btn'),
                label: 'Kirim laporan (+5 poin)',
                icon: Icons.check_circle_outline,
                onPressed: () {
                  if (guardId == null) {
                    _showNeedCheckIn(context);
                    return;
                  }
                  if (_beforePhotoBytes == null || _afterPhotoBytes == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Lampirkan foto sebelum dan foto sesudah terlebih dahulu.',
                        ),
                      ),
                    );
                    return;
                  }
                  final res = widget.repository.submitExtraActivity(
                    guardId: guardId,
                    activityType: _activityType,
                    notes: _notesController.text.isEmpty
                        ? _activityType
                        : _notesController.text,
                    beforePhotoBytes: _beforePhotoBytes,
                    afterPhotoBytes: _afterPhotoBytes,
                  );
                  if (res.isFailure) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(res.errorOrNull!.message)),
                    );
                    return;
                  }
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Aktivitas tercatat (+5 poin).'),
                    ),
                  );
                  widget.nav.go(AppRoute.satpamHome);
                },
              ),
              if (recentActivities.isNotEmpty) ...<Widget>[
                const SizedBox(height: 20),
                const Text(
                  'Riwayat aktivitas terbaru',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                for (final act in recentActivities)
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
                                  act.activityType,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              StatusPill(
                                label: '+${act.pointsAwarded} poin',
                                tone: SemanticTone.success,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${act.notes} · ${WibDateTime.formatDayMonthYear(act.activityDateWib)}',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (act.hasBeforeAndAfterPhotos ||
                              act.beforePhotoBytes != null ||
                              act.afterPhotoBytes != null) ...<Widget>[
                            const SizedBox(height: 8),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: AppPhotoThumbnail(
                                    height: 82,
                                    imageBytes: act.beforePhotoBytes,
                                    label: 'Foto sebelum',
                                    badgeLabel: 'Sebelum',
                                    badgeTone: SemanticTone.neutral,
                                    onTap: () => AppPhotoViewerDialog.show(
                                      context,
                                      items: <PhotoGalleryItem>[
                                        PhotoGalleryItem(
                                          title:
                                              '${act.activityType} · Sebelum',
                                          subtitle: act.notes,
                                          imageBytes: act.beforePhotoBytes,
                                          badgeLabel: 'Sebelum',
                                          badgeTone: SemanticTone.neutral,
                                        ),
                                        PhotoGalleryItem(
                                          title:
                                              '${act.activityType} · Sesudah',
                                          subtitle: act.notes,
                                          imageBytes: act.afterPhotoBytes,
                                          badgeLabel: 'Sesudah',
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: AppPhotoThumbnail(
                                    height: 82,
                                    imageBytes: act.afterPhotoBytes,
                                    label: 'Foto sesudah',
                                    badgeLabel: 'Sesudah',
                                    onTap: () => AppPhotoViewerDialog.show(
                                      context,
                                      items: <PhotoGalleryItem>[
                                        PhotoGalleryItem(
                                          title:
                                              '${act.activityType} · Sebelum',
                                          subtitle: act.notes,
                                          imageBytes: act.beforePhotoBytes,
                                          badgeLabel: 'Sebelum',
                                          badgeTone: SemanticTone.neutral,
                                        ),
                                        PhotoGalleryItem(
                                          title:
                                              '${act.activityType} · Sesudah',
                                          subtitle: act.notes,
                                          imageBytes: act.afterPhotoBytes,
                                          badgeLabel: 'Sesudah',
                                        ),
                                      ],
                                      initialIndex: 1,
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
            ],
          ),
        ),
      ),
    );
  }
}

/// S12-Ajukan-izin: Request leave, sick replacement, or swap (reserve-first candidate list).
class LeaveSwapView extends StatefulWidget {
  const LeaveSwapView({super.key, required this.repository, required this.nav});

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<LeaveSwapView> createState() => _LeaveSwapViewState();
}

class _LeaveSwapViewState extends State<LeaveSwapView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  String _requestType = 'Tukar shift';
  String? _targetGuardId;
  final TextEditingController _reasonController = TextEditingController();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final candidates =
        widget.repository.guards
            .where(
              (g) => g.id != widget.repository.currentGuard?.id && g.isActive,
            )
            .toList()
          ..sort((a, b) {
            // Reserve guards prioritized first per spec
            if (a.guardType == GuardType.reserve &&
                b.guardType != GuardType.reserve) {
              return -1;
            }
            if (a.guardType != GuardType.reserve &&
                b.guardType == GuardType.reserve) {
              return 1;
            }
            return a.fullName.compareTo(b.fullName);
          });

    final guardId = widget.repository.currentGuard?.id;
    final nextShift = guardId == null
        ? null
        : widget.repository.nextShiftForLeave(guardId);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: AppBarTitle(context.l10n.shiftSwapTitle),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => widget.nav.pop(),
        ),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppSurfaceCard(
                  key: const ValueKey<String>('leave_shift_card'),
                  child: Text(
                    guardId == null
                        ? 'Masuk shift dulu untuk mengajukan izin.'
                        : nextShift == null
                        ? 'Tidak ada shift berikutnya yang bisa diajukan.'
                        : 'Untuk shift ${nextShift.shiftConfig.label}, '
                              '${WibDateTime.formatDayMonthYear(nextShift.shiftDateWib)} '
                              'mulai ${WibDateTime.formatClock(nextShift.startWib)} WIB.',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <String>['Tukar shift', 'Izin', 'Sakit'].map((t) {
                    return ChoiceChip(
                      label: Text(t),
                      selected: _requestType == t,
                      onSelected: (_) => setState(() => _requestType = t),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Tawarkan ke pengganti (cadangan diprioritaskan)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: candidates.map((g) {
                    final label = g.guardType == GuardType.reserve
                        ? '${g.fullName} (Cadangan)'
                        : g.fullName;
                    return ChoiceChip(
                      label: Text(label),
                      selected: _targetGuardId == g.id,
                      onSelected: (picked) =>
                          setState(() => _targetGuardId = picked ? g.id : null),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _reasonController,
                  inputFormatters: AppInputFormatters.note,
                  maxLines: 3,
                  validator: (v) => AppInputValidators.validateRequiredText(
                    v,
                    fieldName: 'Alasan pengajuan',
                    minLength: 5,
                  ),
                  decoration: InputDecoration(
                    labelText: context.l10n.fieldRequestReason,
                    hintMaxLines: 2,
                    hintText: context.l10n.hintFamilyEventExample,
                  ),
                ),
                const SizedBox(height: 16),
                AppPrimaryButton(
                  label: context.l10n.submitRequestBtn,
                  icon: Icons.send_outlined,
                  onPressed: () async {
                    if (!(_formKey.currentState?.validate() ?? false)) return;
                    final guard = widget.repository.currentGuard;
                    if (guard == null) {
                      _showNeedCheckIn(context);
                      return;
                    }
                    final guardId = guard.id;
                    // AB-27: di HP Pos, izin perlu PIN satpam itu.
                    final pinOk = await confirmGuardPinIfPostPhone(
                      context,
                      repository: widget.repository,
                      guardId: guardId,
                      guardName: guard.fullName,
                    );
                    if (!pinOk || !context.mounted) return;
                    final res = widget.repository.requestLeaveOrSwap(
                      guardId: guardId,
                      requestType: _requestType,
                      reason: _reasonController.text,
                      targetGuardId: _targetGuardId,
                    );
                    if (res.isFailure) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(res.errorOrNull!.message)),
                      );
                      return;
                    }
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Pengajuan dikirim ke koordinator. Anda tetap terjadwal sampai pengganti disetujui.',
                        ),
                      ),
                    );
                    widget.nav.go(AppRoute.satpamHome);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// S16-Slip-gaji: Monthly payslip breakdown for the active guard.
/// SECURITY/PRIVACY RULE: Never show the internal 20% deduction cap rule here.
class PayslipView extends StatelessWidget {
  const PayslipView({super.key, required this.repository, required this.nav});

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final guard = repository.currentGuard;
    if (guard == null) return _NoActiveGuardScaffold(nav: nav);
    final period = repository.lastClosedPayrollMonth;
    final recap = repository.attendanceRecapFor(guard.id, period);
    final slip = repository.payslipFor(guard.id, period);
    final salaryKnown =
        slip.isPaid ||
        guard.baseSalaryIdr > 0 ||
        guard.reserveShiftRateIdr > 0 ||
        slip.baseSalaryIdr > 0;
    final ratingText = repository.hasGuardRating(guard.id, period)
        ? 'Rating ${slip.ratingScore} ★ (${slip.ratingMultiplier}x)'
        : 'Belum dinilai';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: AppBarTitle(context.l10n.payslipTitle),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => nav.pop(),
        ),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.darkInk,
                  borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${slip.guardName} · ${slip.periodMonth.label}',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textOnDarkMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      salaryKnown
                          ? RupiahFormatter.format(slip.netPayIdr)
                          : 'Gaji belum tampil',
                      style: AppTypography.amount(
                        fontSize: 30,
                        color: AppColors.amountOnDark,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${_fmtShift(slip.attendedShifts)}/${_fmtShift(slip.scheduledShifts)} shift · $ratingText\n'
                      'Ronde valid ${recap.validPatrolRounds} · terlewat ${recap.missedPatrolRounds} · tidak masuk ${_fmtShift(recap.absentShifts)} shift',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.onlineDot,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (!salaryKnown)
                AppSurfaceCard(
                  key: const ValueKey<String>('payslip_unknown_salary'),
                  child: Text(
                    'Rincian gaji tidak tampil di HP Pos atau belum diisi pengurus. Tanyakan ke pengurus atau buka dari HP pribadi Anda.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              else ...<Widget>[
                StatusPill(
                  label: slip.isPaid
                      ? 'Sudah dibayar'
                      : 'Perkiraan, belum dibayar',
                  tone: slip.isPaid
                      ? SemanticTone.success
                      : SemanticTone.warning,
                ),
                const SizedBox(height: 10),
                AppSurfaceCard(
                  child: Column(
                    children: <Widget>[
                      _SlipRow(
                        label: context.l10n.proportionalBaseSalary,
                        value: RupiahFormatter.format(slip.proratedBaseIdr),
                      ),
                      _SlipRow(
                        label:
                            'Shift tambahan (${slip.extraShiftsCount.toStringAsFixed(0)} shift)',
                        value: RupiahFormatter.format(
                          slip.extraShiftsIdr,
                          includePlusSign: true,
                        ),
                      ),
                      _SlipRow(
                        label:
                            'Bonus poin (${slip.rawPoints} poin × ${slip.ratingMultiplier}x)',
                        value: RupiahFormatter.format(
                          slip.bonusIdr,
                          includePlusSign: true,
                        ),
                      ),
                      _SlipRow(
                        label: context.l10n.patrolDeduction,
                        value: RupiahFormatter.format(
                          -slip.patrolDeductionAppliedIdr,
                        ),
                        isNegative: slip.patrolDeductionAppliedIdr > 0,
                      ),
                      if (slip.cashAdvanceDeductionIdr > 0)
                        _SlipRow(
                          label: 'Potongan kasbon',
                          value: RupiahFormatter.format(
                            -slip.cashAdvanceDeductionIdr,
                          ),
                          isNegative: true,
                        ),
                      const Divider(height: 20),
                      _SlipRow(
                        label: context.l10n.netTakeHomePay,
                        value: RupiahFormatter.format(slip.netPayIdr),
                        bold: true,
                      ),
                      if (slip.carryOverCashAdvanceIdr > 0)
                        _SlipRow(
                          label: 'Sisa kasbon',
                          value: RupiahFormatter.format(
                            slip.carryOverCashAdvanceIdr,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SlipRow extends StatelessWidget {
  const _SlipRow({
    required this.label,
    required this.value,
    this.isNegative = false,
    this.bold = false,
  });

  final String label;
  final String value;
  final bool isNegative;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: bold ? 15 : 14,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: bold ? 16 : 14,
              fontWeight: FontWeight.w800,
              color: isNegative ? AppColors.dangerText : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Gate operations: Guestbook QR check, Packages pickup code, and Shift Handover Logbook.
class GateOperationsView extends StatefulWidget {
  const GateOperationsView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<GateOperationsView> createState() => _GateOperationsViewState();
}

class _GateOperationsViewState extends State<GateOperationsView> {
  final TextEditingController _logNotesController = TextEditingController();

  @override
  void dispose() {
    _logNotesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showGuestLog = widget.repository.config.featureFlags.bukuTamu;
    final guests = widget.repository.guestVisits;
    final packages = widget.repository.packages;
    final logs = widget.repository.logbookEntries;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: AppBarTitle(context.l10n.gateAndLogbookTitle),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => widget.nav.pop(),
        ),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (showGuestLog) ...<Widget>[
                const Text(
                  'Buku tamu hari ini',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                for (final g in guests)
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
                                  '${g.guestName} · Rumah ${g.targetHouseLabel}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  '${g.purpose} · Plat ${g.plateNormalized ?? '-'}',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (g.status == GuestVisitStatus.allowed)
                            const StatusPill(
                              label: 'Diizinkan',
                              tone: SemanticTone.success,
                            )
                          else
                            FilledButton(
                              onPressed: () =>
                                  widget.repository.allowGuestVisit(g.id),
                              child: const Text('Cocok'),
                            ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
              const Text(
                'Titipan paket di pos',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              for (final p in packages)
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
                                'Rumah ${p.houseLabel} · ${p.recipientName}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'Kode ambil: ${p.pickupCode}',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (p.status == PackageStatus.pickedUp)
                          const StatusPill(
                            label: 'Sudah diambil',
                            tone: SemanticTone.success,
                          )
                        else
                          OutlinedButton(
                            onPressed: () => widget.repository
                                .markPackagePickedUp(p.id, p.recipientName),
                            child: const Text('Serahkan'),
                          ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              const Text(
                'Buku mutasi jaga & inventaris pos',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _logNotesController,
                inputFormatters: AppInputFormatters.note,
                decoration: InputDecoration(
                  labelText: context.l10n.fieldAddLogbookNote,
                  hintMaxLines: 2,
                  hintText: context.l10n.hintLogbookExample,
                ),
              ),
              const SizedBox(height: 8),
              AppSecondaryButton(
                label: context.l10n.saveToLogbookBtn,
                icon: Icons.edit_note,
                height: 44,
                onPressed: () {
                  if (_logNotesController.text.trim().isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Tulis catatan jaga terlebih dahulu.'),
                      ),
                    );
                    return;
                  }
                  widget.repository.createLogbookEntry(
                    guardName:
                        widget.repository.currentGuard?.fullName ?? 'Satpam',
                    notes: _logNotesController.text,
                    inventorySummary: 'HT (2) Baik · Senter (2) Baik',
                  );
                  _logNotesController.clear();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Catatan tersimpan di buku mutasi.'),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              for (final log in logs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '${log.guardName} · ${WibDateTime.formatClock(log.occurredAtWib)} WIB',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(log.notes),
                        if (log.inventorySummary != null)
                          Text(
                            log.inventorySummary!,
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
          ),
        ),
      ),
    );
  }
}

/// Lets the guard set the face photo residents see while they are on duty.
class _GuardFacePhotoCard extends StatelessWidget {
  const _GuardFacePhotoCard({required this.repository, required this.guard});

  final KomplekRepository repository;
  final GuardProfile guard;

  Future<void> _change(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await pickGuardFacePhoto(
        context,
        mediaOcrService: repository.mediaOcrService,
        hasPhoto: guard.photoBytes != null,
      );
      if (bytes == null) return;
      final res = repository.setGuardPhoto(
        guardId: guard.id,
        photoBytes: bytes.isEmpty ? null : bytes,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            res.isFailure
                ? res.errorOrNull!.message
                : bytes.isEmpty
                ? 'Foto profil dihapus.'
                : 'Foto profil diperbarui. Warga melihatnya saat Anda bertugas.',
          ),
        ),
      );
    } on MediaOcrException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto = guard.photoBytes != null;
    return AppSurfaceCard(
      child: Row(
        children: <Widget>[
          GuardPortrait(
            initials: guard.initials,
            photoBytes: guard.photoBytes,
            size: 52,
            viewerTitle: guard.fullName,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Foto wajah untuk warga',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  'Tampil di beranda warga selama Anda bertugas, supaya warga kenal wajah satpamnya.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            key: const Key('satpam_face_photo_button'),
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.transparent,
            ),
            onPressed: () => _change(context),
            child: Text(hasPhoto ? 'Ganti' : 'Pasang'),
          ),
        ],
      ),
    );
  }
}

class _SatpamMenuRow extends StatelessWidget {
  const _SatpamMenuRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.iconColor,
    this.iconBg,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final Color? iconColor;
  final Color? iconBg;

  @override
  Widget build(BuildContext context) {
    final iconColor = this.iconColor ?? AppColors.primary;
    final iconBg = this.iconBg ?? AppColors.primarySoft;
    return InkWell(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      borderRadius: BorderRadius.circular(AppSpacing.r(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: <Widget>[
            AppTintedIcon(
              icon: icon,
              iconColor: iconColor,
              backgroundColor: iconBg,
              size: 36,
              iconSize: 18,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// Shown on guard screens when nobody has checked in on this device.
class _NoActiveGuardScaffold extends StatelessWidget {
  const _NoActiveGuardScaffold({required this.nav, this.message});

  final AppNavigationController nav;
  final String? message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: AppBarTitle(context.l10n.guardPostTitle),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (!nav.pop()) nav.go(AppRoute.login);
          },
        ),
      ),
      body: MobileResponsiveFrame(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: AppEmptyState(
              icon: Icons.badge_outlined,
              title: message == null
                  ? 'Belum ada yang jaga'
                  : 'Belum bisa dibuka',
              message:
                  message ??
                  'Belum ada satpam yang masuk shift di HP ini. '
                      'Masuk shift dulu untuk mulai patroli.',
              action: AppPrimaryButton(
                key: const ValueKey<String>('no_guard_checkin_btn'),
                label: message == null ? 'Masuk shift' : 'Kembali ke pos',
                icon: message == null ? Icons.login : Icons.home_outlined,
                onPressed: () => message == null
                    ? nav.push(AppRoute.satpamMasukShift)
                    : nav.go(AppRoute.satpamHome),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void _showNeedCheckIn(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Masuk shift dulu sebelum mengirim.')),
  );
}

String _fmtShift(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

void _showGangPhotosSheet({
  required BuildContext context,
  required Checkpoint checkpoint,
  required List<PatrolPhotoCapture> photos,
  required int minPhotos,
  required VoidCallback onTakeMore,
}) {
  final items = buildPatrolGalleryItems(
    photos: photos,
    checkpoints: <Checkpoint>[checkpoint],
  );
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetCtx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Foto Patroli · ${checkpoint.name}',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${photos.length} dari $minPhotos foto wajib · Ketuk foto untuk perbesar',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                StatusPill(
                  label: photos.length >= minPhotos ? 'Lengkap' : 'Sebagian',
                  tone: photos.length >= minPhotos
                      ? SemanticTone.success
                      : SemanticTone.warning,
                ),
              ],
            ),
            const SizedBox(height: 14),
            GridView.builder(
              key: ValueKey<String>('gang_photos_grid_${checkpoint.id}'),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.18,
              ),
              itemCount: photos.length,
              itemBuilder: (_, idx) {
                final p = photos[idx];
                return AppPhotoThumbnail(
                  key: ValueKey<String>(
                    'gang_sheet_thumb_${p.clientOperationId}',
                  ),
                  imageBytes: p.imageBytes,
                  storageBucket: StorageBuckets.patrolPhotos,
                  storagePath: p.storagePath,
                  label: '${checkpoint.name} #${idx + 1}',
                  subtitle:
                      '${WibDateTime.formatClock(p.clientCapturedAtWib)} WIB',
                  badgeLabel: '#${idx + 1}',
                  badgeTone: p.isFlagged
                      ? SemanticTone.warning
                      : SemanticTone.success,
                  onTap: () => AppPhotoViewerDialog.show(
                    sheetCtx,
                    items: items,
                    initialIndex: idx,
                  ),
                );
              },
            ),
            const SizedBox(height: 14),
            AppPrimaryButton(
              label: photos.length >= minPhotos
                  ? 'Tambah foto di ${checkpoint.name}'
                  : 'Lanjutkan foto ${checkpoint.name}',
              icon: Icons.camera_alt_outlined,
              onPressed: onTakeMore,
            ),
          ],
        ),
      ),
    ),
  );
}

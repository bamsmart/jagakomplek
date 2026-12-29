import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/satpam/guard_pin_confirm.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// S04-Riwayat-patroli + S15-Sanggah-potongan + S19-Foto-ditolak info.
class PatrolHistoryAndDisputeView extends StatelessWidget {
  const PatrolHistoryAndDisputeView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  void _openDisputeDialog(BuildContext context, PatrolRound round) {
    String reasonCategory = 'Hujan deras / cuaca';
    final explanationCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[explanationCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            scrollable: true,
            title: AppDialogTitle(
              title: 'Sanggah ronde ${round.window.roundNumber}',
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 6,
                  children:
                      <String>[
                        'Hujan deras / cuaca',
                        'Menangani kejadian / darurat',
                        'Kendala GPS / sinyal',
                      ].map((c) {
                        return ChoiceChip(
                          label: Text(c),
                          selected: reasonCategory == c,
                          onSelected: (_) =>
                              setModalState(() => reasonCategory = c),
                        );
                      }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: explanationCtrl,
                  inputFormatters: AppInputFormatters.note,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: ctx.l10n.fieldCoordinatorExplanation,
                    hintMaxLines: 2,
                    hintText: ctx.l10n.hintRainHelpExample,
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () {
                  final res = repository.submitPatrolDispute(
                    roundId: round.id,
                    guardId: round.guardId,
                    reasonCategory: reasonCategory,
                    explanation: explanationCtrl.text,
                  );
                  // Penjelasan yang kurang tidak menutup dialog, supaya
                  // tulisannya tidak hilang.
                  if (res.isSuccess) Navigator.of(ctx).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        res.isFailure
                            ? res.errorOrNull!.message
                            : 'Sanggahan dikirim ke Koordinator Keamanan.',
                      ),
                    ),
                  );
                },
                child: const Text('Kirim sanggahan'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final guardId = repository.currentGuard?.id;
    final rounds =
        repository.patrolRounds
            .where(
              (r) =>
                  r.guardId == guardId &&
                  (r.photos.isNotEmpty ||
                      !r.window.windowStartWib.isAfter(repository.nowWib)),
            )
            .toList()
          ..sort(
            (a, b) =>
                b.window.windowStartWib.compareTo(a.window.windowStartWib),
          );
    final disputes = repository.patrolDisputes
        .where((d) => d.guardId == guardId)
        .toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.guardMenuPatrolHistory),
        leading: AppRoundBackButton(onPressed: () => nav.pop()),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppSurfaceCard(
                borderColor: AppColors.warningBorder,
                backgroundColor: AppColors.warningBg,
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Jika foto ditolak kamera (terlalu mirip)',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Foto yang diterima sebelumnya tetap tersimpan. Ambil foto ulang dari sudut berbeda setelah jeda 5 detik.',
                      style: TextStyle(fontSize: 14),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              for (final r in rounds.take(60))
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
                                'Ronde ${r.window.roundNumber} · ${WibDateTime.formatMomentDate(r.window.windowStartWib)} · ${WibDateTime.formatClock(r.window.windowStartWib)}–${WibDateTime.formatClockZone(r.window.toleranceEndWib)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusPill(
                              label: switch (r.status) {
                                PatrolRoundStatus.valid => 'Lengkap',
                                PatrolRoundStatus.open => 'Berjalan',
                                PatrolRoundStatus.missed => 'Terlewat',
                                PatrolRoundStatus.flagged => 'Ditandai',
                                PatrolRoundStatus.disputed => 'Disanggah',
                                PatrolRoundStatus.excusedIncident =>
                                  'Dimaklumi',
                                PatrolRoundStatus.excusedWeather => 'Cuaca',
                              },
                              tone: switch (r.status) {
                                PatrolRoundStatus.valid ||
                                PatrolRoundStatus.excusedIncident ||
                                PatrolRoundStatus.excusedWeather =>
                                  SemanticTone.success,
                                PatrolRoundStatus.open ||
                                PatrolRoundStatus.disputed =>
                                  SemanticTone.warning,
                                PatrolRoundStatus.missed ||
                                PatrolRoundStatus.flagged =>
                                  SemanticTone.danger,
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${r.photos.length} foto tercatat${r.flagReason != null ? ' · ${r.flagReason}' : ''}',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (r.photos.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 10),
                          Builder(
                            builder: (context) {
                              final galleryItems = buildPatrolGalleryItems(
                                photos: r.photos,
                                checkpoints: repository.checkpoints,
                              );
                              final cpNames = <String, String>{
                                for (final cp in repository.checkpoints)
                                  cp.id: cp.name,
                              };
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  SizedBox(
                                    height: 92,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      itemCount: r.photos.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(width: 8),
                                      itemBuilder: (_, idx) {
                                        final p = r.photos[idx];
                                        final cpName =
                                            cpNames[p.checkpointId] ??
                                            p.checkpointId;
                                        return AppPhotoThumbnail(
                                          width: 106,
                                          height: 92,
                                          imageBytes: p.imageBytes,
                                          storageBucket:
                                              StorageBuckets.patrolPhotos,
                                          storagePath: p.storagePath,
                                          label: cpName,
                                          subtitle: WibDateTime.formatClockZone(
                                            p.clientCapturedAtWib,
                                          ),
                                          badgeLabel: '#${idx + 1}',
                                          badgeTone: p.isFlagged
                                              ? SemanticTone.warning
                                              : SemanticTone.success,
                                          showZoomHint: false,
                                          onTap: () =>
                                              AppPhotoViewerDialog.show(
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
                                      onPressed: () =>
                                          AppPhotoViewerDialog.show(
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
                        if (r.status == PatrolRoundStatus.missed ||
                            r.status == PatrolRoundStatus.flagged) ...<Widget>[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            key: ValueKey<String>('dispute_round_btn_${r.id}'),
                            onPressed: () => _openDisputeDialog(context, r),
                            icon: const Icon(
                              Icons.rate_review_outlined,
                              size: 16,
                            ),
                            label: const Text('Ajukan sanggahan'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (disputes.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                const Text(
                  'Status sanggahan terbaru',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                for (final d in disputes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${d.reasonCategory} · ${d.isApproved == null
                                ? 'Menunggu keputusan'
                                : d.isApproved!
                                ? 'Diterima'
                                : 'Ditolak'}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            d.explanation,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (d.decisionNote != null)
                            Text(
                              'Jawaban pengurus: ${d.decisionNote}',
                              style: const TextStyle(fontSize: 14),
                            ),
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

/// S06-Rumah-titipan: Restricted checklist visible ONLY to active duty guard & committee.
class EntrustedHousesView extends StatelessWidget {
  const EntrustedHousesView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final entries = repository.entrustedHouses
        .where((e) => e.status == HouseWatchStatus.active)
        .toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.guardMenuEntrustedHouses),
        leading: AppRoundBackButton(onPressed: () => nav.pop()),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const StatusPill(
                label:
                    'Khusus satpam aktif & pengurus · jangan disebar ke warga lain',
                tone: SemanticTone.warning,
                icon: Icons.visibility_off_outlined,
              ),
              const SizedBox(height: 12),
              if (entries.isEmpty)
                const AppSurfaceCard(
                  padding: EdgeInsets.all(18),
                  child: Text(
                    'Tidak ada rumah kosong yang sedang dititipkan saat ini.',
                    style: TextStyle(fontSize: 14),
                  ),
                ),
              for (final e in entries)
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
                                'Rumah ${e.houseLabel} · ${e.ownerName}',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusPill(
                              label: e.lastCheckedAtWib != null
                                  ? 'Dicek ${e.checkCount > 0 ? '${e.checkCount}x · ' : ''}${WibDateTime.formatClock(e.lastCheckedAtWib!)}'
                                  : 'Belum dicek shift ini',
                              tone: e.lastCheckedAtWib != null
                                  ? SemanticTone.success
                                  : SemanticTone.warning,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Titip: ${WibDateTime.formatDayMonthYear(e.startDateWib)} – ${WibDateTime.formatDayMonthYear(e.endDateWib)}',
                          style: const TextStyle(fontSize: 14),
                        ),
                        if (e.emergencyContact.isNotEmpty &&
                            repository.currentUser.hasCommitteeRole)
                          Text(
                            'Kontak darurat: ${e.emergencyContact}',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        if (e.lastCheckSuspicious &&
                            (e.lastCheckNote ?? '').isNotEmpty)
                          Text(
                            context.l10n.hwLastIssue(e.lastCheckNote!),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.dangerText,
                            ),
                          ),
                        if (e.notes != null)
                          Text(
                            e.notes!,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        if (e.lastCheckPhotoBytes != null ||
                            (e.lastCheckPhotoUrl != null &&
                                e.lastCheckPhotoUrl!.isNotEmpty) ||
                            e.lastCheckedAtWib != null) ...<Widget>[
                          const SizedBox(height: 8),
                          AppPhotoThumbnail(
                            height: 96,
                            imageBytes: e.lastCheckPhotoBytes,
                            storageBucket: StorageBuckets.patrolPhotos,
                            storagePath: e.lastCheckPhotoUrl,
                            label: 'Foto cek Rumah ${e.houseLabel}',
                            subtitle: e.lastCheckedAtWib != null
                                ? 'Dicek ${WibDateTime.formatClockZone(e.lastCheckedAtWib!)} · ${e.lastCheckedByGuardName ?? 'Satpam'}'
                                : null,
                            badgeLabel: 'Terpantau',
                            onTap: () => AppPhotoViewerDialog.show(
                              context,
                              items: <PhotoGalleryItem>[
                                PhotoGalleryItem(
                                  title: 'Pengecekan Rumah ${e.houseLabel}',
                                  subtitle:
                                      e.lastCheckNote ??
                                      e.notes ??
                                      'Kondisi rumah aman',
                                  metaLine: e.lastCheckedAtWib != null
                                      ? 'Dicek ${WibDateTime.formatMomentDate(e.lastCheckedAtWib!)} ${WibDateTime.formatClockZone(e.lastCheckedAtWib!)} · ${e.lastCheckedByGuardName ?? 'Satpam'}'
                                      : null,
                                  imageBytes: e.lastCheckPhotoBytes,
                                  storageBucket: StorageBuckets.patrolPhotos,
                                  storagePath: e.lastCheckPhotoUrl,
                                  badgeLabel: e.lastCheckSuspicious
                                      ? context.l10n.hwResultIssue
                                      : context.l10n.hwResultSafe,
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        AppPrimaryButton(
                          height: 44,
                          icon: Icons.camera_alt_outlined,
                          label: 'Catat cek rumah',
                          onPressed: () =>
                              _openEntrustedCheckDialog(context, e),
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

  void _openEntrustedCheckDialog(BuildContext context, EntrustedHouseEntry e) {
    final noteCtrl = TextEditingController();
    Uint8List? checkPhotoBytes;
    var suspicious = false;
    String? noteError;
    var saving = false;
    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[noteCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            title: AppDialogTitle(title: 'Cek Rumah ${e.houseLabel}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    children: <Widget>[
                      ChoiceChip(
                        key: ValueKey<String>('entrusted_safe_${e.id}'),
                        label: Text(ctx.l10n.hwResultSafe),
                        avatar: const Icon(Icons.verified_outlined, size: 18),
                        selected: !suspicious,
                        onSelected: (_) => setModalState(() {
                          suspicious = false;
                          noteError = null;
                        }),
                      ),
                      ChoiceChip(
                        key: ValueKey<String>('entrusted_issue_${e.id}'),
                        label: Text(ctx.l10n.hwResultIssue),
                        avatar: const Icon(
                          Icons.report_problem_outlined,
                          size: 18,
                        ),
                        selected: suspicious,
                        onSelected: (_) =>
                            setModalState(() => suspicious = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AppPhotoPickerCard(
                    title: ctx.l10n.hwPhotoOptional,
                    mediaOcrService: repository.mediaOcrService,
                    isDemoMode: repository.isDemoMode,
                    photoBytes: checkPhotoBytes,
                    allowGallery: false,
                    cameraButtonKey: ValueKey<String>(
                      'entrusted_photo_btn_${e.id}',
                    ),
                    demoSeedTag: 'entrusted_${e.id}',
                    onPhotoChanged: (bytes) =>
                        setModalState(() => checkPhotoBytes = bytes),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: ValueKey<String>('entrusted_note_${e.id}'),
                    controller: noteCtrl,
                    inputFormatters: AppInputFormatters.note,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: suspicious
                          ? ctx.l10n.hwIssueNoteLabel
                          : ctx.l10n.fieldConditionNote,
                      hintMaxLines: 2,
                      hintText: suspicious
                          ? ctx.l10n.hwIssueNoteHint
                          : ctx.l10n.hintHouseConditionExample,
                      errorText: noteError,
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
                key: ValueKey<String>('entrusted_save_${e.id}'),
                onPressed: saving
                    ? null
                    : () async {
                        final note = noteCtrl.text.trim();
                        if (suspicious && note.length < 5) {
                          setModalState(
                            () => noteError = ctx.l10n.hwIssueNoteTooShort,
                          );
                          return;
                        }
                        setModalState(() => saving = true);
                        final messenger = ScaffoldMessenger.of(context);
                        final l10n = context.l10n;
                        final gateway = AppSessionScope.maybeOf(
                          context,
                        )?.effectiveRpcGateway;
                        final res = await repository.markEntrustedHouseChecked(
                          entryId: e.id,
                          guardName:
                              repository.currentGuard?.fullName ?? 'Satpam',
                          photoBytes: checkPhotoBytes,
                          notes: note,
                          suspicious: suspicious,
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (res.isFailure) {
                          messenger
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(content: Text(res.errorOrNull!.message)),
                            );
                          return;
                        }
                        messenger
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(
                                suspicious
                                    ? l10n.hwSavedIssue(e.houseLabel)
                                    : l10n.hwSavedSafe(e.houseLabel),
                              ),
                            ),
                          );
                        if (!suspicious || !context.mounted) return;
                        String contactText;
                        if (repository.isDemoMode || gateway == null) {
                          contactText = e.emergencyContact.isEmpty
                              ? l10n.hwContactEmpty
                              : l10n.hwContactBody(e.emergencyContact);
                        } else {
                          final contact = await gateway.getHouseWatchContact(
                            watchId: e.id,
                          );
                          final value = contact.valueOrNull ?? '';
                          contactText = contact.isFailure
                              ? l10n.hwContactFailed
                              : value.isEmpty
                              ? l10n.hwContactEmpty
                              : l10n.hwContactBody(value);
                        }
                        if (!context.mounted) return;
                        await showDialog<void>(
                          context: context,
                          builder: (dctx) => AlertDialog(
                            title: AppDialogTitle(
                              title: dctx.l10n.hwContactTitle,
                            ),
                            content: Text(
                              contactText,
                              key: const ValueKey<String>(
                                'entrusted_contact_text',
                              ),
                              style: const TextStyle(fontSize: 16),
                            ),
                            actions: <Widget>[
                              TextButton(
                                onPressed: () => Navigator.of(dctx).pop(),
                                child: Text(dctx.l10n.close),
                              ),
                            ],
                          ),
                        );
                      },
                child: Text(ctx.l10n.hwSaveCheck),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// S07-Tugas-keluhan: Guard's assigned complaint tasks with Before/After proof.
class GuardComplaintTasksView extends StatelessWidget {
  const GuardComplaintTasksView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  void _completeTaskDialog(BuildContext context, Complaint c) {
    final notesCtrl = TextEditingController();
    Uint8List? afterPhotoBytes;
    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[notesCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            title: AppDialogTitle(
              title: 'Selesaikan tugas (${c.visibleHouseLabel})',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  AppPhotoPickerCard(
                    title: context.l10n.afterPhotoTitle,
                    subtitle: context.l10n.afterPhotoSubtitle,
                    mediaOcrService: repository.mediaOcrService,
                    isDemoMode: repository.isDemoMode,
                    photoBytes: afterPhotoBytes,
                    requiredPhoto: true,
                    cameraButtonKey: ValueKey<String>(
                      'guard_complaint_after_cam_${c.id}',
                    ),
                    galleryButtonKey: ValueKey<String>(
                      'guard_complaint_after_gal_${c.id}',
                    ),
                    demoSeedTag: 'complaint_after_${c.id}',
                    onPhotoChanged: (bytes) =>
                        setModalState(() => afterPhotoBytes = bytes),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesCtrl,
                    inputFormatters: AppInputFormatters.note,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldResolutionNote,
                      hintMaxLines: 2,
                      hintText: ctx.l10n.hintLampFixedExample,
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
                key: ValueKey<String>('guard_complaint_submit_${c.id}'),
                onPressed: () {
                  final res = repository.completeComplaintTask(
                    complaintId: c.id,
                    actorName: repository.currentGuard?.fullName ?? 'Satpam',
                    resolutionNote: notesCtrl.text,
                    hasAfterPhoto: afterPhotoBytes != null,
                    afterPhotoBytes: afterPhotoBytes,
                  );
                  if (res.isFailure) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(res.errorOrNull!.message)),
                    );
                    return;
                  }
                  Navigator.of(ctx).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        repository.isDemoMode
                            ? 'Tugas selesai & foto after dikirim ke warga.'
                            : 'Tugas selesai. Foto bukti sedang dikirim ke server…',
                      ),
                    ),
                  );
                },
                child: const Text('Tandai selesai'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Server hanya menerima foto selesai dari satpam yang ditugaskan, jadi
    // yang tampil hanya tugas satpam yang sedang jaga.
    final guardId = repository.currentGuard?.id;
    final tasks = repository.complaints
        .where(
          (c) =>
              c.status != ComplaintStatus.rejected &&
              (repository.isDemoMode ||
                  (guardId != null && c.assignedGuardId == guardId)),
        )
        .toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.guardMenuComplaints),
        leading: AppRoundBackButton(onPressed: () => nav.pop()),
      ),
      body: MobileResponsiveFrame(
        child: tasks.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: AppEmptyState(
                    icon: Icons.task_alt_outlined,
                    title: context.l10n.noActiveComplaintsTask,
                    message:
                        'Keluhan warga yang ditugaskan pengurus ke satpam akan muncul di sini.',
                  ),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: tasks.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final c = tasks[index];
                  final resolved = c.status == ComplaintStatus.resolved;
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
                  final photoItems = <PhotoGalleryItem>[
                    if (hasBefore)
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

                  return AppSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                <String>[
                                  c.visibleHouseLabel,
                                  ?gangBesideHouse(
                                    c.locationLabel,
                                    c.houseLabel,
                                  ),
                                ].join(' · '),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusPill(
                              label: resolved ? 'Selesai' : 'Perlu ditangani',
                              tone: resolved
                                  ? SemanticTone.success
                                  : SemanticTone.warning,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          c.description,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if (photoItems.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 10),
                          Row(
                            children: <Widget>[
                              for (
                                var i = 0;
                                i < photoItems.length;
                                i++
                              ) ...<Widget>[
                                if (i > 0) const SizedBox(width: 8),
                                Expanded(
                                  child: AppPhotoThumbnail(
                                    height: 86,
                                    imageBytes: photoItems[i].imageBytes,
                                    storageBucket: photoItems[i].storageBucket,
                                    storagePath: photoItems[i].storagePath,
                                    label: photoItems[i].badgeLabel ?? 'Foto',
                                    badgeLabel: photoItems[i].badgeLabel,
                                    badgeTone: photoItems[i].badgeTone,
                                    onTap: () => AppPhotoViewerDialog.show(
                                      context,
                                      items: photoItems,
                                      initialIndex: i,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                        if (!resolved) ...<Widget>[
                          const SizedBox(height: 10),
                          if (c.category == ComplaintCategory.keamanan &&
                              !repository.isDemoMode)
                            Text(context.l10n.securityComplaintCommitteeOnly)
                          else
                            AppPrimaryButton(
                              key: ValueKey<String>(
                                'guard_complaint_done_${c.id}',
                              ),
                              height: 44,
                              icon: Icons.camera_alt_outlined,
                              label: 'Ambil foto sesudah & selesaikan',
                              onPressed: () => _completeTaskDialog(context, c),
                            ),
                        ],
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// S08-Alarm-darurat + S09-Darurat-ditangani.
class GuardEmergencyView extends StatefulWidget {
  const GuardEmergencyView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<GuardEmergencyView> createState() => _GuardEmergencyViewState();
}

class _GuardEmergencyViewState extends State<GuardEmergencyView> {
  EmergencyType _category = EmergencyType.medis;
  final TextEditingController _notesCtrl = TextEditingController();

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final alert = widget.repository.activeEmergencyAlert;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        backgroundColor: AppColors.dangerCard,
        foregroundColor: Colors.white,
        title: AppBarTitle(
          context.l10n.guardMenuEmergency,
          style: const TextStyle(color: Colors.white),
        ),
        leading: AppRoundBackButton(
          onDark: true,
          onPressed: () => widget.nav.pop(),
        ),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: alert == null
              ? AppSurfaceCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      StatusPill(
                        label: context.l10n.noActiveEmergencyLabel,
                        tone: SemanticTone.success,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Bila warga menahan tombol darurat 2 detik, layar ini otomatis berbunyi keras dan menampilkan nomor rumah serta telepon warga.',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      // Hanya di mode demo: di komplek asli tombol ini akan
                      // mengirim alarm sungguhan.
                      if (widget.repository.isDemoMode) ...<Widget>[
                        const SizedBox(height: 12),
                        AppSecondaryButton(
                          label: 'Simulasikan alarm darurat Rumah A-12',
                          icon: Icons.warning_amber_rounded,
                          onPressed: () => widget.repository.triggerEmergency(),
                        ),
                      ],
                    ],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: AppColors.dangerCard,
                        borderRadius: BorderRadius.circular(
                          AppSpacing.heroRadius,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          StatusPill(
                            label: context.l10n.activeEmergencyAlarmBadge,
                            tone: SemanticTone.warning,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Rumah ${alert.houseLabel} · Segera menuju lokasi',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Diterima pukul ${WibDateTime.formatClockZone(alert.triggeredAtWib)}',
                            style: TextStyle(
                              color: AppColors.dangerOnCardMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Jenis kejadian',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: EmergencyType.values.map((t) {
                        final label = switch (t) {
                          EmergencyType.medis => 'Medis',
                          EmergencyType.maling => 'Maling / curiga',
                          EmergencyType.kebakaran => 'Kebakaran',
                          EmergencyType.lainnya => 'Lainnya',
                        };
                        return ChoiceChip(
                          label: Text(label),
                          selected: _category == t,
                          onSelected: (_) => setState(() => _category = t),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _notesCtrl,
                      inputFormatters: AppInputFormatters.note,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: context.l10n.fieldFieldHandlingNote,
                        hintMaxLines: 2,
                        hintText: context.l10n.hintAmbulanceCoordExample,
                      ),
                    ),
                    const SizedBox(height: 14),
                    AppPrimaryButton(
                      label: context.l10n.markHandledAndLogBtn,
                      icon: Icons.check_circle_outline,
                      onPressed: () {
                        widget.repository.resolveEmergencyIncident(
                          category: _category,
                          notes: _notesCtrl.text,
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Kejadian darurat selesai dicatat di buku mutasi.',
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
    );
  }
}

/// S11-Jadwal-shift + S13-Tawaran-shift: Monthly schedule, unread change acknowledgement,
/// and 1-tap atomic claim on open shift offers.
class GuardScheduleAndOffersView extends StatelessWidget {
  const GuardScheduleAndOffersView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  Future<void> _confirmUnauthorizedCheckIn(
    BuildContext context,
    ShiftAttendance activeAttendance,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: AppDialogTitle(
          title: ctx.l10n.dialogNotYouCheckInTitle,
          closeResult: false,
        ),
        content: const Text(
          'Shift aktif ini akan langsung dihentikan, PIN Anda dikunci otomatis agar tidak bisa dipakai di HP pos, dan Koordinator Keamanan segera diberi peringatan darurat.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const ValueKey<String>('confirm_not_me_btn'),
            style: AppButtonStyles.destructiveFilled(),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ya, Kunci PIN'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final res = repository.reportUnauthorizedShiftCheckIn(
      attendanceId: activeAttendance.id,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: res.isFailure ? AppColors.dangerCard : null,
        content: Text(
          res.isFailure
              ? res.errorOrNull!.message
              : 'PIN Anda sudah dikunci & koordinator keamanan telah diberi tahu. Minta koordinator mereset PIN baru.',
        ),
      ),
    );
    if (res.isSuccess) {
      nav.go(AppRoute.satpamMasukShift);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = repository.currentGuard;
    final activeAttendance = me == null
        ? null
        : repository.activeAttendanceFor(me.id);
    final now = repository.nowWib;
    final myAssignments =
        repository.shiftAssignments
            .where(
              (a) => me != null && a.guardId == me.id && a.endWib.isAfter(now),
            )
            .toList()
          ..sort((a, b) => a.startWib.compareTo(b.startWib));
    final openOffers = repository.shiftOffers
        .where(
          (o) =>
              o.status == ShiftOfferStatus.open &&
              // Shift yang sudah lewat atau miliknya sendiri tidak bisa
              // diambil.
              !o.shiftDateWib.isBefore(
                DateTime.utc(now.year, now.month, now.day),
              ) &&
              !myAssignments.any((a) => a.id == o.assignmentId),
        )
        .toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.guardMenuShiftSchedule),
        leading: AppRoundBackButton(onPressed: () => nav.pop()),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (activeAttendance != null && me != null) ...<Widget>[
                AppSurfaceCard(
                  key: const ValueKey<String>('satpam_not_me_card'),
                  borderColor: AppColors.dangerBorder,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            Icons.shield_outlined,
                            size: 18,
                            color: AppColors.dangerText,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Shift aktif atas nama ${me.fullName}',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tercatat masuk pukul ${WibDateTime.formatClockZone(activeAttendance.loginAtWib)}. Jika bukan Anda yang masuk di HP pos, segera kunci PIN Anda.',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      AppDangerButton(
                        key: const ValueKey<String>('satpam_not_me_btn'),
                        height: 44,
                        icon: Icons.gpp_bad_outlined,
                        label: context.l10n.notMeLockPinBtn,
                        onPressed: () => _confirmUnauthorizedCheckIn(
                          context,
                          activeAttendance,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              const Text(
                'Tawaran shift terbuka (Siapa cepat dia dapat)',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              if (openOffers.isEmpty)
                AppSurfaceCard(
                  child: Text(
                    'Belum ada tawaran shift terbuka saat ini.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              else
                for (final o in openOffers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppSurfaceCard(
                      borderColor: AppColors.primary,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Shift ${o.shiftConfig.label} (${o.shiftConfig.timeRangeLabel}) · ${WibDateTime.formatDayMonthYear(o.shiftDateWib)}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            o.reason,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          AppPrimaryButton(
                            key: ValueKey<String>('claim_offer_${o.id}'),
                            height: 44,
                            label: context.l10n.takeThisShiftBtn,
                            onPressed: () {
                              if (me == null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Masuk shift dulu.'),
                                  ),
                                );
                                return;
                              }
                              final res = repository.claimShiftOffer(
                                offerId: o.id,
                                guardId: me.id,
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    res.isFailure
                                        ? res.errorOrNull!.message
                                        : 'Shift berhasil diambil! Menunggu persetujuan koordinator.',
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
              const SizedBox(height: 14),
              Text(
                'Jadwal ${me?.fullName ?? 'Anda'} mendatang',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              for (final a in myAssignments)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppSurfaceCard(
                    borderColor: !a.acknowledged
                        ? AppColors.warningBorder
                        : AppColors.border,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                '${WibDateTime.formatDayMonthYear(a.shiftDateWib)} · ${a.shiftConfig.label} (${a.shiftConfig.timeRangeLabel})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusPill(
                              label: a.acknowledged ? 'Terbaca' : 'Perlu Oke',
                              tone: a.acknowledged
                                  ? SemanticTone.success
                                  : SemanticTone.warning,
                            ),
                          ],
                        ),
                        if (a.note != null) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            a.note!,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.warningText,
                            ),
                          ),
                        ],
                        if (!a.acknowledged) ...<Widget>[
                          const SizedBox(height: 8),
                          FilledButton(
                            key: ValueKey<String>('ack_shift_${a.id}'),
                            onPressed: () =>
                                repository.acknowledgeScheduleChange(a.id),
                            child: const Text(
                              'Oke, sudah baca perubahan jadwal',
                            ),
                          ),
                        ],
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

/// S14-Poin-rating: Guard points ledger & rating summary.
/// PRIVACY: Zero mention of the internal 20% deduction cap.
class GuardPointsAndRatingView extends StatelessWidget {
  const GuardPointsAndRatingView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final guard = repository.currentGuard;
    final guardId = guard?.id;
    final month = BillingMonth.fromWib(repository.nowWib);
    final entries = repository.pointLedger
        .where((p) => p.guardId == guardId && p.periodMonth == month)
        .toList();
    // Hitungan yang sama dengan slip gaji, supaya angkanya tidak berbeda.
    final slip = guard == null ? null : repository.payslipFor(guard.id, month);
    final totalPts = slip?.rawPoints ?? 0;
    final ratingText =
        slip != null && repository.hasGuardRating(guard!.id, month)
        ? 'Rating ${slip.ratingScore}/5 (${slip.ratingMultiplier}x)'
        : 'Belum dinilai';
    final estBonus = slip?.bonusIdr ?? 0;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.pointsAndRatingTitle),
        leading: AppRoundBackButton(onPressed: () => nav.pop()),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppDarkHero(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '$totalPts poin · $ratingText',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppColors.onPanel,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Perkiraan bonus bulan ini: ${RupiahFormatter.format(estBonus)} (maks ${RupiahFormatter.format(repository.config.maxMonthlyBonusIdr)})',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.panelOk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Builder(
                builder: (ctx) {
                  final recap = repository.attendanceRecapFor(
                    guardId ?? '',
                    BillingMonth.fromWib(repository.nowWib),
                  );
                  return AppSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Rekap Kehadiran & Patroli Bulan Ini',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Shift Terjadwal: ${recap.scheduledShifts.toStringAsFixed(0)} · Shift Masuk: ${recap.attendedShifts.toStringAsFixed(1)} · Ekstra: ${recap.extraShifts.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 14, height: 1.35),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Ronde Valid: ${recap.validPatrolRounds} · Ronde Terlewat: ${recap.missedPatrolRounds}',
                          style: TextStyle(
                            fontSize: 14,
                            color: recap.missedPatrolRounds > 0
                                ? AppColors.dangerText
                                : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              const Text(
                'Catatan perolehan poin bulan ini',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              for (final p in entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppSurfaceCard(
                    child: Row(
                      children: <Widget>[
                        Expanded(child: Text(p.description)),
                        StatusPill(
                          label:
                              '${p.pointsDelta > 0 ? '+' : ''}${p.pointsDelta} poin',
                          tone: p.pointsDelta < 0
                              ? SemanticTone.warning
                              : SemanticTone.success,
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

/// S17-Kasbon: Guard cash advance request (max 50% base salary, max 1 active).
class GuardCashAdvanceView extends StatefulWidget {
  const GuardCashAdvanceView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<GuardCashAdvanceView> createState() => _GuardCashAdvanceViewState();
}

class _GuardCashAdvanceViewState extends State<GuardCashAdvanceView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountCtrl = TextEditingController(
    text: widget.repository.isDemoMode
        ? RupiahFormatter.formatDigits(500000)
        : '',
  );
  final TextEditingController _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _amountCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final guard = widget.repository.currentGuard;
    if (guard == null) {
      return Scaffold(
        appBar: AppBar(title: AppBarTitle(context.l10n.cashAdvanceShortTitle)),
        body: const Center(
          child: Text('Masuk shift dulu untuk melihat kasbon Anda.'),
        ),
      );
    }
    final salaryKnown = guard.baseSalaryIdr > 0;
    final maxKasbon = guard.baseSalaryIdr ~/ 2;
    final list = widget.repository.cashAdvances
        .where((a) => a.guardId == guard.id)
        .toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.cashAdvanceTitle),
        leading: AppRoundBackButton(onPressed: () => widget.nav.pop()),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppSurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      salaryKnown
                          ? 'Batas maksimal kasbon: ${RupiahFormatter.format(maxKasbon)} (50% gaji pokok)'
                          : 'Batas maksimal kasbon: 50% gaji pokok',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Dipotong otomatis dari gaji berikutnya setelah disetujui.',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Form(
                      key: _formKey,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      child: Column(
                        children: <Widget>[
                          TextFormField(
                            controller: _amountCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: const <TextInputFormatter>[
                              RupiahInputFormatter(),
                            ],
                            validator: (v) =>
                                AppInputValidators.validateRupiahAmount(
                                  v,
                                  fieldName: 'Jumlah kasbon',
                                  minIdr: 10000,
                                  maxIdr: salaryKnown
                                      ? maxKasbon
                                      : AppTextLimits.maxRupiahIdr,
                                ),
                            decoration: InputDecoration(
                              labelText: context.l10n.fieldCashAdvanceAmount,
                              prefixText: 'Rp ',
                              hintMaxLines: 2,
                              hintText: context.l10n.hintCashAdvanceAmount,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _reasonCtrl,
                            inputFormatters: AppInputFormatters.note,
                            validator: (v) =>
                                AppInputValidators.validateRequiredText(
                                  v,
                                  fieldName:
                                      context.l10n.fieldCashAdvancePurpose,
                                  minLength: 3,
                                ),
                            decoration: InputDecoration(
                              labelText: context.l10n.fieldCashAdvancePurpose,
                              hintMaxLines: 2,
                              hintText: context.l10n.hintCashAdvancePurpose,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    AppPrimaryButton(
                      label: context.l10n.submitCashAdvanceBtn,
                      onPressed: () async {
                        if (!_formKey.currentState!.validate()) return;
                        final amount = RupiahFormatter.parseDigits(
                          _amountCtrl.text,
                        );
                        // AB-27: di HP Pos, kasbon perlu PIN satpam itu.
                        final pinOk = await confirmGuardPinIfPostPhone(
                          context,
                          repository: widget.repository,
                          guardId: guard.id,
                          guardName: guard.fullName,
                        );
                        if (!pinOk || !context.mounted) return;
                        final res = widget.repository.requestCashAdvance(
                          guardId: guard.id,
                          amountIdr: amount,
                          reason: _reasonCtrl.text,
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              res.isFailure
                                  ? res.errorOrNull!.message
                                  : 'Pengajuan kasbon dikirim ke Ketua & Bendahara.',
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              if (list.isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                const Text(
                  'Riwayat kasbon',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                for (final a in list)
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
                                  RupiahFormatter.format(a.amountIdr),
                                  style: AppTypography.amount(fontSize: 14),
                                ),
                                Text(
                                  a.reason,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          StatusPill(
                            label: a.remainingIdr <= 0
                                ? 'Lunas'
                                : a.isActive
                                ? 'Aktif, sisa ${RupiahFormatter.format(a.remainingIdr)}'
                                : 'Menunggu',
                            tone: a.remainingIdr <= 0
                                ? SemanticTone.neutral
                                : a.isActive
                                ? SemanticTone.success
                                : SemanticTone.warning,
                          ),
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

/// S18-Aturan: Guard duty rules, points, & bonus multipliers.
/// CRITICAL POLICY RULE: NEVER reveal the internal 20% deduction cap on any guard screen!
class GuardRulesView extends StatelessWidget {
  const GuardRulesView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final cfg = repository.config;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.guardRulesTitle),
        leading: AppRoundBackButton(onPressed: () => nav.pop()),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppSurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Aturan patroli',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '• Patroli dilakukan tiap ${cfg.patrolIntervalHours} jam sekali (toleransi ${cfg.patrolToleranceMinutes} menit).\n'
                      '• Wajib minimal ${cfg.patrolMinPhotosPerCheckpoint} foto per gang langsung dari kamera aplikasi.\n'
                      '• Jeda antar foto minimal ${cfg.patrolPhotoMinGapSeconds} detik dengan sudut berbeda.\n'
                      '• Jika ada hujan deras atau kejadian darurat, laporkan lewat fitur sanggahan.',
                      style: const TextStyle(fontSize: 14, height: 1.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AppSurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Poin, bonus & pengali rating',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '• Ronde patroli lengkap: +${cfg.pointsPerPatrolRound} poin (${RupiahFormatter.format(cfg.idrPerPoint)}/poin).\n'
                      '• Aktivitas tambahan (foto before/after): +${cfg.pointsPerExtraActivity} poin (maks ${cfg.maxExtraActivitiesPerDay} kali/hari).\n'
                      '• Potongan ronde terlewat tanpa keterangan: ${RupiahFormatter.format(cfg.missedRoundDeductionIdr)}/ronde.\n'
                      '• Pengali rating bulanan: 4,5–5,0 (1,2x) · 3,5–4,4 (1,0x) · 2,5–3,4 (0,8x).\n'
                      '• Batas maksimal bonus bulanan: ${RupiahFormatter.format(cfg.maxMonthlyBonusIdr)}.',
                      style: const TextStyle(fontSize: 14, height: 1.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

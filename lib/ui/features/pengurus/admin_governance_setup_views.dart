import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/share_service.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/announcement_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/announcement_safety_note.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/content_safety_actions.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/language_picker.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_picker.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_legacy_migration_view.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_access_card.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_handover_card.dart';
import 'package:jaga_komplek/ui/features/pengurus/complex_name_card.dart';
import 'package:jaga_komplek/ui/features/pengurus/content_moderation_cards.dart';
import 'package:jaga_komplek/ui/features/pengurus/excel_house_importer.dart';
import 'package:jaga_komplek/ui/features/pengurus/patrol_qr_stickers_view.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// P19-Kelola-keluhan + P21-Kirim-pengumuman.
class AdminComplaintsAnnouncementsSection extends StatefulWidget {
  const AdminComplaintsAnnouncementsSection({
    super.key,
    required this.repository,
  });

  final KomplekRepository repository;

  @override
  State<AdminComplaintsAnnouncementsSection> createState() =>
      _AdminComplaintsAnnouncementsSectionState();
}

class _AdminComplaintsAnnouncementsSectionState
    extends State<AdminComplaintsAnnouncementsSection> {
  String _tab = 'Keluhan';
  ComplaintStatus? _statusFilter;
  bool _photoReviewOnly = false;
  final _annTitleCtrl = TextEditingController();
  final _annBodyCtrl = TextEditingController();
  bool _important = false;

  /// Empty = every resident.
  final Set<String> _annBlocks = <String>{};
  DateTime? _annEventAt;

  @override
  void dispose() {
    _annTitleCtrl.dispose();
    _annBodyCtrl.dispose();
    super.dispose();
  }

  void _showMessage(BuildContext context, String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? AppColors.dangerCard : null,
        content: Text(msg),
      ),
    );
  }

  Future<void> _pickEventTime() async {
    final now = widget.repository.nowWib;
    final today = DateTime(now.year, now.month, now.day);
    final current = _annEventAt;
    final date = await showDatePicker(
      context: context,
      initialDate: current == null || current.isBefore(now)
          ? today
          : DateTime(current.year, current.month, current.day),
      firstDate: today,
      lastDate: DateTime(now.year + 1, now.month, now.day),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: current == null
          ? const TimeOfDay(hour: 7, minute: 0)
          : TimeOfDay.fromDateTime(current),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    setState(
      () => _annEventAt = WibDateTime.wib(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Widget _audienceChip(String label, bool selected, VoidCallback onTap) =>
      FilterChip(
        key: ValueKey<String>('announcement_audience_$label'),
        label: Text(label),
        labelStyle: AppButtonStyles.buttonText(fontSize: 14).copyWith(
          color: selected ? AppColors.onAction : AppColors.textPrimary,
        ),
        selected: selected,
        onSelected: (_) => setState(onTap),
      );

  void _openAssignDialog(BuildContext context, Complaint c) {
    final repo = widget.repository;
    if (repo.guards.isEmpty) {
      _showMessage(
        context,
        'Belum ada satpam. Tambah satpam dulu di kartu Mulai pakai.',
        isError: true,
      );
      return;
    }
    String selectedGuardId = repo.guards.first.id;
    final noteCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[noteCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            scrollable: true,
            title: AppDialogTitle(title: ctx.l10n.dialogAssignToGuardTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: selectedGuardId,
                  decoration: InputDecoration(
                    labelText: ctx.l10n.fieldSelectGuard,
                  ),
                  items: repo.guards
                      .map(
                        (g) => DropdownMenuItem<String>(
                          value: g.id,
                          child: Text(g.fullName),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => selectedGuardId = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: noteCtrl,
                  inputFormatters: AppInputFormatters.note,
                  decoration: InputDecoration(
                    labelText: ctx.l10n.fieldInstructionForGuard,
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
                  final res = repo.assignComplaintToGuard(
                    complaintId: c.id,
                    guardId: selectedGuardId,
                    note: noteCtrl.text,
                  );
                  Navigator.of(ctx).pop();
                  _showMessage(
                    context,
                    res.isFailure
                        ? res.errorOrNull!.message
                        : 'Keluhan ditugaskan ke satpam.',
                    isError: res.isFailure,
                  );
                },
                child: const Text('Tugaskan'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openCompleteComplaintDialog(BuildContext context, Complaint c) {
    final repo = widget.repository;
    final noteCtrl = TextEditingController();
    Uint8List? afterPhotoBytes;

    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[noteCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            title: AppDialogTitle(
              title: 'Selesaikan keluhan (${c.visibleHouseLabel})',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  AppPhotoPickerCard(
                    title: ctx.l10n.afterPhotoTitle,
                    subtitle: ctx.l10n.afterPhotoSubtitle,
                    mediaOcrService: repo.mediaOcrService,
                    isDemoMode: repo.isDemoMode,
                    photoBytes: afterPhotoBytes,
                    requiredPhoto: true,
                    cameraButtonKey: ValueKey<String>(
                      'admin_complaint_after_cam_${c.id}',
                    ),
                    galleryButtonKey: ValueKey<String>(
                      'admin_complaint_after_gal_${c.id}',
                    ),
                    demoSeedTag: 'admin_complaint_after_${c.id}',
                    onPhotoChanged: (bytes) =>
                        setModalState(() => afterPhotoBytes = bytes),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    inputFormatters: AppInputFormatters.note,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldResolutionNote,
                      hintMaxLines: 2,
                      hintText: ctx.l10n.hintFixedNormal,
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
                onPressed: () {
                  final res = repo.completeComplaintTask(
                    complaintId: c.id,
                    actorName: repo.currentUser.fullName,
                    resolutionNote: noteCtrl.text.trim().isEmpty
                        ? 'Diselesaikan pengurus dengan foto after.'
                        : noteCtrl.text,
                    hasAfterPhoto: afterPhotoBytes != null,
                    afterPhotoBytes: afterPhotoBytes,
                  );
                  if (res.isFailure) {
                    _showMessage(
                      context,
                      res.errorOrNull!.message,
                      isError: true,
                    );
                    return;
                  }
                  Navigator.of(ctx).pop();
                  _showMessage(context, 'Keluhan diselesaikan.');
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
    final repo = widget.repository;
    final isAuditor = repo.currentUser.isReadOnlyCommittee;
    final photosToReview = isAuditor
        ? 0
        : repo.complaints.where((c) => c.needsPhotoReview).length;
    final filteredComplaints = repo.complaints.where((c) {
      if (_photoReviewOnly && photosToReview > 0 && !c.needsPhotoReview) {
        return false;
      }
      if (_statusFilter == null) return true;
      return c.status == _statusFilter;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          children: <String>['Keluhan', 'Pengumuman'].map((t) {
            return ChoiceChip(
              label: Text(t),
              selected: _tab == t,
              onSelected: (_) => setState(() => _tab = t),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        if (!isAuditor) ContentReportsPanel(repository: repo),
        if (_tab == 'Keluhan') ...<Widget>[
          Wrap(
            spacing: 8,
            children: <Widget>[
              if (photosToReview > 0)
                FilterChip(
                  key: const ValueKey<String>('photo_review_filter'),
                  label: Text(context.l10n.photoReviewFilter(photosToReview)),
                  selected: _photoReviewOnly,
                  onSelected: (v) => setState(() => _photoReviewOnly = v),
                ),
              ChoiceChip(
                label: const Text('Semua'),
                selected: _statusFilter == null,
                onSelected: (_) => setState(() => _statusFilter = null),
              ),
              ChoiceChip(
                label: const Text('Diterima'),
                selected: _statusFilter == ComplaintStatus.received,
                onSelected: (_) =>
                    setState(() => _statusFilter = ComplaintStatus.received),
              ),
              ChoiceChip(
                label: const Text('Diproses'),
                selected: _statusFilter == ComplaintStatus.inProgress,
                onSelected: (_) =>
                    setState(() => _statusFilter = ComplaintStatus.inProgress),
              ),
              ChoiceChip(
                label: const Text('Selesai'),
                selected: _statusFilter == ComplaintStatus.resolved,
                onSelected: (_) =>
                    setState(() => _statusFilter = ComplaintStatus.resolved),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final c in filteredComplaints)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${c.category.label} · ${c.visibleHouseLabel}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        StatusPill(
                          label: switch (c.status) {
                            ComplaintStatus.received => 'Diterima',
                            ComplaintStatus.inProgress => 'Diproses',
                            ComplaintStatus.resolved => 'Selesai',
                            ComplaintStatus.rejected => 'Ditolak',
                          },
                          tone: switch (c.status) {
                            ComplaintStatus.resolved => SemanticTone.success,
                            ComplaintStatus.inProgress => SemanticTone.warning,
                            _ => SemanticTone.neutral,
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(c.description),
                    if (c.assignedGuardName != null)
                      Text(
                        'Ditugaskan ke: ${c.assignedGuardName}',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    if (c.hasBeforePhoto ||
                        c.hasAfterPhoto ||
                        c.beforePhotoBytes != null ||
                        c.afterPhotoBytes != null ||
                        (c.beforePhotoPath?.isNotEmpty ?? false) ||
                        (c.afterPhotoPath?.isNotEmpty ?? false)) ...<Widget>[
                      const SizedBox(height: 8),
                      Builder(
                        builder: (context) {
                          final items = <PhotoGalleryItem>[
                            if (c.hasBeforePhoto ||
                                c.beforePhotoBytes != null ||
                                (c.beforePhotoPath?.isNotEmpty ?? false))
                              PhotoGalleryItem(
                                title: 'Foto sebelum · ${c.category.label}',
                                subtitle: c.description,
                                imageBytes: c.beforePhotoBytes,
                                storageBucket: StorageBuckets.complaints,
                                storagePath: c.beforePhotoPath,
                                badgeLabel: 'Sebelum',
                                badgeTone: SemanticTone.neutral,
                              ),
                            if (c.hasAfterPhoto ||
                                c.afterPhotoBytes != null ||
                                (c.afterPhotoPath?.isNotEmpty ?? false))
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
                              for (
                                var i = 0;
                                i < items.length;
                                i++
                              ) ...<Widget>[
                                if (i > 0) const SizedBox(width: 8),
                                Expanded(
                                  child: AppPhotoThumbnail(
                                    height: 82,
                                    imageBytes: items[i].imageBytes,
                                    storageBucket: items[i].storageBucket,
                                    storagePath: items[i].storagePath,
                                    label: items[i].badgeLabel ?? 'Foto',
                                    badgeLabel: items[i].badgeLabel,
                                    badgeTone: items[i].badgeTone,
                                    onTap: () => AppPhotoViewerDialog.show(
                                      context,
                                      items: items,
                                      initialIndex: i,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ],
                    if (!isAuditor)
                      ComplaintModeration(
                        key: ValueKey<String>('moderation_${c.id}'),
                        repository: repo,
                        complaint: c,
                      ),
                    if (c.status != ComplaintStatus.resolved && !isAuditor)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            OutlinedButton(
                              onPressed: () => _openAssignDialog(context, c),
                              child: const Text('Tugaskan ke satpam'),
                            ),
                            FilledButton.icon(
                              onPressed: () =>
                                  _openCompleteComplaintDialog(context, c),
                              icon: const Icon(
                                Icons.camera_alt_outlined,
                                size: 16,
                              ),
                              label: const Text('Selesaikan (foto after)'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
        if (_tab == 'Pengumuman') ...<Widget>[
          AppSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  'Buat & kirim pengumuman',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _annTitleCtrl,
                  inputFormatters: AppInputFormatters.shortText,
                  decoration: InputDecoration(
                    labelText: context.l10n.fieldAnnouncementTitle,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _annBodyCtrl,
                  inputFormatters: AppInputFormatters.longText,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: context.l10n.fieldAnnouncementBody,
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('announcement_time_btn'),
                    onPressed: _pickEventTime,
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(
                      _annEventAt == null
                          ? context.l10n.announcementAddTime
                          : WibDateTime.formatEventTime(_annEventAt!),
                    ),
                  ),
                ),
                if (_annEventAt != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey<String>('announcement_time_clear'),
                      onPressed: () => setState(() => _annEventAt = null),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: Text(context.l10n.announcementRemoveTime),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  context.l10n.announcementTimeHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Text(
                  context.l10n.announcementRecipients,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    _audienceChip(
                      context.l10n.announcementAudienceAll,
                      _annBlocks.isEmpty,
                      _annBlocks.clear,
                    ),
                    for (final block in repo.houseBlocks)
                      _audienceChip(
                        context.l10n.announcementAudienceBlocks(block),
                        _annBlocks.contains(block),
                        () => _annBlocks.contains(block)
                            ? _annBlocks.remove(block)
                            : _annBlocks.add(block),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.l10n.markImportantAnnouncement),
                  value: _important,
                  onChanged: (v) => setState(() => _important = v),
                ),
                // AB-18: batas dari server, ditulis supaya tidak mengejutkan.
                Text(
                  'Notifikasi ke HP warga paling banyak 5 pengumuman per hari, '
                  'dan tanda penting 1 kali per hari. Selebihnya tetap terbit '
                  'di aplikasi.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilledButton.icon(
                      onPressed: isAuditor
                          ? null
                          : () async {
                              final agreed = await ensureTermsAccepted(
                                context,
                                repo,
                              );
                              if (!agreed || !context.mounted) return;
                              final res = repo.publishAnnouncement(
                                title: _annTitleCtrl.text,
                                body: _annBodyCtrl.text,
                                isImportant: _important,
                                eventAtWib: _annEventAt,
                                targetBlocks: _annBlocks.toList()..sort(),
                              );
                              if (res.isFailure) {
                                _showMessage(
                                  context,
                                  res.errorOrNull!.message,
                                  isError: true,
                                );
                                return;
                              }
                              _annTitleCtrl.clear();
                              _annBodyCtrl.clear();
                              setState(() {
                                _annBlocks.clear();
                                _annEventAt = null;
                              });
                              final published = res.valueOrNull!;
                              _showMessage(
                                context,
                                // AB-24: link/nomor panjang perlu dicek
                                // pengurus lain dulu.
                                published.hasSensitiveContent
                                    ? 'Pengumuman berisi link atau nomor. Bila ada pengurus inti lain, pengumuman baru dikirim ke warga setelah salah satu dari mereka menyetujuinya.'
                                    : context.l10n.announcementPublishedTo(
                                        announcementAudience(
                                          context.l10n,
                                          published.targetBlocks,
                                        ),
                                      ),
                              );
                            },
                      icon: const Icon(Icons.campaign, size: 18),
                      label: const Text('Terbitkan pengumuman'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        final text = announcementShareText(
                          title: _annTitleCtrl.text,
                          body: _annBodyCtrl.text,
                          signature: 'Pengurus ${repo.config.complexName}',
                          eventAtWib: _annEventAt,
                        );
                        Clipboard.setData(ClipboardData(text: text));
                        _showMessage(
                          context,
                          'Teks pengumuman disalin untuk Grup WhatsApp.',
                        );
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Salin untuk WhatsApp'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (final a in repo.announcements)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            a.title,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (a.isImportant)
                          StatusPill(
                            label: context.l10n.announcementImportant,
                            tone: SemanticTone.warning,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    AnnouncementMeta(announcement: a, nowWib: repo.nowWib),
                    const SizedBox(height: 4),
                    Text(a.body, style: const TextStyle(fontSize: 14)),
                    const SizedBox(height: 4),
                    Text(
                      '${a.publishedByName} · Dibaca ${a.readHouseIds.length} rumah',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    AnnouncementSafetyNote(announcement: a),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// P23-Pengurus + P24-Serah-terima + P25-Pengaturan-komplek (incl. Task 6.10 FeatureFlags).
class AdminGovernanceSettingsSection extends StatefulWidget {
  const AdminGovernanceSettingsSection({
    super.key,
    required this.repository,
    this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController? nav;

  @override
  State<AdminGovernanceSettingsSection> createState() =>
      _AdminGovernanceSettingsSectionState();
}

class _AdminGovernanceSettingsSectionState
    extends State<AdminGovernanceSettingsSection> {
  void _showMessage(BuildContext context, String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? AppColors.dangerCard : null,
        content: Text(msg),
      ),
    );
  }

  /// Turning QR on blocks patrol photos without a scan, so ask first and
  /// offer the stickers page.
  Future<void> _setQrCheckpoint(BuildContext context, bool on) async {
    final repo = widget.repository;
    if (on) {
      final l10n = context.l10n;
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: AppDialogTitle(title: l10n.qrTurnOnTitle),
          content: Text(l10n.qrTurnOnBody),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('stickers'),
              child: Text(l10n.qrTurnOnSeeStickers),
            ),
            FilledButton(
              key: const ValueKey<String>('qr_turn_on_confirm'),
              onPressed: () => Navigator.of(ctx).pop('on'),
              child: Text(l10n.qrTurnOnConfirm),
            ),
          ],
        ),
      );
      if (!context.mounted) return;
      if (choice == 'stickers') {
        await PatrolQrStickersView.open(context, repo);
        return;
      }
      if (choice != 'on') return;
    }
    final res = repo.updateFeatureFlags(
      repo.config.featureFlags.copyWith(qrCheckpoint: on),
    );
    if (res.isFailure && context.mounted) {
      _showMessage(context, res.errorOrNull!.message, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final cfg = repo.config;
    final flags = cfg.featureFlags;
    final isAuditor = repo.currentUser.isReadOnlyCommittee;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ComplexNameCard(repository: repo),
        const SizedBox(height: 12),
        CommitteeAccessCard(repository: repo, nav: widget.nav),
        const SizedBox(height: 12),
        CommitteeHandoverCard(repository: repo),
        const SizedBox(height: 12),
        const LanguagePickerCard(),
        const SizedBox(height: 12),
        const ThemePickerCard(),
        const SizedBox(height: 12),
        AppSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Aturan komplek & kebijakan internal',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Interval patroli: ${cfg.patrolIntervalHours} jam · Toleransi: ${cfg.patrolToleranceMinutes} mnt\n'
                'Batas kas tunai: ${RupiahFormatter.format(cfg.cashRegisterMaxIdr)} · Dual-approval: ${RupiahFormatter.format(cfg.expenseDualApprovalThresholdIdr)}\n'
                'Batas potongan ronde (rahasia pengurus): ${cfg.missedRoundDeductionCapPercent}% dari gaji pokok',
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton(
                    onPressed: isAuditor
                        ? null
                        : () {
                            final nextCap =
                                cfg.missedRoundDeductionCapPercent == 20
                                ? 15
                                : 20;
                            final res = repo.updateComplexConfig(
                              cfg.copyWith(
                                missedRoundDeductionCapPercent: nextCap,
                              ),
                            );
                            _showMessage(
                              context,
                              res.isFailure
                                  ? res.errorOrNull!.message
                                  : 'Batas potongan internal diubah ke $nextCap%.',
                              isError: res.isFailure,
                            );
                          },
                    child: const Text('Ubah batas potongan (20% / 15%)'),
                  ),
                  OutlinedButton(
                    onPressed: isAuditor
                        ? null
                        : () {
                            final nextInterval = cfg.patrolIntervalHours == 3
                                ? 2
                                : 3;
                            final res = repo.updateComplexConfig(
                              cfg.copyWith(patrolIntervalHours: nextInterval),
                            );
                            _showMessage(
                              context,
                              res.isFailure
                                  ? res.errorOrNull!.message
                                  : 'Interval patroli diubah ke $nextInterval jam.',
                              isError: res.isFailure,
                            );
                          },
                    child: const Text('Ubah interval patroli (2j / 3j)'),
                  ),
                ],
              ),
              const Divider(height: 24),
              const Text(
                'Modul pelengkap opsional',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                key: const ValueKey<String>('flag_kegiatan_voting'),
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.flagCommunityVoting),
                value: flags.kegiatanVoting,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(kegiatanVoting: v),
                      ),
              ),
              SwitchListTile(
                key: const ValueKey<String>('flag_buku_tamu'),
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.flagGateGuestbook),
                subtitle: const Text(
                  'Satpam mencatat tamu, warga menyetujui dari HP.',
                ),
                value: flags.bukuTamu,
                onChanged: isAuditor
                    ? null
                    : (v) =>
                          repo.updateFeatureFlags(flags.copyWith(bukuTamu: v)),
              ),
              SwitchListTile(
                key: const ValueKey<String>('flag_qr_checkpoint'),
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.flagQrCheckpoint),
                subtitle: Text(context.l10n.flagQrCheckpointHint),
                value: flags.qrCheckpoint,
                onChanged: isAuditor
                    ? null
                    : (v) => unawaited(_setQrCheckpoint(context, v)),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey<String>('qr_stickers_btn'),
                  onPressed: () =>
                      unawaited(PatrolQrStickersView.open(context, repo)),
                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                  label: Text(context.l10n.qrStickersButton),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.flagEntrustedHouses),
                value: flags.titipRumah,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(titipRumah: v),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.flagNeighborHelp),
                value: flags.tolongMenolong,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(tolongMenolong: v, pinjamBarang: v),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.flagResidentDirectory),
                value: flags.usahaWarga,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(usahaWarga: v),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.flagGangCompetition),
                value: flags.lombaGang,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(lombaGang: v, hadiahWargaTeraktif: v),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.flagNightWatchNews),
                value: flags.rondaWarga,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(rondaWarga: v, kabarWarga: v),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.flagCommitteeAppreciation),
                value: flags.apresiasiPengurus,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(apresiasiPengurus: v),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// P29-Kapasitas-aplikasi + impor rumah opsional + P31-Ekspor-pulihkan.
class AdminSystemAndSetupSection extends StatefulWidget {
  const AdminSystemAndSetupSection({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  State<AdminSystemAndSetupSection> createState() =>
      _AdminSystemAndSetupSectionState();
}

class _AdminSystemAndSetupSectionState
    extends State<AdminSystemAndSetupSection> {
  static const int _avgCompressedPhotoKb = 70;
  static const int _supabaseStorageFreeMb = 1024;
  static const int _googleDriveFreeMb = 15 * 1024;

  late final _csvSetupCtrl = TextEditingController(
    text: widget.repository.isDemoMode
        ? 'A,15,Gang Melati\nB,10,Gang Kenanga\nC,11,Gang Mawar'
        : '',
  );
  List<ImportedHouseRow>? _pendingExcelRows;
  LegacyExcelPlan? _pendingLegacyPlan;

  /// ML-14: old arrears from the same Excel file go to
  /// `batch_save_legacy_arrears` (it also creates houses still missing).
  Future<void> _saveLegacyPlan(
    BuildContext context,
    LegacyExcelPlan plan,
  ) async {
    final api = legacyBackendFor(context, widget.repository);
    final res = await api.saveBatch(entries: plan.entries);
    if (!context.mounted) return;
    final l10n = context.l10n;
    switch (res) {
      case AppSuccess(:final value):
        _showMessage(
          context,
          value.conflicts.isEmpty
              ? l10n.lmSaved(value.inserted + value.updated, value.deleted)
              : l10n.lmSavedWithConflicts(
                  value.inserted + value.updated,
                  value.conflicts.length,
                ),
        );
      case AppFailure(:final error):
        _showMessage(context, error.message, isError: true);
    }
  }

  String? _exportedPreview;
  RemoteSystemCapacityMetrics? _liveMetrics;
  bool _loadingMetrics = false;
  bool _requestedInitialMetrics = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_requestedInitialMetrics) {
      _requestedInitialMetrics = true;
      unawaited(_refreshCapacityMetrics());
    }
  }

  Future<void> _refreshCapacityMetrics() async {
    final rpc = AppSessionScope.maybeOf(context)?.effectiveRpcGateway;
    if (rpc == null || widget.repository.isDemoMode || _loadingMetrics) return;
    setState(() => _loadingMetrics = true);
    final res = await rpc.getSystemCapacityMetrics();
    if (!mounted) return;
    setState(() {
      _loadingMetrics = false;
      if (res.isSuccess) {
        _liveMetrics = res.valueOrNull;
      }
    });
  }

  @override
  void dispose() {
    _csvSetupCtrl.dispose();
    super.dispose();
  }

  void _showMessage(BuildContext context, String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? AppColors.dangerCard : null,
        content: Text(msg),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final isAuditor = repo.currentUser.isReadOnlyCommittee;
    final metrics = _liveMetrics;

    // F5.7: Dynamic 30-day rolling photo capacity calculator (~70 KB/photo).
    final gangCount = repo.checkpoints.isEmpty ? 3 : repo.checkpoints.length;
    final photosPerGang = repo.config.patrolMinPhotosPerCheckpoint;
    final roundsPerDay =
        (24 /
                (repo.config.patrolIntervalHours <= 0
                    ? 3
                    : repo.config.patrolIntervalHours))
            .round();
    final patrolPhotosPerMonth = gangCount * photosPerGang * roundsPerDay * 30;
    final miscPhotosPerMonth =
        (repo.houses.isEmpty ? 40 : repo.houses.length) * 2 + 160;
    final totalMonthlyPhotosEst = patrolPhotosPerMonth + miscPhotosPerMonth;
    final monthlyStorageMbEst =
        ((totalMonthlyPhotosEst * _avgCompressedPhotoKb) / 1024).round().clamp(
          1,
          _supabaseStorageFreeMb,
        );
    final maxComplexesOnFreeStorage =
        (_supabaseStorageFreeMb / (monthlyStorageMbEst + 40)).floor().clamp(
          1,
          20,
        );

    final activePhotosCount =
        metrics?.patrolPhotosUnarchived ??
        repo.patrolRounds.fold<int>(0, (sum, r) => sum + r.photos.length);
    final activeStorageMb =
        ((activePhotosCount * _avgCompressedPhotoKb) / 1024);
    final storageProgress = (activeStorageMb / _supabaseStorageFreeMb).clamp(
      0.01,
      1.0,
    );

    final dbUsedMb = metrics != null
        ? metrics.dbSizeBytes / (1024 * 1024)
        : (2.4 + repo.houses.length * 0.08 + repo.transactions.length * 0.01);
    final dbLimitMb = metrics != null
        ? metrics.dbFreeLimitBytes / (1024 * 1024)
        : 500.0;
    final dbProgress = (dbUsedMb / (dbLimitMb <= 0 ? 500.0 : dbLimitMb)).clamp(
      0.01,
      1.0,
    );
    final dbPercentText = (dbProgress * 100).toStringAsFixed(1);

    final driveYearlyMbEst = monthlyStorageMbEst * 12;
    final driveProgress = (driveYearlyMbEst / _googleDriveFreeMb).clamp(
      0.01,
      1.0,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSurfaceCard(
          key: const ValueKey<String>('p29_system_capacity_card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      'Kapasitas sistem & umpan balik warga',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (!repo.isDemoMode)
                    IconButton(
                      tooltip: 'Muat ulang metrik server',
                      icon: _loadingMetrics
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18),
                      onPressed: _loadingMetrics
                          ? null
                          : _refreshCapacityMetrics,
                    ),
                ],
              ),
              if (metrics != null && metrics.isWarning80Percent) ...<Widget>[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSurface,
                    borderRadius: BorderRadius.circular(AppSpacing.r(10)),
                    border: Border.all(color: AppColors.dangerBorder),
                  ),
                  child: Text(
                    'Peringatan: Pemakaian database melebihi 80%. Segera jalankan arsip data lama atau siapkan server komplek khusus.',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.dangerText,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              _QuotaBar(
                label:
                    'Supabase Database (${dbLimitMb.round()} MB paket gratis)',
                usedText: '${dbUsedMb.toStringAsFixed(1)} MB ($dbPercentText%)',
                progress: dbProgress,
              ),
              _QuotaBar(
                label: 'Supabase Storage Aktif 30 Hari (1 GB sebelum arsip)',
                usedText:
                    '${activeStorageMb.toStringAsFixed(1)} MB · $activePhotosCount foto aktif',
                progress: storageProgress,
              ),
              _QuotaBar(
                label: 'Arsip Google Drive > 30 Hari (15 GB gratis)',
                usedText:
                    'Est. ${(driveYearlyMbEst / 1024).toStringAsFixed(1)} GB / tahun',
                progress: driveProgress,
              ),
              const SizedBox(height: 6),
              Container(
                key: const ValueKey<String>('f57_photo_capacity_projection'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppSpacing.r(10)),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Proyeksi foto & retensi otomatis 30 hari',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$gangCount titik patroli × $photosPerGang foto × $roundsPerDay ronde/hari × 30 hari + bukti bayar ≈ $totalMonthlyPhotosEst foto/bulan '
                      '(±$_avgCompressedPhotoKb KB/foto ≈ $monthlyStorageMbEst MB/bulan/komplek). '
                      'Foto > 30 hari diarsip otomatis ke Google Drive sehingga 1 GB Supabase Storage muat ±$maxComplexesOnFreeStorage komplek di paket Rp0.',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: AppColors.textSecondary,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    if (metrics != null) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        'Server aktif: ${metrics.complexCount} komplek · ${metrics.activeUsersCount} pengguna · ${metrics.pendingNotifications} antrean notifikasi.',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Divider(height: 20),
              const Text(
                'Masukan & laporan masalah dari warga',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              for (final fb in repo.feedbackItems)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '• ${fb.houseLabel} (${fb.category}, ${fb.satisfactionScore}★): ${fb.description}',
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Impor data rumah dari Excel',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  StatusPill(label: 'Opsional', tone: SemanticTone.neutral),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Tidak wajib. Rumah juga terbentuk sendiri dari warga yang mendaftar lewat link. Pakai ini kalau sudah punya daftar rumah (kolom Blok,Nomor,Gang).',
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _csvSetupCtrl,
                inputFormatters: AppInputFormatters.csv,
                maxLines: 3,
                onChanged: (_) {
                  _pendingExcelRows = null;
                  _pendingLegacyPlan = null;
                },
                decoration: InputDecoration(
                  hintMaxLines: 2,
                  hintText: context.l10n.hintCsvHouses,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: () {
                      final template = ExcelHouseImporter.createTemplateExcel();
                      unawaited(
                        ShareService.shareBytes(
                          bytes: template,
                          fileName: 'template-rumah-komplek.xlsx',
                          mimeType:
                              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                          subject: 'Template Import Rumah Excel',
                        ),
                      );
                    },
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Unduh template Excel'),
                  ),
                  OutlinedButton.icon(
                    onPressed: isAuditor
                        ? null
                        : () async {
                            final bytes = await ShareService.pickFileBytes(
                              accept: '.xlsx',
                            );
                            if (bytes == null || !context.mounted) return;
                            try {
                              final parsed =
                                  await ExcelHouseImporter.parseExcelBytesAsync(
                                    bytes,
                                  );
                              if (!context.mounted) return;
                              final validRows = parsed
                                  .where((r) => r.isValid)
                                  .toList();
                              final invalidCount =
                                  parsed.length - validRows.length;
                              if (validRows.isEmpty) {
                                _showMessage(
                                  context,
                                  'Tidak ada baris rumah valid di file Excel.',
                                  isError: true,
                                );
                                return;
                              }
                              _pendingExcelRows = validRows;
                              _csvSetupCtrl.text = validRows
                                  .map(
                                    (r) =>
                                        '${r.block},${r.number},${r.gang},${r.status}',
                                  )
                                  .join('\n');
                              final plan = LegacyExcelPlan.build(
                                validRows,
                                appStartMonth: repo.appStartMonth,
                                defaultRateIdr:
                                    repo.legacySettings.defaultRateIdr,
                              );
                              setState(() => _pendingLegacyPlan = plan);
                              _showMessage(
                                context,
                                invalidCount > 0
                                    ? '${validRows.length} baris siap diimpor ($invalidCount baris tidak valid dilewati). Klik impor untuk menyimpan.'
                                    : '${validRows.length} baris rumah siap diimpor. Periksa lalu klik impor.',
                              );
                            } on Object {
                              if (!context.mounted) return;
                              _showMessage(
                                context,
                                'File tidak dapat dibaca sebagai Excel (.xlsx).',
                                isError: true,
                              );
                            }
                          },
                    icon: const Icon(Icons.upload_file_outlined, size: 18),
                    label: const Text('Pilih file Excel'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('open_legacy_migration_btn'),
                    onPressed: () =>
                        openLegacyMigrationView(context, widget.repository),
                    icon: const Icon(Icons.history_edu_outlined, size: 18),
                    label: Text(context.l10n.lmTitle),
                  ),
                  OutlinedButton.icon(
                    onPressed: isAuditor
                        ? null
                        : () {
                            final excelRows = _pendingExcelRows;
                            final res =
                                excelRows != null && excelRows.isNotEmpty
                                ? repo.importStructuredHouses(
                                    excelRows
                                        .map(
                                          (r) => (
                                            block: r.block,
                                            number: r.number,
                                            gang: r.gang,
                                            status: r.parsedStatus,
                                          ),
                                        )
                                        .toList(),
                                  )
                                : repo.importHousesFromCsvSetup(
                                    _csvSetupCtrl.text,
                                  );
                            final plan = _pendingLegacyPlan;
                            if (res.isSuccess) {
                              _pendingExcelRows = null;
                              setState(() => _pendingLegacyPlan = null);
                            }
                            _showMessage(
                              context,
                              res.isFailure
                                  ? res.errorOrNull!.message
                                  : '${res.valueOrNull} baris rumah terbaca. Rumah yang belum ada sudah ditambahkan.',
                              isError: res.isFailure,
                            );
                            if (res.isSuccess &&
                                plan != null &&
                                !plan.isEmpty) {
                              unawaited(_saveLegacyPlan(context, plan));
                            }
                          },
                    icon: const Icon(Icons.upload_file, size: 18),
                    label: const Text('Impor rumah'),
                  ),
                ],
              ),
              if (_pendingLegacyPlan != null &&
                  !_pendingLegacyPlan!.isEmpty) ...<Widget>[
                const SizedBox(height: 8),
                _LegacyPlanPreview(plan: _pendingLegacyPlan!),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                'Ekspor & cadangkan data komplek',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Tersedia untuk seluruh pengurus eksekutif sebagai cadangan portabel lintas layanan.',
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  FilledButton.icon(
                    key: const ValueKey<String>('export_json_snapshot_btn'),
                    onPressed: () {
                      final res = repo.exportComplexSnapshotJson();
                      if (res.isFailure) {
                        _showMessage(
                          context,
                          res.errorOrNull!.message,
                          isError: true,
                        );
                        return;
                      }
                      setState(() => _exportedPreview = res.valueOrNull);
                      Clipboard.setData(ClipboardData(text: res.valueOrNull!));
                      _showMessage(
                        context,
                        'Snapshot JSON diekspor & disalin ke clipboard.',
                      );
                    },
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Ekspor snapshot JSON'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('export_csv_backup_btn'),
                    onPressed: () {
                      final csvText = repo.exportFullBackupCsv();
                      setState(
                        () => _exportedPreview = csvText.substring(
                          0,
                          csvText.length.clamp(0, 320),
                        ),
                      );
                      Clipboard.setData(ClipboardData(text: csvText));
                      _showMessage(
                        context,
                        'Backup CSV (siap buka di Excel) disalin ke clipboard.',
                      );
                    },
                    icon: const Icon(Icons.table_chart_outlined, size: 18),
                    label: const Text('Ekspor Backup CSV (Excel)'),
                  ),
                ],
              ),
              if (_exportedPreview != null) ...<Widget>[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppSpacing.r(10)),
                  ),
                  child: Text(_exportedPreview!, style: AppTypography.mono()),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _QuotaBar extends StatelessWidget {
  const _QuotaBar({
    required this.label,
    required this.usedText,
    required this.progress,
  });

  final String label;
  final String usedText;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(label, style: const TextStyle(fontSize: 14)),
              ),
              Text(
                usedText,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }
}

class _LegacyPlanPreview extends StatelessWidget {
  const _LegacyPlanPreview({required this.plan});

  final LegacyExcelPlan plan;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      key: const ValueKey<String>('excel_legacy_preview'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: plan.issues.isEmpty
            ? AppColors.surfaceSubtle
            : AppColors.warningBg,
        borderRadius: BorderRadius.circular(AppSpacing.r(10)),
        border: Border.all(
          color: plan.issues.isEmpty
              ? AppColors.border
              : AppColors.warningBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            l10n.lmExcelPreview(
              plan.entries.length,
              plan.monthCount,
              plan.lumpsumCount,
              plan.prepaidCount,
            ),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          for (final issue in plan.issues.take(8))
            Text(
              '${issue.houseLabel}: ${issue.message}',
              style: TextStyle(fontSize: 14, color: AppColors.warningText),
            ),
          if (plan.issues.length > 8)
            Text(
              l10n.lmExcelMoreIssues(plan.issues.length - 8),
              style: TextStyle(fontSize: 14, color: AppColors.warningText),
            ),
        ],
      ),
    );
  }
}

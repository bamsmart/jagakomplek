import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_picker.dart';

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
  final _annTitleCtrl = TextEditingController();
  final _annBodyCtrl = TextEditingController();
  String _audience = 'Semua warga';
  bool _important = false;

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

  void _openAssignDialog(BuildContext context, Complaint c) {
    final repo = widget.repository;
    String selectedGuardId = repo.guards.first.id;
    final noteCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Tugaskan ke satpam (P19)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              DropdownButtonFormField<String>(
                initialValue: selectedGuardId,
                decoration: const InputDecoration(labelText: 'Pilih satpam'),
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
                decoration: const InputDecoration(
                  labelText: 'Arahan untuk satpam',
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
    );
  }

  void _openCompleteComplaintDialog(BuildContext context, Complaint c) {
    final repo = widget.repository;
    final noteCtrl = TextEditingController();
    Uint8List? afterPhotoBytes;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text('Selesaikan keluhan (${c.visibleHouseLabel})'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppPhotoPickerCard(
                  title: 'Foto sesudah (after)',
                  subtitle: 'Wajib lampirkan bukti foto penyelesaian.',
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
                  decoration: const InputDecoration(
                    labelText: 'Catatan penyelesaian',
                    hintText: 'Contoh: Sudah diperbaiki dan berfungsi normal',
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final isAuditor = repo.currentUser.isAuditorOnly;
    final filteredComplaints = repo.complaints.where((c) {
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
        if (_tab == 'Keluhan') ...<Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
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
                          fontSize: 12,
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    if (c.hasBeforePhoto ||
                        c.hasAfterPhoto ||
                        c.beforePhotoBytes != null ||
                        c.afterPhotoBytes != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Builder(
                        builder: (context) {
                          final items = <PhotoGalleryItem>[
                            if (c.hasBeforePhoto || c.beforePhotoBytes != null)
                              PhotoGalleryItem(
                                title: 'Foto sebelum · ${c.category.label}',
                                subtitle: c.description,
                                imageBytes: c.beforePhotoBytes,
                                badgeLabel: 'Sebelum',
                                badgeTone: SemanticTone.neutral,
                              ),
                            if (c.hasAfterPhoto || c.afterPhotoBytes != null)
                              PhotoGalleryItem(
                                title: 'Foto sesudah · ${c.category.label}',
                                subtitle: c.description,
                                imageBytes: c.afterPhotoBytes,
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
                  'Buat & kirim pengumuman (P21)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _annTitleCtrl,
                  inputFormatters: AppInputFormatters.shortText,
                  decoration: const InputDecoration(
                    labelText: 'Judul pengumuman',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _annBodyCtrl,
                  inputFormatters: AppInputFormatters.longText,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Isi pengumuman',
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children:
                      <String>[
                        'Semua warga',
                        'Blok A',
                        'Blok B',
                        'Pemilik saja',
                      ].map((aud) {
                        return ChoiceChip(
                          label: Text(aud),
                          selected: _audience == aud,
                          onSelected: (_) => setState(() => _audience = aud),
                        );
                      }).toList(),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Tandai pengumuman penting'),
                  value: _important,
                  onChanged: (v) => setState(() => _important = v),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilledButton.icon(
                      onPressed: isAuditor
                          ? null
                          : () {
                              final res = repo.publishAnnouncement(
                                title: _annTitleCtrl.text,
                                body: _annBodyCtrl.text,
                                audienceLabel: _audience,
                                isImportant: _important,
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
                              _showMessage(
                                context,
                                'Pengumuman diterbitkan ke $_audience.',
                              );
                            },
                      icon: const Icon(Icons.campaign, size: 18),
                      label: const Text('Terbitkan pengumuman'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        final text =
                            '*${_annTitleCtrl.text.trim()}*\n\n${_annBodyCtrl.text.trim()}\n\n— Pengurus ${repo.config.complexName}';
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
                        StatusPill(
                          label: a.audienceLabel,
                          tone: a.isImportant
                              ? SemanticTone.warning
                              : SemanticTone.neutral,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(a.body, style: const TextStyle(fontSize: 13)),
                    const SizedBox(height: 4),
                    Text(
                      '${a.publishedByName} · Dibaca ${a.readHouseIds.length} rumah',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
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
  const AdminGovernanceSettingsSection({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  State<AdminGovernanceSettingsSection> createState() =>
      _AdminGovernanceSettingsSectionState();
}

class _AdminGovernanceSettingsSectionState
    extends State<AdminGovernanceSettingsSection> {
  final _toNameCtrl = TextEditingController(
    text: 'Bapak Hendra / Pengurus Baru',
  );
  final _varianceNoteCtrl = TextEditingController(text: 'Tidak ada selisih');
  String _position = 'Bendahara';

  @override
  void dispose() {
    _toNameCtrl.dispose();
    _varianceNoteCtrl.dispose();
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
    final cfg = repo.config;
    final flags = cfg.featureFlags;
    final isAuditor = repo.currentUser.isAuditorOnly;
    final committeeUsers = repo.demoAccounts
        .where((u) => u.hasCommitteeRole)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Struktur pengurus & Pemeriksa Kas (P23)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              for (final u in committeeUsers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              u.fullName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              u.committeePositions
                                  .map((p) => p.label)
                                  .join(', '),
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      StatusPill(
                        label: u.isAuditorOnly ? 'Baca saja' : 'Aktif',
                        tone: u.isAuditorOnly
                            ? SemanticTone.neutral
                            : SemanticTone.success,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const ThemePickerCard(),
        const SizedBox(height: 12),
        AppSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                'Serah terima jabatan 5 langkah (P24)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                '1. Pilih penerus · 2. Cek saldo rekening · 3. Catat berita acara · 4. Pengurus baru konfirmasi · 5. Alihkan rekening & hak akses.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _position,
                decoration: const InputDecoration(labelText: 'Jabatan'),
                items:
                    const <String>[
                          'Bendahara',
                          'Ketua',
                          'Koordinator Keamanan',
                          'Sekretaris',
                        ]
                        .map(
                          (p) => DropdownMenuItem<String>(
                            value: p,
                            child: Text(p),
                          ),
                        )
                        .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _position = v);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _toNameCtrl,
                inputFormatters: AppInputFormatters.personName,
                decoration: const InputDecoration(
                  labelText: 'Nama pengurus penerus',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _varianceNoteCtrl,
                inputFormatters: AppInputFormatters.note,
                decoration: const InputDecoration(
                  labelText: 'Catatan verifikasi saldo / selisih',
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: isAuditor
                    ? null
                    : () {
                        final res = repo.initiateCommitteeHandover(
                          toOfficerUserId: 'user_new_officer',
                          toOfficerName: _toNameCtrl.text,
                          positionLabel: _position,
                          varianceNote: _varianceNoteCtrl.text,
                        );
                        _showMessage(
                          context,
                          res.isFailure
                              ? res.errorOrNull!.message
                              : 'Berita acara serah terima dimulai (Langkah 3/5).',
                          isError: res.isFailure,
                        );
                      },
                child: const Text('Mulai serah terima jabatan'),
              ),
              for (final h in repo.handovers)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: AppSurfaceCard(
                    backgroundColor: AppColors.surfaceSubtle,
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '${h.positionLabel}: ${h.fromOfficerName} -> ${h.toOfficerName}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'Saldo: ${RupiahFormatter.format(h.verifiedBalanceIdr)} · ${h.varianceNote}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        if (h.completedAtWib == null && !isAuditor)
                          FilledButton(
                            onPressed: () {
                              final res = repo.completeCommitteeHandover(h.id);
                              _showMessage(
                                context,
                                res.isFailure
                                    ? res.errorOrNull!.message
                                    : 'Serah terima selesai (5/5).',
                                isError: res.isFailure,
                              );
                            },
                            child: const Text('Selesaikan (5/5)'),
                          )
                        else
                          const StatusPill(
                            label: 'Selesai',
                            tone: SemanticTone.success,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Aturan komplek & kebijakan internal (P25)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Interval patroli: ${cfg.patrolIntervalHours} jam · Toleransi: ${cfg.patrolToleranceMinutes} mnt\n'
                'Batas kas tunai: ${RupiahFormatter.format(cfg.cashRegisterMaxIdr)} · Dual-approval: ${RupiahFormatter.format(cfg.expenseDualApprovalThresholdIdr)}\n'
                'Batas potongan ronde (rahasia pengurus): ${cfg.missedRoundDeductionCapPercent}% dari gaji pokok',
                style: const TextStyle(fontSize: 13),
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
                'Modul pelengkap opsional (Task 6.10 · default nonaktif)',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                key: const ValueKey<String>('flag_kegiatan_voting'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Kegiatan & Voting warga'),
                value: flags.kegiatanVoting,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(kegiatanVoting: v),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Titip Rumah'),
                value: flags.titipRumah,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(titipRumah: v),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tolong-menolong & Pinjam Barang'),
                value: flags.tolongMenolong,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(tolongMenolong: v, pinjamBarang: v),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Usaha Warga (Direktori)'),
                value: flags.usahaWarga,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(usahaWarga: v),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Lomba Gang & Hadiah Warga Teraktif'),
                value: flags.lombaGang,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(lombaGang: v, hadiahWargaTeraktif: v),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ronda Warga & Kabar Warga'),
                value: flags.rondaWarga,
                onChanged: isAuditor
                    ? null
                    : (v) => repo.updateFeatureFlags(
                        flags.copyWith(rondaWarga: v, kabarWarga: v),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Apresiasi Pengurus (Warga ke Pengurus)'),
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

/// P29-Kapasitas-aplikasi + P30-Setup-awal-komplek + P31-Ekspor-pulihkan.
class AdminSystemAndSetupSection extends StatefulWidget {
  const AdminSystemAndSetupSection({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  State<AdminSystemAndSetupSection> createState() =>
      _AdminSystemAndSetupSectionState();
}

class _AdminSystemAndSetupSectionState
    extends State<AdminSystemAndSetupSection> {
  final _csvSetupCtrl = TextEditingController(
    text: 'A,15,Gang Melati\nB,10,Gang Kenanga\nC,11,Gang Mawar',
  );
  String? _exportedPreview;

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
    final isAuditor = repo.currentUser.isAuditorOnly;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Kapasitas sistem & umpan balik warga (P29)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              const _QuotaBar(
                label: 'Supabase Database (500 MB free tier)',
                usedText: '18 MB (3,6%)',
                progress: 0.04,
              ),
              const _QuotaBar(
                label: 'Google Drive Foto Patroli & Bukti (15 GB free)',
                usedText: '1,2 GB (8,0%)',
                progress: 0.08,
              ),
              const _QuotaBar(
                label: 'Cloudflare Pages / Bandwidth',
                usedText: 'Rp0 / bulan · Aman',
                progress: 0.05,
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
                    style: const TextStyle(fontSize: 13),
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
              Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      'Setup awal komplek 11 langkah (P30)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  StatusPill(
                    label: repo.initialSetupLocked
                        ? 'Terkunci & Aktif'
                        : '${repo.setupCompletedSteps}/11 selesai',
                    tone: repo.initialSetupLocked
                        ? SemanticTone.success
                        : SemanticTone.warning,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Impor daftar rumah (Blok,Nomor,Gang):',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _csvSetupCtrl,
                inputFormatters: AppInputFormatters.csv,
                maxLines: 3,
                decoration: const InputDecoration(hintText: 'A,15,Gang Melati'),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: isAuditor
                        ? null
                        : () {
                            final res = repo.importHousesFromCsvSetup(
                              _csvSetupCtrl.text,
                            );
                            _showMessage(
                              context,
                              res.isFailure
                                  ? res.errorOrNull!.message
                                  : '${res.valueOrNull} rumah tervalidasi dari CSV.',
                              isError: res.isFailure,
                            );
                          },
                    icon: const Icon(Icons.upload_file, size: 18),
                    label: const Text('Validasi CSV rumah'),
                  ),
                  FilledButton.icon(
                    onPressed: (isAuditor || repo.initialSetupLocked)
                        ? null
                        : () {
                            final res = repo.lockInitialSetupAndOpen();
                            _showMessage(
                              context,
                              res.isFailure
                                  ? res.errorOrNull!.message
                                  : 'Setup dikunci & aplikasi siap dibuka untuk warga!',
                              isError: res.isFailure,
                            );
                          },
                    icon: const Icon(Icons.lock_outline, size: 18),
                    label: const Text('Kunci setup & buka untuk warga'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                'Ekspor & cadangkan data komplek (P31)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Hanya tersedia untuk Ketua dan Bendahara sebagai cadangan portabel lintas layanan.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 10),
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
              if (_exportedPreview != null) ...<Widget>[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppSpacing.r(10)),
                  ),
                  child: Text(
                    _exportedPreview!,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                  ),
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
                child: Text(label, style: const TextStyle(fontSize: 12)),
              ),
              Text(
                usedText,
                style: const TextStyle(
                  fontSize: 12,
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

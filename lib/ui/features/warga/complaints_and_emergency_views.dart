import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/share_service.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/content_safety_actions.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// W17-Lapor-keluhan: Category chips, description, and anonymous option (max 2/month).
class ReportComplaintView extends StatefulWidget {
  const ReportComplaintView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<ReportComplaintView> createState() => _ReportComplaintViewState();
}

class _ReportComplaintViewState extends State<ReportComplaintView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  ComplaintCategory _category = ComplaintCategory.lampuJalan;
  final TextEditingController _descController = TextEditingController();
  bool _isAnonymous = false;
  Uint8List? _photoBytes;
  bool _sending = false;

  Future<void> _submit() async {
    if (_sending || !_formKey.currentState!.validate()) return;
    // AB-15: cegah kirim dobel karena tombol ditekan berulang.
    setState(() => _sending = true);
    final agreed = await ensureTermsAccepted(context, widget.repository);
    if (!mounted) return;
    if (!agreed) {
      setState(() => _sending = false);
      return;
    }
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => _sending = false);
    });
    final messenger = ScaffoldMessenger.of(context);
    final res = widget.repository.submitComplaint(
      category: _category,
      description: _descController.text,
      isAnonymous: _isAnonymous,
      beforePhotoBytes: _photoBytes,
    );
    if (res.isFailure) {
      messenger.showSnackBar(SnackBar(content: Text(res.errorOrNull!.message)));
      return;
    }
    messenger.showSnackBar(
      const SnackBar(content: Text('Laporan diterima pengurus.')),
    );
    widget.nav.replaceTop(AppRoute.wargaKeluhan);
  }

  @override
  void dispose() {
    _descController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final house = widget.repository.currentHouse;
    final usedAnon = widget.repository.complaints
        .where(
          (c) =>
              c.houseId == house.id &&
              c.isAnonymous &&
              c.createdAtWib.year == widget.repository.nowWib.year &&
              c.createdAtWib.month == widget.repository.nowWib.month,
        )
        .length;
    final remainingAnon =
        (widget.repository.config.maxAnonymousComplaintsPerMonth - usedAnon)
            .clamp(0, 10);

    final l10n = context.l10n;
    return WargaShell(
      nav: widget.nav,
      title: l10n.reportComplaintTitle,
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text(
              'Kategori masalah',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ComplaintCategory.values.map((cat) {
                final label = switch (cat) {
                  ComplaintCategory.lampuJalan => 'Lampu jalan',
                  ComplaintCategory.sampah => 'Sampah',
                  ComplaintCategory.jalanRusak => 'Jalan rusak',
                  ComplaintCategory.keamanan => 'Keamanan',
                  ComplaintCategory.lainnya => 'Lainnya',
                };
                return ChoiceChip(
                  label: Text(label),
                  selected: _category == cat,
                  onSelected: (_) => setState(() => _category = cat),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            Form(
              key: _formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: TextFormField(
                key: const ValueKey<String>('complaint_desc_field'),
                controller: _descController,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: AppInputFormatters.longText,
                minLines: 4,
                maxLines: 6,
                textAlignVertical: TextAlignVertical.top,
                onChanged: (_) => setState(() {}),
                validator: (v) => AppInputValidators.validateRequiredText(
                  v,
                  fieldName: 'Deskripsi keluhan',
                  minLength: 10,
                ),
                decoration: InputDecoration(
                  labelText: l10n.fieldDescribeComplaint,
                  hintMaxLines: 2,
                  hintText: l10n.hintDescribeComplaint,
                  // Label & hint start at the top-left, like a note pad.
                  alignLabelWithHint: true,
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
            ),
            const SizedBox(height: 12),
            AppPhotoPickerCard(
              title: l10n.beforePhotoTitle,
              subtitle: l10n.beforePhotoSubtitle,
              mediaOcrService: widget.repository.mediaOcrService,
              isDemoMode: widget.repository.isDemoMode,
              photoBytes: _photoBytes,
              cameraButtonKey: const ValueKey<String>(
                'complaint_photo_camera_btn',
              ),
              galleryButtonKey: const ValueKey<String>(
                'complaint_photo_gallery_btn',
              ),
              demoSeedTag: 'complaint_before',
              onPhotoChanged: (bytes) => setState(() => _photoBytes = bytes),
            ),
            ModerationNote(l10n.complaintPhotoFormNote),
            const SizedBox(height: 12),
            AppSurfaceCard(
              child: SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _isAnonymous,
                onChanged: (v) => setState(() => _isAnonymous = v),
                title: Text(
                  'Kirim tanpa nama (anonim)',
                  style: AppTypography.title(15, weight: FontWeight.w700),
                ),
                subtitle: Text(
                  'Nomor rumah & gang tidak ditampilkan · sisa jatah $remainingAnon kali bulan ini',
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ),
            const SizedBox(height: 18),
            AppPrimaryButton(
              key: const ValueKey<String>('complaint_submit_btn'),
              label: l10n.submitReportBtn,
              icon: Icons.send_outlined,
              onPressed:
                  !_sending &&
                      AppInputValidators.validateRequiredText(
                            _descController.text,
                            fieldName: 'Deskripsi keluhan',
                            minLength: 10,
                          ) ==
                          null
                  ? _submit
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// W18-Keluhan-warga: List of resident complaints with status history & before/after flag.
class ComplaintListView extends StatefulWidget {
  const ComplaintListView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<ComplaintListView> createState() => _ComplaintListViewState();
}

class _ComplaintListViewState extends State<ComplaintListView> {
  /// null = Semua.
  ComplaintStatus? _filter;
  bool _loadedBlocks = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Server sudah menyaring blokir untuk warga biasa. Pengurus menerima semua
    // keluhan, jadi daftar blokirnya dimuat untuk disaring di halaman ini.
    if (_loadedBlocks || !widget.repository.currentUser.hasCommitteeRole) {
      return;
    }
    _loadedBlocks = true;
    unawaited(contentSafetyBackendOf(context, widget.repository).load());
  }

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    final nav = widget.nav;
    final all = repository.residentComplaints;
    int count(ComplaintStatus s) => all.where((c) => c.status == s).length;
    final complaints = _filter == null
        ? all
        : all.where((c) => c.status == _filter).toList();

    final l10n = context.l10n;
    return WargaShell(
      nav: nav,
      title: l10n.complaintsListTitle,
      floatingActionButton: all.isEmpty
          ? null
          : AppPillFab(
              key: const ValueKey<String>('lapor_baru_btn'),
              onPressed: () => nav.push(AppRoute.wargaLapor),
              icon: Icons.add,
              label: l10n.reportNewBtn,
            ),
      body: all.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: AppEmptyState(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: l10n.noComplaintsTitle,
                  message:
                      'Laporkan lampu jalan mati, sampah, atau kendala lingkungan agar cepat ditangani satpam dan pengurus.',
                  action: AppPrimaryButton(
                    label: l10n.createFirstReportBtn,
                    icon: Icons.add,
                    onPressed: () => nav.push(AppRoute.wargaLapor),
                  ),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
              itemCount: complaints.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: AppFilterChips<ComplaintStatus?>(
                      selected: _filter,
                      onSelected: (v) => setState(() => _filter = v),
                      options: <AppFilterOption<ComplaintStatus?>>[
                        AppFilterOption<ComplaintStatus?>(
                          null,
                          'Semua (${all.length})',
                        ),
                        for (final s in <ComplaintStatus>[
                          ComplaintStatus.inProgress,
                          ComplaintStatus.received,
                          ComplaintStatus.resolved,
                          ComplaintStatus.rejected,
                        ])
                          if (count(s) > 0)
                            AppFilterOption<ComplaintStatus?>(
                              s,
                              '${_statusLabel(s)} (${count(s)})',
                            ),
                      ],
                    ),
                  );
                }
                final c = complaints[index - 1];
                final (
                  String statusLabel,
                  SemanticTone tone,
                ) = switch (c.status) {
                  ComplaintStatus.received => (
                    'Diterima',
                    SemanticTone.neutral,
                  ),
                  ComplaintStatus.inProgress => (
                    'Diproses',
                    SemanticTone.warning,
                  ),
                  ComplaintStatus.resolved => ('Selesai', SemanticTone.success),
                  ComplaintStatus.rejected => ('Ditolak', SemanticTone.danger),
                };
                final statusIcon = switch (c.status) {
                  ComplaintStatus.received => Icons.inbox_outlined,
                  ComplaintStatus.inProgress => Icons.schedule,
                  ComplaintStatus.resolved => Icons.check_circle,
                  ComplaintStatus.rejected => Icons.cancel,
                };
                return AppPressable(
                  onTap: () {
                    repository.selectedComplaintId = c.id;
                    nav.push(AppRoute.wargaKeluhanDetail);
                  },
                  borderRadius: BorderRadius.circular(AppSpacing.r(18)),
                  child: AppSurfaceCard(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            MonoTag(c.visibleHouseLabel),
                            if (c.locationLabel != null) ...<Widget>[
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  c.locationLabel!,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ] else
                              const Spacer(),
                            const SizedBox(width: 8),
                            StatusPill(
                              label: statusLabel,
                              tone: tone,
                              icon: statusIcon,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          c.description,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.title(
                            17,
                            weight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.photo_camera_outlined,
                              size: 15,
                              color: AppColors.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Dilaporkan ${WibDateTime.formatDayMonthYear(c.createdAtWib)} · ${repository.isComplaintPhotoHeld(c)
                                    ? l10n.photoAwaitingReview
                                    : c.hasBeforePhoto
                                    ? (c.hasAfterPhoto ? 'Foto before + after' : 'Foto before tersedia')
                                    : (c.hasAfterPhoto ? 'Foto after tersedia' : 'Tanpa foto')}',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 22,
                              color: AppColors.textSecondary,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  static String _statusLabel(ComplaintStatus s) => switch (s) {
    ComplaintStatus.received => 'Diterima',
    ComplaintStatus.inProgress => 'Diproses',
    ComplaintStatus.resolved => 'Selesai',
    ComplaintStatus.rejected => 'Ditolak',
  };
}

/// W20-Darurat-aktif: Active emergency alert screen with responding guard timeline
/// and false-alarm cancellation.
class EmergencyActiveView extends StatelessWidget {
  const EmergencyActiveView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final alert = repository.activeEmergencyAlert;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        backgroundColor: AppColors.dangerCard,
        foregroundColor: Colors.white,
        title: const AppBarTitle(
          'Panggilan darurat aktif',
          style: TextStyle(color: Colors.white),
        ),
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () => nav.go(AppRoute.wargaHome),
        ),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.dangerCard,
                  borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    StatusPill(
                      label: alert?.status == EmergencyStatus.failed
                          ? 'Gagal kirim ke server'
                          : alert?.status == EmergencyStatus.sending
                          ? 'Mengirim sinyal...'
                          : context.l10n.sirenActiveBadge,
                      tone: alert?.status == EmergencyStatus.failed
                          ? SemanticTone.danger
                          : SemanticTone.warning,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      switch (alert?.status) {
                        EmergencyStatus.sending =>
                          'Mengirim sinyal darurat Rumah ${alert!.houseLabel}...',
                        EmergencyStatus.sent =>
                          'Sinyal darurat terkirim ke pos satpam & pengurus',
                        EmergencyStatus.failed =>
                          'Gagal mengirim sinyal otomatis — hubungi langsung di bawah',
                        EmergencyStatus.guardResponding =>
                          '${alert!.respondingGuardName ?? 'Satpam jaga'} sedang menuju Rumah ${alert.houseLabel}',
                        _ => 'Satpam terdekat menuju rumah Anda',
                      },
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      switch (alert?.status) {
                        EmergencyStatus.failed =>
                          'Koneksi terganggu. Segera ketuk tombol Telepon di bawah untuk menghubungi petugas.',
                        EmergencyStatus.sending =>
                          'Menghubungi pos satpam dan pengurus komplek...',
                        _ =>
                          'Lokasi rumah dan nama sudah dikirim otomatis ke HP pos satpam dan pengurus.',
                      },
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.dangerOnCardMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Builder(
                builder: (context) {
                  final ownGuardPhone = repository.currentGuard?.phone.trim();
                  final guardPhone =
                      (ownGuardPhone != null && ownGuardPhone.isNotEmpty)
                      ? ownGuardPhone
                      : repository.guards
                            .where((g) => g.isActive && g.phone.isNotEmpty)
                            .map((g) => g.phone)
                            .firstOrNull;
                  // Tanpa nomor yang boleh dilihat, tombol ini tidak ada
                  // gunanya; tombol 112 di bawah tetap tersedia.
                  if (guardPhone == null || guardPhone.trim().isEmpty) {
                    return const SizedBox.shrink();
                  }
                  final phoneSuffix =
                      ' (${AppInputValidators.formatIndonesianPhone(guardPhone)})';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppPrimaryButton(
                      key: const ValueKey<String>('emergency_call_guard_btn'),
                      label: context.l10n.callGuardPost(phoneSuffix),
                      icon: Icons.call,
                      onPressed: () => _dialEmergencyNumber(
                        context,
                        guardPhone,
                        'pos satpam',
                      ),
                    ),
                  );
                },
              ),
              AppSecondaryButton(
                key: const ValueKey<String>('emergency_call_112_btn'),
                label: context.l10n.callEmergency112,
                icon: Icons.local_hospital_outlined,
                onPressed: () =>
                    _dialEmergencyNumber(context, '112', 'darurat 112'),
              ),
              const SizedBox(height: 12),
              AppDangerButton(
                key: const ValueKey<String>('cancel_emergency_btn'),
                label: context.l10n.cancelFalseAlarmBtn,
                icon: Icons.cancel_outlined,
                height: 48,
                onPressed: () {
                  repository.cancelEmergencyFalseAlarm();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Panggilan darurat dibatalkan (salah tekan).',
                      ),
                    ),
                  );
                  nav.go(AppRoute.wargaHome);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Membuka aplikasi telepon dengan [phone] terisi. Bila HP tidak bisa membuka
/// aplikasi telepon, nomornya disalin supaya warga bisa menempelnya sendiri.
Future<void> _dialEmergencyNumber(
  BuildContext context,
  String phone,
  String label,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final opened = await ShareService.openDialer(phone);
  if (opened) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        'Aplikasi telepon tidak terbuka. Nomor $label ($phone) sudah disalin, tempel di aplikasi telepon.',
      ),
    ),
  );
}

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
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
  bool _isPickingPhoto = false;
  Uint8List? _photoBytes;
  String? _photoError;

  Future<void> _attachPhoto({required bool fromCamera}) async {
    if (_isPickingPhoto) return;
    setState(() {
      _isPickingPhoto = true;
      _photoError = null;
    });
    try {
      final result = fromCamera
          ? await widget.repository.mediaOcrService.capturePhoto()
          : await widget.repository.mediaOcrService.pickImageFromGallery();
      if (!mounted) return;
      setState(() {
        _isPickingPhoto = false;
        if (result != null) {
          _photoBytes = result.bytes;
        }
      });
    } on MediaOcrException catch (e) {
      if (!mounted) return;
      setState(() {
        _isPickingPhoto = false;
        _photoError = e.message;
      });
    }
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
              c.createdAtWib.month == widget.repository.nowWib.month,
        )
        .length;
    final remainingAnon =
        (widget.repository.config.maxAnonymousComplaintsPerMonth - usedAnon)
            .clamp(0, 10);

    return WargaShell(
      nav: widget.nav,
      title: 'Lapor keluhan',
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text(
              'Kategori masalah',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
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
                inputFormatters: AppInputFormatters.longText,
                maxLines: 4,
                validator: (v) => AppInputValidators.validateRequiredText(
                  v,
                  fieldName: 'Deskripsi keluhan',
                  minLength: 10,
                ),
                decoration: const InputDecoration(
                  labelText: 'Ceritakan keluhan',
                  hintText:
                      'Contoh: Lampu depan rumah A-10 mati sejak kemarin.',
                ),
              ),
            ),
            const SizedBox(height: 12),
            AppSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Foto kondisi (opsional)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isPickingPhoto
                              ? null
                              : () => _attachPhoto(fromCamera: true),
                          icon: const Icon(Icons.camera_alt_outlined, size: 18),
                          label: const Text('Ambil foto'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isPickingPhoto
                              ? null
                              : () => _attachPhoto(fromCamera: false),
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 18,
                          ),
                          label: const Text('Galeri'),
                        ),
                      ),
                    ],
                  ),
                  if (_photoError != null) ...<Widget>[
                    const SizedBox(height: 8),
                    StatusPill(label: _photoError!, tone: SemanticTone.danger),
                  ],
                  if (_photoBytes != null) ...<Widget>[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        height: 150,
                        width: double.infinity,
                        child: Image.memory(
                          _photoBytes!,
                          // Decode at preview size, not 1600 px: ~0.5 MB RAM instead of ~7 MB.
                          cacheWidth: 720,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const ColoredBox(
                            color: AppColors.surfaceSubtle,
                            child: Center(
                              child: Text('Foto keluhan terlampir'),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppSurfaceCard(
              child: SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _isAnonymous,
                onChanged: (v) => setState(() => _isAnonymous = v),
                title: const Text(
                  'Kirim tanpa nama (anonim)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'Nomor rumah & gang tidak ditampilkan · sisa jatah $remainingAnon kali bulan ini',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(height: 18),
            AppPrimaryButton(
              key: const ValueKey<String>('complaint_submit_btn'),
              label: 'Kirim laporan',
              icon: Icons.send_outlined,
              onPressed: () {
                if (!_formKey.currentState!.validate()) return;
                final res = widget.repository.submitComplaint(
                  category: _category,
                  description: _descController.text,
                  isAnonymous: _isAnonymous,
                );
                if (res.isFailure) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(res.errorOrNull!.message)),
                  );
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Laporan diterima pengurus.')),
                );
                widget.nav.go(AppRoute.wargaKeluhan);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// W18-Keluhan-warga: List of resident complaints with status history & before/after flag.
class ComplaintListView extends StatelessWidget {
  const ComplaintListView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final complaints = repository.complaints;

    return WargaShell(
      nav: nav,
      title: 'Keluhan warga',
      actions: <Widget>[
        TextButton.icon(
          key: const ValueKey<String>('lapor_baru_btn'),
          onPressed: () => nav.push(AppRoute.wargaLapor),
          icon: const Icon(Icons.add),
          label: const Text('Lapor baru'),
        ),
      ],
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: complaints.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final c = complaints[index];
          final (String statusLabel, SemanticTone tone) = switch (c.status) {
            ComplaintStatus.received => ('Diterima', SemanticTone.neutral),
            ComplaintStatus.inProgress => ('Diproses', SemanticTone.warning),
            ComplaintStatus.resolved => ('Selesai', SemanticTone.success),
            ComplaintStatus.rejected => ('Ditolak', SemanticTone.danger),
          };
          return AppPressable(
            onTap: () {
              repository.selectedComplaintId = c.id;
              nav.push(AppRoute.wargaKeluhanDetail);
            },
            borderRadius: BorderRadius.circular(18),
            child: AppSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(
                              c.visibleHouseLabel,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: AppColors.brandGreen,
                              ),
                            ),
                            if (c.locationLabel != null)
                              Text(
                                '· ${c.locationLabel}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(label: statusLabel, tone: tone),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    c.description,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Dilaporkan ${WibDateTime.formatDayMonthYear(c.createdAtWib)} · Foto before ${c.hasAfterPhoto ? '+ after' : 'tersedia'}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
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
        backgroundColor: AppColors.dangerCard,
        foregroundColor: Colors.white,
        title: const Text(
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
                    const StatusPill(
                      label: 'SIRINE POS & KOORDINATOR AKTIF',
                      tone: SemanticTone.warning,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      alert != null
                          ? '${alert.respondingGuardName ?? 'Pak Darto'} sedang menuju Rumah ${alert.houseLabel}'
                          : 'Satpam terdekat menuju rumah Anda',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Lokasi rumah dan nama sudah dikirim otomatis ke HP pos satpam dan pengurus.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.dangerOnCardMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AppPrimaryButton(
                label: 'Telepon Pos Satpam (0812 0000 1111)',
                icon: Icons.call,
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Menghubungi pos satpam...')),
                  );
                },
              ),
              const SizedBox(height: 10),
              AppSecondaryButton(
                label: 'Telepon 112 (Ambulans / Damkar / Polisi)',
                icon: Icons.local_hospital_outlined,
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Membuka panggilan darurat 112...'),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              TextButton(
                key: const ValueKey<String>('cancel_emergency_btn'),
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
                child: const Text(
                  'Batalkan (salah tekan)',
                  style: TextStyle(
                    color: AppColors.dangerText,
                    fontWeight: FontWeight.w700,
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

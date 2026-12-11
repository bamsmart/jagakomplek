import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/contact_picker_button.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_portrait.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_schedule_days.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_readiness_actions.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// P09-Jadwal-shift + P10-Monitoring-patroli + P11-Detail-patroli + P12..P14 + P27.
class AdminGuardsAndPatrolSection extends StatefulWidget {
  const AdminGuardsAndPatrolSection({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  State<AdminGuardsAndPatrolSection> createState() =>
      _AdminGuardsAndPatrolSectionState();
}

class _AdminGuardsAndPatrolSectionState
    extends State<AdminGuardsAndPatrolSection> {
  String _subTab = 'Patroli';

  Future<void> _changeGuardPhoto(BuildContext context, GuardProfile g) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await pickGuardFacePhoto(
        context,
        mediaOcrService: widget.repository.mediaOcrService,
        hasPhoto: g.photoBytes != null,
      );
      if (bytes == null) return;
      final res = widget.repository.setGuardPhoto(
        guardId: g.id,
        photoBytes: bytes.isEmpty ? null : bytes,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            res.isFailure
                ? res.errorOrNull!.message
                : bytes.isEmpty
                ? 'Foto ${g.fullName} dihapus.'
                : 'Foto ${g.fullName} tampil di beranda warga saat bertugas.',
          ),
        ),
      );
    } on MediaOcrException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _showAddGuardDialog(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    GuardType type = GuardType.reserve;
    var saving = false;
    String? dialogError;

    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[nameCtrl, phoneCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final canSave =
                AppInputValidators.validateFullName(
                      nameCtrl.text,
                      fieldName: 'Nama satpam',
                    ) ==
                    null &&
                AppInputValidators.validateIndonesianPhone(
                      phoneCtrl.text,
                      fieldName: 'Nomor HP',
                    ) ==
                    null;
            return AlertDialog(
              title: Text(ctx.l10n.dialogAddGuardTitle),
              content: Form(
                key: formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TextFormField(
                      controller: nameCtrl,
                      inputFormatters: AppInputFormatters.personName,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => setModalState(() {}),
                      validator: (v) => AppInputValidators.validateFullName(
                        v,
                        fieldName: 'Nama satpam',
                      ),
                      decoration: InputDecoration(
                        labelText: ctx.l10n.fieldFullName,
                        hintText: ctx.l10n.hintGuardName,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: phoneCtrl,
                      inputFormatters: AppInputFormatters.phone,
                      keyboardType: TextInputType.phone,
                      onChanged: (_) => setModalState(() {}),
                      validator: (v) =>
                          AppInputValidators.validateIndonesianPhone(
                            v,
                            fieldName: ctx.l10n.fieldPhoneNumber,
                          ),
                      decoration: InputDecoration(
                        labelText: ctx.l10n.fieldPhoneNumber,
                        hintText: ctx.l10n.hintPhoneExample,
                        suffixIcon: ContactPickerIconButton(
                          mediaService: widget.repository.mediaOcrService,
                          phoneController: phoneCtrl,
                          nameController: nameCtrl,
                          onPicked: (_) => setModalState(() {}),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: <Widget>[
                        ChoiceChip(
                          label: const Text('Tetap'),
                          selected: type == GuardType.permanent,
                          onSelected: (_) =>
                              setModalState(() => type = GuardType.permanent),
                        ),
                        ChoiceChip(
                          label: const Text('Cadangan'),
                          selected: type == GuardType.reserve,
                          onSelected: (_) =>
                              setModalState(() => type = GuardType.reserve),
                        ),
                      ],
                    ),
                    if (dialogError != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        dialogError!,
                        key: const ValueKey<String>('add_guard_error_text'),
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.dangerText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  key: const ValueKey<String>('add_guard_save_btn'),
                  onPressed: canSave && !saving
                      ? () async {
                          if (!(formKey.currentState?.validate() ?? false)) {
                            return;
                          }
                          final messenger = ScaffoldMessenger.maybeOf(context);
                          final fullName = nameCtrl.text.trim();
                          final phone = phoneCtrl.text.trim();
                          final session = AppSessionScope.maybeOf(context);
                          final rpc = widget.repository.isDemoMode
                              ? null
                              : session?.effectiveRpcGateway;
                          String message;
                          if (rpc != null) {
                            // Saved on the server so the post phone and
                            // other pengurus see the same guard and PIN.
                            setModalState(() {
                              saving = true;
                              dialogError = null;
                            });
                            final res = await rpc.addGuardQuick(
                              fullName: fullName,
                              phone: phone,
                              guardType: type.name,
                            );
                            if (res.isFailure) {
                              if (ctx.mounted) {
                                setModalState(() {
                                  saving = false;
                                  dialogError = res.errorOrNull!.message;
                                });
                              }
                              return;
                            }
                            final added = res.valueOrNull!;
                            await session?.hydrateActiveCloudComplex(
                              preserveRoute: true,
                              inPlaceIfSameComplex: true,
                            );
                            message = added.initialPin == null
                                ? 'Satpam $fullName ditambahkan.'
                                : 'Satpam $fullName ditambahkan. PIN awal: '
                                      '${added.initialPin}. Catat dan berikan '
                                      'langsung ke satpam.';
                          } else {
                            final res = widget.repository.addGuardProfile(
                              fullName: fullName,
                              phone: phone,
                              guardType: type,
                              baseSalaryIdr: type == GuardType.permanent
                                  ? 2600000
                                  : 0,
                              reserveShiftRateIdr: 100000,
                            );
                            if (res.isFailure) {
                              setModalState(
                                () => dialogError = res.errorOrNull!.message,
                              );
                              return;
                            }
                            message =
                                'Satpam ditambahkan dengan PIN awal 123456.';
                          }
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          messenger?.showSnackBar(
                            SnackBar(
                              duration: const Duration(seconds: 8),
                              content: Text(message),
                            ),
                          );
                        }
                      : null,
                  child: Text(saving ? 'Menyimpan...' : 'Simpan'),
                ),
              ],
            );
          },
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
            '${_weekOffset == 0 ? ' (minggu ini)' : ''}',
            key: const ValueKey<String>('schedule_week_label'),
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          if (!hasAny)
            Text(
              'Jadwal belum diterbitkan. Tambah satpam lalu ketuk Generate & '
              'terbitkan jadwal di bawah.',
              key: const ValueKey<String>('schedule_empty_text'),
              style: TextStyle(fontSize: 14, color: AppColors.warningText),
            )
          else
            GuardScheduleDays(
              repository: repo,
              firstDay: monday,
              dayCount: 7,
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
              <String>[
                'Patroli',
                'Jadwal & Izin',
                'Satpam & Slip gaji',
                'Penilaian',
              ].map((t) {
                return ChoiceChip(
                  label: Text(t),
                  selected: _subTab == t,
                  onSelected: (_) => setState(() => _subTab = t),
                );
              }).toList(),
        ),
        const SizedBox(height: 12),
        if (_subTab == 'Patroli') ...<Widget>[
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
                    if (r.status == PatrolRoundStatus.missed ||
                        r.status == PatrolRoundStatus.flagged) ...<Widget>[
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
        ] else if (_subTab == 'Jadwal & Izin') ...<Widget>[
          _weekScheduleCard(repo),
          const SizedBox(height: 12),
          AppSurfaceCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Generate jadwal bulanan otomatis (P09)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Rotasi ${GuardScheduleDays.shiftsInOrder(repo).map((s) => s.label).join(' -> ')} tiap pekan, slot libur otomatis diisi cadangan, validasi maks 16 jam & 8 jam istirahat.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Builder(
                  builder: (context) {
                    final currentPeriod = BillingMonth.fromWib(repo.nowWib);
                    return FilledButton.icon(
                      key: const ValueKey<String>('generate_schedule_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                      ),
                      onPressed: () async {
                        final session = AppSessionScope.maybeOf(context);
                        if (!repo.isDemoMode &&
                            session?.effectiveRpcGateway != null) {
                          // Tahap 3.4: production schedules live on the server.
                          final messenger = ScaffoldMessenger.of(context);
                          final cloudRes = await publishGuardSchedule(
                            repository: repo,
                            session: session,
                            months: <BillingMonth>[currentPeriod],
                          );
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                cloudRes.isFailure
                                    ? cloudRes.errorOrNull!.message
                                    : 'Jadwal ${currentPeriod.fullName} diterbitkan (${cloudRes.valueOrNull} shift).',
                              ),
                            ),
                          );
                          return;
                        }
                        final res = repo.generateAndPublishMonthlySchedule(
                          month: currentPeriod,
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              res.isFailure
                                  ? res.errorOrNull!.message
                                  : 'Jadwal ${currentPeriod.fullName} diterbitkan (${res.valueOrNull!.assignments.length} shift, selisih malam ${res.valueOrNull!.nightShiftDiff}).',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.auto_fix_high, size: 18),
                      label: Text(
                        'Generate & terbitkan jadwal ${currentPeriod.fullName}',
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
                            style: const TextStyle(fontWeight: FontWeight.w800),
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
          for (final adv in repo.cashAdvances.where((a) => !a.isActive))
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
                      onPressed: () => repo.approveCashAdvance(adv.id),
                      child: const Text('Setujui kasbon'),
                    ),
                  ],
                ),
              ),
            ),
        ] else if (_subTab == 'Satpam & Slip gaji') ...<Widget>[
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
              OutlinedButton.icon(
                onPressed: () => _showAddGuardDialog(context),
                icon: const Icon(Icons.person_add_outlined, size: 16),
                label: const Text('Tambah'),
              ),
            ],
          ),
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
                                textStyle: const TextStyle(fontSize: 14),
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
                                '${g.fullName} (${g.guardType == GuardType.permanent ? 'Tetap' : 'Cadangan'}) · ${AppInputValidators.formatIndonesianPhone(g.phone)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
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
                              if (paid)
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
        ] else ...<Widget>[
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
        ],
      ],
    );
  }
}

String _fmtShifts(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

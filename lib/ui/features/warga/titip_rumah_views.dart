import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// W15-Titip-rumah: Resident house-watch reporting, live guard check log, and
/// privacy-scoped history for the resident's own house.
class WargaTitipRumahView extends StatelessWidget {
  const WargaTitipRumahView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    return WargaShell(
      nav: nav,
      title: 'Titip Rumah',
      showBackButton: true,
      body: ListenableBuilder(
        listenable: repository,
        builder: (context, _) {
          final house = repository.currentHouse;
          final entries = repository.entrustedHousesForHouse(house.id);
          final active = entries
              .where((e) => e.status == HouseWatchStatus.active)
              .toList();
          final history = entries
              .where((e) => e.status != HouseWatchStatus.active)
              .toList();

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const StatusPill(
                  label:
                      'Privat · hanya terlihat oleh satpam bertugas & pengurus',
                  tone: SemanticTone.warning,
                  icon: Icons.lock_outline,
                ),
                const SizedBox(height: 12),
                AppSurfaceCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Rumah ${house.displayLabel}',
                        style: AppTypography.title(19, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Beri tahu satpam jadwal rumah kosong saat mudik atau bepergian agar patroli ikut mengecek pagar dan lampu.',
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      AppPrimaryButton(
                        key: const ValueKey<String>('titip_rumah_add_btn'),
                        icon: Icons.home_work_outlined,
                        label: 'Lapor titip rumah',
                        onPressed: () => showTitipRumahFormSheet(
                          context,
                          repository: repository,
                          fixedHouse: house,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (active.isEmpty && history.isEmpty)
                  const AppSurfaceCard(
                    padding: EdgeInsets.all(18),
                    child: Text(
                      'Belum ada laporan titip rumah untuk rumah Anda.',
                      style: TextStyle(fontSize: 14),
                    ),
                  ),
                if (active.isNotEmpty) ...<Widget>[
                  Text(
                    'Sedang dititipkan',
                    style: AppTypography.title(16, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  for (final entry in active)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _TitipRumahEntryCard(
                        entry: entry,
                        onComplete: () => _updateStatus(
                          context,
                          entry,
                          HouseWatchStatus.completed,
                        ),
                        onCancel: () => _updateStatus(
                          context,
                          entry,
                          HouseWatchStatus.cancelled,
                        ),
                      ),
                    ),
                ],
                if (history.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    'Riwayat sebelumnya',
                    style: AppTypography.title(16, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  for (final entry in history)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _TitipRumahEntryCard(entry: entry),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  void _updateStatus(
    BuildContext context,
    EntrustedHouseEntry entry,
    HouseWatchStatus newStatus,
  ) {
    final res = repository.updateEntrustedHouseStatus(
      watchId: entry.id,
      newStatus: newStatus,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.isFailure
              ? res.errorOrNull!.message
              : newStatus == HouseWatchStatus.completed
              ? 'Rumah ${entry.houseLabel} ditandai sudah pulang.'
              : 'Laporan titip Rumah ${entry.houseLabel} dibatalkan.',
        ),
      ),
    );
  }
}

class _TitipRumahEntryCard extends StatelessWidget {
  const _TitipRumahEntryCard({
    required this.entry,
    this.onComplete,
    this.onCancel,
  });

  final EntrustedHouseEntry entry;
  final VoidCallback? onComplete;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final tone = switch (entry.status) {
      HouseWatchStatus.active => SemanticTone.success,
      HouseWatchStatus.completed => SemanticTone.neutral,
      HouseWatchStatus.cancelled => SemanticTone.danger,
    };
    final hasPhoto =
        entry.lastCheckPhotoBytes != null ||
        (entry.lastCheckPhotoUrl != null &&
            entry.lastCheckPhotoUrl!.trim().isNotEmpty);

    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${WibDateTime.formatDayMonthYear(entry.startDateWib)} – '
                  '${WibDateTime.formatDayMonthYear(entry.endDateWib)}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(label: entry.status.label, tone: tone),
            ],
          ),
          if (entry.notes != null && entry.notes!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              entry.notes!,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          ],
          if (entry.emergencyContact.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              'Kontak darurat: ${entry.emergencyContact}',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 8),
          if (entry.lastCheckedAtWib != null)
            Text(
              'Dicek satpam ${entry.checkCount > 0 ? '${entry.checkCount}x · ' : ''}'
              'terakhir ${WibDateTime.formatDayMonthYear(entry.lastCheckedAtWib!)} '
              '${WibDateTime.formatClock(entry.lastCheckedAtWib!)} WIB'
              '${entry.lastCheckedByGuardName != null ? ' oleh ${entry.lastCheckedByGuardName}' : ''}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.successText,
              ),
            )
          else
            Text(
              'Belum ada catatan cek patroli pada periode ini.',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          if (hasPhoto) ...<Widget>[
            const SizedBox(height: 10),
            AppPhotoThumbnail(
              height: 100,
              imageBytes: entry.lastCheckPhotoBytes,
              storageBucket: StorageBuckets.patrolPhotos,
              storagePath: entry.lastCheckPhotoUrl,
              label: 'Foto cek Rumah ${entry.houseLabel}',
              subtitle: entry.lastCheckedAtWib != null
                  ? 'Dicek ${WibDateTime.formatClock(entry.lastCheckedAtWib!)} WIB'
                  : null,
              badgeLabel: entry.lastCheckSuspicious
                  ? context.l10n.hwResultIssue
                  : context.l10n.hwResultSafe,
              badgeTone: entry.lastCheckSuspicious
                  ? SemanticTone.warning
                  : SemanticTone.success,
              onTap: () => AppPhotoViewerDialog.show(
                context,
                items: <PhotoGalleryItem>[
                  PhotoGalleryItem(
                    title: 'Pengecekan Rumah ${entry.houseLabel}',
                    subtitle: entry.notes ?? 'Kondisi rumah terpantau',
                    metaLine: entry.lastCheckedAtWib != null
                        ? 'Dicek ${WibDateTime.formatDayMonthYear(entry.lastCheckedAtWib!)} '
                              '${WibDateTime.formatClock(entry.lastCheckedAtWib!)} WIB'
                        : null,
                    imageBytes: entry.lastCheckPhotoBytes,
                    storageBucket: StorageBuckets.patrolPhotos,
                    storagePath: entry.lastCheckPhotoUrl,
                    badgeLabel: entry.lastCheckSuspicious
                        ? context.l10n.hwResultIssue
                        : context.l10n.hwResultSafe,
                    badgeTone: entry.lastCheckSuspicious
                        ? SemanticTone.warning
                        : SemanticTone.success,
                  ),
                ],
              ),
            ),
          ],
          if (entry.status == HouseWatchStatus.active &&
              (onComplete != null || onCancel != null)) ...<Widget>[
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                if (onComplete != null)
                  Expanded(
                    child: FilledButton.icon(
                      key: ValueKey<String>('titip_rumah_complete_${entry.id}'),
                      onPressed: onComplete,
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: const Text('Sudah pulang'),
                    ),
                  ),
                if (onComplete != null && onCancel != null)
                  const SizedBox(width: 8),
                if (onCancel != null)
                  OutlinedButton(
                    key: ValueKey<String>('titip_rumah_cancel_${entry.id}'),
                    onPressed: onCancel,
                    child: const Text('Batalkan'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Opens the bottom sheet to submit a house-watch report, usable by either a
/// resident ([fixedHouse]) or an executive committee member picking any house.
Future<void> showTitipRumahFormSheet(
  BuildContext context, {
  required KomplekRepository repository,
  House? fixedHouse,
}) async {
  final notesCtrl = TextEditingController();
  final contactCtrl = TextEditingController(text: repository.currentUser.phone);
  final houses = repository.houses;
  if (fixedHouse == null && houses.isEmpty) {
    notesCtrl.dispose();
    contactCtrl.dispose();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Belum ada data rumah di komplek ini.')),
    );
    return;
  }
  var selectedHouseId = fixedHouse?.id ?? houses.first.id;
  final today = DateTime(
    repository.nowWib.year,
    repository.nowWib.month,
    repository.nowWib.day,
  );
  var startDate = today;
  var endDate = today.add(const Duration(days: 3));
  String? errorMsg;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => DisposeOnUnmount(
      notifiers: <ChangeNotifier>[notesCtrl, contactCtrl],
      child: StatefulBuilder(
        builder: (ctx, setModalState) {
          // Keyboard height, or the Android navigation bar when the keyboard
          // is closed (Flutter zeroes padding.bottom while it is open), so
          // the Simpan button is never hidden behind either.
          final bottomInset =
              MediaQuery.viewInsetsOf(ctx).bottom +
              MediaQuery.paddingOf(ctx).bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    fixedHouse != null
                        ? 'Titip Rumah ${fixedHouse.displayLabel}'
                        : 'Catat Titip Rumah',
                    style: AppTypography.title(19, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  if (fixedHouse == null) ...<Widget>[
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      key: const ValueKey<String>('titip_rumah_house_dropdown'),
                      initialValue: selectedHouseId,
                      decoration: InputDecoration(
                        labelText: ctx.l10n.fieldHouseWatchSelectHouse,
                      ),
                      items: <DropdownMenuItem<String>>[
                        for (final h in houses)
                          DropdownMenuItem<String>(
                            value: h.id,
                            child: Text(
                              'Rumah ${h.displayLabel}'
                              '${h.residentNames.isNotEmpty ? ' · ${h.residentNames.first}' : ''}',
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() => selectedHouseId = v);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey<String>(
                            'titip_rumah_start_date_btn',
                          ),
                          icon: const Icon(Icons.event_outlined, size: 18),
                          label: Text(
                            'Mulai: ${WibDateTime.formatDayMonthYear(startDate)}',
                          ),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: startDate,
                              firstDate: today.subtract(
                                const Duration(days: 1),
                              ),
                              lastDate: today.add(const Duration(days: 365)),
                            );
                            if (picked != null) {
                              setModalState(() {
                                startDate = picked;
                                if (endDate.isBefore(startDate)) {
                                  endDate = startDate;
                                }
                                errorMsg = null;
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey<String>(
                            'titip_rumah_end_date_btn',
                          ),
                          icon: const Icon(Icons.event_available, size: 18),
                          label: Text(
                            'Pulang: ${WibDateTime.formatDayMonthYear(endDate)}',
                          ),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: endDate.isBefore(startDate)
                                  ? startDate
                                  : endDate,
                              firstDate: startDate,
                              lastDate: startDate.add(
                                const Duration(
                                  days: KomplekRepository.maxHouseWatchDays,
                                ),
                              ),
                            );
                            if (picked != null) {
                              setModalState(() {
                                endDate = picked;
                                errorMsg = null;
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey<String>('titip_rumah_contact_field'),
                    controller: contactCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText:
                          ctx.l10n.fieldHouseWatchEmergencyContactOptional,
                      hintMaxLines: 2,
                      hintText: ctx.l10n.hintHouseWatchEmergencyContact,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey<String>('titip_rumah_notes_field'),
                    controller: notesCtrl,
                    inputFormatters: AppInputFormatters.note,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldHouseWatchNotesOptional,
                      hintMaxLines: 2,
                      hintText: ctx.l10n.hintHouseWatchNotes,
                    ),
                  ),
                  if (errorMsg != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      errorMsg!,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.dangerText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  AppPrimaryButton(
                    key: const ValueKey<String>('titip_rumah_submit_btn'),
                    label: 'Simpan laporan titip rumah',
                    onPressed: () {
                      final res = repository.submitEntrustedHouse(
                        houseId: selectedHouseId,
                        startDateWib: startDate,
                        endDateWib: endDate,
                        notes: notesCtrl.text,
                        emergencyContact: contactCtrl.text,
                      );
                      if (res.isFailure) {
                        setModalState(
                          () => errorMsg = res.errorOrNull!.message,
                        );
                        return;
                      }
                      Navigator.of(ctx).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Laporan titip Rumah ${res.valueOrNull!.houseLabel} dikirim ke satpam.',
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/note_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_legacy_migration_view.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_payment_dialogs.dart';
import 'package:jaga_komplek/ui/features/pengurus/dues_rate_dialogs.dart';
import 'package:jaga_komplek/ui/features/warga/titip_rumah_views.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// P02-Rumah-warga + P03-Pendaftaran + P04-Detail-rumah.
class AdminHousesResidentsSection extends StatefulWidget {
  const AdminHousesResidentsSection({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  State<AdminHousesResidentsSection> createState() =>
      _AdminHousesResidentsSectionState();
}

class _AdminHousesResidentsSectionState
    extends State<AdminHousesResidentsSection> {
  String _tab = 'Semua rumah';
  String _searchQuery = '';

  /// Rumah yang ditampilkan per halaman; ringan di HP murah untuk komplek besar.
  static const int _housePageSize = 20;
  int _houseLimit = _housePageSize;

  void _showMessage(BuildContext context, String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? AppColors.dangerCard : null,
        content: Text(msg),
      ),
    );
  }

  void _openHouseDetail(BuildContext context, House house) {
    final currentMonth = BillingMonth.fromWib(widget.repository.nowWib);
    HouseStatus selectedStatus = house.status;
    VacantFeeMode selectedVacant = house.vacantFeeMode;
    String? mergeTargetId;
    final blockCtrl = TextEditingController(text: house.block);
    final numberCtrl = TextEditingController(text: house.number);
    var saving = false;
    String? sheetError;

    Future<void> save(BuildContext ctx, StateSetter setModalState) async {
      if (saving) return;
      final block = blockCtrl.text.trim();
      final number = numberCtrl.text.trim();
      if (block.isEmpty || number.isEmpty) {
        setModalState(() => sheetError = 'Isi blok dan nomor rumah.');
        return;
      }
      final addressChanged =
          block.toUpperCase() != house.block.toUpperCase() ||
          number.toUpperCase() != house.number.toUpperCase();
      final session = AppSessionScope.maybeOf(context);
      final rpc = widget.repository.isDemoMode
          ? null
          : session?.effectiveRpcGateway;
      setModalState(() {
        saving = true;
        sheetError = null;
      });
      String? error;
      var sentForApproval = false;
      String label = '$block-$number';
      if (rpc != null) {
        // Saved on the server so every phone sees the corrected house.
        final res = await rpc.updateHouseDetails(
          houseId: house.id,
          block: block,
          number: number,
          status: selectedStatus.name,
          vacantFeeMode: selectedStatus == HouseStatus.vacant
              ? selectedVacant.name
              : null,
        );
        error = res.errorOrNull?.message;
        sentForApproval = res.valueOrNull?['pending_approval'] == true;
        if (error == null) {
          final v = res.valueOrNull!;
          label = '${v['block'] ?? block}-${v['number'] ?? number}';
          await session!.hydrateActiveCloudComplex(
            preserveRoute: true,
            inPlaceIfSameComplex: true,
          );
        }
      } else if (!widget.repository.isDemoMode) {
        // A real complex without a server connection: never keep the change
        // on this phone only, it would be gone on the next start.
        error = BackendEnvironment.serverNotReadyMessage;
      } else {
        if (addressChanged) {
          final res = widget.repository.updateHouseAddress(
            houseId: house.id,
            block: block,
            number: number,
          );
          error = res.errorOrNull?.message;
          if (res.isSuccess) label = res.valueOrNull!.displayLabel;
        }
        error ??= widget.repository
            .updateHouseStatus(
              houseId: house.id,
              status: selectedStatus,
              vacantFeeMode: selectedVacant,
            )
            .errorOrNull
            ?.message;
      }
      if (!ctx.mounted) return;
      if (error != null) {
        setModalState(() {
          saving = false;
          sheetError = error;
        });
        return;
      }
      Navigator.of(ctx).pop();
      if (context.mounted) {
        _showMessage(
          context,
          sentForApproval
              ? 'Rumah $label jadi kosong setelah disetujui pengurus lain.'
              : 'Data rumah $label tersimpan.',
        );
      }
    }

    Future<void> removeResident(
      BuildContext ctx,
      StateSetter setModalState,
      HouseResident resident,
    ) async {
      if (saving) return;
      final session = AppSessionScope.maybeOf(context);
      final rpc = session?.effectiveRpcGateway;
      if (rpc == null) {
        setModalState(
          () => sheetError = BackendEnvironment.serverNotReadyMessage,
        );
        return;
      }
      final reason = await _askRemovalReason(ctx, resident.name, house);
      if (reason == null || !ctx.mounted) return;
      setModalState(() {
        saving = true;
        sheetError = null;
      });
      final res = await rpc.removeHouseMember(
        houseId: house.id,
        userId: resident.userId,
        reason: reason,
      );
      if (res.isSuccess) {
        await session!.hydrateActiveCloudComplex(
          preserveRoute: true,
          inPlaceIfSameComplex: true,
        );
      }
      if (!ctx.mounted) return;
      if (res.isFailure) {
        setModalState(() {
          saving = false;
          sheetError = res.errorOrNull!.message;
        });
        return;
      }
      Navigator.of(ctx).pop();
      if (context.mounted) {
        _showMessage(
          context,
          '${resident.name} dikeluarkan dari Rumah ${house.displayLabel}.',
        );
      }
    }

    unawaited(
      showAppModalBottomSheet<void>(
        context: context,
        maxWidth: 560,
        builder: (ctx) => DisposeOnUnmount(
          notifiers: <ChangeNotifier>[blockCtrl, numberCtrl],
          child: StatefulBuilder(
            builder: (ctx, setModalState) => Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Rumah ${house.displayLabel} · ${house.gang}',
                          style: Theme.of(ctx).textTheme.titleLarge,
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(
                        label: 'Kode ${house.uniqueCodeFormatted}',
                        tone: SemanticTone.success,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (house.residents.isEmpty)
                    Text(
                      'Penghuni: ${house.residentLabels.isEmpty ? 'belum ada' : house.residentLabels.join(', ')}',
                      style: const TextStyle(fontSize: 14),
                    )
                  else ...<Widget>[
                    const Text(
                      'Penghuni',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    for (final r in house.residents)
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              r.label,
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                          if (r.userId != widget.repository.currentUser.id &&
                              widget
                                  .repository
                                  .currentUser
                                  .canManageCommitteeFeatures)
                            TextButton(
                              key: ValueKey<String>(
                                'house_remove_resident_${r.userId}',
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.dangerText,
                              ),
                              onPressed: saving
                                  ? null
                                  : () => removeResident(ctx, setModalState, r),
                              child: const Text('Keluarkan'),
                            ),
                        ],
                      ),
                  ],
                  if (house.agreementNote != null)
                    Text(
                      'Catatan: ${house.agreementNote}',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  const SizedBox(height: 12),
                  const Text(
                    'Blok dan nomor rumah',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          key: const ValueKey<String>('house_edit_block_field'),
                          controller: blockCtrl,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: AppInputFormatters.houseAddress(
                            AppTextLimits.shortText,
                          ),
                          decoration: InputDecoration(
                            labelText: ctx.l10n.fieldBlock,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const ValueKey<String>(
                            'house_edit_number_field',
                          ),
                          controller: numberCtrl,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: AppInputFormatters.houseAddress(
                            AppTextLimits.shortText,
                          ),
                          decoration: InputDecoration(
                            labelText: ctx.l10n.fieldHouseNumber,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tagihan dan riwayat bayar tetap ikut rumah ini.',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Ubah status rumah',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: HouseStatus.values.map((s) {
                      final label = switch (s) {
                        HouseStatus.occupied => 'Dihuni',
                        HouseStatus.rented => 'Disewa',
                        HouseStatus.vacant => 'Kosong',
                      };
                      return ChoiceChip(
                        label: Text(label),
                        selected: selectedStatus == s,
                        onSelected: (_) =>
                            setModalState(() => selectedStatus = s),
                      );
                    }).toList(),
                  ),
                  if (selectedStatus == HouseStatus.vacant) ...<Widget>[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: VacantFeeMode.values.map((vm) {
                        final label = switch (vm) {
                          VacantFeeMode.securityOnly => 'Keamanan saja',
                          VacantFeeMode.exempt => 'Bebas iuran',
                          VacantFeeMode.full => 'Penuh',
                        };
                        return ChoiceChip(
                          label: Text(label),
                          selected: selectedVacant == vm,
                          onSelected: (_) =>
                              setModalState(() => selectedVacant = vm),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Berlaku mulai bulan depan. Tagihan sampai bulan ini tetap ada.',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                  if (sheetError != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      sheetError!,
                      key: const ValueKey<String>('house_edit_error_text'),
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.dangerText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Builder(
                    builder: (_) {
                      final isOwnHouse = widget.repository.isCurrentUserHouse(
                        house.id,
                      );
                      final isAuditor =
                          widget.repository.currentUser.isReadOnlyCommittee;
                      final isOfflineCloud =
                          !widget.repository.isDemoMode &&
                          !widget.repository.syncQueue.isOnline;
                      final canRecordPayment =
                          !isOwnHouse && !isAuditor && !isOfflineCloud;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: FilledButton(
                                  key: const ValueKey<String>(
                                    'house_edit_save_btn',
                                  ),
                                  onPressed: saving
                                      ? null
                                      : () => save(ctx, setModalState),
                                  child: Text(
                                    saving ? 'Menyimpan...' : 'Simpan',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton(
                                  key: const ValueKey<String>(
                                    'house_cash_payment_open_btn',
                                  ),
                                  onPressed: !canRecordPayment
                                      ? null
                                      : () async {
                                          final result =
                                              await showRecordCommitteePaymentSheet(
                                                context: ctx,
                                                repository: widget.repository,
                                                initialHouse: house,
                                                allowHouseSelection: false,
                                                allowSaveAndNext: false,
                                                onInviteSecondOfficer: () {
                                                  if (ctx.mounted) {
                                                    Navigator.of(ctx).pop();
                                                  }
                                                  if (context.mounted) {
                                                    unawaited(
                                                      showInviteCommitteeSheet(
                                                        context,
                                                        widget.repository,
                                                      ),
                                                    );
                                                  }
                                                },
                                              );
                                          if (result != null &&
                                              result.anyRecorded) {
                                            if (ctx.mounted) {
                                              Navigator.of(ctx).pop();
                                            }
                                            if (context.mounted) {
                                              final outcome =
                                                  result.lastOutcome;
                                              final creditNote =
                                                  (outcome != null &&
                                                      outcome
                                                          .isCreditPendingApproval)
                                                  ? ctx
                                                        .l10n
                                                        .cpCreditPendingSuffix
                                                  : '';
                                              _showMessage(
                                                context,
                                                'Pembayaran Rumah ${house.displayLabel} dicatat$creditNote.',
                                              );
                                            }
                                          }
                                        },
                                  child: Text(ctx.l10n.cpRecordBtn),
                                ),
                              ),
                            ],
                          ),
                          if (isOwnHouse) ...<Widget>[
                            const SizedBox(height: 10),
                            SelfHouseGuardBanner(
                              repository: widget.repository,
                              onInviteSecondOfficer: () {
                                if (ctx.mounted) Navigator.of(ctx).pop();
                                if (context.mounted) {
                                  unawaited(
                                    showInviteCommitteeSheet(
                                      context,
                                      widget.repository,
                                    ),
                                  );
                                }
                              },
                            ),
                          ] else if (isOfflineCloud) ...<Widget>[
                            const SizedBox(height: 8),
                            Text(
                              ctx.l10n.cpOfflineShortHint,
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.warningText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          HouseCommitteePaymentsSection(
                            repository: widget.repository,
                            house: house,
                            hostContext: context,
                            sheetContext: ctx,
                            onShowMessage: (msg, {isError = false}) {
                              if (context.mounted) {
                                _showMessage(context, msg, isError: isError);
                              }
                            },
                          ),
                          if (!isAuditor) ...<Widget>[
                            const SizedBox(height: 12),
                            HouseLegacyHistorySection(
                              repository: widget.repository,
                              house: house,
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () {
                      final msg = widget.repository
                          .buildWhatsappBillReminderText(house, currentMonth);
                      Clipboard.setData(ClipboardData(text: msg));
                      Navigator.of(ctx).pop();
                      _showMessage(
                        context,
                        'Pesan pengingat tagihan WA untuk ${house.displayLabel} disalin.',
                      );
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Salin pengingat tagihan WhatsApp'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: mergeTargetId,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: ctx.l10n.fieldMergePrimaryHouse,
                          ),
                          items: widget.repository.houses
                              .where(
                                (o) => o.id != house.id && !o.isMergedChild,
                              )
                              .map(
                                (o) => DropdownMenuItem<String>(
                                  value: o.id,
                                  child: Text('Rumah ${o.displayLabel}'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setModalState(() => mergeTargetId = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: mergeTargetId == null
                            ? null
                            : () async {
                                final targetId = mergeTargetId!;
                                final targetLabel = widget.repository.houses
                                    .where((h) => h.id == targetId)
                                    .firstOrNull
                                    ?.displayLabel;
                                final ok = await askConfirm(
                                  ctx,
                                  title:
                                      'Gabungkan ${house.displayLabel} ke ${targetLabel ?? '-'}?',
                                  message:
                                      'Rumah ${house.displayLabel} tidak ditagih sendiri lagi dan mengikuti iuran rumah ${targetLabel ?? '-'}. Penggabungan tidak bisa dibatalkan dari aplikasi.',
                                  confirmLabel: 'Gabungkan',
                                );
                                if (!ok || !ctx.mounted || !context.mounted) {
                                  return;
                                }
                                final res = widget.repository.mergeHouses(
                                  childHouseId: house.id,
                                  targetHouseId: targetId,
                                );
                                Navigator.of(ctx).pop();
                                _showMessage(
                                  context,
                                  res.isFailure
                                      ? res.errorOrNull!.message
                                      : widget.repository.isDemoMode
                                      ? 'Rumah digabungkan.'
                                      : 'Penggabungan dikirim. Bila ada pengurus lain, menunggu persetujuannya dulu.',
                                  isError: res.isFailure,
                                );
                              },
                        child: const Text('Gabungkan'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingRegs = widget.repository.registrationRequests
        .where((r) => r.status == RegistrationStatus.pending)
        .toList();
    final activeWatches = widget.repository.entrustedHouses
        .where((e) => e.status == HouseWatchStatus.active)
        .toList();
    final currentMonth = BillingMonth.fromWib(widget.repository.nowWib);

    final filteredHouses = widget.repository.houses.where((h) {
      if (_searchQuery.isNotEmpty &&
          !h.displayLabel.toLowerCase().contains(_searchQuery.toLowerCase()) &&
          !h.residentNames
              .join(' ')
              .toLowerCase()
              .contains(_searchQuery.toLowerCase())) {
        return false;
      }
      if (_tab == 'Penyewa') return h.status == HouseStatus.rented;
      if (_tab == 'Belum bayar') {
        // ML-17: also houses that paid this month but still owe an earlier
        // month or year.
        return widget.repository.houseStatusForMonth(h.id, currentMonth) ==
                BillStatus.unpaid ||
            widget.repository.houseHasAnyOpenBill(h.id);
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          children:
              <String>[
                'Semua rumah',
                'Menunggu (${pendingRegs.length})',
                'Titip rumah (${activeWatches.length})',
                'Penyewa',
                'Belum bayar',
              ].map((t) {
                final key = t.startsWith('Menunggu')
                    ? 'Menunggu'
                    : t.startsWith('Titip rumah')
                    ? 'Titip rumah'
                    : t;
                final selected = _tab == key;
                return ChoiceChip(
                  label: Text(t),
                  selected: selected,
                  onSelected: (_) => setState(() {
                    _tab = key;
                    _houseLimit = _housePageSize;
                  }),
                );
              }).toList(),
        ),
        if (_tab == 'Belum bayar') ...<Widget>[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey<String>('copy_wa_recap_btn'),
              onPressed: () {
                final text = buildWhatsAppArrearsRecap(
                  widget.repository,
                  title: context.l10n.lmRecapTitle(
                    widget.repository.config.complexName,
                    currentMonth.label,
                  ),
                  allPaidLine: context.l10n.lmRecapAllPaid,
                );
                Clipboard.setData(ClipboardData(text: text));
                _showMessage(context, context.l10n.lmRecapCopied);
              },
              icon: const Icon(Icons.copy_all_rounded, size: 18),
              label: Text(context.l10n.lmRecapButton),
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (_tab == 'Titip rumah') ...<Widget>[
          const StatusPill(
            label:
                'Data rumah kosong bersifat privat · hanya tampil untuk pengurus & satpam',
            tone: SemanticTone.warning,
            icon: Icons.visibility_off_outlined,
          ),
          if (widget
              .repository
              .currentUser
              .canManageCommitteeFeatures) ...<Widget>[
            const SizedBox(height: 10),
            AppPrimaryButton(
              key: const ValueKey<String>('admin_add_titip_rumah_btn'),
              icon: Icons.home_work_outlined,
              label: 'Catat titip rumah',
              onPressed: () => unawaited(
                showTitipRumahFormSheet(context, repository: widget.repository),
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (widget.repository.entrustedHouses.isEmpty)
            AppSurfaceCard(
              child: Text(
                'Belum ada rumah yang dititipkan ke satpam.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            )
          else
            for (final e in widget.repository.entrustedHouses)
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
                            label: e.status.label,
                            tone: switch (e.status) {
                              HouseWatchStatus.active => SemanticTone.success,
                              HouseWatchStatus.completed =>
                                SemanticTone.neutral,
                              HouseWatchStatus.cancelled => SemanticTone.danger,
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${WibDateTime.formatDayMonthYear(e.startDateWib)} – '
                        '${WibDateTime.formatDayMonthYear(e.endDateWib)}',
                        style: const TextStyle(fontSize: 14),
                      ),
                      if (e.emergencyContact.isNotEmpty)
                        Text(
                          'Kontak darurat: ${e.emergencyContact}',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      if (e.notes != null && e.notes!.isNotEmpty)
                        Text(
                          e.notes!,
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      const SizedBox(height: 6),
                      Text(
                        e.lastCheckedAtWib != null
                            ? 'Dicek satpam ${e.checkCount > 0 ? '${e.checkCount}x · ' : ''}'
                                  '${WibDateTime.formatDayMonthYear(e.lastCheckedAtWib!)} '
                                  '${WibDateTime.formatClock(e.lastCheckedAtWib!)} WIB'
                                  '${e.lastCheckedByGuardName != null ? ' (${e.lastCheckedByGuardName})' : ''}'
                            : 'Belum ada catatan cek patroli.',
                        style: TextStyle(
                          fontSize: 14,
                          color: e.lastCheckedAtWib != null
                              ? AppColors.successText
                              : AppColors.textSecondary,
                          fontWeight: e.lastCheckedAtWib != null
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (e.lastCheckPhotoBytes != null ||
                          (e.lastCheckPhotoUrl != null &&
                              e.lastCheckPhotoUrl!.isNotEmpty)) ...<Widget>[
                        const SizedBox(height: 8),
                        AppPhotoThumbnail(
                          height: 92,
                          imageBytes: e.lastCheckPhotoBytes,
                          storageBucket: StorageBuckets.patrolPhotos,
                          storagePath: e.lastCheckPhotoUrl,
                          label: 'Foto cek Rumah ${e.houseLabel}',
                          badgeLabel: 'Terpantau',
                          onTap: () => AppPhotoViewerDialog.show(
                            context,
                            items: <PhotoGalleryItem>[
                              PhotoGalleryItem(
                                title: 'Pengecekan Rumah ${e.houseLabel}',
                                subtitle: e.notes ?? 'Kondisi rumah terpantau',
                                imageBytes: e.lastCheckPhotoBytes,
                                storageBucket: StorageBuckets.patrolPhotos,
                                storagePath: e.lastCheckPhotoUrl,
                                badgeLabel: 'Aman',
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (e.status == HouseWatchStatus.active &&
                          widget
                              .repository
                              .currentUser
                              .canManageCommitteeFeatures) ...<Widget>[
                        const SizedBox(height: 10),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: FilledButton(
                                key: ValueKey<String>(
                                  'admin_complete_watch_${e.id}',
                                ),
                                onPressed: () {
                                  final res = widget.repository
                                      .updateEntrustedHouseStatus(
                                        watchId: e.id,
                                        newStatus: HouseWatchStatus.completed,
                                      );
                                  _showMessage(
                                    context,
                                    res.isFailure
                                        ? res.errorOrNull!.message
                                        : 'Rumah ${e.houseLabel} ditandai sudah pulang.',
                                    isError: res.isFailure,
                                  );
                                },
                                child: const Text('Sudah pulang'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              key: ValueKey<String>(
                                'admin_cancel_watch_${e.id}',
                              ),
                              onPressed: () {
                                final res = widget.repository
                                    .updateEntrustedHouseStatus(
                                      watchId: e.id,
                                      newStatus: HouseWatchStatus.cancelled,
                                    );
                                _showMessage(
                                  context,
                                  res.isFailure
                                      ? res.errorOrNull!.message
                                      : 'Titip Rumah ${e.houseLabel} dibatalkan.',
                                  isError: res.isFailure,
                                );
                              },
                              child: const Text('Batalkan'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
        ] else if (_tab == 'Menunggu') ...<Widget>[
          if (pendingRegs.isEmpty)
            AppSurfaceCard(
              child: Text(
                'Tidak ada pendaftaran warga/penyewa yang menunggu persetujuan.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            )
          else
            for (final reg in pendingRegs)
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
                              '${reg.fullName} · Rumah ${reg.houseLabel}',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusPill(
                            label: reg.isOwnerInvited
                                ? 'Diajukan pemilik'
                                : 'Daftar mandiri',
                            tone: SemanticTone.warning,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'WA: ${AppInputValidators.formatIndonesianPhone(reg.phone)} · ${reg.memberType.label}'
                        ' · ${reg.houseRented ? 'Disewa' : 'Dihuni pemilik'}'
                        '${reg.isNewHouse ? ' · Rumah baru, otomatis ditambahkan saat disetujui' : ''}',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (reg.email.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          context.l10n.regEmailLine(reg.email),
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                      if (reg.attemptCount > 1) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          context.l10n.regAttemptCount(reg.attemptCount),
                          key: ValueKey<String>('reg_attempts_${reg.id}'),
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.warningText,
                          ),
                        ),
                      ],
                      if (reg.ownerConflict) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          context.l10n.regOwnerConflictWarning,
                          key: ValueKey<String>('owner_conflict_${reg.id}'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.dangerText,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (reg.requesterUserId != null &&
                          reg.requesterUserId ==
                              widget.repository.currentUser.id)
                        Text(
                          'Ini rumah Anda. Pengurus lain yang menyetujui.',
                          key: ValueKey<String>('own_reg_${reg.id}'),
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                            fontStyle: FontStyle.italic,
                          ),
                        )
                      else
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: OutlinedButton(
                                key: ValueKey<String>('reject_reg_${reg.id}'),
                                style: AppButtonStyles.destructiveOutlined(),
                                onPressed: () async {
                                  final reason = await _askRejectReason(
                                    context,
                                    reg.fullName,
                                  );
                                  if (reason == null || !context.mounted) {
                                    return;
                                  }
                                  final res = widget.repository
                                      .reviewResidentRegistration(
                                        requestId: reg.id,
                                        approve: false,
                                        rejectionNote: reason,
                                      );
                                  _showMessage(
                                    context,
                                    res.isFailure
                                        ? res.errorOrNull!.message
                                        : 'Pendaftaran ditolak.',
                                    isError: res.isFailure,
                                  );
                                },
                                child: const Text('Tolak'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton(
                                key: ValueKey<String>('approve_reg_${reg.id}'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.action,
                                ),
                                onPressed: () {
                                  final res = widget.repository
                                      .reviewResidentRegistration(
                                        requestId: reg.id,
                                        approve: true,
                                      );
                                  _showMessage(
                                    context,
                                    res.isFailure
                                        ? res.errorOrNull!.message
                                        : reg.isOwnerInvited
                                        ? 'Penyewa disetujui. Minta penyewa mendaftar sendiri dengan kode komplek.'
                                        : 'Pendaftaran disetujui.',
                                    isError: res.isFailure,
                                  );
                                },
                                child: const Text('Setujui'),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
        ] else ...<Widget>[
          TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              labelText: context.l10n.fieldSearchHouseOrResident,
            ),
            inputFormatters: AppInputFormatters.shortText,
            onChanged: (v) => setState(() {
              _searchQuery = v.trim();
              _houseLimit = _housePageSize;
            }),
          ),
          const SizedBox(height: 10),
          if (filteredHouses.isEmpty)
            AppSurfaceCard(
              child: Text(
                _searchQuery.isEmpty
                    ? 'Belum ada rumah pada filter ini.'
                    : 'Tidak ada rumah atau warga yang cocok dengan "$_searchQuery".',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final h in filteredHouses.take(_houseLimit))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppPressable(
                onTap: () => _openHouseDetail(context, h),
                borderRadius: BorderRadius.circular(AppSpacing.r(18)),
                child: AppSurfaceCard(
                  child: Row(
                    children: <Widget>[
                      CircleAvatar(
                        backgroundColor: AppColors.primarySoft,
                        foregroundColor: AppColors.primary,
                        child: Text(
                          h.displayLabel,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '${h.residentLabels.join(', ')} · ${h.gang}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${h.status.label}${h.isMergedChild ? ' · Digabung' : ''}${h.isRegisteredInApp ? '' : ' · Belum daftar aplikasi'}',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            if (widget.repository
                                .arrearsForHouse(h.id)
                                .hasPrior)
                              Text(
                                context.l10n.lmPriorArrearsBadge(
                                  widget.repository
                                      .arrearsForHouse(h.id)
                                      .priorMonths
                                      .length,
                                ),
                                key: ValueKey<String>(
                                  'house_prior_arrears_${h.id}',
                                ),
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.dangerText,
                                ),
                              ),
                          ],
                        ),
                      ),
                      StatusPill(
                        label: switch (widget.repository.houseStatusForMonth(
                          h.id,
                          currentMonth,
                        )) {
                          BillStatus.paid => 'Lunas',
                          BillStatus.pendingVerification => 'Menunggu',
                          BillStatus.unpaid => 'Belum',
                          BillStatus.exempt => 'Bebas',
                        },
                        tone: switch (widget.repository.houseStatusForMonth(
                          h.id,
                          currentMonth,
                        )) {
                          BillStatus.paid => SemanticTone.success,
                          BillStatus.pendingVerification =>
                            SemanticTone.warning,
                          BillStatus.unpaid => SemanticTone.danger,
                          BillStatus.exempt => SemanticTone.neutral,
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (filteredHouses.length > _houseLimit)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: OutlinedButton.icon(
                key: const ValueKey<String>('house_list_more_btn'),
                onPressed: () => setState(() => _houseLimit += _housePageSize),
                icon: const Icon(Icons.expand_more_rounded),
                label: Text(
                  'Tampilkan lebih banyak '
                  '(${filteredHouses.length - _houseLimit} rumah lagi)',
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// P06-Mutasi + P07-Pengaturan-iuran + P08-Buat-iuran-tambahan.
class AdminDuesAndMutationsSection extends StatefulWidget {
  const AdminDuesAndMutationsSection({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  State<AdminDuesAndMutationsSection> createState() =>
      _AdminDuesAndMutationsSectionState();
}

class _AdminDuesAndMutationsSectionState
    extends State<AdminDuesAndMutationsSection> {
  String? _mutationAccountId;
  // TA-05: contoh mutasi hanya di mode demo; komplek nyata mulai kosong.
  late final TextEditingController _csvCtrl = TextEditingController(
    text: widget.repository.isDemoMode
        ? '200012;TRSF CR BUDI SANTOSO A12\n200007;TRSF CR YONO A07'
        : '',
  );

  @override
  void dispose() {
    _csvCtrl.dispose();
    super.dispose();
  }

  void _openAdHocDialog(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final demo = widget.repository.isDemoMode;
    final nameCtrl = TextEditingController(
      text: demo ? 'Perbaikan Jalan Gang' : '',
    );
    final amtCtrl = TextEditingController(
      text: demo ? RupiahFormatter.formatDigits(50000) : '',
    );
    int months = 3;
    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[nameCtrl, amtCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            scrollable: true,
            title: AppDialogTitle(title: ctx.l10n.dialogCreateSpecialDuesTitle),
            content: Form(
              key: formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TextFormField(
                    controller: nameCtrl,
                    inputFormatters: AppInputFormatters.shortText,
                    validator: (v) => AppInputValidators.validateRequiredText(
                      v,
                      fieldName: ctx.l10n.fieldDuesName,
                      minLength: 3,
                    ),
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldDuesName,
                      hintMaxLines: 2,
                      hintText: ctx.l10n.hintSpecialDuesName,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: amtCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: const <TextInputFormatter>[
                      RupiahInputFormatter(),
                    ],
                    validator: (v) => AppInputValidators.validateRupiahAmount(
                      v,
                      fieldName: ctx.l10n.fieldMonthlyAmountPerHouse,
                      minIdr: 1000,
                    ),
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldMonthlyAmountPerHouse,
                      prefixText: 'Rp ',
                      hintMaxLines: 2,
                      hintText: ctx.l10n.hintSpecialDuesAmount,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: <int>[1, 3, 6].map((m) {
                      return ChoiceChip(
                        label: Text('$m bln'),
                        selected: months == m,
                        onSelected: (_) => setModalState(() => months = m),
                      );
                    }).toList(),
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
                  if (!formKey.currentState!.validate()) return;
                  final amt = RupiahFormatter.parseDigits(amtCtrl.text);
                  final res = widget.repository.createAdHocFee(
                    name: nameCtrl.text,
                    monthlyAmountIdr: amt,
                    startMonth: BillingMonth.fromWib(
                      widget.repository.nowWib,
                    ).addMonths(1),
                    installmentMonths: months,
                    targetStatuses: <HouseStatus>{
                      HouseStatus.occupied,
                      HouseStatus.rented,
                    },
                  );
                  Navigator.of(ctx).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        res.isFailure
                            ? res.errorOrNull!.message
                            : 'Iuran tambahan berhasil diterbitkan.',
                      ),
                    ),
                  );
                },
                child: const Text('Buat iuran'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final components = widget.repository.feeComponents;
    final mutations = widget.repository.bankMutations;
    final mutationAccounts = widget.repository.bankAccounts
        .where((a) => !a.isCashRegister && a.isActive)
        .toList();
    final accountId = mutationAccounts.any((a) => a.id == _mutationAccountId)
        ? _mutationAccountId
        : mutationAccounts.firstOrNull?.id;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSurfaceCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Impor & cocokkan mutasi bank',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                mutationAccounts.isEmpty
                    ? 'Tambahkan rekening bank komplek dulu di menu Keuangan & laporan.'
                    : 'Format: nominal;keterangan per baris. Pembayaran yang nominalnya sama ditandai "Cocok mutasi" di HP ini.',
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 10),
              if (mutationAccounts.length > 1) ...<Widget>[
                DropdownButtonFormField<String>(
                  key: const ValueKey<String>('import_mutations_account'),
                  initialValue: accountId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.l10n.fieldSelectAccount,
                  ),
                  items: <DropdownMenuItem<String>>[
                    for (final a in mutationAccounts)
                      DropdownMenuItem<String>(
                        value: a.id,
                        child: Text(
                          '${a.bankName} · ${a.holderName}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _mutationAccountId = v),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: _csvCtrl,
                inputFormatters: AppInputFormatters.csv,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: context.l10n.fieldPasteBankCsv,
                  hintMaxLines: 2,
                  hintText: context.l10n.hintBankCsvExample,
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const ValueKey<String>('import_mutations_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.action,
                ),
                onPressed: accountId == null
                    ? null
                    : () {
                        final res = widget.repository.importBankMutationsCsv(
                          bankAccountId: accountId,
                          csvText: _csvCtrl.text,
                        );
                        if (res.isSuccess) _csvCtrl.clear();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              res.isFailure
                                  ? res.errorOrNull!.message
                                  : '${res.valueOrNull!.importedCount} mutasi diimpor · ${res.valueOrNull!.matchedCount} cocok otomatis.',
                            ),
                          ),
                        );
                      },
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Impor & cocokkan mutasi'),
              ),
              const SizedBox(height: 10),
              for (final m in mutations.take(4))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '• ${RupiahFormatter.format(m.amountIdr)} — ${m.description}',
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            const Expanded(
              child: Text(
                'Komponen tarif & iuran tambahan',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
            FilledButton.icon(
              onPressed: () => _openAdHocDialog(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Iuran tambahan'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        DuesPeriodCard(repository: widget.repository),
        const SizedBox(height: 8),
        for (final c in components)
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
                          '${c.name} (${c.isRoutine ? 'Rutin' : 'Ad-hoc ${c.installmentMonths} bln'})',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          _rateSummary(
                            c,
                            BillingMonth.fromWib(widget.repository.nowWib),
                          ),
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (c.isRoutine)
                    OutlinedButton(
                      onPressed: () =>
                          showRateChangeDialog(context, widget.repository, c),
                      child: const Text('Ubah tarif'),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Tahap 5.3: a rejection always carries a reason the resident can act on.
Future<String?> _askRejectReason(BuildContext context, String name) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => DisposeOnUnmount(
      notifiers: <ChangeNotifier>[controller],
      child: StatefulBuilder(
        builder: (ctx, setState) {
          final ok = controller.text.trim().length >= 5;
          return AlertDialog(
            scrollable: true,
            title: AppDialogTitle(title: 'Tolak pendaftaran $name?'),
            content: TextField(
              key: const ValueKey<String>('reject_reason_field'),
              controller: controller,
              autofocus: true,
              maxLines: 3,
              maxLength: 200,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: ctx.l10n.rejectReasonLabel,
                helperText: 'Contoh: nomor rumah salah, cek lagi.',
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                key: const ValueKey<String>('reject_reason_confirm'),
                onPressed: ok
                    ? () => Navigator.of(ctx).pop(controller.text.trim())
                    : null,
                child: const Text('Tolak'),
              ),
            ],
          );
        },
      ),
    ),
  );
}

Future<String?> _askRemovalReason(
  BuildContext context,
  String name,
  House house,
) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => DisposeOnUnmount(
      notifiers: <ChangeNotifier>[controller],
      child: StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          key: const ValueKey<String>('remove_resident_dialog'),
          scrollable: true,
          title: AppDialogTitle(
            title: 'Keluarkan $name dari Rumah ${house.displayLabel}?',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Kalau tidak punya rumah lain atau jabatan di sini, orang ini '
                'tidak bisa lagi membuka data komplek. Alasannya dikirim '
                'kepadanya, dan ia bisa mendaftar lagi.\n\n'
                'Tagihan, riwayat bayar, dan status rumah tidak berubah. Kalau '
                'rumahnya jadi kosong, ubah statusnya sendiri.',
                style: TextStyle(fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  for (final preset in const <String>[
                    'Sudah pindah',
                    'Salah disetujui',
                  ])
                    ActionChip(
                      label: Text(preset),
                      onPressed: () => setState(() => controller.text = preset),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey<String>('remove_reason_field'),
                controller: controller,
                maxLines: 3,
                minLines: 1,
                maxLength: 200,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: ctx.l10n.removeReasonLabel,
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
              key: const ValueKey<String>('remove_resident_confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.dangerBorder,
              ),
              onPressed: controller.text.trim().length >= 5
                  ? () => Navigator.of(ctx).pop(controller.text.trim())
                  : null,
              child: const Text('Keluarkan'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// "Tarif aktif Rp X" plus the next scheduled change, if any.
String _rateSummary(FeeComponent c, BillingMonth thisMonth) {
  final active =
      c.rateForMonth(thisMonth) ??
      (c.rates.isEmpty ? 0 : c.rates.last.amountIdr);
  final upcoming =
      c.rates.where((r) => r.effectiveMonth.isAfter(thisMonth)).toList()
        ..sort((a, b) => a.effectiveMonth.compareTo(b.effectiveMonth));
  final next = upcoming.isEmpty
      ? ''
      : ' · Mulai ${upcoming.first.effectiveMonth.shortLabel}: '
            '${RupiahFormatter.format(upcoming.first.amountIdr)}';
  return 'Tarif aktif: ${RupiahFormatter.format(active)}$next';
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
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
      String label = '$block-$number';
      if (rpc != null) {
        // Saved on the server so every phone sees the corrected house.
        final res = await rpc.updateHouseDetails(
          houseId: house.id,
          block: block,
          number: number,
          status: selectedStatus.name,
        );
        error = res.errorOrNull?.message;
        if (error == null) {
          final v = res.valueOrNull!;
          label = '${v['block'] ?? block}-${v['number'] ?? number}';
          await session!.hydrateActiveCloudComplex(
            preserveRoute: true,
            inPlaceIfSameComplex: true,
          );
        }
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
        _showMessage(context, 'Data rumah $label tersimpan.');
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
                  Text(
                    'Penghuni: ${house.residentNames.join(', ')}',
                    style: const TextStyle(fontSize: 14),
                  ),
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
                          inputFormatters: AppInputFormatters.shortText,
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
                          inputFormatters: AppInputFormatters.shortText,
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
                    'Ubah status rumah (P04)',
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
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey<String>('house_edit_save_btn'),
                          onPressed: saving
                              ? null
                              : () => save(ctx, setModalState),
                          child: Text(saving ? 'Menyimpan...' : 'Simpan'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          key: const ValueKey<String>(
                            'house_cash_payment_open_btn',
                          ),
                          onPressed: () {
                            unawaited(
                              _openRecordCashPaymentDialog(
                                sheetContext: ctx,
                                hostContext: context,
                                house: house,
                                month: currentMonth,
                              ),
                            );
                          },
                          child: const Text('Catat bayar tunai'),
                        ),
                      ),
                    ],
                  ),
                  Builder(
                    builder: (_) {
                      final nowWib = widget.repository.nowWib;
                      final recentCash = widget.repository.payments.where((p) {
                        if (p.houseId != house.id) return false;
                        if (p.status == PaymentStatus.reversed) return false;
                        final receipt = p.receiptNumber ?? '';
                        final isCash =
                            receipt.startsWith('TUNAI-') ||
                            receipt.startsWith('KWT-TUNAI-') ||
                            p.submittedByName.contains('(Tunai)');
                        if (!isCash) return false;
                        final recordedAt = p.verifiedAtWib ?? p.submittedAtWib;
                        return nowWib.difference(recordedAt) <=
                            const Duration(hours: 24);
                      }).toList();
                      if (recentCash.isEmpty) return const SizedBox.shrink();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const SizedBox(height: 12),
                          const Text(
                            'Bayar tunai 24 jam terakhir',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final p in recentCash)
                            Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceSubtle,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      '${RupiahFormatter.format(p.totalTransferIdr, withSpace: true)} · ${p.verifiedByName ?? p.submittedByName}',
                                      style: const TextStyle(fontSize: 14),
                                    ),
                                  ),
                                  TextButton(
                                    key: ValueKey<String>(
                                      'reverse_cash_btn_${p.id}',
                                    ),
                                    onPressed: () {
                                      unawaited(
                                        _openReverseCashPaymentDialog(
                                          sheetContext: ctx,
                                          hostContext: context,
                                          house: house,
                                          payment: p,
                                        ),
                                      );
                                    },
                                    child: const Text('Batalkan pencatatan'),
                                  ),
                                ],
                              ),
                            ),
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
                              .take(12)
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
                            : () {
                                final res = widget.repository.mergeHouses(
                                  childHouseId: house.id,
                                  targetHouseId: mergeTargetId!,
                                );
                                Navigator.of(ctx).pop();
                                _showMessage(
                                  context,
                                  res.isFailure
                                      ? res.errorOrNull!.message
                                      : 'Rumah digabungkan.',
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

  Future<void> _openRecordCashPaymentDialog({
    required BuildContext sheetContext,
    required BuildContext hostContext,
    required House house,
    required BillingMonth month,
  }) async {
    final unpaidDue = widget.repository.bills
        .where(
          (b) =>
              b.houseId == house.id &&
              b.month == month &&
              b.status != BillStatus.paid &&
              b.status != BillStatus.exempt,
        )
        .fold<int>(0, (sum, b) => sum + b.remainingIdr);

    final amountCtrl = TextEditingController(
      text: unpaidDue > 0 ? RupiahFormatter.formatDigits(unpaidDue) : '',
    );
    final receiverCtrl = TextEditingController(
      text: widget.repository.currentUser.fullName,
    );
    final notesCtrl = TextEditingController();
    final nowWib = widget.repository.nowWib;
    final todayWib = DateTime(nowWib.year, nowWib.month, nowWib.day);
    var selectedDate = todayWib;
    String? dialogError;

    final recorded = await showDialog<bool>(
      context: sheetContext,
      builder: (dialogCtx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[amountCtrl, receiverCtrl, notesCtrl],
        child: StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            final parsedAmount = RupiahFormatter.parseDigits(amountCtrl.text);
            final cleanReceiver = receiverCtrl.text.trim();
            final canSubmit = parsedAmount > 0 && cleanReceiver.isNotEmpty;
            final amountLabel = RupiahFormatter.format(
              parsedAmount,
              withSpace: true,
            );
            final dateText =
                '${selectedDate.day.toString().padLeft(2, '0')}/'
                '${selectedDate.month.toString().padLeft(2, '0')}/'
                '${selectedDate.year}';

            return AlertDialog(
              scrollable: true,
              title: AppDialogTitle(
                title: 'Catat bayar tunai · Rumah ${house.displayLabel}',
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextFormField(
                    key: const ValueKey<String>('cash_payment_amount_field'),
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: const <TextInputFormatter>[
                      RupiahInputFormatter(),
                    ],
                    onChanged: (_) => setDialogState(() => dialogError = null),
                    decoration: InputDecoration(
                      labelText: context.l10n.cashAmountReceivedLabel,
                      prefixText: 'Rp ',
                      helperText: unpaidDue > 0
                          ? 'Sisa tagihan ${month.shortLabel}: ${RupiahFormatter.format(unpaidDue, withSpace: true)}'
                          : 'Belum ada tagihan belum lunas di ${month.shortLabel}.',
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('cash_payment_date_btn'),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: dialogCtx,
                        initialDate: selectedDate,
                        firstDate: todayWib.subtract(const Duration(days: 365)),
                        lastDate: todayWib,
                      );
                      if (picked != null && dialogCtx.mounted) {
                        setDialogState(() => selectedDate = picked);
                      }
                    },
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    label: Text('Tanggal terima: $dateText (WIB)'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey<String>('cash_payment_receiver_field'),
                    controller: receiverCtrl,
                    inputFormatters: AppInputFormatters.personName,
                    onChanged: (_) => setDialogState(() => dialogError = null),
                    decoration: InputDecoration(
                      labelText: context.l10n.cashReceiverLabel,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey<String>('cash_payment_notes_field'),
                    controller: notesCtrl,
                    maxLines: 2,
                    inputFormatters: AppInputFormatters.note,
                    decoration: InputDecoration(
                      labelText: context.l10n.cashNotesOptionalLabel,
                    ),
                  ),
                  if (dialogError != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      dialogError!,
                      key: const ValueKey<String>('cash_payment_error_text'),
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.dangerText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(false),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  key: const ValueKey<String>('cash_payment_confirm_btn'),
                  onPressed: !canSubmit
                      ? null
                      : () {
                          final res = widget.repository
                              .recordCashPaymentByCommittee(
                                houseId: house.id,
                                month: month,
                                amountIdr: parsedAmount,
                                paidAtWib: selectedDate,
                                receiverLabel: cleanReceiver,
                                notes: notesCtrl.text.trim(),
                              );
                          if (res.isFailure) {
                            setDialogState(
                              () => dialogError = res.errorOrNull!.message,
                            );
                            return;
                          }
                          Navigator.of(dialogCtx).pop(true);
                        },
                  child: Text(
                    'Catat $amountLabel dari Rumah ${house.displayLabel}',
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );

    if (recorded == true && sheetContext.mounted) {
      Navigator.of(sheetContext).pop();
      if (hostContext.mounted) {
        _showMessage(hostContext, 'Bayar tunai ${house.displayLabel} dicatat.');
      }
    }
  }

  Future<void> _openReverseCashPaymentDialog({
    required BuildContext sheetContext,
    required BuildContext hostContext,
    required House house,
    required PaymentSubmission payment,
  }) async {
    final reasonCtrl = TextEditingController();
    String? dialogError;

    final reversed = await showDialog<bool>(
      context: sheetContext,
      builder: (dialogCtx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[reasonCtrl],
        child: StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            final cleanReason = reasonCtrl.text.trim();
            final canConfirm = cleanReason.length >= 3;
            return AlertDialog(
              scrollable: true,
              title: AppDialogTitle(
                title: 'Batalkan bayar tunai ${house.displayLabel}?',
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Nominal ${RupiahFormatter.format(payment.totalTransferIdr, withSpace: true)} akan dibalikkan dari buku kas dan tagihan.',
                    style: const TextStyle(fontSize: 14),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey<String>('reverse_cash_reason_field'),
                    controller: reasonCtrl,
                    autofocus: true,
                    maxLines: 2,
                    inputFormatters: AppInputFormatters.note,
                    onChanged: (_) => setDialogState(() => dialogError = null),
                    decoration: InputDecoration(
                      labelText: context.l10n.voidReasonLabel,
                      helperText: 'Minimal 3 karakter untuk jejak audit.',
                    ),
                  ),
                  if (dialogError != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      dialogError!,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.dangerText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(false),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  key: const ValueKey<String>('reverse_cash_confirm_btn'),
                  onPressed: !canConfirm
                      ? null
                      : () {
                          final res = widget.repository
                              .reverseCashPaymentByCommittee(
                                paymentId: payment.id,
                                reason: cleanReason,
                              );
                          if (res.isFailure) {
                            setDialogState(
                              () => dialogError = res.errorOrNull!.message,
                            );
                            return;
                          }
                          Navigator.of(dialogCtx).pop(true);
                        },
                  child: const Text('Ya, batalkan'),
                ),
              ],
            );
          },
        ),
      ),
    );

    if (reversed == true && sheetContext.mounted) {
      Navigator.of(sheetContext).pop();
      if (hostContext.mounted) {
        _showMessage(
          hostContext,
          'Pencatatan bayar tunai ${house.displayLabel} dibatalkan.',
        );
      }
    }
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
        return widget.repository.houseStatusForMonth(h.id, currentMonth) ==
            BillStatus.unpaid;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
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
                                  backgroundColor: AppColors.primary,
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
                              '${h.residentNames.join(', ')} · ${h.gang}',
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSurfaceCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Impor & cocokkan mutasi bank (P06)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Format: nominal;keterangan per baris. Otomatis mencocokkan kode unik pembayaran warga.',
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 10),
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
                  backgroundColor: AppColors.primary,
                ),
                onPressed: () {
                  final res = widget.repository.importBankMutationsCsv(
                    bankAccountId: 'acc_bca_rina',
                    csvText: _csvCtrl.text,
                  );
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
                'Komponen tarif & iuran tambahan (P07/P08)',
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

/// "Tarif aktif Rp X" plus the next scheduled change, if any.
String _rateSummary(FeeComponent c, BillingMonth thisMonth) {
  final active =
      c.rateForMonth(thisMonth) ?? (c.rates.isEmpty ? 0 : c.rates.last.amountIdr);
  final upcoming =
      c.rates.where((r) => r.effectiveMonth.isAfter(thisMonth)).toList()
        ..sort((a, b) => a.effectiveMonth.compareTo(b.effectiveMonth));
  final next = upcoming.isEmpty
      ? ''
      : ' · Mulai ${upcoming.first.effectiveMonth.shortLabel}: '
            '${RupiahFormatter.format(upcoming.first.amountIdr)}';
  return 'Tarif aktif: ${RupiahFormatter.format(active)}$next';
}

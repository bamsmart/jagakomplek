import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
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
                          onPressed: () {
                            final res = widget.repository
                                .recordCashPaymentByCommittee(
                                  houseId: house.id,
                                  month: currentMonth,
                                );
                            Navigator.of(ctx).pop();
                            _showMessage(
                              context,
                              res.isFailure
                                  ? res.errorOrNull!.message
                                  : 'Bayar tunai ${house.displayLabel} dicatat.',
                              isError: res.isFailure,
                            );
                          },
                          child: const Text('Catat bayar tunai'),
                        ),
                      ),
                    ],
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

  @override
  Widget build(BuildContext context) {
    final pendingRegs = widget.repository.registrationRequests
        .where((r) => r.status == RegistrationStatus.pending)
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
                'Penyewa',
                'Belum bayar',
              ].map((t) {
                final key = t.startsWith('Menunggu') ? 'Menunggu' : t;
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
        if (_tab == 'Menunggu') ...<Widget>[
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
                      if (reg.ownerConflict) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          'Rumah ini sudah punya pemilik terdaftar. Pastikan dulu sebelum menyetujui.',
                          key: ValueKey<String>('owner_conflict_${reg.id}'),
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.warningText,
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
  final TextEditingController _csvCtrl = TextEditingController(
    text: '200012;TRSF CR BUDI SANTOSO A12\n200007;TRSF CR YONO A07',
  );

  @override
  void dispose() {
    _csvCtrl.dispose();
    super.dispose();
  }

  void _openRateChangeDialog(BuildContext context, FeeComponent comp) {
    final formKey = GlobalKey<FormState>();
    final rateCtrl = TextEditingController(
      text: RupiahFormatter.formatDigits(comp.rates.last.amountIdr + 20000),
    );
    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[rateCtrl],
        child: AlertDialog(
          title: Text('Ubah tarif ${comp.name} (P07)'),
          content: Form(
            key: formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: TextFormField(
              controller: rateCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: const <TextInputFormatter>[
                RupiahInputFormatter(),
              ],
              validator: (v) => AppInputValidators.validateRupiahAmount(
                v,
                fieldName: 'Tarif baru',
                minIdr: 1000,
              ),
              decoration: InputDecoration(
                labelText: ctx.l10n.fieldNewMonthlyRate,
                prefixText: 'Rp ',
                hintText: ctx.l10n.hintNewMonthlyRate,
                helperText:
                    'Otomatis membuat selisih kenaikan untuk tahun berjalan',
              ),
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
                final amt = RupiahFormatter.parseDigits(rateCtrl.text);
                final res = widget.repository.applyRateChangeProposal(
                  componentId: comp.id,
                  newAmountIdr: amt,
                  effectiveMonth: BillingMonth.fromWib(
                    widget.repository.nowWib,
                  ),
                );
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      res.isFailure
                          ? res.errorOrNull!.message
                          : 'Tarif ${comp.name} diperbarui ke ${RupiahFormatter.format(amt)}.',
                    ),
                  ),
                );
              },
              child: const Text('Terapkan tarif'),
            ),
          ],
        ),
      ),
    );
  }

  void _openAdHocDialog(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: 'Perbaikan Jalan Gang');
    final amtCtrl = TextEditingController(
      text: RupiahFormatter.formatDigits(50000),
    );
    int months = 3;
    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[nameCtrl, amtCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            title: Text(ctx.l10n.dialogCreateSpecialDuesTitle),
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
                          'Tarif aktif: ${RupiahFormatter.format(c.rates.last.amountIdr)} · Berlaku ${c.rates.last.effectiveMonth.shortLabel}',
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
                      onPressed: () => _openRateChangeDialog(context, c),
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
            title: Text('Tolak pendaftaran $name?'),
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

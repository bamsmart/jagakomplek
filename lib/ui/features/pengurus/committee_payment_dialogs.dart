import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/indonesian_banks.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/note_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/payment_proof_viewer.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';

/// Result returned when [showRecordCommitteePaymentSheet] closes.
@immutable
class CommitteePaymentSheetResult {
  const CommitteePaymentSheetResult({
    required this.recordedCount,
    this.lastOutcome,
    this.lastHouseLabel,
  });

  final int recordedCount;
  final CommitteePaymentOutcome? lastOutcome;
  final String? lastHouseLabel;

  bool get anyRecorded => recordedCount > 0;
}

/// Returns true when [payment] was recorded directly by committee (WhatsApp
/// bank transfer or cash) rather than uploaded by a resident.
bool isCommitteeRecordedPayment(PaymentSubmission payment) {
  if (payment.isCommitteeRecorded) return true;
  final receipt = payment.receiptNumber ?? '';
  return receipt.startsWith('TUNAI-') ||
      receipt.startsWith('KWT-TUNAI-') ||
      receipt.startsWith('TRF-MNL-') ||
      payment.submittedByName.contains('(Tunai)');
}

/// Human-readable channel badge label for committee-recorded payments.
String committeePaymentChannelLabel(
  PaymentSubmission payment, {
  AppLocalizations? l10n,
}) {
  if (payment.isCommitteeTransfer ||
      (payment.receiptNumber ?? '').startsWith('TRF-MNL-')) {
    return l10n?.cpChannelTransferWa ?? 'Transfer via WA';
  }
  return l10n?.cpMethodCash ?? 'Tunai';
}

/// Warning banner displayed whenever an officer views their own house
/// (`SELF_HOUSE`), with an optional shortcut to invite a second executive
/// officer when the complex currently has only 1 active executive (`CI-13`).
class SelfHouseGuardBanner extends StatelessWidget {
  const SelfHouseGuardBanner({
    super.key,
    required this.repository,
    this.onInviteSecondOfficer,
  });

  final KomplekRepository repository;
  final VoidCallback? onInviteSecondOfficer;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final needsSecondOfficer = repository.activeExecutiveCommitteeCount <= 1;
    return Container(
      key: const ValueKey<String>('self_house_guard_banner'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningBg,
        borderRadius: BorderRadius.circular(AppSpacing.r(12)),
        border: Border.all(color: AppColors.warningBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                Icons.shield_outlined,
                size: 18,
                color: AppColors.warningText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.cpSelfHouseBanner,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: AppColors.warningText,
                  ),
                ),
              ),
            ],
          ),
          if (needsSecondOfficer) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              l10n.cpSelfHouseSingleOfficerHint,
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                color: AppColors.warningText,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey<String>('self_house_invite_officer_btn'),
              onPressed:
                  onInviteSecondOfficer ??
                  () => showInviteCommitteeSheet(context, repository),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
              label: Text(l10n.cpInviteSecondOfficerBtn),
            ),
          ],
        ],
      ),
    );
  }
}

/// Opens the unified **Catat Pembayaran Warga** bottom sheet (`CI-11` & `CI-12`).
///
/// - When opened from `P04` Detail Rumah, pass [initialHouse] with
///   `allowHouseSelection: false` and `allowSaveAndNext: false`.
/// - When opened from Tab Keuangan or Verifikasi, leave [initialHouse] `null`
///   with `allowHouseSelection: true` and `allowSaveAndNext: true` for rapid
///   sequential WhatsApp/bank mutation recording.
Future<CommitteePaymentSheetResult?> showRecordCommitteePaymentSheet({
  required BuildContext context,
  required KomplekRepository repository,
  House? initialHouse,
  bool? allowHouseSelection,
  bool? allowSaveAndNext,
  CommitteePaymentMethod? initialMethod,
  VoidCallback? onInviteSecondOfficer,
}) {
  final canPickHouse = allowHouseSelection ?? (initialHouse == null);
  final canBatch = allowSaveAndNext ?? canPickHouse;
  return showAppModalBottomSheet<CommitteePaymentSheetResult>(
    context: context,
    maxWidth: 580,
    builder: (sheetCtx) => _RecordCommitteePaymentSheet(
      repository: repository,
      initialHouse: initialHouse,
      allowHouseSelection: canPickHouse,
      allowSaveAndNext: canBatch,
      initialMethod: initialMethod,
      onInviteSecondOfficer:
          onInviteSecondOfficer ??
          () {
            Navigator.of(sheetCtx).pop();
            unawaited(showInviteCommitteeSheet(context, repository));
          },
    ),
  );
}

@immutable
class _MonthBillOption {
  const _MonthBillOption({
    required this.month,
    required this.remainingIdr,
    required this.paidAmountIdr,
    required this.totalAmountIdr,
    this.isAutoMaterialized = false,
  });

  final BillingMonth month;
  final int remainingIdr;
  final int paidAmountIdr;
  final int totalAmountIdr;
  final bool isAutoMaterialized;
}

class _RecordCommitteePaymentSheet extends StatefulWidget {
  const _RecordCommitteePaymentSheet({
    required this.repository,
    required this.initialHouse,
    required this.allowHouseSelection,
    required this.allowSaveAndNext,
    required this.initialMethod,
    required this.onInviteSecondOfficer,
  });

  final KomplekRepository repository;
  final House? initialHouse;
  final bool allowHouseSelection;
  final bool allowSaveAndNext;
  final CommitteePaymentMethod? initialMethod;
  final VoidCallback onInviteSecondOfficer;

  @override
  State<_RecordCommitteePaymentSheet> createState() =>
      _RecordCommitteePaymentSheetState();
}

class _RecordCommitteePaymentSheetState
    extends State<_RecordCommitteePaymentSheet> {
  final TextEditingController _houseSearchCtrl = TextEditingController();
  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _bankRefCtrl = TextEditingController();
  final TextEditingController _senderCtrl = TextEditingController();
  late final TextEditingController _receiverCtrl = TextEditingController(
    text: widget.repository.currentUser.fullName,
  );
  final TextEditingController _notesCtrl = TextEditingController();

  House? _selectedHouse;
  late CommitteePaymentMethod _method;
  String? _selectedBankAccountId;
  late DateTime _selectedDate;
  final Set<BillingMonth> _selectedMonths = <BillingMonth>{};
  Uint8List? _proofBytes;

  bool _submitting = false;
  String? _pendingOpId;

  /// Isi formulir milik [_pendingOpId]; isi berbeda memakai nomor baru.
  String? _pendingOpKey;
  String? _errorText;
  String? _errorCode;

  int _recordedCount = 0;
  CommitteePaymentOutcome? _lastOutcome;
  String? _lastHouseLabel;
  String? _batchSuccessMessage;

  List<BankAccount> get _activeBankAccounts => widget.repository.bankAccounts
      .where((a) => a.isActive && !a.isCashRegister)
      .toList(growable: false);

  BankAccount? get _activeCashAccount {
    for (final a in widget.repository.bankAccounts) {
      if (a.isActive && a.isCashRegister) return a;
    }
    return null;
  }

  DateTime get _todayWib {
    final now = widget.repository.nowWib;
    return DateTime(now.year, now.month, now.day);
  }

  bool get _isOfflineCloud =>
      !widget.repository.isDemoMode && !widget.repository.syncQueue.isOnline;

  @override
  void initState() {
    super.initState();
    _selectedDate = _todayWib;
    final banks = _activeBankAccounts;
    _method =
        widget.initialMethod ??
        (banks.isNotEmpty
            ? CommitteePaymentMethod.transfer
            : CommitteePaymentMethod.cash);
    _selectedBankAccountId = banks.isNotEmpty ? banks.first.id : null;
    if (widget.initialHouse != null) {
      _selectHouse(widget.initialHouse!, clearBatchBanner: false);
    }
  }

  @override
  void dispose() {
    _houseSearchCtrl.dispose();
    _amountCtrl.dispose();
    _bankRefCtrl.dispose();
    _senderCtrl.dispose();
    _receiverCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  /// Generates a fresh RFC-4122-like UUID v4 for idempotent RPC submission.
  String _newOperationId() {
    final rng = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int i) => bytes[i].toRadixString(16).padLeft(2, '0');
    return '${hex(0)}${hex(1)}${hex(2)}${hex(3)}-'
        '${hex(4)}${hex(5)}-'
        '${hex(6)}${hex(7)}-'
        '${hex(8)}${hex(9)}-'
        '${hex(10)}${hex(11)}${hex(12)}${hex(13)}${hex(14)}${hex(15)}';
  }

  void _resetOpId() {
    _pendingOpId = null;
    _errorText = null;
    _errorCode = null;
  }

  /// Builds chronological unpaid month options for [house], including older
  /// arrears (`legacy_arrears` / previous months) and auto-materialized
  /// current month for newly imported houses (`CI-05`).
  List<_MonthBillOption> _monthOptionsFor(House house) {
    final repo = widget.repository;
    final currentMonth = BillingMonth.fromWib(repo.nowWib);
    final grouped = <BillingMonth, ({int remaining, int paid, int total})>{};

    for (final b in repo.bills) {
      if (b.houseId != house.id) continue;
      if (b.status == BillStatus.paid || b.status == BillStatus.exempt) {
        continue;
      }
      if (b.remainingIdr <= 0) continue;
      final prev = grouped[b.month];
      grouped[b.month] = (
        remaining: (prev?.remaining ?? 0) + b.remainingIdr,
        paid: (prev?.paid ?? 0) + b.paidAmountIdr,
        total: (prev?.total ?? 0) + b.amountIdr,
      );
    }

    final options = <_MonthBillOption>[
      for (final entry in grouped.entries)
        _MonthBillOption(
          month: entry.key,
          remainingIdr: entry.value.remaining,
          paidAmountIdr: entry.value.paid,
          totalAmountIdr: entry.value.total,
        ),
    ];

    // If current month has no bill rows at all for an imported house (CI-05),
    // expose it as selectable so the RPC can auto-materialize it on submit.
    final hasAnyCurrentBill = repo.bills.any(
      (b) => b.houseId == house.id && b.month == currentMonth,
    );
    final isVacantExempt =
        house.status == HouseStatus.vacant &&
        house.vacantFeeMode == VacantFeeMode.exempt;
    if (!hasAnyCurrentBill && !isVacantExempt) {
      var estimated = 0;
      for (final comp in repo.feeComponents) {
        if (!comp.isActive || !comp.isRoutine) continue;
        if (house.status == HouseStatus.vacant &&
            house.vacantFeeMode == VacantFeeMode.securityOnly &&
            !comp.isSecurityComponent) {
          continue;
        }
        if (house.status != HouseStatus.vacant &&
            !comp.billableStatuses.contains(house.status)) {
          continue;
        }
        estimated += comp.rateForMonth(currentMonth) ?? 0;
      }
      if (estimated > 0) {
        options.add(
          _MonthBillOption(
            month: currentMonth,
            remainingIdr: estimated,
            paidAmountIdr: 0,
            totalAmountIdr: estimated,
            isAutoMaterialized: true,
          ),
        );
      }
    }

    options.sort((a, b) => a.month.compareTo(b.month));
    return options;
  }

  void _selectHouse(House house, {bool clearBatchBanner = true}) {
    final options = _monthOptionsFor(house);
    final currentMonth = BillingMonth.fromWib(widget.repository.nowWib);
    _selectedHouse = house;
    _selectedMonths.clear();
    if (options.isNotEmpty) {
      final hasCurrent = options.any((o) => o.month == currentMonth);
      final initialPick = hasCurrent ? currentMonth : options.first.month;
      _selectedMonths.add(initialPick);
    }
    _syncAmountToSelection(options);
    _resetOpId();
    if (clearBatchBanner) _batchSuccessMessage = null;
  }

  void _syncAmountToSelection(List<_MonthBillOption> options) {
    final total = options
        .where((o) => _selectedMonths.contains(o.month))
        .fold<int>(0, (s, o) => s + o.remainingIdr);
    _amountCtrl.text = total > 0 ? RupiahFormatter.formatDigits(total) : '';
  }

  bool get _isSelectedDateBookClosed {
    final month = BillingMonth(_selectedDate.year, _selectedDate.month);
    return widget.repository.publishedReports.any(
      (r) => !r.isAnnual && r.periodMonth == month,
    );
  }

  bool _canSubmit({
    required House? house,
    required int parsedAmount,
    required bool isOwnHouse,
  }) {
    if (_submitting || _isOfflineCloud) return false;
    if (house == null || isOwnHouse) return false;
    if (_selectedMonths.isEmpty || parsedAmount <= 0) return false;
    if (_isSelectedDateBookClosed) return false;
    if (_method == CommitteePaymentMethod.transfer) {
      final banks = _activeBankAccounts;
      if (banks.isEmpty) return false;
      final hasPhoto = _proofBytes != null && _proofBytes!.isNotEmpty;
      final hasRef = _bankRefCtrl.text.trim().length >= 3;
      if (!hasPhoto && !hasRef) return false;
    } else {
      if (_activeCashAccount == null) return false;
      if (_receiverCtrl.text.trim().isEmpty) return false;
    }
    return true;
  }

  Future<void> _submit({required bool saveAndNext}) async {
    final house = _selectedHouse;
    if (house == null || _submitting) return;
    final parsedAmount = RupiahFormatter.parseDigits(_amountCtrl.text);
    final isOwnHouse = widget.repository.isCurrentUserHouse(house.id);
    if (!_canSubmit(
      house: house,
      parsedAmount: parsedAmount,
      isOwnHouse: isOwnHouse,
    )) {
      return;
    }

    // Kirim ulang dengan nomor yang sama aman; kalau bukan, tanya dulu bila
    // iuran rumah ini dengan nominal sama baru saja dicatat.
    final opKey =
        '${house.id}|${_method.name}|$parsedAmount|'
        '${(_selectedMonths.toList()..sort((a, b) => a.compareTo(b))).map((m) => m.isoMonth).join(',')}';
    if (_pendingOpKey != opKey) _pendingOpId = null;
    if (_pendingOpId == null) {
      final similar = widget.repository.findSimilarCommitteePayment(
        houseId: house.id,
        amountIdr: parsedAmount,
      );
      if (similar != null) {
        final l10n = context.l10n;
        final sure = await askConfirm(
          context,
          title: l10n.moneyDuplicateTitle,
          message: l10n.moneyDuplicateBody(
            RupiahFormatter.format(parsedAmount),
            WibDateTime.formatDayMonthYear(similar.submittedAtWib),
            '${similar.houseLabel} · ${similar.months.map((m) => m.shortLabel).join(', ')}',
            similar.receiverLabel ?? similar.submittedByName,
          ),
          confirmLabel: l10n.moneyDuplicateConfirm,
        );
        if (!sure || !mounted || _submitting) return;
      }
    }

    final opId = _pendingOpId ??= _newOperationId();
    _pendingOpKey = opKey;
    setState(() {
      _submitting = true;
      _errorText = null;
      _errorCode = null;
    });

    final banks = _activeBankAccounts;
    final effectiveBankId = banks.any((b) => b.id == _selectedBankAccountId)
        ? _selectedBankAccountId
        : (banks.isNotEmpty ? banks.first.id : null);
    final sortedMonths = _selectedMonths.toList()
      ..sort((a, b) => a.compareTo(b));
    final res = await widget.repository.recordCommitteePayment(
      houseId: house.id,
      billingMonths: sortedMonths,
      method: _method,
      bankAccountId: _method == CommitteePaymentMethod.transfer
          ? effectiveBankId
          : _activeCashAccount?.id,
      amountIdr: parsedAmount,
      paidAtWib: _selectedDate,
      proofImageBytes: _method == CommitteePaymentMethod.transfer
          ? _proofBytes
          : null,
      bankReference: _method == CommitteePaymentMethod.transfer
          ? _bankRefCtrl.text.trim()
          : null,
      senderName: _method == CommitteePaymentMethod.transfer
          ? _senderCtrl.text.trim()
          : null,
      receiverLabel: _method == CommitteePaymentMethod.cash
          ? _receiverCtrl.text.trim()
          : widget.repository.currentUser.fullName,
      notes: _notesCtrl.text.trim(),
      clientOperationId: opId,
    );

    if (!mounted) return;
    if (res.isFailure) {
      final err = res.errorOrNull!;
      setState(() {
        _submitting = false;
        _errorText = err.message;
        _errorCode = err.code;
        // Ditolak server: nomor baru untuk isian yang diperbaiki. Sinyal
        // putus: server mungkin sudah mencatat, jadi nomor lama dipakai lagi
        // supaya kirim ulang tidak menjadi pembayaran kedua.
        if (!OfflineSyncQueue.isNetworkErrorCode(err.code)) {
          _pendingOpId = null;
        }
      });
      return;
    }

    unawaited(HapticFeedback.mediumImpact());
    final outcome = res.valueOrNull!;
    _recordedCount += 1;
    _lastOutcome = outcome;
    _lastHouseLabel = house.displayLabel;

    if (saveAndNext && widget.allowSaveAndNext) {
      final l10n = context.l10n;
      final amountFormatted = RupiahFormatter.format(
        outcome.payment.totalTransferIdr,
        withSpace: true,
      );
      final creditSuffix = outcome.isCreditPendingApproval
          ? l10n.cpCreditPendingSuffix
          : '';
      setState(() {
        _submitting = false;
        _pendingOpId = null;
        _errorText = null;
        _errorCode = null;
        _batchSuccessMessage =
            '${l10n.cpBatchRecordedBanner(house.displayLabel, amountFormatted, '$_recordedCount')}'
            '$creditSuffix';
        // Reset house-specific fields while keeping method, destination bank,
        // and mutation date for rapid sequential input (CI-12).
        _selectedHouse = null;
        _houseSearchCtrl.clear();
        _selectedMonths.clear();
        _amountCtrl.clear();
        _proofBytes = null;
        _bankRefCtrl.clear();
        _senderCtrl.clear();
        _notesCtrl.clear();
      });
      return;
    }

    Navigator.of(context).pop(
      CommitteePaymentSheetResult(
        recordedCount: _recordedCount,
        lastOutcome: _lastOutcome,
        lastHouseLabel: _lastHouseLabel,
      ),
    );
  }

  List<House> _matchingHouses(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    final houses = widget.repository.houses
        .where((h) => !h.isMergedChild)
        .toList();
    if (q.isEmpty) return houses;
    return houses
        .where((h) {
          final label = h.displayLabel.toLowerCase();
          final compact = '${h.block}${h.number}'.toLowerCase();
          final gang = h.gang.toLowerCase();
          final residents = h.residentNames.join(' ').toLowerCase();
          return label.contains(q) ||
              compact.contains(q) ||
              gang.contains(q) ||
              residents.contains(q);
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final house = _selectedHouse;
    final isOwnHouse = house != null && repo.isCurrentUserHouse(house.id);
    final options = house == null
        ? const <_MonthBillOption>[]
        : _monthOptionsFor(house);
    final currentMonth = BillingMonth.fromWib(repo.nowWib);
    final selectedTotalDue = options
        .where((o) => _selectedMonths.contains(o.month))
        .fold<int>(0, (s, o) => s + o.remainingIdr);
    final parsedAmount = RupiahFormatter.parseDigits(_amountCtrl.text);
    final amountLabel = RupiahFormatter.format(parsedAmount, withSpace: true);
    final banks = _activeBankAccounts;
    final hasProof = _proofBytes != null && _proofBytes!.isNotEmpty;
    final hasRef = _bankRefCtrl.text.trim().length >= 3;
    final missingKp1 =
        _method == CommitteePaymentMethod.transfer &&
        !hasPhotoOrRef(hasProof, hasRef);
    final canSubmit = _canSubmit(
      house: house,
      parsedAmount: parsedAmount,
      isOwnHouse: isOwnHouse,
    );
    final dateText =
        '${_selectedDate.day.toString().padLeft(2, '0')}/'
        '${_selectedDate.month.toString().padLeft(2, '0')}/'
        '${_selectedDate.year}';

    final l10n = context.l10n;
    final sheetTitle = house == null
        ? l10n.cpSheetTitle
        : l10n.cpSheetTitleHouse(house.displayLabel);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppDialogTitle(
            title: sheetTitle,
            style: Theme.of(context).textTheme.titleLarge,
            closeResult: _recordedCount > 0
                ? CommitteePaymentSheetResult(
                    recordedCount: _recordedCount,
                    lastOutcome: _lastOutcome,
                    lastHouseLabel: _lastHouseLabel,
                  )
                : null,
          ),
          const SizedBox(height: 6),
          if (_isOfflineCloud) ...<Widget>[
            Container(
              key: const ValueKey<String>('committee_payment_offline_banner'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.warningBg,
                borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                border: Border.all(color: AppColors.warningBorder),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.wifi_off_rounded, color: AppColors.warningText),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.cpOfflineBanner,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.warningText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (_batchSuccessMessage != null) ...<Widget>[
            Container(
              key: const ValueKey<String>('committee_payment_batch_banner'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.successBg,
                borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                border: Border.all(color: AppColors.successBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                    color: AppColors.successText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _batchSuccessMessage!,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.successText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],

          // -----------------------------------------------------------------
          // 1. House selector (CI-12) or compact locked house badge (CI-11)
          // -----------------------------------------------------------------
          if (widget.allowHouseSelection) ...<Widget>[
            if (house == null) ...<Widget>[
              TextField(
                key: const ValueKey<String>(
                  'committee_payment_house_search_field',
                ),
                controller: _houseSearchCtrl,
                inputFormatters: AppInputFormatters.shortText,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  labelText: context.l10n.fieldSearchHouseOrResident,
                  hintText: context.l10n.fieldSearchHouseOrResidentHint,
                ),
              ),
              const SizedBox(height: 8),
              _buildHousePickerList(currentMonth),
              const SizedBox(height: 12),
            ] else ...<Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: AppColors.primarySoft,
                      foregroundColor: AppColors.primary,
                      child: Text(
                        house.displayLabel,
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
                            'Rumah ${house.displayLabel} · ${house.gang}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            house.residentNames.isEmpty
                                ? 'Belum ada akun warga terdaftar'
                                : house.residentNames.join(', '),
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      key: const ValueKey<String>(
                        'committee_payment_change_house_btn',
                      ),
                      onPressed: _submitting
                          ? null
                          : () => setState(() {
                              _selectedHouse = null;
                              _selectedMonths.clear();
                              _amountCtrl.clear();
                              _resetOpId();
                            }),
                      child: const Text('Ganti'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],

          if (isOwnHouse) ...<Widget>[
            SelfHouseGuardBanner(
              repository: repo,
              onInviteSecondOfficer: widget.onInviteSecondOfficer,
            ),
            const SizedBox(height: 12),
          ],

          // -----------------------------------------------------------------
          // 2. Method selector (Transfer Bank via WA vs Tunai)
          // -----------------------------------------------------------------
          Text(
            l10n.cpMethodLabel,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              ChoiceChip(
                key: const ValueKey<String>(
                  'committee_payment_method_transfer',
                ),
                avatar: const Icon(Icons.account_balance_rounded, size: 17),
                label: Text(l10n.cpMethodTransferWa),
                selected: _method == CommitteePaymentMethod.transfer,
                onSelected: _submitting
                    ? null
                    : (_) => setState(() {
                        _method = CommitteePaymentMethod.transfer;
                        if (_selectedBankAccountId == null &&
                            banks.isNotEmpty) {
                          _selectedBankAccountId = banks.first.id;
                        }
                        _resetOpId();
                      }),
              ),
              ChoiceChip(
                key: const ValueKey<String>('committee_payment_method_cash'),
                avatar: const Icon(Icons.payments_outlined, size: 17),
                label: Text(l10n.cpMethodCash),
                selected: _method == CommitteePaymentMethod.cash,
                onSelected: _submitting
                    ? null
                    : (_) => setState(() {
                        _method = CommitteePaymentMethod.cash;
                        _resetOpId();
                      }),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // -----------------------------------------------------------------
          // 3. Destination Bank Account (when Transfer Bank)
          // -----------------------------------------------------------------
          if (_method == CommitteePaymentMethod.transfer) ...<Widget>[
            if (banks.isEmpty)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.warningBg,
                  borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                  border: Border.all(color: AppColors.warningBorder),
                ),
                child: Text(
                  l10n.cpNoBankAccountWarning,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.warningText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else
              DropdownButtonFormField<String>(
                key: const ValueKey<String>('committee_payment_bank_dropdown'),
                initialValue: banks.any((b) => b.id == _selectedBankAccountId)
                    ? _selectedBankAccountId
                    : banks.first.id,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.fieldDestinationAccount,
                  prefixIcon: const Icon(Icons.account_balance_outlined),
                ),
                items: banks
                    .map(
                      (a) => DropdownMenuItem<String>(
                        value: a.id,
                        child: Text(
                          '${a.bankName} · ${BankAccountNumber.display(a.accountNumberMasked)}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(growable: false),
                onChanged: _submitting
                    ? null
                    : (v) {
                        if (v != null) {
                          setState(() {
                            _selectedBankAccountId = v;
                            _resetOpId();
                          });
                        }
                      },
              ),
            const SizedBox(height: 12),
          ] else ...<Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppSpacing.r(10)),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.wallet_outlined,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _activeCashAccount == null
                          ? l10n.cpCashRegisterMissing
                          : l10n.cpCashDestinationInfo(
                              _activeCashAccount!.bankName,
                              RupiahFormatter.format(
                                _activeCashAccount!.balanceIdr,
                              ),
                            ),
                      style: TextStyle(
                        fontSize: 14,
                        color: _activeCashAccount == null
                            ? AppColors.dangerText
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // -----------------------------------------------------------------
          // 4. House credit banner + Multi-month bill checklist
          // -----------------------------------------------------------------
          if (house != null && !isOwnHouse) ...<Widget>[
            if (house.creditBalanceIdr > 0) ...<Widget>[
              Container(
                key: const ValueKey<String>('committee_payment_credit_banner'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      Icons.account_balance_wallet_outlined,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.cpCreditBanner(
                          house.displayLabel,
                          RupiahFormatter.format(
                            house.creditBalanceIdr,
                            withSpace: true,
                          ),
                        ),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primaryDeep,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.cpMonthsHeader('${_selectedMonths.length}'),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (options.length >= 2)
                  TextButton(
                    key: const ValueKey<String>(
                      'committee_payment_toggle_all_months_btn',
                    ),
                    onPressed: _submitting
                        ? null
                        : () => setState(() {
                            if (_selectedMonths.length == options.length) {
                              _selectedMonths
                                ..clear()
                                ..add(options.first.month);
                            } else {
                              _selectedMonths
                                ..clear()
                                ..addAll(options.map((o) => o.month));
                            }
                            _syncAmountToSelection(options);
                            _resetOpId();
                          }),
                    child: Text(
                      _selectedMonths.length == options.length
                          ? l10n.cpSelectOneMonth
                          : l10n.cpSelectAllMonths('${options.length}'),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            if (options.isEmpty)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  l10n.cpNoUnpaidBillsHouse(house.displayLabel),
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              )
            else
              // A Material (not a decorated Container) so the month tiles
              // paint their ink on it (Flutter 3.50 asserts otherwise).
              Material(
                color: AppColors.surfaceSubtle,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                  side: BorderSide(color: AppColors.border),
                ),
                child: Column(
                  children: <Widget>[
                    for (var i = 0; i < options.length; i++) ...<Widget>[
                      if (i > 0) Divider(height: 1, color: AppColors.border),
                      _buildMonthTile(options[i], currentMonth, options),
                    ],
                    if (_selectedMonths.isNotEmpty) ...<Widget>[
                      Divider(height: 1, color: AppColors.border),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                l10n.cpSelectedMonthsTotal(
                                  '${_selectedMonths.length}',
                                ),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              RupiahFormatter.format(
                                selectedTotalDue,
                                withSpace: true,
                              ),
                              style: AppTypography.amount(
                                fontSize: 14,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 12),

            // -----------------------------------------------------------------
            // 5. Nominal input (KP-3: auto-filled, editable)
            // -----------------------------------------------------------------
            TextFormField(
              key: const ValueKey<String>('cash_payment_amount_field'),
              controller: _amountCtrl,
              enabled: !_submitting,
              keyboardType: TextInputType.number,
              inputFormatters: const <TextInputFormatter>[
                RupiahInputFormatter(),
              ],
              onChanged: (_) => setState(_resetOpId),
              decoration: InputDecoration(
                labelText: _method == CommitteePaymentMethod.transfer
                    ? l10n.cpTransferAmountLabel
                    : l10n.cashAmountReceivedLabel,
                prefixText: 'Rp ',
                helperMaxLines: 2,
                helperText: _amountHelperText(
                  parsedAmount: parsedAmount,
                  selectedTotalDue: selectedTotalDue,
                ),
                helperStyle: _amountHelperStyle(
                  parsedAmount: parsedAmount,
                  selectedTotalDue: selectedTotalDue,
                ),
              ),
            ),
            const SizedBox(height: 10),

            // -----------------------------------------------------------------
            // 6. Payment / mutation date picker (WIB)
            // -----------------------------------------------------------------
            OutlinedButton.icon(
              key: const ValueKey<String>('cash_payment_date_btn'),
              onPressed: _submitting
                  ? null
                  : () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _selectedDate,
                        firstDate: _todayWib.subtract(
                          const Duration(days: 365),
                        ),
                        lastDate: _todayWib,
                      );
                      if (picked != null && mounted) {
                        setState(() {
                          _selectedDate = picked;
                          _resetOpId();
                        });
                      }
                    },
              icon: const Icon(Icons.calendar_today_outlined, size: 18),
              label: Text(
                _method == CommitteePaymentMethod.transfer
                    ? l10n.cpMutationDateBtn(dateText)
                    : l10n.cpCashDateBtn(dateText),
              ),
            ),
            if (_isSelectedDateBookClosed) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                l10n.cpBookClosedHint,
                key: const ValueKey<String>(
                  'committee_payment_book_closed_hint',
                ),
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.dangerText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),

            // -----------------------------------------------------------------
            // 7. Transfer proof & bank reference (KP-1) OR Cash receiver
            // -----------------------------------------------------------------
            if (_method == CommitteePaymentMethod.transfer) ...<Widget>[
              AppPhotoPickerCard(
                title: l10n.cpProofPhotoTitle,
                subtitle: l10n.cpProofPhotoSubtitle(house.displayLabel),
                mediaOcrService: repo.mediaOcrService,
                isDemoMode: repo.isDemoMode,
                photoBytes: _proofBytes,
                cameraButtonKey: const ValueKey<String>(
                  'committee_payment_proof_camera_btn',
                ),
                galleryButtonKey: const ValueKey<String>(
                  'committee_payment_proof_gallery_btn',
                ),
                demoSeedTag: 'committee_wa_transfer_${house.displayLabel}',
                onPhotoChanged: (bytes) => setState(() {
                  _proofBytes = bytes;
                  _resetOpId();
                }),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('committee_payment_bank_ref_field'),
                controller: _bankRefCtrl,
                enabled: !_submitting,
                inputFormatters: AppInputFormatters.shortText,
                onChanged: (_) => setState(_resetOpId),
                decoration: InputDecoration(
                  labelText: l10n.cpBankRefLabel,
                  hintText: l10n.cpBankRefHint,
                  helperMaxLines: 2,
                  helperText: hasProof
                      ? l10n.cpBankRefOptionalHelper
                      : l10n.cpBankRefRequiredHelper,
                ),
              ),
              if (missingKp1) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  l10n.cpKp1Hint,
                  key: const ValueKey<String>('committee_payment_kp1_hint'),
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.warningText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('committee_payment_sender_field'),
                controller: _senderCtrl,
                enabled: !_submitting,
                inputFormatters: AppInputFormatters.personName,
                onChanged: (_) => setState(_resetOpId),
                decoration: InputDecoration(
                  labelText: l10n.cpSenderNameLabel,
                  hintText: l10n.cpSenderNameHint,
                ),
              ),
            ] else ...<Widget>[
              TextField(
                key: const ValueKey<String>('cash_payment_receiver_field'),
                controller: _receiverCtrl,
                enabled: !_submitting,
                inputFormatters: AppInputFormatters.personName,
                onChanged: (_) => setState(_resetOpId),
                decoration: InputDecoration(labelText: l10n.cashReceiverLabel),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey<String>('cash_payment_notes_field'),
              controller: _notesCtrl,
              enabled: !_submitting,
              maxLines: 2,
              inputFormatters: AppInputFormatters.note,
              onChanged: (_) => setState(_resetOpId),
              decoration: InputDecoration(
                labelText: l10n.cashNotesOptionalLabel,
                hintText: _method == CommitteePaymentMethod.transfer
                    ? l10n.cpNotesTransferHint
                    : l10n.cpNotesCashHint,
              ),
            ),
          ],

          // -----------------------------------------------------------------
          // 8. Error banner
          // -----------------------------------------------------------------
          if (_errorText != null) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.dangerBg,
                borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                border: Border.all(color: AppColors.dangerBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _errorText!,
                    key: const ValueKey<String>('cash_payment_error_text'),
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.dangerText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_errorCode == 'SELF_HOUSE' &&
                      repo.activeExecutiveCommitteeCount <= 1) ...<Widget>[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: widget.onInviteSecondOfficer,
                      icon: const Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 16,
                      ),
                      label: Text(l10n.cpInviteSecondOfficerBtn),
                    ),
                  ],
                ],
              ),
            ),
          ],

          // -----------------------------------------------------------------
          // 9. Action buttons (anti double-tap + Simpan & Catat Berikutnya)
          // -----------------------------------------------------------------
          const SizedBox(height: 14),
          FilledButton(
            key: const ValueKey<String>('cash_payment_confirm_btn'),
            onPressed: canSubmit
                ? () => unawaited(_submit(saveAndNext: false))
                : null,
            child: _submitting
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    house != null && parsedAmount > 0
                        ? l10n.cpSubmitWithHouse(
                            amountLabel,
                            house.displayLabel,
                          )
                        : l10n.cpSubmitGeneric,
                    textAlign: TextAlign.center,
                  ),
          ),
          if (widget.allowSaveAndNext) ...<Widget>[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey<String>(
                'committee_payment_save_and_next_btn',
              ),
              onPressed: canSubmit
                  ? () => unawaited(_submit(saveAndNext: true))
                  : null,
              icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
              label: Text(l10n.cpSaveAndNextBtn),
            ),
          ],
          const SizedBox(height: 6),
          TextButton(
            onPressed: _submitting
                ? null
                : () => Navigator.of(context).pop(
                    _recordedCount > 0
                        ? CommitteePaymentSheetResult(
                            recordedCount: _recordedCount,
                            lastOutcome: _lastOutcome,
                            lastHouseLabel: _lastHouseLabel,
                          )
                        : null,
                  ),
            child: Text(_recordedCount > 0 ? l10n.cpDoneBtn : l10n.cancel),
          ),
        ],
      ),
    );
  }

  static bool hasPhotoOrRef(bool hasProof, bool hasRef) => hasProof || hasRef;

  Widget _buildHousePickerList(BillingMonth currentMonth) {
    final matches = _matchingHouses(_houseSearchCtrl.text);
    if (matches.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppSpacing.r(12)),
          border: Border.all(color: AppColors.border),
        ),
        child: Text(
          'Tidak ada rumah yang cocok dengan "${_houseSearchCtrl.text.trim()}".',
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
      );
    }

    final visible = matches.take(8).toList(growable: false);
    // A Material so each row's tap ripple shows on top of the background.
    return Material(
      color: AppColors.surfaceSubtle,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.r(12)),
        side: BorderSide(color: AppColors.border),
      ),
      child: Column(
        children: <Widget>[
          for (var i = 0; i < visible.length; i++) ...<Widget>[
            if (i > 0) Divider(height: 1, color: AppColors.border),
            _buildHousePickerRow(visible[i], currentMonth),
          ],
          if (matches.length > visible.length)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                'Menampilkan ${visible.length} dari ${matches.length} rumah. '
                'Ketik blok/nomor untuk menyaring lebih cepat.',
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHousePickerRow(House h, BillingMonth currentMonth) {
    final repo = widget.repository;
    final isOwn = repo.isCurrentUserHouse(h.id);
    final status = repo.houseStatusForMonth(h.id, currentMonth);
    final unpaidMonths = _monthOptionsFor(h).length;
    return InkWell(
      key: ValueKey<String>('committee_payment_pick_house_${h.id}'),
      onTap: _submitting ? null : () => setState(() => _selectHouse(h)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(AppSpacing.r(8)),
              ),
              child: Text(
                h.displayLabel,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    h.residentNames.isEmpty
                        ? 'Rumah ${h.displayLabel} (belum daftar app)'
                        : h.residentNames.join(', '),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${h.gang} · ${unpaidMonths > 0 ? '$unpaidMonths bln belum lunas' : 'Tidak ada tunggakan'}',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (isOwn)
              const StatusPill(
                label: 'Rumah Anda',
                tone: SemanticTone.warning,
                showIcon: false,
              )
            else
              StatusPill(
                label: switch (status) {
                  BillStatus.paid => 'Lunas',
                  BillStatus.pendingVerification => 'Menunggu',
                  BillStatus.unpaid => 'Belum',
                  BillStatus.exempt => 'Bebas',
                },
                tone: switch (status) {
                  BillStatus.paid => SemanticTone.success,
                  BillStatus.pendingVerification => SemanticTone.warning,
                  BillStatus.unpaid => SemanticTone.danger,
                  BillStatus.exempt => SemanticTone.neutral,
                },
                showIcon: false,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthTile(
    _MonthBillOption option,
    BillingMonth currentMonth,
    List<_MonthBillOption> allOptions,
  ) {
    final l10n = context.l10n;
    final checked = _selectedMonths.contains(option.month);
    final isArrears = option.month.isBefore(currentMonth);
    final subtitleParts = <String>[];
    if (option.paidAmountIdr > 0) {
      subtitleParts.add(
        '${l10n.cpAlreadyPaidLabel} ${RupiahFormatter.format(option.paidAmountIdr)}',
      );
    }
    if (option.isAutoMaterialized) {
      subtitleParts.add(l10n.cpAutoMaterializeHint);
    }

    return CheckboxListTile(
      key: ValueKey<String>(
        'committee_payment_month_${option.month.year}_${option.month.month}',
      ),
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      controlAffinity: ListTileControlAffinity.leading,
      value: checked,
      onChanged: _submitting
          ? null
          : (val) {
              setState(() {
                if (val == true) {
                  _selectedMonths.add(option.month);
                } else {
                  _selectedMonths.remove(option.month);
                }
                _syncAmountToSelection(allOptions);
                _resetOpId();
              });
            },
      title: Row(
        children: <Widget>[
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  option.month.label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (isArrears)
                  StatusPill(
                    label: l10n.cpArrearsBadge,
                    tone: SemanticTone.warning,
                    showIcon: false,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            RupiahFormatter.format(option.remainingIdr, withSpace: true),
            style: AppTypography.amount(fontSize: 14),
          ),
        ],
      ),
      subtitle: subtitleParts.isEmpty
          ? null
          : Text(
              subtitleParts.join(' · '),
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
    );
  }

  String _amountHelperText({
    required int parsedAmount,
    required int selectedTotalDue,
  }) {
    if (_selectedMonths.isEmpty) {
      return 'Pilih minimal 1 bulan tagihan terlebih dahulu.';
    }
    if (parsedAmount <= 0) {
      return 'Total ${_selectedMonths.length} bulan dipilih: '
          '${RupiahFormatter.format(selectedTotalDue, withSpace: true)}.';
    }
    if (parsedAmount < selectedTotalDue) {
      final shortfall = selectedTotalDue - parsedAmount;
      return 'Kurang bayar ${RupiahFormatter.format(shortfall, withSpace: true)} '
          '— dialokasikan dari bulan tertua.';
    }
    if (parsedAmount > selectedTotalDue) {
      final surplus = parsedAmount - selectedTotalDue;
      return 'Lebih bayar ${RupiahFormatter.format(surplus, withSpace: true)} '
          '— sisa masuk saldo kredit rumah (AB-08 bila besar).';
    }
    return 'Pas dengan total ${_selectedMonths.length} bulan '
        '(${RupiahFormatter.format(selectedTotalDue, withSpace: true)}).';
  }

  TextStyle? _amountHelperStyle({
    required int parsedAmount,
    required int selectedTotalDue,
  }) {
    if (_selectedMonths.isEmpty || parsedAmount <= 0) return null;
    if (parsedAmount < selectedTotalDue) {
      return TextStyle(
        color: AppColors.warningText,
        fontWeight: FontWeight.w600,
      );
    }
    if (parsedAmount > selectedTotalDue) {
      return TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600);
    }
    return null;
  }
}

/// Dialog for reversing a committee-recorded payment (`CI-13`).
///
/// - Within 24 hours: reverses immediately via `reverseCommitteePayment`.
/// - Past 24 hours: submits an `AB-26` second-officer approval request (or
///   surfaces a shortcut to invite a second executive officer on
///   `SECOND_OFFICER_REQUIRED`).
Future<CommitteeReversalOutcome?> showReverseCommitteePaymentDialog({
  required BuildContext context,
  required KomplekRepository repository,
  required House house,
  required PaymentSubmission payment,
  VoidCallback? onInviteSecondOfficer,
}) async {
  final reasonCtrl = TextEditingController();
  final recordedAt = payment.verifiedAtWib ?? payment.submittedAtWib;
  final isOver24h =
      repository.nowWib.difference(recordedAt) > const Duration(hours: 24);
  var submitting = false;
  String? dialogError;
  String? dialogErrorCode;

  return showDialog<CommitteeReversalOutcome>(
    context: context,
    builder: (dialogCtx) => DisposeOnUnmount(
      notifiers: <ChangeNotifier>[reasonCtrl],
      child: StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final l10n = dialogCtx.l10n;
          final channelLabel = committeePaymentChannelLabel(
            payment,
            l10n: l10n,
          );
          final cleanReason = reasonCtrl.text.trim();
          final canConfirm = !submitting && cleanReason.length >= 3;
          return AlertDialog(
            scrollable: true,
            title: AppDialogTitle(
              title: isOver24h
                  ? l10n.cpRequestReverseDialogTitle(house.displayLabel)
                  : l10n.cpReverseDialogTitle(house.displayLabel),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    StatusPill(
                      label: channelLabel,
                      tone: payment.isCommitteeTransfer
                          ? SemanticTone.neutral
                          : SemanticTone.success,
                      showIcon: false,
                    ),
                    if (isOver24h)
                      StatusPill(
                        label: l10n.cpOver24hApprovalBadge,
                        tone: SemanticTone.warning,
                        showIcon: false,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  isOver24h
                      ? 'Pencatatan ${RupiahFormatter.format(payment.totalTransferIdr, withSpace: true)} '
                            '(${payment.months.map((m) => m.shortLabel).join(', ')}) '
                            'sudah lewat 24 jam. Usulan pembatalan akan masuk ke '
                            'antrean Persetujuan Keuangan (AB-26) untuk disetujui '
                            'pengurus inti lain.'
                      : 'Nominal ${RupiahFormatter.format(payment.totalTransferIdr, withSpace: true)} '
                            '(${payment.months.map((m) => m.shortLabel).join(', ')}) '
                            'akan dibalikkan dari buku kas dan tagihan.',
                  style: const TextStyle(fontSize: 14),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey<String>('reverse_cash_reason_field'),
                  controller: reasonCtrl,
                  enabled: !submitting,
                  autofocus: true,
                  maxLines: 2,
                  inputFormatters: AppInputFormatters.note,
                  onChanged: (_) => setDialogState(() {
                    dialogError = null;
                    dialogErrorCode = null;
                  }),
                  decoration: InputDecoration(
                    labelText: l10n.voidReasonLabel,
                    helperText: 'Minimal 3 karakter untuk jejak audit.',
                  ),
                ),
                if (dialogError != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    dialogError!,
                    key: const ValueKey<String>('reverse_cash_error_text'),
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.dangerText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (dialogErrorCode == 'SECOND_OFFICER_REQUIRED') ...<Widget>[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('reverse_invite_officer_btn'),
                      onPressed: () {
                        Navigator.of(dialogCtx).pop();
                        if (onInviteSecondOfficer != null) {
                          onInviteSecondOfficer();
                        } else {
                          unawaited(
                            showInviteCommitteeSheet(context, repository),
                          );
                        }
                      },
                      icon: const Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 16,
                      ),
                      label: Text(l10n.cpInviteSecondOfficerBtn),
                    ),
                  ],
                ],
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: submitting
                    ? null
                    : () => Navigator.of(dialogCtx).pop(),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const ValueKey<String>('reverse_cash_confirm_btn'),
                onPressed: !canConfirm
                    ? null
                    : () async {
                        setDialogState(() {
                          submitting = true;
                          dialogError = null;
                          dialogErrorCode = null;
                        });
                        final res = await repository.reverseCommitteePayment(
                          paymentId: payment.id,
                          reason: cleanReason,
                        );
                        if (!dialogCtx.mounted) return;
                        if (res.isFailure) {
                          final err = res.errorOrNull!;
                          setDialogState(() {
                            submitting = false;
                            dialogError = err.message;
                            dialogErrorCode = err.code;
                          });
                          return;
                        }
                        unawaited(HapticFeedback.mediumImpact());
                        Navigator.of(dialogCtx).pop(res.valueOrNull);
                      },
                child: Text(
                  submitting
                      ? 'Memproses...'
                      : (isOver24h ? 'Ajukan pembatalan' : 'Ya, batalkan'),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Embedded section inside `P04` Detail Rumah displaying committee-recorded
/// payments (both WhatsApp bank transfer & cash), loaded via
/// `fetchPaymentsForHouse` (`CI-08`) and supporting `<24 jam` reversal,
/// `>24 jam` `AB-26` approval requests, and `SELF_HOUSE` guards (`CI-13`).
class HouseCommitteePaymentsSection extends StatefulWidget {
  const HouseCommitteePaymentsSection({
    super.key,
    required this.repository,
    required this.house,
    required this.hostContext,
    required this.sheetContext,
    this.onShowMessage,
  });

  final KomplekRepository repository;
  final House house;
  final BuildContext hostContext;
  final BuildContext sheetContext;
  final void Function(String msg, {bool isError})? onShowMessage;

  @override
  State<HouseCommitteePaymentsSection> createState() =>
      _HouseCommitteePaymentsSectionState();
}

class _HouseCommitteePaymentsSectionState
    extends State<HouseCommitteePaymentsSection> {
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadHousePayments());
  }

  Future<void> _loadHousePayments() async {
    if (_loading) return;
    setState(() => _loading = true);
    await widget.repository.fetchPaymentsForHouse(widget.house.id);
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final nowWib = repo.nowWib;
        final isOwnHouse = repo.isCurrentUserHouse(widget.house.id);
        final isAuditor = repo.currentUser.isReadOnlyCommittee;
        final isOfflineCloud = !repo.isDemoMode && !repo.syncQueue.isOnline;
        final canAct = !isOwnHouse && !isAuditor && !isOfflineCloud;

        final committeePayments =
            repo.payments.where((p) {
                if (p.houseId != widget.house.id) return false;
                if (p.status == PaymentStatus.reversed ||
                    p.status == PaymentStatus.rejected) {
                  return false;
                }
                return isCommitteeRecordedPayment(p);
              }).toList()
              ..sort((a, b) => b.submittedAtWib.compareTo(a.submittedAtWib));

        final within24h = <PaymentSubmission>[];
        final over24h = <PaymentSubmission>[];
        for (final p in committeePayments) {
          final recordedAt = p.verifiedAtWib ?? p.submittedAtWib;
          if (nowWib.difference(recordedAt) <= const Duration(hours: 24)) {
            within24h.add(p);
          } else {
            over24h.add(p);
          }
        }

        if (_loading && committeePayments.isEmpty) {
          return const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(minHeight: 2),
          );
        }
        if (within24h.isEmpty && over24h.isEmpty) {
          return const SizedBox.shrink();
        }

        final l10n = context.l10n;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (within24h.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                l10n.cpRecent24hTitle,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              for (final p in within24h)
                _buildPaymentRow(
                  context: context,
                  payment: p,
                  isOver24h: false,
                  canAct: canAct,
                ),
            ],
            if (over24h.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                l10n.cpOlderOver24hTitle,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              for (final p in over24h.take(5))
                _buildPaymentRow(
                  context: context,
                  payment: p,
                  isOver24h: true,
                  canAct: canAct,
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildPaymentRow({
    required BuildContext context,
    required PaymentSubmission payment,
    required bool isOver24h,
    required bool canAct,
  }) {
    final l10n = context.l10n;
    final channelLabel = committeePaymentChannelLabel(payment, l10n: l10n);
    final monthsText = payment.months.map((m) => m.shortLabel).join(', ');
    final recorder = payment.verifiedByName ?? payment.submittedByName;
    final hasProof =
        (payment.proofImageBytes != null &&
            payment.proofImageBytes!.isNotEmpty) ||
        (payment.proofStoragePath?.trim().isNotEmpty ?? false);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppSpacing.r(12)),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  RupiahFormatter.format(
                    payment.totalTransferIdr,
                    withSpace: true,
                  ),
                  style: AppTypography.amount(fontSize: 14.5),
                ),
              ),
              StatusPill(
                label: channelLabel,
                tone: payment.isCommitteeTransfer
                    ? SemanticTone.neutral
                    : SemanticTone.success,
                showIcon: false,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '$monthsText · ${l10n.cpRecordedByLabel(recorder)}',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          if (payment.bankReference != null &&
              payment.bankReference!.trim().isNotEmpty)
            Text(
              l10n.cpBankRefPrefix(payment.bankReference!),
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          if (payment.senderName != null &&
              payment.senderName!.trim().isNotEmpty)
            Text(
              l10n.cpSenderPrefix(payment.senderName!),
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              if (hasProof)
                OutlinedButton.icon(
                  key: ValueKey<String>('committee_view_proof_${payment.id}'),
                  onPressed: () => showPaymentProof(
                    context,
                    payment,
                    (bytes) => <PhotoGalleryItem>[
                      PhotoGalleryItem(
                        title:
                            'Bukti $channelLabel · Rumah ${widget.house.displayLabel}',
                        subtitle:
                            '${RupiahFormatter.format(payment.totalTransferIdr)} · $monthsText',
                        metaLine: l10n.cpRecordedByLabel(recorder),
                        imageBytes: bytes,
                        badgeLabel: channelLabel,
                        accentIcon: Icons.receipt_long_rounded,
                      ),
                    ],
                  ),
                  icon: const Icon(Icons.photo_outlined, size: 16),
                  label: Text(l10n.cpViewTransferProofBtn),
                ),
              TextButton(
                key: ValueKey<String>(
                  isOver24h
                      ? 'request_reverse_btn_${payment.id}'
                      : 'reverse_cash_btn_${payment.id}',
                ),
                onPressed: !canAct
                    ? null
                    : () async {
                        final outcome = await showReverseCommitteePaymentDialog(
                          context: widget.sheetContext,
                          repository: widget.repository,
                          house: widget.house,
                          payment: payment,
                          onInviteSecondOfficer: () {
                            if (widget.sheetContext.mounted) {
                              Navigator.of(widget.sheetContext).pop();
                            }
                            if (widget.hostContext.mounted) {
                              unawaited(
                                showInviteCommitteeSheet(
                                  widget.hostContext,
                                  widget.repository,
                                ),
                              );
                            }
                          },
                        );
                        if (outcome == null) return;
                        if (widget.sheetContext.mounted &&
                            !outcome.pendingApproval) {
                          Navigator.of(widget.sheetContext).pop();
                        }
                        widget.onShowMessage?.call(
                          outcome.pendingApproval
                              ? 'Usulan pembatalan Rumah ${widget.house.displayLabel} '
                                    'dikirim ke Persetujuan Keuangan (AB-26).'
                              : 'Pencatatan pembayaran Rumah ${widget.house.displayLabel} '
                                    'dibatalkan.',
                        );
                      },
                child: Text(
                  isOver24h
                      ? l10n.cpRequestReverseOver24hAction
                      : l10n.cpReverseAction,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

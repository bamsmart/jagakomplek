import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Shared state for the single Bayar iuran page (`PayDuesView`).
class PaymentDraftController extends ChangeNotifier {
  PaymentDraftController({
    List<BillingMonth>? initialMonths,
    String? initialBankAccountId,
    int? initialTransferIdr,
  }) : selectedMonths =
           initialMonths ??
           <BillingMonth>[BillingMonth.fromDateTime(DateTime.now())],
       selectedBankAccountId = initialBankAccountId ?? '',
       totalTransferIdr = initialTransferIdr ?? 0;

  /// Builds an initial payment draft from the repository's live clock,
  /// active household bills, and first configured bank account (P1.4).
  factory PaymentDraftController.forRepository(KomplekRepository repository) {
    final currentMonth = BillingMonth.fromWib(repository.nowWib);
    final house = repository.currentHouse;
    final openBills = repository.bills
        .where((b) => b.houseId == house.id && b.month == currentMonth)
        .fold<int>(0, (sum, b) => sum + b.remainingIdr);
    final bankId = repository.bankAccounts.isNotEmpty
        ? repository.bankAccounts.first.id
        : '';
    return PaymentDraftController(
      initialMonths: <BillingMonth>[currentMonth],
      initialBankAccountId: bankId,
      initialTransferIdr: openBills > 0 ? openBills + house.uniqueCode : 0,
    );
  }

  List<BillingMonth> selectedMonths;
  String selectedBankAccountId;
  int totalTransferIdr;

  // ---- In-progress proof on the single Bayar iuran page -------------------
  // Kept here (not in the page state) so leaving the page by Back and coming
  // back never loses an attached receipt or the typed amount.

  /// Month chip picked on Bayar iuran (oldest unpaid months first).
  int monthCount = 1;

  /// Demo-only "proof attached" switch; `null` until the page first opens.
  bool? demoProofAttached;
  Uint8List? proofBytes;
  ImageSignatures? proofSignatures;
  String? proofFilePath;
  String? ocrRawText;
  final List<ReceiptProofItem> batchReceipts = <ReceiptProofItem>[];
  String amountText = '';
  bool amountEdited = false;
  String noteText = '';

  /// Clears the attached proof and typed fields after a successful submit.
  void resetProof() {
    demoProofAttached = null;
    proofBytes = null;
    proofSignatures = null;
    proofFilePath = null;
    ocrRawText = null;
    batchReceipts.clear();
    amountText = '';
    amountEdited = false;
    noteText = '';
    monthCount = 1;
  }

  void updateDraft({
    required List<BillingMonth> months,
    required String bankAccountId,
    required int transferIdr,
  }) {
    selectedMonths = List<BillingMonth>.from(months)..sort();
    selectedBankAccountId = bankAccountId;
    totalTransferIdr = transferIdr;
    notifyListeners();
  }
}

/// Plate icon for a fee line, picked from its name.
IconData _feeIcon(String label) {
  final l = label.toLowerCase();
  if (l.contains('aman') || l.contains('satpam')) return Icons.shield_outlined;
  if (l.contains('bersih') || l.contains('sampah')) {
    return Icons.cleaning_services_outlined;
  }
  if (l.contains('air')) return Icons.water_drop_outlined;
  if (l.contains('listrik') || l.contains('lampu')) return Icons.bolt_outlined;
  return Icons.receipt_long_outlined;
}

/// Tagihan.dc.html: Year switcher (2026/2027), 4x3 month grid (color + icon + text),
/// itemized fee breakdown, and digital receipt download modal.
class BillsCalendarView extends StatefulWidget {
  const BillsCalendarView({
    super.key,
    required this.repository,
    required this.nav,
    required this.draft,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;
  final PaymentDraftController draft;

  @override
  State<BillsCalendarView> createState() => _BillsCalendarViewState();
}

class _BillsCalendarViewState extends State<BillsCalendarView> {
  late int _baseYear;
  late int _selectedYear;
  late BillingMonth _selectedMonth;

  @override
  void initState() {
    super.initState();
    final current = BillingMonth.fromWib(widget.repository.nowWib);
    _baseYear = current.year;
    _selectedYear = current.year;
    _selectedMonth = current;
  }

  @override
  Widget build(BuildContext context) {
    final house = widget.repository.currentHouse;
    final bills = widget.repository.bills
        .where((b) => b.houseId == house.id && b.month == _selectedMonth)
        .toList();
    final monthStatus = widget.repository.houseStatusForMonth(
      house.id,
      _selectedMonth,
    );
    final totalRemaining = bills.fold<int>(0, (s, b) => s + b.remainingIdr);
    final yearStatuses = <BillingMonth, BillStatus>{
      for (var i = 1; i <= 12; i++)
        BillingMonth(_selectedYear, i): widget.repository.houseStatusForMonth(
          house.id,
          BillingMonth(_selectedYear, i),
        ),
    };
    final paidCount = yearStatuses.values
        .where((s) => s == BillStatus.paid)
        .length;
    final openMonths =
        yearStatuses.entries
            .where((e) => e.value == BillStatus.unpaid)
            .map((e) => e.key)
            .toList()
          ..sort();
    final openTotal = widget.repository.bills
        .where((b) => b.houseId == house.id && openMonths.contains(b.month))
        .fold<int>(0, (s, b) => s + b.remainingIdr);

    final l10n = context.l10n;
    return WargaShell(
      nav: widget.nav,
      title: l10n.billsHouseTitle,
      titleBadge: house.displayLabel,
      bottomAction: monthStatus != BillStatus.paid && totalRemaining > 0
          ? AppPrimaryButton(
              key: const ValueKey<String>('tagihan_bayar_btn'),
              label:
                  '${l10n.payNow} (${RupiahFormatter.format(totalRemaining)})',
              trailingIcon: Icons.arrow_forward_rounded,
              backgroundColor: AppColors.accent,
              foregroundColor: AppColors.accentInk,
              onPressed: () {
                final subtotal = totalRemaining;
                final transfer = widget.repository.billingEngine
                    .computeUniqueTransferAmount(
                      subtotalIdr: subtotal,
                      house: house,
                    );
                widget.draft.updateDraft(
                  months: <BillingMonth>[_selectedMonth],
                  bankAccountId: widget.draft.selectedBankAccountId,
                  transferIdr: transfer,
                );
                widget.nav.push(AppRoute.wargaBayar);
              },
            )
          : null,
      actions: <Widget>[
        AppPillButton(
          key: const ValueKey<String>('tagihan_riwayat_btn'),
          onPressed: () => widget.nav.push(AppRoute.wargaRiwayatBayar),
          icon: Icons.history,
          label: l10n.historyBtn,
        ),
      ],
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppDarkHero(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: HeroOverline('Ringkasan iuran $_selectedYear'),
                      ),
                      if (openMonths.isNotEmpty)
                        StatusPill(
                          label: '${openMonths.length} belum',
                          tone: SemanticTone.danger,
                          icon: Icons.error,
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$paidCount dari 12 bulan lunas',
                    style: AppTypography.title(
                      24,
                      color: Colors.white,
                      weight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  AppProgressBar(value: paidCount / 12),
                  const SizedBox(height: 12),
                  Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textOnDarkMuted,
                      ),
                      children: openMonths.isEmpty
                          ? <InlineSpan>[
                              TextSpan(
                                text: paidCount == 0
                                    ? 'Belum ada tagihan terbit tahun ini.'
                                    : 'Semua tagihan yang terbit sudah lunas.',
                              ),
                            ]
                          : <InlineSpan>[
                              const TextSpan(text: 'Sisa tagihan aktif: '),
                              TextSpan(
                                text: RupiahFormatter.format(openTotal),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.amountOnDark,
                                ),
                              ),
                              TextSpan(
                                text: openMonths.length == 1
                                    ? ' (${openMonths.first.label})'
                                    : ' (${openMonths.length} bulan)',
                              ),
                            ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            AppSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      ChoiceChip(
                        label: Text('$_baseYear'),
                        selected: _selectedYear == _baseYear,
                        onSelected: (_) {
                          final nowMonth = BillingMonth.fromWib(
                            widget.repository.nowWib,
                          );
                          setState(() {
                            _selectedYear = _baseYear;
                            _selectedMonth = nowMonth.year == _baseYear
                                ? nowMonth
                                : BillingMonth(_baseYear, 12);
                          });
                        },
                      ),
                      ChoiceChip(
                        label: Text('${_baseYear + 1}'),
                        selected: _selectedYear == _baseYear + 1,
                        onSelected: (_) {
                          setState(() {
                            _selectedYear = _baseYear + 1;
                            _selectedMonth = BillingMonth(_baseYear + 1, 1);
                          });
                        },
                      ),
                      if (house.creditBalanceIdr > 0)
                        StatusPill(
                          label:
                              'Titipan ${RupiahFormatter.format(house.creditBalanceIdr)}',
                          tone: SemanticTone.success,
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(left: 4, top: 10),
                          child: Text(
                            'Ketuk bulan untuk detail',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: 12,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                      // Tinggi tetap agar teks 14 px (P2.3) muat di HP 360 dp.
                      mainAxisExtent: 100,
                    ),
                    itemBuilder: (context, index) {
                      final m = BillingMonth(_selectedYear, index + 1);
                      final status = yearStatuses[m]!;
                      final isSelected = m == _selectedMonth;

                      final (
                        Color bg,
                        Color fg,
                        IconData icon,
                        String shortText,
                      ) = switch (status) {
                        BillStatus.paid => (
                          AppColors.successBg,
                          AppColors.successText,
                          Icons.check_circle,
                          'Lunas',
                        ),
                        BillStatus.pendingVerification => (
                          AppColors.warningBg,
                          AppColors.warningText,
                          Icons.schedule,
                          'Tunggu',
                        ),
                        BillStatus.unpaid => (
                          AppColors.dangerBg,
                          AppColors.dangerText,
                          Icons.cancel,
                          'Belum',
                        ),
                        BillStatus.exempt => (
                          AppColors.surfaceSubtle,
                          AppColors.textSecondary,
                          Icons.remove_circle_outline,
                          '—',
                        ),
                      };

                      return AppPressable(
                        key: ValueKey<String>('calendar_month_${m.isoMonth}'),
                        onTap: () => setState(() => _selectedMonth = m),
                        borderRadius: BorderRadius.circular(AppSpacing.r(14)),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(
                              AppSpacing.r(14),
                            ),
                            border: Border.all(
                              color: isSelected
                                  ? AppColors.darkInk
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Text(
                                m.shortName,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: fg,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Icon(icon, size: 16, color: fg),
                              const SizedBox(height: 2),
                              Text(
                                shortText,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: fg,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            AppSurfaceCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Rincian ${_selectedMonth.label}',
                          style: AppTypography.title(
                            17,
                            weight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(
                        label: switch (monthStatus) {
                          BillStatus.paid => 'Lunas',
                          BillStatus.pendingVerification => 'Menunggu',
                          BillStatus.unpaid => 'Belum bayar',
                          BillStatus.exempt => 'Belum terbit',
                        },
                        tone: switch (monthStatus) {
                          BillStatus.paid => SemanticTone.success,
                          BillStatus.pendingVerification =>
                            SemanticTone.warning,
                          BillStatus.unpaid => SemanticTone.danger,
                          BillStatus.exempt => SemanticTone.neutral,
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (bills.isEmpty)
                    Text(
                      'Belum ada tagihan diterbitkan untuk bulan ini.',
                      style: TextStyle(color: AppColors.textSecondary),
                    )
                  else ...<Widget>[
                    for (final item in bills)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: <Widget>[
                            AppTintedIcon(
                              icon: _feeIcon(item.label),
                              size: 32,
                              iconSize: 16,
                              borderRadius: 999,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    item.label,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  if (item.installmentNote != null)
                                    Text(
                                      item.installmentNote!,
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Text(
                              RupiahFormatter.format(item.amountIdr),
                              style: AppTypography.amount(fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 20),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            monthStatus == BillStatus.paid
                                ? 'Total dibayar'
                                : 'Total tagihan',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          RupiahFormatter.format(
                            bills.fold<int>(0, (s, b) => s + b.amountIdr),
                          ),
                          style: AppTypography.displayAmount(
                            fontSize: 18,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (monthStatus == BillStatus.paid)
                    AppSecondaryButton(
                      label: l10n.viewDigitalReceiptBtn,
                      icon: Icons.receipt_outlined,
                      onPressed: () {
                        showAppModalBottomSheet<void>(
                          context: context,
                          builder: (_) => _ReceiptSheet(
                            house: house,
                            month: _selectedMonth,
                            totalPaidIdr: bills.fold<int>(
                              0,
                              (s, b) => s + b.amountIdr,
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptSheet extends StatelessWidget {
  const _ReceiptSheet({
    required this.house,
    required this.month,
    required this.totalPaidIdr,
  });

  final House house;
  final BillingMonth month;
  final int totalPaidIdr;

  @override
  Widget build(BuildContext context) {
    final code =
        'KWT-${month.year}${month.month.toString().padLeft(2, '0')}-${house.displayLabel}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: StatusPill(
              label: context.l10n.officialReceiptBadge,
              tone: SemanticTone.success,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Rumah ${house.displayLabel} · ${month.label}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppSpacing.r(14)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Nomor kuitansi: $code',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTypography.tabular,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Total diterima: ${RupiahFormatter.format(totalPaidIdr)}',
                  style: AppTypography.amount(fontSize: 14),
                ),
                const SizedBox(height: 4),
                Text(
                  'Diverifikasi oleh: Rina Wulandari (Bendahara)',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppPrimaryButton(
            label: context.l10n.close,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// Bayar.dc.html + W07-Upload-bukti merged into ONE page (bayar_iuran.html):
/// month chips (oldest unpaid first), destination bank, exact unique nominal
/// with 1-tap copy, transfer proof (gallery / camera / many receipts with
/// OCR), transferred amount, note, and a sticky "Kirim bukti bayar" button.
///
/// The submit button is enabled only when a proof is attached AND the
/// transferred amount is at least the billed subtotal (the house unique code
/// is optional: without it the treasurer matches the mutation manually).
class PayDuesView extends StatefulWidget {
  const PayDuesView({
    super.key,
    required this.repository,
    required this.nav,
    required this.draft,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;
  final PaymentDraftController draft;

  @override
  State<PayDuesView> createState() => _PayDuesViewState();
}

/// Legacy `/warga/upload-bukti` route: now the same single payment page, so
/// old links and notifications never land on a half-filled second step.
class UploadProofView extends StatelessWidget {
  const UploadProofView({
    super.key,
    required this.repository,
    required this.nav,
    required this.draft,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;
  final PaymentDraftController draft;

  @override
  Widget build(BuildContext context) =>
      PayDuesView(repository: repository, nav: nav, draft: draft);
}

/// Bills, nominal and minimum for the currently selected month count.
typedef _PayQuote = ({
  List<BillingMonth> months,
  int subtotalIdr,
  int minTransferIdr,
  int exactTransferIdr,
});

class _PayDuesViewState extends State<PayDuesView> {
  static const List<int> _monthOptions = <int>[1, 3, 6, 12];

  late final TextEditingController _amountController;
  late final TextEditingController _noteController;

  bool _isScanning = false;
  bool _isSubmitting = false;
  int _batchReceiptCounter = 0;
  String? _mediaError;
  final Map<String, TextEditingController> _batchAmountControllers =
      <String, TextEditingController>{};

  PaymentDraftController get _draft => widget.draft;

  @override
  void initState() {
    super.initState();
    // Demo-only shortcut: the pilot demo can submit without a real photo.
    // In production a real photo (camera/gallery) is always required.
    _draft.demoProofAttached ??= widget.repository.isDemoMode;
    _amountController = TextEditingController(text: _draft.amountText);
    _noteController = TextEditingController(text: _draft.noteText);
    for (final r in _draft.batchReceipts) {
      _batchAmountControllers[r.id] = TextEditingController(
        text: r.userAmountIdr > 0
            ? RupiahFormatter.formatDigits(r.userAmountIdr)
            : '',
      );
    }
    _autofillAmount();
  }

  @override
  void dispose() {
    // Keep what the resident typed so Back -> Bayar again restores it.
    _draft.amountText = _amountController.text;
    _draft.noteText = _noteController.text;
    _amountController.dispose();
    _noteController.dispose();
    for (final ctrl in _batchAmountControllers.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Bills & nominal
  // ---------------------------------------------------------------------------

  /// Only bills still `unpaid`: months already waiting for verification are
  /// skipped so a second visit never re-bills (and gets rejected for) them.
  List<BillingMonth> _unpaidMonths() {
    final house = widget.repository.currentHouse;
    return widget.repository.bills
        .where((b) => b.houseId == house.id && b.status == BillStatus.unpaid)
        .map((b) => b.month)
        .toSet()
        .toList()
      ..sort();
  }

  List<BillingMonth> _pendingMonths() {
    final house = widget.repository.currentHouse;
    return widget.repository.bills
        .where(
          (b) =>
              b.houseId == house.id &&
              b.status == BillStatus.pendingVerification,
        )
        .map((b) => b.month)
        .toSet()
        .toList()
      ..sort();
  }

  _PayQuote _quote() {
    final repo = widget.repository;
    final house = repo.currentHouse;
    final unpaid = _unpaidMonths();
    final count = _draft.monthCount.clamp(
      1,
      unpaid.isEmpty ? 1 : unpaid.length,
    );
    final months = unpaid.take(count).toList();
    final subtotal = repo.bills
        .where(
          (b) =>
              b.houseId == house.id &&
              months.contains(b.month) &&
              b.status == BillStatus.unpaid,
        )
        .fold<int>(0, (s, b) => s + b.remainingIdr);
    final netDue = (subtotal - house.creditBalanceIdr).clamp(0, subtotal);
    final exact = repo.billingEngine.computeUniqueTransferAmount(
      subtotalIdr: subtotal,
      house: house,
    );
    return (
      months: months,
      subtotalIdr: subtotal,
      minTransferIdr: netDue,
      exactTransferIdr: exact,
    );
  }

  // ---------------------------------------------------------------------------
  // Proof
  // ---------------------------------------------------------------------------

  bool get _hasRealPhoto => _draft.proofBytes != null;
  bool get _isBatch => _draft.batchReceipts.isNotEmpty;
  bool get _hasProof =>
      _isBatch ||
      _hasRealPhoto ||
      (widget.repository.isDemoMode && (_draft.demoProofAttached ?? false));

  String _effectiveOcrText(int exactTransferIdr) => _hasRealPhoto
      ? (_draft.ocrRawText ?? '')
      : 'Transfer Berhasil\nRp ${RupiahFormatter.formatDigits(exactTransferIdr)}\n${WibDateTime.formatDayMonthYear(widget.repository.nowWib)}\nRef: 4482910';

  /// Fills "Jumlah yang ditransfer" from OCR until the resident edits it.
  void _autofillAmount() {
    if (_draft.amountEdited || _isBatch || !_hasProof) return;
    final exact = _quote().exactTransferIdr;
    final ocrAmount = BankOcrNormalizer.parse(
      _effectiveOcrText(exact),
    ).amountIdr;
    if (ocrAmount == null) return;
    _amountController.text = RupiahFormatter.formatDigits(ocrAmount);
  }

  Set<String> _historicalProofHashes() => <String>{
    for (final p in widget.repository.payments) ...<String>[
      if (p.proofSha256 != null) p.proofSha256!,
      for (final r in p.receiptItems) r.sha256,
    ],
  };

  void _clearSinglePhoto() {
    _draft.proofBytes = null;
    _draft.proofSignatures = null;
    _draft.proofFilePath = null;
    _draft.ocrRawText = null;
  }

  void _clearBatch() {
    for (final ctrl in _batchAmountControllers.values) {
      ctrl.dispose();
    }
    _batchAmountControllers.clear();
    _draft.batchReceipts.clear();
  }

  Future<void> _acquireProof({required bool fromCamera}) async {
    if (_isScanning) return;
    setState(() {
      _isScanning = true;
      _mediaError = null;
    });
    try {
      final media = widget.repository.mediaOcrService;
      final result = fromCamera
          ? await media.capturePhoto(runOcr: true)
          : await media.pickImageFromGallery(runOcr: true);
      if (!mounted) return;
      if (result == null) {
        setState(() => _isScanning = false);
        return;
      }
      final signatures = await ImageHasher.computeSignatures(result.bytes);
      if (!mounted) return;
      setState(() {
        // Single-receipt mode replaces any batch so both modes never mix.
        _clearBatch();
        _draft.proofBytes = result.bytes;
        _draft.proofSignatures = signatures;
        _draft.proofFilePath = result.filePath;
        _draft.ocrRawText = result.ocrRawText ?? '';
        _draft.demoProofAttached = true;
        _isScanning = false;
        _autofillAmount();
      });
    } on MediaOcrException catch (e) {
      if (!mounted) return;
      setState(() {
        _isScanning = false;
        _mediaError = e.message;
      });
    }
  }

  Future<void> _acquireMultipleProofs() async {
    if (_isScanning) return;
    setState(() {
      _isScanning = true;
      _mediaError = null;
    });
    try {
      final results = await widget.repository.mediaOcrService
          .pickMultipleImagesFromGallery();
      if (!mounted) return;
      if (results.isEmpty) {
        setState(() => _isScanning = false);
        return;
      }
      final batch = _draft.batchReceipts;
      final existingHashes = <String>{for (final r in batch) r.sha256};
      var duplicatesSkipped = 0;
      for (final res in results) {
        if (batch.length >= 10) break;
        final sha = (await ImageHasher.computeSignatures(res.bytes)).sha256;
        if (!mounted) return;
        if (!existingHashes.add(sha)) {
          duplicatesSkipped++;
          continue;
        }
        final parsed = BankOcrNormalizer.parse(res.ocrRawText ?? '');
        final id =
            'rcpt_${DateTime.now().microsecondsSinceEpoch}_${++_batchReceiptCounter}';
        final ocrAmount = parsed.amountIdr;
        batch.add(
          ReceiptProofItem(
            id: id,
            imageBytes: res.bytes,
            sha256: sha,
            ocrAmountIdr: ocrAmount,
            userAmountIdr: ocrAmount ?? 0,
            ocrDateText: parsed.dateText,
            bankReference: parsed.referenceNumber,
            ocrStatusLabel: _ocrStatusLabel(parsed.status, realPhoto: true),
          ),
        );
        _batchAmountControllers[id] = TextEditingController(
          text: ocrAmount != null
              ? RupiahFormatter.formatDigits(ocrAmount)
              : '',
        );
      }
      setState(() {
        if (batch.isNotEmpty) _clearSinglePhoto();
        _isScanning = false;
        if (duplicatesSkipped > 0) {
          _mediaError = '$duplicatesSkipped foto duplikat dilewati otomatis.';
        }
      });
    } on MediaOcrException catch (e) {
      if (!mounted) return;
      setState(() {
        _isScanning = false;
        _mediaError = e.message;
      });
    }
  }

  void _removeBatchReceipt(String id) {
    setState(() {
      _draft.batchReceipts.removeWhere((r) => r.id == id);
      _batchAmountControllers.remove(id)?.dispose();
    });
  }

  void _updateBatchAmount(String id, String text) {
    final batch = _draft.batchReceipts;
    final idx = batch.indexWhere((r) => r.id == id);
    if (idx < 0) return;
    setState(() {
      batch[idx] = batch[idx].copyWith(
        userAmountIdr: RupiahFormatter.parseDigits(text),
      );
    });
  }

  Future<void> _rescanOcr() async {
    final bytes = _draft.proofBytes;
    if (_isScanning || bytes == null) return;
    setState(() {
      _isScanning = true;
      _mediaError = null;
    });
    try {
      final text = await widget.repository.mediaOcrService.recognizeText(
        imageBytes: bytes,
        filePath: _draft.proofFilePath,
      );
      if (!mounted) return;
      setState(() {
        _draft.ocrRawText = text;
        _isScanning = false;
        _autofillAmount();
      });
    } on MediaOcrException catch (e) {
      if (!mounted) return;
      setState(() {
        _isScanning = false;
        _mediaError = e.message;
      });
    }
  }

  static String _ocrStatusLabel(
    OcrTransferStatus status, {
    required bool realPhoto,
  }) => switch (status) {
    OcrTransferStatus.succeeded => 'Berhasil',
    OcrTransferStatus.inProgress => 'Dalam proses',
    OcrTransferStatus.failed => 'Gagal',
    OcrTransferStatus.unknown => realPhoto ? 'Perlu cek manual' : 'Berhasil',
  };

  // ---------------------------------------------------------------------------
  // Submit
  // ---------------------------------------------------------------------------

  Future<void> _submit({
    required _PayQuote quote,
    required String bankAccountId,
    required int transferredIdr,
    required String ocrText,
  }) async {
    if (_isSubmitting) return;
    // Typo guard: 2x the bill or more usually means an extra digit.
    if (quote.exactTransferIdr > 0 &&
        transferredIdr >= quote.exactTransferIdr * 2) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: AppColors.warningText),
          title: Text(
            'Jumlah transfer jauh di atas tagihan',
            style: AppTypography.title(18, weight: FontWeight.w700),
          ),
          content: Text(
            'Anda mengisi ${RupiahFormatter.format(transferredIdr)}, sedangkan tagihan ${RupiahFormatter.format(quote.exactTransferIdr)}. '
            'Kalau benar, kelebihannya masuk saldo titipan rumah setelah diverifikasi bendahara.',
          ),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('pay_overpay_fix_btn'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Perbaiki jumlah'),
            ),
            FilledButton(
              key: const ValueKey<String>('pay_overpay_confirm_btn'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Ya, benar'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    setState(() => _isSubmitting = true);
    final repo = widget.repository;
    final house = repo.currentHouse;
    final note = _noteController.text.trim();
    final res = _isBatch
        ? repo.submitBatchPayment(
            house: house,
            bankAccountId: bankAccountId,
            receipts: List<ReceiptProofItem>.from(_draft.batchReceipts),
            selectedMonths: quote.months,
            note: note,
          )
        : repo.submitPayment(
            house: house,
            selectedMonths: quote.months,
            bankAccountId: bankAccountId,
            totalTransferIdr: transferredIdr,
            rawOcrText: ocrText,
            proofImageBytes:
                _draft.proofBytes ??
                Uint8List.fromList(
                  utf8.encode(
                    '${house.id}-$transferredIdr-${DateTime.now().microsecondsSinceEpoch}',
                  ),
                ),
            proofSignatures: _draft.proofBytes != null
                ? _draft.proofSignatures
                : null,
            baseAmountIdr: transferredIdr >= quote.exactTransferIdr
                ? transferredIdr - house.uniqueCode
                : transferredIdr,
            note: note,
          );
    if (!mounted) return;
    if (res.isSuccess) {
      final queuedOffline = !repo.syncQueue.isOnline;
      _draft.updateDraft(
        months: quote.months,
        bankAccountId: bankAccountId,
        transferIdr: transferredIdr,
      );
      _draft.resetProof();
      _amountController.clear();
      _noteController.clear();
      _clearBatch();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            queuedOffline
                ? 'Bukti tersimpan di HP dan akan dikirim otomatis saat online.'
                : 'Bukti terkirim! Status tagihan menunggu verifikasi.',
          ),
        ),
      );
      widget.nav.go(AppRoute.wargaHome);
    } else {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.errorOrNull!.message)));
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final house = repo.currentHouse;
    final l10n = context.l10n;

    final accounts = repo.bankAccounts
        .where((a) => !a.isCashRegister && a.isActive)
        .toList();
    if (accounts.isEmpty) {
      // New complex without a transfer account yet (readiness card item).
      return _infoPage(
        l10n.payDuesTitle,
        const ValueKey<String>('pay_no_account_card'),
        'Rekening tujuan transfer belum diisi pengurus. Sementara ini iuran dibayar tunai ke pengurus dan dicatat di aplikasi.',
      );
    }

    final unpaid = _unpaidMonths();
    final pending = _pendingMonths();
    final pendingNote = pending.isEmpty
        ? null
        : '${pending.map((m) => m.shortLabel).join(', ')} sedang diverifikasi bendahara.';
    if (unpaid.isEmpty) {
      return _infoPage(
        l10n.payDuesTitle,
        const ValueKey<String>('pay_nothing_due_card'),
        pendingNote == null
            ? 'Tidak ada tagihan yang perlu dibayar saat ini.'
            : 'Tidak ada tagihan lain yang perlu dibayar. $pendingNote',
      );
    }

    final quote = _quote();
    if (quote.minTransferIdr <= 0) {
      return _infoPage(
        l10n.payDuesTitle,
        const ValueKey<String>('pay_covered_by_credit_card'),
        'Tagihan ${quote.months.map((m) => m.shortLabel).join(', ')} sudah tertutup saldo titipan rumah (${RupiahFormatter.format(house.creditBalanceIdr)}). Tidak perlu transfer.',
      );
    }

    final selectedAcc = accounts.firstWhere(
      (a) => a.id == _draft.selectedBankAccountId,
      orElse: () => accounts.first,
    );

    // ---- Proof & amount evaluation -------------------------------------
    final hasProof = _hasProof;
    final ocrText = _effectiveOcrText(quote.exactTransferIdr);
    final parsed = BankOcrNormalizer.parse(ocrText);
    final transferred = _isBatch
        ? _draft.batchReceipts.fold<int>(0, (s, r) => s + r.userAmountIdr)
        : RupiahFormatter.parseDigits(_amountController.text);
    final amountOk = transferred >= quote.minTransferIdr;
    final ocrFailed =
        hasProof &&
        (_isBatch
            ? _draft.batchReceipts.any((r) => r.ocrStatusLabel == 'Gagal')
            : parsed.status == OcrTransferStatus.failed);
    final ocrInProgress =
        hasProof &&
        (_isBatch
            ? _draft.batchReceipts.any(
                (r) => r.ocrStatusLabel == 'Dalam proses',
              )
            : parsed.status == OcrTransferStatus.inProgress);
    final batchMissingAmount =
        _isBatch && _draft.batchReceipts.any((r) => r.userAmountIdr <= 0);
    final valid = hasProof && amountOk && !ocrFailed && !batchMissingAmount;
    final canSubmit = valid && !_isScanning && !_isSubmitting;

    final minLabel = RupiahFormatter.format(quote.minTransferIdr);
    String? blockingHint;
    if (!hasProof && !amountOk) {
      blockingHint =
          'Lampirkan bukti transfer dan isi jumlah minimal $minLabel.';
    } else if (!hasProof) {
      blockingHint =
          'Lampirkan bukti transfer (Galeri atau Kamera) terlebih dahulu.';
    } else if (ocrFailed) {
      blockingHint =
          'Struk menunjukkan transfer GAGAL. Lampirkan bukti transfer yang berhasil.';
    } else if (batchMissingAmount) {
      blockingHint = 'Isi nominal di setiap struk terlebih dahulu.';
    } else if (!amountOk) {
      blockingHint = _isBatch
          ? 'Total semua struk minimal $minLabel sesuai total tagihan.'
          : 'Jumlah transfer minimal $minLabel sesuai total tagihan. Transfer lebih dari sekali? Pakai "Banyak".';
    }

    final warnings = <String>[];
    if (valid) {
      final reused = _historicalProofHashes();
      final proofHashes = <String>[
        if (_draft.proofSignatures != null) _draft.proofSignatures!.sha256,
        for (final r in _draft.batchReceipts) r.sha256,
      ];
      if (proofHashes.any(reused.contains)) {
        warnings.add(
          'Foto bukti ini pernah dikirim sebelumnya. Pastikan bukan struk lama; bendahara akan memeriksanya.',
        );
      }
      if (ocrInProgress) {
        warnings.add(
          'Struk berstatus "Dalam proses". Pastikan transfer sudah berhasil sebelum mengirim.',
        );
      }
      if (!_isBatch &&
          _hasRealPhoto &&
          parsed.amountIdr != null &&
          parsed.amountIdr != transferred) {
        warnings.add(
          'Nominal di struk (${RupiahFormatter.format(parsed.amountIdr!)}) berbeda dengan yang Anda isi. Bendahara akan mencocokkan manual.',
        );
      }
      if (transferred < quote.exactTransferIdr) {
        warnings.add(
          'Tanpa kode unik +Rp${house.uniqueCode}, bendahara mencocokkan transfer secara manual sehingga verifikasi bisa lebih lama.',
        );
      }
    }
    final overpaid = valid && transferred > quote.exactTransferIdr
        ? transferred - quote.exactTransferIdr
        : 0;

    return WargaShell(
      nav: widget.nav,
      title: l10n.payDuesTitle,
      showBackButton: true,
      bottomAction: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (blockingHint != null) ...<Widget>[
            Text(
              blockingHint,
              key: const ValueKey<String>('pay_validation_hint'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: AppColors.dangerText,
              ),
            ),
            const SizedBox(height: 8),
          ],
          AppPrimaryButton(
            key: const ValueKey<String>('submit_proof_btn'),
            label: _isBatch
                ? l10n.sendBatchReceiptsBtn(_draft.batchReceipts.length)
                : 'Kirim bukti bayar',
            icon: Icons.send_outlined,
            backgroundColor: AppColors.accent,
            foregroundColor: AppColors.accentInk,
            onPressed: canSubmit
                ? () => _submit(
                    quote: quote,
                    bankAccountId: selectedAcc.id,
                    transferredIdr: transferred,
                    ocrText: ocrText,
                  )
                : null,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _monthPicker(unpaid.length, quote, pendingNote),
            const SizedBox(height: 14),
            _bankPicker(accounts),
            const SizedBox(height: 10),
            _nominalCard(quote, selectedAcc, house),
            const SizedBox(height: 14),
            _proofCard(
              house: house,
              quote: quote,
              hasProof: hasProof,
              parsed: parsed,
              transferred: transferred,
              warnings: warnings,
              overpaidIdr: overpaid,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _noteController,
              inputFormatters: AppInputFormatters.note,
              decoration: InputDecoration(
                labelText: l10n.fieldNoteOptional,
                hintText: l10n.hintPayNextMonth,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoPage(String title, Key key, String message) => WargaShell(
    nav: widget.nav,
    title: title,
    showBackButton: true,
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: AppSurfaceCard(
        key: key,
        padding: const EdgeInsets.all(18),
        child: Text(
          message,
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    ),
  );

  Widget _sectionLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    ),
  );

  Widget _monthPicker(int unpaidCount, _PayQuote quote, String? pendingNote) {
    // A chip that would go past the open bills becomes "N bln" (all of
    // them); later chips are disabled because those bills are not issued.
    final chips = <({int count, bool enabled})>[];
    var coveredAll = false;
    for (final option in _monthOptions) {
      if (option <= unpaidCount) {
        chips.add((count: option, enabled: true));
        if (option == unpaidCount) coveredAll = true;
      } else if (!coveredAll) {
        chips.add((count: unpaidCount, enabled: true));
        coveredAll = true;
      } else {
        chips.add((count: option, enabled: false));
      }
    }
    final selected = quote.months.length;
    final hasDisabled = chips.any((c) => !c.enabled);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionLabel('Pilih jumlah bulan (otomatis mulai bulan terlama)'),
        Row(
          children: <Widget>[
            for (final (i, chip) in chips.indexed) ...<Widget>[
              if (i != 0) const SizedBox(width: 8),
              Expanded(
                child: _MonthCountChip(
                  key: ValueKey<String>('pay_months_${_monthOptions[i]}'),
                  label: '${chip.count} bln',
                  selected: chip.enabled && chip.count == selected,
                  onTap: chip.enabled
                      ? () => setState(() {
                          _draft.monthCount = chip.count;
                          _autofillAmount();
                        })
                      : null,
                ),
              ),
            ],
          ],
        ),
        if (hasDisabled || pendingNote != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            <String>[
              if (hasDisabled)
                'Baru $unpaidCount bulan tagihan yang terbit; bulan berikutnya belum bisa dibayar di muka.',
              ?pendingNote,
            ].join(' '),
            key: const ValueKey<String>('pay_months_note'),
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  Widget _bankPicker(List<BankAccount> accounts) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionLabel('Rekening tujuan komplek'),
        for (final (i, acc) in accounts.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Builder(
              builder: (context) {
                final isSelected =
                    acc.id == _draft.selectedBankAccountId ||
                    (i == 0 &&
                        !accounts.any(
                          (a) => a.id == _draft.selectedBankAccountId,
                        ));
                return AppPressable(
                  onTap: () =>
                      setState(() => _draft.selectedBankAccountId = acc.id),
                  borderRadius: BorderRadius.circular(AppSpacing.r(18)),
                  child: AppSurfaceCard(
                    borderColor: isSelected
                        ? AppColors.primary
                        : AppColors.border,
                    borderWidth: isSelected ? 2 : 1,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          isSelected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 22,
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.textMuted,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '${acc.bankName} ${acc.accountNumberMasked}',
                                style: AppTypography.title(
                                  17,
                                  weight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${acc.holderName} (${acc.holderRoleLabel})',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (accounts.length > 1) ...<Widget>[
                          const SizedBox(width: 8),
                          StatusPill(
                            label: i == 0 ? 'Utama' : 'Alternatif',
                            tone: SemanticTone.neutral,
                            showIcon: false,
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _nominalCard(_PayQuote quote, BankAccount acc, House house) {
    final exact = quote.exactTransferIdr;
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      decoration: BoxDecoration(
        color: AppColors.darkInk,
        borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
        boxShadow: AppShadows.heroDark,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Transfer persis nominal ini',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textOnDarkMuted,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  quote.months.length > 1
                      ? '${quote.months.first.shortLabel} – ${quote.months.last.shortLabel}'
                      : quote.months.first.shortLabel,
                  key: const ValueKey<String>('pay_months_label'),
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textOnDarkMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  RupiahFormatter.format(exact),
                  key: const ValueKey<String>('pay_exact_nominal'),
                  style: AppTypography.displayAmount(
                    color: AppColors.amountOnDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const ValueKey<String>('pay_copy_nominal_btn'),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  Clipboard.setData(ClipboardData(text: exact.toString()));
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          'Nominal ${RupiahFormatter.format(exact)} disalin.',
                        ),
                      ),
                    );
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: AppColors.darkSurfaceSecondary,
                  side: BorderSide(color: AppColors.darkBorder),
                ),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Salin'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Tujuan: ${acc.bankName} a.n. ${acc.holderName}',
            style: TextStyle(fontSize: 14, color: AppColors.textOnDarkMuted),
          ),
          const SizedBox(height: 2),
          Text(
            house.creditBalanceIdr > 0
                ? 'Iuran ${RupiahFormatter.format(quote.subtotalIdr)} − saldo titipan ${RupiahFormatter.format(house.creditBalanceIdr)} · Kode unik +Rp${house.uniqueCode}'
                : 'Iuran ${RupiahFormatter.format(quote.subtotalIdr)} · Kode unik rumah ${house.displayLabel} +Rp${house.uniqueCode}',
            style: TextStyle(fontSize: 14, color: AppColors.textOnDarkMuted),
          ),
        ],
      ),
    );
  }

  Widget _proofCard({
    required House house,
    required _PayQuote quote,
    required bool hasProof,
    required ParsedOcrTransfer parsed,
    required int transferred,
    required List<String> warnings,
    required int overpaidIdr,
  }) {
    final isDemo = widget.repository.isDemoMode;
    final statusLabel = _ocrStatusLabel(
      parsed.status,
      realPhoto: _hasRealPhoto,
    );
    final ocrTone = switch (parsed.status) {
      OcrTransferStatus.failed => SemanticTone.danger,
      OcrTransferStatus.inProgress => SemanticTone.warning,
      _ =>
        _hasRealPhoto && parsed.amountIdr == null
            ? SemanticTone.warning
            : SemanticTone.success,
    };
    final dateLabel =
        parsed.dateText ??
        (_hasRealPhoto
            ? 'Tanggal tidak terbaca'
            : WibDateTime.formatDayMonthYear(widget.repository.nowWib));

    return AppSurfaceCard(
      borderColor: hasProof ? AppColors.successBorder : AppColors.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.upload_file_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Bukti transfer & nominal',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              if (!hasProof)
                const StatusPill(
                  label: 'Perlu aksi Anda',
                  tone: SemanticTone.warning,
                  showIcon: false,
                ),
              if (!_hasRealPhoto && !_isBatch && isDemo)
                Switch.adaptive(
                  key: const ValueKey<String>('pay_demo_proof_switch'),
                  value: _draft.demoProofAttached ?? false,
                  onChanged: (v) => setState(() {
                    _draft.demoProofAttached = v;
                    _autofillAmount();
                  }),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey<String>('upload_pick_gallery_btn'),
                  onPressed: _isScanning
                      ? null
                      : () => _acquireProof(fromCamera: false),
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Galeri'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey<String>('upload_take_photo_btn'),
                  onPressed: _isScanning
                      ? null
                      : () => _acquireProof(fromCamera: true),
                  icon: const Icon(Icons.camera_alt_outlined, size: 18),
                  label: const Text('Kamera'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey<String>('upload_pick_multi_btn'),
                  onPressed: _isScanning ? null : _acquireMultipleProofs,
                  icon: const Icon(Icons.collections_outlined, size: 18),
                  label: Text(
                    _isBatch
                        ? '+ (${_draft.batchReceipts.length}/10)'
                        : 'Banyak',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Lampirkan screenshot/foto struk (bukan PDF). Transfer lebih dari sekali? Pakai "Banyak" (maks. 10 struk).',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          if (_isScanning) ...<Widget>[
            const SizedBox(height: 12),
            const Row(
              children: <Widget>[
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Memindai teks bukti transfer (OCR on-device)...',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
          if (_mediaError != null) ...<Widget>[
            const SizedBox(height: 10),
            StatusPill(label: _mediaError!, tone: SemanticTone.danger),
          ],
          const SizedBox(height: 12),
          if (_isBatch)
            _batchList(quote)
          else ...<Widget>[
            _evidenceRow(
              hasProof: hasProof,
              label: !hasProof
                  ? 'Belum ada bukti transfer, ketuk Galeri/Kamera'
                  : parsed.amountIdr != null
                  ? '${RupiahFormatter.format(parsed.amountIdr!)} · $dateLabel · Ref ${parsed.referenceNumber ?? '-'} · $statusLabel'
                  : 'Nominal belum terbaca otomatis · isi jumlah di bawah',
              tone: hasProof ? ocrTone : SemanticTone.danger,
            ),
            if (_hasRealPhoto) ...<Widget>[
              const SizedBox(height: 10),
              AppPhotoThumbnail(
                height: 160,
                imageBytes: _draft.proofBytes,
                label: 'Bukti transfer ${house.displayLabel}',
                subtitle: 'Ketuk untuk perbesar bukti',
                badgeLabel: 'Lampiran',
                onTap: () => AppPhotoViewerDialog.show(
                  context,
                  items: <PhotoGalleryItem>[
                    PhotoGalleryItem(
                      title: 'Bukti transfer ${house.displayLabel}',
                      subtitle: 'Jumlah ${RupiahFormatter.format(transferred)}',
                      imageBytes: _draft.proofBytes,
                      badgeLabel: statusLabel,
                      badgeTone: ocrTone,
                      accentIcon: Icons.receipt_long_rounded,
                    ),
                  ],
                ),
              ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: <Widget>[
                  TextButton.icon(
                    key: const ValueKey<String>('rescan_ocr_btn'),
                    onPressed: _isScanning ? null : _rescanOcr,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Pindai ulang OCR'),
                  ),
                  TextButton.icon(
                    key: const ValueKey<String>('pay_clear_proof_btn'),
                    style: AppButtonStyles.destructiveText(),
                    onPressed: _isScanning
                        ? null
                        : () => setState(() {
                            _clearSinglePhoto();
                            _mediaError = null;
                          }),
                    icon: const Icon(Icons.delete_outline_rounded, size: 16),
                    label: const Text('Hapus foto'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey<String>('pay_transfer_amount_field'),
              controller: _amountController,
              keyboardType: TextInputType.number,
              inputFormatters: const <TextInputFormatter>[
                PastedRupiahDecimalFormatter(),
                RupiahInputFormatter(),
              ],
              onChanged: (_) => setState(() => _draft.amountEdited = true),
              decoration: InputDecoration(
                label: const Text('Jumlah yang ditransfer *'),
                prefixText: 'Rp ',
                helperText:
                    'Min. ${RupiahFormatter.format(quote.minTransferIdr)}',
              ),
            ),
          ],
          for (final w in warnings) ...<Widget>[
            const SizedBox(height: 8),
            _noticeRow(w, SemanticTone.warning),
          ],
          if (overpaidIdr > 0) ...<Widget>[
            const SizedBox(height: 8),
            _noticeRow(
              'Kelebihan ${RupiahFormatter.format(overpaidIdr)} masuk saldo titipan rumah setelah diverifikasi.',
              SemanticTone.success,
            ),
          ],
        ],
      ),
    );
  }

  Widget _evidenceRow({
    required bool hasProof,
    required String label,
    required SemanticTone tone,
  }) {
    final (bg, border, fg) = _toneColors(tone);
    return Container(
      key: const ValueKey<String>('pay_evidence_row'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.r(12)),
        border: Border.all(color: border),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            hasProof ? Icons.check_circle_rounded : Icons.error_outline_rounded,
            size: 18,
            color: fg,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _noticeRow(String text, SemanticTone tone) {
    final (bg, border, fg) = _toneColors(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.r(12)),
        border: Border.all(color: border),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  (Color, Color, Color) _toneColors(SemanticTone tone) => switch (tone) {
    SemanticTone.success => (
      AppColors.successBg,
      AppColors.successBorder,
      AppColors.successText,
    ),
    SemanticTone.danger => (
      AppColors.dangerBg,
      AppColors.dangerBorderSoft,
      AppColors.dangerText,
    ),
    _ => (AppColors.warningBg, AppColors.warningBorder, AppColors.warningText),
  };

  Widget _batchList(_PayQuote quote) {
    final batch = _draft.batchReceipts;
    final combinedTotal = batch.fold<int>(0, (s, r) => s + r.userAmountIdr);
    final diff = combinedTotal - quote.minTransferIdr;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Jumlah yang ditransfer (${batch.length} struk)',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                RupiahFormatter.format(combinedTotal),
                key: const ValueKey<String>('pay_batch_total'),
                style: AppTypography.amount(
                  fontSize: 18,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 6),
              StatusPill(
                label: diff >= 0
                    ? 'Min. ${RupiahFormatter.format(quote.minTransferIdr)} terpenuhi'
                    : 'Kurang ${RupiahFormatter.format(-diff)} dari tagihan',
                tone: diff >= 0 ? SemanticTone.success : SemanticTone.warning,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < batch.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: batch[i].ocrStatusLabel == 'Gagal'
                      ? AppColors.dangerBorder
                      : AppColors.border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          batch[i].imageBytes,
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            width: 44,
                            height: 44,
                            color: AppColors.border,
                            child: const Icon(Icons.receipt_long, size: 20),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Struk #${i + 1} · ${batch[i].ocrDateText ?? 'Tanggal otomatis'} · ${batch[i].ocrStatusLabel}',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              batch[i].ocrAmountIdr != null
                                  ? 'OCR: ${RupiahFormatter.format(batch[i].ocrAmountIdr!)}'
                                  : 'Nominal tidak terbaca · isi manual',
                              style: TextStyle(
                                fontSize: 14,
                                color: batch[i].wasManuallyEdited
                                    ? AppColors.warningText
                                    : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Hapus struk',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => _removeBatchReceipt(batch[i].id),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _batchAmountControllers[batch[i].id],
                    keyboardType: TextInputType.number,
                    inputFormatters: const <TextInputFormatter>[
                      PastedRupiahDecimalFormatter(),
                      RupiahInputFormatter(),
                    ],
                    onChanged: (v) => _updateBatchAmount(batch[i].id, v),
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: context.l10n.fieldReceiptAmount,
                      prefixText: 'Rp ',
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Pasting "Rp 200.012,00" from m-banking must give Rp200.012, not
/// Rp20.001.200: drops a trailing decimal part (`,00` / `.00`) on paste,
/// and anything after a comma (Rupiah has no cents). Runs before
/// [RupiahInputFormatter], which only keeps digits.
class PastedRupiahDecimalFormatter extends TextInputFormatter {
  const PastedRupiahDecimalFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var text = newValue.text;
    final commaAt = text.indexOf(',');
    if (commaAt >= 0) {
      text = text.substring(0, commaAt);
    } else if (text.length - oldValue.text.length > 1) {
      // Multi-character insert = paste; a dot + 1-2 digits at the end is a
      // decimal part (thousand groups always have 3 digits).
      final decimal = RegExp(r'\.\d{1,2}\s*$').firstMatch(text);
      if (decimal != null) text = text.substring(0, decimal.start);
    }
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Month-count option on Bayar iuran: the check mark sits right beside the
/// label, and the pair stays centred in the chip.
class _MonthCountChip extends StatelessWidget {
  const _MonthCountChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;

  /// `null` disables the chip (bills for those months are not issued yet).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = selected
        ? AppColors.onPrimary
        : enabled
        ? AppColors.textPrimary
        : AppColors.textMuted;
    final radius = BorderRadius.circular(AppSpacing.buttonRadius);
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      child: Material(
        color: selected
            ? AppColors.primary
            : enabled
            ? AppColors.surface
            : AppColors.surfaceSubtle,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? AppColors.primary : AppColors.border,
            width: 1.2,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
          child: SizedBox(
            height: 44,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (selected) ...<Widget>[
                  Icon(Icons.check_rounded, size: 16, color: fg),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

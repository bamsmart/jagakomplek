import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/indonesian_banks.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/server_clock.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/domain/engines/payment_proof_checks.dart';
import 'package:jaga_komplek/domain/engines/receipt_likeness_checker.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/legacy_migration_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/payment_proof_viewer.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_legacy_migration_view.dart';
import 'package:jaga_komplek/ui/features/warga/legacy_dispute_dialog.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Shared state for the single Bayar iuran page (`PayDuesView`).
class PaymentDraftController extends ChangeNotifier {
  PaymentDraftController({
    List<BillingMonth>? initialMonths,
    String? initialBankAccountId,
    int? initialTransferIdr,
  }) : selectedMonths =
           initialMonths ??
           <BillingMonth>[BillingMonth.fromDateTime(ServerClock.nowWib())],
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

  /// Exact months picked elsewhere (a month on the calendar, or a quick
  /// "Lunasi tunggakan lama" chip). `null` = use [monthCount] instead.
  List<BillingMonth>? customMonths;

  /// Pays exactly [months] on Bayar iuran (ML-22).
  void pickMonths(List<BillingMonth> months) {
    customMonths = (List<BillingMonth>.from(months.toSet())..sort());
    amountEdited = false;
    notifyListeners();
  }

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
    customMonths = null;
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
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) => _buildCalendar(context),
    );
  }

  PaymentSubmission? _latestPaymentForMonth(
    String houseId,
    BillingMonth month,
  ) {
    PaymentSubmission? fallback;
    for (final p in widget.repository.payments) {
      if (p.houseId != houseId) continue;
      if (p.status == PaymentStatus.reversed ||
          p.status == PaymentStatus.rejected) {
        continue;
      }
      if (!p.months.contains(month)) continue;
      if (p.status == PaymentStatus.approved) return p;
      fallback ??= p;
    }
    return fallback;
  }

  /// "Sudah bayar? Sanggah" for one pre-app bill (ML-21).
  Widget _legacyDisputeRow(BuildContext context, BillItem bill) {
    final l10n = context.l10n;
    final repo = widget.repository;
    final pending = repo.pendingLegacyDisputeForBill(bill.id);
    LegacyBillDispute? lastRejected;
    for (final d in repo.legacyDisputes) {
      if (d.billId != bill.id || d.status != LegacyDisputeStatus.rejected) {
        continue;
      }
      if (lastRejected == null ||
          d.createdAtUtc.isAfter(lastRejected.createdAtUtc)) {
        lastRejected = d;
      }
    }
    final note = lastRejected?.decisionNote?.trim();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (pending != null)
            Align(
              alignment: Alignment.centerLeft,
              child: StatusPill(
                key: ValueKey<String>('w02_dispute_pending_${bill.id}'),
                label: l10n.lmDisputePending,
                tone: SemanticTone.warning,
              ),
            )
          else ...<Widget>[
            if (note != null && note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  l10n.lmDisputeRejectedNote(note),
                  style: TextStyle(fontSize: 14, color: AppColors.dangerText),
                ),
              ),
            AppSecondaryButton(
              key: ValueKey<String>('w02_dispute_btn_${bill.id}'),
              label: l10n.lmDisputeBtn,
              icon: Icons.gavel_rounded,
              onPressed: () async {
                final sent = await showLegacyDisputeDialog(
                  context: context,
                  bill: bill,
                  backend: legacyBackendFor(context, repo),
                );
                if (!sent || !context.mounted) return;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text(l10n.lmDisputeSent)));
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCalendar(BuildContext context) {
    final house = widget.repository.currentHouse;
    final bills = widget.repository.bills
        .where((b) => b.houseId == house.id && b.month == _selectedMonth)
        .toList();
    final monthStatus = widget.repository.houseStatusForMonth(
      house.id,
      _selectedMonth,
    );
    final totalBilled = bills.fold<int>(0, (s, b) => s + b.amountIdr);
    final totalPaid = bills.fold<int>(0, (s, b) => s + b.paidAmountIdr);
    final totalRemaining = bills.fold<int>(0, (s, b) => s + b.remainingIdr);
    final isPartiallyPaid =
        monthStatus == BillStatus.unpaid && totalPaid > 0 && totalRemaining > 0;
    final matchingPayment = _latestPaymentForMonth(house.id, _selectedMonth);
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
    // Tagihan IPL terbit 12 bulan sekaligus (0031). Bulan yang belum tiba
    // bukan tunggakan: hanya bulan ini dan sebelumnya yang dihitung "belum",
    // bulan sesudahnya bisa dibayar di muka.
    final nowMonth = BillingMonth.fromWib(widget.repository.nowWib);
    final openMonths =
        yearStatuses.entries
            .where(
              (e) => e.value == BillStatus.unpaid && !e.key.isAfter(nowMonth),
            )
            .map((e) => e.key)
            .toList()
          ..sort();
    final advanceMonths = yearStatuses.entries
        .where((e) => e.value == BillStatus.unpaid && e.key.isAfter(nowMonth))
        .length;
    final selectedIsAdvance =
        monthStatus == BillStatus.unpaid && _selectedMonth.isAfter(nowMonth);
    final openTotal = widget.repository.bills
        .where((b) => b.houseId == house.id && openMonths.contains(b.month))
        .fold<int>(0, (s, b) => s + b.remainingIdr);
    // ML-21: arrears can sit in earlier years (pre-app months included).
    final repo = widget.repository;
    final arrears = repo.arrearsForHouse(house.id);
    final years = <int>{
      ...repo.billingYearsForHouse(house.id),
      _baseYear,
      _baseYear + 1,
    }.toList()..sort();
    int openInYear(int y) =>
        arrears.openMonths.where((m) => m.year == y).length;
    final hasArrearsOutsideYear = arrears.openMonths.any(
      (m) => m.year != _selectedYear,
    );
    final reviewOpen = repo.legacyReviewOpen;
    final disputable = <BillItem>[
      for (final b in bills)
        if (b.origin.isLegacyDebt && b.status == BillStatus.unpaid) b,
    ];
    final allLegacy = bills.isNotEmpty && bills.every((b) => b.isLegacy);

    // One look per month status, shared by the grid tiles and the legend.
    (Color, Color, IconData, String) statusStyle(BillingMonth m) =>
        switch (yearStatuses[m]!) {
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
          BillStatus.unpaid when m.isAfter(nowMonth) => (
            AppColors.surfaceSubtle,
            AppColors.textSecondary,
            Icons.event_available,
            'Muka',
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
    final legend = <(Color, Color, IconData, String)>{
      for (final m in yearStatuses.keys) statusStyle(m),
    };

    final yearTabs = <Widget>[
      for (final year in years)
        _HeroYearTab(
          key: ValueKey<String>('tagihan_year_$year'),
          year: year,
          badgeCount: year < nowMonth.year ? openInYear(year) : 0,
          selected: _selectedYear == year,
          onTap: () => setState(() {
            _selectedYear = year;
            final firstOpen = arrears.openMonths
                .where((m) => m.year == year)
                .firstOrNull;
            _selectedMonth = year == nowMonth.year
                ? nowMonth
                : firstOpen ??
                      (year < nowMonth.year
                          ? BillingMonth(year, 12)
                          : BillingMonth(year, 1));
          }),
        ),
    ];
    // The month tiles right below show the same progress, one tile a month.
    final paidTitle = Text(
      '$paidCount dari 12 bulan lunas',
      style: AppTypography.title(19, color: Colors.white),
    );
    final textScaler = MediaQuery.textScalerOf(context);
    // Two rows of six; four a row once the text is enlarged.
    final monthColumns =
        textScaler.scale(15) <= 17 && MediaQuery.sizeOf(context).width >= 350
        ? 6
        : 4;
    final l10n = context.l10n;
    return WargaShell(
      nav: widget.nav,
      title: l10n.billsHouseTitle,
      titleBadge: house.displayLabel,
      bottomAction: monthStatus == BillStatus.unpaid && totalRemaining > 0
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
                widget.draft.pickMonths(<BillingMonth>[_selectedMonth]);
                widget.nav.push(AppRoute.wargaBayar);
              },
            )
          : arrears.openMonths.isNotEmpty
          ? AppPrimaryButton(
              key: const ValueKey<String>('tagihan_bayar_tunggakan_btn'),
              label: l10n.lmPayArrears(arrears.openMonths.length),
              trailingIcon: Icons.arrow_forward_rounded,
              backgroundColor: AppColors.accent,
              foregroundColor: AppColors.accentInk,
              onPressed: () {
                widget.draft.pickMonths(arrears.openMonths);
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
              padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (years.length <= 2)
                    Row(
                      children: <Widget>[
                        Expanded(child: paidTitle),
                        const SizedBox(width: 8),
                        ...yearTabs,
                      ],
                    )
                  else ...<Widget>[
                    paidTitle,
                    const SizedBox(height: 4),
                    SingleChildScrollView(
                      key: const ValueKey<String>('tagihan_year_tabs'),
                      scrollDirection: Axis.horizontal,
                      child: Row(children: yearTabs),
                    ),
                  ],
                  // One open month is already spelled out by its red tile,
                  // the detail card and the pay button; the hero only adds
                  // a line when it says something new.
                  if (openMonths.length != 1 ||
                      openMonths.first != _selectedMonth) ...<Widget>[
                    const SizedBox(height: 10),
                    Text.rich(
                      TextSpan(
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textOnDarkMuted,
                        ),
                        children: openMonths.isEmpty
                            ? <InlineSpan>[
                                TextSpan(
                                  text: advanceMonths > 0
                                      ? 'Tidak ada tunggakan. $advanceMonths bulan ke depan bisa dibayar di muka.'
                                      : paidCount == 0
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
                  if (hasArrearsOutsideYear) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      l10n.lmAllYearsTotal(
                        RupiahFormatter.format(arrears.openIdr),
                        arrears.openMonths.length,
                      ),
                      key: const ValueKey<String>('w02_all_years_total'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.amountOnDark,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (house.creditBalanceIdr > 0) ...<Widget>[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: StatusPill(
                        label:
                            'Titipan ${RupiahFormatter.format(house.creditBalanceIdr)}',
                        tone: SemanticTone.success,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: 12,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: monthColumns,
                      crossAxisSpacing: 6,
                      mainAxisSpacing: 6,
                      // Month name over a status icon; grows with the system
                      // text size so nothing is cut (P2.3).
                      mainAxisExtent: math.max(
                        56,
                        textScaler.scale(15) * 1.3 + 32,
                      ),
                    ),
                    itemBuilder: (context, index) {
                      final m = BillingMonth(_selectedYear, index + 1);
                      final isSelected = m == _selectedMonth;
                      final (bg, fg, icon, shortText) = statusStyle(m);
                      return Semantics(
                        label: '${m.label}: $shortText',
                        button: true,
                        selected: isSelected,
                        excludeSemantics: true,
                        child: AppPressable(
                          key: ValueKey<String>('calendar_month_${m.isoMonth}'),
                          onTap: () => setState(() => _selectedMonth = m),
                          borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.r(12),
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
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: fg,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Icon(icon, size: 16, color: fg),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final (_, fg, icon, label) in legend)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(icon, size: 14, color: fg),
                            const SizedBox(width: 4),
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppSurfaceCard(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Semantics(
                          header: true,
                          label: 'Rincian ${_selectedMonth.label}',
                          excludeSemantics: true,
                          child: Text(
                            _selectedMonth.label,
                            style: AppTypography.title(
                              17,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(
                        key: const ValueKey<String>('w02_month_status_pill'),
                        label: isPartiallyPaid
                            ? l10n.cpPartialPaidBadge
                            : switch (monthStatus) {
                                BillStatus.paid => 'Lunas',
                                BillStatus.pendingVerification => 'Menunggu',
                                BillStatus.unpaid when selectedIsAdvance =>
                                  'Bisa bayar di muka',
                                BillStatus.unpaid => 'Belum bayar',
                                BillStatus.exempt => 'Belum terbit',
                              },
                        tone: isPartiallyPaid
                            ? SemanticTone.warning
                            : switch (monthStatus) {
                                BillStatus.paid => SemanticTone.success,
                                BillStatus.pendingVerification =>
                                  SemanticTone.warning,
                                BillStatus.unpaid when selectedIsAdvance =>
                                  SemanticTone.neutral,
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
                                  if (item.isLegacy) ...<Widget>[
                                    const SizedBox(height: 4),
                                    StatusPill(
                                      key: ValueKey<String>(
                                        'w02_legacy_badge_${item.id}',
                                      ),
                                      label: legacyOriginLabel(l10n, item),
                                      tone: item.origin.isLegacyDebt
                                          ? SemanticTone.neutral
                                          : SemanticTone.success,
                                      showIcon: false,
                                    ),
                                  ],
                                  if (item.legacyNote != null &&
                                      item.legacyNote!.trim().isNotEmpty)
                                    Text(
                                      item.legacyNote!,
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: AppColors.textSecondary,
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
                                  if (item.paidAmountIdr > 0 &&
                                      item.remainingIdr > 0)
                                    Text(
                                      'Terbayar ${RupiahFormatter.format(item.paidAmountIdr)} · Sisa ${RupiahFormatter.format(item.remainingIdr)}',
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: AppColors.warningText,
                                        fontWeight: FontWeight.w600,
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
                    if (isPartiallyPaid) ...<Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'Total tagihan',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          Text(
                            RupiahFormatter.format(totalBilled),
                            style: AppTypography.amount(fontSize: 14),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              l10n.cpAlreadyPaidLabel,
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.successText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            RupiahFormatter.format(totalPaid),
                            key: const ValueKey<String>('w02_partial_paid_amt'),
                            style: AppTypography.amount(
                              fontSize: 14,
                              color: AppColors.successText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              l10n.cpRemainingDueLabel,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            RupiahFormatter.format(totalRemaining),
                            key: const ValueKey<String>('w02_partial_rem_amt'),
                            style: AppTypography.displayAmount(
                              fontSize: 18,
                              color: AppColors.warningText,
                            ),
                          ),
                        ],
                      ),
                    ] else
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
                            RupiahFormatter.format(totalBilled),
                            style: AppTypography.displayAmount(
                              fontSize: 18,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                  ],
                  if (reviewOpen && disputable.isNotEmpty)
                    for (final b in disputable) _legacyDisputeRow(context, b),
                  if ((monthStatus == BillStatus.paid &&
                          (matchingPayment != null || !allLegacy)) ||
                      (isPartiallyPaid && matchingPayment != null)) ...<Widget>[
                    const SizedBox(height: 16),
                    AppSecondaryButton(
                      key: const ValueKey<String>('w02_view_receipt_btn'),
                      label: monthStatus == BillStatus.paid
                          ? l10n.viewDigitalReceiptBtn
                          : l10n.cpViewPaymentDetailBtn,
                      icon: Icons.receipt_outlined,
                      onPressed: () {
                        showAppModalBottomSheet<void>(
                          context: context,
                          builder: (_) => _ReceiptSheet(
                            house: house,
                            month: _selectedMonth,
                            totalPaidIdr: totalPaid > 0
                                ? totalPaid
                                : totalBilled,
                            payment: matchingPayment,
                          ),
                        );
                      },
                    ),
                  ],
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
    this.payment,
  });

  final House house;
  final BillingMonth month;
  final int totalPaidIdr;
  final PaymentSubmission? payment;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = payment;
    final code = (p?.receiptNumber?.trim().isNotEmpty ?? false)
        ? p!.receiptNumber!.trim()
        : 'KWT-${month.year}${month.month.toString().padLeft(2, '0')}-${house.displayLabel}';
    final isCash =
        p != null &&
        (p.isCommitteeCash ||
            code.startsWith('TUNAI-') ||
            code.startsWith('KWT-TUNAI-') ||
            p.submittedByName.contains('(Tunai)'));
    final isCommittee =
        p != null &&
        (p.isCommitteeRecorded || isCash || code.startsWith('TRF-MNL-'));
    final verifierName = (p?.verifiedByName?.trim().isNotEmpty ?? false)
        ? p!.verifiedByName!.trim()
        : (p?.receiverLabel?.trim().isNotEmpty ?? false)
        ? p!.receiverLabel!.trim()
        : 'Pengurus';
    final effectiveDate = p?.paidAtDateWib ?? p?.submittedAtWib;
    final cleanRef = p?.bankReference?.trim() ?? '';
    final hasProof =
        p != null &&
        ((p.proofImageBytes != null && p.proofImageBytes!.isNotEmpty) ||
            (p.proofStoragePath?.trim().isNotEmpty ?? false) ||
            (p.proofSha256?.trim().isNotEmpty ?? false));

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              StatusPill(
                label: p?.status == PaymentStatus.underpaid
                    ? l10n.cpPartialPaidBadge
                    : l10n.officialReceiptBadge,
                tone: p?.status == PaymentStatus.underpaid
                    ? SemanticTone.warning
                    : SemanticTone.success,
              ),
              if (isCommittee)
                StatusPill(
                  label: isCash
                      ? l10n.cpRecordedByCashBadge(verifierName)
                      : l10n.cpRecordedByWaBadge(verifierName),
                  tone: isCash ? SemanticTone.success : SemanticTone.neutral,
                  icon: isCash
                      ? Icons.payments_outlined
                      : Icons.verified_user_outlined,
                ),
            ],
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
                  'Metode: ${isCash ? l10n.cpMethodCash : l10n.cpChannelTransferBank} · '
                  'Total diterima: ${RupiahFormatter.format(totalPaidIdr)}',
                  style: AppTypography.amount(fontSize: 14),
                ),
                if (effectiveDate != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    'Tanggal bayar: ${WibDateTime.formatDayMonthYear(effectiveDate)}',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  isCommittee
                      ? l10n.cpRecordedByLabel(verifierName)
                      : l10n.cpVerifiedByLabel(verifierName),
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (cleanRef.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    l10n.cpBankRefPrefix(cleanRef),
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                if (p?.senderName?.trim().isNotEmpty ?? false) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    l10n.cpSenderPrefix(p!.senderName!.trim()),
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                if (p?.note?.trim().isNotEmpty ?? false) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    l10n.cpNotePrefix(p!.note!.trim()),
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (hasProof) ...<Widget>[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const ValueKey<String>('w02_receipt_view_proof_btn'),
              onPressed: () => showPaymentProof(
                context,
                p,
                (proofBytes) => <PhotoGalleryItem>[
                  PhotoGalleryItem(
                    title: 'Bukti transfer ${house.displayLabel}',
                    subtitle:
                        '${month.label} · ${RupiahFormatter.format(p.totalTransferIdr)}',
                    metaLine: isCommittee
                        ? l10n.cpRecordedByLabel(verifierName)
                        : l10n.cpVerifiedByLabel(verifierName),
                    imageBytes: proofBytes,
                    badgeLabel: isCash
                        ? l10n.cpMethodCash
                        : l10n.cpChannelTransferBank,
                    accentIcon: Icons.receipt_long_rounded,
                  ),
                ],
              ),
              icon: const Icon(Icons.photo_outlined, size: 18),
              label: Text(l10n.cpViewTransferProofBtn),
            ),
          ],
          const SizedBox(height: 16),
          AppPrimaryButton(
            label: l10n.close,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// Bayar.dc.html + W07-Upload-bukti merged into ONE page (bayar_iuran.html):
/// month chips (oldest unpaid first), destination banks side by side, exact
/// unique nominal with 1-tap copy, transfer proof (gallery / camera / many
/// receipts with OCR), transferred amount, note, and a sticky
/// "Kirim bukti bayar" button.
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

/// A yellow/green notice under the amount, optionally with one action.
typedef _PayNotice = ({
  String text,
  SemanticTone tone,
  String? actionLabel,
  VoidCallback? onAction,
});

class _PayDuesViewState extends State<PayDuesView> {
  static const List<int> _monthOptions = <int>[1, 3, 6, 12];

  /// Internal OCR status labels stored on receipts (data, not UI text).
  static const String _statusFailed = 'Gagal';
  static const String _statusInProgress = 'Dalam proses';

  late final TextEditingController _amountController;
  late final TextEditingController _noteController;

  bool _isScanning = false;
  bool _isSubmitting = false;
  bool _confirmedUnknownReceipt = false;
  String? _lastCheckedProofSig;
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
  List<BillingMonth> _unpaidMonths() => _monthsWithStatus(BillStatus.unpaid);

  List<BillingMonth> _monthsWithStatus(BillStatus status) {
    final house = widget.repository.currentHouse;
    return widget.repository.bills
        .where((b) => b.houseId == house.id && b.status == status)
        .map((b) => b.month)
        .toSet()
        .toList()
      ..sort();
  }

  /// Server limit per submission (`TOO_MANY_MONTHS`, 0092).
  static const int _maxMonthsPerTransfer = 24;

  /// Months picked on the calendar or a quick chip that are still unpaid,
  /// oldest first and capped at 24 (ML-22). `null` = use the count chips.
  List<BillingMonth>? _customMonths(List<BillingMonth> unpaid) {
    final picked = _draft.customMonths;
    if (picked == null) return null;
    final open = unpaid.toSet();
    final still = picked.where(open.contains).toList()..sort();
    if (still.isEmpty) return null;
    return still.take(_maxMonthsPerTransfer).toList();
  }

  _PayQuote _quote() {
    final repo = widget.repository;
    final house = repo.currentHouse;
    final unpaid = _monthsWithStatus(BillStatus.unpaid);
    final custom = _customMonths(unpaid);
    final count = _draft.monthCount.clamp(
      1,
      unpaid.isEmpty ? 1 : unpaid.length,
    );
    final months = custom ?? unpaid.take(count).toList();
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
    // The fields still use these controllers until the next frame has
    // rebuilt without them; disposing right away threw "used after being
    // disposed".
    final old = _batchAmountControllers.values.toList();
    if (old.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final ctrl in old) {
          ctrl.dispose();
        }
      });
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
    final l10n = context.l10n;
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
            ocrStatusLabel: _ocrStatusData(parsed.status),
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
          _mediaError = l10n.payDuplicatesSkipped(duplicatesSkipped);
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

  void _removeProof() {
    setState(() {
      if (_hasRealPhoto) {
        _clearSinglePhoto();
      } else {
        _draft.demoProofAttached = false;
      }
      _mediaError = null;
    });
  }

  /// Status label stored on a receipt (data for the treasurer).
  static String _ocrStatusData(OcrTransferStatus status) => switch (status) {
    OcrTransferStatus.succeeded => 'Berhasil',
    OcrTransferStatus.inProgress => _statusInProgress,
    OcrTransferStatus.failed => _statusFailed,
    OcrTransferStatus.unknown => 'Perlu cek manual',
  };

  /// Localized label for an OCR status.
  String _ocrStatusText(OcrTransferStatus status, {required bool realPhoto}) {
    final l10n = context.l10n;
    return switch (status) {
      OcrTransferStatus.succeeded => l10n.payOcrStatusSucceeded,
      OcrTransferStatus.inProgress => l10n.payOcrStatusInProgress,
      OcrTransferStatus.failed => l10n.payOcrStatusFailed,
      OcrTransferStatus.unknown =>
        realPhoto ? l10n.payOcrStatusManual : l10n.payOcrStatusSucceeded,
    };
  }

  String _receiptStatusText(String stored) => switch (stored) {
    _statusFailed => context.l10n.payOcrStatusFailed,
    _statusInProgress => context.l10n.payOcrStatusInProgress,
    'Berhasil' => context.l10n.payOcrStatusSucceeded,
    _ => context.l10n.payOcrStatusManual,
  };

  // ---------------------------------------------------------------------------
  // Submit
  // ---------------------------------------------------------------------------

  /// AB-08: asks the committee to reopen proof revisions for [months].
  Future<void> _askRevisionReset(
    String houseId,
    List<BillingMonth> months,
  ) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final rpc = widget.repository.isDemoMode
        ? null
        : AppSessionScope.maybeOf(context)?.effectiveRpcGateway;
    if (rpc == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.payRevisionAskOffline)),
      );
      return;
    }
    var sentNew = false;
    String? error;
    for (final m in months) {
      final res = await rpc.requestPaymentRevisionReset(
        houseId: houseId,
        month: DateTime(m.year, m.month),
      );
      final ok = res.valueOrNull;
      if (ok == null) {
        error = res.errorOrNull?.message;
        break;
      }
      if (ok) sentNew = true;
    }
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          error ??
              (sentNew ? l10n.payRevisionAskSent : l10n.payRevisionAskPending),
        ),
      ),
    );
  }

  Future<void> _submit({
    required _PayQuote quote,
    required String bankAccountId,
    required int transferredIdr,
    required String ocrText,
    int? proofCheckScore,
    String? proofCheckVerdict,
    List<String>? proofCheckReasons,
  }) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    final l10n = context.l10n;
    // Typo guard: 2x the bill or more usually means an extra digit.
    if (quote.exactTransferIdr > 0 &&
        transferredIdr >= quote.exactTransferIdr * 2) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          icon: Icon(Icons.warning_amber_rounded, color: AppColors.warningText),
          title: AppDialogTitle(
            title: l10n.payOverpayTitle,
            style: AppTypography.title(18, weight: FontWeight.w700),
            closeResult: false,
          ),
          content: Text(
            l10n.payOverpayBody(
              RupiahFormatter.format(transferredIdr),
              RupiahFormatter.format(quote.exactTransferIdr),
            ),
          ),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('pay_overpay_fix_btn'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.payOverpayFix),
            ),
            FilledButton(
              key: const ValueKey<String>('pay_overpay_confirm_btn'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.payOverpayConfirm),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) {
        if (mounted) setState(() => _isSubmitting = false);
        return;
      }
    }

    final repo = widget.repository;
    final house = repo.currentHouse;
    final maxRejectedCount = quote.months.fold<int>(0, (maxVal, m) {
      final count = repo.rejectedPaymentCountForMonth(
        house.id,
        m,
        submitterId: repo.currentUser.id,
      );
      return count > maxVal ? count : maxVal;
    });
    if (quote.months.any(
      (m) => repo.paymentRevisionLimitReached(house.id, m),
    )) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.payRevisionLimitHint)));
      return;
    }
    if (maxRejectedCount > 0) {
      final revisionNo = maxRejectedCount + 1;
      final monthsLabel = quote.months.map((m) => m.shortLabel).join(', ');
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          icon: Icon(Icons.edit_note_rounded, color: AppColors.warningText),
          title: AppDialogTitle(
            title: 'Konfirmasi Perbaikan Bukti ($revisionNo/3)',
            style: AppTypography.title(18, weight: FontWeight.w700),
            closeResult: false,
          ),
          content: Text(
            'Ini adalah pengiriman perbaikan ke-$revisionNo dari maksimal 3x kesempatan untuk bulan $monthsLabel.\n\n'
            'Nominal transfer: ${RupiahFormatter.format(transferredIdr)}.\n'
            'Pastikan foto bukti dan nominal sudah benar sebelum mengirim.',
          ),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('pay_revision_cancel_btn'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Periksa lagi'),
            ),
            FilledButton(
              key: const ValueKey<String>('pay_revision_confirm_btn'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Ya, kirim perbaikan'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) {
        if (mounted) setState(() => _isSubmitting = false);
        return;
      }
    }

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
            note: note,
            proofCheckScore: proofCheckScore,
            proofCheckVerdict: proofCheckVerdict,
            proofCheckReasons: proofCheckReasons,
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
            queuedOffline ? l10n.paySubmittedOffline : l10n.paySubmitted,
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
        const ValueKey<String>('pay_no_account_card'),
        l10n.payNoAccount,
      );
    }

    final unpaid = _monthsWithStatus(BillStatus.unpaid);
    final pending = _monthsWithStatus(BillStatus.pendingVerification);
    final pendingNote = pending.isEmpty
        ? null
        : l10n.payMonthsPending(pending.map((m) => m.shortLabel).join(', '));
    if (unpaid.isEmpty) {
      return _infoPage(
        const ValueKey<String>('pay_nothing_due_card'),
        pendingNote == null
            ? l10n.payNothingDue
            : l10n.payNothingDuePending(pendingNote),
      );
    }

    final quote = _quote();
    if (quote.minTransferIdr <= 0) {
      return _infoPage(
        const ValueKey<String>('pay_covered_by_credit_card'),
        l10n.payCoveredByCredit(
          quote.months.map((m) => m.shortLabel).join(', '),
          RupiahFormatter.format(house.creditBalanceIdr),
        ),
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
    final batch = _draft.batchReceipts;
    final transferred = _isBatch
        ? batch.fold<int>(0, (s, r) => s + r.userAmountIdr)
        : RupiahFormatter.parseDigits(_amountController.text);
    final amountOk = transferred >= quote.minTransferIdr;
    final ocrFailed =
        hasProof &&
        (_isBatch
            ? batch.any((r) => r.ocrStatusLabel == _statusFailed)
            : parsed.status == OcrTransferStatus.failed);
    final ocrInProgress =
        hasProof &&
        (_isBatch
            ? batch.any((r) => r.ocrStatusLabel == _statusInProgress)
            : parsed.status == OcrTransferStatus.inProgress);
    final batchMissingAmount =
        _isBatch && batch.any((r) => r.userAmountIdr <= 0);
    ReceiptLikenessResult? likeness;
    if (hasProof && _hasRealPhoto) {
      likeness = ReceiptLikenessChecker.check(
        ocrText: ocrText,
        expectedAmountIdr: quote.exactTransferIdr,
        minAcceptedAmountIdr: quote.minTransferIdr,
        complexAccounts: accounts,
        selectedAccount: selectedAcc,
        ocrAvailable: !kIsWeb,
      );
    }

    final currentProofSig = _draft.proofSignatures?.sha256;
    if (currentProofSig != _lastCheckedProofSig) {
      _lastCheckedProofSig = currentProofSig;
      _confirmedUnknownReceipt = false;
    }

    final needsUnknownConfirm =
        hasProof &&
        _hasRealPhoto &&
        likeness != null &&
        likeness.needsConfirmation;
    var valid = hasProof && amountOk && !ocrFailed && !batchMissingAmount;
    if (likeness != null && likeness.isRejected) {
      valid = false;
    }
    if (needsUnknownConfirm && !_confirmedUnknownReceipt) {
      valid = false;
    }
    final maxRejectedCount = quote.months.fold<int>(0, (maxVal, m) {
      final count = repo.rejectedPaymentCountForMonth(
        house.id,
        m,
        submitterId: repo.currentUser.id,
      );
      return count > maxVal ? count : maxVal;
    });
    final limitedMonths = quote.months
        .where((m) => repo.paymentRevisionLimitReached(house.id, m))
        .toList();
    final revisionLimitReached = limitedMonths.isNotEmpty;
    if (revisionLimitReached) {
      valid = false;
    }
    final canSubmit = valid && !_isScanning && !_isSubmitting;

    final minLabel = RupiahFormatter.format(quote.minTransferIdr);
    String? blockingHint;
    if (revisionLimitReached) {
      blockingHint = l10n.payRevisionLimitHint;
    } else if (!hasProof && !amountOk) {
      blockingHint = l10n.payHintNoProofNoAmount(minLabel);
    } else if (!hasProof) {
      blockingHint = l10n.payHintNoProof;
    } else if (likeness != null && likeness.isRejected) {
      blockingHint =
          'Foto ini sepertinya bukan bukti transfer. Unggah tangkapan layar/struk dari m-banking atau ATM.';
    } else if (ocrFailed) {
      blockingHint = l10n.payHintOcrFailed;
    } else if (batchMissingAmount) {
      blockingHint = l10n.payHintBatchMissing;
    } else if (!amountOk) {
      blockingHint = _isBatch
          ? l10n.payHintBatchBelowMin(minLabel)
          : l10n.payHintBelowMin(minLabel);
    }

    final notices = <_PayNotice>[];
    void warn(String text, {String? actionLabel, VoidCallback? onAction}) =>
        notices.add((
          text: text,
          tone: SemanticTone.warning,
          actionLabel: actionLabel,
          onAction: onAction,
        ));
    if (revisionLimitReached) {
      final senders = <String>{
        for (final m in limitedMonths)
          ...repo.rejectedPaymentSenders(house.id, m),
      };
      warn(
        senders.isEmpty
            ? l10n.payRevisionLimitHint
            : l10n.payRevisionSenders(senders.join(', ')),
        actionLabel: l10n.payRevisionAskReset,
        onAction: () => _askRevisionReset(house.id, limitedMonths),
      );
    }
    if (valid) {
      final reused = _historicalProofHashes();
      final proofHashes = <String>[
        if (_draft.proofSignatures != null) _draft.proofSignatures!.sha256,
        for (final r in batch) r.sha256,
      ];
      if (proofHashes.any(reused.contains)) warn(l10n.payWarnReused);
      if (ocrInProgress) warn(l10n.payWarnInProgress);
      if (!_isBatch &&
          _hasRealPhoto &&
          parsed.amountIdr != null &&
          parsed.amountIdr != transferred) {
        warn(
          l10n.payWarnOcrMismatch(RupiahFormatter.format(parsed.amountIdr!)),
        );
      }
      if (transferred < quote.exactTransferIdr) {
        warn(l10n.payWarnNoUniqueCode('${house.uniqueCode}'));
      }
      if (maxRejectedCount > 0 && !revisionLimitReached) {
        warn(
          'Perbaikan ke-${maxRejectedCount + 1} dari 3 — pastikan foto struk & nominal sudah sesuai.',
        );
      }
      if (hasProof &&
          _hasRealPhoto &&
          likeness != null &&
          likeness.needsConfirmation) {
        warn('Foto bukti perlu konfirmasi: ${likeness.reasons.join("; ")}.');
      }
    }
    if (hasProof && (_hasRealPhoto || _isBatch)) {
      final dateTexts = _isBatch
          ? batch.map((r) => r.ocrDateText)
          : <String?>[parsed.dateText];
      for (final text in dateTexts) {
        final issue = PaymentProofChecks.checkReceiptDate(
          receiptDate: PaymentProofChecks.parseReceiptDate(text),
          now: repo.nowWib,
          oldestBilledMonth: quote.months.first,
        );
        if (issue == null) continue;
        warn(
          issue == ReceiptDateIssue.future
              ? l10n.payWarnDateFuture(text!)
              : l10n.payWarnDateOld(text!, quote.months.first.shortLabel),
        );
        break;
      }
      if (_hasRealPhoto) {
        final other = PaymentProofChecks.otherAccountOnReceipt(
          ocrText: ocrText,
          selected: selectedAcc,
          accounts: accounts,
        );
        if (other != null) {
          final name =
              '${other.bankName} ${BankAccountNumber.display(other.accountNumberMasked)}';
          warn(
            l10n.payWarnOtherAccount(name),
            actionLabel: l10n.paySwitchAccountBtn(name),
            onAction: () =>
                setState(() => _draft.selectedBankAccountId = other.id),
          );
        }
      }
    }
    if (valid && transferred > quote.exactTransferIdr) {
      notices.add((
        text: l10n.payOverpaid(
          RupiahFormatter.format(transferred - quote.exactTransferIdr),
        ),
        tone: SemanticTone.success,
        actionLabel: null,
        onAction: null,
      ));
    }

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
          if (needsUnknownConfirm) ...<Widget>[
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey<String>('confirm_unknown_receipt_checkbox'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(
                  () => _confirmedUnknownReceipt = !_confirmedUnknownReceipt,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: <Widget>[
                      Checkbox(
                        value: _confirmedUnknownReceipt,
                        onChanged: (v) => setState(
                          () => _confirmedUnknownReceipt = v ?? false,
                        ),
                      ),
                      const Expanded(
                        child: Text(
                          'Saya yakin ini bukti transfer',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
          AppPrimaryButton(
            key: const ValueKey<String>('submit_proof_btn'),
            label: _isBatch
                ? l10n.sendBatchReceiptsBtn(batch.length)
                : l10n.paySubmitBtn,
            icon: Icons.send_outlined,
            backgroundColor: AppColors.accent,
            foregroundColor: AppColors.accentInk,
            onPressed: canSubmit
                ? () => _submit(
                    quote: quote,
                    bankAccountId: selectedAcc.id,
                    transferredIdr: transferred,
                    ocrText: ocrText,
                    proofCheckScore: likeness?.score,
                    proofCheckVerdict: likeness?.verdict.apiValue,
                    proofCheckReasons: likeness?.reasons,
                  )
                : null,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _monthPicker(unpaid.length, quote, pendingNote),
            const SizedBox(height: 16),
            _bankPicker(accounts, selectedAcc),
            const SizedBox(height: 12),
            _nominalCard(quote, selectedAcc, house),
            const SizedBox(height: 12),
            _proofCard(
              house: house,
              quote: quote,
              hasProof: hasProof,
              valid: valid,
              parsed: parsed,
              transferred: transferred,
              notices: notices,
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoPage(Key key, String message) => WargaShell(
    nav: widget.nav,
    title: context.l10n.payDuesTitle,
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

  Widget _sectionLabel(String text, int step) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: <Widget>[
        _StepBadge(step),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _monthPicker(int unpaidCount, _PayQuote quote, String? pendingNote) {
    final l10n = context.l10n;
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
    final isCustom =
        _draft.customMonths != null && _customMonths(_unpaidMonths()) != null;
    final selected = isCustom ? -1 : quote.months.length;
    final hasDisabled = chips.any((c) => !c.enabled);
    final unpaid = _unpaidMonths();
    final nowMonth = BillingMonth.fromWib(widget.repository.nowWib);
    final prior = unpaid.where((m) => m.isBefore(nowMonth)).toList();
    final untilNow = unpaid.where((m) => !m.isAfter(nowMonth)).toList();
    final picked = quote.months.toSet();
    final skipped = quote.months.isEmpty
        ? const <BillingMonth>[]
        : unpaid
              .where(
                (m) => m.isBefore(quote.months.first) && !picked.contains(m),
              )
              .toList();
    final wanted = isCustom
        ? _draft.customMonths!.where(unpaid.contains).length
        : quote.months.length;
    final leftover = wanted - quote.months.length;
    bool sameAs(List<BillingMonth> ms) =>
        isCustom &&
        quote.months.length == math.min(ms.length, _maxMonthsPerTransfer) &&
        quote.months.every(ms.contains);
    Widget quickChip(String key, String label, List<BillingMonth> ms) =>
        ChoiceChip(
          key: ValueKey<String>(key),
          label: Text(label),
          selected: sameAs(ms),
          onSelected: (_) => setState(() {
            _draft.pickMonths(ms);
            _autofillAmount();
          }),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionLabel(l10n.payMonthsLabel, 1),
        // Equal-height chips that grow together when a label wraps.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final (i, chip) in chips.indexed) ...<Widget>[
                if (i != 0) const SizedBox(width: 8),
                Expanded(
                  child: _MonthCountChip(
                    key: ValueKey<String>('pay_months_${_monthOptions[i]}'),
                    label: l10n.payMonthsChip(chip.count),
                    selected: chip.enabled && chip.count == selected,
                    onTap: chip.enabled
                        ? () => setState(() {
                            _draft.monthCount = chip.count;
                            _draft.customMonths = null;
                            _autofillAmount();
                          })
                        : null,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (prior.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              quickChip(
                'pay_quick_legacy',
                l10n.lmQuickPayLegacy(prior.length),
                prior,
              ),
              if (untilNow.length > prior.length)
                quickChip(
                  'pay_quick_until_now',
                  l10n.lmQuickPayUntilNow(untilNow.length),
                  untilNow,
                ),
            ],
          ),
        ],
        if (isCustom && quote.months.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            quote.months.map((m) => m.shortLabel).join(', '),
            key: const ValueKey<String>('pay_custom_months'),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ],
        if (skipped.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            l10n.lmSkipWarning(
              skipped.take(3).map((m) => m.shortLabel).join(', ') +
                  (skipped.length > 3 ? ', …' : ''),
            ),
            key: const ValueKey<String>('pay_skip_warning'),
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              color: AppColors.warningText,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (leftover > 0) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            l10n.lmSplitInfo(leftover),
            key: const ValueKey<String>('pay_split_info'),
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              color: AppColors.textSecondary,
            ),
          ),
        ],
        if (hasDisabled || pendingNote != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            '${hasDisabled ? l10n.payMonthsNotIssued(unpaidCount) : ''}'
            '${hasDisabled && pendingNote != null ? ' ' : ''}'
            '${pendingNote ?? ''}',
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

  /// Destination accounts as cards: one per row on a phone so the full
  /// account number and holder name fit, two per row when the screen is
  /// wide enough for both.
  Widget _bankPicker(List<BankAccount> accounts, BankAccount selectedAcc) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionLabel(context.l10n.payBankLabel, 2),
        LayoutBuilder(
          builder: (context, constraints) {
            final perRow = accounts.length > 1 && constraints.maxWidth >= 560
                ? 2
                : 1;
            final rows = <List<BankAccount>>[
              for (var i = 0; i < accounts.length; i += perRow)
                accounts.sublist(
                  i,
                  i + perRow > accounts.length ? accounts.length : i + perRow,
                ),
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final (r, row) in rows.indexed) ...<Widget>[
                  if (r != 0) const SizedBox(height: 8),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (final (i, acc) in row.indexed) ...<Widget>[
                          if (i != 0) const SizedBox(width: 8),
                          Expanded(
                            child: _bankCard(acc, acc.id == selectedAcc.id),
                          ),
                        ],
                        if (row.length < perRow) ...<Widget>[
                          const SizedBox(width: 8),
                          const Expanded(child: SizedBox.shrink()),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _bankCard(BankAccount acc, bool isSelected) {
    final l10n = context.l10n;
    final last4 = PaymentProofChecks.lastFourDigits(acc);
    final copyDigits = BankAccountNumber.digitsOf(acc.accountNumberMasked);
    // Only a full number is worth copying; a masked "•••• 4821" is not.
    final canCopy =
        copyDigits.length >= 6 &&
        !RegExp(r'[*xX•·]').hasMatch(acc.accountNumberMasked);
    // Show the whole number when it is known, so warga can read it off the
    // screen; only a masked number falls back to its last four digits.
    final accountLabel = canCopy
        ? BankAccountNumber.display(acc.accountNumberMasked)
        : last4 == null
        ? acc.accountNumberMasked
        : '··$last4';
    final radius = BorderRadius.circular(AppSpacing.r(14));
    return AppPressable(
      key: ValueKey<String>('pay_bank_${acc.id}'),
      onTap: () => setState(() => _draft.selectedBankAccountId = acc.id),
      borderRadius: radius,
      child: Semantics(
        selected: isSelected,
        button: true,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: radius,
            border: Border.all(
              color: isSelected ? AppColors.primary : AppColors.border,
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 18,
                color: isSelected ? AppColors.primary : AppColors.textMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '${acc.bankName} $accountLabel',
                      key: ValueKey<String>('pay_bank_number_${acc.id}'),
                      style: AppTypography.title(
                        15,
                        weight: FontWeight.w700,
                      ).copyWith(fontFeatures: AppTypography.tabular),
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
              if (canCopy) ...<Widget>[
                const SizedBox(width: 4),
                IconButton(
                  key: ValueKey<String>('pay_copy_account_${acc.id}'),
                  tooltip: l10n.payCopyAccountTooltip,
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    Clipboard.setData(ClipboardData(text: copyDigits));
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(l10n.payAccountCopied(acc.bankName)),
                        ),
                      );
                  },
                  style: IconButton.styleFrom(
                    fixedSize: const Size(34, 34),
                    minimumSize: const Size(34, 34),
                    padding: EdgeInsets.zero,
                    backgroundColor: AppColors.surface,
                    foregroundColor: AppColors.textPrimary,
                    side: BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        AppSpacing.buttonRadius,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 16),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _nominalCard(_PayQuote quote, BankAccount acc, House house) {
    final l10n = context.l10n;
    final exact = quote.exactTransferIdr;
    final monthsLabel = quote.months.length > 1
        ? '${quote.months.first.shortLabel} – ${quote.months.last.shortLabel}'
        : quote.months.first.shortLabel;
    final muted = TextStyle(fontSize: 14, color: AppColors.textOnDarkMuted);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.darkInk,
        borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
        boxShadow: AppShadows.heroDark,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              Text(
                l10n.payExactNominalLabel,
                style: muted.copyWith(fontWeight: FontWeight.w600),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: AppColors.darkSurfaceSecondary,
                  borderRadius: BorderRadius.circular(AppSpacing.pill),
                ),
                child: Text(
                  monthsLabel,
                  key: const ValueKey<String>('pay_months_label'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    RupiahFormatter.format(exact),
                    key: const ValueKey<String>('pay_exact_nominal'),
                    style: AppTypography.displayAmount(
                      color: AppColors.amountOnDark,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const ValueKey<String>('pay_copy_nominal_btn'),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  Clipboard.setData(ClipboardData(text: exact.toString()));
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          l10n.payCopied(RupiahFormatter.format(exact)),
                        ),
                      ),
                    );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.accentInk,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: Text(l10n.payCopyBtn),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 2,
            children: <Widget>[
              Text(
                l10n.payDestination(acc.bankName, acc.holderName),
                style: muted,
              ),
              Text(
                l10n.payUniqueCode('${house.uniqueCode}'),
                style: muted.copyWith(
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          if (house.creditBalanceIdr > 0) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              l10n.payCreditApplied(
                RupiahFormatter.format(house.creditBalanceIdr),
              ),
              style: muted,
            ),
          ],
        ],
      ),
    );
  }

  /// One proof source (Galeri / Kamera / Banyak): icon over label.
  Widget _sourceTile({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
  }) {
    final enabled = onTap != null;
    final radius = BorderRadius.circular(AppSpacing.buttonRadius);
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        key: key,
        borderRadius: radius,
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap();
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                icon,
                size: 20,
                color: enabled ? AppColors.textPrimary : AppColors.textMuted,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: enabled ? AppColors.textPrimary : AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _proofCard({
    required House house,
    required _PayQuote quote,
    required bool hasProof,
    required bool valid,
    required ParsedOcrTransfer parsed,
    required int transferred,
    required List<_PayNotice> notices,
  }) {
    final l10n = context.l10n;
    final statusText = _ocrStatusText(parsed.status, realPhoto: _hasRealPhoto);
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
            ? l10n.payDateUnread
            : WibDateTime.formatDayMonthYear(widget.repository.nowWib));

    return AppSurfaceCard(
      key: const ValueKey<String>('pay_proof_card'),
      borderColor: AppColors.accent,
      borderWidth: 1.5,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const _StepBadge(3),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.payProofTitle,
                  style: AppTypography.title(16, weight: FontWeight.w700),
                ),
              ),
              if (!valid)
                StatusPill(
                  label: l10n.payNeedsAction,
                  tone: SemanticTone.warning,
                  showIcon: false,
                ),
            ],
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: _sourceTile(
                    key: const ValueKey<String>('upload_pick_gallery_btn'),
                    icon: Icons.photo_library_outlined,
                    label: l10n.payGalleryBtn,
                    onTap: _isScanning
                        ? null
                        : () => _acquireProof(fromCamera: false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _sourceTile(
                    key: const ValueKey<String>('upload_take_photo_btn'),
                    icon: Icons.photo_camera_outlined,
                    label: l10n.payCameraBtn,
                    onTap: _isScanning
                        ? null
                        : () => _acquireProof(fromCamera: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _sourceTile(
                    key: const ValueKey<String>('upload_pick_multi_btn'),
                    icon: Icons.collections_outlined,
                    label: _isBatch
                        ? l10n.payManyCount(_draft.batchReceipts.length)
                        : l10n.payManyBtn,
                    onTap: _isScanning ? null : _acquireMultipleProofs,
                  ),
                ),
              ],
            ),
          ),
          if (_isScanning) ...<Widget>[
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.payScanning,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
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
              house: house,
              hasProof: hasProof,
              tone: hasProof ? ocrTone : SemanticTone.danger,
              details: !hasProof
                  ? l10n.payNoProofYet
                  : parsed.amountIdr != null
                  ? l10n.payOcrDetails(
                      RupiahFormatter.format(parsed.amountIdr!),
                      dateLabel,
                      parsed.referenceNumber ?? '-',
                      statusText,
                    )
                  : l10n.payOcrUnread,
              statusText: statusText,
              transferred: transferred,
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 8,
              runSpacing: 2,
              children: <Widget>[
                Text(
                  l10n.payAmountLabel,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  l10n.payMinAmount(
                    RupiahFormatter.format(quote.minTransferIdr),
                  ),
                  key: const ValueKey<String>('pay_min_amount_label'),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey<String>('pay_transfer_amount_field'),
              controller: _amountController,
              keyboardType: TextInputType.number,
              inputFormatters: const <TextInputFormatter>[
                PastedRupiahDecimalFormatter(),
                RupiahInputFormatter(),
              ],
              onChanged: (_) => setState(() => _draft.amountEdited = true),
              style: AppTypography.amount(
                fontSize: 18,
                color: AppColors.textPrimary,
              ),
              decoration: InputDecoration(
                prefixIcon: Padding(
                  padding: const EdgeInsets.only(left: 16, right: 8),
                  child: Text(
                    'Rp',
                    style: AppTypography.amount(color: AppColors.textPrimary),
                  ),
                ),
                prefixIconConstraints: const BoxConstraints(),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.inputRadius),
                  borderSide: BorderSide(color: AppColors.primary, width: 1.5),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.inputRadius),
                  borderSide: BorderSide(color: AppColors.primary, width: 2),
                ),
              ),
            ),
          ],
          for (final n in notices) ...<Widget>[
            const SizedBox(height: 8),
            _noticeRow(n),
          ],
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey<String>('pay_note_field'),
            controller: _noteController,
            inputFormatters: AppInputFormatters.note,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              isDense: true,
              hintMaxLines: 3,
              hintText: l10n.payNoteHint,
              filled: true,
              fillColor: AppColors.surfaceSubtle,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.inputRadius),
                borderSide: BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.inputRadius),
                borderSide: BorderSide(color: AppColors.border),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "Bukti terlampir · Lihat" row: thumbnail, OCR details, remove (✕).
  Widget _evidenceRow({
    required House house,
    required bool hasProof,
    required SemanticTone tone,
    required String details,
    required String statusText,
    required int transferred,
  }) {
    final l10n = context.l10n;
    final (bg, border, fg) = _toneColors(tone);
    final bytes = _draft.proofBytes;
    void openViewer() => AppPhotoViewerDialog.show(
      context,
      items: <PhotoGalleryItem>[
        PhotoGalleryItem(
          title: l10n.payProofLabel(house.displayLabel),
          subtitle: l10n.payProofAmountSubtitle(
            RupiahFormatter.format(transferred),
          ),
          imageBytes: bytes,
          badgeLabel: statusText,
          badgeTone: tone,
          accentIcon: Icons.receipt_long_rounded,
        ),
      ],
    );

    return Container(
      key: const ValueKey<String>('pay_evidence_row'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.r(12)),
        border: Border.all(color: border),
      ),
      child: Row(
        children: <Widget>[
          if (hasProof) ...<Widget>[
            AppPressable(
              key: const ValueKey<String>('pay_proof_thumb'),
              onTap: bytes == null ? null : openViewer,
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 48,
                height: 56,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: bytes != null
                            ? Image.memory(
                                bytes,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => _thumbPlaceholder(),
                              )
                            : _thumbPlaceholder(),
                      ),
                    ),
                    Positioned(
                      right: 3,
                      bottom: 3,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: AppColors.darkInk,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.zoom_in_rounded,
                          size: 12,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
          ] else ...<Widget>[
            Icon(Icons.error_outline_rounded, size: 18, color: fg),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (hasProof)
                  Row(
                    children: <Widget>[
                      Icon(Icons.check_circle_rounded, size: 16, color: fg),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            text: '${l10n.payProofAttached} · ',
                            children: <InlineSpan>[
                              TextSpan(
                                text: l10n.payProofView,
                                style: const TextStyle(
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ],
                          ),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: fg,
                          ),
                        ),
                      ),
                    ],
                  ),
                if (hasProof) const SizedBox(height: 2),
                Text(
                  details,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: hasProof ? FontWeight.w600 : FontWeight.w700,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
          if (_hasRealPhoto)
            IconButton(
              key: const ValueKey<String>('rescan_ocr_btn'),
              tooltip: l10n.payRescanOcr,
              visualDensity: VisualDensity.compact,
              onPressed: _isScanning ? null : _rescanOcr,
              icon: Icon(Icons.refresh_rounded, size: 18, color: fg),
            ),
          if (hasProof)
            IconButton(
              key: const ValueKey<String>('pay_clear_proof_btn'),
              tooltip: l10n.payRemoveProof,
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(backgroundColor: AppColors.surface),
              onPressed: _isScanning ? null : _removeProof,
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: AppColors.textPrimary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _thumbPlaceholder() => ColoredBox(
    color: AppColors.surface,
    child: Icon(Icons.receipt_long_rounded, color: AppColors.successText),
  );

  Widget _noticeRow(_PayNotice notice) {
    final (bg, border, fg) = _toneColors(notice.tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.r(12)),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            notice.text,
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
          if (notice.actionLabel != null)
            TextButton(
              key: const ValueKey<String>('pay_notice_action_btn'),
              style: TextButton.styleFrom(
                foregroundColor: fg,
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: notice.onAction,
              child: Text(
                notice.actionLabel!,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
        ],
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
    final l10n = context.l10n;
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
                l10n.payBatchTotal(batch.length),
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
                    ? l10n.payBatchMinMet(
                        RupiahFormatter.format(quote.minTransferIdr),
                      )
                    : l10n.payBatchShort(RupiahFormatter.format(-diff)),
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
                  color: batch[i].ocrStatusLabel == _statusFailed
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
                              l10n.payBatchReceiptTitle(
                                i + 1,
                                batch[i].ocrDateText ?? l10n.payBatchDateAuto,
                                _receiptStatusText(batch[i].ocrStatusLabel),
                              ),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              batch[i].ocrAmountIdr != null
                                  ? l10n.payBatchOcrAmount(
                                      RupiahFormatter.format(
                                        batch[i].ocrAmountIdr!,
                                      ),
                                    )
                                  : l10n.payBatchOcrUnread,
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
                        tooltip: l10n.payBatchRemove,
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
                      labelText: l10n.fieldReceiptAmount,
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
            color: selected ? AppColors.primary : AppColors.cardBorder,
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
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
                      textAlign: TextAlign.center,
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
      ),
    );
  }
}

/// Numbered dot that turns the Bayar page into three visible steps.
class _StepBadge extends StatelessWidget {
  const _StepBadge(this.step);

  final int step;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: 24,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.primary,
          shape: BoxShape.circle,
        ),
        child: Text(
          '$step',
          style: AppTypography.amount(
            fontSize: 14,
          ).copyWith(color: AppColors.onPrimary, height: 1),
        ),
      ),
    );
  }
}

/// Compact year switch on the dark Tagihan hero.
class _HeroYearTab extends StatelessWidget {
  const _HeroYearTab({
    super.key,
    required this.year,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final int year;

  /// Unpaid months in an earlier year (ML-21), shown as a small red count.
  final int badgeCount;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(999),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: selected ? AppColors.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '$year',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      fontFeatures: AppTypography.tabular,
                      color: selected
                          ? AppColors.accentInk
                          : AppColors.textOnDarkMuted,
                    ),
                  ),
                  if (badgeCount > 0) ...<Widget>[
                    const SizedBox(width: 4),
                    Container(
                      key: ValueKey<String>('tagihan_year_badge_$year'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.dangerText,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$badgeCount',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

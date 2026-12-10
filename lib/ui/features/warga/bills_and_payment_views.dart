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

/// Shared state connecting `PayDuesView` -> `UploadProofView`.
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

/// Bayar.dc.html: Quick 1/3/6/12 month chips (cross-year oldest first),
/// bank selector, and exact unique transfer nominal with 1-tap copy.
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

class _PayDuesViewState extends State<PayDuesView> {
  int _selectedMonthCount = 1;
  late String _selectedAccountId;

  @override
  void initState() {
    super.initState();
    _selectedAccountId = widget.draft.selectedBankAccountId;
  }

  List<BillingMonth> _oldestUnpaidMonths(int count) {
    final house = widget.repository.currentHouse;
    final unpaidMonths =
        widget.repository.bills
            .where(
              (b) =>
                  b.houseId == house.id &&
                  b.status != BillStatus.paid &&
                  b.status != BillStatus.exempt,
            )
            .map((b) => b.month)
            .toSet()
            .toList()
          ..sort();
    return unpaidMonths.take(count).toList();
  }

  @override
  Widget build(BuildContext context) {
    final house = widget.repository.currentHouse;
    final months = _oldestUnpaidMonths(_selectedMonthCount);
    final subtotal = widget.repository.bills
        .where(
          (b) =>
              b.houseId == house.id &&
              months.contains(b.month) &&
              b.status != BillStatus.paid &&
              b.status != BillStatus.exempt,
        )
        .fold<int>(0, (s, b) => s + b.remainingIdr);
    final totalTransfer = widget.repository.billingEngine
        .computeUniqueTransferAmount(subtotalIdr: subtotal, house: house);

    final accounts = widget.repository.bankAccounts
        .where((a) => !a.isCashRegister && a.isActive)
        .toList();
    final l10n = context.l10n;
    if (accounts.isEmpty) {
      // New complex without a transfer account yet (readiness card item).
      return WargaShell(
        nav: widget.nav,
        title: l10n.payDuesTitle,
        showBackButton: true,
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: AppSurfaceCard(
            key: const ValueKey<String>('pay_no_account_card'),
            padding: const EdgeInsets.all(18),
            child: Text(
              'Rekening tujuan transfer belum diisi pengurus. Sementara ini iuran dibayar tunai ke pengurus dan dicatat di aplikasi.',
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ),
      );
    }
    final selectedAcc = accounts.firstWhere(
      (a) => a.id == _selectedAccountId,
      orElse: () => accounts.first,
    );

    return WargaShell(
      nav: widget.nav,
      title: l10n.payDuesTitle,
      showBackButton: true,
      bottomAction: AppPrimaryButton(
        key: const ValueKey<String>('pay_to_upload_btn'),
        label: l10n.alreadyTransferredBtn,
        backgroundColor: AppColors.accent,
        foregroundColor: AppColors.accentInk,
        icon: Icons.upload_file_outlined,
        onPressed: totalTransfer <= 0
            ? null
            : () {
                widget.draft.updateDraft(
                  months: months,
                  bankAccountId: selectedAcc.id,
                  transferIdr: totalTransfer,
                );
                widget.nav.push(AppRoute.wargaUploadBukti);
              },
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text(
              'Pilih jumlah bulan (otomatis mulai bulan terlama)',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                for (final count in <int>[1, 3, 6, 12]) ...<Widget>[
                  if (count != 1) const SizedBox(width: 8),
                  Expanded(
                    child: _MonthCountChip(
                      key: ValueKey<String>('pay_months_$count'),
                      label: '$count bln',
                      selected: _selectedMonthCount == count,
                      onTap: () => setState(() => _selectedMonthCount = count),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            AppSurfaceCard(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Bulan yang dibayar',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    months.isEmpty
                        ? 'Tidak ada tunggakan'
                        : months.map((m) => m.shortLabel).join(' · '),
                    style: AppTypography.title(
                      months.length > 3 ? 16 : 21,
                      weight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Subtotal iuran: ${RupiahFormatter.format(subtotal)} · Kode unik rumah ${house.displayLabel}: +Rp${house.uniqueCode}',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Rekening tujuan komplek',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (final (i, acc) in accounts.indexed) ...<Widget>[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppPressable(
                  onTap: () => setState(() => _selectedAccountId = acc.id),
                  borderRadius: BorderRadius.circular(AppSpacing.r(18)),
                  child: AppSurfaceCard(
                    borderColor: acc.id == _selectedAccountId
                        ? AppColors.primary
                        : AppColors.border,
                    borderWidth: acc.id == _selectedAccountId ? 2 : 1,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 16,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          acc.id == _selectedAccountId
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 22,
                          color: acc.id == _selectedAccountId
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
                ),
              ),
            ],
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
              decoration: BoxDecoration(
                color: AppColors.darkInk,
                borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
                boxShadow: AppShadows.heroDark,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Transfer persis nominal ini',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textOnDarkMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          RupiahFormatter.format(totalTransfer),
                          style: AppTypography.displayAmount(
                            color: AppColors.amountOnDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          Clipboard.setData(
                            ClipboardData(text: totalTransfer.toString()),
                          );
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Nominal ${RupiahFormatter.format(totalTransfer)} disalin.',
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
                    'Tujuan: ${selectedAcc.bankName} a.n. ${selectedAcc.holderName}',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textOnDarkMuted,
                    ),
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

/// W07-Upload-bukti: Reads transfer screenshot via ML Kit / OCR normalizer and submits proof.
class UploadProofView extends StatefulWidget {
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
  State<UploadProofView> createState() => _UploadProofViewState();
}

class _UploadProofViewState extends State<UploadProofView> {
  final TextEditingController _noteController = TextEditingController();

  /// Demo-only shortcut: lets the pilot demo submit without a real photo.
  /// In production a real photo (camera/gallery) is always required.
  late bool _proofAttached = widget.repository.isDemoMode;
  bool _isScanning = false;
  bool _isSubmitting = false;
  int _batchReceiptCounter = 0;
  Uint8List? _capturedBytes;

  /// Hash bukti dihitung di isolate saat foto diambil (audit #19).
  ImageSignatures? _capturedSignatures;
  String? _capturedFilePath;
  String? _ocrRawText;
  String? _mediaError;

  // Multi-receipt batch OCR mode (`#13`): select up to 10 receipts at once.
  final List<ReceiptProofItem> _batchReceipts = <ReceiptProofItem>[];
  final Map<String, TextEditingController> _batchAmountControllers =
      <String, TextEditingController>{};

  @override
  void dispose() {
    _noteController.dispose();
    for (final ctrl in _batchAmountControllers.values) {
      ctrl.dispose();
    }
    super.dispose();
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
      final existingHashes = <String>{for (final r in _batchReceipts) r.sha256};
      var duplicatesSkipped = 0;
      for (final res in results) {
        if (_batchReceipts.length >= 10) break;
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
        final statusLabel = switch (parsed.status) {
          OcrTransferStatus.succeeded => 'Berhasil',
          OcrTransferStatus.inProgress => 'Dalam proses',
          OcrTransferStatus.failed => 'Gagal',
          OcrTransferStatus.unknown => 'Perlu cek manual',
        };
        final item = ReceiptProofItem(
          id: id,
          imageBytes: res.bytes,
          sha256: sha,
          ocrAmountIdr: ocrAmount,
          userAmountIdr: ocrAmount ?? 0,
          ocrDateText: parsed.dateText,
          bankReference: parsed.referenceNumber,
          ocrStatusLabel: statusLabel,
        );
        _batchReceipts.add(item);
        _batchAmountControllers[id] = TextEditingController(
          text: ocrAmount != null
              ? RupiahFormatter.formatDigits(ocrAmount)
              : '',
        );
      }
      setState(() {
        if (_batchReceipts.isNotEmpty) {
          // Isolate batch mode from any previous single-receipt capture.
          _capturedBytes = null;
          _capturedSignatures = null;
          _capturedFilePath = null;
          _ocrRawText = null;
        }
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
      _batchReceipts.removeWhere((r) => r.id == id);
      _batchAmountControllers.remove(id)?.dispose();
    });
  }

  void _updateBatchAmount(String id, String text) {
    final amount = RupiahFormatter.parseDigits(text);
    final idx = _batchReceipts.indexWhere((r) => r.id == id);
    if (idx < 0) return;
    setState(() {
      _batchReceipts[idx] = _batchReceipts[idx].copyWith(userAmountIdr: amount);
    });
  }

  Future<void> _acquireProof({required bool fromCamera}) async {
    if (_isScanning) return;
    setState(() {
      _isScanning = true;
      _mediaError = null;
    });
    try {
      final result = fromCamera
          ? await widget.repository.mediaOcrService.capturePhoto(runOcr: true)
          : await widget.repository.mediaOcrService.pickImageFromGallery(
              runOcr: true,
            );
      if (!mounted) return;
      if (result == null) {
        setState(() => _isScanning = false);
        return;
      }
      final signatures = await ImageHasher.computeSignatures(result.bytes);
      if (!mounted) return;
      setState(() {
        // Switching to single-receipt mode: clear any batch receipts so both modes never conflict.
        if (_batchReceipts.isNotEmpty) {
          for (final ctrl in _batchAmountControllers.values) {
            ctrl.dispose();
          }
          _batchAmountControllers.clear();
          _batchReceipts.clear();
        }
        _capturedBytes = result.bytes;
        _capturedSignatures = signatures;
        _capturedFilePath = result.filePath;
        _ocrRawText = result.ocrRawText ?? '';
        _proofAttached = true;
        _isScanning = false;
      });
    } on MediaOcrException catch (e) {
      if (!mounted) return;
      setState(() {
        _isScanning = false;
        _mediaError = e.message;
      });
    }
  }

  Future<void> _rescanOcr() async {
    if (_isScanning) return;
    final bytes = _capturedBytes;
    if (bytes == null) return;
    setState(() {
      _isScanning = true;
      _mediaError = null;
    });
    try {
      final text = await widget.repository.mediaOcrService.recognizeText(
        imageBytes: bytes,
        filePath: _capturedFilePath,
      );
      if (!mounted) return;
      setState(() {
        _ocrRawText = text;
        _isScanning = false;
      });
    } on MediaOcrException catch (e) {
      if (!mounted) return;
      setState(() {
        _isScanning = false;
        _mediaError = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final house = widget.repository.currentHouse;
    final draft = widget.draft;
    final hasRealPhoto = _capturedBytes != null;
    final hasProof =
        hasRealPhoto || (widget.repository.isDemoMode && _proofAttached);
    final nowDateLabel = WibDateTime.formatDayMonthYear(
      widget.repository.nowWib,
    );
    final effectiveOcrText = hasRealPhoto
        ? (_ocrRawText ?? '')
        : 'Transfer Berhasil\nRp ${RupiahFormatter.formatDigits(draft.totalTransferIdr)}\n$nowDateLabel\nRef: 4482910';
    final parsed = BankOcrNormalizer.parse(effectiveOcrText);

    final amountMismatch =
        hasRealPhoto &&
        parsed.amountIdr != null &&
        parsed.amountIdr != draft.totalTransferIdr;
    final statusLabel = switch (parsed.status) {
      OcrTransferStatus.succeeded => 'Berhasil',
      OcrTransferStatus.inProgress => 'Dalam proses',
      OcrTransferStatus.failed => 'Gagal',
      OcrTransferStatus.unknown =>
        hasRealPhoto ? 'Perlu cek manual' : 'Berhasil',
    };
    final ocrTone = switch (parsed.status) {
      OcrTransferStatus.failed => SemanticTone.danger,
      OcrTransferStatus.inProgress => SemanticTone.warning,
      _ =>
        amountMismatch || (hasRealPhoto && parsed.amountIdr == null)
            ? SemanticTone.warning
            : SemanticTone.success,
    };

    final l10n = context.l10n;
    return WargaShell(
      nav: widget.nav,
      title: l10n.uploadProofTitle,
      showBackButton: true,
      bottomAction: AppPrimaryButton(
        key: const ValueKey<String>('submit_proof_btn'),
        label: _batchReceipts.isNotEmpty
            ? l10n.sendBatchReceiptsBtn(_batchReceipts.length)
            : l10n.sendProofBtn,
        icon: Icons.send_outlined,
        onPressed:
            _isScanning ||
                _isSubmitting ||
                (_batchReceipts.isNotEmpty
                    ? _batchReceipts.any((r) => r.userAmountIdr <= 0)
                    : !hasProof)
            ? null
            : () {
                setState(() => _isSubmitting = true);
                final hasDraftAcc = widget.repository.bankAccounts.any(
                  (a) => a.id == draft.selectedBankAccountId,
                );
                final fallbackAccId =
                    widget.repository.bankAccounts
                        .where((a) => !a.isCashRegister && a.isActive)
                        .map((a) => a.id)
                        .firstOrNull ??
                    widget.repository.bankAccounts
                        .map((a) => a.id)
                        .firstOrNull ??
                    draft.selectedBankAccountId;
                final targetAccId = hasDraftAcc
                    ? draft.selectedBankAccountId
                    : fallbackAccId;

                final res = _batchReceipts.isNotEmpty
                    ? widget.repository.submitBatchPayment(
                        house: house,
                        bankAccountId: targetAccId,
                        receipts: _batchReceipts,
                        selectedMonths: draft.selectedMonths,
                        note: _noteController.text.trim(),
                      )
                    : widget.repository.submitPayment(
                        house: house,
                        selectedMonths: draft.selectedMonths,
                        bankAccountId: targetAccId,
                        totalTransferIdr: draft.totalTransferIdr,
                        rawOcrText: effectiveOcrText,
                        proofImageBytes:
                            _capturedBytes ??
                            Uint8List.fromList(
                              utf8.encode(
                                '${house.id}-${draft.totalTransferIdr}-${DateTime.now().microsecondsSinceEpoch}',
                              ),
                            ),
                        proofSignatures: _capturedBytes != null
                            ? _capturedSignatures
                            : null,
                        note: _noteController.text.trim(),
                      );
                if (res.isSuccess) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Bukti terkirim! Status tagihan menunggu verifikasi.',
                      ),
                    ),
                  );
                  widget.nav.go(AppRoute.wargaHome);
                } else {
                  setState(() => _isSubmitting = false);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(res.errorOrNull!.message)),
                  );
                }
              },
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Rumah ${house.displayLabel} · ${draft.selectedMonths.map((m) => m.shortLabel).join(', ')}',
                    style: AppTypography.title(16, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Total transfer: ${RupiahFormatter.format(draft.totalTransferIdr)}',
                    style: AppTypography.amount(
                      fontSize: 14,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            AppSurfaceCard(
              borderColor: hasProof
                  ? AppColors.successBorder
                  : AppColors.border,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        Icons.document_scanner_outlined,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Bukti transfer & pemindai OCR',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (!hasRealPhoto && widget.repository.isDemoMode)
                        Switch.adaptive(
                          value: _proofAttached,
                          onChanged: (v) => setState(() => _proofAttached = v),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey<String>(
                            'upload_pick_gallery_btn',
                          ),
                          onPressed: _isScanning
                              ? null
                              : () => _acquireProof(fromCamera: false),
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 18,
                          ),
                          label: const Text('Galeri'),
                        ),
                      ),
                      const SizedBox(width: 8),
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
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('upload_pick_multi_btn'),
                      onPressed: _isScanning ? null : _acquireMultipleProofs,
                      icon: const Icon(Icons.collections_outlined, size: 18),
                      label: Text(
                        _batchReceipts.isEmpty
                            ? 'Upload Banyak Struk Sekaligus (Maks. 10)'
                            : 'Tambah Struk Lagi (${_batchReceipts.length}/10)',
                      ),
                    ),
                  ),
                  if (_batchReceipts.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 12),
                    Builder(
                      builder: (context) {
                        final combinedTotal = _batchReceipts.fold<int>(
                          0,
                          (sum, r) => sum + r.userAmountIdr,
                        );
                        final diff = combinedTotal - draft.totalTransferIdr;
                        final matchLabel = diff == 0
                            ? 'Total pas dengan tagihan'
                            : diff > 0
                            ? 'Lebih ${RupiahFormatter.format(diff)} (masuk saldo deposit)'
                            : 'Kurang ${RupiahFormatter.format(-diff)} dari tagihan';
                        final matchTone = diff >= 0
                            ? SemanticTone.success
                            : SemanticTone.warning;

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
                                    'Paket Gabungan (${_batchReceipts.length} Struk)',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    RupiahFormatter.format(combinedTotal),
                                    style: AppTypography.amount(
                                      fontSize: 18,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  StatusPill(
                                    label: matchLabel,
                                    tone: matchTone,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            for (var i = 0; i < _batchReceipts.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Row(
                                        children: <Widget>[
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            child: Image.memory(
                                              _batchReceipts[i].imageBytes,
                                              width: 44,
                                              height: 44,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) =>
                                                  Container(
                                                    width: 44,
                                                    height: 44,
                                                    color: AppColors.border,
                                                    child: const Icon(
                                                      Icons.receipt_long,
                                                      size: 20,
                                                    ),
                                                  ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: <Widget>[
                                                Text(
                                                  'Struk #${i + 1} · ${_batchReceipts[i].ocrDateText ?? 'Tanggal otomatis'}',
                                                  style: const TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                Text(
                                                  _batchReceipts[i]
                                                              .ocrAmountIdr !=
                                                          null
                                                      ? 'OCR: ${RupiahFormatter.format(_batchReceipts[i].ocrAmountIdr!)}'
                                                      : 'Nominal tidak terbaca · isi manual',
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    color:
                                                        _batchReceipts[i]
                                                            .wasManuallyEdited
                                                        ? AppColors.warningText
                                                        : AppColors
                                                              .textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Hapus struk',
                                            icon: const Icon(
                                              Icons.close_rounded,
                                              size: 18,
                                            ),
                                            onPressed: () =>
                                                _removeBatchReceipt(
                                                  _batchReceipts[i].id,
                                                ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      TextField(
                                        controller:
                                            _batchAmountControllers[_batchReceipts[i]
                                                .id],
                                        keyboardType: TextInputType.number,
                                        inputFormatters:
                                            const <TextInputFormatter>[
                                              RupiahInputFormatter(),
                                            ],
                                        onChanged: (v) => _updateBatchAmount(
                                          _batchReceipts[i].id,
                                          v,
                                        ),
                                        decoration: InputDecoration(
                                          isDense: true,
                                          labelText:
                                              context.l10n.fieldReceiptAmount,
                                          prefixText: 'Rp ',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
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
                            style: TextStyle(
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
                  if (hasRealPhoto) ...<Widget>[
                    const SizedBox(height: 12),
                    AppPhotoThumbnail(
                      height: 180,
                      imageBytes: _capturedBytes,
                      label: 'Bukti transfer ${house.displayLabel}',
                      subtitle: 'Ketuk untuk perbesar bukti',
                      badgeLabel: 'Lampiran',
                      onTap: () => AppPhotoViewerDialog.show(
                        context,
                        items: <PhotoGalleryItem>[
                          PhotoGalleryItem(
                            title: 'Bukti transfer ${house.displayLabel}',
                            subtitle:
                                'Total ${RupiahFormatter.format(draft.totalTransferIdr)}',
                            imageBytes: _capturedBytes,
                            badgeLabel: statusLabel,
                            badgeTone: ocrTone,
                            accentIcon: Icons.receipt_long_rounded,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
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
                          style: AppButtonStyles.destructiveText(),
                          onPressed: _isScanning
                              ? null
                              : () => setState(() {
                                  _capturedBytes = null;
                                  _capturedSignatures = null;
                                  _capturedFilePath = null;
                                  _ocrRawText = null;
                                  _mediaError = null;
                                }),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                          ),
                          label: const Text('Hapus foto'),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (hasProof) ...<Widget>[
                    StatusPill(
                      label: parsed.amountIdr != null
                          ? '${RupiahFormatter.format(parsed.amountIdr!)} · ${parsed.dateText ?? (hasRealPhoto ? 'Tanggal tidak terbaca' : nowDateLabel)} · Ref ${parsed.referenceNumber ?? '-'} · $statusLabel'
                          : 'Teks nominal belum terbaca otomatis · Bendahara akan verifikasi manual',
                      tone: ocrTone,
                    ),
                    if (amountMismatch) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        'Perhatian: nominal OCR (${RupiahFormatter.format(parsed.amountIdr!)}) berbeda dengan tagihan (${RupiahFormatter.format(draft.totalTransferIdr)}).',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.warningText,
                        ),
                      ),
                    ],
                    if (hasRealPhoto &&
                        (_ocrRawText?.trim().isNotEmpty ?? false)) ...<Widget>[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(AppSpacing.r(10)),
                        ),
                        child: Text(
                          _ocrRawText!.trim(),
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      hasRealPhoto
                          ? 'Foto asli terlampir (${(_capturedBytes!.lengthInBytes / 1024).toStringAsFixed(0)} KB). Bendahara tetap mencocokkan dengan mutasi rekening.'
                          : 'Mode lampiran demo aktif. Ketuk Galeri atau Kamera untuk memindai bukti transfer asli.',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ] else
                    Text(
                      'Pilih screenshot dari galeri atau foto bukti transfer terlebih dahulu.',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.dangerText,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _noteController,
              inputFormatters: AppInputFormatters.note,
              decoration: InputDecoration(
                labelText: context.l10n.fieldNoteOptional,
                hintText: context.l10n.hintPayNextMonth,
              ),
            ),
          ],
        ),
      ),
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
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.onPrimary : AppColors.textPrimary;
    final radius = BorderRadius.circular(AppSpacing.buttonRadius);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.primary : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? AppColors.primary : AppColors.border,
            width: 1.2,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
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

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/engines/cashflow_analytics_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/cashflow_chart_card.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Kas.dc.html: Transparent complex treasury balance, bank/cash split,
/// prepaid dues separation, and recent verified expenses.
class ComplexCashView extends StatelessWidget {
  const ComplexCashView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final period = BillingMonth.fromWib(repository.nowWib);
    final futurePaidBillsIdr = repository.bills
        .where(
          (b) => b.status == BillStatus.paid && b.month.compareTo(period) > 0,
        )
        .fold<int>(0, (s, b) => s + b.amountIdr);
    final totalCreditBalanceIdr = repository.houses.fold<int>(
      0,
      (s, h) => s + h.creditBalanceIdr,
    );
    final summary = repository.financeEngine.summarizeFinances(
      accounts: repository.bankAccounts,
      transactions: repository.transactions,
      periodMonth: period,
      prepaidFutureDuesIdr: futurePaidBillsIdr + totalCreditBalanceIdr,
      config: repository.config,
    );
    final progress = repository.collectionProgressForMonth(period);
    final recentExpenses = repository.transactions
        .where((t) => t.type == TransactionType.expense && !t.isAccountTransfer)
        .toList();

    final s = AppStrings.current;
    return WargaShell(
      nav: nav,
      title: s.kasTitle,
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppDarkHero(
              dots: true,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    s.totalCashNow,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textOnDarkMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      RupiahFormatter.format(summary.totalBalanceIdr),
                      style: AppTypography.displayAmount(
                        fontSize: 30,
                        color: AppColors.amountOnDark,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: repository.bankAccounts.map((acc) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryDeep,
                          borderRadius: BorderRadius.circular(AppSpacing.pill),
                        ),
                        child: Text(
                          '${acc.bankName} · ${RupiahFormatter.formatCompact(acc.balanceIdr)}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: _FlowTile(
                    label: 'Masuk ${period.shortName}',
                    amountIdr: summary.incomeInPeriodIdr,
                    color: AppColors.successText,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _FlowTile(
                    label: 'Keluar ${period.shortName}',
                    amountIdr: summary.expenseInPeriodIdr,
                    color: AppColors.dangerText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            CashflowChartCard(
              report: const CashflowAnalyticsEngine().analyze(
                accounts: repository.bankAccounts,
                transactions: repository.transactions,
                bills: repository.bills,
                nowWib: repository.nowWib,
              ),
            ),
            const SizedBox(height: 12),
            AppSurfaceCard(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Status iuran ${period.fullName}',
                          style: AppTypography.title(
                            16,
                            weight: FontWeight.w700,
                          ),
                        ),
                      ),
                      AppPillButton(
                        label: 'Lihat semua',
                        trailingIcon: Icons.chevron_right_rounded,
                        onPressed: () => nav.push(AppRoute.wargaStatusRumah),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      StatusPill(
                        label: '${progress.paidCount} Lunas',
                        tone: SemanticTone.success,
                        icon: Icons.check_circle_outline,
                      ),
                      StatusPill(
                        label: '${progress.pendingCount} Menunggu',
                        tone: SemanticTone.warning,
                        icon: Icons.schedule,
                      ),
                      StatusPill(
                        label: '${progress.unpaidCount} Belum',
                        tone: SemanticTone.danger,
                        icon: Icons.error_outline,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      'Titipan iuran bulan depan: ${RupiahFormatter.format(summary.prepaidFutureDuesIdr)} (terpisah dari kas berjalan)',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        key: const ValueKey<String>('kas_reports_btn'),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: AppColors.surface,
                          foregroundColor: AppColors.primary,
                          side: BorderSide(color: AppColors.border, width: 1.2),
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AppSpacing.buttonRadius,
                            ),
                          ),
                          textStyle: TextStyle(
                            fontFamily: AppTypography.labelFont,
                            fontFamilyFallback: AppTheme.fontFamilyFallback,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: () => nav.push(AppRoute.wargaLaporan),
                        child: const Row(
                          children: <Widget>[
                            Icon(Icons.assessment_outlined, size: 18),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Laporan bulanan, tahunan & iuran tambahan',
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded, size: 20),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Pengeluaran terbaru (wajib lampir nota)',
              style: AppTypography.title(16, weight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            for (final tx in recentExpenses)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppSurfaceCard(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                  child: Row(
                    children: <Widget>[
                      AppTintedIcon(
                        icon: _expenseIcon(tx),
                        size: 40,
                        borderRadius: AppSpacing.r(8),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              tx.description,
                              style: AppTypography.title(
                                15.5,
                                weight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${tx.category} · ${WibDateTime.formatDayMonthYear(tx.txDateWib)}${tx.isWaitingSecondApproval ? ' · Menunggu persetujuan ketua' : ''}',
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.4,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        RupiahFormatter.format(tx.amountIdr),
                        style: AppTypography.amount(
                          fontSize: 15,
                          color: AppColors.dangerText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

IconData _expenseIcon(TransactionEntry tx) {
  final t = '${tx.category} ${tx.description}'.toLowerCase();
  if (t.contains('sampah') || t.contains('bersih')) {
    return Icons.delete_outline;
  }
  if (t.contains('listrik')) return Icons.bolt_outlined;
  if (t.contains('baik') || t.contains('pompa')) return Icons.build_outlined;
  if (t.contains('gaji') || t.contains('satpam')) return Icons.badge_outlined;
  return Icons.receipt_long_outlined;
}

class _FlowTile extends StatelessWidget {
  const _FlowTile({
    required this.label,
    required this.amountIdr,
    required this.color,
  });

  final String label;
  final int amountIdr;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AppSurfaceCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              RupiahFormatter.format(amountIdr),
              style: AppTypography.displayAmount(fontSize: 18, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// W11-Status-semua-rumah: House numbers grid ONLY (no Rupiah amounts shown),
/// filter chips (`Semua`, `Lunas`, `Menunggu`, `Belum`), exempt houses hidden.
class AllHousesStatusView extends StatefulWidget {
  const AllHousesStatusView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<AllHousesStatusView> createState() => _AllHousesStatusViewState();
}

class _AllHousesStatusViewState extends State<AllHousesStatusView> {
  String _filter = 'Semua';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final period = BillingMonth.fromWib(repo.nowWib);
    final me = repo.currentHouse;
    final activeHouses = repo.houses
        .where(
          (h) =>
              !h.isMergedChild &&
              !(h.status == HouseStatus.vacant &&
                  h.vacantFeeMode == VacantFeeMode.exempt),
        )
        .toList();
    final statusOf = <String, BillStatus>{
      for (final h in activeHouses)
        h.id: repo.houseStatusForMonth(h.id, period),
    };
    int countOf(BillStatus s) => statusOf.values.where((v) => v == s).length;
    final paid = countOf(BillStatus.paid);
    final pending = countOf(BillStatus.pendingVerification);
    final unpaid = activeHouses.length - paid - pending;
    final total = activeHouses.length;

    bool matchesFilter(BillStatus status) => switch (_filter) {
      'Lunas' => status == BillStatus.paid,
      'Menunggu' => status == BillStatus.pendingVerification,
      'Belum' =>
        status != BillStatus.paid && status != BillStatus.pendingVerification,
      _ => true,
    };
    final q = _query.trim().toUpperCase().replaceAll(' ', '');
    final filtered = activeHouses.where((h) {
      if (!matchesFilter(statusOf[h.id]!)) return false;
      if (q.isEmpty) return true;
      return h.displayLabel.toUpperCase().replaceAll(' ', '').contains(q);
    }).toList();

    final blocks = <String, List<House>>{};
    for (final h in activeHouses) {
      blocks.putIfAbsent(h.block, () => <House>[]).add(h);
    }
    final blockNames = blocks.keys.toList()..sort();

    final myStatus = statusOf[me.id];
    final myOwed = repo.bills
        .where((b) => b.houseId == me.id && b.month == period)
        .fold<int>(0, (s, b) => s + b.remainingIdr);
    final pct = total == 0 ? 0 : (paid * 100 / total).round();

    final l10n = context.l10n;
    return WargaShell(
      nav: widget.nav,
      title: l10n.allHousesStatusTitle,
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppDarkHero(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            HeroOverline('Periode ${period.label}'),
                            const SizedBox(height: 4),
                            Text(
                              l10n.housesPaidProgress(paid, total),
                              style: AppTypography.title(
                                22,
                                color: Colors.white,
                                weight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(
                        label: '$pct%',
                        tone: SemanticTone.success,
                        showIcon: false,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  AppProgressBar(value: total == 0 ? 0 : paid / total),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _HeroStat(
                          count: paid,
                          label: l10n.statusPaid,
                          dot: AppColors.onlineDot,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _HeroStat(
                          count: pending,
                          label: l10n.statusPendingShort,
                          dot: AppColors.accent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _HeroStat(
                          count: unpaid,
                          label: l10n.statusUnpaidTiny,
                          dot: AppColors.dangerBorder,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey<String>('status_search_field'),
              onChanged: (v) => setState(() => _query = v),
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                hintMaxLines: 2,
                hintText: context.l10n.hintSearchHouse(me.displayLabel),
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.pill),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.pill),
                  borderSide: BorderSide(color: AppColors.border),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text.rich(
              TextSpan(
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: AppColors.textSecondary,
                ),
                children: <InlineSpan>[
                  const TextSpan(
                    text:
                        'Hanya menampilkan nomor rumah dan status demi privasi warga. Rumah Anda (',
                  ),
                  TextSpan(
                    text: me.displayLabel,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const TextSpan(text: ') ditandai bingkai biru.'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children:
                  <(String, int)>[
                    ('Semua', total),
                    ('Lunas', paid),
                    ('Menunggu', pending),
                    ('Belum', unpaid),
                  ].map((f) {
                    final (name, n) = f;
                    return ChoiceChip(
                      key: ValueKey<String>('status_filter_$name'),
                      label: Text(
                        '$name ($n)',
                        style: name == 'Belum' && _filter != name
                            ? TextStyle(color: AppColors.dangerText)
                            : null,
                      ),
                      selected: _filter == name,
                      onSelected: (_) => setState(() => _filter = name),
                    );
                  }).toList(),
            ),
            if (myStatus != null) ...<Widget>[
              const SizedBox(height: 14),
              _MyHouseCard(
                label: me.displayLabel,
                status: myStatus,
                owedIdr: myOwed,
                onPay: () => widget.nav.go(AppRoute.wargaTagihan),
              ),
            ],
            const SizedBox(height: 14),
            for (final block in blockNames)
              if (filtered.any((h) => h.block == block))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppSurfaceCard(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                'Blok $block',
                                style: AppTypography.title(
                                  16,
                                  weight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              '${blocks[block]!.where((h) => statusOf[h.id] == BillStatus.paid).length}/${blocks[block]!.length} lunas',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        GridView.count(
                          crossAxisCount: 5,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 1.05,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          children: <Widget>[
                            for (final h in filtered.where(
                              (h) => h.block == block,
                            ))
                              _HouseTile(
                                label: h.displayLabel,
                                status: statusOf[h.id]!,
                                isMine: h.id == me.id,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            if (filtered.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'Tidak ada rumah yang cocok.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

(Color, Color, IconData) _statusColors(BillStatus status) => switch (status) {
  BillStatus.paid => (
    AppColors.successBg,
    AppColors.successText,
    Icons.check_circle,
  ),
  BillStatus.pendingVerification => (
    AppColors.warningBg,
    AppColors.warningText,
    Icons.watch_later,
  ),
  _ => (AppColors.dangerBg, AppColors.dangerText, Icons.cancel),
};

class _HeroStat extends StatelessWidget {
  const _HeroStat({
    required this.count,
    required this.label,
    required this.dot,
  });

  final int count;
  final String label;
  final Color dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
      decoration: BoxDecoration(
        color: AppColors.primaryDeep,
        borderRadius: BorderRadius.circular(AppSpacing.r(14)),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '$count',
                  style: AppTypography.displayAmount(
                    fontSize: 16,
                    color: Colors.white,
                  ),
                ),
                Text(
                  label,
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
    );
  }
}

class _MyHouseCard extends StatelessWidget {
  const _MyHouseCard({
    required this.label,
    required this.status,
    required this.owedIdr,
    required this.onPay,
  });

  final String label;
  final BillStatus status;
  final int owedIdr;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = _statusColors(status);
    final note = switch (status) {
      BillStatus.paid => 'Lunas bulan ini',
      BillStatus.pendingVerification => 'Menunggu verifikasi bendahara',
      _ => 'Belum bayar · ${RupiahFormatter.format(owedIdr)}',
    };
    final canPay =
        status != BillStatus.paid && status != BillStatus.pendingVerification;
    return AppSurfaceCard(
      key: const ValueKey<String>('status_my_house_card'),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(
        children: <Widget>[
          AppTintedIcon(
            icon: icon,
            size: 40,
            iconSize: 18,
            borderRadius: 999,
            backgroundColor: bg,
            iconColor: fg,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Rumah $label (Rumah Anda)',
                  style: AppTypography.title(15.5, weight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(note, style: TextStyle(fontSize: 14, color: fg)),
              ],
            ),
          ),
          if (canPay) ...<Widget>[
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: onPay,
              iconAlignment: IconAlignment.end,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.heroCta,
                foregroundColor: AppColors.heroCtaInk,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
                ),
                textStyle: AppButtonStyles.buttonText(fontSize: 14),
              ),
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: Text(context.l10n.payShort),
            ),
          ],
        ],
      ),
    );
  }
}

class _HouseTile extends StatelessWidget {
  const _HouseTile({
    required this.label,
    required this.status,
    required this.isMine,
  });

  final String label;
  final BillStatus status;
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = _statusColors(status);
    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.r(10)),
        border: isMine ? Border.all(color: AppColors.darkInk, width: 2) : null,
      ),
      // Label + icon shrink together on a tiny tile at large text, so the
      // whole house number stays visible.
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: AppTypography.mono(
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
              const SizedBox(height: 4),
              Icon(icon, size: 15, color: fg),
            ],
          ),
        ),
      ),
    );
  }
}

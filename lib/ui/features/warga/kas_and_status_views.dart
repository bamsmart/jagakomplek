import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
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
    final period = BillingMonth.fromDateTime(repository.nowWib);
    final summary = repository.financeEngine.summarizeFinances(
      accounts: repository.bankAccounts,
      transactions: repository.transactions,
      periodMonth: period,
      prepaidFutureDuesIdr: 400000,
      config: repository.config,
    );
    final progress = repository.collectionProgressForMonth(period);
    final recentExpenses = repository.transactions
        .where((t) => t.type == TransactionType.expense)
        .toList();

    return WargaShell(
      nav: nav,
      title: 'Kas komplek',
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.darkInk,
                borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Total kas komplek saat ini',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textOnDarkMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    RupiahFormatter.format(summary.totalBalanceIdr),
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: repository.bankAccounts.map((acc) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.darkSurfaceSecondary,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.darkBorder),
                        ),
                        child: Text(
                          '${acc.bankName} · ${RupiahFormatter.formatCompact(acc.balanceIdr)}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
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
                  child: AppSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Masuk Des',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          RupiahFormatter.format(summary.incomeInPeriodIdr),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.successText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Keluar Des',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          RupiahFormatter.format(summary.expenseInPeriodIdr),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.dangerText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            AppSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Expanded(
                        child: Text(
                          'Status iuran Desember',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => nav.push(AppRoute.wargaStatusRumah),
                        child: const Text('Lihat semua →'),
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
                      ),
                      StatusPill(
                        label: '${progress.pendingCount} Menunggu',
                        tone: SemanticTone.warning,
                      ),
                      StatusPill(
                        label: '${progress.unpaidCount} Belum',
                        tone: SemanticTone.danger,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Titipan iuran bulan depan: ${RupiahFormatter.format(summary.prepaidFutureDuesIdr)} (terpisah dari kas berjalan)',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('kas_reports_btn'),
                      onPressed: () => nav.push(AppRoute.wargaLaporan),
                      icon: const Icon(Icons.assessment_outlined, size: 18),
                      label: const Text(
                        'Laporan bulanan, tahunan & iuran tambahan',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Pengeluaran terbaru (wajib lampir nota)',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            for (final tx in recentExpenses)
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
                              tx.description,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${tx.category} · ${WibDateTime.formatDayMonthYear(tx.txDateWib)}${tx.isWaitingSecondApproval ? ' · Menunggu persetujuan ketua' : ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        RupiahFormatter.format(tx.amountIdr),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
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

  @override
  Widget build(BuildContext context) {
    final period = BillingMonth.fromDateTime(widget.repository.nowWib);
    final activeHouses = widget.repository.houses
        .where(
          (h) =>
              !h.isMergedChild &&
              !(h.status == HouseStatus.vacant &&
                  h.vacantFeeMode == VacantFeeMode.exempt),
        )
        .toList();

    final filtered = activeHouses.where((h) {
      final status = widget.repository.houseStatusForMonth(h.id, period);
      return switch (_filter) {
        'Lunas' => status == BillStatus.paid,
        'Menunggu' => status == BillStatus.pendingVerification,
        'Belum' => status == BillStatus.unpaid,
        _ => true,
      };
    }).toList();

    return WargaShell(
      nav: widget.nav,
      title: 'Status iuran semua rumah',
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Periode ${period.label} · Hanya menampilkan nomor rumah dan status.',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <String>['Semua', 'Lunas', 'Menunggu', 'Belum'].map((
                f,
              ) {
                return ChoiceChip(
                  key: ValueKey<String>('status_filter_$f'),
                  label: Text(f),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filtered.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemBuilder: (context, index) {
                final house = filtered[index];
                final status = widget.repository.houseStatusForMonth(
                  house.id,
                  period,
                );
                final (Color bg, Color fg, IconData icon) = switch (status) {
                  BillStatus.paid => (
                    AppColors.successBg,
                    AppColors.successText,
                    Icons.check,
                  ),
                  BillStatus.pendingVerification => (
                    AppColors.warningBg,
                    AppColors.warningText,
                    Icons.schedule,
                  ),
                  _ => (AppColors.dangerBg, AppColors.dangerText, Icons.close),
                };
                return Container(
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        house.displayLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: fg,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Icon(icon, size: 14, color: fg),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

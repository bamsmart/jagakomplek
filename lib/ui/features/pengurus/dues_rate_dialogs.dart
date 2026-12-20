import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// The dues period choices: 3, 6 or 12 months, counted from this month.
const List<int> duesPeriodChoices = <int>[3, 6, 12];

/// Last billed month of a period of [months] starting this month.
BillingMonth duesPeriodEnd(BillingMonth thisMonth, int months) =>
    thisMonth.addMonths(months - 1);

/// Years a new rate may start in: this year and next year.
@visibleForTesting
List<int> rateEffectiveYears(BillingMonth thisMonth) => <int>[
  thisMonth.year,
  thisMonth.year + 1,
];

/// True when a new rate may start in [month]: next month or later, never
/// this month or earlier.
@visibleForTesting
bool isValidRateStart(BillingMonth thisMonth, BillingMonth month) =>
    month.isAfter(thisMonth);

/// Shows how far ahead IPL bills are issued, with a button to extend it.
class DuesPeriodCard extends StatelessWidget {
  const DuesPeriodCard({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  Widget build(BuildContext context) {
    final until = repository.duesIssuedUntil;
    final thisMonth = BillingMonth.fromWib(repository.nowWib);
    final monthsLeft = until == null
        ? 0
        : (until.year * 12 + until.month) -
              (thisMonth.year * 12 + thisMonth.month) +
              1;
    final soon = until != null && monthsLeft <= 2;
    return AppSurfaceCard(
      key: const ValueKey<String>('dues_period_card'),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.event_repeat,
            color: soon ? AppColors.warningText : AppColors.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Masa berlaku iuran',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  until == null
                      ? 'Belum ada tagihan iuran yang terbit.'
                      : 'Tagihan sudah terbit sampai ${until.label}'
                            '${soon ? ' (tinggal $monthsLeft bulan)' : ''}.'
                            ' Warga bisa bayar di muka.',
                  style: TextStyle(
                    fontSize: 14,
                    color: soon
                        ? AppColors.warningText
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            key: const ValueKey<String>('dues_period_extend_btn'),
            onPressed: () => showDuesPeriodDialog(context, repository),
            child: const Text('Ubah'),
          ),
        ],
      ),
    );
  }
}

/// Picks the dues period: 3, 6 or 12 months from this month
/// (`set_dues_period`, 0031).
Future<void> showDuesPeriodDialog(
  BuildContext context,
  KomplekRepository repository,
) async {
  final thisMonth = BillingMonth.fromWib(repository.nowWib);
  final current = repository.duesIssuedUntil;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final session = AppSessionScope.maybeOf(context);
  final months = await showDialog<int>(
    context: context,
    builder: (ctx) {
      var choice = 12;
      return StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          scrollable: true,
          title: AppDialogTitle(title: ctx.l10n.dialogDuesPeriodTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                current == null
                    ? 'Tagihan langsung terbit mulai ${thisMonth.label}.'
                    : 'Sekarang sampai ${current.label}. Tagihan dihitung mulai ${thisMonth.label}.',
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  for (final n in duesPeriodChoices)
                    ChoiceChip(
                      key: ValueKey<String>('dues_period_$n'),
                      label: Text('$n bulan'),
                      selected: choice == n,
                      onSelected: (_) => setState(() => choice = n),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Sampai ${duesPeriodEnd(thisMonth, choice).label}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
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
              key: const ValueKey<String>('dues_period_save_btn'),
              onPressed: () => Navigator.of(ctx).pop(choice),
              child: const Text('Simpan'),
            ),
          ],
        ),
      );
    },
  );
  if (months == null) return;
  final until = duesPeriodEnd(thisMonth, months);

  final rpc = repository.isDemoMode ? null : session?.effectiveRpcGateway;
  String? error;
  if (rpc != null) {
    final res = await rpc.setDuesPeriod(
      complexId: repository.config.complexId,
      untilMonth: until,
    );
    error = res.errorOrNull?.message;
    if (error == null) {
      await session!.hydrateActiveCloudComplex(
        preserveRoute: true,
        inPlaceIfSameComplex: true,
      );
    }
  } else if (!repository.isDemoMode) {
    error = BackendEnvironment.serverNotReadyMessage;
  } else {
    error = repository.setDuesPeriod(until).errorOrNull?.message;
  }
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        error ?? 'Masa berlaku iuran $months bulan, sampai ${until.label}.',
      ),
    ),
  );
}

/// Changes a routine rate from next month or later (`set_fee_rate`, 0031).
/// The month list never contains this month, so it cannot be backdated.
Future<void> showRateChangeDialog(
  BuildContext context,
  KomplekRepository repository,
  FeeComponent comp,
) async {
  final thisMonth = BillingMonth.fromWib(repository.nowWib);
  final years = rateEffectiveYears(thisMonth);
  final current =
      comp.rateForMonth(thisMonth) ??
      (comp.rates.isEmpty ? 0 : comp.rates.last.amountIdr);
  final formKey = GlobalKey<FormState>();
  final rateCtrl = TextEditingController(
    text: RupiahFormatter.formatDigits(current),
  );
  final session = AppSessionScope.maybeOf(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await showDialog<(int, BillingMonth)>(
    context: context,
    builder: (ctx) {
      // Default: bulan depan (tahun ikut bulan depan, jadi Desember ke
      // Januari tahun depan).
      var month = thisMonth.addMonths(1);
      return DisposeOnUnmount(
        notifiers: <ChangeNotifier>[rateCtrl],
        child: StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            scrollable: true,
            title: AppDialogTitle(title: 'Ubah tarif ${comp.name}'),
            content: Form(
              key: formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Tarif sekarang ${RupiahFormatter.format(current)}. '
                    'Tarif baru berlaku paling cepat bulan depan.',
                    style: const TextStyle(fontSize: 14),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey<String>('rate_change_amount_field'),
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
                      hintMaxLines: 2,
                      hintText: ctx.l10n.hintNewMonthlyRate,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Berlaku mulai',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: DropdownButton<int>(
                          key: const ValueKey<String>(
                            'rate_change_month_dropdown',
                          ),
                          value: month.month,
                          isExpanded: true,
                          items: <DropdownMenuItem<int>>[
                            for (var m = 1; m <= 12; m++)
                              DropdownMenuItem<int>(
                                value: m,
                                child: Text(BillingMonth(2000, m).fullName),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(
                                () => month = BillingMonth(month.year, v),
                              );
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      for (final y in years) ...<Widget>[
                        ChoiceChip(
                          key: ValueKey<String>('rate_change_year_$y'),
                          label: Text('$y'),
                          selected: month.year == y,
                          onSelected: (_) => setState(
                            () => month = BillingMonth(y, month.month),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                  if (!isValidRateStart(thisMonth, month)) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      'Tidak bisa mundur. Pilih mulai ${thisMonth.addMonths(1).label} atau sesudahnya.',
                      key: const ValueKey<String>('rate_change_backdate_text'),
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.dangerText,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    'Tagihan yang belum dibayar mulai ${month.label} ikut '
                    'tarif baru. Bulan yang sudah dibayar di muka mendapat '
                    'tagihan selisih.',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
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
                key: const ValueKey<String>('rate_change_save_btn'),
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  if (!isValidRateStart(thisMonth, month)) return;
                  Navigator.of(
                    ctx,
                  ).pop((RupiahFormatter.parseDigits(rateCtrl.text), month));
                },
                child: const Text('Terapkan tarif'),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (result == null) return;
  final (amount, month) = result;

  final rpc = repository.isDemoMode ? null : session?.effectiveRpcGateway;
  String? error;
  if (rpc != null) {
    final res = await rpc.setFeeRate(
      componentId: comp.id,
      amountIdr: amount,
      effectiveMonth: month,
    );
    error = res.errorOrNull?.message;
    if (error == null && res.valueOrNull?['pending_approval'] == true) {
      // AB-26: a big increase waits for another committee member.
      error = SupabaseRpcGateway.sentForApprovalMessage;
    } else if (error == null) {
      await session!.hydrateActiveCloudComplex(
        preserveRoute: true,
        inPlaceIfSameComplex: true,
      );
    }
  } else if (!repository.isDemoMode) {
    error = BackendEnvironment.serverNotReadyMessage;
  } else {
    error = repository
        .applyRateChangeProposal(
          componentId: comp.id,
          newAmountIdr: amount,
          effectiveMonth: month,
        )
        .errorOrNull
        ?.message;
  }
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        error ??
            'Tarif ${comp.name} menjadi ${RupiahFormatter.format(amount)} '
                'mulai ${month.label}.',
      ),
    ),
  );
}

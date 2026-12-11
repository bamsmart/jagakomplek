import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Months a new rate may start in: next month up to a year ahead. This month
/// and earlier are never offered, so a rate change can never be backdated.
@visibleForTesting
List<BillingMonth> rateEffectiveMonthChoices(BillingMonth thisMonth) =>
    <BillingMonth>[for (var i = 1; i <= 12; i++) thisMonth.addMonths(i)];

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
            child: const Text('Perpanjang'),
          ),
        ],
      ),
    );
  }
}

/// Extends the dues period by 3, 6 or 12 months (`set_dues_period`, 0031).
Future<void> showDuesPeriodDialog(
  BuildContext context,
  KomplekRepository repository,
) async {
  final thisMonth = BillingMonth.fromWib(repository.nowWib);
  final from = repository.duesIssuedUntil ?? thisMonth.addMonths(-1);
  final limit = thisMonth.addMonths(23);
  final options = <BillingMonth>[
    for (final add in const <int>[3, 6, 12])
      if (!from.addMonths(add).isAfter(limit)) from.addMonths(add),
  ];
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (options.isEmpty) {
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('Masa berlaku iuran sudah maksimal 24 bulan ke depan.'),
      ),
    );
    return;
  }
  final session = AppSessionScope.maybeOf(context);
  final picked = await showDialog<BillingMonth>(
    context: context,
    builder: (ctx) {
      var choice = options.last;
      return StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(ctx.l10n.dialogDuesPeriodTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Tagihan iuran untuk semua rumah dihuni atau disewa langsung '
                'terbit sampai bulan yang dipilih.',
                style: TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 8),
              RadioGroup<BillingMonth>(
                groupValue: choice,
                onChanged: (v) {
                  if (v != null) setState(() => choice = v);
                },
                child: Column(
                  children: <Widget>[
                    for (final m in options)
                      RadioListTile<BillingMonth>(
                        key: ValueKey<String>('dues_until_${m.isoMonth}'),
                        value: m,
                        contentPadding: EdgeInsets.zero,
                        title: Text('Sampai ${m.label}'),
                      ),
                  ],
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
              child: const Text('Terbitkan'),
            ),
          ],
        ),
      );
    },
  );
  if (picked == null) return;

  final rpc = repository.isDemoMode ? null : session?.effectiveRpcGateway;
  String? error;
  if (rpc != null) {
    final res = await rpc.setDuesPeriod(
      complexId: repository.config.complexId,
      untilMonth: picked,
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
    error = repository.extendDuesPeriod(picked).errorOrNull?.message;
  }
  messenger?.showSnackBar(
    SnackBar(
      content: Text(error ?? 'Tagihan iuran terbit sampai ${picked.label}.'),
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
  final months = rateEffectiveMonthChoices(thisMonth);
  final current = comp.rateForMonth(thisMonth) ?? comp.rates.last.amountIdr;
  final formKey = GlobalKey<FormState>();
  final rateCtrl = TextEditingController(
    text: RupiahFormatter.formatDigits(current),
  );
  final session = AppSessionScope.maybeOf(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await showDialog<(int, BillingMonth)>(
    context: context,
    builder: (ctx) {
      var month = months.first;
      return DisposeOnUnmount(
        notifiers: <ChangeNotifier>[rateCtrl],
        child: StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            title: Text('Ubah tarif ${comp.name}'),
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
                      hintText: ctx.l10n.hintNewMonthlyRate,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Berlaku mulai',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  DropdownButton<BillingMonth>(
                    key: const ValueKey<String>('rate_change_month_dropdown'),
                    value: month,
                    isExpanded: true,
                    items: <DropdownMenuItem<BillingMonth>>[
                      for (final m in months)
                        DropdownMenuItem<BillingMonth>(
                          value: m,
                          child: Text(m.label),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => month = v);
                    },
                  ),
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
    if (error == null) {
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

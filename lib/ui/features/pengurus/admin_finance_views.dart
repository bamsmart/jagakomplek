import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/indonesian_banks.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/engines/cashflow_analytics_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/cashflow_chart_card.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/note_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_legacy_migration_view.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_payment_dialogs.dart';

/// P15-Kas-rekening + P16-Input-pengeluaran + P17-Rekonsiliasi + P18-Tutup-buku-laporan.
class AdminFinanceReportsSection extends StatefulWidget {
  const AdminFinanceReportsSection({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  State<AdminFinanceReportsSection> createState() =>
      _AdminFinanceReportsSectionState();
}

class _AdminFinanceReportsSectionState
    extends State<AdminFinanceReportsSection> {
  String _subTab = 'Kas & Pengeluaran';

  /// Month picked for closing the book; null means the last ended month.
  BillingMonth? _closeMonth;

  Future<void> _closeBook(BuildContext context, BillingMonth month) async {
    final repo = widget.repository;
    final ok = await askConfirm(
      context,
      title: 'Tutup buku ${month.label}?',
      message:
          'Laporan terbit ke semua warga. Setelah ditutup, pembayaran dan pengeluaran tidak bisa lagi dicatat dengan tanggal ${month.label}.',
      confirmLabel: 'Tutup buku',
    );
    if (!ok || !context.mounted) return;
    final res = repo.closeMonthlyBookAndPublish(
      month: month,
      notes: 'Laporan bulanan disahkan pengurus.',
    );
    _showMessage(
      context,
      res.isFailure
          ? res.errorOrNull!.message
          : 'Laporan ${month.label} diterbitkan ke warga!',
      isError: res.isFailure,
    );
  }

  void _showMessage(BuildContext context, String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? AppColors.dangerCard : null,
        content: Text(msg),
      ),
    );
  }

  Future<void> _openRecordCommitteePayment(BuildContext context) async {
    final result = await showRecordCommitteePaymentSheet(
      context: context,
      repository: widget.repository,
      allowHouseSelection: true,
      allowSaveAndNext: true,
    );
    if (result == null || !result.anyRecorded || !context.mounted) return;
    if (result.recordedCount == 1) {
      final outcome = result.lastOutcome;
      final creditNote = (outcome != null && outcome.isCreditPendingApproval)
          ? ' (lebih bayar menunggu persetujuan pengurus kedua)'
          : '';
      _showMessage(
        context,
        'Pembayaran Rumah ${result.lastHouseLabel ?? '-'} dicatat$creditNote.',
      );
    } else {
      _showMessage(
        context,
        '${result.recordedCount} pembayaran warga berhasil dicatat.',
      );
    }
  }

  /// Meminta kepastian bila catatan yang sama baru saja dibuat.
  Future<bool> _confirmNotDuplicate(
    BuildContext context,
    TransactionEntry? similar,
  ) async {
    if (similar == null) return true;
    final l10n = context.l10n;
    return askConfirm(
      context,
      title: l10n.moneyDuplicateTitle,
      message: l10n.moneyDuplicateBody(
        RupiahFormatter.format(similar.amountIdr),
        WibDateTime.formatDayMonthYear(similar.txDateWib),
        similar.description,
        similar.inputByName,
      ),
      confirmLabel: l10n.moneyDuplicateConfirm,
    );
  }

  void _openExpenseDialog(BuildContext context) {
    final repo = widget.repository;
    if (repo.activeBankAccounts.isEmpty) {
      _showMessage(
        context,
        'Belum ada rekening atau kas tunai yang terdaftar.',
        isError: true,
      );
      return;
    }
    final amountCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String selectedAccId = repo.activeBankAccounts.first.id;
    String category = 'Operasional pos';
    final formKey = GlobalKey<FormState>();
    Uint8List? receiptPhotoBytes;

    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[amountCtrl, descCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final parsedAmount = RupiahFormatter.parseDigits(amountCtrl.text);
            final needsSecondApproval =
                parsedAmount > repo.config.expenseDualApprovalThresholdIdr;

            return AlertDialog(
              title: AppDialogTitle(title: ctx.l10n.dialogRecordExpenseTitle),
              content: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      DropdownButtonFormField<String>(
                        initialValue: selectedAccId,
                        decoration: InputDecoration(
                          labelText: ctx.l10n.fieldFromAccount,
                        ),
                        items: repo.activeBankAccounts
                            .map(
                              (a) => DropdownMenuItem<String>(
                                value: a.id,
                                child: Text(
                                  '${a.bankName} (${RupiahFormatter.formatCompact(a.balanceIdr)})',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setModalState(() => selectedAccId = v);
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: category,
                        decoration: InputDecoration(
                          labelText: ctx.l10n.fieldCategory,
                        ),
                        items:
                            const <String>[
                                  'Operasional pos',
                                  'Sampah',
                                  'Perbaikan fasilitas',
                                  'Gaji & bonus satpam',
                                  'Lainnya',
                                ]
                                .map(
                                  (c) => DropdownMenuItem<String>(
                                    value: c,
                                    child: Text(c),
                                  ),
                                )
                                .toList(),
                        onChanged: (v) {
                          if (v != null) setModalState(() => category = v);
                        },
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        key: const ValueKey<String>('expense_amount_input'),
                        controller: amountCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: const <TextInputFormatter>[
                          RupiahInputFormatter(),
                        ],
                        validator: (v) =>
                            AppInputValidators.validateRupiahAmount(v),
                        onChanged: (_) => setModalState(() {}),
                        decoration: InputDecoration(
                          labelText: ctx.l10n.fieldAmount,
                          prefixText: 'Rp ',
                          hintMaxLines: 2,
                          hintText: ctx.l10n.hintAmountLarge,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        key: const ValueKey<String>('expense_desc_input'),
                        controller: descCtrl,
                        inputFormatters: AppInputFormatters.note,
                        onChanged: (_) => setModalState(() {}),
                        validator: (v) =>
                            AppInputValidators.validateRequiredText(
                              v,
                              fieldName: ctx.l10n.fieldDescription,
                              minLength: 3,
                            ),
                        decoration: InputDecoration(
                          labelText: ctx.l10n.fieldDescription,
                          hintMaxLines: 2,
                          hintText: ctx.l10n.hintPortalRepair,
                        ),
                      ),
                      const SizedBox(height: 12),
                      AppPhotoPickerCard(
                        title: 'Foto nota / kuitansi',
                        subtitle: 'Wajib lampirkan bukti nota pengeluaran.',
                        mediaOcrService: repo.mediaOcrService,
                        isDemoMode: repo.isDemoMode,
                        photoBytes: receiptPhotoBytes,
                        requiredPhoto: true,
                        cameraButtonKey: const ValueKey<String>(
                          'expense_receipt_camera_btn',
                        ),
                        galleryButtonKey: const ValueKey<String>(
                          'expense_receipt_gallery_btn',
                        ),
                        demoSeedTag: 'expense_receipt',
                        onPhotoChanged: (bytes) =>
                            setModalState(() => receiptPhotoBytes = bytes),
                      ),
                      if (needsSecondApproval) ...<Widget>[
                        const SizedBox(height: 8),
                        StatusPill(
                          label:
                              'Nominal > ${RupiahFormatter.format(repo.config.expenseDualApprovalThresholdIdr)}: butuh persetujuan pengurus kedua',
                          tone: SemanticTone.warning,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  key: const ValueKey<String>('submit_expense_btn'),
                  onPressed:
                      parsedAmount > 0 &&
                          AppInputValidators.validateRequiredText(
                                descCtrl.text,
                                fieldName: 'Keterangan',
                                minLength: 3,
                              ) ==
                              null &&
                          receiptPhotoBytes != null
                      ? () async {
                          if (!formKey.currentState!.validate()) return;
                          final sure = await _confirmNotDuplicate(
                            ctx,
                            repo.findSimilarCashEntry(
                              bankAccountId: selectedAccId,
                              type: TransactionType.expense,
                              amountIdr: parsedAmount,
                            ),
                          );
                          if (!sure || !ctx.mounted || !context.mounted) return;
                          final res = repo.recordExpense(
                            bankAccountId: selectedAccId,
                            category: category,
                            amountIdr: parsedAmount,
                            description: descCtrl.text,
                            hasReceiptPhoto: receiptPhotoBytes != null,
                            receiptPhotoBytes: receiptPhotoBytes,
                          );
                          if (res.isFailure) {
                            _showMessage(
                              context,
                              res.errorOrNull!.message,
                              isError: true,
                            );
                            return;
                          }
                          Navigator.of(ctx).pop();
                          final saved = res.valueOrNull!;
                          _showMessage(
                            context,
                            saved.isWaitingSecondApproval
                                ? 'Pengeluaran dicatat & menunggu persetujuan pengurus kedua.'
                                : 'Pengeluaran berhasil dicatat.',
                          );
                        }
                      : null,
                  child: const Text('Simpan'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _openOtherIncomeDialog(BuildContext context) {
    final repo = widget.repository;
    if (repo.activeBankAccounts.isEmpty) {
      _showMessage(
        context,
        'Belum ada rekening atau kas tunai yang terdaftar.',
        isError: true,
      );
      return;
    }
    final formKey = GlobalKey<FormState>();
    final amountCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String selectedAccId = repo.activeBankAccounts.first.id;
    String category = 'Sumbangan warga';

    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[amountCtrl, descCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            scrollable: true,
            title: AppDialogTitle(title: ctx.l10n.dialogRecordOtherIncomeTitle),
            content: Form(
              key: formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  DropdownButtonFormField<String>(
                    initialValue: selectedAccId,
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldDestinationAccount,
                    ),
                    items: repo.activeBankAccounts
                        .map(
                          (a) => DropdownMenuItem<String>(
                            value: a.id,
                            child: Text(a.bankName),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedAccId = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldCategory,
                    ),
                    items:
                        const <String>[
                              'Sumbangan warga',
                              'Denda / kompensasi',
                              'Bunga bank',
                              'Lainnya',
                            ]
                            .map(
                              (c) => DropdownMenuItem<String>(
                                value: c,
                                child: Text(c),
                              ),
                            )
                            .toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => category = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: const <TextInputFormatter>[
                      RupiahInputFormatter(),
                    ],
                    validator: (v) =>
                        AppInputValidators.validateRupiahAmount(v),
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldAmount,
                      prefixText: 'Rp ',
                      hintMaxLines: 2,
                      hintText: ctx.l10n.hintAmountMedium,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: descCtrl,
                    inputFormatters: AppInputFormatters.note,
                    validator: (v) => AppInputValidators.validateRequiredText(
                      v,
                      fieldName: ctx.l10n.fieldDescription,
                      minLength: 3,
                    ),
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldDescription,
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
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  final amount = RupiahFormatter.parseDigits(amountCtrl.text);
                  final sure = await _confirmNotDuplicate(
                    ctx,
                    repo.findSimilarCashEntry(
                      bankAccountId: selectedAccId,
                      type: TransactionType.income,
                      amountIdr: amount,
                    ),
                  );
                  if (!sure || !ctx.mounted || !context.mounted) return;
                  final res = repo.recordOtherIncome(
                    bankAccountId: selectedAccId,
                    category: category,
                    amountIdr: amount,
                    description: descCtrl.text,
                  );
                  Navigator.of(ctx).pop();
                  _showMessage(
                    context,
                    res.isFailure
                        ? res.errorOrNull!.message
                        : 'Pemasukan lain berhasil dicatat.',
                    isError: res.isFailure,
                  );
                },
                child: const Text('Simpan'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openTransferDialog(BuildContext context) {
    final repo = widget.repository;
    if (repo.activeBankAccounts.length < 2) return;
    final formKey = GlobalKey<FormState>();
    String fromId = repo.activeBankAccounts.last.id;
    String toId = repo.activeBankAccounts.first.id;
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController(text: 'Setor kas tunai ke rekening');

    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[amountCtrl, noteCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            scrollable: true,
            title: AppDialogTitle(title: ctx.l10n.dialogAccountTransferTitle),
            content: Form(
              key: formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  DropdownButtonFormField<String>(
                    initialValue: fromId,
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldFromAccount,
                    ),
                    items: repo.activeBankAccounts
                        .map(
                          (a) => DropdownMenuItem<String>(
                            value: a.id,
                            child: Text(a.bankName),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => fromId = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: toId,
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldToAccount,
                    ),
                    items: repo.activeBankAccounts
                        .map(
                          (a) => DropdownMenuItem<String>(
                            value: a.id,
                            child: Text(a.bankName),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => toId = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: const <TextInputFormatter>[
                      RupiahInputFormatter(),
                    ],
                    validator: (v) =>
                        AppInputValidators.validateRupiahAmount(v),
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldAmount,
                      prefixText: 'Rp ',
                      hintMaxLines: 2,
                      hintText: ctx.l10n.hintAmountMillion,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: noteCtrl,
                    inputFormatters: AppInputFormatters.note,
                    validator: (v) => AppInputValidators.validateRequiredText(
                      v,
                      fieldName: ctx.l10n.fieldNote,
                    ),
                    decoration: InputDecoration(labelText: ctx.l10n.fieldNote),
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
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  final amount = RupiahFormatter.parseDigits(amountCtrl.text);
                  final sure = await _confirmNotDuplicate(
                    ctx,
                    repo.findSimilarTransfer(
                      toAccountId: toId,
                      amountIdr: amount,
                    ),
                  );
                  if (!sure || !ctx.mounted || !context.mounted) return;
                  final res = repo.createAccountTransfer(
                    fromAccountId: fromId,
                    toAccountId: toId,
                    amountIdr: amount,
                    note: noteCtrl.text,
                  );
                  Navigator.of(ctx).pop();
                  _showMessage(
                    context,
                    res.isFailure
                        ? res.errorOrNull!.message
                        : 'Transfer antar rekening berhasil dicatat.',
                    isError: res.isFailure,
                  );
                },
                child: const Text('Transfer'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openReconcileDialog(BuildContext context) {
    final repo = widget.repository;
    if (repo.activeBankAccounts.isEmpty) {
      _showMessage(
        context,
        'Belum ada rekening atau kas tunai yang terdaftar.',
        isError: true,
      );
      return;
    }
    final formKey = GlobalKey<FormState>();
    String accountId = repo.activeBankAccounts.first.id;
    final balCtrl = TextEditingController(
      text: RupiahFormatter.formatDigits(
        repo.activeBankAccounts.first.balanceIdr,
      ),
    );
    final noteCtrl = TextEditingController();
    Uint8List? cashPhotoBytes;

    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[balCtrl, noteCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            title: AppDialogTitle(title: ctx.l10n.dialogReconcileBalanceTitle),
            content: SingleChildScrollView(
              child: Form(
                key: formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    DropdownButtonFormField<String>(
                      initialValue: accountId,
                      decoration: InputDecoration(
                        labelText: ctx.l10n.fieldSelectAccount,
                      ),
                      items: repo.activeBankAccounts
                          .map(
                            (a) => DropdownMenuItem<String>(
                              value: a.id,
                              child: Text(a.bankName),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          final acc = repo.activeBankAccounts
                              .where((a) => a.id == v)
                              .firstOrNull;
                          if (acc == null) return;
                          setModalState(() {
                            accountId = v;
                            balCtrl.text = RupiahFormatter.formatDigits(
                              acc.balanceIdr,
                            );
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: balCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: const <TextInputFormatter>[
                        RupiahInputFormatter(),
                      ],
                      validator: (v) => AppInputValidators.validateRupiahAmount(
                        v,
                        fieldName: ctx.l10n.fieldBankOrCashBalance,
                        allowZero: true,
                      ),
                      decoration: InputDecoration(
                        labelText: ctx.l10n.fieldBankOrCashBalance,
                        prefixText: 'Rp ',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: noteCtrl,
                      inputFormatters: AppInputFormatters.note,
                      decoration: InputDecoration(
                        labelText: ctx.l10n.fieldDiscrepancyNote,
                      ),
                    ),
                    const SizedBox(height: 12),
                    AppPhotoPickerCard(
                      title: 'Foto bukti kas / saldo bank',
                      subtitle:
                          'Lampirkan tangkapan layar saldo atau foto kas fisik.',
                      mediaOcrService: repo.mediaOcrService,
                      isDemoMode: repo.isDemoMode,
                      photoBytes: cashPhotoBytes,
                      requiredPhoto: true,
                      cameraButtonKey: const ValueKey<String>(
                        'reconcile_photo_camera_btn',
                      ),
                      galleryButtonKey: const ValueKey<String>(
                        'reconcile_photo_gallery_btn',
                      ),
                      demoSeedTag: 'reconcile_cash',
                      onPhotoChanged: (bytes) =>
                          setModalState(() => cashPhotoBytes = bytes),
                    ),
                  ],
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
                  if (cashPhotoBytes == null) {
                    _showMessage(
                      context,
                      'Lampirkan foto bukti kas atau saldo bank terlebih dahulu.',
                      isError: true,
                    );
                    return;
                  }
                  final amount = RupiahFormatter.parseDigits(balCtrl.text);
                  final res = repo.submitReconciliation(
                    accountId: accountId,
                    bankStatementBalanceIdr: amount,
                    hasPhysicalCashPhoto: true,
                    cashPhotoBytes: cashPhotoBytes,
                    varianceNote: noteCtrl.text,
                  );
                  Navigator.of(ctx).pop();
                  _showMessage(
                    context,
                    res.isFailure
                        ? res.errorOrNull!.message
                        : 'Rekonsiliasi rekening disimpan.',
                    isError: res.isFailure,
                  );
                },
                child: const Text('Simpan'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final user = repo.currentUser;
    final isAuditor = user.isReadOnlyCommittee;
    final currentMonth = BillingMonth.fromWib(repo.nowWib);
    final futurePaidBillsIdr = repo.bills
        .where(
          (b) =>
              b.status == BillStatus.paid &&
              b.month.compareTo(currentMonth) > 0,
        )
        .fold<int>(0, (s, b) => s + b.amountIdr);
    final totalCreditBalanceIdr = repo.houses.fold<int>(
      0,
      (s, h) => s + h.creditBalanceIdr,
    );
    final summary = repo.financeEngine.summarizeFinances(
      accounts: repo.bankAccounts,
      transactions: repo.transactions,
      periodMonth: currentMonth,
      prepaidFutureDuesIdr: futurePaidBillsIdr + totalCreditBalanceIdr,
      config: repo.config,
    );
    final lastEnded = repo.lastClosedPayrollMonth;
    final closeMonth = _closeMonth ?? lastEnded;
    final closeTotals = repo.monthCashTotals(closeMonth);
    final closeMonthPublished = repo.publishedReports.any(
      (r) => !r.isAnnual && r.periodMonth == closeMonth,
    );
    final canAuditCheck =
        user.committeePositions.contains(CommitteePosition.pemeriksaKas) ||
        user.canManageCommitteeFeatures;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          children:
              <String>[
                'Kas & Pengeluaran',
                'Rekonsiliasi',
                'Tutup Buku & Laporan',
              ].map((tab) {
                return ChoiceChip(
                  label: Text(tab),
                  selected: _subTab == tab,
                  onSelected: (_) => setState(() => _subTab = tab),
                );
              }).toList(),
        ),
        const SizedBox(height: 12),
        if (_subTab == 'Kas & Pengeluaran') ...<Widget>[
          if (FinanceApprovalsCard.canReview(repo))
            FinanceApprovalsCard(repository: repo),
          if (repo.pendingLegacyDisputes.isNotEmpty)
            LegacyDisputeQueueCard(
              repository: repo,
              backend: legacyBackendFor(context, repo),
            ),
          if (summary.cashRegisterOverLimitWarning)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppSurfaceCard(
                backgroundColor: AppColors.warningBg,
                borderColor: AppColors.warningBorder,
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.warning_amber_rounded,
                      color: AppColors.warningText,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Kas tunai melebihi batas ${RupiahFormatter.format(repo.config.cashRegisterMaxIdr)}. Segera setor ke rekening komplek.',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.warningText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          CashflowChartCard(
            report: const CashflowAnalyticsEngine().analyze(
              accounts: repo.bankAccounts,
              transactions: repo.transactions,
              bills: repo.bills,
              nowWib: repo.nowWib,
            ),
          ),
          const SizedBox(height: 12),
          AppSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Saldo per rekening',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                for (final acc in repo.visibleBankAccounts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                acc.bankName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${BankAccountNumber.display(acc.accountNumberMasked)} · a.n. ${acc.holderName}',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          RupiahFormatter.format(acc.balanceIdr),
                          style: AppTypography.amount(fontSize: 14),
                        ),
                        if (!isAuditor && !acc.isCashRegister)
                          IconButton(
                            key: ValueKey<String>(
                              'finance_account_edit_${acc.id}',
                            ),
                            tooltip: 'Ubah rekening',
                            icon: const Icon(Icons.edit_rounded, size: 20),
                            onPressed: () => showBankAccountSheet(
                              context,
                              repo,
                              editAccount: acc,
                            ),
                          ),
                      ],
                    ),
                  ),
                const Divider(),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Dana tersedia (dikurangi bayar di muka)',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    Text(
                      RupiahFormatter.format(
                        summary.totalBalanceIdr - summary.prepaidFutureDuesIdr,
                      ),
                      style: AppTypography.amount(
                        fontSize: 14,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilledButton.icon(
                      key: const ValueKey<String>(
                        'finance_record_committee_payment_btn',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.action,
                      ),
                      onPressed:
                          isAuditor ||
                              (!repo.isDemoMode && !repo.syncQueue.isOnline)
                          ? null
                          : () => _openRecordCommitteePayment(context),
                      icon: const Icon(Icons.receipt_long_rounded, size: 18),
                      label: Text(context.l10n.cpQuickEntryBtn),
                    ),
                    FilledButton.icon(
                      key: const ValueKey<String>('open_expense_dialog_btn'),
                      onPressed: isAuditor
                          ? null
                          : () => _openExpenseDialog(context),
                      icon: const Icon(Icons.remove_circle_outline, size: 18),
                      label: const Text('Catat pengeluaran'),
                    ),
                    OutlinedButton.icon(
                      onPressed: isAuditor
                          ? null
                          : () => _openOtherIncomeDialog(context),
                      icon: const Icon(Icons.add_circle_outline, size: 18),
                      label: const Text('Pemasukan lain'),
                    ),
                    OutlinedButton.icon(
                      onPressed: isAuditor
                          ? null
                          : () => _openTransferDialog(context),
                      icon: const Icon(Icons.swap_horiz, size: 18),
                      label: const Text('Transfer antar rekening'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('open_add_account_btn'),
                      onPressed: isAuditor
                          ? null
                          : () => showBankAccountSheet(context, repo),
                      icon: const Icon(Icons.account_balance_rounded, size: 18),
                      label: const Text('Tambah rekening'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Transaksi menunggu persetujuan kedua & mutasi terbaru',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (final tx in repo.transactions.take(8))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppSurfaceCard(
                borderColor: tx.isWaitingSecondApproval
                    ? AppColors.warningBorder
                    : AppColors.border,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            tx.description,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${tx.category} · ${WibDateTime.formatDayMonthYear(tx.txDateWib)} · ${tx.inputByName}',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (tx.isWaitingSecondApproval)
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: StatusPill(
                                label: 'Butuh persetujuan pengurus kedua',
                                tone: SemanticTone.warning,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(
                          RupiahFormatter.format(
                            tx.type == TransactionType.expense
                                ? -tx.amountIdr
                                : tx.amountIdr,
                            includePlusSign: true,
                          ),
                          style: AppTypography.amount(
                            fontSize: 14,
                            color: tx.type == TransactionType.expense
                                ? AppColors.dangerText
                                : AppColors.primary,
                          ),
                        ),
                        if (tx.type == TransactionType.expense &&
                            (tx.hasReceiptPhoto ||
                                tx.receiptPhotoBytes != null))
                          TextButton.icon(
                            onPressed: () => AppPhotoViewerDialog.show(
                              context,
                              items: <PhotoGalleryItem>[
                                PhotoGalleryItem(
                                  title: 'Nota · ${tx.description}',
                                  subtitle:
                                      '${RupiahFormatter.format(tx.amountIdr)} · ${tx.category}',
                                  metaLine:
                                      'Diinput oleh ${tx.inputByName} · ${WibDateTime.formatDayMonthYear(tx.txDateWib)}',
                                  imageBytes: tx.receiptPhotoBytes,
                                  storageBucket: StorageBuckets.expenseReceipts,
                                  storagePath: tx.receiptStoragePath,
                                  badgeLabel: 'Nota',
                                  accentIcon: Icons.receipt_long_rounded,
                                ),
                              ],
                            ),
                            icon: const Icon(
                              Icons.receipt_long_outlined,
                              size: 15,
                            ),
                            label: const Text('Lihat nota'),
                          ),
                        if (tx.isWaitingSecondApproval && !isAuditor)
                          TextButton(
                            onPressed: () {
                              final res = repo.approveSecondExpense(tx.id);
                              _showMessage(
                                context,
                                res.isFailure
                                    ? res.errorOrNull!.message
                                    : 'Pengeluaran disetujui pengurus kedua.',
                                isError: res.isFailure,
                              );
                            },
                            child: const Text('Setujui ke-2'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
        if (_subTab == 'Rekonsiliasi') ...<Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'Rekonsiliasi bank & kas fisik',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              if (!isAuditor)
                FilledButton.icon(
                  onPressed: () => _openReconcileDialog(context),
                  icon: const Icon(Icons.fact_check_outlined, size: 18),
                  label: const Text('Input saldo bank'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (final rec in repo.reconciliations)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            rec.accountLabel,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        StatusPill(
                          label: rec.varianceIdr == 0
                              ? 'Cocok (Rp0)'
                              : 'Selisih ${RupiahFormatter.format(rec.varianceIdr)}',
                          tone: rec.varianceIdr == 0
                              ? SemanticTone.success
                              : SemanticTone.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Saldo aplikasi: ${RupiahFormatter.format(rec.appBalanceIdr)} · Saldo bank/fisik: ${RupiahFormatter.format(rec.bankStatementBalanceIdr)}',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (rec.varianceNote != null &&
                        rec.varianceNote!.isNotEmpty)
                      Text(
                        'Catatan: ${rec.varianceNote}',
                        style: const TextStyle(fontSize: 14),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        if (rec.auditorCheckedBy != null)
                          StatusPill(
                            label: 'Diperiksa: ${rec.auditorCheckedBy}',
                            tone: SemanticTone.success,
                          )
                        else
                          const StatusPill(
                            label: 'Belum ditandai Pemeriksa Kas',
                            tone: SemanticTone.neutral,
                          ),
                        if (rec.hasPhysicalCashPhoto ||
                            rec.cashPhotoBytes != null)
                          OutlinedButton.icon(
                            onPressed: () => AppPhotoViewerDialog.show(
                              context,
                              items: <PhotoGalleryItem>[
                                PhotoGalleryItem(
                                  title: 'Bukti saldo · ${rec.accountLabel}',
                                  subtitle:
                                      'Saldo bank/fisik: ${RupiahFormatter.format(rec.bankStatementBalanceIdr)}',
                                  metaLine:
                                      'Saldo aplikasi: ${RupiahFormatter.format(rec.appBalanceIdr)}',
                                  imageBytes: rec.cashPhotoBytes,
                                  storageBucket: StorageBuckets.expenseReceipts,
                                  storagePath: rec.photoStoragePath,
                                  badgeLabel: 'Rekonsiliasi',
                                  accentIcon: Icons.account_balance_outlined,
                                ),
                              ],
                            ),
                            icon: const Icon(
                              Icons.photo_library_outlined,
                              size: 15,
                            ),
                            label: const Text('Lihat bukti'),
                          ),
                        if (canAuditCheck && rec.auditorCheckedBy == null)
                          OutlinedButton(
                            onPressed: () {
                              final res = repo.markReconciliationAudited(
                                rec.id,
                              );
                              _showMessage(
                                context,
                                res.isFailure
                                    ? res.errorOrNull!.message
                                    : 'Rekonsiliasi ditandai sudah diperiksa.',
                                isError: res.isFailure,
                              );
                            },
                            child: const Text('Tandai sudah diperiksa'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
        if (_subTab == 'Tutup Buku & Laporan') ...<Widget>[
          AppSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Tutup buku ${closeMonth.label}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<BillingMonth>(
                  key: const ValueKey<String>('close_book_month_field'),
                  initialValue: closeMonth,
                  decoration: InputDecoration(
                    labelText: context.l10n.closeBookMonthLabel,
                  ),
                  items: <DropdownMenuItem<BillingMonth>>[
                    for (var back = 0; back < 6; back++)
                      DropdownMenuItem<BillingMonth>(
                        value: lastEnded.addMonths(-back),
                        child: Text(lastEnded.addMonths(-back).label),
                      ),
                  ],
                  onChanged: (m) => setState(() => _closeMonth = m),
                ),
                const SizedBox(height: 8),
                if (closeMonthPublished) ...<Widget>[
                  const StatusPill(
                    label: 'Laporan bulan ini sudah terbit',
                    tone: SemanticTone.success,
                  ),
                  const SizedBox(height: 8),
                ],
                Text(
                  'Masuk: ${RupiahFormatter.format(closeTotals.incomeIdr)} · Keluar: ${RupiahFormatter.format(closeTotals.expenseIdr)} · Saldo akhir: ${RupiahFormatter.format(closeTotals.endingBalanceIdr)}',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  key: const ValueKey<String>('close_book_publish_btn'),
                  onPressed: isAuditor
                      ? null
                      : () => unawaited(_closeBook(context, closeMonth)),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.action,
                  ),
                  icon: const Icon(Icons.publish, size: 18),
                  label: Text(
                    closeMonthPublished
                        ? 'Terbitkan ulang laporan'
                        : 'Tutup buku & terbitkan laporan ke warga',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Arsip laporan terbit & verifikasi Pemeriksa Kas',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (final rep in repo.publishedReports)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            rep.periodMonth.label,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        StatusPill(
                          label: rep.auditorCheckedBy.isEmpty
                              ? 'Belum diperiksa kas'
                              : 'Diperiksa (${rep.auditorCheckedBy.length})',
                          tone: rep.auditorCheckedBy.isEmpty
                              ? SemanticTone.warning
                              : SemanticTone.success,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Masuk ${RupiahFormatter.format(rep.totalIncomeIdr)} · Keluar ${RupiahFormatter.format(rep.totalExpenseIdr)} · Saldo ${RupiahFormatter.format(rep.endingBalanceIdr)}',
                      style: const TextStyle(fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        OutlinedButton.icon(
                          onPressed: () {
                            final summaryText =
                                'Laporan ${rep.periodMonth.label} (${repo.config.complexName})\n'
                                'Pemasukan: ${RupiahFormatter.format(rep.totalIncomeIdr)}\n'
                                'Pengeluaran: ${RupiahFormatter.format(rep.totalExpenseIdr)}\n'
                                'Saldo akhir: ${RupiahFormatter.format(rep.endingBalanceIdr)}';
                            Clipboard.setData(ClipboardData(text: summaryText));
                            _showMessage(
                              context,
                              'Ringkasan laporan disalin untuk PDF / WhatsApp.',
                            );
                          },
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('Salin ringkasan / CSV'),
                        ),
                        if (canAuditCheck &&
                            !rep.auditorCheckedBy.contains(user.fullName))
                          FilledButton(
                            key: ValueKey<String>('audit_report_${rep.id}'),
                            onPressed: () {
                              final res = repo.markReportAudited(rep.id);
                              _showMessage(
                                context,
                                res.isFailure
                                    ? res.errorOrNull!.message
                                    : 'Laporan ditandai sudah diperiksa oleh ${user.fullName}.',
                                isError: res.isFailure,
                              );
                            },
                            child: const Text('Tandai sudah diperiksa'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

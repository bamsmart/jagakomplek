import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/idempotency_key.dart';
import 'package:jaga_komplek/core/utils/indonesian_banks.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/create_complex_draft_store.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_version_footer.dart';
import 'package:jaga_komplek/ui/core/widgets/bank_name_field.dart';
import 'package:jaga_komplek/ui/core/widgets/contact_picker_button.dart';
import 'package:jaga_komplek/ui/core/widgets/house_has_committee_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/push_activation_card.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/pengurus/dues_rate_dialogs.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Langkah 1: the ketua creates the complex in four short pages: the complex
/// (name, their own name and WhatsApp), their own house (blok, nomor, dihuni
/// atau disewa), the destination bank account, and the dues items (IPL:
/// keamanan and kebersihan), which start this month. Nothing is saved until
/// the last page.
class CreateComplexView extends StatefulWidget {
  const CreateComplexView({
    super.key,
    required this.repository,
    required this.nav,
    this.draftStore,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  /// D-05: where the half-filled answers are kept. Injected in tests.
  final CreateComplexDraftStore? draftStore;

  @override
  State<CreateComplexView> createState() => _CreateComplexViewState();
}

class _CreateComplexViewState extends State<CreateComplexView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _complexName = TextEditingController();
  final TextEditingController _founderName = TextEditingController();
  final TextEditingController _block = TextEditingController();
  final TextEditingController _number = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _bankName = TextEditingController();
  final TextEditingController _bankNumber = TextEditingController();
  final TextEditingController _bankHolder = TextEditingController();
  bool _houseRented = false;

  /// One key per form: a resend after a lost response returns the same
  /// complex instead of creating a second one.
  /// Kept in the draft (D-05), so it survives closing the app.
  String _clientOperationId = IdempotencyKeyGenerator.next('cx');
  late final CreateComplexDraftStore _drafts =
      widget.draftStore ?? CreateComplexDraftStore();
  bool _draftChecked = false;
  bool _draftRestored = false;
  final TextEditingController _securityFee = TextEditingController(
    text: RupiahFormatter.formatDigits(100000),
  );
  final TextEditingController _cleaningFee = TextEditingController(
    text: RupiahFormatter.formatDigits(100000),
  );
  String? _error;
  bool _submitting = false;

  /// Masa berlaku iuran: 3, 6, atau 12 bulan mulai bulan ini (0031).
  int _duesMonths = 12;

  /// 0 komplek, 1 rumah, 2 rekening, 3 item iuran.
  int _step = 0;
  static const int _stepCount = 4;

  String get _accountKey =>
      AppSessionScope.maybeOf(context)?.cloudAuth?.currentFirebaseUser?.uid ??
      'local';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_draftChecked) return;
    _draftChecked = true;
    unawaited(_restoreDraft());
  }

  Future<void> _restoreDraft() async {
    final d = await _drafts.load(_accountKey);
    if (d == null || !mounted) return;
    String str(String k) => d[k] is String ? d[k]! as String : '';
    setState(() {
      _complexName.text = str('complexName');
      _founderName.text = str('founderName');
      _block.text = str('block');
      _number.text = str('number');
      _phone.text = str('phone');
      _bankName.text = str('bankName');
      _bankNumber.text = str('bankNumber');
      _bankHolder.text = str('bankHolder');
      if (str('securityFee').isNotEmpty) _securityFee.text = str('securityFee');
      if (str('cleaningFee').isNotEmpty) _cleaningFee.text = str('cleaningFee');
      _houseRented = d['houseRented'] == true;
      final months = d['duesMonths'];
      if (months is int && const <int>[3, 6, 12].contains(months)) {
        _duesMonths = months;
      }
      final step = d['step'];
      if (step is int) _step = step.clamp(0, _stepCount - 1);
      if (str('opId').isNotEmpty) _clientOperationId = str('opId');
      _draftRestored = true;
    });
  }

  void _saveDraft() {
    unawaited(
      _drafts.save(_accountKey, <String, Object?>{
        'complexName': _complexName.text,
        'founderName': _founderName.text,
        'block': _block.text,
        'number': _number.text,
        'phone': _phone.text,
        'bankName': _bankName.text,
        'bankNumber': _bankNumber.text,
        'bankHolder': _bankHolder.text,
        'securityFee': _securityFee.text,
        'cleaningFee': _cleaningFee.text,
        'houseRented': _houseRented,
        'duesMonths': _duesMonths,
        'step': _step,
        'opId': _clientOperationId,
      }),
    );
  }

  void _startOver() {
    unawaited(_drafts.clear(_accountKey));
    setState(() {
      for (final c in <TextEditingController>[
        _complexName,
        _founderName,
        _block,
        _number,
        _phone,
        _bankName,
        _bankNumber,
        _bankHolder,
      ]) {
        c.clear();
      }
      _securityFee.text = RupiahFormatter.formatDigits(100000);
      _cleaningFee.text = RupiahFormatter.formatDigits(100000);
      _houseRented = false;
      _duesMonths = 12;
      _step = 0;
      _error = null;
      _clientOperationId = IdempotencyKeyGenerator.next('cx');
      _draftRestored = false;
    });
  }

  void _goNext() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      _step++;
    });
    _saveDraft();
  }

  void _goBack() {
    if (_step > 0) {
      setState(() {
        _error = null;
        _step--;
      });
      _saveDraft();
      return;
    }
    if (!widget.nav.pop()) widget.nav.go(AppRoute.startChoice);
  }

  @override
  void dispose() {
    _complexName.dispose();
    _founderName.dispose();
    _block.dispose();
    _number.dispose();
    _phone.dispose();
    _bankName.dispose();
    _bankNumber.dispose();
    _bankHolder.dispose();
    _securityFee.dispose();
    _cleaningFee.dispose();
    super.dispose();
  }

  /// The wizard step holding the field a server error is about, so the
  /// person lands on the field to fix instead of reading it on the last step.
  static int? _stepForError(String code) => switch (code) {
    'INVALID_NAME' || 'INVALID_PHONE' => 0,
    'INVALID_ADDRESS' || 'INVALID_HOUSE_STATUS' => 1,
    'INVALID_ACCOUNT' => 2,
    'INVALID_FEE' => 3,
    _ => null,
  };

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final security = RupiahFormatter.parseDigits(_securityFee.text);
    final cleaning = RupiahFormatter.parseDigits(_cleaningFee.text);
    if (security + cleaning <= 0) {
      setState(() => _error = context.l10n.valAtLeastOneFee);
      return;
    }
    final session = AppSessionScope.maybeOf(context);
    if (session == null) {
      setState(() => _error = 'Aplikasi belum siap. Tutup lalu buka lagi.');
      return;
    }
    unawaited(HapticFeedback.mediumImpact());

    final cloudAuth = session.cloudAuth;
    if (!widget.repository.isDemoMode && cloudAuth != null) {
      setState(() {
        _submitting = true;
        _error = null;
      });
      try {
        final createdRes = await cloudAuth.rpcGateway.createComplexWithHouse(
          complexName: _complexName.text.trim(),
          founderName: _founderName.text.trim(),
          founderPhone: _phone.text.trim(),
          houseBlock: _block.text.trim(),
          houseNumber: _number.text.trim(),
          houseRented: _houseRented,
          bankName: IndonesianBanks.canonicalName(_bankName.text),
          bankAccountNumber: BankAccountNumber.digitsOf(_bankNumber.text),
          bankAccountHolder: _bankHolder.text.trim(),
          securityFeeIdr: security,
          cleaningFeeIdr: cleaning,
          clientOperationId: _clientOperationId,
        );
        if (!mounted) return;
        if (createdRes.isFailure) {
          final err = createdRes.errorOrNull!;
          setState(() {
            _error = err.message;
            _step = _stepForError(err.code) ?? _step;
          });
          return;
        }
        // The server issues 12 months by default; a shorter period chosen
        // here is applied right after (bills of later months are removed).
        if (_duesMonths != 12) {
          final created = createdRes.valueOrNull!;
          final periodRes = await cloudAuth.rpcGateway.setDuesPeriod(
            complexId: created.complexId,
            untilMonth: duesPeriodEnd(
              BillingMonth.fromWib(widget.repository.nowWib),
              _duesMonths,
            ),
          );
          if (!mounted) return;
          if (periodRes.isFailure) {
            // Without this the complex silently bills 12 months. A second tap
            // is safe: the same operation id returns the same complex.
            setState(
              () => _error =
                  'Komplek sudah dibuat, tetapi masa iuran $_duesMonths bulan '
                  'belum tersimpan (${periodRes.errorOrNull!.message}). '
                  'Ketuk tombol sekali lagi untuk mencoba lagi.',
            );
            return;
          }
        }
        // The server is the source of truth: load what it saved (house,
        // account, this month's bill) instead of building data on the phone,
        // then continue with "Komplek siap" and the guided next steps.
        session.pendingInviteCode = null;
        session.activeJoinCode = null;
        session.rejectedRegistration = null;
        session.inviteAcceptedBeforeSignIn = false;
        session.postLoginIntent = AppRoute.pengurusPersiapan;
        await session.refreshCloudMemberships();
        final hydrated = await session.hydrateActiveCloudComplex();
        if (!mounted) return;
        if (hydrated.isSuccess) unawaited(_drafts.clear(_accountKey));
        if (hydrated.isFailure) {
          setState(
            () => _error =
                'Komplek sudah dibuat, tetapi datanya belum termuat '
                '(${hydrated.errorOrNull!.message}). Ketuk tombol sekali lagi '
                'untuk memuat ulang; komplek tidak akan dibuat dua kali.',
          );
        }
        return;
      } finally {
        if (mounted) {
          setState(() => _submitting = false);
        }
      }
    }

    if (!BackendEnvironment.isDemoBuild) {
      // Release build without a server: never make a local trial complex.
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    final repo = KomplekRepository.createNewComplex(
      complexName: _complexName.text,
      founderName: _founderName.text,
      founderPhone: _phone.text,
      founderBlock: _block.text,
      founderNumber: _number.text,
      founderHouseRented: _houseRented,
      securityFeeIdr: security,
      cleaningFeeIdr: cleaning,
      mediaOcrService: widget.repository.mediaOcrService,
      locationService: widget.repository.locationService,
      offlineQueueStorage: widget.repository.syncQueue.storage,
    );
    if (_duesMonths != 12) {
      repo.setDuesPeriod(
        duesPeriodEnd(BillingMonth.fromWib(repo.nowWib), _duesMonths),
      );
    }
    final accountRes = repo.addBankAccount(
      bankName: IndonesianBanks.canonicalName(_bankName.text),
      accountNumber: BankAccountNumber.digitsOf(_bankNumber.text),
      holderName: _bankHolder.text,
    );
    if (accountRes.isFailure) {
      setState(() {
        _error = accountRes.errorOrNull!.message;
        _step = 2;
      });
      return;
    }
    unawaited(_drafts.clear(_accountKey));
    session.pendingInviteCode = null;
    session.activeJoinCode = null;
    session.rejectedRegistration = null;
    session.inviteAcceptedBeforeSignIn = false;
    session.openComplex(repo, initialRoute: AppRoute.pengurusPersiapan);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (title, subtitle) = switch (_step) {
      0 => (
        'Data komplek',
        'Anda otomatis jadi Ketua. Cukup isi 3 kolom di bawah — tenang, '
            'semuanya bisa diubah lagi nanti.',
      ),
      1 => (
        'Rumah Anda',
        'Pengurus juga ikut tercatat sebagai warga. Contoh pengisian: '
            'Blok B, Nomor 7.',
      ),
      2 => (
        'Rekening untuk iuran',
        'Warga akan transfer iuran ke rekening ini. Bisa pakai rekening '
            'bendahara dulu dan bisa ditambah nanti.',
      ),
      _ => (
        'Item iuran (IPL)',
        'Contoh sudah diisi Rp100.000 supaya cepat. Ganti sesuai komplek '
            'Anda, atau isi 0 kalau tidak dipungut.',
      ),
    };
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          titleSpacing: 4,
          title: AppBarTitle(l10n.createComplexTitle),
          leading: AppRoundBackButton(onPressed: _goBack),
        ),
        body: MobileResponsiveFrame(
          maxWidth: AppSpacing.formMaxWidth,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Form(
              key: _formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _WizardProgress(step: _step, total: _stepCount, label: title),
                  if (_draftRestored) ...<Widget>[
                    const SizedBox(height: 10),
                    Row(
                      key: const ValueKey<String>('create_draft_restored'),
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            l10n.cwDraftRestored,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        TextButton(
                          key: const ValueKey<String>('create_start_over'),
                          onPressed: _startOver,
                          child: Text(l10n.cwStartOver),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  AppSurfaceCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          title,
                          key: ValueKey<String>('create_step_title_$_step'),
                          style: TextStyle(
                            fontFamily: AppTypography.displayFont,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 16),
                        ...switch (_step) {
                          0 => _complexFields(l10n),
                          1 => _houseFields(l10n),
                          2 => _bankFields(l10n),
                          _ => _feeFields(l10n),
                        },
                        if (_error != null) ...<Widget>[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            key: const ValueKey<String>('create_error_text'),
                            style: TextStyle(
                              color: AppColors.dangerText,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        if (_step < _stepCount - 1)
                          AppPrimaryButton(
                            key: const ValueKey<String>('create_next_btn'),
                            label: l10n.next,
                            icon: Icons.arrow_forward_rounded,
                            onPressed: _goNext,
                          )
                        else
                          AppPrimaryButton(
                            key: const ValueKey<String>('create_submit_btn'),
                            label: _submitting
                                ? l10n.btnCreatingComplex
                                : l10n.btnCreateComplex,
                            icon: Icons.check_rounded,
                            onPressed: _submitting ? null : _submit,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  const AppVersionFooter(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _complexFields(AppLocalizations l10n) => <Widget>[
    TextFormField(
      key: const ValueKey<String>('create_name_field'),
      controller: _complexName,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      inputFormatters: AppInputFormatters.shortText,
      validator: (v) =>
          (v ?? '').trim().length < 3 ? l10n.valComplexNameMin : null,
      decoration: InputDecoration(
        labelText: l10n.fieldComplexName,
        hintMaxLines: 2,
        hintText: l10n.hintComplexName,
      ),
    ),
    const SizedBox(height: 12),
    TextFormField(
      key: const ValueKey<String>('create_founder_field'),
      controller: _founderName,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      inputFormatters: AppInputFormatters.personName,
      validator: (v) =>
          AppInputValidators.validateFullName(v, fieldName: l10n.fieldYourName),
      decoration: InputDecoration(
        labelText: l10n.fieldYourName,
        hintMaxLines: 2,
        hintText: l10n.hintGoogleAccountName,
      ),
    ),
    const SizedBox(height: 12),
    TextFormField(
      key: const ValueKey<String>('create_phone_field'),
      controller: _phone,
      keyboardType: TextInputType.phone,
      inputFormatters: AppInputFormatters.phone,
      validator: (v) => AppInputValidators.validateIndonesianPhone(
        v,
        fieldName: 'Nomor WhatsApp',
      ),
      decoration: InputDecoration(
        labelText: l10n.fieldActiveWhatsapp,
        hintMaxLines: 2,
        hintText: l10n.hintPhoneExample,
      ),
    ),
  ];

  List<Widget> _houseFields(AppLocalizations l10n) => <Widget>[
    AddressFields(
      block: _block,
      number: _number,
      keyPrefix: 'create',
      helper: l10n.helperFounderHouse,
    ),
    const SizedBox(height: 12),
    const _FieldTitle('Status rumah'),
    const SizedBox(height: 6),
    Wrap(
      spacing: 8,
      children: <Widget>[
        ChoiceChip(
          key: const ValueKey<String>('create_house_occupied'),
          label: const Text('Dihuni'),
          selected: !_houseRented,
          onSelected: (_) => setState(() => _houseRented = false),
        ),
        ChoiceChip(
          key: const ValueKey<String>('create_house_rented'),
          label: const Text('Disewakan'),
          selected: _houseRented,
          onSelected: (_) => setState(() => _houseRented = true),
        ),
      ],
    ),
  ];

  List<Widget> _bankFields(AppLocalizations l10n) => <Widget>[
    BankNameField(
      fieldKey: const ValueKey<String>('create_bank_name_field'),
      controller: _bankName,
      validator: (v) =>
          (v ?? '').trim().length < 2 ? 'Isi nama bank, misalnya BCA.' : null,
      decoration: InputDecoration(
        labelText: l10n.fieldBankName,
        hintMaxLines: 2,
        hintText: l10n.hintBankName,
      ),
    ),
    const SizedBox(height: 12),
    TextFormField(
      key: const ValueKey<String>('create_bank_number_field'),
      controller: _bankNumber,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      inputFormatters: const <TextInputFormatter>[
        BankAccountNumberInputFormatter(),
      ],
      validator: (v) {
        final n = BankAccountNumber.digitsOf(v ?? '').length;
        return n < 6 || n > 20 ? 'Nomor rekening 6 sampai 20 angka.' : null;
      },
      decoration: InputDecoration(labelText: l10n.fieldAccountNumber),
    ),
    const SizedBox(height: 12),
    TextFormField(
      key: const ValueKey<String>('create_bank_holder_field'),
      controller: _bankHolder,
      textCapitalization: TextCapitalization.words,
      inputFormatters: AppInputFormatters.personName,
      validator: (v) =>
          (v ?? '').trim().length < 2 ? 'Isi nama pemilik rekening.' : null,
      decoration: InputDecoration(labelText: l10n.fieldAccountHolder),
    ),
  ];

  List<Widget> _feeFields(AppLocalizations l10n) {
    final total =
        RupiahFormatter.parseDigits(_securityFee.text) +
        RupiahFormatter.parseDigits(_cleaningFee.text);
    return <Widget>[
      _FieldTitle(l10n.sectionMonthlyDuesPerHouse),
      const SizedBox(height: 8),
      _FeeField(
        fieldKey: 'create_fee_security_field',
        controller: _securityFee,
        label: l10n.securityCategory,
        onChanged: () => setState(() {}),
      ),
      const SizedBox(height: 12),
      _FeeField(
        fieldKey: 'create_fee_cleaning_field',
        controller: _cleaningFee,
        label: l10n.cleaningCategory,
        onChanged: () => setState(() {}),
      ),
      const SizedBox(height: 12),
      Row(
        children: <Widget>[
          const Expanded(child: _FieldTitle('Total per rumah per bulan')),
          Text(
            RupiahFormatter.format(total),
            key: const ValueKey<String>('create_fee_total_text'),
            style: AppTypography.amount(fontSize: 17),
          ),
        ],
      ),
      const SizedBox(height: 16),
      const _FieldTitle('Masa berlaku iuran'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: <Widget>[
          for (final n in duesPeriodChoices)
            ChoiceChip(
              key: ValueKey<String>('create_dues_period_$n'),
              label: Text('$n bulan'),
              selected: _duesMonths == n,
              onSelected: (_) => setState(() => _duesMonths = n),
            ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        'Tagihan langsung terbit mulai bulan ini sampai '
        '${duesPeriodEnd(BillingMonth.fromWib(widget.repository.nowWib), _duesMonths).label}. '
        'Warga bisa bayar di muka. Isi 0 untuk item yang tidak dipungut.',
        key: const ValueKey<String>('create_dues_period_text'),
        style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
      ),
    ];
  }
}

/// "Langkah 2 dari 4 · Rumah Anda" with a thin progress bar.
class _WizardProgress extends StatelessWidget {
  const _WizardProgress({
    required this.step,
    required this.total,
    required this.label,
  });

  final int step;
  final int total;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          'Langkah ${step + 1} dari $total · $label',
          key: const ValueKey<String>('wizard_progress_text'),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (step + 1) / total,
            minHeight: 6,
            backgroundColor: AppColors.border,
            color: AppColors.primary,
          ),
        ),
      ],
    );
  }
}

/// One plain message per dead-code status, by who sends new links.
String inviteStatusMessage(
  RemoteInviteStatus status,
  InviteKind? kind, {
  JoinRequestOutcome? outcome,
}) {
  final sender = switch (kind) {
    InviteKind.satpam => 'koordinator keamanan',
    InviteKind.pengurus => 'pengurus yang mengundang',
    _ => 'pengurus',
  };
  return switch (status) {
    RemoteInviteStatus.used =>
      'Link ini sudah dipakai. Satu link hanya untuk satu orang. Minta link baru ke $sender.',
    RemoteInviteStatus.expired =>
      'Link ini sudah kedaluwarsa dan tidak berlaku lagi. Minta link baru ke $sender.',
    RemoteInviteStatus.revoked =>
      'Link ini sudah dibatalkan oleh $sender. Minta link baru kalau memang diundang.',
    RemoteInviteStatus.notFound =>
      'Kode tidak ditemukan. Periksa lagi kodenya, atau tempel link lengkap dari WhatsApp.',
    RemoteInviteStatus.rejected => switch (outcome) {
      JoinRequestOutcome.expired =>
        'Permintaan Anda tidak diputuskan pengurus dalam 24 jam, jadi ditutup. Minta link baru ke $sender kalau masih ingin bergabung.',
      JoinRequestOutcome.cancelled =>
        'Anda sudah membatalkan permintaan ini. Minta link baru ke $sender kalau ingin bergabung lagi.',
      _ =>
        'Permintaan Anda ditolak pengurus. Hubungi $sender kalau ini keliru.',
    },
    RemoteInviteStatus.pendingApproval ||
    RemoteInviteStatus.approved ||
    RemoteInviteStatus.active => '',
  };
}

enum _JoinStage { enterCode, warga, pengurus, satpam, waiting }

/// Opens any invite: a committee invite, a personal-phone guard invite, or the
/// complex's resident code (continues to house registration).
class JoinWithCodeView extends StatefulWidget {
  const JoinWithCodeView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<JoinWithCodeView> createState() => _JoinWithCodeViewState();
}

class _JoinWithCodeViewState extends State<JoinWithCodeView> {
  final GlobalKey<FormState> _committeeFormKey = GlobalKey<FormState>();
  final TextEditingController _code = TextEditingController();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _block = TextEditingController();
  final TextEditingController _number = TextEditingController();
  final TextEditingController _pin = TextEditingController();
  final TextEditingController _pinRepeat = TextEditingController();
  _JoinStage _stage = _JoinStage.enterCode;
  ComplexInvite? _invite;

  /// Complex of a committee request that waits for approval (AB-01).
  String? _waitingComplexId;
  bool _waitingGuard = false;

  /// Server preview of the opened code (cloud mode, Tahap 2.4).
  RemoteInvitePreview? _preview;
  HouseMemberType _memberType = HouseMemberType.owner;
  bool _houseRented = false;
  String? _error;
  bool _consumedPending = false;
  bool _submitting = false;
  bool _recheckQueued = false;
  bool _recheckManual = false;
  bool _approvedReadyToEnter = false;
  String? _approvedComplexId;
  String? _approvedRoleCode;
  bool _openedFromPendingLink = false;
  String? _lastHandledPendingCode;
  AppSession? _listenedSession;

  /// Set when the opened invite is expired, used, revoked or unknown: the
  /// page shows a clear card and asks for a new code instead of a red line.
  String? _deadInviteMessage;
  final FocusNode _codeFocus = FocusNode();
  final FocusNode _blockFocus = FocusNode();

  static const Set<String> deadInviteErrorCodes = <String>{
    'INVITE_EXPIRED',
    'INVITE_USED',
    'INVITE_REVOKED',
    'INVITE_NOT_FOUND',
    'INVITE_IN_USE',
  };

  bool get _isCloud =>
      !widget.repository.isDemoMode &&
      AppSessionScope.maybeOf(context)?.effectiveRpcGateway != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = AppSessionScope.maybeOf(context);
    if (!identical(_listenedSession, session)) {
      _listenedSession?.pendingInviteSignal.removeListener(
        _onPendingInviteSignal,
      );
      _listenedSession = session;
      _listenedSession?.pendingInviteSignal.addListener(_onPendingInviteSignal);
    }
    if (_consumedPending) return;
    _consumedPending = true;
    final pending = session?.pendingInviteCode;
    if (pending != null) {
      _lastHandledPendingCode = pending;
      _openedFromPendingLink = true;
      // The saved code stays until the server has processed it (Tahap 2.7):
      // it is cleared on success, on a dead code, or when the person leaves.
      _code.text = pending;
      if (_isCloud) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_next());
        });
      }
    }
  }

  void _onPendingInviteSignal() {
    if (!mounted || _submitting) return;
    final pending = _listenedSession?.pendingInviteCode;
    if (pending == null || pending == _lastHandledPendingCode) return;
    _lastHandledPendingCode = pending;
    _openedFromPendingLink = true;
    _code.text = pending;
    if (_isCloud) {
      unawaited(_next());
    }
  }

  @override
  void dispose() {
    _listenedSession?.pendingInviteSignal.removeListener(
      _onPendingInviteSignal,
    );
    _listenedSession = null;
    _stopWaitingChecks();
    _blockFocus.dispose();
    _codeFocus.dispose();
    _code.dispose();
    _name.dispose();
    _phone.dispose();
    _block.dispose();
    _number.dispose();
    _pin.dispose();
    _pinRepeat.dispose();
    super.dispose();
  }

  void _clearPendingCode() {
    _lastHandledPendingCode = null;
    AppSessionScope.maybeOf(context)?.pendingInviteCode = null;
  }

  bool _canReturnHomeOnLeave(AppSession? session) =>
      session != null &&
      !widget.repository.isDemoMode &&
      session.isSignedIn &&
      (session.hasActiveCloudComplex ||
          session.pendingOrRejectedRegistration != null);

  AppRoute _leaveRouteFor(AppSession? session) => _canReturnHomeOnLeave(session)
      ? session!.currentHomeRoute
      : AppRoute.startChoice;

  /// Already accepted in [complexName]: an invite link has nothing left to do,
  /// so go to the home screen instead of the form.
  void _goHomeAsMember(AppSession session, String complexName) {
    _clearPendingCode();
    session.inviteAcceptedBeforeSignIn = false;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(AppSession.alreadyMemberNotice(complexName))),
      );
    widget.nav.go(session.currentHomeRoute);
  }

  /// The invite no longer works: tell the person plainly, empty the code box,
  /// go back to it, and ask for a new code. Someone who opened an old link but
  /// is already accepted (or waiting) goes to their own screen instead, so a
  /// dead link never blocks them.
  Future<void> _showDeadInvite(String message, {InviteKind? kind}) async {
    final session = AppSessionScope.maybeOf(context);
    if (_openedFromPendingLink && session != null && _isCloud) {
      // Accepted after this phone last loaded: ask the server once more.
      if (!session.hasActiveCloudComplex && await session.openIfAccepted()) {
        return;
      }
      if (!mounted) return;
      if (kind != InviteKind.pengurus &&
          kind != InviteKind.satpam &&
          session.isAcceptedMember) {
        _goHomeAsMember(session, widget.repository.config.complexName);
        return;
      }
    }
    _clearPendingCode();
    _code.clear();
    unawaited(HapticFeedback.heavyImpact());
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Undangan tidak berlaku. $message'),
          duration: const Duration(seconds: 6),
        ),
      );
    if (_openedFromPendingLink && _canReturnHomeOnLeave(session)) {
      widget.nav.go(session!.currentHomeRoute);
      return;
    }
    setState(() {
      _stage = _JoinStage.enterCode;
      _preview = null;
      _invite = null;
      _error = null;
      _deadInviteMessage = message;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _codeFocus.requestFocus();
    });
  }

  /// True once when the person already tapped "Terima undangan" on the
  /// sign-in screen, so a resident invite is not asked twice.
  bool _consumeAcceptedBeforeSignIn() {
    final session = AppSessionScope.maybeOf(context);
    if (session == null || !session.inviteAcceptedBeforeSignIn) return false;
    session.inviteAcceptedBeforeSignIn = false;
    return true;
  }

  void _decline() {
    HapticFeedback.selectionClick();
    final session = AppSessionScope.maybeOf(context);
    _clearPendingCode();
    session?.activeJoinCode = null;
    session?.inviteAcceptedBeforeSignIn = false;
    if (!widget.nav.pop()) {
      widget.nav.go(_leaveRouteFor(session));
    }
  }

  void _acceptResidentInvite() {
    HapticFeedback.selectionClick();
    widget.nav.push(AppRoute.wargaDaftar);
  }

  String _extractCleanCode(String raw) {
    final fromLink = OnboardingLinks.extractCode(raw);
    if (fromLink != null) return fromLink;
    final trimmed = raw.trim();
    final lastSlash = trimmed.lastIndexOf('/');
    final segment = lastSlash >= 0 ? trimmed.substring(lastSlash + 1) : trimmed;
    return segment.trim().toUpperCase();
  }

  Future<void> _next() async {
    if (_submitting) return;
    final session = AppSessionScope.maybeOf(context);
    final cleanCode = _extractCleanCode(_code.text);
    final rpc = session?.effectiveRpcGateway;
    if (!widget.repository.isDemoMode && rpc != null) {
      if (cleanCode.length < 4) {
        setState(
          () => _error =
              'Masukkan kode komplek (6 karakter) atau kode undangan dari pengurus.',
        );
        return;
      }
      if (session!.isOwnComplexCode(cleanCode)) {
        _goHomeAsMember(session, widget.repository.config.complexName);
        return;
      }
      unawaited(HapticFeedback.selectionClick());
      setState(() {
        _submitting = true;
        _error = null;
      });
      try {
        final previewRes = await rpc.previewInvite(cleanCode);
        if (!mounted) return;
        if (previewRes.isFailure) {
          setState(() => _error = previewRes.errorOrNull!.message);
          return;
        }
        final preview = previewRes.valueOrNull!;
        if (preview.status == RemoteInviteStatus.pendingApproval) {
          setState(() {
            _preview = preview;
            _waitingComplexId = preview.complexId;
            _deadInviteMessage = null;
            _stage = _JoinStage.waiting;
          });
          _startWaitingChecks();
          final push = session.cloudAuth?.pushService;
          if (push != null) {
            unawaited(
              push.syncTokenIfPermitted(
                complexId: preview.complexId ?? 'waiting',
                force: true,
              ),
            );
          }
          return;
        }
        if (preview.status == RemoteInviteStatus.approved) {
          await _completeApprovedCommitteeJoin(
            complexId: preview.complexId,
            roleCode: preview.roleCode,
          );
          return;
        }
        if (!preview.isActive) {
          await _showDeadInvite(
            inviteStatusMessage(
              preview.status,
              preview.kind,
              outcome: preview.requestOutcome,
            ),
            kind: preview.kind,
          );
          return;
        }
        setState(() => _deadInviteMessage = null);
        switch (preview.kind) {
          case InviteKind.warga:
            if (preview.myStatus == RemoteRegistrationStatus.approved) {
              if (session.isAcceptedMember &&
                  widget.repository.config.complexId == preview.complexId) {
                _goHomeAsMember(session, preview.complexName ?? '');
                return;
              }
              final opened = await session.openIfAccepted(
                complexId: preview.complexId,
                notice: AppSession.alreadyMemberNotice(
                  preview.complexName ?? '',
                ),
              );
              if (!opened && mounted) {
                setState(
                  () => _error =
                      'Anda sudah diterima di ${preview.complexName ?? 'komplek ini'}, '
                      'tetapi datanya belum bisa dimuat. Coba lagi.',
                );
              }
              return;
            }
            if (preview.myStatus == RemoteRegistrationStatus.pending &&
                session.hasActiveCloudComplex) {
              // Waiting in this complex, already living in another one.
              _clearPendingCode();
              session.inviteAcceptedBeforeSignIn = false;
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                SnackBar(
                  content: Text(
                    AppSession.otherRegistrationWaitingNotice(
                      preview.complexName ?? '',
                    ),
                  ),
                ),
              );
              widget.nav.go(session.currentHomeRoute);
              return;
            }
            final waiting = session.pendingOrRejectedRegistration;
            if (preview.myStatus == RemoteRegistrationStatus.pending ||
                (waiting?.status == RemoteRegistrationStatus.pending &&
                    waiting?.joinCode?.toUpperCase() == cleanCode)) {
              // Already registered: show the status, not an empty form again.
              _clearPendingCode();
              session.inviteAcceptedBeforeSignIn = false;
              widget.nav.go(AppRoute.wargaMenunggu);
              return;
            }
            final dirRes = await rpc.lookupComplexServer(cleanCode);
            if (!mounted) return;
            final entry = dirRes.valueOrNull;
            if (entry != null &&
                entry.found &&
                entry.isDedicatedServer &&
                entry.supabaseUrl.isNotEmpty &&
                entry.supabaseUrl != session.environment.supabaseUrl) {
              setState(
                () => _error =
                    'Komplek ${entry.complexName} berjalan di server khusus (${entry.supabaseUrl}). Buka tautan resmi komplek Anda.',
              );
              return;
            }
            session.activeJoinCode = cleanCode;
            session.activeJoinComplexName = preview.complexName;
            if (_consumeAcceptedBeforeSignIn()) {
              setState(() => _error = null);
              widget.nav.push(AppRoute.wargaDaftar);
            } else {
              setState(() {
                _error = null;
                _preview = preview;
                _stage = _JoinStage.warga;
              });
            }
          case InviteKind.pengurus:
            if (CommitteePosition.fromServerCode(preview.roleCode) == null) {
              setState(
                () => _error =
                    'Undangan ini tidak menyebut jabatan. Minta link baru ke ketua.',
              );
              return;
            }
            setState(() {
              _preview = preview;
              _stage = _JoinStage.pengurus;
            });
          case InviteKind.satpam:
            setState(() {
              _preview = preview;
              _stage = _JoinStage.satpam;
            });
          case null:
            setState(
              () => _error = inviteStatusMessage(
                RemoteInviteStatus.notFound,
                null,
              ),
            );
        }
        return;
      } finally {
        if (mounted) {
          setState(() => _submitting = false);
        }
      }
    }

    if (!BackendEnvironment.isDemoBuild) {
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    final invite = widget.repository.findInvite(_code.text);
    if (invite == null) {
      setState(
        () => _error =
            'Kode tidak dikenal. Tempel link dari WhatsApp atau ketik kodenya.',
      );
      return;
    }
    if (invite.kind != InviteKind.warga &&
        !invite.isUsableAt(widget.repository.nowWib)) {
      await _showDeadInvite(
        invite.isUsed
            ? 'Link ini sudah dipakai. Minta link baru ke pengurus.'
            : 'Link sudah tidak berlaku. Minta link baru ke pengurus.',
        kind: invite.kind,
      );
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    switch (invite.kind) {
      case InviteKind.warga:
        if (_consumeAcceptedBeforeSignIn()) {
          setState(() => _error = null);
          widget.nav.push(AppRoute.wargaDaftar);
        } else {
          setState(() {
            _invite = invite;
            _stage = _JoinStage.warga;
            _error = null;
          });
        }
      case InviteKind.pengurus:
        setState(() {
          _invite = invite;
          _stage = _JoinStage.pengurus;
          _error = null;
        });
      case InviteKind.satpam:
        setState(() {
          _invite = invite;
          _stage = _JoinStage.satpam;
          _error = null;
        });
    }
  }

  String get _activeCode => _preview?.code ?? _invite?.code ?? '';

  CommitteePosition? get _position => _preview != null
      ? CommitteePosition.fromServerCode(_preview!.roleCode)
      : _invite?.position;

  /// Valid phone number carried by the committee invite (`target_phone`).
  /// When set, the invitee does not need to type their WhatsApp number again.
  String? get _invitedPhone {
    final raw = _preview?.targetPhone?.trim();
    if (raw == null || raw.isEmpty) return null;
    final normalized = AppInputValidators.normalizeIndonesianPhone(raw);
    if (!RegExp(r'^0[2-9]\d{8,12}$').hasMatch(normalized)) return null;
    return normalized;
  }

  Future<void> _acceptCommittee() async {
    if (_submitting) return;
    if (!(_committeeFormKey.currentState?.validate() ?? false)) return;
    final phone = _invitedPhone ?? _phone.text.trim();
    final session = AppSessionScope.maybeOf(context);
    final rpc = session?.effectiveRpcGateway;
    if (!widget.repository.isDemoMode && rpc != null) {
      setState(() {
        _submitting = true;
        _error = null;
      });
      try {
        final res = await rpc.acceptCommitteeInviteV2(
          code: _activeCode,
          fullName: _name.text.trim(),
          phone: phone,
          houseBlock: _block.text.trim(),
          houseNumber: _number.text.trim(),
          houseRented: _houseRented,
          memberType: _memberType.serverCode,
        );
        if (!mounted) return;
        if (res.isFailure) {
          final err = res.errorOrNull!;
          if (deadInviteErrorCodes.contains(err.code)) {
            unawaited(_showDeadInvite(err.message, kind: InviteKind.pengurus));
          } else if (err.code == 'HOUSE_HAS_COMMITTEE') {
            // 0118: the link still works; the person fixes the address.
            setState(() => _error = err.message);
            unawaited(HapticFeedback.heavyImpact());
            await showHouseHasCommitteeDialog(context, message: err.message);
            if (mounted) _blockFocus.requestFocus();
          } else {
            setState(() => _error = err.message);
          }
          return;
        }
        unawaited(HapticFeedback.mediumImpact());
        if (res.valueOrNull!.pendingApproval) {
          // AB-01: no committee access until an executive approves. 0118:
          // the code stays saved, so the waiting screen comes back after the
          // app restarts, and it is checked by itself.
          _lastHandledPendingCode = _activeCode;
          session!.pendingInviteCode = _activeCode;
          final waitingComplexId = res.valueOrNull!.complexId;
          setState(() {
            _waitingComplexId = waitingComplexId;
            _stage = _JoinStage.waiting;
          });
          _startWaitingChecks();
          final push = session.cloudAuth?.pushService;
          if (push != null) {
            unawaited(
              push.syncTokenIfPermitted(
                complexId: waitingComplexId.isNotEmpty
                    ? waitingComplexId
                    : 'waiting',
                force: true,
              ),
            );
          }
          return;
        }
        _clearPendingCode();
        session!.postLoginIntent = AppRoute.pengurusDashboard;
        await session.refreshCloudMemberships();
        await session.hydrateActiveCloudComplex();
        if (!mounted) return;
        widget.nav.go(AppRoute.pengurusDashboard);
        return;
      } finally {
        if (mounted) {
          setState(() => _submitting = false);
        }
      }
    }

    if (!widget.repository.isDemoMode) {
      // A real complex without a server connection: joining on this phone
      // only would be gone on the next start and never reach the server.
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    final res = widget.repository.acceptCommitteeInvite(
      code: _activeCode,
      fullName: _name.text,
      phone: phone,
    );
    if (res.isFailure) {
      setState(() => _error = res.errorOrNull!.message);
      return;
    }
    _clearPendingCode();
    unawaited(HapticFeedback.mediumImpact());
    widget.nav.go(AppRoute.pengurusDashboard);
  }

  /// 0123: the waiting screen checks every [_waitingCheckEvery], on resume, and
  /// immediately upon incoming FCM approval/rejection pushes.
  static const Duration _waitingCheckEvery = Duration(seconds: 10);
  Timer? _waitingTimer;
  AppLifecycleListener? _waitingLifecycle;
  StreamSubscription<Map<String, dynamic>>? _waitingPushSub;

  void _startWaitingChecks() {
    _waitingTimer?.cancel();
    _waitingTimer = Timer.periodic(
      _waitingCheckEvery,
      (_) => unawaited(_checkApproval(silent: true)),
    );
    _waitingLifecycle ??= AppLifecycleListener(
      onResume: () => unawaited(_checkApproval(silent: true)),
    );
    _waitingPushSub?.cancel();
    final push = AppSessionScope.maybeOf(context)?.cloudAuth?.pushService;
    if (push != null) {
      _waitingPushSub = push.foregroundMessages.listen((data) {
        final type = (data['type'] as String? ?? '').trim().toLowerCase();
        if (type == 'committee_join_approved' ||
            type == 'committee_join_rejected' ||
            type == 'guard_link_approved') {
          unawaited(_checkApproval(silent: true));
        }
      });
    }
  }

  void _stopWaitingChecks() {
    _waitingTimer?.cancel();
    _waitingTimer = null;
    _waitingLifecycle?.dispose();
    _waitingLifecycle = null;
    _waitingPushSub?.cancel();
    _waitingPushSub = null;
  }

  Future<void> _completeApprovedCommitteeJoin({
    String? complexId,
    String? roleCode,
  }) async {
    final session = AppSessionScope.maybeOf(context);
    if (session == null) return;
    final targetComplexId = (complexId != null && complexId.isNotEmpty)
        ? complexId
        : (_approvedComplexId ?? _waitingComplexId ?? _preview?.complexId);
    final targetRoleCode = roleCode ?? _approvedRoleCode ?? _preview?.roleCode;
    _approvedComplexId = targetComplexId;
    _approvedRoleCode = targetRoleCode;
    _stopWaitingChecks();

    final posLabel =
        CommitteePosition.fromServerCode(targetRoleCode)?.label ?? 'Pengurus';
    final targetRoute = _waitingGuard
        ? AppRoute.satpamMasukShift
        : AppRoute.pengurusDashboard;
    session.postLoginIntent = targetRoute;

    final membersRes = await session.refreshCloudMemberships();
    if (!mounted) return;
    if (membersRes.isFailure) {
      setState(() {
        _stage = _JoinStage.waiting;
        _approvedReadyToEnter = true;
        _error = membersRes.errorOrNull!.message;
      });
      return;
    }
    if (targetComplexId != null &&
        targetComplexId.isNotEmpty &&
        session.activeCloudComplexId != targetComplexId) {
      final rpc = session.effectiveRpcGateway;
      if (rpc != null) {
        final switchRes = await rpc.switchActiveComplex(targetComplexId);
        if (!mounted) return;
        if (switchRes.isFailure) {
          setState(() {
            _stage = _JoinStage.waiting;
            _approvedReadyToEnter = true;
            _error = switchRes.errorOrNull!.message;
          });
          return;
        }
        await session.refreshCloudMemberships();
        if (!mounted) return;
      }
    }
    // Clear the pending invite code before hydrating so `_baseRouteForProfile`
    // honors `postLoginIntent` (`pengurusDashboard` / `satpamMasukShift`) and
    // `_ComplexApp` transitions immediately instead of remounting `/gabung`.
    // Restore it if hydration fails so recovery remains intact across restarts.
    final savedPendingCode = session.pendingInviteCode;
    _clearPendingCode();
    session.postLoginIntent = targetRoute;
    final hydrateRes = await session.hydrateActiveCloudComplex();
    if (hydrateRes.isFailure) {
      if (savedPendingCode != null && savedPendingCode.isNotEmpty) {
        session.pendingInviteCode = savedPendingCode;
      }
      if (!mounted) return;
      setState(() {
        _stage = _JoinStage.waiting;
        _approvedReadyToEnter = true;
        _error = hydrateRes.errorOrNull!.message;
      });
      return;
    }
    _approvedReadyToEnter = false;
    unawaited(HapticFeedback.mediumImpact());
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(context.l10n.joinApprovedSuccess(posLabel)),
          duration: const Duration(seconds: 5),
        ),
      );
    widget.nav.go(targetRoute);
  }

  /// "Muat ulang & cek status" on the waiting screen (and the automatic check):
  /// opens the complex once approved, or says plainly that the request is closed.
  Future<void> _checkApproval({bool silent = false}) async {
    if (_stage != _JoinStage.waiting) return;
    if (_submitting) {
      _recheckQueued = true;
      _recheckManual = _recheckManual || !silent;
      return;
    }
    final session = AppSessionScope.maybeOf(context);
    if (session == null) return;
    final rpc = session.effectiveRpcGateway;
    setState(() {
      _submitting = true;
      if (!silent) _error = null;
    });
    try {
      if (_approvedReadyToEnter) {
        await _completeApprovedCommitteeJoin(
          complexId: _approvedComplexId,
          roleCode: _approvedRoleCode,
        );
        return;
      }
      final code = _activeCode;
      RemoteInvitePreview? preview;
      if (rpc != null && code.isNotEmpty) {
        final previewRes = await rpc.previewInvite(code);
        if (!mounted) return;
        preview = previewRes.valueOrNull;
        if (preview != null) {
          if (preview.status == RemoteInviteStatus.approved) {
            await _completeApprovedCommitteeJoin(
              complexId: preview.complexId ?? _waitingComplexId,
              roleCode: preview.roleCode ?? _preview?.roleCode,
            );
            return;
          }
          final stillWaiting =
              preview.status == RemoteInviteStatus.pendingApproval ||
              (_waitingGuard && preview.status == RemoteInviteStatus.active);
          if (stillWaiting) {
            if (!silent) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(context.l10n.joinWaitingStill)),
              );
            }
            return;
          }
          if (preview.status != RemoteInviteStatus.used) {
            _stopWaitingChecks();
            final kind =
                preview.kind ??
                (_waitingGuard ? InviteKind.satpam : InviteKind.pengurus);
            await _showDeadInvite(
              inviteStatusMessage(
                preview.status,
                kind,
                outcome: preview.requestOutcome,
              ),
              kind: kind,
            );
            return;
          }
        }
      }
      final res = await session.refreshCloudMemberships();
      if (!mounted) return;
      final complexId = _waitingComplexId ?? _preview?.complexId;
      final complexName = _preview?.complexName;
      final memberships = res.valueOrNull ?? const <RemoteComplexMembership>[];
      final approved =
          res.isSuccess &&
          memberships.isNotEmpty &&
          (complexId == null && complexName == null
              ? true
              : memberships.any(
                  (m) => complexId != null
                      ? m.complexId == complexId
                      : m.complexName == complexName,
                ));
      if (approved) {
        await _completeApprovedCommitteeJoin(
          complexId: complexId,
          roleCode: preview?.roleCode ?? _preview?.roleCode,
        );
        return;
      }
      if (res.isFailure) {
        if (!silent) {
          setState(() => _error = res.errorOrNull!.message);
        }
        return;
      }
      if (res.isSuccess &&
          preview != null &&
          preview.status == RemoteInviteStatus.used &&
          !_waitingGuard) {
        _stopWaitingChecks();
        await _showDeadInvite(
          inviteStatusMessage(RemoteInviteStatus.used, InviteKind.pengurus),
          kind: InviteKind.pengurus,
        );
        return;
      }
      if (!silent) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.joinWaitingStill)));
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
        if (_recheckQueued && _stage == _JoinStage.waiting) {
          final manual = _recheckManual;
          _recheckQueued = false;
          _recheckManual = false;
          unawaited(_checkApproval(silent: !manual));
        }
      }
    }
  }

  /// 0118: the person withdraws a committee request that still waits.
  Future<void> _cancelRequest() async {
    if (_submitting) return;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey<String>('join_cancel_dialog'),
        title: AppDialogTitle(
          title: l10n.joinCancelConfirmTitle,
          closeResult: false,
        ),
        content: Text(l10n.joinCancelConfirmBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.joinCancelKeep),
          ),
          FilledButton(
            key: const ValueKey<String>('join_cancel_confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.joinCancelConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final rpc = AppSessionScope.maybeOf(context)?.effectiveRpcGateway;
    if (rpc == null) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final res = await rpc.cancelMyCommitteeJoinRequest(_activeCode);
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        return;
      }
      _stopWaitingChecks();
      _clearPendingCode();
      _code.clear();
      setState(() {
        _stage = _JoinStage.enterCode;
        _preview = null;
        _approvedReadyToEnter = false;
        _approvedComplexId = null;
        _approvedRoleCode = null;
        _deadInviteMessage = l10n.joinCancelledMessage;
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  List<Widget> _waitingStage() {
    final session = AppSessionScope.maybeOf(context);
    final l10n = context.l10n;
    if (_approvedReadyToEnter) {
      return <Widget>[
        Icon(Icons.verified_rounded, size: 42, color: AppColors.successText),
        const SizedBox(height: 10),
        Text(
          l10n.joinApprovedReadyTitle,
          key: const ValueKey<String>('join_waiting_title'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTypography.displayFont,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const ValueKey<String>('join_waiting_check_btn'),
          onPressed: _submitting ? null : () => unawaited(_checkApproval()),
          icon: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh_rounded),
          label: Text(l10n.joinApprovedEnterBtn),
        ),
      ];
    }
    return <Widget>[
      Icon(Icons.hourglass_top_rounded, size: 40, color: AppColors.primary),
      const SizedBox(height: 10),
      Text(
        l10n.joinWaitingTitle,
        key: const ValueKey<String>('join_waiting_title'),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: AppTypography.displayFont,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        _waitingGuard ? l10n.joinWaitingGuardBody : l10n.joinWaitingBody,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 14,
          color: AppColors.textSecondary,
          height: 1.4,
        ),
      ),
      if (!widget.repository.isDemoMode &&
          session?.cloudAuth != null) ...<Widget>[
        const SizedBox(height: 16),
        PushActivationCard(session: session!),
      ],
      const SizedBox(height: 14),
      Text(
        l10n.joinWaitingAuto,
        key: const ValueKey<String>('join_waiting_auto_note'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, color: AppColors.textMuted),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        key: const ValueKey<String>('join_waiting_check_btn'),
        onPressed: _submitting ? null : () => unawaited(_checkApproval()),
        icon: _submitting
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh_rounded),
        label: Text(l10n.joinWaitingCheck),
      ),
      if (!_waitingGuard) ...<Widget>[
        const SizedBox(height: 4),
        TextButton(
          key: const ValueKey<String>('join_waiting_cancel_btn'),
          onPressed: _submitting ? null : () => unawaited(_cancelRequest()),
          child: Text(l10n.joinCancelRequest),
        ),
      ],
    ];
  }

  Future<void> _acceptGuard() async {
    if (_submitting) return;
    final pinErr = AppInputValidators.validatePin(_pin.text);
    if (pinErr != null) {
      setState(() => _error = pinErr);
      return;
    }
    if (_pin.text != _pinRepeat.text) {
      setState(() => _error = context.l10n.valPinMismatch);
      return;
    }
    final session = AppSessionScope.maybeOf(context);
    final cloudAuth = session?.cloudAuth;
    if (!widget.repository.isDemoMode && cloudAuth != null) {
      // Decision 5: a guard on their own phone signs in with Google, so the
      // phone and the guard's data are tied to that account.
      final uid = cloudAuth.currentFirebaseUser?.uid;
      if (uid == null || !session!.isSignedIn) {
        setState(() => _error = guardNeedsGoogleMessage);
        return;
      }
      setState(() {
        _submitting = true;
        _error = null;
      });
      try {
        final res = await cloudAuth.rpcGateway.acceptGuardInvite(
          code: _activeCode,
          newPin: _pin.text,
          deviceFingerprint: uid,
        );
        if (!mounted) return;
        if (res.isFailure) {
          final err = res.errorOrNull!;
          if (deadInviteErrorCodes.contains(err.code)) {
            unawaited(_showDeadInvite(err.message, kind: InviteKind.satpam));
          } else {
            setState(() => _error = err.message);
          }
          return;
        }
        _clearPendingCode();
        unawaited(HapticFeedback.mediumImpact());
        // AB-14: the phone becomes the guard's only after a committee member
        // confirms it. Until then the complex is not in the memberships.
        final members = await session.refreshCloudMemberships();
        if (!mounted) return;
        final complexName = _preview?.complexName;
        final linked =
            (members.valueOrNull ?? const <RemoteComplexMembership>[]).any(
              (m) => complexName == null || m.complexName == complexName,
            );
        if (!linked) {
          setState(() {
            _waitingGuard = true;
            _stage = _JoinStage.waiting;
          });
          _startWaitingChecks();
          unawaited(
            cloudAuth.pushService.syncTokenIfPermitted(
              complexId: 'guard_waiting',
              force: true,
            ),
          );
          return;
        }
        await session.hydrateActiveCloudComplex();
        if (!mounted) return;
        widget.nav.go(AppRoute.satpamMasukShift);
        return;
      } finally {
        if (mounted) {
          setState(() => _submitting = false);
        }
      }
    }

    if (!widget.repository.isDemoMode) {
      // A real complex without a server connection: joining on this phone
      // only would be gone on the next start and never reach the server.
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    final res = widget.repository.acceptGuardInvite(
      code: _activeCode,
      newPin: _pin.text,
    );
    if (res.isFailure) {
      setState(() => _error = res.errorOrNull!.message);
      return;
    }
    _clearPendingCode();
    unawaited(HapticFeedback.mediumImpact());
    widget.nav.go(AppRoute.satpamMasukShift);
  }

  static const String guardNeedsGoogleMessage =
      'Satpam yang memakai HP pribadi perlu masuk dengan akun Google dulu. '
      'Keluar dari layar ini, pilih "Masuk dengan Google", lalu buka link dari koordinator keamanan lagi. '
      'Kalau memakai HP pos bersama, tidak perlu link ini: minta koordinator memasangkan HP pos.';

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.joinByInviteTitle),
        leading: AppRoundBackButton(
          onPressed: () {
            if (_stage != _JoinStage.enterCode) {
              setState(() {
                _stage = _JoinStage.enterCode;
                _preview = null;
                _error = null;
              });
              return;
            }
            final session = AppSessionScope.maybeOf(context);
            _clearPendingCode();
            if (!widget.nav.pop()) {
              widget.nav.go(_leaveRouteFor(session));
            }
          },
        ),
      ),
      body: MobileResponsiveFrame(
        maxWidth: AppSpacing.formMaxWidth,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppSurfaceCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    ...switch (_stage) {
                      _JoinStage.enterCode => _codeStage(),
                      _JoinStage.warga => _residentStage(repo),
                      _JoinStage.pengurus => _committeeStage(repo),
                      _JoinStage.satpam => _guardStage(repo),
                      _JoinStage.waiting => _waitingStage(),
                    },
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        key: const ValueKey<String>('join_error_text'),
                        style: TextStyle(
                          color: AppColors.dangerText,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              const AppVersionFooter(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _codeStage() => <Widget>[
    Text(
      context.l10n.joinCodeHeadline,
      style: TextStyle(
        fontFamily: AppTypography.displayFont,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
    ),
    const SizedBox(height: 4),
    Text(
      context.l10n.joinCodeSubtitle,
      style: TextStyle(
        fontSize: 14,
        color: AppColors.textSecondary,
        height: 1.4,
      ),
    ),
    if (_deadInviteMessage != null) ...<Widget>[
      const SizedBox(height: 14),
      Container(
        key: const ValueKey<String>('invite_inactive_card'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.dangerBg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.link_off_rounded, color: AppColors.dangerText),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Undangan tidak berlaku',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.dangerText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$_deadInviteMessage Masukkan kode atau link baru di bawah ini.',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.dangerText,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
    const SizedBox(height: 14),
    TextField(
      key: const ValueKey<String>('join_code_field'),
      controller: _code,
      focusNode: _codeFocus,
      inputFormatters: AppInputFormatters.note,
      textCapitalization: TextCapitalization.characters,
      textInputAction: TextInputAction.done,
      autocorrect: false,
      onChanged: (_) {
        _openedFromPendingLink = false;
        if (_error != null) setState(() => _error = null);
      },
      onSubmitted: (_) => _next(),
      decoration: InputDecoration(
        labelText: context.l10n.fieldInviteLinkOrCode,
        hintMaxLines: 2,
        hintText: context.l10n.hintInviteCode,
        prefixIcon: const Icon(Icons.link_rounded),
      ),
    ),
    const SizedBox(height: 16),
    AppPrimaryButton(
      key: const ValueKey<String>('join_next_btn'),
      label: context.l10n.next,
      icon: Icons.arrow_forward_rounded,
      onPressed: _next,
    ),
  ];

  List<Widget> _residentStage(KomplekRepository repo) => <Widget>[
    const StatusPill(
      label: 'Undangan warga',
      tone: SemanticTone.success,
      icon: Icons.home_work_outlined,
    ),
    const SizedBox(height: 10),
    Text(
      'Anda diundang bergabung ke ${_preview?.complexName ?? repo.config.complexName}',
      key: const ValueKey<String>('join_warga_title'),
      style: TextStyle(
        fontFamily: AppTypography.displayFont,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
    ),
    const SizedBox(height: 4),
    Text(
      'Terima untuk mendaftarkan data rumah Anda: nama, WhatsApp, blok, '
      'nomor, dan status rumah (dihuni atau disewa). Pengurus lalu '
      'menyetujui pendaftarannya.',
      style: TextStyle(
        fontSize: 14,
        color: AppColors.textSecondary,
        height: 1.4,
      ),
    ),
    const SizedBox(height: 16),
    AppPrimaryButton(
      key: const ValueKey<String>('join_warga_accept_btn'),
      label: 'Terima & daftarkan rumah',
      icon: Icons.check_rounded,
      onPressed: _acceptResidentInvite,
    ),
    const SizedBox(height: 8),
    AppSecondaryButton(
      key: const ValueKey<String>('join_decline_btn'),
      label: 'Tolak undangan',
      icon: Icons.close_rounded,
      onPressed: _decline,
    ),
  ];

  List<Widget> _committeeStage(KomplekRepository repo) => <Widget>[
    StatusPill(
      label: context.l10n.committeeInviteBadge,
      tone: SemanticTone.success,
      icon: Icons.verified_outlined,
    ),
    const SizedBox(height: 10),
    Text(
      'Anda diundang menjadi ${_position?.label ?? 'pengurus'} di ${_preview?.complexName ?? repo.config.complexName}',
      style: TextStyle(
        fontFamily: AppTypography.displayFont,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
    ),
    const SizedBox(height: 4),
    Text(
      'Dari ${_preview?.inviterName ?? _invite?.createdByName ?? 'Pengurus'}. Pengurus juga warga, jadi isi juga rumah Anda di komplek ini. ${_preview != null ? 'Setelah Anda kirim, pengurus yang mengundang menyetujui dulu, lalu Anda bisa masuk.' : 'Rumah disetujui pengurus lain; selama menunggu, Anda sudah bisa memakai menu pengurus.'}',
      style: TextStyle(
        fontSize: 14,
        color: AppColors.textSecondary,
        height: 1.4,
      ),
    ),
    const SizedBox(height: 14),
    Form(
      key: _committeeFormKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextFormField(
            key: const ValueKey<String>('join_name_field'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            inputFormatters: AppInputFormatters.personName,
            validator: (v) => AppInputValidators.validateFullName(
              v,
              fieldName: context.l10n.fieldYourName,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(labelText: context.l10n.fieldYourName),
          ),
          const SizedBox(height: 12),
          if (_invitedPhone case final invitedPhone?)
            Container(
              key: const ValueKey<String>('join_invited_phone_display'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.chat_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      context.l10n.joinInvitedPhoneNote(
                        AppInputValidators.formatIndonesianPhone(invitedPhone),
                      ),
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            TextFormField(
              key: const ValueKey<String>('join_phone_field'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.done,
              inputFormatters: AppInputFormatters.phone,
              validator: (v) => AppInputValidators.validateIndonesianPhone(
                v,
                fieldName: 'Nomor WhatsApp',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                labelText: context.l10n.fieldActiveWhatsapp,
                suffixIcon: ContactPickerIconButton(
                  mediaService: widget.repository.mediaOcrService,
                  phoneController: _phone,
                  nameController: _name,
                  onPicked: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              ),
            ),
          const SizedBox(height: 12),
          AddressFields(
            block: _block,
            number: _number,
            blockFocus: _blockFocus,
            keyPrefix: 'join',
            helper: context.l10n.helperFounderHouse,
            onChanged: () {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 10),
          HouseRoleFields(
            keyPrefix: 'join',
            memberType: _memberType,
            rented: _houseRented,
            onChanged: (type, rented) => setState(() {
              _memberType = type;
              _houseRented = rented;
            }),
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    AppPrimaryButton(
      key: const ValueKey<String>('join_accept_btn'),
      label: context.l10n.btnJoinAsPosition(_position?.label ?? 'Pengurus'),
      icon: Icons.check_rounded,
      onPressed: _submitting ? null : () => unawaited(_acceptCommittee()),
    ),
    const SizedBox(height: 8),
    AppSecondaryButton(
      key: const ValueKey<String>('join_decline_btn'),
      label: 'Tolak undangan',
      icon: Icons.close_rounded,
      onPressed: _submitting ? null : _decline,
    ),
  ];

  List<Widget> _guardStage(KomplekRepository repo) {
    final guardName =
        _preview?.guardName ??
        repo.guards
            .where((g) => g.id == _invite?.guardId)
            .map((g) => g.fullName)
            .firstOrNull;
    final session = AppSessionScope.maybeOf(context);
    final needsGoogle = _isCloud && session != null && !session.isSignedIn;
    return <Widget>[
      StatusPill(
        label: context.l10n.guardPersonalPhoneBadge,
        tone: SemanticTone.success,
        icon: Icons.phone_android_rounded,
      ),
      const SizedBox(height: 10),
      Text(
        guardName == null
            ? 'Halo, buat PIN 6 angka'
            : 'Halo $guardName, buat PIN 6 angka',
        style: TextStyle(
          fontFamily: AppTypography.displayFont,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'PIN ini untuk masuk shift. HP ini akan terikat ke Anda, jadi tidak perlu memilih nama lagi. Saat masuk shift tetap wajib selfie dan berada di area komplek.',
        style: TextStyle(
          fontSize: 14,
          color: AppColors.textSecondary,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 14),
      _PinField(
        fieldKey: 'join_pin_field',
        controller: _pin,
        label: context.l10n.pinLabel,
      ),
      const SizedBox(height: 12),
      _PinField(
        fieldKey: 'join_pin_repeat_field',
        controller: _pinRepeat,
        label: context.l10n.repeatPinLabel,
      ),
      const SizedBox(height: 16),
      if (needsGoogle) ...<Widget>[
        Text(
          guardNeedsGoogleMessage,
          key: const ValueKey<String>('join_guard_google_text'),
          style: TextStyle(
            fontSize: 14,
            color: AppColors.warningText,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
      ],
      AppPrimaryButton(
        key: const ValueKey<String>('join_guard_btn'),
        label: context.l10n.savePinBtn,
        icon: Icons.lock_outline_rounded,
        onPressed: _submitting || needsGoogle
            ? null
            : () => unawaited(_acceptGuard()),
      ),
    ];
  }
}

class _FieldTitle extends StatelessWidget {
  const _FieldTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
  );
}

class _FeeField extends StatelessWidget {
  const _FeeField({
    required this.fieldKey,
    required this.controller,
    required this.label,
    this.onChanged,
  });

  /// Highest monthly amount per fee item accepted at setup.
  static const int maxMonthlyFeeIdr = 10000000;

  final String fieldKey;
  final TextEditingController controller;
  final String label;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: ValueKey<String>(fieldKey),
      controller: controller,
      onChanged: onChanged == null ? null : (_) => onChanged!(),
      keyboardType: TextInputType.number,
      inputFormatters: const <TextInputFormatter>[RupiahInputFormatter()],
      style: const TextStyle(fontFeatures: AppTypography.tabular),
      validator: (v) {
        final amount = RupiahFormatter.tryParseDigits(v ?? '');
        if (amount == null) return context.l10n.valEnterDigits;
        // Guards a slip of the thumb (one zero too many) on the first bill
        // every house receives.
        if (amount > maxMonthlyFeeIdr) {
          return 'Maksimal ${RupiahFormatter.format(maxMonthlyFeeIdr)} per '
              'item. Periksa jumlah nolnya.';
        }
        return null;
      },
      decoration: InputDecoration(labelText: label, prefixText: 'Rp '),
    );
  }
}

class _PinField extends StatelessWidget {
  const _PinField({
    required this.fieldKey,
    required this.controller,
    required this.label,
  });

  final String fieldKey;
  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: ValueKey<String>(fieldKey),
      controller: controller,
      keyboardType: TextInputType.number,
      obscureText: true,
      maxLength: 6,
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6),
      ],
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        prefixIcon: const Icon(Icons.lock_outline, size: 20),
      ),
    );
  }
}

/// Shared block/number pair used by complex creation and house registration.
class AddressFields extends StatelessWidget {
  const AddressFields({
    super.key,
    required this.block,
    required this.number,
    required this.keyPrefix,
    this.helper,
    this.onChanged,
    this.blockFocus,
  });

  final TextEditingController block;
  final TextEditingController number;
  final String keyPrefix;
  final String? helper;
  final VoidCallback? onChanged;

  /// Lets the form move the cursor back to the block, e.g. after the
  /// "one house, one officer" alert (0118).
  final FocusNode? blockFocus;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: TextFormField(
                key: ValueKey<String>('${keyPrefix}_block_field'),
                controller: block,
                focusNode: blockFocus,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => onChanged?.call(),
                inputFormatters: AppInputFormatters.houseAddress(10),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? l10n.valFillBlock : null,
                decoration: InputDecoration(
                  labelText: l10n.fieldBlock,
                  hintMaxLines: 2,
                  hintText: l10n.hintBlock,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                key: ValueKey<String>('${keyPrefix}_number_field'),
                controller: number,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => onChanged?.call(),
                inputFormatters: AppInputFormatters.houseAddress(5),
                validator: (v) => (v ?? '').trim().isEmpty
                    ? l10n.valFillHouseNumber
                    : KomplekOnboarding.normalizeAddress(
                            block.text.isEmpty ? 'A' : block.text,
                            v ?? '',
                          ) ==
                          null
                    ? l10n.valHouseNumberHint
                    : null,
                decoration: InputDecoration(
                  labelText: l10n.fieldHouseNumber,
                  hintMaxLines: 2,
                  hintText: l10n.hintHouseNumber,
                ),
              ),
            ),
          ],
        ),
        if (helper != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            helper!,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
        ],
      ],
    );
  }
}

/// The two questions that say who someone is in a house: their own role, and
/// who lives there. A tenant's house is rented by definition, so only the
/// owner and family get the second question.
class HouseRoleFields extends StatelessWidget {
  const HouseRoleFields({
    super.key,
    required this.keyPrefix,
    required this.memberType,
    required this.rented,
    required this.onChanged,
  });

  final String keyPrefix;
  final HouseMemberType memberType;
  final bool rented;
  final void Function(HouseMemberType memberType, bool rented) onChanged;

  void _pickMember(HouseMemberType type) {
    final wasTenant = memberType == HouseMemberType.tenant;
    onChanged(type, type == HouseMemberType.tenant || (!wasTenant && rented));
  }

  @override
  Widget build(BuildContext context) {
    const questionStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w700);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(context.l10n.regMemberQuestion, style: questionStyle),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: <Widget>[
            for (final (type, label) in const <(HouseMemberType, String)>[
              (HouseMemberType.owner, 'Pemilik'),
              (HouseMemberType.tenant, 'Penyewa'),
              (HouseMemberType.family, 'Anggota keluarga'),
            ])
              ChoiceChip(
                key: ValueKey<String>('${keyPrefix}_member_${type.name}'),
                label: Text(label),
                selected: memberType == type,
                onSelected: (_) => _pickMember(type),
              ),
          ],
        ),
        if (memberType != HouseMemberType.tenant) ...<Widget>[
          const SizedBox(height: 14),
          Text(context.l10n.regOccupantQuestion, style: questionStyle),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: <Widget>[
              ChoiceChip(
                key: ValueKey<String>('${keyPrefix}_house_occupied'),
                label: Text(context.l10n.regOccupantOwner),
                selected: !rented,
                onSelected: (_) => onChanged(memberType, false),
              ),
              ChoiceChip(
                key: ValueKey<String>('${keyPrefix}_house_rented'),
                label: Text(context.l10n.regOccupantTenant),
                selected: rented,
                onSelected: (_) => onChanged(memberType, true),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

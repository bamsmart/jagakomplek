import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/contact_picker_button.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Langkah 1 dari 4: pengurus creates a complex with a name and the monthly
/// dues. Everything else moves to "Lengkapi nanti" on the committee home.
class CreateComplexView extends StatefulWidget {
  const CreateComplexView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<CreateComplexView> createState() => _CreateComplexViewState();
}

class _CreateComplexViewState extends State<CreateComplexView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _complexName = TextEditingController();
  final TextEditingController _founderName = TextEditingController();
  final TextEditingController _block = TextEditingController();
  final TextEditingController _number = TextEditingController();
  final TextEditingController _securityFee = TextEditingController(
    text: RupiahFormatter.formatDigits(100000),
  );
  final TextEditingController _cleaningFee = TextEditingController(
    text: RupiahFormatter.formatDigits(100000),
  );
  String? _error;
  bool _submitting = false;

  @override
  void dispose() {
    _complexName.dispose();
    _founderName.dispose();
    _block.dispose();
    _number.dispose();
    _securityFee.dispose();
    _cleaningFee.dispose();
    super.dispose();
  }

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
        final createdRes = await cloudAuth.rpcGateway.createComplex(
          complexName: _complexName.text.trim(),
          founderName: _founderName.text.trim(),
          securityFeeIdr: security,
          cleaningFeeIdr: cleaning,
        );
        if (!mounted) return;
        if (createdRes.isFailure) {
          setState(() => _error = createdRes.errorOrNull!.message);
          return;
        }
        final created = createdRes.valueOrNull!;
        unawaited(session.refreshCloudMemberships());
        final repo = KomplekRepository.createNewComplex(
          complexName: _complexName.text,
          founderName: _founderName.text,
          founderEmail: cloudAuth.currentFirebaseUser?.email ?? '',
          founderBlock: _block.text,
          founderNumber: _number.text,
          securityFeeIdr: security,
          cleaningFeeIdr: cleaning,
          mediaOcrService: widget.repository.mediaOcrService,
          locationService: widget.repository.locationService,
          offlineQueueStorage: widget.repository.syncQueue.storage,
          isDemoMode: false,
          complexId: created.complexId,
          joinCode: created.joinCode,
          founderUserId: created.founderUserId,
        );
        session.openComplex(repo);
        return;
      } finally {
        if (mounted) {
          setState(() => _submitting = false);
        }
      }
    }

    final repo = KomplekRepository.createNewComplex(
      complexName: _complexName.text,
      founderName: _founderName.text,
      founderBlock: _block.text,
      founderNumber: _number.text,
      securityFeeIdr: security,
      cleaningFeeIdr: cleaning,
      mediaOcrService: widget.repository.mediaOcrService,
      locationService: widget.repository.locationService,
      offlineQueueStorage: widget.repository.syncQueue.storage,
    );
    session.openComplex(repo);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(l10n.createComplexTitle),
        leading: AppRoundBackButton(
          onPressed: () {
            if (!widget.nav.pop()) widget.nav.go(AppRoute.login);
          },
        ),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const _StepStrip(current: 0),
                const SizedBox(height: 14),
                AppSurfaceCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        l10n.createComplexHeadline,
                        style: TextStyle(
                          fontFamily: AppTypography.displayFont,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.createComplexSubtitle,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const ValueKey<String>('create_name_field'),
                        controller: _complexName,
                        textCapitalization: TextCapitalization.words,
                        inputFormatters: AppInputFormatters.shortText,
                        validator: (v) => (v ?? '').trim().length < 3
                            ? l10n.valComplexNameMin
                            : null,
                        decoration: InputDecoration(
                          labelText: l10n.fieldComplexName,
                          hintText: l10n.hintComplexName,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        key: const ValueKey<String>('create_founder_field'),
                        controller: _founderName,
                        textCapitalization: TextCapitalization.words,
                        inputFormatters: AppInputFormatters.personName,
                        validator: (v) => AppInputValidators.validateFullName(
                          v,
                          fieldName: l10n.fieldYourName,
                        ),
                        decoration: InputDecoration(
                          labelText: l10n.fieldYourName,
                          hintText: l10n.hintGoogleAccountName,
                        ),
                      ),
                      const SizedBox(height: 12),
                      AddressFields(
                        block: _block,
                        number: _number,
                        keyPrefix: 'create',
                        helper: l10n.helperFounderHouse,
                      ),
                      const SizedBox(height: 16),
                      _FieldTitle(l10n.sectionMonthlyDuesPerHouse),
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            child: _FeeField(
                              fieldKey: 'create_fee_security_field',
                              controller: _securityFee,
                              label: l10n.securityCategory,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _FeeField(
                              fieldKey: 'create_fee_cleaning_field',
                              controller: _cleaningFee,
                              label: l10n.cleaningCategory,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n.helperFirstBillNextMonth,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (_error != null) ...<Widget>[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: TextStyle(
                            color: AppColors.dangerText,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _JoinStage { enterCode, pengurus, satpam }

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
  final TextEditingController _pin = TextEditingController();
  final TextEditingController _pinRepeat = TextEditingController();
  _JoinStage _stage = _JoinStage.enterCode;
  ComplexInvite? _invite;
  String? _error;
  bool _consumedPending = false;
  bool _submitting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_consumedPending) return;
    _consumedPending = true;
    final session = AppSessionScope.maybeOf(context);
    final pending = session?.pendingInviteCode;
    if (pending != null) {
      session!.pendingInviteCode = null;
      _code.text = pending;
    }
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _phone.dispose();
    _pin.dispose();
    _pinRepeat.dispose();
    super.dispose();
  }

  String _extractCleanCode(String raw) {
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
      unawaited(HapticFeedback.selectionClick());
      if (cleanCode.length <= 6) {
        setState(() {
          _submitting = true;
          _error = null;
        });
        try {
          final dirRes = await rpc.lookupComplexServer(cleanCode);
          if (!mounted) return;
          if (dirRes.isSuccess) {
            final entry = dirRes.valueOrNull!;
            if (!entry.found) {
              setState(
                () => _error =
                    'Kode komplek "$cleanCode" tidak ditemukan. Periksa kembali kodenya.',
              );
              return;
            }
            if (entry.isDedicatedServer &&
                entry.supabaseUrl.isNotEmpty &&
                entry.supabaseUrl != session!.environment.supabaseUrl) {
              setState(
                () => _error =
                    'Komplek ${entry.complexName} berjalan di server khusus (${entry.supabaseUrl}). Buka tautan resmi komplek Anda.',
              );
              return;
            }
          }
          session!.activeJoinCode = cleanCode;
          setState(() => _error = null);
          widget.nav.push(AppRoute.wargaDaftar);
          return;
        } finally {
          if (mounted) {
            setState(() => _submitting = false);
          }
        }
      }
      setState(() {
        _invite = ComplexInvite(
          code: cleanCode,
          kind: InviteKind.pengurus,
          createdAtWib: widget.repository.nowWib,
          expiresAtWib: widget.repository.nowWib.add(const Duration(days: 7)),
          createdByName: 'Pengurus',
        );
        _stage = _JoinStage.pengurus;
        _error = null;
      });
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
      setState(
        () => _error = invite.isUsed
            ? 'Link ini sudah dipakai. Minta link baru ke pengurus.'
            : 'Link sudah tidak berlaku. Minta link baru ke pengurus.',
      );
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    switch (invite.kind) {
      case InviteKind.warga:
        setState(() => _error = null);
        widget.nav.push(AppRoute.wargaDaftar);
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

  Future<void> _acceptCommittee() async {
    if (_submitting) return;
    if (!(_committeeFormKey.currentState?.validate() ?? false)) return;
    final session = AppSessionScope.maybeOf(context);
    final cloudAuth = session?.cloudAuth;
    if (!widget.repository.isDemoMode && cloudAuth != null) {
      setState(() {
        _submitting = true;
        _error = null;
      });
      try {
        final res = await cloudAuth.rpcGateway.acceptCommitteeInvite(
          code: _invite!.code,
          fullName: _name.text.trim(),
          phone: _phone.text.trim(),
        );
        if (!mounted) return;
        if (res.isFailure) {
          setState(() => _error = res.errorOrNull!.message);
          return;
        }
        await session!.refreshCloudMemberships();
        final hydrateRes = await session.hydrateActiveCloudComplex();
        if (!mounted) return;
        unawaited(HapticFeedback.mediumImpact());
        if (hydrateRes.isFailure) {
          widget.nav.go(AppRoute.pengurusDashboard);
        }
        return;
      } finally {
        if (mounted) {
          setState(() => _submitting = false);
        }
      }
    }

    final res = widget.repository.acceptCommitteeInvite(
      code: _invite!.code,
      fullName: _name.text,
      phone: _phone.text,
    );
    if (res.isFailure) {
      setState(() => _error = res.errorOrNull!.message);
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    widget.nav.go(AppRoute.pengurusDashboard);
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
      setState(() {
        _submitting = true;
        _error = null;
      });
      try {
        final uid =
            cloudAuth.currentFirebaseUser?.uid ??
            'pos_${DateTime.now().millisecondsSinceEpoch}';
        final res = await cloudAuth.rpcGateway.acceptGuardInvite(
          code: _invite!.code,
          newPin: _pin.text,
          deviceFingerprint: uid,
        );
        if (!mounted) return;
        if (res.isFailure) {
          setState(() => _error = res.errorOrNull!.message);
          return;
        }
        await session!.refreshCloudMemberships();
        await session.hydrateActiveCloudComplex();
        if (!mounted) return;
        unawaited(HapticFeedback.mediumImpact());
        widget.nav.go(AppRoute.satpamMasukShift);
        return;
      } finally {
        if (mounted) {
          setState(() => _submitting = false);
        }
      }
    }

    final res = widget.repository.acceptGuardInvite(
      code: _invite!.code,
      newPin: _pin.text,
    );
    if (res.isFailure) {
      setState(() => _error = res.errorOrNull!.message);
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    widget.nav.go(AppRoute.satpamMasukShift);
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(context.l10n.joinByInviteTitle),
        leading: AppRoundBackButton(
          onPressed: () {
            if (_stage != _JoinStage.enterCode) {
              setState(() {
                _stage = _JoinStage.enterCode;
                _error = null;
              });
              return;
            }
            if (!widget.nav.pop()) widget.nav.go(AppRoute.login);
          },
        ),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: AppSurfaceCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ...switch (_stage) {
                  _JoinStage.enterCode => _codeStage(),
                  _JoinStage.pengurus => _committeeStage(repo),
                  _JoinStage.satpam => _guardStage(repo),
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
    const SizedBox(height: 14),
    TextField(
      key: const ValueKey<String>('join_code_field'),
      controller: _code,
      inputFormatters: AppInputFormatters.note,
      textCapitalization: TextCapitalization.characters,
      textInputAction: TextInputAction.done,
      autocorrect: false,
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      onSubmitted: (_) => _next(),
      decoration: InputDecoration(
        labelText: context.l10n.fieldInviteLinkOrCode,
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

  List<Widget> _committeeStage(KomplekRepository repo) => <Widget>[
    StatusPill(
      label: context.l10n.committeeInviteBadge,
      tone: SemanticTone.success,
      icon: Icons.verified_outlined,
    ),
    const SizedBox(height: 10),
    Text(
      'Anda diundang menjadi ${_invite!.position!.label} di ${repo.config.complexName}',
      style: TextStyle(
        fontFamily: AppTypography.displayFont,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
    ),
    const SizedBox(height: 4),
    Text(
      'Dari ${_invite!.createdByName}. Anda tetap tercatat sebagai warga dan bisa beralih ke mode pengurus di profil.',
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
          TextFormField(
            key: const ValueKey<String>('join_phone_field'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            inputFormatters: AppInputFormatters.phone,
            validator: (v) => AppInputValidators.validateIndonesianPhone(
              v,
              fieldName: context.l10n.fieldWhatsappOptional,
              required: false,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: context.l10n.fieldWhatsappOptional,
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
        ],
      ),
    ),
    const SizedBox(height: 16),
    AppPrimaryButton(
      key: const ValueKey<String>('join_accept_btn'),
      label: context.l10n.btnJoinAsPosition(_invite!.position!.label),
      icon: Icons.check_rounded,
      onPressed: _acceptCommittee,
    ),
  ];

  List<Widget> _guardStage(KomplekRepository repo) {
    final guardName = repo.guards
        .where((g) => g.id == _invite!.guardId)
        .map((g) => g.fullName)
        .firstOrNull;
    return <Widget>[
      StatusPill(
        label: context.l10n.guardPersonalPhoneBadge,
        tone: SemanticTone.success,
        icon: Icons.phone_android_rounded,
      ),
      const SizedBox(height: 10),
      Text(
        'Halo ${guardName ?? 'Pak Satpam'}, buat PIN 6 angka',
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
      AppPrimaryButton(
        key: const ValueKey<String>('join_guard_btn'),
        label: context.l10n.savePinBtn,
        icon: Icons.lock_outline_rounded,
        onPressed: _acceptGuard,
      ),
    ];
  }
}

/// Four dots showing where a step sits in the start-up flow.
class _StepStrip extends StatelessWidget {
  const _StepStrip({required this.current});

  final int current;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        StatusPill(
          label: context.l10n.onboardingStepProgress(
            current + 1,
            OnboardingStep.values.length,
          ),
          tone: SemanticTone.neutral,
          icon: Icons.flag_outlined,
        ),
        const SizedBox(width: 10),
        for (var i = 0; i < OnboardingStep.values.length; i++)
          Expanded(
            child: Container(
              height: 4,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: i <= current ? AppColors.primary : AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
      ],
    );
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
  });

  final String fieldKey;
  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: ValueKey<String>(fieldKey),
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: const <TextInputFormatter>[RupiahInputFormatter()],
      style: const TextStyle(fontFeatures: AppTypography.tabular),
      validator: (v) => RupiahFormatter.tryParseDigits(v ?? '') == null
          ? context.l10n.valEnterDigits
          : null,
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
  });

  final TextEditingController block;
  final TextEditingController number;
  final String keyPrefix;
  final String? helper;
  final VoidCallback? onChanged;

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
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => onChanged?.call(),
                inputFormatters: <TextInputFormatter>[
                  LengthLimitingTextInputFormatter(10),
                ],
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? l10n.valFillBlock : null,
                decoration: InputDecoration(
                  labelText: l10n.fieldBlock,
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
                inputFormatters: <TextInputFormatter>[
                  LengthLimitingTextInputFormatter(5),
                ],
                validator: (v) =>
                    KomplekOnboarding.normalizeAddress(
                          block.text.isEmpty ? 'A' : block.text,
                          v ?? '',
                        ) ==
                        null
                    ? l10n.valHouseNumberHint
                    : null,
                decoration: InputDecoration(
                  labelText: l10n.fieldHouseNumber,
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

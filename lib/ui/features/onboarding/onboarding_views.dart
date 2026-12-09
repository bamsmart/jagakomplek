import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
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
      setState(() => _error = 'Isi minimal satu iuran bulanan.');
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
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Buat komplek baru'),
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
                        'Cukup isi ini, sisanya bisa nanti',
                        style: TextStyle(
                          fontFamily: AppTypography.displayFont,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Anda menjadi Ketua. Rekening, saldo awal, titik patroli, dan aturan lain bisa dilengkapi kapan saja.',
                        style: TextStyle(
                          fontSize: 13,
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
                            ? 'Nama komplek minimal 3 huruf.'
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Nama komplek',
                          hintText: 'Contoh: Perumahan Griya Asri',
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
                          fieldName: 'Nama Anda',
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Nama Anda',
                          hintText: 'Sesuai akun Google',
                        ),
                      ),
                      const SizedBox(height: 12),
                      AddressFields(
                        block: _block,
                        number: _number,
                        keyPrefix: 'create',
                        helper:
                            'Rumah Anda sendiri. Pengurus juga warga dan ikut bayar iuran.',
                      ),
                      const SizedBox(height: 16),
                      const _FieldTitle('Iuran per rumah per bulan'),
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            child: _FeeField(
                              fieldKey: 'create_fee_security_field',
                              controller: _securityFee,
                              label: 'Keamanan',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _FeeField(
                              fieldKey: 'create_fee_cleaning_field',
                              controller: _cleaningFee,
                              label: 'Kebersihan',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Tagihan pertama terbit bulan depan. Isi 0 kalau tidak ada.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (_error != null) ...<Widget>[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: TextStyle(
                            color: AppColors.dangerText,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      AppPrimaryButton(
                        key: const ValueKey<String>('create_submit_btn'),
                        label:
                            _submitting ? 'Membuat komplek...' : 'Buat komplek',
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

  void _next() {
    final session = AppSessionScope.maybeOf(context);
    final cleanCode = _extractCleanCode(_code.text);
    if (!widget.repository.isDemoMode && session?.cloudAuth != null) {
      if (cleanCode.length < 4) {
        setState(
          () => _error =
              'Masukkan kode komplek (6 karakter) atau kode undangan dari pengurus.',
        );
        return;
      }
      HapticFeedback.selectionClick();
      if (cleanCode.length <= 6) {
        session!.activeJoinCode = cleanCode;
        setState(() => _error = null);
        widget.nav.push(AppRoute.wargaDaftar);
        return;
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
    HapticFeedback.selectionClick();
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
        if (!mounted) return;
        unawaited(HapticFeedback.mediumImpact());
        widget.nav.go(AppRoute.pengurusDashboard);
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
      setState(() => _error = 'PIN dan ulangi PIN belum sama.');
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
        final uid = cloudAuth.currentFirebaseUser?.uid ??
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
        title: const Text('Gabung lewat undangan'),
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
                      fontSize: 13,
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
          'Tempel link atau ketik kode',
          style: TextStyle(
            fontFamily: AppTypography.displayFont,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Link dikirim pengurus lewat WhatsApp. Warga juga bisa memindai poster QR di pos.',
          style: TextStyle(
            fontSize: 13,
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
          decoration: const InputDecoration(
            labelText: 'Link atau kode undangan',
            hintText: 'Contoh: K7MP4QRA',
            prefixIcon: Icon(Icons.link_rounded),
          ),
        ),
        const SizedBox(height: 16),
        AppPrimaryButton(
          key: const ValueKey<String>('join_next_btn'),
          label: 'Lanjut',
          icon: Icons.arrow_forward_rounded,
          onPressed: _next,
        ),
      ];

  List<Widget> _committeeStage(KomplekRepository repo) => <Widget>[
        const StatusPill(
          label: 'Undangan pengurus',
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
            fontSize: 13,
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
                validator: (v) => AppInputValidators.validateFullName(v,
                    fieldName: 'Nama Anda'),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: const InputDecoration(labelText: 'Nama Anda'),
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
                  fieldName: 'Nomor WhatsApp',
                  required: false,
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: const InputDecoration(
                  labelText: 'Nomor WhatsApp (opsional)',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppPrimaryButton(
          key: const ValueKey<String>('join_accept_btn'),
          label: 'Gabung sebagai ${_invite!.position!.label}',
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
      const StatusPill(
        label: 'HP pribadi satpam',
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
          fontSize: 13,
          color: AppColors.textSecondary,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 14),
      _PinField(fieldKey: 'join_pin_field', controller: _pin, label: 'PIN'),
      const SizedBox(height: 12),
      _PinField(
        fieldKey: 'join_pin_repeat_field',
        controller: _pinRepeat,
        label: 'Ulangi PIN',
      ),
      const SizedBox(height: 16),
      AppPrimaryButton(
        key: const ValueKey<String>('join_guard_btn'),
        label: 'Simpan PIN',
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
          label: 'Langkah ${current + 1} dari ${OnboardingStep.values.length}',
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
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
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
      validator: (v) =>
          RupiahFormatter.tryParseDigits(v ?? '') == null ? 'Isi angka' : null,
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
                validator: (v) => (v ?? '').trim().isEmpty ? 'Isi blok' : null,
                decoration: const InputDecoration(
                  labelText: 'Blok',
                  hintText: 'A',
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
                validator: (v) => KomplekOnboarding.normalizeAddress(
                          block.text.isEmpty ? 'A' : block.text,
                          v ?? '',
                        ) ==
                        null
                    ? 'Contoh 12 atau 12A'
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Nomor rumah',
                  hintText: '12',
                ),
              ),
            ),
          ],
        ),
        if (helper != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            helper!,
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ],
      ],
    );
  }
}

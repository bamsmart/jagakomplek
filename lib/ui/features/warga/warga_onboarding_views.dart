import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_version_footer.dart';
import 'package:jaga_komplek/ui/core/widgets/contact_link_actions.dart';
import 'package:jaga_komplek/ui/core/widgets/contact_picker_button.dart';
import 'package:jaga_komplek/ui/core/widgets/push_activation_card.dart';
import 'package:jaga_komplek/ui/core/widgets/sign_out_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// W02-Daftar-rumah: Self-registration after Google sign-in.
class RegisterHouseView extends StatefulWidget {
  const RegisterHouseView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<RegisterHouseView> createState() => _RegisterHouseViewState();
}

class _RegisterHouseViewState extends State<RegisterHouseView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _joinCodeController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _blockController = TextEditingController();
  final TextEditingController _numberController = TextEditingController();
  HouseMemberType _memberType = HouseMemberType.owner;
  bool _houseRented = false;

  /// A tenant lives in a rented house by definition. Older registrations can
  /// come back without a house status, and the server refuses a tenant in a
  /// house that is not rented, so this never depends on the hidden question.
  bool get _rentedAnswer =>
      _houseRented || _memberType == HouseMemberType.tenant;
  bool _prefilledFromSession = false;
  bool _submitting = false;

  /// The code comes from the invite link, so residents never see it. The field
  /// only appears for someone who reached this form without a link, or whose
  /// code the committee has since replaced.
  bool _askJoinCode = false;
  String? _joinCodeError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_prefilledFromSession) return;
    _prefilledFromSession = true;
    final session = AppSessionScope.maybeOf(context);
    if (session != null && !widget.repository.isDemoMode) {
      final code = session.activeJoinCode ?? widget.repository.joinCode;
      if (_joinCodeController.text.isEmpty && code.isNotEmpty) {
        _joinCodeController.text = code;
      }
      // Tahap 5.4: correcting a rejected registration.
      final wantedCode = session.activeJoinCode?.trim().toUpperCase() ?? '';
      final rejectedCode =
          session.rejectedRegistration?.joinCode?.trim().toUpperCase() ?? '';
      if (wantedCode.isNotEmpty &&
          rejectedCode.isNotEmpty &&
          wantedCode != rejectedCode) {
        // "Perbaiki data" was left for another complex's link: do not carry the
        // old address and complex name into this form.
        session.rejectedRegistration = null;
      }
      final rejected = session.rejectedRegistration;
      _askJoinCode =
          _joinCodeController.text.trim().length < 4 && rejected == null;
      if (rejected != null) {
        _blockController.text = rejected.block;
        _numberController.text = rejected.number;
        _memberType = switch (rejected.memberType) {
          'tenant' => HouseMemberType.tenant,
          'family' => HouseMemberType.family,
          _ => HouseMemberType.owner,
        };
        _houseRented = rejected.houseRented;
        // What they typed last time, not the Google name again.
        _nameController.text = rejected.fullName?.trim() ?? '';
        _phoneController.text = rejected.phone?.trim() ?? '';
      }
      final firebaseUser = session.cloudAuth?.currentFirebaseUser;
      if (firebaseUser != null) {
        if (_nameController.text.isEmpty &&
            (firebaseUser.displayName ?? '').trim().isNotEmpty) {
          _nameController.text = firebaseUser.displayName!.trim();
        }
        if (_emailController.text.isEmpty &&
            (firebaseUser.email ?? '').trim().isNotEmpty) {
          _emailController.text = firebaseUser.email!.trim();
        }
      }
    }
  }

  @override
  void dispose() {
    _joinCodeController.dispose();
    _blockController.dispose();
    _numberController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submitRegistration() async {
    if (_submitting) return;
    if (!_formKey.currentState!.validate()) return;
    final session = AppSessionScope.maybeOf(context);
    final cloudAuth = session?.cloudAuth;

    if (!widget.repository.isDemoMode && cloudAuth != null) {
      final joinCode = _joinCodeController.text.trim().toUpperCase();
      final resubmit = session!.rejectedRegistration != null;
      if (joinCode.length < 4 && !resubmit) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Masukkan kode komplek dari pengurus terlebih dahulu.',
            ),
          ),
        );
        return;
      }
      setState(() {
        _submitting = true;
        _joinCodeError = null;
      });
      // Asked now, during the tap, so the answer about this registration can
      // reach the phone. Refusing does not stop the registration.
      final push = cloudAuth.pushService;
      final pushAllowed = push.askPermission();
      try {
        final rpc = cloudAuth.rpcGateway;
        final remoteRes = resubmit && joinCode.length < 4
            ? await rpc.resubmitRegistration(
                fullName: _nameController.text.trim(),
                phone: _phoneController.text.trim(),
                block: _blockController.text.trim(),
                number: _numberController.text.trim(),
                memberType: _memberType.serverCode,
                houseRented: _rentedAnswer,
              )
            : await rpc.submitRegistrationV2(
                joinCode: joinCode,
                fullName: _nameController.text.trim(),
                phone: _phoneController.text.trim(),
                block: _blockController.text.trim(),
                number: _numberController.text.trim(),
                memberType: _memberType.serverCode,
                houseRented: _rentedAnswer,
              );
        if (!mounted) return;
        if (remoteRes.isFailure) {
          final error = remoteRes.errorOrNull!;
          if (error.code == 'COMPLEX_NOT_FOUND') {
            setState(() {
              _askJoinCode = true;
              _joinCodeError = error.message;
            });
          }
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.message)));
          return;
        }
        final submitted = remoteRes.valueOrNull!;
        unawaited(
          pushAllowed.then(
            (allowed) => allowed
                ? push.syncTokenIfPermitted(
                    complexId: 'pending:${submitted.requestId}',
                    force: true,
                  )
                : false,
          ),
        );
        if (joinCode.length >= 4) session.activeJoinCode = joinCode;
        if (session.hasActiveCloudComplex) {
          // Already living in another complex: that one stays open. The
          // waiting page would read its approval as the answer to this one.
          session.pendingInviteCode = null;
          session.rejectedRegistration = null;
          session.activeJoinCode = null;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppSession.otherRegistrationWaitingNotice(
                  _complexName(session) ?? '',
                ),
              ),
            ),
          );
          // Beranda shows "menunggu persetujuan" for someone without a house.
          unawaited(
            session.hydrateActiveCloudComplex(
              preserveRoute: true,
              inPlaceIfSameComplex: true,
            ),
          );
          widget.nav.go(session.currentHomeRoute);
          return;
        }
        // Known right away, so leaving any screen or reopening the link leads
        // back to the status instead of "Baru pertama kali?".
        session.pendingOrRejectedRegistration = RemoteMyRegistration(
          requestId: submitted.requestId,
          status: RemoteRegistrationStatus.pending,
          block: _blockController.text.trim(),
          number: _numberController.text.trim(),
          memberType: _memberType.serverCode,
          houseRented: _rentedAnswer,
          ownerConflict: submitted.ownerConflict,
          complexName: _complexName(session),
          joinCode: joinCode.length >= 4 ? joinCode : null,
        );
        // The server has the registration now; the saved link is done.
        session.pendingInviteCode = null;
        session.rejectedRegistration = null;
        await session.refreshCloudMemberships();
        if (!mounted) return;
        // Tahap 5.5: production keeps the registration on the server only;
        // no second, local copy that would show up twice.
        widget.nav.go(AppRoute.wargaMenunggu);
        return;
      } finally {
        if (mounted) {
          setState(() => _submitting = false);
        }
      }
    }

    if (!BackendEnvironment.isDemoBuild) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(BackendEnvironment.serverNotReadyMessage)),
      );
      return;
    }
    final res = widget.repository.submitResidentRegistrationByAddress(
      fullName: _nameController.text,
      phone: _phoneController.text,
      email: _emailController.text,
      block: _blockController.text,
      number: _numberController.text,
      memberType: _memberType,
      houseRented: _rentedAnswer,
    );
    if (res.isFailure) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.errorOrNull!.message)));
      return;
    }
    widget.nav.push(AppRoute.wargaMenunggu);
  }

  String? _complexName(AppSession? session) =>
      session?.rejectedRegistration?.complexName ??
      session?.activeJoinComplexName;

  @override
  Widget build(BuildContext context) {
    final typed = KomplekOnboarding.normalizeAddress(
      _blockController.text,
      _numberController.text,
    );
    final match = typed == null
        ? null
        : widget.repository.findHouseByAddress(typed.block, typed.number);
    final addressHint = typed == null
        ? 'Ketik blok dan nomor rumah Anda.'
        : match != null
        ? 'Rumah ${match.displayLabel} (${match.gang}) ada di daftar komplek.'
        : 'Rumah ${typed.block}-${typed.number} belum ada di daftar. Otomatis ditambahkan setelah pengurus menyetujui.';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.registerHouseTitle),
        leading: AppRoundBackButton(
          onPressed: () {
            if (!widget.nav.pop()) {
              widget.nav.go(AppRoute.startChoice);
            }
          },
        ),
      ),
      body: MobileResponsiveFrame(
        maxWidth: AppSpacing.formMaxWidth,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppSurfaceCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _complexName(AppSessionScope.maybeOf(context)) ??
                            widget.repository.config.complexName,
                        style: AppTypography.title(17, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Isi blok dan nomor rumah sendiri. Pengurus tinggal menyetujui.',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (_askJoinCode &&
                          !widget.repository.isDemoMode &&
                          AppSessionScope.maybeOf(context)?.cloudAuth !=
                              null) ...<Widget>[
                        TextFormField(
                          key: const ValueKey<String>('reg_join_code_field'),
                          controller: _joinCodeController,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: AppInputFormatters.shortText,
                          onChanged: (_) =>
                              setState(() => _joinCodeError = null),
                          validator: (v) =>
                              (v ?? '').trim().length < 4 &&
                                  AppSessionScope.maybeOf(
                                        context,
                                      )?.rejectedRegistration ==
                                      null
                              ? 'Kode komplek minimal 4 karakter.'
                              : null,
                          decoration: InputDecoration(
                            labelText: context.l10n.fieldComplexCode,
                            errorText: _joinCodeError,
                            hintMaxLines: 2,
                            hintText: context.l10n.hintComplexCode,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        key: const ValueKey<String>('reg_name_field'),
                        controller: _nameController,
                        inputFormatters: AppInputFormatters.personName,
                        textCapitalization: TextCapitalization.words,
                        onChanged: (_) => setState(() {}),
                        validator: AppInputValidators.validateFullName,
                        decoration: InputDecoration(
                          labelText: context.l10n.fieldFullNameKtp,
                          hintMaxLines: 2,
                          hintText: context.l10n.hintPersonNameExample,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        key: const ValueKey<String>('reg_phone_field'),
                        controller: _phoneController,
                        inputFormatters: AppInputFormatters.phone,
                        keyboardType: TextInputType.phone,
                        onChanged: (_) => setState(() {}),
                        validator: (v) =>
                            AppInputValidators.validateIndonesianPhone(
                              v,
                              fieldName: 'Nomor WhatsApp',
                            ),
                        decoration: InputDecoration(
                          labelText: context.l10n.fieldActiveWhatsapp,
                          hintMaxLines: 2,
                          hintText: context.l10n.hintPhoneExample,
                          suffixIcon: ContactPickerIconButton(
                            mediaService: widget.repository.mediaOcrService,
                            phoneController: _phoneController,
                            nameController: _nameController,
                            onPicked: (_) => setState(() {}),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        key: const ValueKey<String>('reg_email_field'),
                        controller: _emailController,
                        inputFormatters: AppInputFormatters.email,
                        keyboardType: TextInputType.emailAddress,
                        onChanged: (_) => setState(() {}),
                        validator: (v) => AppInputValidators.validateEmail(v),
                        decoration: InputDecoration(
                          labelText: context.l10n.fieldActiveEmailOptional,
                          hintMaxLines: 2,
                          hintText: context.l10n.hintEmailExample,
                        ),
                      ),
                      const SizedBox(height: 12),
                      AddressFields(
                        block: _blockController,
                        number: _numberController,
                        keyPrefix: 'reg',
                        helper: addressHint,
                        onChanged: () => setState(() {}),
                      ),
                      const SizedBox(height: 14),
                      HouseRoleFields(
                        keyPrefix: 'reg',
                        memberType: _memberType,
                        rented: _houseRented,
                        onChanged: (type, rented) => setState(() {
                          _memberType = type;
                          _houseRented = rented;
                        }),
                      ),
                      const SizedBox(height: 18),
                      Builder(
                        builder: (context) {
                          final needsCode =
                              !widget.repository.isDemoMode &&
                              AppSessionScope.maybeOf(context)?.cloudAuth !=
                                  null;
                          final codeOk =
                              !needsCode ||
                              _joinCodeController.text.trim().length >= 4 ||
                              AppSessionScope.maybeOf(
                                    context,
                                  )?.rejectedRegistration !=
                                  null;
                          final canSubmit =
                              !_submitting &&
                              codeOk &&
                              AppInputValidators.validateFullName(
                                    _nameController.text,
                                  ) ==
                                  null &&
                              AppInputValidators.validateIndonesianPhone(
                                    _phoneController.text,
                                    fieldName: 'Nomor WhatsApp',
                                  ) ==
                                  null &&
                              typed != null;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              AppPrimaryButton(
                                key: const ValueKey<String>('reg_submit_btn'),
                                label: _submitting
                                    ? 'Mengirim pendaftaran...'
                                    : 'Kirim pendaftaran',
                                icon: Icons.how_to_reg_outlined,
                                onPressed: canSubmit
                                    ? _submitRegistration
                                    : null,
                              ),
                              if (!canSubmit && !_submitting) ...<Widget>[
                                const SizedBox(height: 6),
                                Text(
                                  'Lengkapi nama, nomor WA valid, blok & nomor rumah untuk mengaktifkan tombol.',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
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
    );
  }
}

/// W03-Menunggu-persetujuan (Tahap 5.4, K9): waiting and rejected states.
/// In production it reads the user's own registration from the server, checks
/// again when the app comes back to the foreground (a push about the decision
/// brings it there) and every minute while open, and moves on by itself once
/// the house is approved.
class PendingApprovalView extends StatefulWidget {
  const PendingApprovalView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<PendingApprovalView> createState() => _PendingApprovalViewState();
}

class _PendingApprovalViewState extends State<PendingApprovalView>
    with WidgetsBindingObserver {
  /// Short enough that an approval or rejection shows up while the person
  /// is still looking at the page, light enough for a free-tier server.
  static const Duration _pollEvery = Duration(seconds: 15);

  RemoteOnboardingState? _state;
  bool _checking = false;
  bool _recheckQueued = false;
  StreamSubscription<Map<String, dynamic>>? _pushSub;
  bool _cancelling = false;
  bool _movedOn = false;
  String? _error;
  Timer? _poll;

  /// This page has shown the registration as still waiting.
  bool _sawPending = false;

  /// The rejected request already announced in a dialog, so a poll does not
  /// open the same dialog again.
  String? _rejectionShownFor;

  SupabaseRpcGateway? get _rpc => widget.repository.isDemoMode
      ? null
      : AppSessionScope.maybeOf(context)?.effectiveRpcGateway;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final session = AppSessionScope.maybeOf(context);
      final seeded = session?.pendingOrRejectedRegistration;
      if (_state == null && seeded != null) {
        setState(() {
          _state = RemoteOnboardingState(registration: seeded);
        });
      }
      if (_rpc == null) return;
      unawaited(_check());
      _poll = Timer.periodic(_pollEvery, (_) => unawaited(_check()));
      // The decision's own push updates this page at once.
      _pushSub = session?.cloudAuth?.pushService.foregroundMessages.listen((
        data,
      ) {
        final type = (data['type'] as String? ?? '').trim().toLowerCase();
        if (type == 'registration_approved' ||
            type == 'registration_rejected') {
          unawaited(_check());
        }
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    unawaited(_pushSub?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check({bool manual = false}) async {
    final rpc = _rpc;
    if (rpc == null || _movedOn) return;
    if (_checking) {
      // The running check may have asked just before the decision.
      _recheckQueued = true;
      return;
    }
    setState(() {
      _checking = true;
      if (manual) _error = null;
    });
    final res = await rpc.getMyOnboardingState();
    if (!mounted) return;
    final state = res.valueOrNull;
    setState(() {
      _checking = false;
      if (state != null) _state = state;
      if (manual && res.isFailure) _error = res.errorOrNull!.message;
    });
    // Someone who already lives here and registers another house, or an owner
    // who opened an old notification: being a member is not the answer to the
    // registration on this page.
    final member = _isMember;
    if (member && state != null && !state.isApproved) {
      // Taken out of the house (0142) while this phone still showed the
      // complex: load again, which leads back here without it.
      _movedOn = true;
      _poll?.cancel();
      final session = AppSessionScope.maybeOf(context)!;
      final res = await session.hydrateActiveCloudComplex();
      if (mounted && res.isFailure) {
        setState(() {
          _movedOn = false;
          _error = res.errorOrNull!.message;
        });
      }
      return;
    }
    final status = state?.registration?.status;
    if (status == RemoteRegistrationStatus.pending) _sawPending = true;
    if (member && status == RemoteRegistrationStatus.approved && !_sawPending) {
      _movedOn = true;
      _leave();
      return;
    }
    if (state != null &&
        (status == RemoteRegistrationStatus.approved ||
            (state.isApproved && !member))) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          key: ValueKey<String>('registration_approved_snackbar'),
          content: Text(
            'Pendaftaran rumah Anda disetujui pengurus. Selamat datang!',
          ),
          duration: Duration(seconds: 5),
        ),
      );
      unawaited(HapticFeedback.mediumImpact());
      await _moveOn();
      return;
    }
    final reg = state?.registration;
    if (state != null && reg == null) {
      // Cancelled on another phone, or closed on the server: nothing is
      // waiting any more, so do not keep the person on this page.
      _leaveClosedRegistration();
      return;
    }
    if (reg != null &&
        reg.status == RemoteRegistrationStatus.rejected &&
        _rejectionShownFor != reg.requestId) {
      _recheckQueued = false;
      _rejectionShownFor = reg.requestId;
      _poll?.cancel();
      unawaited(HapticFeedback.heavyImpact());
      await _announceRejection(reg);
      return;
    }
    if (_recheckQueued) {
      _recheckQueued = false;
      unawaited(_check());
    }
  }

  /// Already an accepted member of the complex on screen.
  bool get _isMember {
    final session = AppSessionScope.maybeOf(context);
    return session != null &&
        session.hasActiveCloudComplex &&
        session.currentHomeRoute != AppRoute.wargaMenunggu;
  }

  /// Members go back to their home; others to the start page.
  void _leave() {
    _poll?.cancel();
    final session = AppSessionScope.maybeOf(context);
    widget.nav.go(_isMember ? session!.currentHomeRoute : AppRoute.startChoice);
  }

  void _leaveClosedRegistration() {
    _movedOn = true;
    _poll?.cancel();
    if (_isMember) {
      _leave();
      return;
    }
    final session = AppSessionScope.maybeOf(context);
    session?.pendingOrRejectedRegistration = null;
    session?.rejectedRegistration = null;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text(
          'Pendaftaran ini sudah ditutup atau dibatalkan. Buka link komplek untuk mendaftar lagi.',
        ),
      ),
    );
    widget.nav.go(AppRoute.startChoice);
  }

  /// Rejected: say so right away with the reason, then go to the start page
  /// (create or join a complex), or fix the data and submit again.
  Future<void> _announceRejection(RemoteMyRegistration reg) async {
    final note = reg.rejectionNote?.trim();
    final fix = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        key: const ValueKey<String>('registration_rejected_dialog'),
        icon: Icon(Icons.block_outlined, color: AppColors.dangerText),
        title: AppDialogTitle(
          title: reg.removed
              ? 'Anda dikeluarkan dari rumah'
              : ctx.l10n.dialogRegistrationRejectedTitle,
          closeResult: false,
        ),
        content: Text(
          '${reg.removed ? 'Pengurus mengeluarkan Anda dari rumah ${reg.houseLabel}.' : 'Pengurus menolak pendaftaran rumah ${reg.houseLabel}.'}\n\n'
          'Alasan: ${note == null || note.isEmpty ? '-' : note}',
          style: const TextStyle(fontSize: 15, height: 1.4),
        ),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('registration_rejected_fix_btn'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(reg.removed ? 'Daftar lagi' : 'Perbaiki data'),
          ),
          FilledButton(
            key: const ValueKey<String>('registration_rejected_home_btn'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Ke halaman awal'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (fix == true) {
      _resubmit(reg);
    } else {
      _leave();
    }
  }

  /// Approved: reload the complex and open Beranda without closing the app.
  Future<void> _moveOn() async {
    if (_movedOn) return;
    _movedOn = true;
    _poll?.cancel();
    final session = AppSessionScope.maybeOf(context);
    if (session == null) return;
    final res = await session.enterApprovedComplex();
    if (!mounted) return;
    if (res.isFailure) {
      setState(() {
        _movedOn = false;
        _error = res.errorOrNull!.message;
      });
    }
  }

  void _resubmit(RemoteMyRegistration rejected) {
    final session = AppSessionScope.maybeOf(context);
    session?.rejectedRegistration = rejected.withContact(
      fullName: _state?.fullName,
      phone: _state?.phone,
    );
    widget.nav.push(AppRoute.wargaDaftar);
  }

  Future<void> _cancelRegistration(RemoteMyRegistration reg) async {
    final rpc = _rpc;
    if (rpc == null || _cancelling || reg.requestId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        key: const ValueKey<String>('registration_cancel_dialog'),
        title: AppDialogTitle(
          title: ctx.l10n.cancelRegistrationConfirmTitle,
          closeResult: false,
        ),
        content: Text(
          ctx.l10n.cancelRegistrationConfirmBody,
          style: const TextStyle(fontSize: 15, height: 1.4),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey<String>('registration_cancel_confirm_btn'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.cancelRegistrationConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _cancelling = true;
      _error = null;
    });
    final res = await rpc.cancelMyRegistration(registrationId: reg.requestId);
    if (!mounted) return;
    if (res.isFailure) {
      setState(() {
        _cancelling = false;
        _error = res.errorOrNull!.message;
      });
      return;
    }
    _poll?.cancel();
    final session = AppSessionScope.maybeOf(context);
    session?.pendingOrRejectedRegistration = null;
    session?.rejectedRegistration = null;
    session?.activeJoinCode = null;
    setState(() => _cancelling = false);
    if (session != null && session.hasActiveCloudComplex) {
      unawaited(
        session.hydrateActiveCloudComplex(
          preserveRoute: true,
          inPlaceIfSameComplex: true,
        ),
      );
    }
    _leave();
  }

  @override
  Widget build(BuildContext context) {
    final isCloud = _rpc != null;
    final member = _isMember;
    final session = AppSessionScope.maybeOf(context);
    final remote =
        _state?.registration ?? session?.pendingOrRejectedRegistration;
    final latest = widget.repository.registrationRequests.isNotEmpty
        ? widget.repository.registrationRequests.first
        : null;
    final rejected = remote?.status == RemoteRegistrationStatus.rejected;
    final ketua = widget.repository.demoAccounts
        .where((u) => u.committeePositions.contains(CommitteePosition.ketua))
        .firstOrNull;
    final complexSuffix =
        remote?.complexName != null && remote!.complexName!.trim().isNotEmpty
        ? ' · ${remote.complexName!.trim()}'
        : '';
    final title = remote != null
        ? 'Rumah ${remote.houseLabel}$complexSuffix'
        : latest != null
        ? '${latest.fullName} · Rumah ${latest.houseLabel}'
        : 'Pendaftaran rumah terkirim';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(
          rejected
              ? (remote!.removed
                    ? 'Dikeluarkan dari rumah'
                    : 'Pendaftaran ditolak')
              : context.l10n.waitingApprovalTitle,
        ),
        // Production: closing means signing out, so a waiting resident never
        // lands on "Baru pertama kali?" and makes a second complex by mistake.
        // Signing in again brings them straight back here.
        leading: IconButton(
          key: const ValueKey<String>('registration_close_btn'),
          tooltip: member
              ? 'Kembali'
              : isCloud
              ? 'Keluar'
              : null,
          icon: Icon(
            member
                ? Icons.arrow_back_rounded
                : isCloud
                ? Icons.logout_rounded
                : Icons.close,
          ),
          onPressed: () async {
            if (member) {
              _leave();
              return;
            }
            if (isCloud) {
              await confirmAndSignOut(context, nav: widget.nav);
              return;
            }
            widget.nav.go(AppRoute.login);
          },
        ),
      ),
      body: MobileResponsiveFrame(
        maxWidth: AppSpacing.formMaxWidth,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppSurfaceCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (rejected)
                      StatusPill(
                        key: const ValueKey<String>(
                          'registration_rejected_pill',
                        ),
                        label: remote!.removed
                            ? 'Dikeluarkan pengurus'
                            : 'Ditolak pengurus',
                        tone: SemanticTone.danger,
                        icon: Icons.block_outlined,
                      )
                    else
                      StatusPill(
                        label: context.l10n.waitingAdminApprovalBadge,
                        tone: SemanticTone.warning,
                        icon: Icons.hourglass_top_outlined,
                      ),
                    const SizedBox(height: 12),
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    if (rejected) ...<Widget>[
                      Text(
                        'Alasan dari pengurus:',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        remote!.rejectionNote?.trim().isNotEmpty == true
                            ? remote.rejectionNote!.trim()
                            : '-',
                        key: const ValueKey<String>('registration_reject_note'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      AppPrimaryButton(
                        key: const ValueKey<String>(
                          'registration_resubmit_btn',
                        ),
                        label: remote.removed
                            ? 'Daftar rumah lagi'
                            : 'Perbaiki dan ajukan ulang',
                        icon: Icons.edit_outlined,
                        onPressed: () => _resubmit(remote),
                      ),
                      const SizedBox(height: 8),
                      AppSecondaryButton(
                        key: const ValueKey<String>(
                          'registration_start_over_btn',
                        ),
                        label: member
                            ? 'Ke beranda'
                            : 'Ke halaman awal (buat atau gabung komplek)',
                        icon: Icons.home_outlined,
                        onPressed: _leave,
                      ),
                    ] else ...<Widget>[
                      Text(
                        'Ketua atau Sekretaris akan memeriksa data Anda. Setelah disetujui, halaman ini pindah sendiri dan tagihan bulan ini langsung muncul.',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                      if (remote?.ownerConflict == true) ...<Widget>[
                        const SizedBox(height: 10),
                        Text(
                          'Rumah ini sudah punya pemilik terdaftar. Pengurus akan memastikannya dulu.',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.warningText,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      if (isCloud)
                        AppPrimaryButton(
                          key: const ValueKey<String>('registration_check_btn'),
                          label: _checking ? 'Memeriksa...' : 'Cek status',
                          icon: Icons.refresh_rounded,
                          onPressed: _checking
                              ? null
                              : () => unawaited(_check(manual: true)),
                        ),
                      if (isCloud &&
                          remote != null &&
                          remote.requestId.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        AppSecondaryButton(
                          key: const ValueKey<String>(
                            'registration_cancel_btn',
                          ),
                          label: _cancelling
                              ? context.l10n.cancellingRegistrationLabel
                              : context.l10n.cancelRegistrationBtn,
                          icon: Icons.close_rounded,
                          onPressed: _cancelling
                              ? null
                              : () => unawaited(_cancelRegistration(remote)),
                        ),
                      ],
                    ],
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        style: TextStyle(color: AppColors.dangerText),
                      ),
                    ],
                    const SizedBox(height: 10),
                    if (ketua != null && ketua.phone.isNotEmpty) ...<Widget>[
                      AppSecondaryButton(
                        label:
                            'Hubungi Ketua (${AppInputValidators.formatIndonesianPhone(ketua.phone)})',
                        icon: Icons.call_outlined,
                        onPressed: () => unawaited(
                          dialPhoneNumber(context, ketua.phone, ketua.fullName),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (!isCloud)
                      AppPrimaryButton(
                        label: context.l10n.backToLoginDemoBtn,
                        onPressed: () => widget.nav.go(AppRoute.login),
                      ),
                  ],
                ),
              ),
              if (!rejected && session?.cloudAuth != null) ...<Widget>[
                const SizedBox(height: 12),
                _DecisionPushCard(session: session!),
              ],
              const SizedBox(height: 8),
              const AppVersionFooter(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Whether this phone will be told about the decision, with the button to turn
/// notifications on when it will not.
class _DecisionPushCard extends StatelessWidget {
  const _DecisionPushCard({required this.session});

  final AppSession session;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: session.cloudAuth!.pushService.tokenListenable,
      builder: (context, token, _) {
        if (token == null || token.isEmpty) {
          return PushActivationCard(
            session: session,
            description: context.l10n.regPushPrompt,
            successMessage: context.l10n.regPushActive,
          );
        }
        return Row(
          key: const ValueKey<String>('registration_push_active'),
          children: <Widget>[
            Icon(
              Icons.notifications_active_outlined,
              size: 20,
              color: AppColors.successText,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.l10n.regPushActive,
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                  height: 1.35,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Tahap 5.6, UC-13: "Lengkapi data diri", once after approval. Required only
/// when a required field is still missing; everything else is optional.
/// A new WhatsApp number goes to the committee as a request.
class ProfileCompletionView extends StatefulWidget {
  const ProfileCompletionView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<ProfileCompletionView> createState() => _ProfileCompletionViewState();
}

class _ProfileCompletionViewState extends State<ProfileCompletionView> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _emergencyName = TextEditingController();
  final TextEditingController _emergencyPhone = TextEditingController();
  bool _reminder = true;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  RemoteOnboardingState? _state;

  SupabaseRpcGateway? get _rpc => widget.repository.isDemoMode
      ? null
      : AppSessionScope.maybeOf(context)?.effectiveRpcGateway;

  bool get _hasMissing => _state?.missing.isNotEmpty ?? false;

  @override
  void initState() {
    super.initState();
    final user = widget.repository.currentUser;
    _name.text = user.fullName;
    _phone.text = user.phone;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _emergencyName.dispose();
    _emergencyPhone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rpc = _rpc;
    if (rpc == null) {
      setState(() => _loading = false);
      return;
    }
    final res = await rpc.getMyOnboardingState();
    if (!mounted) return;
    final state = res.valueOrNull;
    setState(() {
      _loading = false;
      _state = state;
      if (state != null) {
        if (state.fullName.isNotEmpty) _name.text = state.fullName;
        _phone.text = state.phone;
        _emergencyName.text = state.emergencyContactName ?? '';
        _emergencyPhone.text = state.emergencyContactPhone ?? '';
        _reminder = state.whatsappReminderEnabled;
      }
    });
  }

  void _goHome() {
    final user = widget.repository.currentUser;
    final session = AppSessionScope.maybeOf(context);
    final preferDashboard =
        session?.postLoginIntent == AppRoute.pengurusDashboard;
    if (preferDashboard) session?.postLoginIntent = null;
    widget.nav.go(
      user.hasCommitteeRole && (user.houseIds.isEmpty || preferDashboard)
          ? AppRoute.pengurusDashboard
          : AppRoute.wargaHome,
    );
  }

  Future<void> _save({required bool skip}) async {
    final rpc = _rpc;
    if (rpc == null) {
      _goHome();
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    final res = skip
        ? await rpc.updateMyProfile()
        : await rpc.updateMyProfile(
            fullName: _name.text.trim(),
            newPhone: _phone.text.trim().isEmpty
                ? null
                : AppInputValidators.normalizeIndonesianPhone(_phone.text),
            emergencyName: _emergencyName.text.trim(),
            emergencyPhone: _emergencyPhone.text.replaceAll(
              RegExp('[^0-9+]'),
              '',
            ),
            whatsappReminder: _reminder,
          );
    if (!mounted) return;
    if (res.isFailure) {
      setState(() {
        _saving = false;
        _error = res.errorOrNull!.message;
      });
      return;
    }
    if (res.valueOrNull == true) {
      messenger?.showSnackBar(
        const SnackBar(
          content: Text(
            'Nomor WA baru dikirim ke pengurus. Nomor lama tetap dipakai sampai disetujui.',
          ),
        ),
      );
    }
    final session = AppSessionScope.maybeOf(context);
    await session?.hydrateActiveCloudComplex(
      preserveRoute: true,
      inPlaceIfSameComplex: true,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    _goHome();
  }

  @override
  Widget build(BuildContext context) {
    final phoneLocked =
        (_state?.phone ?? '').isNotEmpty && !_state!.missing.contains('phone');
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: AppBarTitle(context.l10n.profileCompletionTitle),
      ),
      body: MobileResponsiveFrame(
        maxWidth: AppSpacing.formMaxWidth,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    AppSurfaceCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            _hasMissing
                                ? 'Ada data wajib yang belum terisi. Lengkapi dulu sebelum lanjut.'
                                : 'Rumah Anda sudah disetujui. Data di bawah ini opsional dan bisa diubah kapan saja di Profil.',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            key: const ValueKey<String>('profile_name_field'),
                            controller: _name,
                            textCapitalization: TextCapitalization.words,
                            inputFormatters: AppInputFormatters.personName,
                            decoration: InputDecoration(
                              labelText: context.l10n.fieldFullNameKtp,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            key: const ValueKey<String>('profile_phone_field'),
                            controller: _phone,
                            keyboardType: TextInputType.phone,
                            inputFormatters: AppInputFormatters.phone,
                            decoration: InputDecoration(
                              labelText: context.l10n.fieldActiveWhatsapp,
                              helperText: phoneLocked
                                  ? 'Nomor baru dikirim ke pengurus untuk disetujui.'
                                  : null,
                            ),
                          ),
                          if (_state?.pendingPhone != null) ...<Widget>[
                            const SizedBox(height: 6),
                            Text(
                              'Menunggu persetujuan nomor ${_state!.pendingPhone}.',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.warningText,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'Kontak darurat (opsional)',
                            style: AppTypography.title(
                              15,
                              weight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            key: const ValueKey<String>(
                              'profile_emergency_name',
                            ),
                            controller: _emergencyName,
                            textCapitalization: TextCapitalization.words,
                            inputFormatters: AppInputFormatters.personName,
                            decoration: InputDecoration(
                              labelText: context.l10n.fieldEmergencyContactName,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            key: const ValueKey<String>(
                              'profile_emergency_phone',
                            ),
                            controller: _emergencyPhone,
                            keyboardType: TextInputType.phone,
                            inputFormatters: AppInputFormatters.phone,
                            decoration: InputDecoration(
                              labelText:
                                  context.l10n.fieldEmergencyContactPhone,
                            ),
                          ),
                          SwitchListTile(
                            key: const ValueKey<String>(
                              'profile_reminder_switch',
                            ),
                            contentPadding: EdgeInsets.zero,
                            value: _reminder,
                            onChanged: (v) => setState(() => _reminder = v),
                            title: Text(context.l10n.profileWaReminderTitle),
                            subtitle: Text(
                              context.l10n.profileWaReminderSubtitle,
                            ),
                          ),
                          Text(
                            'Anggota keluarga dan kendaraan bisa ditambahkan nanti dari menu Rumah.',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (_error != null) ...<Widget>[
                            const SizedBox(height: 10),
                            Text(
                              _error!,
                              style: TextStyle(color: AppColors.dangerText),
                            ),
                          ],
                          const SizedBox(height: 16),
                          AppPrimaryButton(
                            key: const ValueKey<String>('profile_save_btn'),
                            label: _saving
                                ? 'Menyimpan...'
                                : 'Simpan dan lanjut',
                            icon: Icons.check_rounded,
                            onPressed: _saving
                                ? null
                                : () => unawaited(_save(skip: false)),
                          ),
                          if (!_hasMissing) ...<Widget>[
                            const SizedBox(height: 8),
                            TextButton(
                              key: const ValueKey<String>('profile_skip_btn'),
                              onPressed: _saving
                                  ? null
                                  : () => unawaited(_save(skip: true)),
                              child: const Text('Lewati, isi nanti'),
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
}

/// W05-Daftarkan-penyewa: Homeowner registers a tenant with lease end date.
class RegisterTenantView extends StatefulWidget {
  const RegisterTenantView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<RegisterTenantView> createState() => _RegisterTenantViewState();
}

/// The same day [months] later, or the last day of that month when it is
/// shorter (31 Agustus + 6 bulan = 28 Februari).
DateTime leaseEndAfter(DateTime start, int months) {
  final lastDay = DateTime(start.year, start.month + months + 1, 0).day;
  return DateTime(
    start.year,
    start.month + months,
    start.day > lastDay ? lastDay : start.day,
  );
}

class _RegisterTenantViewState extends State<RegisterTenantView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  int _leaseMonths = 12;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final house = widget.repository.currentHouse;
    final endDate = leaseEndAfter(widget.repository.nowWib, _leaseMonths);

    return WargaShell(
      nav: widget.nav,
      title: context.l10n.registerTenantTitle,
      titleBadge: house.displayLabel,
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppSurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Selama masa sewa aktif, penyewa dapat melihat tagihan bulanan dan mengakses tombol darurat pos satpam.',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _nameController,
                      inputFormatters: AppInputFormatters.personName,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => setState(() {}),
                      validator: (v) => AppInputValidators.validateFullName(
                        v,
                        fieldName: context.l10n.fieldTenantName,
                      ),
                      decoration: InputDecoration(
                        labelText: context.l10n.fieldTenantName,
                        hintMaxLines: 2,
                        hintText: context.l10n.hintTenantName,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _phoneController,
                      inputFormatters: AppInputFormatters.phone,
                      keyboardType: TextInputType.phone,
                      onChanged: (_) => setState(() {}),
                      validator: (v) =>
                          AppInputValidators.validateIndonesianPhone(
                            v,
                            fieldName: context.l10n.fieldTenantPhone,
                          ),
                      decoration: InputDecoration(
                        labelText: context.l10n.fieldTenantPhone,
                        hintMaxLines: 2,
                        hintText: context.l10n.hintPhoneExample,
                        suffixIcon: ContactPickerIconButton(
                          mediaService: widget.repository.mediaOcrService,
                          phoneController: _phoneController,
                          nameController: _nameController,
                          onPicked: (_) => setState(() {}),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _emailController,
                      inputFormatters: AppInputFormatters.email,
                      keyboardType: TextInputType.emailAddress,
                      onChanged: (_) => setState(() {}),
                      validator: (v) => AppInputValidators.validateEmail(v),
                      decoration: InputDecoration(
                        labelText: context.l10n.fieldTenantEmailOptional,
                        hintMaxLines: 2,
                        hintText: context.l10n.hintTenantEmail,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Masa sewa berlaku',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: <int>[6, 12, 24].map((m) {
                        return ChoiceChip(
                          label: Text('$m bulan'),
                          selected: _leaseMonths == m,
                          onSelected: (_) => setState(() => _leaseMonths = m),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Berakhir sekitar: ${WibDateTime.formatDayMonthYear(endDate)}',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Builder(
                      builder: (context) {
                        final canSubmit =
                            AppInputValidators.validateFullName(
                                  _nameController.text,
                                  fieldName: 'Nama penyewa',
                                ) ==
                                null &&
                            AppInputValidators.validateIndonesianPhone(
                                  _phoneController.text,
                                  fieldName: 'Nomor HP penyewa',
                                ) ==
                                null &&
                            AppInputValidators.validateEmail(
                                  _emailController.text,
                                ) ==
                                null;
                        return AppPrimaryButton(
                          label: 'Daftarkan penyewa',
                          icon: Icons.person_add_outlined,
                          onPressed: canSubmit
                              ? () {
                                  if (!_formKey.currentState!.validate()) {
                                    return;
                                  }
                                  final res = widget.repository
                                      .registerTenantByOwner(
                                        tenantName: _nameController.text,
                                        tenantPhone: _phoneController.text,
                                        tenantEmail: _emailController.text,
                                        leaseEndDateWib: endDate,
                                      );
                                  if (res.isFailure) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(res.errorOrNull!.message),
                                      ),
                                    );
                                    return;
                                  }
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Penyewa diajukan dan menunggu persetujuan pengurus.',
                                      ),
                                    ),
                                  );
                                  widget.nav.pop();
                                }
                              : null,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// W06-Notifikasi: pilihan notifikasi yang benar-benar dipakai server.
class NotificationSettingsView extends StatelessWidget {
  const NotificationSettingsView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final user = repository.currentUser;

    return WargaShell(
      nav: nav,
      title: context.l10n.notificationSettingsTitle,
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (!repository.isDemoMode &&
                AppSessionScope.maybeOf(context)?.cloudAuth !=
                    null) ...<Widget>[
              PushActivationCard(session: AppSessionScope.maybeOf(context)!),
              const SizedBox(height: 12),
            ],
            AppSurfaceCard(
              child: Column(
                children: <Widget>[
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    key: const ValueKey<String>('notif_dues_switch'),
                    value: user.whatsappReminderEnabled,
                    onChanged: repository.toggleWhatsappReminder,
                    title: const Text(
                      'Pengingat iuran bulanan',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Diingatkan setiap siang selama iuran belum lunas',
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    key: const ValueKey<String>('notif_announcement_switch'),
                    value: user.announcementPushEnabled,
                    onChanged: repository.setAnnouncementPush,
                    title: const Text(
                      'Pengumuman pengurus komplek',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Kerja bakti, rapat warga, dan info penting. Bila dimatikan, pengumuman tetap bisa dibaca di aplikasi.',
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      'Alarm darurat, hasil verifikasi pembayaran, dan jawaban keluhan selalu dikirim.',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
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

/// W42-Pasang-aplikasi: iPhone Safari PWA & Android Chrome installation steps.
class InstallAppGuideView extends StatelessWidget {
  const InstallAppGuideView({super.key, required this.nav});

  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    return WargaShell(
      nav: nav,
      title: context.l10n.installGuideTitle,
      showBackButton: true,
      body: const SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppSurfaceCard(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  StatusPill(
                    label: 'Pengguna iPhone (Safari · iOS 16.4+)',
                    tone: SemanticTone.success,
                  ),
                  SizedBox(height: 10),
                  Text(
                    '1. Buka halaman Jaga Komplek di browser Safari.\n'
                    '2. Ketuk ikon Bagikan (kotak dengan panah ke atas) di bagian bawah.\n'
                    '3. Pilih "Tambah ke Layar Utama" (Add to Home Screen).\n'
                    '4. Ketuk "Tambah" di pojok kanan atas.\n'
                    '5. Buka aplikasi dari ikon di Layar Utama, lalu masuk ke Profil → Pengaturan Notifikasi → ketuk "Aktifkan notifikasi" agar alarm darurat & verifikasi iuran masuk.',
                    style: TextStyle(fontSize: 14, height: 1.5),
                  ),
                ],
              ),
            ),
            SizedBox(height: 12),
            AppSurfaceCard(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  StatusPill(
                    label: 'Pengguna Android (Play Store / Chrome)',
                    tone: SemanticTone.neutral,
                  ),
                  SizedBox(height: 10),
                  Text(
                    '1. Unduh aplikasi Jaga Komplek dari Play Store, atau\n'
                    '2. Buka di Google Chrome lalu ketuk menu ⋮ -> "Tambahkan ke layar utama".',
                    style: TextStyle(fontSize: 14, height: 1.5),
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

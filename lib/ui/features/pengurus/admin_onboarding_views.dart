import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/share_service.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/contact_picker_button.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_readiness_actions.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// "Mulai pakai": the four steps that make a new complex usable, at the top of
/// the committee home until all are done.
class AdminStartCard extends StatelessWidget {
  const AdminStartCard({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  Widget build(BuildContext context) {
    final done = repository.onboardingDoneCount;
    final total = OnboardingStep.values.length;
    return AppSurfaceCard(
      key: const ValueKey<String>('admin_start_card'),
      padding: const EdgeInsets.all(16),
      borderColor: AppColors.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Mulai pakai',
                  style: TextStyle(
                    fontFamily: AppTypography.displayFont,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              StatusPill(
                label: '$done dari $total selesai',
                tone: done == total
                    ? SemanticTone.success
                    : SemanticTone.warning,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Semua dari HP ini. Tidak perlu Excel.',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: done / total,
              minHeight: 6,
              backgroundColor: AppColors.border,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          for (final step in OnboardingStep.values)
            _StepRow(
              step: step,
              isDone: repository.isOnboardingStepDone(step),
              action: switch (step) {
                OnboardingStep.buatKomplek => null,
                OnboardingStep.ajakPengurus =>
                  repository.currentUser.committeePositions.contains(
                        CommitteePosition.ketua,
                      )
                      ? (
                          'Kirim link',
                          () => showInviteCommitteeSheet(context, repository),
                        )
                      : null,
                OnboardingStep.siapkanSatpam =>
                  repository.currentUser.canManageGuards
                      ? ('Atur', () => showGuardSetupSheet(context, repository))
                      : null,
                OnboardingStep.undangWarga => (
                  'Bagikan',
                  () => showInviteResidentsSheet(context, repository),
                ),
              },
            ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.isDone, this.action});

  final OnboardingStep step;
  final bool isDone;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: <Widget>[
          Icon(
            isDone ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 22,
            color: isDone ? AppColors.successText : AppColors.textMuted,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  step.title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  step.hint,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (action != null)
            TextButton(
              key: ValueKey<String>('start_step_${step.name}'),
              onPressed: action!.$2,
              child: Text(action!.$1),
            ),
        ],
      ),
    );
  }
}

/// "Lengkapi nanti": optional set-up that never blocks residents or guards.
class AdminLaterTasksCard extends StatelessWidget {
  const AdminLaterTasksCard({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final pending = repository.pendingSetupTasks;
    if (pending.isEmpty) return const SizedBox.shrink();
    final isAuditor = repository.currentUser.isAuditorOnly;
    return AppSurfaceCard(
      key: const ValueKey<String>('admin_later_card'),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.only(right: 8),
          childrenPadding: EdgeInsets.zero,
          title: Text(
            'Lengkapi nanti (${pending.length})',
            style: TextStyle(
              fontFamily: AppTypography.displayFont,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            'Opsional. Warga dan satpam sudah bisa memakai aplikasi.',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          children: <Widget>[
            for (final task in pending)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            task.id.title,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            task.id.hint,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      key: ValueKey<String>('later_open_${task.id.name}'),
                      onPressed: () => switch (task.id) {
                        SetupTaskId.titikPatroli => showCheckpointSheet(
                          context,
                          repository,
                        ),
                        SetupTaskId.rekening => showBankAccountSheet(
                          context,
                          repository,
                        ),
                        _ => nav.selectAdminSection(task.id.adminSection),
                      },
                      child: const Text('Buka'),
                    ),
                    if (!isAuditor)
                      IconButton(
                        key: ValueKey<String>('later_done_${task.id.name}'),
                        tooltip: 'Sudah / lewati',
                        onPressed: () => repository.dismissSetupTask(task.id),
                        icon: const Icon(Icons.done_rounded, size: 20),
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

// -----------------------------------------------------------------------------
// Sheets
// -----------------------------------------------------------------------------

Future<void> _share(BuildContext context, String text) async {
  unawaited(HapticFeedback.lightImpact());
  final messenger = ScaffoldMessenger.maybeOf(context);
  final opened = await ShareService.shareText(text);
  if (!opened) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Disalin. Tempel di WhatsApp.')),
      );
  }
}

Future<void> _showSheet(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: builder(ctx),
      ),
    ),
  );
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.title, this.subtitle);

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: TextStyle(
            fontFamily: AppTypography.displayFont,
            fontSize: 19,
            fontWeight: FontWeight.w700,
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
      ],
    );
  }
}

/// Big, readable code with the link underneath.
class _CodeBox extends StatelessWidget {
  const _CodeBox({required this.code, required this.link});

  final String code;
  final String link;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: <Widget>[
          SelectableText(
            code,
            key: const ValueKey<String>('invite_code_text'),
            style: AppTypography.mono(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            link,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Langkah 2: ketua picks a position and sends the link over WhatsApp.
Future<void> showInviteCommitteeSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (_) => _InviteCommitteeSheet(repository));
}

class _InviteCommitteeSheet extends StatefulWidget {
  const _InviteCommitteeSheet(this.repository);

  final KomplekRepository repository;

  @override
  State<_InviteCommitteeSheet> createState() => _InviteCommitteeSheetState();
}

class _InviteCommitteeSheetState extends State<_InviteCommitteeSheet> {
  static const List<CommitteePosition> _positions = <CommitteePosition>[
    CommitteePosition.bendahara,
    CommitteePosition.koordinatorKeamanan,
    CommitteePosition.sekretaris,
    CommitteePosition.pemeriksaKas,
  ];

  CommitteePosition _position = CommitteePosition.bendahara;
  ComplexInvite? _invite;
  String? _error;
  bool _busy = false;
  bool _loadedFromServer = false;

  KomplekRepository get _repo => widget.repository;

  /// Cloud mode: invites live on the server (Tahap 2.3), not on this phone.
  SupabaseRpcGateway? get _rpc {
    if (_repo.isDemoMode) return null;
    return AppSessionScope.maybeOf(context)?.effectiveRpcGateway;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedFromServer) return;
    _loadedFromServer = true;
    if (_rpc != null) unawaited(_refreshFromServer());
  }

  Future<void> _refreshFromServer() async {
    final rpc = _rpc;
    if (rpc == null) return;
    final res = await rpc.listInvites();
    if (!mounted) return;
    final rows = res.valueOrNull;
    if (rows == null) return;
    _repo.replaceInvitesFromServer(
      rows.map((r) => r.toComplexInvite()).toList(),
    );
    setState(() {});
  }

  String _message(ComplexInvite i) =>
      'Halo, Anda diundang menjadi ${i.position?.label ?? 'pengurus'} di '
      '${_repo.config.complexName} lewat aplikasi Jaga Komplek. '
      'Pasang aplikasinya, lalu buka link ini: ${i.link} '
      '(berlaku 7 hari, hanya untuk satu orang).';

  Future<void> _create() async {
    if (_busy) return;
    final rpc = _rpc;
    if (rpc == null) {
      final res = _repo.createCommitteeInvite(_position);
      setState(() {
        _invite = res.valueOrNull;
        _error = res.errorOrNull?.message;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await rpc.createCommitteeInvite(_position.serverCode);
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        return;
      }
      final now = _repo.nowWib;
      setState(() {
        _invite = ComplexInvite(
          code: res.valueOrNull!,
          kind: InviteKind.pengurus,
          position: _position,
          createdAtWib: now,
          expiresAtWib: now.add(ComplexInvite.validity),
          createdByName: _repo.currentUser.fullName,
        );
      });
      unawaited(HapticFeedback.mediumImpact());
      await _refreshFromServer();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke(ComplexInvite i) async {
    if (_busy) return;
    final rpc = _rpc;
    if (rpc == null) {
      _repo.revokeInvite(i.code);
      setState(() {
        if (_invite?.code == i.code) _invite = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await rpc.revokeInvite(i.code);
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        return;
      }
      setState(() {
        if (_invite?.code == i.code) _invite = null;
      });
      await _refreshFromServer();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Warns before a second link goes out for the same position.
  String? _warningFor(CommitteePosition p) {
    final holders = <String>[
      if (_repo.currentUser.committeePositions.contains(p))
        _repo.currentUser.fullName,
      for (final u in _repo.otherCommitteeMembers)
        if (u.committeePositions.contains(p)) u.fullName,
    ];
    if (holders.isNotEmpty) {
      return '${p.label} sudah dipegang ${holders.join(', ')}. '
          'Buat link baru hanya kalau memang perlu orang kedua.';
    }
    final now = _repo.nowWib;
    final active = _repo.invites.where(
      (i) =>
          i.kind == InviteKind.pengurus && i.position == p && i.isUsableAt(now),
    );
    if (active.isNotEmpty) {
      return 'Masih ada link ${p.label} yang belum dibuka (${active.first.code}). '
          'Kirim ulang link itu, atau batalkan dulu sebelum membuat yang baru.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final invite = _invite;
    final warning = invite == null ? _warningFor(_position) : null;
    final now = _repo.nowWib;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SheetTitle(
          'Ajak pengurus',
          'Pilih jabatan, lalu kirim link-nya lewat WhatsApp. Yang menerima masuk dengan Google dan mendaftarkan rumahnya di komplek ini.',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final p in _positions)
              ChoiceChip(
                key: ValueKey<String>('invite_pos_${p.name}'),
                label: Text(p.label),
                selected: _position == p,
                onSelected: (_) => setState(() {
                  _position = p;
                  _invite = null;
                  _error = null;
                }),
              ),
          ],
        ),
        if (warning != null) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            warning,
            key: const ValueKey<String>('invite_warning_text'),
            style: TextStyle(
              color: AppColors.warningText,
              fontSize: 14,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (invite == null)
          AppPrimaryButton(
            key: const ValueKey<String>('invite_create_btn'),
            label: 'Buat link ${_position.label}',
            icon: Icons.link_rounded,
            onPressed: _busy ? null : () => unawaited(_create()),
          )
        else ...<Widget>[
          _CodeBox(code: invite.code, link: invite.link),
          const SizedBox(height: 12),
          AppPrimaryButton(
            key: const ValueKey<String>('invite_share_btn'),
            label: 'Kirim lewat WhatsApp',
            icon: Icons.send_rounded,
            onPressed: () => unawaited(_share(context, _message(invite))),
          ),
        ],
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            _error!,
            key: const ValueKey<String>('invite_error_text'),
            style: TextStyle(color: AppColors.dangerText),
          ),
        ],
        const SizedBox(height: 16),
        for (final i in _repo.invites.where(
          (i) => i.kind == InviteKind.pengurus,
        ))
          ListTile(
            key: ValueKey<String>('invite_row_${i.code}'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(
              i.isUsed ? Icons.check_circle_rounded : Icons.schedule_rounded,
              color: i.isUsed ? AppColors.successText : AppColors.textMuted,
            ),
            title: Text('${i.position?.label ?? 'Pengurus'} · ${i.code}'),
            subtitle: Text(
              i.isUsed
                  ? 'Sudah bergabung: ${i.usedByName}'
                  : i.isRevoked
                  ? 'Dibatalkan'
                  : !now.isBefore(i.expiresAtWib)
                  ? 'Kedaluwarsa'
                  : 'Menunggu dibuka',
            ),
            trailing: i.isUsableAt(now)
                ? TextButton(
                    onPressed: _busy ? null : () => unawaited(_revoke(i)),
                    child: const Text('Batalkan'),
                  )
                : null,
          ),
      ],
    );
  }
}

/// Langkah 3: make this phone the post phone, then add guards by name.
Future<void> showGuardSetupSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (_) => _GuardSetupSheet(repository));
}

class _GuardSetupSheet extends StatefulWidget {
  const _GuardSetupSheet(this.repository);

  final KomplekRepository repository;

  @override
  State<_GuardSetupSheet> createState() => _GuardSetupSheetState();
}

class _GuardSetupSheetState extends State<_GuardSetupSheet> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  GuardPhoneMode _mode = GuardPhoneMode.postShared;
  GuardEnrollment? _last;
  RemotePosPairingCode? _posPairingCode;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _generatePosQrCode() async {
    if (_busy) return;
    final cloudAuth = AppSessionScope.maybeOf(context)?.cloudAuth;
    if (cloudAuth == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await cloudAuth.rpcGateway.createPosPairingCode();
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        return;
      }
      setState(() => _posPairingCode = res.valueOrNull);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _add() async {
    if (_busy) return;
    final cloudAuth = AppSessionScope.maybeOf(context)?.cloudAuth;
    if (!widget.repository.isDemoMode && cloudAuth != null) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        final remoteRes = await cloudAuth.rpcGateway.addGuardQuick(
          fullName: _name.text.trim(),
          phone: _phone.text.trim(),
          phoneMode: _mode == GuardPhoneMode.personal
              ? 'personal'
              : 'post_shared',
        );
        if (!mounted) return;
        if (remoteRes.isFailure) {
          setState(() => _error = remoteRes.errorOrNull!.message);
          return;
        }
        final added = remoteRes.valueOrNull!;
        // Reload from the server (Tahap 3.2): the guard keeps the server id,
        // so the PIN shown here is the one the post phone checks, and a
        // refresh never shows the same guard twice.
        final session = AppSessionScope.maybeOf(context);
        await session?.hydrateActiveCloudComplex(
          preserveRoute: true,
          inPlaceIfSameComplex: true,
        );
        if (!mounted) return;
        final serverGuard = widget.repository.guards
            .where((g) => g.id == added.guardId)
            .firstOrNull;
        if (serverGuard == null) {
          setState(
            () => _error =
                'Satpam sudah tersimpan, tetapi daftar belum termuat ulang karena sinyal. '
                '${added.initialPin == null ? 'Link undangan: ${OnboardingLinks.join(added.inviteCode ?? '')}' : 'Catat PIN-nya: ${added.initialPin}'}',
          );
          return;
        }
        setState(() {
          _last = GuardEnrollment(
            guard: serverGuard,
            initialPin: added.initialPin,
            invite: added.inviteCode == null
                ? null
                : ComplexInvite(
                    code: added.inviteCode!,
                    kind: InviteKind.satpam,
                    createdAtWib: widget.repository.nowWib,
                    expiresAtWib: widget.repository.nowWib.add(
                      ComplexInvite.validity,
                    ),
                    createdByName: widget.repository.currentUser.fullName,
                    guardId: added.guardId,
                  ),
          );
          _name.clear();
          _phone.clear();
        });
        return;
      } finally {
        if (mounted) {
          setState(() => _busy = false);
        }
      }
    }

    final res = widget.repository.addGuardQuick(
      fullName: _name.text,
      phone: _phone.text,
      phoneMode: _mode,
    );
    setState(() {
      _error = res.errorOrNull?.message;
      _last = res.valueOrNull ?? _last;
      if (res.isSuccess) {
        _name.clear();
        _phone.clear();
      }
    });
  }

  Future<void> _newPin(GuardProfile g) async {
    if (_busy) return;
    final cloudAuth = AppSessionScope.maybeOf(context)?.cloudAuth;
    if (!widget.repository.isDemoMode && cloudAuth != null) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        final remoteRes = await cloudAuth.rpcGateway.resetGuardPin(g.id);
        if (!mounted) return;
        if (remoteRes.isFailure) {
          setState(() => _error = remoteRes.errorOrNull!.message);
          return;
        }
        setState(() {
          _last = GuardEnrollment(guard: g, initialPin: remoteRes.valueOrNull);
        });
        return;
      } finally {
        if (mounted) {
          setState(() => _busy = false);
        }
      }
    }

    final res = widget.repository.regenerateGuardPin(g.id);
    setState(() {
      _error = res.errorOrNull?.message;
      if (res.isSuccess) {
        _last = GuardEnrollment(guard: g, initialPin: res.valueOrNull);
      }
    });
  }

  String _pinMessage(GuardEnrollment e) =>
      'PIN masuk shift untuk ${e.guard.fullName} di '
      '${widget.repository.config.complexName}: ${e.initialPin}. '
      'Jangan dibagikan ke orang lain.';

  String _linkMessage(GuardEnrollment e) =>
      'Pak ${e.guard.fullName}, pasang aplikasi Jaga Komplek lalu buka link ini '
      'untuk membuat PIN sendiri: ${e.invite!.link} (berlaku 7 hari).';

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final guards = repo.guards.where((g) => g.isActive).toList();
    final last = _last;
    final isCloudMode =
        !repo.isDemoMode && AppSessionScope.maybeOf(context)?.cloudAuth != null;
    final pairing = _posPairingCode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SheetTitle(
          'HP pos & satpam',
          'Satu HP di pos dipakai bergantian. Satpam memilih namanya, memasukkan PIN, lalu selfie. Satpam tidak perlu punya HP sendiri.',
        ),
        // Production: a post phone is paired with the QR below (its own
        // anonymous session); this switch only marks the local demo phone.
        if (!isCloudMode)
          AppSurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: SwitchListTile(
              key: const ValueKey<String>('post_device_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Jadikan HP ini HP pos',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                repo.isGuardPostDevice
                    ? 'Aktif. Taruh HP ini di pos satpam.'
                    : 'Nyalakan di HP yang akan ditaruh di pos.',
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              value: repo.isGuardPostDevice,
              onChanged: (v) {
                final res = repo.setGuardPostDevice(v);
                setState(() => _error = res.errorOrNull?.message);
              },
            ),
          ),
        if (isCloudMode) ...<Widget>[
          AppSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  'Pasangkan HP pos lewat QR',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Buat kode sekali pakai (berlaku 10 menit). Pindai QR-nya dengan kamera HP pos, atau ketik kodenya di layar Masuk shift HP pos. HP pos tidak perlu akun Google.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                AppSecondaryButton(
                  key: const ValueKey<String>('generate_pos_qr_btn'),
                  label: _busy
                      ? 'Membuat kode QR...'
                      : 'Buat kode QR HP pos (10 mnt)',
                  icon: Icons.qr_code_2_rounded,
                  onPressed: _busy ? null : _generatePosQrCode,
                ),
                if (pairing != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: QrImageView(
                        key: const ValueKey<String>('pos_pairing_qr'),
                        data: OnboardingLinks.posPairing(pairing.code),
                        size: 168,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: SelectableText(
                      pairing.code,
                      key: const ValueKey<String>('pos_pairing_code_text'),
                      style: AppTypography.mono(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        _ScheduleCard(repository: repo),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey<String>('guard_quick_name_field'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          inputFormatters: AppInputFormatters.personName,
          decoration: InputDecoration(labelText: context.l10n.fieldGuardName),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: <Widget>[
            ChoiceChip(
              key: const ValueKey<String>('guard_mode_post'),
              label: const Text('Pakai HP pos'),
              selected: _mode == GuardPhoneMode.postShared,
              onSelected: (_) =>
                  setState(() => _mode = GuardPhoneMode.postShared),
            ),
            ChoiceChip(
              key: const ValueKey<String>('guard_mode_personal'),
              label: const Text('HP pribadi satpam'),
              selected: _mode == GuardPhoneMode.personal,
              onSelected: (_) =>
                  setState(() => _mode = GuardPhoneMode.personal),
            ),
          ],
        ),
        if (_mode == GuardPhoneMode.personal) ...<Widget>[
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey<String>('guard_quick_phone_field'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            inputFormatters: AppInputFormatters.phone,
            decoration: InputDecoration(
              labelText: context.l10n.fieldGuardWhatsappOptional,
              suffixIcon: ContactPickerIconButton(
                mediaService: widget.repository.mediaOcrService,
                phoneController: _phone,
                nameController: _name,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Satpam membuat PIN sendiri lewat link. Pengingat patroli dan tawaran tukar shift masuk ke HP-nya. Tetap wajib selfie dan berada di area komplek saat masuk shift.',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
        ],
        const SizedBox(height: 12),
        AppPrimaryButton(
          key: const ValueKey<String>('guard_quick_add_btn'),
          label: 'Tambah satpam',
          icon: Icons.person_add_alt_1_rounded,
          onPressed: _add,
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: AppColors.dangerText)),
        ],
        if (last != null) ...<Widget>[
          const SizedBox(height: 14),
          if (last.initialPin != null) ...<Widget>[
            Text(
              'PIN ${last.guard.fullName}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                last.initialPin!,
                key: const ValueKey<String>('guard_new_pin_text'),
                style: AppTypography.mono(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Berikan langsung ke satpam. PIN ini hanya tampil sekali; kalau lupa, buat PIN baru.',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            AppSecondaryButton(
              label: 'Kirim PIN ke WA satpam',
              icon: Icons.send_rounded,
              onPressed: () => unawaited(_share(context, _pinMessage(last))),
            ),
          ] else if (last.invite != null) ...<Widget>[
            _CodeBox(code: last.invite!.code, link: last.invite!.link),
            const SizedBox(height: 8),
            AppPrimaryButton(
              key: const ValueKey<String>('guard_share_link_btn'),
              label: 'Kirim link ke WA ${last.guard.fullName}',
              icon: Icons.send_rounded,
              onPressed: () => unawaited(_share(context, _linkMessage(last))),
            ),
          ],
        ],
        if (guards.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          Text(
            'Satpam terdaftar (${guards.length})',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          for (final g in guards)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: CircleAvatar(
                backgroundColor: AppColors.iconPlate,
                foregroundColor: AppColors.iconPlateInk,
                child: Text(g.initials),
              ),
              title: Text(g.fullName),
              subtitle: Text(
                g.phoneMode == GuardPhoneMode.personal
                    ? 'HP pribadi${g.phone.isEmpty ? '' : ' · ${AppInputValidators.formatIndonesianPhone(g.phone)}'}'
                    : 'HP pos',
              ),
              trailing: g.phoneMode == GuardPhoneMode.postShared
                  ? TextButton(
                      onPressed: () => _newPin(g),
                      child: const Text('PIN baru'),
                    )
                  : null,
            ),
        ],
      ],
    );
  }
}

/// Langkah 4: one link (and a QR poster) for every resident.
Future<void> showInviteResidentsSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (ctx) => _InviteResidentsSheet(repository));
}

class _InviteResidentsSheet extends StatelessWidget {
  const _InviteResidentsSheet(this.repository);

  final KomplekRepository repository;

  String get _message =>
      'Warga ${repository.config.complexName}, iuran, jadwal satpam, dan laporan '
      'kas sekarang lewat aplikasi Jaga Komplek. Pasang aplikasinya lalu buka '
      'link ini dan isi blok serta nomor rumah Anda: ${repository.joinLink} '
      '(kode: ${repository.joinCode}).';

  @override
  Widget build(BuildContext context) {
    final pending = repository.registrationRequests
        .where((r) => r.status == RegistrationStatus.pending)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SheetTitle(
          'Undang warga',
          'Bagikan satu link ke grup WhatsApp warga, atau cetak poster QR untuk pos dan papan pengumuman. Warga mengisi blok dan nomor rumahnya sendiri.',
        ),
        Center(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
              border: Border.all(color: AppColors.border),
            ),
            child: QrImageView(
              key: const ValueKey<String>('residents_qr'),
              data: repository.joinLink,
              size: 180,
              backgroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 12),
        _CodeBox(code: repository.joinCode, link: repository.joinLink),
        const SizedBox(height: 12),
        AppPrimaryButton(
          key: const ValueKey<String>('residents_share_btn'),
          label: 'Bagikan ke grup WhatsApp',
          icon: Icons.send_rounded,
          onPressed: () => unawaited(_share(context, _message)),
        ),
        const SizedBox(height: 10),
        Text(
          pending == 0
              ? 'Pendaftaran yang masuk muncul di Perlu tindakan. Cukup ketuk Setujui; rumah yang belum ada otomatis ditambahkan.'
              : '$pending pendaftaran menunggu persetujuan di Rumah & warga.',
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// Tahap 3.4: make the rotating shift schedule once guards and patrol points
/// exist. The button says what is missing instead of failing.
class _ScheduleCard extends StatefulWidget {
  const _ScheduleCard({required this.repository});

  final KomplekRepository repository;

  @override
  State<_ScheduleCard> createState() => _ScheduleCardState();
}

class _ScheduleCardState extends State<_ScheduleCard> {
  bool _busy = false;
  String? _message;
  bool _isError = false;

  Future<void> _publish() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final repo = widget.repository;
    final months = scheduleMonthsFor(repo.nowWib);
    try {
      final res = await publishGuardSchedule(
        repository: repo,
        session: AppSessionScope.maybeOf(context),
        months: months,
      );
      if (!mounted) return;
      setState(() {
        _isError = res.isFailure;
        _message = res.isFailure
            ? res.errorOrNull!.message
            : 'Jadwal ${months.map((m) => m.fullName).join(' dan ')} terbit '
                  '(${res.valueOrNull} shift). Satpam bisa masuk shift sesuai jadwal.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final blocker = repo.scheduleBlocker;
    final months = scheduleMonthsFor(repo.nowWib);
    final activeGuards = repo.guards.where((g) => g.isActive).length;
    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            'Jadwal shift',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            blocker ??
                (activeGuards == 1
                    ? 'Baru 1 satpam: semua shift atas namanya dulu. Buat ulang jadwal setelah satpam bertambah.'
                    : 'Bergilir untuk $activeGuards satpam, ${months.map((m) => m.fullName).join(' dan ')}. Shift yang sudah dimulai tidak diubah.'),
            key: const ValueKey<String>('schedule_hint_text'),
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          AppSecondaryButton(
            key: const ValueKey<String>('schedule_publish_btn'),
            label: _busy ? 'Menerbitkan jadwal...' : 'Buat & terbitkan jadwal',
            icon: Icons.calendar_month_rounded,
            onPressed: _busy || blocker != null
                ? null
                : () => unawaited(_publish()),
          ),
          if (_message != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _message!,
              key: const ValueKey<String>('schedule_result_text'),
              style: TextStyle(
                fontSize: 14,
                color: _isError ? AppColors.dangerText : AppColors.successText,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Simpan lokasi gang ini": stand at each gang and save it as a patrol point.
Future<void> showCheckpointSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (_) => _CheckpointSheet(repository));
}

class _CheckpointSheet extends StatefulWidget {
  const _CheckpointSheet(this.repository);

  final KomplekRepository repository;

  @override
  State<_CheckpointSheet> createState() => _CheckpointSheetState();
}

class _CheckpointSheetState extends State<_CheckpointSheet> {
  final TextEditingController _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _saveHere() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final fix = await widget.repository.locationService.currentFix();
      if (!mounted) return;
      final session = AppSessionScope.maybeOf(context);
      final rpc = widget.repository.isDemoMode
          ? null
          : session?.effectiveRpcGateway;
      if (rpc != null) {
        // Tahap 3.3: saved on the server, so the post phone and every
        // committee phone see the same points after a restart.
        final remote = await rpc.upsertCheckpoint(
          name: _name.text.trim(),
          latitude: fix.latitude,
          longitude: fix.longitude,
          accuracyMeters: fix.accuracyMeters,
        );
        if (!mounted) return;
        if (remote.isFailure) {
          setState(() => _error = remote.errorOrNull!.message);
          return;
        }
        await session!.hydrateActiveCloudComplex(
          preserveRoute: true,
          inPlaceIfSameComplex: true,
        );
        if (!mounted) return;
        setState(() => _name.clear());
        return;
      }
      final res = widget.repository.saveCheckpointHere(
        name: _name.text,
        latitude: fix.latitude,
        longitude: fix.longitude,
      );
      setState(() {
        _error = res.errorOrNull?.message;
        if (res.isSuccess) _name.clear();
      });
    } on LocationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = widget.repository.checkpoints
        .where((c) => !c.id.startsWith('cp_keliling_'))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SheetTitle(
          'Titik patroli',
          'Berdiri di tiap gang, isi namanya, lalu ketuk Simpan. Sebelum ada titik, satpam tetap bisa patroli dengan foto "Keliling komplek".',
        ),
        TextField(
          key: const ValueKey<String>('checkpoint_name_field'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          inputFormatters: AppInputFormatters.shortText,
          decoration: InputDecoration(
            labelText: context.l10n.fieldCheckpointName,
            hintText: context.l10n.hintCheckpointName,
          ),
        ),
        const SizedBox(height: 12),
        AppPrimaryButton(
          key: const ValueKey<String>('checkpoint_save_btn'),
          label: _busy ? 'Mengambil lokasi...' : 'Simpan lokasi gang ini',
          icon: Icons.my_location_rounded,
          onPressed: _busy ? null : () => unawaited(_saveHere()),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: AppColors.dangerText)),
        ],
        if (saved.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          for (final c in saved)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(Icons.place_rounded, color: AppColors.primary),
              title: Text(c.name),
              subtitle: Text(
                '${c.latitude.toStringAsFixed(5)}, ${c.longitude.toStringAsFixed(5)} · radius ${c.radiusMeters} m',
              ),
            ),
        ],
      ],
    );
  }
}

/// Transfer account for dues. One account is enough to start; a second one is
/// only needed when more than one committee member verifies payments.
Future<void> showBankAccountSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (_) => _BankAccountSheet(repository));
}

class _BankAccountSheet extends StatefulWidget {
  const _BankAccountSheet(this.repository);

  final KomplekRepository repository;

  @override
  State<_BankAccountSheet> createState() => _BankAccountSheetState();
}

class _BankAccountSheetState extends State<_BankAccountSheet> {
  final TextEditingController _bank = TextEditingController();
  final TextEditingController _number = TextEditingController();
  late final TextEditingController _holder = TextEditingController(
    text: widget.repository.currentUser.fullName,
  );
  String? _error;
  String? _saved;

  @override
  void dispose() {
    _bank.dispose();
    _number.dispose();
    _holder.dispose();
    super.dispose();
  }

  void _save() {
    final res = widget.repository.addBankAccount(
      bankName: _bank.text,
      accountNumber: _number.text,
      holderName: _holder.text,
    );
    setState(() {
      _error = res.errorOrNull?.message;
      if (res.isSuccess) {
        final acc = res.valueOrNull!;
        _saved = '${acc.bankName} ${acc.accountNumberMasked} sudah tersimpan.';
        _bank.clear();
        _number.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final accounts = widget.repository.bankAccounts
        .where((a) => a.isActive && !a.isCashRegister)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SheetTitle(
          'Rekening tujuan transfer',
          'Cukup satu rekening, misalnya rekening bendahara atau rekening komplek. Rekening kedua hanya perlu kalau ada dua pengurus yang memeriksa pembayaran.',
        ),
        TextField(
          key: const ValueKey<String>('account_bank_field'),
          controller: _bank,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: AppInputFormatters.shortText,
          decoration: InputDecoration(
            labelText: context.l10n.fieldBankName,
            hintText: context.l10n.hintBankName,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey<String>('account_number_field'),
          controller: _number,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(20),
          ],
          decoration: InputDecoration(
            labelText: context.l10n.fieldAccountNumber,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey<String>('account_holder_field'),
          controller: _holder,
          textCapitalization: TextCapitalization.words,
          inputFormatters: AppInputFormatters.personName,
          decoration: InputDecoration(
            labelText: context.l10n.fieldAccountHolder,
          ),
        ),
        const SizedBox(height: 12),
        AppPrimaryButton(
          key: const ValueKey<String>('account_save_btn'),
          label: 'Simpan rekening',
          icon: Icons.account_balance_rounded,
          onPressed: _save,
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: AppColors.dangerText)),
        ],
        if (_saved != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_saved!, style: TextStyle(color: AppColors.successText)),
        ],
        if (accounts.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          for (final a in accounts)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                Icons.account_balance_rounded,
                color: AppColors.primary,
              ),
              title: Text('${a.bankName} ${a.accountNumberMasked}'),
              subtitle: Text('a.n. ${a.holderName}'),
            ),
        ],
      ],
    );
  }
}

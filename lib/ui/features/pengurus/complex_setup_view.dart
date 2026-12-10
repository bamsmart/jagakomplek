import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/indonesian_banks.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_readiness_actions.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

enum _SetupStage { ready, pengurus, shift, satpam }

/// Right after "Buat komplek": says the complex is ready, then walks the
/// ketua through three steps in order: invite at least one pengurus, set the
/// guard shifts (how many and their hours), and add the active guards, which
/// publishes the first schedule. Until a schedule exists the residents' home
/// hides the guard information. Reopened from the readiness card.
class ComplexSetupView extends StatefulWidget {
  const ComplexSetupView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<ComplexSetupView> createState() => _ComplexSetupViewState();
}

class _ComplexSetupViewState extends State<ComplexSetupView> {
  _SetupStage _stage = _SetupStage.ready;

  /// Start hours of the shifts, in order (Pagi, [Siang], Malam).
  late List<int> _starts;
  bool _busy = false;
  String? _error;

  KomplekRepository get _repo => widget.repository;

  @override
  void initState() {
    super.initState();
    // Reopened after the first run (schedule exists, or the ketua's invite
    // step is behind them): go straight to the first step still useful.
    final r = _repo.readiness;
    if (_repo.hasGuardSchedule ||
        r.isDone(ReadinessItem.jadwalShift) ||
        !_isKetua ||
        r.isDone(ReadinessItem.pengurusBergabung)) {
      _stage = _SetupStage.shift;
    }
    final current = List<ShiftConfig>.of(_repo.shiftConfigs)
      ..sort((a, b) => a.code.index.compareTo(b.code.index));
    _starts =
        (current.length == 2 || current.length == 3) &&
            ShiftConfig.validatePlan(current) == null
        ? current.map((s) => s.startHour).toList()
        : List<int>.of(ShiftConfig.defaultStartsFor(3));
  }

  bool get _isKetua =>
      _repo.currentUser.committeePositions.contains(CommitteePosition.ketua);

  /// At least one pengurus has joined, or a link for one is out.
  bool get _hasInvitedCommittee {
    if (_repo.otherCommitteeMembers.isNotEmpty) return true;
    final now = _repo.nowWib;
    return _repo.invites.any(
      (i) => i.kind == InviteKind.pengurus && (i.isUsed || i.isUsableAt(now)),
    );
  }

  int get _activeGuards => _repo.guards.where((g) => g.isActive).length;

  List<_SetupStage> get _steps => <_SetupStage>[
    if (_isKetua) _SetupStage.pengurus,
    _SetupStage.shift,
    _SetupStage.satpam,
  ];

  void _goTo(_SetupStage stage) {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      _stage = stage;
    });
  }

  void _back() {
    final steps = _steps;
    final i = steps.indexOf(_stage);
    if (i > 0) {
      _goTo(steps[i - 1]);
    } else if (i == 0) {
      _goTo(_SetupStage.ready);
    } else {
      _finish();
    }
  }

  void _finish() {
    if (!widget.nav.pop()) widget.nav.go(AppRoute.pengurusDashboard);
  }

  Future<void> _saveShifts() async {
    if (_busy) return;
    final plan = ShiftConfig.planFromStarts(_starts);
    final invalid = ShiftConfig.validatePlan(plan);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    final session = AppSessionScope.maybeOf(context);
    final rpc = _repo.isDemoMode ? null : session?.effectiveRpcGateway;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (rpc == null) {
        final res = _repo.setShiftConfigsLocally(plan);
        if (res.isFailure) {
          setState(() => _error = res.errorOrNull!.message);
          return;
        }
      } else {
        final res = await rpc.setShiftConfigs(plan);
        if (!mounted) return;
        if (res.isFailure) {
          setState(() => _error = res.errorOrNull!.message);
          return;
        }
        await session!.hydrateActiveCloudComplex(
          preserveRoute: true,
          inPlaceIfSameComplex: true,
        );
        if (!mounted) return;
      }
      _goTo(_SetupStage.satpam);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _publishAndFinish() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await publishGuardSchedule(
        repository: _repo,
        session: AppSessionScope.maybeOf(context),
        months: scheduleMonthsFor(_repo.nowWib),
      );
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            'Jadwal satpam terbit (${res.valueOrNull} shift). '
            'Info satpam kini tampil di beranda warga.',
          ),
        ),
      );
      _finish();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _stage == _SetupStage.ready,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(context.l10n.complexSetupTitle),
          leading: AppRoundBackButton(
            onPressed: _stage == _SetupStage.ready ? _finish : _back,
          ),
        ),
        body: MobileResponsiveFrame(
          child: ListenableBuilder(
            listenable: _repo,
            builder: (context, _) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (_stage != _SetupStage.ready) ...<Widget>[
                    _progress(),
                    const SizedBox(height: 14),
                  ],
                  ...switch (_stage) {
                    _SetupStage.ready => _readyStage(),
                    _SetupStage.pengurus => _pengurusStage(),
                    _SetupStage.shift => _shiftStage(),
                    _SetupStage.satpam => _satpamStage(),
                  },
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      key: const ValueKey<String>('setup_error_text'),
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
      ),
    );
  }

  Widget _progress() {
    final steps = _steps;
    final i = steps.indexOf(_stage);
    final label = switch (_stage) {
      _SetupStage.pengurus => 'Undang pengurus',
      _SetupStage.shift => 'Jadwal shift satpam',
      _ => 'Satpam aktif',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          'Langkah ${i + 1} dari ${steps.length} · $label',
          key: const ValueKey<String>('setup_progress_text'),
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
            value: (i + 1) / steps.length,
            minHeight: 6,
            backgroundColor: AppColors.border,
            color: AppColors.primary,
          ),
        ),
      ],
    );
  }

  Widget _title(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Text(
        title,
        style: TextStyle(
          fontFamily: AppTypography.displayFont,
          fontSize: 19,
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
    ],
  );

  List<Widget> _readyStage() {
    final house = _repo.currentHouse;
    final bank = _repo.bankAccounts
        .where((a) => a.isActive && !a.isCashRegister)
        .firstOrNull;
    // Only items actually billed this month (an item set to Rp0 is skipped).
    final month = BillingMonth.fromWib(_repo.nowWib);
    final fees = _repo.feeComponents
        .where((f) => (f.rateForMonth(month) ?? 0) > 0)
        .map((f) => f.name)
        .join(' dan ');
    return <Widget>[
      AppSurfaceCard(
        key: const ValueKey<String>('setup_ready_card'),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Icon(
              Icons.check_circle_rounded,
              size: 48,
              color: AppColors.successText,
            ),
            const SizedBox(height: 12),
            _title(
              'Komplek ${_repo.config.complexName} sudah siap',
              'Data dasar tersimpan dan tagihan bulan ini sudah terbit. '
                  'Lanjutkan beberapa langkah lagi supaya pengurus lain dan '
                  'satpam bisa ikut memakai aplikasi.',
            ),
            if (house.id != 'house_unassigned')
              _SummaryRow(
                icon: Icons.home_outlined,
                text: 'Rumah Anda: ${house.displayLabel}',
              ),
            if (bank != null)
              _SummaryRow(
                icon: Icons.account_balance_outlined,
                text:
                    'Rekening iuran: ${bank.bankName} ${BankAccountNumber.display(bank.accountNumberMasked)}',
              ),
            if (fees.isNotEmpty)
              _SummaryRow(
                icon: Icons.receipt_long_outlined,
                text: 'Item iuran: $fees',
              ),
            const SizedBox(height: 18),
            AppPrimaryButton(
              key: const ValueKey<String>('setup_continue_btn'),
              label: 'Lanjutkan',
              icon: Icons.arrow_forward_rounded,
              onPressed: () => _goTo(_steps.first),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const ValueKey<String>('setup_later_btn'),
              onPressed: _finish,
              child: const Text('Nanti saja, ke beranda pengurus'),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _pengurusStage() {
    final ok = _hasInvitedCommittee;
    return <Widget>[
      AppSurfaceCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _title(
              'Undang minimal 1 pengurus',
              'Pilih jabatan, buat link, lalu kirim lewat WhatsApp. Yang '
                  'menerima masuk dengan Google dan mendaftarkan rumahnya.',
            ),
            InviteCommitteePanel(_repo, showTitle: false),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (!ok)
        Text(
          'Buat minimal 1 link undangan pengurus untuk lanjut.',
          key: const ValueKey<String>('setup_pengurus_hint'),
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
      const SizedBox(height: 8),
      AppPrimaryButton(
        key: const ValueKey<String>('setup_next_btn'),
        label: 'Lanjut ke jadwal shift',
        icon: Icons.arrow_forward_rounded,
        onPressed: ok ? () => _goTo(_SetupStage.shift) : null,
      ),
    ];
  }

  List<Widget> _shiftStage() {
    final plan = ShiftConfig.planFromStarts(_starts);
    final invalid = ShiftConfig.validatePlan(plan);
    return <Widget>[
      AppSurfaceCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _title(
              'Berapa shift satpam per hari?',
              'Pilih jumlah shift lalu jam mulainya. Tiap shift selesai saat '
                  'shift berikutnya mulai, jadi pos terjaga 24 jam.',
            ),
            Wrap(
              spacing: 8,
              children: <Widget>[
                for (final n in const <int>[2, 3])
                  ChoiceChip(
                    key: ValueKey<String>('setup_shift_count_$n'),
                    label: Text('$n shift (${24 ~/ n} jam)'),
                    selected: _starts.length == n,
                    onSelected: (_) => setState(() {
                      _error = null;
                      _starts = List<int>.of(ShiftConfig.defaultStartsFor(n));
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < plan.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 64,
                      child: Text(
                        plan[i].label,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      'mulai',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<int>(
                      key: ValueKey<String>('setup_shift_start_$i'),
                      value: _starts[i],
                      items: <DropdownMenuItem<int>>[
                        for (var h = 0; h < 24; h++)
                          DropdownMenuItem<int>(
                            value: h,
                            child: Text(_hour(h)),
                          ),
                      ],
                      onChanged: (h) {
                        if (h == null) return;
                        setState(() {
                          _error = null;
                          _starts[i] = h;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'sampai ${_hour(plan[i].endHour)} '
                        '(${plan[i].durationHours} jam)',
                        key: ValueKey<String>('setup_shift_end_$i'),
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (invalid != null)
              Text(
                invalid,
                style: TextStyle(fontSize: 14, color: AppColors.warningText),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      AppPrimaryButton(
        key: const ValueKey<String>('setup_shift_save_btn'),
        label: _busy ? 'Menyimpan shift...' : 'Simpan & lanjut',
        icon: Icons.check_rounded,
        onPressed: _busy || invalid != null
            ? null
            : () => unawaited(_saveShifts()),
      ),
    ];
  }

  List<Widget> _satpamStage() {
    final guards = _activeGuards;
    return <Widget>[
      AppSurfaceCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _title(
              'Daftarkan satpam yang aktif',
              'Cukup nama. Pilih HP pos bersama (tanpa akun Google) atau HP '
                  'pribadi satpam (masuk dengan Google lewat link).',
            ),
            GuardSetupPanel(_repo, showTitle: false, showSchedule: false),
          ],
        ),
      ),
      const SizedBox(height: 14),
      Text(
        guards == 0
            ? 'Belum ada satpam. Info satpam di beranda warga tetap '
                  'tersembunyi sampai jadwal terbit.'
            : '$guards satpam aktif. Jadwal bergilir dibuat dari shift yang '
                  'tadi diatur.',
        key: const ValueKey<String>('setup_satpam_hint'),
        style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
      ),
      const SizedBox(height: 10),
      AppPrimaryButton(
        key: const ValueKey<String>('setup_finish_btn'),
        label: _busy ? 'Menerbitkan jadwal...' : 'Terbitkan jadwal & selesai',
        icon: Icons.calendar_month_rounded,
        onPressed: _busy || guards == 0
            ? null
            : () => unawaited(_publishAndFinish()),
      ),
      const SizedBox(height: 8),
      TextButton(
        key: const ValueKey<String>('setup_skip_btn'),
        onPressed: _busy ? null : _finish,
        child: const Text('Lewati dulu, atur satpam nanti'),
      ),
    ];
  }

  static String _hour(int h) => '${h.toString().padLeft(2, '0')}.00';
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: AppColors.textSecondary),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/indonesian_banks.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_readiness_actions.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

enum _SetupStage { ready, pengurus, shift, satpam, posQr, publishSchedule }

/// Super-simple guided setup after "Buat komplek": walks the coordinator one
/// clear task at a time:
/// 1. Invite at least one committee member
/// 2. Pick guard shift hours (2 or 3 shifts)
/// 3. Add active guards (Tambah satpam only)
/// 4. Pair guard post phone QR (Buat QR HP Pos only, optional)
/// 5. Publish the first guard schedule (Terbitkan jadwal on its own step/page)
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
        : _defaultStarts(3);
  }

  bool get _isKetua => _repo.currentUser.canManageCommitteeFeatures;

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
    _SetupStage.posQr,
    _SetupStage.publishSchedule,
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
      if (rpc == null && !_repo.isDemoMode) {
        // A real complex without a server connection: never keep the shift
        // plan on this phone only, it would be gone on the next start.
        setState(() => _error = BackendEnvironment.serverNotReadyMessage);
        return;
      }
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
          titleSpacing: 4,
          title: AppBarTitle(context.l10n.complexSetupTitle),
          leading: AppRoundBackButton(
            onPressed: _stage == _SetupStage.ready ? _finish : _back,
          ),
        ),
        body: MobileResponsiveFrame(
          maxWidth: AppSpacing.formMaxWidth,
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
                    _SetupStage.posQr => _posQrStage(),
                    _SetupStage.publishSchedule => _publishScheduleStage(),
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
      _SetupStage.shift => 'Jam shift satpam',
      _SetupStage.satpam => 'Tambah satpam',
      _SetupStage.posQr => 'QR HP Pos (opsional)',
      _SetupStage.publishSchedule => 'Terbitkan jadwal',
      _SetupStage.ready => '',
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

  Widget _simpleGuideBox(String text) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(
          Icons.lightbulb_outline_rounded,
          size: 18,
          color: AppColors.primary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    ),
  );

  List<Widget> _readyStage() {
    final house = _repo.currentHouse;
    final bank = _repo.bankAccounts
        .where((a) => a.isActive && !a.isCashRegister)
        .firstOrNull;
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
              'Data dasar sudah tersimpan! Sekarang tinggal langkah singkat untuk '
                  'ajak pengurus, atur shift, tambah satpam, dan terbitkan jadwal.',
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
              label: 'Mulai atur sekarang',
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
    final l10n = context.l10n;
    return <Widget>[
      AppSurfaceCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _title(
              'Undang 1 pengurus dulu',
              'Supaya ada pengurus lain yang membantu cek pembayaran dan kas.',
            ),
            _simpleGuideBox(l10n.setupCommitteeGuide),
            const SizedBox(height: 14),
            InviteCommitteePanel(_repo, showTitle: false),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (!ok)
        Text(
          l10n.setupCommitteeHint,
          key: const ValueKey<String>('setup_pengurus_hint'),
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
      const SizedBox(height: 8),
      AppPrimaryButton(
        key: const ValueKey<String>('setup_next_btn'),
        label: 'Lanjut ke jam shift',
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
              'Pilih jam jaga satpam',
              'Cukup pilih 2 shift atau 3 shift sehari. Jam selesai otomatis mengikuti shift berikutnya.',
            ),
            _simpleGuideBox(
              'Bingung pilih mana? Kalau satpam ada 2 orang pilih 2 shift (12 jam). '
              'Kalau ada 3 orang pilih 3 shift (8 jam).',
            ),
            const SizedBox(height: 14),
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
                      _starts = _defaultStarts(n);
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
                            value: WibDateTime.hourFromDisplay(h),
                            child: Text(_hour(WibDateTime.hourFromDisplay(h))),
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
                        '${WibDateTime.zone} (${plan[i].durationHours} jam)',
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
              'Tambah nama satpam',
              'Halaman ini khusus untuk mencatat nama satpam. Gaji dan PIN boleh dikosongkan dulu (otomatis dibuatkan).',
            ),
            GuardSetupPanel(_repo, showTitle: false),
          ],
        ),
      ),
      const SizedBox(height: 14),
      Text(
        guards == 0
            ? 'Tambah minimal 1 nama satpam di atas untuk lanjut.'
            : '$guards satpam sudah tercatat. Ketuk Lanjut kalau semua satpam sudah masuk.',
        key: const ValueKey<String>('setup_satpam_hint'),
        style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
      ),
      const SizedBox(height: 10),
      AppPrimaryButton(
        key: const ValueKey<String>('setup_satpam_next_btn'),
        label: 'Lanjut ke QR HP Pos',
        icon: Icons.arrow_forward_rounded,
        onPressed: _busy || guards == 0 ? null : () => _goTo(_SetupStage.posQr),
      ),
      const SizedBox(height: 8),
      TextButton(
        key: const ValueKey<String>('setup_skip_btn'),
        onPressed: _busy ? null : _finish,
        child: const Text('Lewati dulu, atur satpam nanti'),
      ),
    ];
  }

  List<Widget> _posQrStage() {
    return <Widget>[
      AppSurfaceCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _title(
              'Buat QR HP Pos (Opsional)',
              'Kalau di pos ada 1 HP bersama, buat QR lalu pindai di HP pos tersebut.',
            ),
            _simpleGuideBox(
              'Kalau semua satpam pakai HP masing-masing (tidak pakai HP bersama di pos), '
              'langsung ketuk "Lanjut terbitkan jadwal".',
            ),
            const SizedBox(height: 14),
            PosDeviceQrPanel(_repo, showTitle: false),
          ],
        ),
      ),
      const SizedBox(height: 14),
      AppPrimaryButton(
        key: const ValueKey<String>('setup_pos_next_btn'),
        label: 'Lanjut ke terbitkan jadwal',
        icon: Icons.arrow_forward_rounded,
        onPressed: () => _goTo(_SetupStage.publishSchedule),
      ),
    ];
  }

  List<Widget> _publishScheduleStage() {
    final guards = _activeGuards;
    return <Widget>[
      AppSurfaceCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _title(
              'Terbitkan jadwal jaga',
              'Satu ketukan lagi! Jadwal bergilir otomatis dibuat adil untuk seluruh satpam aktif.',
            ),
            _SummaryRow(
              icon: Icons.people_outline_rounded,
              text: '$guards satpam aktif siap dijadwalkan',
            ),
            _SummaryRow(
              icon: Icons.schedule_rounded,
              text: '${_starts.length} shift per hari',
            ),
            const SizedBox(height: 14),
            _simpleGuideBox(
              'Setelah diterbitkan, satpam bisa langsung masuk shift dan warga bisa melihat siapa yang jaga hari ini.',
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      AppPrimaryButton(
        key: const ValueKey<String>('setup_finish_btn'),
        label: _busy ? 'Menerbitkan jadwal...' : 'Terbitkan jadwal & selesai',
        icon: Icons.calendar_month_rounded,
        onPressed: _busy || guards == 0
            ? null
            : () => unawaited(_publishAndFinish()),
      ),
      const SizedBox(height: 8),
      AppSecondaryButton(
        key: const ValueKey<String>('setup_detail_schedule_btn'),
        label: 'Atur urutan & tanggal mulai dulu',
        icon: Icons.tune_rounded,
        onPressed: _busy
            ? null
            : () => widget.nav.push(AppRoute.pengurusTerbitkanJadwal),
      ),
      const SizedBox(height: 8),
      TextButton(
        key: const ValueKey<String>('setup_schedule_skip_btn'),
        onPressed: _busy ? null : _finish,
        child: const Text('Lewati dulu, terbitkan nanti'),
      ),
    ];
  }

  static String _hour(int h) => WibDateTime.formatHour(h);

  /// The common hours as read on this phone, kept in WIB like [_starts].
  static List<int> _defaultStarts(int count) => ShiftConfig.defaultStartsFor(
    count,
  ).map(WibDateTime.hourFromDisplay).toList();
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

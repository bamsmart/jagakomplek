import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/legacy_migration_backend.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/domain/engines/legacy_arrears_text_parser.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/legacy_migration_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Picks the live (RPC) or demo (on the phone) backend for the migration
/// screens.
LegacyMigrationBackend legacyBackendFor(
  BuildContext context,
  KomplekRepository repository,
) {
  final session = AppSessionScope.maybeOf(context);
  final gateway = session?.effectiveRpcGateway;
  if (!repository.isDemoMode && gateway != null) {
    return LiveLegacyMigrationBackend(
      gateway: gateway,
      reload: () async =>
          session?.refreshOnScreenOpen(minInterval: Duration.zero),
    );
  }
  if (!repository.isDemoMode) {
    return const ServerNotReadyLegacyMigrationBackend(
      BackendEnvironment.serverNotReadyMessage,
    );
  }
  return DemoLegacyMigrationBackend(repository);
}

/// Opens the "Migrasi & Tunggakan Lama" screen (ML-15).
Future<void> openLegacyMigrationView(
  BuildContext context,
  KomplekRepository repository,
) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => AdminLegacyMigrationView(repository: repository),
    ),
  );
}

String _rp(int v) => RupiahFormatter.format(v, withSpace: true);

void _toast(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? AppColors.dangerText : null,
      ),
    );
}

/// Pengurus screen to bring a complex that ran before the app: pick the first
/// month billed by the app, enter old arrears quickly (grid or a WhatsApp
/// recap), answer residents' disputes, then lock the initial data.
class AdminLegacyMigrationView extends StatefulWidget {
  const AdminLegacyMigrationView({
    super.key,
    required this.repository,
    this.backend,
  });

  final KomplekRepository repository;
  final LegacyMigrationBackend? backend;

  @override
  State<AdminLegacyMigrationView> createState() =>
      _AdminLegacyMigrationViewState();
}

class _AdminLegacyMigrationViewState extends State<AdminLegacyMigrationView> {
  LegacyMigrationBackend? _backend;
  final _rateCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();

  /// Unsaved grid edits: houseId → months checked.
  final Map<String, Set<BillingMonth>> _draft = <String, Set<BillingMonth>>{};

  /// Per-cell amount different from the default rate.
  final Map<String, int> _cellAmount = <String, int>{};
  int _monthsBack = 12;
  bool _saving = false;

  KomplekRepository get _repo => widget.repository;
  LegacyMigrationBackend get _api => _backend!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _backend ??= widget.backend ?? legacyBackendFor(context, _repo);
    if (_rateCtrl.text.isEmpty) {
      final rate = _repo.legacySettings.defaultRateIdr;
      if (rate != null) _rateCtrl.text = RupiahFormatter.formatDigits(rate);
    }
  }

  @override
  void dispose() {
    _rateCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  int? get _rate {
    final v = RupiahFormatter.tryParseDigits(_rateCtrl.text);
    return v == null || v <= 0 ? null : v;
  }

  List<BillingMonth> get _gridMonths {
    final start = _repo.appStartMonth;
    return <BillingMonth>[
      for (var i = _monthsBack; i >= 1; i--) start.addMonths(-i),
    ];
  }

  Set<BillingMonth> _savedMonths(String houseId) => <BillingMonth>{
    for (final b in _repo.legacyBillsForHouse(houseId))
      if (b.origin == BillOrigin.legacyArrears) b.month,
  };

  BillItem? _savedArrears(String houseId, BillingMonth m) => _repo
      .legacyBillsForHouse(houseId)
      .where((b) => b.month == m && b.origin == BillOrigin.legacyArrears)
      .firstOrNull;

  Set<BillingMonth> _monthsFor(String houseId) =>
      _draft[houseId] ?? _savedMonths(houseId);

  bool _isLockedCell(String houseId, BillingMonth m) {
    for (final b in _repo.legacyBillsForHouse(houseId)) {
      if (b.month == m &&
          b.origin == BillOrigin.legacyArrears &&
          b.status != BillStatus.unpaid) {
        return true;
      }
    }
    return false;
  }

  void _toggle(String houseId, BillingMonth m) {
    if (_repo.legacySettings.isLocked || _isLockedCell(houseId, m)) return;
    setState(() {
      final set = Set<BillingMonth>.of(_monthsFor(houseId));
      if (!set.remove(m)) set.add(m);
      _draft[houseId] = set;
    });
  }

  Future<void> _editCellAmount(String houseId, BillingMonth m) async {
    // A month that already has money on it is changed from its history only.
    if (_isLockedCell(houseId, m)) return;
    final l10n = context.l10n;
    final existing = _repo
        .legacyBillsForHouse(houseId)
        .where((b) => b.month == m && b.origin == BillOrigin.legacyArrears)
        .firstOrNull;
    final ctrl = TextEditingController(
      text: RupiahFormatter.formatDigits(
        _cellAmount['$houseId|$m'] ?? existing?.amountIdr ?? _rate ?? 0,
      ),
    );
    final amount = await showDialog<int>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[ctrl],
        child: AlertDialog(
          title: AppDialogTitle(title: l10n.lmCellAmountTitle(m.label)),
          content: TextField(
            key: const ValueKey<String>('legacy_cell_amount_field'),
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: const <TextInputFormatter>[RupiahInputFormatter()],
            decoration: InputDecoration(
              labelText: l10n.lmRateLabel,
              prefixText: 'Rp ',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, RupiahFormatter.tryParseDigits(ctrl.text)),
              child: Text(l10n.saveShortLabel),
            ),
          ],
        ),
      ),
    );
    if (amount == null || amount <= 0 || !mounted) return;
    setState(() {
      _cellAmount['$houseId|$m'] = amount;
      final set = Set<BillingMonth>.of(_monthsFor(houseId))..add(m);
      _draft[houseId] = set;
    });
  }

  List<LegacyHouseEntry> _buildEntries() {
    final rate = _rate;
    final entries = <LegacyHouseEntry>[];
    for (final MapEntry(key: houseId, value: months) in _draft.entries) {
      final existing = _repo.legacyBillsForHouse(houseId);
      BillItem? saved(BillingMonth m) => existing
          .where((b) => b.month == m && b.origin == BillOrigin.legacyArrears)
          .firstOrNull;
      final items = <LegacyBillInput>[
        for (final m in months.toList()..sort())
          LegacyBillInput(
            origin: BillOrigin.legacyArrears,
            month: m,
            amountIdr:
                _cellAmount['$houseId|$m'] ?? saved(m)?.amountIdr ?? rate ?? 0,
            // Replace mode rewrites the row: keep a partial payment already
            // recorded on it (e.g. "kurang bayar") instead of zeroing it.
            paidAmountIdr: saved(m)?.paidAmountIdr ?? 0,
          ),
        // Keep the other old data of this house (replace mode).
        for (final b in existing)
          if (b.origin != BillOrigin.legacyArrears)
            LegacyBillInput(
              origin: b.origin,
              month: b.month,
              amountIdr: b.amountIdr,
              paidAmountIdr: b.origin == BillOrigin.legacyPrepaid
                  ? 0
                  : b.paidAmountIdr,
            ),
      ];
      entries.add(LegacyHouseEntry(houseId: houseId, items: items));
    }
    return entries;
  }

  Future<void> _saveGrid() async {
    final l10n = context.l10n;
    if (_draft.isEmpty) return;
    final missingRate = _draft.entries.any(
      (e) => e.value.any(
        (m) =>
            _cellAmount['${e.key}|$m'] == null &&
            !_savedMonths(e.key).contains(m) &&
            _rate == null,
      ),
    );
    if (missingRate) {
      _toast(context, l10n.lmRateRequired, error: true);
      return;
    }
    setState(() => _saving = true);
    final res = await _api.saveBatch(
      entries: _buildEntries(),
      replaceExisting: true,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    switch (res) {
      case AppSuccess(:final value):
        setState(() {
          _draft.clear();
          _cellAmount.clear();
        });
        _toast(
          context,
          value.conflicts.isEmpty
              ? l10n.lmSaved(value.inserted + value.updated, value.deleted)
              : l10n.lmSavedWithConflicts(
                  value.inserted + value.updated,
                  value.conflicts.length,
                ),
        );
      case AppFailure(:final error):
        _toast(context, error.message, error: true);
    }
  }

  Future<void> _openCutoffDialog() async {
    final result = await showDialog<_CutoffInput>(
      context: context,
      builder: (_) => _CutoffDialog(
        current: _repo.appStartMonth,
        nowMonth: _repo.currentBillingMonth,
        today: _repo.nowWib,
        defaultRate: _rate ?? _repo.legacySettings.defaultRateIdr,
        deadline: _repo.legacySettings.disputeDeadline,
      ),
    );
    if (result == null || !mounted) return;
    final res = await _api.setCutoffMonth(
      startMonth: result.month,
      defaultLegacyRateIdr: result.rate,
      disputeDeadline: result.deadline,
    );
    if (!mounted) return;
    if (res.isFailure) {
      _toast(context, res.errorOrNull!.message, error: true);
      return;
    }
    if (result.rate != null) {
      _rateCtrl.text = RupiahFormatter.formatDigits(result.rate!);
    }
    setState(_draft.clear);
    _toast(context, context.l10n.lmCutoffSaved(result.month.label));
  }

  Future<void> _confirmNone() async {
    final res = await _api.confirmNoLegacyArrears();
    if (!mounted) return;
    _toast(
      context,
      res.isFailure ? res.errorOrNull!.message : context.l10n.lmNoneConfirmed,
      error: res.isFailure,
    );
    setState(() {});
  }

  Future<void> _pasteFromWhatsApp() async {
    final houses = _repo.houses
        .where((h) => h.mergedIntoHouseId == null)
        .toList();
    final applied = await showDialog<List<LegacyParsedLine>>(
      context: context,
      builder: (_) => _PasteWhatsAppDialog(
        houses: houses,
        appStartMonth: _repo.appStartMonth,
      ),
    );
    if (applied == null || applied.isEmpty || !mounted) return;
    var earliest = _repo.appStartMonth;
    setState(() {
      for (final line in applied) {
        final id = line.houseId;
        if (id == null) continue;
        final set = Set<BillingMonth>.of(_monthsFor(id))..addAll(line.months);
        _draft[id] = set;
        for (final m in line.months) {
          if (m.isBefore(earliest)) earliest = m;
        }
      }
      final need = _monthsBetween(earliest, _repo.appStartMonth);
      if (need > _monthsBack) _monthsBack = need.clamp(1, 60);
    });
    _toast(context, context.l10n.lmPasteApplied(applied.length));
  }

  static int _monthsBetween(BillingMonth a, BillingMonth b) =>
      (b.year - a.year) * 12 + (b.month - a.month);

  Future<void> _lock() async {
    final l10n = context.l10n;
    final pending = _repo.pendingLegacyDisputes.length;
    if (pending > 0) {
      _toast(context, l10n.lmLockBlocked(pending), error: true);
      return;
    }
    if (_draft.isNotEmpty) {
      _toast(context, l10n.lmSaveFirst, error: true);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey<String>('legacy_lock_dialog'),
        title: AppDialogTitle(title: l10n.lmLockTitle),
        content: Text(l10n.lmLockBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey<String>('legacy_lock_confirm_btn'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.lmLockAction),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final res = _repo.lockInitialSetupAndOpen();
    _toast(
      context,
      res.isFailure ? res.errorOrNull!.message : l10n.lmLocked,
      error: res.isFailure,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.lmTitle)),
      body: ListenableBuilder(
        listenable: _repo,
        builder: (context, _) {
          final settings = _repo.legacySettings;
          final locked = settings.isLocked;
          return ListView(
            key: const ValueKey<String>('legacy_migration_list'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: <Widget>[
              _SettingsCard(
                repository: _repo,
                onEditCutoff: locked ? null : _openCutoffDialog,
                onConfirmNone: locked || _repo.hasLegacyDebtData
                    ? null
                    : _confirmNone,
              ),
              const SizedBox(height: 12),
              _buildGridCard(locked),
              const SizedBox(height: 12),
              LegacyDisputeQueueCard(repository: _repo, backend: _api),
              const SizedBox(height: 12),
              _buildLockCard(locked),
            ],
          );
        },
      ),
    );
  }

  Widget _buildGridCard(bool locked) {
    final l10n = context.l10n;
    final months = _gridMonths;
    final query = _searchCtrl.text.trim().toUpperCase().replaceAll(
      RegExp(r'[\s\-./]'),
      '',
    );
    final houses =
        _repo.houses
            .where((h) => h.mergedIntoHouseId == null)
            .where(
              (h) =>
                  query.isEmpty ||
                  '${h.block}${h.number}'.toUpperCase().contains(query),
            )
            .toList()
          ..sort((a, b) {
            final c = a.block.compareTo(b.block);
            if (c != 0) return c;
            return (int.tryParse(a.number) ?? 0).compareTo(
              int.tryParse(b.number) ?? 0,
            );
          });
    var draftMonths = 0;
    var draftIdr = 0;
    for (final e in _draft.entries) {
      for (final m in e.value) {
        draftMonths++;
        draftIdr +=
            _cellAmount['${e.key}|$m'] ??
            _savedArrears(e.key, m)?.amountIdr ??
            _rate ??
            0;
      }
    }
    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppSectionHeader(
            title: l10n.lmGridTitle,
            subtitle: l10n.lmGridSubtitle,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              SizedBox(
                width: 180,
                child: TextField(
                  key: const ValueKey<String>('legacy_rate_field'),
                  controller: _rateCtrl,
                  enabled: !locked,
                  keyboardType: TextInputType.number,
                  inputFormatters: const <TextInputFormatter>[
                    RupiahInputFormatter(),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: l10n.lmRateLabel,
                    prefixText: 'Rp ',
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                width: 150,
                child: TextField(
                  key: const ValueKey<String>('legacy_search_field'),
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: l10n.lmSearchHouse,
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 18),
                  ),
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('legacy_paste_wa_btn'),
                onPressed: locked ? null : _pasteFromWhatsApp,
                icon: const Icon(Icons.content_paste_go_rounded, size: 18),
                label: Text(l10n.lmPasteWa),
              ),
              TextButton(
                onPressed: () =>
                    setState(() => _monthsBack = _monthsBack >= 24 ? 12 : 24),
                child: Text(
                  _monthsBack >= 24 ? l10n.lmShow12Months : l10n.lmShow24Months,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (houses.isEmpty)
            Text(
              l10n.lmNoHouses,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            )
          else
            _ArrearsGrid(
              houses: houses,
              months: months,
              selected: _monthsFor,
              isDraft: (id) => _draft.containsKey(id),
              isLockedCell: _isLockedCell,
              onToggle: locked ? null : _toggle,
              onLongPress: locked ? null : _editCellAmount,
            ),
          const SizedBox(height: 10),
          if (_draft.isNotEmpty)
            Text(
              l10n.lmDraftSummary(_draft.length, draftMonths, _rp(draftIdr)),
              key: const ValueKey<String>('legacy_draft_summary'),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          const SizedBox(height: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_draft.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    _draft.clear();
                    _cellAmount.clear();
                  }),
                  child: Text(l10n.lmDiscard),
                ),
              FilledButton.icon(
                key: const ValueKey<String>('legacy_save_grid_btn'),
                onPressed: locked || _draft.isEmpty || _saving
                    ? null
                    : _saveGrid,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined, size: 18),
                label: Text(l10n.lmSaveGrid),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLockCard(bool locked) {
    final l10n = context.l10n;
    final pending = _repo.pendingLegacyDisputes.length;
    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppSectionHeader(
            title: l10n.lmLockSection,
            subtitle: locked ? l10n.lmLockedHint : l10n.lmLockHint,
          ),
          const SizedBox(height: 10),
          if (locked)
            Align(
              alignment: Alignment.centerLeft,
              child: StatusPill(
                label: l10n.lmLockedPill,
                tone: SemanticTone.success,
                icon: Icons.lock_rounded,
              ),
            )
          else ...<Widget>[
            if (pending > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  l10n.lmLockBlocked(pending),
                  style: TextStyle(fontSize: 14, color: AppColors.warningText),
                ),
              ),
            FilledButton.icon(
              key: const ValueKey<String>('legacy_lock_btn'),
              onPressed: _lock,
              icon: const Icon(Icons.lock_outline_rounded, size: 18),
              label: Text(l10n.lmLockAction),
            ),
          ],
        ],
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.repository,
    required this.onEditCutoff,
    required this.onConfirmNone,
  });

  final KomplekRepository repository;
  final VoidCallback? onEditCutoff;
  final VoidCallback? onConfirmNone;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final s = repository.legacySettings;
    var houses = 0;
    var months = 0;
    var idr = 0;
    final seen = <String>{};
    for (final b in repository.bills) {
      if (!b.origin.isLegacyDebt || !b.isOpen) continue;
      if (seen.add(b.houseId)) houses++;
      months++;
      idr += b.remainingIdr;
    }
    final deadline = s.disputeDeadline;
    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppSectionHeader(
            title: l10n.lmCutoffTitle,
            subtitle: l10n.lmCutoffSubtitle,
          ),
          const SizedBox(height: 10),
          Text(
            l10n.lmStartMonthValue(repository.appStartMonth.label),
            key: const ValueKey<String>('legacy_start_month_text'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          if (!s.isExplicitStart)
            Text(
              l10n.lmStartMonthDefault,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          const SizedBox(height: 4),
          Text(
            deadline == null
                ? l10n.lmReviewNoDeadline
                : l10n.lmReviewDeadline(
                    WibDateTime.formatDayMonthYear(deadline),
                  ),
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          Text(
            months == 0
                ? (s.noneConfirmed ? l10n.lmNoneConfirmed : l10n.lmNoArrearsYet)
                : l10n.lmSummary(houses, months, _rp(idr)),
            key: const ValueKey<String>('legacy_summary_text'),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              OutlinedButton.icon(
                key: const ValueKey<String>('legacy_cutoff_btn'),
                onPressed: onEditCutoff,
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(l10n.lmEditCutoff),
              ),
              if (onConfirmNone != null)
                TextButton(
                  key: const ValueKey<String>('legacy_none_btn'),
                  onPressed: onConfirmNone,
                  child: Text(l10n.lmNoneButton),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ArrearsGrid extends StatelessWidget {
  const _ArrearsGrid({
    required this.houses,
    required this.months,
    required this.selected,
    required this.isDraft,
    required this.isLockedCell,
    required this.onToggle,
    required this.onLongPress,
  });

  final List<House> houses;
  final List<BillingMonth> months;
  final Set<BillingMonth> Function(String houseId) selected;
  final bool Function(String houseId) isDraft;
  final bool Function(String houseId, BillingMonth m) isLockedCell;
  final void Function(String houseId, BillingMonth m)? onToggle;
  final void Function(String houseId, BillingMonth m)? onLongPress;

  static const double _cell = 44;
  static const double _houseCol = 64;

  @override
  Widget build(BuildContext context) {
    final height = (houses.length * _cell + _cell + 2).clamp(0.0, 420.0);
    return _StickyGrid(
      houses: houses,
      months: months,
      cell: _cell,
      houseCol: _houseCol,
      maxHeight: height,
      buildCell: _cellFor,
    );
  }

  Widget _cellFor(BuildContext context, House h, BillingMonth m) {
    final checked = selected(h.id).contains(m);
    final lockedCell = isLockedCell(h.id, m);
    final draft = isDraft(h.id);
    final bg = lockedCell
        ? AppColors.successBg
        : checked
        ? (draft ? AppColors.warningBg : AppColors.dangerPillBg)
        : AppColors.surfaceSubtle;
    final fg = lockedCell
        ? AppColors.successText
        : checked
        ? (draft ? AppColors.warningText : AppColors.dangerPillText)
        : AppColors.textMuted;
    return Semantics(
      label: '${h.displayLabel} ${m.label}',
      checked: checked,
      button: true,
      child: InkWell(
        key: ValueKey<String>('legacy_cell_${h.id}_${m.isoMonth}'),
        onTap: onToggle == null ? null : () => onToggle!(h.id, m),
        onLongPress: onLongPress == null ? null : () => onLongPress!(h.id, m),
        child: Container(
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(
            lockedCell
                ? Icons.check_rounded
                : checked
                ? Icons.close_rounded
                : Icons.remove_rounded,
            size: 18,
            color: fg,
          ),
        ),
      ),
    );
  }
}

class _StickyGrid extends StatefulWidget {
  const _StickyGrid({
    required this.houses,
    required this.months,
    required this.cell,
    required this.houseCol,
    required this.maxHeight,
    required this.buildCell,
  });

  final List<House> houses;
  final List<BillingMonth> months;
  final double cell;
  final double houseCol;
  final double maxHeight;
  final Widget Function(BuildContext, House, BillingMonth) buildCell;

  @override
  State<_StickyGrid> createState() => _StickyGridState();
}

class _StickyGridState extends State<_StickyGrid> {
  final _h = ScrollController();
  final _headH = ScrollController();
  final _v = ScrollController();
  final _vLeft = ScrollController();
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _h.addListener(() => _sync(_h, _headH));
    _v.addListener(() => _sync(_v, _vLeft));
  }

  void _sync(ScrollController from, ScrollController to) {
    if (_syncing || !to.hasClients) return;
    _syncing = true;
    to.jumpTo(from.offset.clamp(0, to.position.maxScrollExtent));
    _syncing = false;
  }

  @override
  void dispose() {
    _h.dispose();
    _headH.dispose();
    _v.dispose();
    _vLeft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final width = w.months.length * w.cell;
    return SizedBox(
      height: w.maxHeight,
      child: Column(
        children: <Widget>[
          SizedBox(
            height: w.cell,
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: w.houseCol,
                  child: Text(
                    context.l10n.lmHouse,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _headH,
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    child: SizedBox(
                      width: width,
                      child: Row(
                        children: <Widget>[
                          for (final m in w.months)
                            SizedBox(
                              width: w.cell,
                              child: Text(
                                '${m.shortName}\n${m.year % 100}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 14,
                                  height: 1.05,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: w.houseCol,
                  child: ListView.builder(
                    controller: _vLeft,
                    physics: const NeverScrollableScrollPhysics(),
                    itemExtent: w.cell,
                    itemCount: w.houses.length,
                    itemBuilder: (context, i) => Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        w.houses[i].displayLabel,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Scrollbar(
                    controller: _h,
                    child: SingleChildScrollView(
                      controller: _h,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: width,
                        child: ListView.builder(
                          controller: _v,
                          itemExtent: w.cell,
                          itemCount: w.houses.length,
                          itemBuilder: (context, i) => Row(
                            children: <Widget>[
                              for (final m in w.months)
                                SizedBox(
                                  width: w.cell,
                                  height: w.cell,
                                  child: w.buildCell(context, w.houses[i], m),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

@immutable
class _CutoffInput {
  const _CutoffInput({required this.month, this.rate, this.deadline});

  final BillingMonth month;
  final int? rate;
  final DateTime? deadline;
}

class _CutoffDialog extends StatefulWidget {
  const _CutoffDialog({
    required this.current,
    required this.nowMonth,
    required this.today,
    required this.defaultRate,
    required this.deadline,
  });

  final BillingMonth current;
  final BillingMonth nowMonth;
  final DateTime today;
  final int? defaultRate;
  final DateTime? deadline;

  @override
  State<_CutoffDialog> createState() => _CutoffDialogState();
}

class _CutoffDialogState extends State<_CutoffDialog> {
  late BillingMonth _month = widget.current;
  late final _rateCtrl = TextEditingController(
    text: widget.defaultRate == null
        ? ''
        : RupiahFormatter.formatDigits(widget.defaultRate!),
  );
  late DateTime? _deadline = widget.deadline;

  List<BillingMonth> get _options => <BillingMonth>[
    for (var i = -36; i <= 12; i++) widget.nowMonth.addMonths(i),
  ];

  @override
  void dispose() {
    _rateCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final options = _options;
    if (!options.contains(_month)) _month = widget.nowMonth;
    return AlertDialog(
      key: const ValueKey<String>('legacy_cutoff_dialog'),
      title: AppDialogTitle(title: l10n.lmCutoffTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.lmCutoffExplain,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<BillingMonth>(
              key: const ValueKey<String>('legacy_cutoff_month_field'),
              initialValue: _month,
              isExpanded: true,
              decoration: InputDecoration(labelText: l10n.lmStartMonthLabel),
              items: <DropdownMenuItem<BillingMonth>>[
                for (final m in options)
                  DropdownMenuItem<BillingMonth>(
                    value: m,
                    child: Text(m.label),
                  ),
              ],
              onChanged: (m) => setState(() => _month = m ?? _month),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey<String>('legacy_cutoff_rate_field'),
              controller: _rateCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: const <TextInputFormatter>[
                RupiahInputFormatter(),
              ],
              decoration: InputDecoration(
                labelText: l10n.lmDefaultRateLabel,
                prefixText: 'Rp ',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final today = DateTime(
                  widget.today.year,
                  widget.today.month,
                  widget.today.day,
                );
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _deadline ?? today.add(const Duration(days: 14)),
                  firstDate: today,
                  lastDate: today.add(const Duration(days: 120)),
                );
                if (picked != null && mounted) {
                  setState(() => _deadline = picked);
                }
              },
              icon: const Icon(Icons.event_available_outlined, size: 18),
              label: Text(
                _deadline == null
                    ? l10n.lmPickDeadline
                    : l10n.lmReviewDeadline(
                        WibDateTime.formatDayMonthYear(
                          DateTime.utc(
                            _deadline!.year,
                            _deadline!.month,
                            _deadline!.day,
                          ),
                        ),
                      ),
              ),
            ),
            if (_deadline != null)
              TextButton(
                onPressed: () => setState(() => _deadline = null),
                child: Text(l10n.lmClearDeadline),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('legacy_cutoff_save_btn'),
          onPressed: () {
            final rate = RupiahFormatter.tryParseDigits(_rateCtrl.text);
            Navigator.pop(
              context,
              _CutoffInput(
                month: _month,
                rate: rate == null || rate <= 0 ? null : rate,
                deadline: _deadline,
              ),
            );
          },
          child: Text(l10n.saveShortLabel),
        ),
      ],
    );
  }
}

/// Paste a WhatsApp recap, check each line, and choose the house by hand for
/// lines that are unclear (highlighted yellow). Nothing is saved here.
class _PasteWhatsAppDialog extends StatefulWidget {
  const _PasteWhatsAppDialog({
    required this.houses,
    required this.appStartMonth,
  });

  final List<House> houses;
  final BillingMonth appStartMonth;

  @override
  State<_PasteWhatsAppDialog> createState() => _PasteWhatsAppDialogState();
}

class _PasteWhatsAppDialogState extends State<_PasteWhatsAppDialog> {
  final _ctrl = TextEditingController();
  List<LegacyParsedLine>? _lines;

  /// Line number → chosen house id ('' = skip).
  final Map<int, String> _choice = <int, String>{};

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _parse() {
    setState(() {
      _choice.clear();
      _lines = LegacyArrearsTextParser.parse(
        _ctrl.text,
        houses: widget.houses,
        appStartMonth: widget.appStartMonth,
      );
    });
  }

  List<LegacyParsedLine> _result() {
    final out = <LegacyParsedLine>[];
    for (final l in _lines ?? const <LegacyParsedLine>[]) {
      final chosen = _choice[l.lineNo];
      if (chosen == '') continue;
      if (chosen != null) {
        if (l.months.isNotEmpty) out.add(l.resolvedTo(chosen));
        continue;
      }
      if (l.status == LegacyLineStatus.matched) out.add(l);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final lines = _lines;
    final byId = <String, House>{for (final h in widget.houses) h.id: h};
    final sorted = List<House>.of(widget.houses)
      ..sort((a, b) => a.displayLabel.compareTo(b.displayLabel));
    return AlertDialog(
      key: const ValueKey<String>('legacy_paste_dialog'),
      title: AppDialogTitle(title: l10n.lmPasteWa),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                l10n.lmPasteHint(widget.appStartMonth.label),
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey<String>('legacy_paste_field'),
                controller: _ctrl,
                minLines: 4,
                maxLines: 8,
                decoration: InputDecoration(
                  hintText: l10n.lmPasteExample,
                  hintMaxLines: 3,
                  labelText: l10n.lmPasteLabel,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                  key: const ValueKey<String>('legacy_paste_parse_btn'),
                  onPressed: _parse,
                  child: Text(l10n.lmPasteCheck),
                ),
              ),
              if (lines != null) ...<Widget>[
                const SizedBox(height: 8),
                if (lines.isEmpty)
                  Text(
                    l10n.lmPasteNothing,
                    style: const TextStyle(fontSize: 14),
                  ),
                for (final l in lines)
                  _ParsedLineTile(
                    line: l,
                    houseLabel: (id) => byId[id]?.displayLabel ?? id,
                    allHouses: sorted,
                    choice: _choice[l.lineNo],
                    onChoose: (id) => setState(() => _choice[l.lineNo] = id),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('legacy_paste_apply_btn'),
          onPressed: lines == null || _result().isEmpty
              ? null
              : () => Navigator.pop(context, _result()),
          child: Text(l10n.lmPasteApply(_result().length)),
        ),
      ],
    );
  }
}

class _ParsedLineTile extends StatelessWidget {
  const _ParsedLineTile({
    required this.line,
    required this.houseLabel,
    required this.allHouses,
    required this.choice,
    required this.onChoose,
  });

  final LegacyParsedLine line;
  final String Function(String id) houseLabel;
  final List<House> allHouses;
  final String? choice;
  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final review = line.needsReview && choice == null;
    final monthsText = line.months.isEmpty
        ? l10n.lmPasteNoMonths
        : line.months.map((m) => m.shortLabel).join(', ');
    final options = line.status == LegacyLineStatus.ambiguous
        ? <House>[
            for (final h in allHouses)
              if (line.candidateHouseIds.contains(h.id)) h,
          ]
        : allHouses;
    final statusText = switch (line.status) {
      LegacyLineStatus.matched => l10n.lmLineMatched(houseLabel(line.houseId!)),
      LegacyLineStatus.ambiguous => l10n.lmLineAmbiguous,
      LegacyLineStatus.unmatched => l10n.lmLineUnmatched,
      LegacyLineStatus.noMonths => l10n.lmLineNoMonths,
    };
    return Container(
      key: ValueKey<String>('legacy_paste_line_${line.lineNo}'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: review ? AppColors.warningBg : AppColors.surfaceSubtle,
        border: Border.all(
          color: review ? AppColors.warningBorder : AppColors.border,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            line.raw.trim(),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          Text(
            '$statusText · $monthsText',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          if (line.rejectedMonths.isNotEmpty)
            Text(
              l10n.lmLineRejected(
                line.rejectedMonths.map((m) => m.shortLabel).join(', '),
              ),
              style: TextStyle(fontSize: 14, color: AppColors.warningText),
            ),
          if (line.unknownWords.isNotEmpty)
            Text(
              l10n.lmLineUnknown(line.unknownWords.join(', ')),
              style: TextStyle(fontSize: 14, color: AppColors.warningText),
            ),
          if (line.status == LegacyLineStatus.ambiguous ||
              line.status == LegacyLineStatus.unmatched)
            DropdownButton<String>(
              key: ValueKey<String>('legacy_paste_choose_${line.lineNo}'),
              isExpanded: true,
              value: choice,
              hint: Text(l10n.lmChooseHouse),
              items: <DropdownMenuItem<String>>[
                DropdownMenuItem<String>(value: '', child: Text(l10n.lmSkip)),
                for (final h in options)
                  DropdownMenuItem<String>(
                    value: h.id,
                    child: Text(h.displayLabel),
                  ),
              ],
              onChanged: (v) {
                if (v != null) onChoose(v);
              },
            ),
        ],
      ),
    );
  }
}

/// Pending disputes of the initial data (ML-16). Approve = the month becomes
/// "Lunas pra-aplikasi" without any cash entry; reject needs a reason.
class LegacyDisputeQueueCard extends StatelessWidget {
  const LegacyDisputeQueueCard({
    super.key,
    required this.repository,
    required this.backend,
    this.hideWhenEmpty = false,
  });

  final KomplekRepository repository;
  final LegacyMigrationBackend backend;
  final bool hideWhenEmpty;

  Future<void> _decide(
    BuildContext context,
    LegacyBillDispute d,
    bool approve,
  ) async {
    final l10n = context.l10n;
    String? note;
    if (!approve) {
      final ctrl = TextEditingController();
      note = await showDialog<String>(
        context: context,
        builder: (ctx) => DisposeOnUnmount(
          notifiers: <ChangeNotifier>[ctrl],
          child: AlertDialog(
            title: AppDialogTitle(title: l10n.lmRejectTitle),
            content: TextField(
              key: const ValueKey<String>('legacy_reject_reason_field'),
              controller: ctrl,
              autofocus: true,
              maxLength: 300,
              decoration: InputDecoration(labelText: l10n.lmRejectReason),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const ValueKey<String>('legacy_reject_confirm_btn'),
                onPressed: () {
                  if (ctrl.text.trim().length < 3) return;
                  Navigator.pop(ctx, ctrl.text.trim());
                },
                child: Text(l10n.lmReject),
              ),
            ],
          ),
        ),
      );
      if (note == null) return;
    }
    final res = await backend.decideDispute(
      disputeId: d.id,
      approve: approve,
      note: note,
    );
    if (!context.mounted) return;
    _toast(
      context,
      res.isFailure
          ? res.errorOrNull!.message
          : (approve ? l10n.lmDisputeApproved : l10n.lmDisputeRejected),
      error: res.isFailure,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final pending = repository.pendingLegacyDisputes;
        if (pending.isEmpty && hideWhenEmpty) return const SizedBox.shrink();
        final houseById = <String, House>{
          for (final h in repository.houses) h.id: h,
        };
        final billById = <String, BillItem>{
          for (final b in repository.bills) b.id: b,
        };
        final own = repository.currentUser.houseIds.toSet();
        return AppSurfaceCard(
          key: const ValueKey<String>('legacy_dispute_queue'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppSectionHeader(
                title: l10n.lmDisputeTitle,
                subtitle: l10n.lmDisputeSubtitle,
                trailing: pending.isEmpty
                    ? null
                    : StatusPill(
                        label: '${pending.length}',
                        tone: SemanticTone.warning,
                      ),
              ),
              const SizedBox(height: 8),
              if (pending.isEmpty)
                Text(
                  l10n.lmDisputeEmpty,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              for (final d in pending)
                Padding(
                  key: ValueKey<String>('legacy_dispute_${d.id}'),
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.lmDisputeLine(
                          houseById[d.houseId]?.displayLabel ?? '-',
                          billById[d.billId]?.month.label ?? '-',
                          _rp(billById[d.billId]?.remainingIdr ?? 0),
                        ),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '“${d.reason}”',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (own.contains(d.houseId))
                        Text(
                          l10n.lmDisputeOwnHouse,
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.warningText,
                          ),
                        ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        children: <Widget>[
                          FilledButton(
                            key: ValueKey<String>(
                              'legacy_dispute_approve_${d.id}',
                            ),
                            onPressed: own.contains(d.houseId)
                                ? null
                                : () => _decide(context, d, true),
                            child: Text(l10n.lmApproveExempt),
                          ),
                          OutlinedButton(
                            key: ValueKey<String>(
                              'legacy_dispute_reject_${d.id}',
                            ),
                            onPressed: own.contains(d.houseId)
                                ? null
                                : () => _decide(context, d, false),
                            child: Text(l10n.lmReject),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// "Riwayat & Tunggakan Lama" in the house detail (ML-17): old data of one
/// house with exempt / change / delete. After the lock the server turns a
/// correction into a request for a second officer (AB-26).
class HouseLegacyHistorySection extends StatelessWidget {
  const HouseLegacyHistorySection({
    super.key,
    required this.repository,
    required this.house,
    this.backend,
  });

  final KomplekRepository repository;
  final House house;
  final LegacyMigrationBackend? backend;

  Future<void> _act(
    BuildContext context,
    BillItem bill,
    LegacyAdjustAction action,
  ) async {
    final l10n = context.l10n;
    final reasonCtrl = TextEditingController();
    final amountCtrl = TextEditingController(
      text: RupiahFormatter.formatDigits(bill.amountIdr),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[reasonCtrl, amountCtrl],
        child: AlertDialog(
          key: const ValueKey<String>('legacy_adjust_dialog'),
          title: AppDialogTitle(
            title: switch (action) {
              LegacyAdjustAction.exempt => l10n.lmExemptTitle(bill.month.label),
              LegacyAdjustAction.adjust => l10n.lmAdjustTitle(bill.month.label),
              LegacyAdjustAction.delete => l10n.lmDeleteTitle(bill.month.label),
            },
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (action == LegacyAdjustAction.adjust)
                TextField(
                  key: const ValueKey<String>('legacy_adjust_amount_field'),
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: const <TextInputFormatter>[
                    RupiahInputFormatter(),
                  ],
                  decoration: InputDecoration(
                    labelText: l10n.lmRateLabel,
                    prefixText: 'Rp ',
                  ),
                ),
              TextField(
                key: const ValueKey<String>('legacy_adjust_reason_field'),
                controller: reasonCtrl,
                maxLength: 300,
                decoration: InputDecoration(labelText: l10n.lmReasonLabel),
              ),
              if (repository.legacySettings.isLocked)
                Text(
                  l10n.lmNeedsSecondOfficer,
                  style: TextStyle(fontSize: 14, color: AppColors.warningText),
                ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const ValueKey<String>('legacy_adjust_confirm_btn'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.saveShortLabel),
            ),
          ],
        ),
      ),
    );
    // Read before the route unmounts and disposes the controllers.
    final reason = reasonCtrl.text.trim();
    final amount = RupiahFormatter.tryParseDigits(amountCtrl.text);
    if (ok != true || !context.mounted) return;
    final api = backend ?? legacyBackendFor(context, repository);
    final res = await api.adjustBill(
      billId: bill.id,
      action: action,
      newAmountIdr: action == LegacyAdjustAction.adjust ? amount : null,
      reason: reason,
    );
    if (!context.mounted) return;
    switch (res) {
      case AppSuccess(:final value):
        _toast(
          context,
          value.pendingApproval ? l10n.lmAdjustPending : l10n.lmAdjustDone,
        );
      case AppFailure(:final error):
        _toast(context, error.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final bills = repository.legacyBillsForHouse(house.id);
        final own = repository.currentUser.houseIds.contains(house.id);
        return Column(
          key: const ValueKey<String>('house_legacy_history'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  l10n.lmHistoryTitle,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey<String>('house_legacy_open_btn'),
                  onPressed: () => openLegacyMigrationView(context, repository),
                  icon: const Icon(Icons.edit_calendar_outlined, size: 18),
                  label: Text(l10n.lmOpenMigration),
                ),
              ],
            ),
            if (bills.isEmpty)
              Text(
                l10n.lmHistoryEmpty,
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
            for (final b in bills)
              ListTile(
                key: ValueKey<String>('house_legacy_bill_${b.id}'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  '${b.month.label} · ${_rp(b.amountIdr)}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  <String>[
                    legacyOriginLabel(l10n, b),
                    if (b.legacyNote != null) b.legacyNote!,
                  ].join(' · '),
                  style: const TextStyle(fontSize: 14),
                ),
                trailing: PopupMenuButton<LegacyAdjustAction>(
                  key: ValueKey<String>('house_legacy_menu_${b.id}'),
                  onSelected: (a) => _act(context, b, a),
                  itemBuilder: (_) => <PopupMenuEntry<LegacyAdjustAction>>[
                    if (b.origin != BillOrigin.legacyPrepaid &&
                        b.status == BillStatus.unpaid &&
                        !own) ...<PopupMenuEntry<LegacyAdjustAction>>[
                      PopupMenuItem<LegacyAdjustAction>(
                        value: LegacyAdjustAction.exempt,
                        child: Text(l10n.lmExempt),
                      ),
                      PopupMenuItem<LegacyAdjustAction>(
                        value: LegacyAdjustAction.adjust,
                        child: Text(l10n.lmAdjust),
                      ),
                    ],
                    // Deleting a prepaid month raises what the house owes,
                    // so it is allowed on the officer's own house too.
                    if ((!own && b.status == BillStatus.unpaid) ||
                        b.origin == BillOrigin.legacyPrepaid)
                      PopupMenuItem<LegacyAdjustAction>(
                        value: LegacyAdjustAction.delete,
                        child: Text(l10n.lmDelete),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Label for an old-data bill: "Pra-aplikasi", "Lunas pra-aplikasi", ….
String legacyOriginLabel(AppLocalizations l10n, BillItem b) {
  if (b.status == BillStatus.exempt) return l10n.lmBadgeExempt;
  return switch (b.origin) {
    BillOrigin.legacyPrepaid => l10n.lmBadgePrepaid,
    BillOrigin.legacyLumpsum => l10n.lmBadgeLumpsum,
    BillOrigin.legacyArrears => l10n.lmBadgePreApp,
    BillOrigin.routine => '',
  };
}

/// "Salin Rekap WA" (ML-19): houses and the months they still owe, sorted by
/// block and number, without any Rupiah amount.
String buildWhatsAppArrearsRecap(
  KomplekRepository repository, {
  required String title,
  required String allPaidLine,
}) {
  final byHouse = <String, List<BillingMonth>>{};
  for (final b in repository.bills) {
    if (!b.isOpen) continue;
    if (!b.month.isBefore(repository.currentBillingMonth.addMonths(1))) {
      continue;
    }
    byHouse.putIfAbsent(b.houseId, () => <BillingMonth>[]);
    if (!byHouse[b.houseId]!.contains(b.month)) {
      byHouse[b.houseId]!.add(b.month);
    }
  }
  final houses =
      repository.houses
          .where(
            (h) => h.mergedIntoHouseId == null && byHouse.containsKey(h.id),
          )
          .toList()
        ..sort((a, b) {
          final c = a.block.compareTo(b.block);
          if (c != 0) return c;
          return (int.tryParse(a.number) ?? 0).compareTo(
            int.tryParse(b.number) ?? 0,
          );
        });
  final lines = <String>['*$title*', ''];
  if (houses.isEmpty) lines.add(allPaidLine);
  String? lastBlock;
  for (final h in houses) {
    if (lastBlock != null && lastBlock != h.block) lines.add('');
    lastBlock = h.block;
    final months = byHouse[h.id]!..sort();
    // Group by year so a long list stays short: "Agu Sep 2025, Jan 2026".
    final byYear = <int, List<String>>{};
    for (final m in months) {
      byYear.putIfAbsent(m.year, () => <String>[]).add(m.shortName);
    }
    final text = byYear.entries
        .map((e) => '${e.value.join(' ')} ${e.key}')
        .join(', ');
    lines.add('${h.displayLabel} ❌ $text');
  }
  return lines.join('\n');
}

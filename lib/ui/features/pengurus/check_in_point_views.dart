import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/geo_math.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/check_in_point_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

SupabaseRpcGateway? _rpcOf(BuildContext context, KomplekRepository repo) =>
    repo.isDemoMode
    ? null
    : AppSessionScope.maybeOf(context)?.effectiveRpcGateway;

String _when(DateTime utc) {
  final wib = WibDateTime.toWib(utc);
  return '${WibDateTime.formatDayMonthYear(wib)} ${WibDateTime.formatClock(wib)}';
}

/// "Titik absen satpam": pengurus berdiri di pos lalu menyimpan lokasinya.
/// Opsional; begitu ada satu titik, absen masuk wajib di titik itu.
Future<void> showCheckInPointSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: CheckInPointPanel(repository: repository),
        ),
      ),
    ),
  );
}

class CheckInPointPanel extends StatefulWidget {
  const CheckInPointPanel({super.key, required this.repository});

  final KomplekRepository repository;

  /// Pilihan jarak absen dalam meter; 50 m cukup untuk GPS HP biasa.
  static const List<int> radiusChoices = <int>[30, 50, 100, 200];
  static const int defaultRadius = 50;

  /// Sama dengan batas server.
  static const int maxPoints = 5;

  @override
  State<CheckInPointPanel> createState() => _CheckInPointPanelState();
}

class _CheckInPointPanelState extends State<CheckInPointPanel> {
  final TextEditingController _name = TextEditingController();
  SupabaseRpcGateway? _rpc;
  bool _resolved = false;

  CheckInPointSettings? _settings;
  List<CheckInPoint>? get _points => _settings?.points;
  String? _loadError;
  CheckInPoint? _editing;
  int _radius = CheckInPointPanel.defaultRadius;
  bool _busy = false;
  String? _busyLabel;
  String? _error;
  String? _info;

  /// Posisi pengurus saat ini, untuk mencoba apakah titiknya sudah pas.
  LocationFix? _myFix;
  List<CheckInLocationLog>? _logs;
  String? _logsError;

  bool get _canManage => widget.repository.currentUser.canManageGuards;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_resolved) return;
    _resolved = true;
    _rpc = _rpcOf(context, widget.repository);
    if (_rpc != null) unawaited(_load());
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final res = await _rpc!.listCheckInPoints();
    if (!mounted) return;
    setState(() {
      _loadError = res.errorOrNull?.message;
      _settings = res.valueOrNull ?? _settings;
      if (_points != null &&
          _points!.isEmpty &&
          _editing == null &&
          _name.text.isEmpty) {
        _name.text = context.l10n.apDefaultName;
      }
    });
  }

  void _startEdit(CheckInPoint p) => setState(() {
    _editing = p;
    _name.text = p.name;
    _radius = p.radiusMeters;
    _error = null;
    _info = null;
  });

  void _resetForm() {
    _editing = null;
    _name.clear();
    _radius = CheckInPointPanel.defaultRadius;
  }

  String? _nameProblem(AppLocalizations l10n) {
    final name = _name.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.length < 2) return l10n.apNameRequired;
    final taken = (_points ?? const <CheckInPoint>[]).any(
      (p) => p.id != _editing?.id && p.name.toLowerCase() == name.toLowerCase(),
    );
    return taken ? l10n.apNameTaken : null;
  }

  Future<LocationFix?> _readFix() async {
    try {
      final fix = await widget.repository.locationService.currentFix();
      if (!mounted) return null;
      final problem = KomplekOnboarding.checkpointFixProblem(fix);
      if (problem == null) return fix;
      setState(() => _error = problem);
    } on LocationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    return null;
  }

  Future<void> _save({bool useMyLocation = false, Checkpoint? from}) async {
    final l10n = context.l10n;
    if (_busy) return;
    // Nama diperiksa dulu supaya tidak menunggu GPS percuma.
    final nameProblem = _nameProblem(l10n);
    if (nameProblem != null) {
      setState(() => _error = nameProblem);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _busyLabel = useMyLocation ? l10n.apReadingLocation : l10n.apSaving;
      _error = null;
      _info = null;
    });
    try {
      LocationFix? fix;
      if (useMyLocation) {
        fix = await _readFix();
        if (fix == null || !mounted) return;
        setState(() => _busyLabel = l10n.apSaving);
      }
      final name = _name.text.trim();
      final res = await _rpc!.saveCheckInPoint(
        pointId: _editing?.id,
        name: name,
        radiusMeters: _radius,
        fix: fix,
        checkpointId: from?.id,
      );
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _info = l10n.apSaved(name);
        _resetForm();
      });
      await _refreshAfterChange();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  /// Daftar dan centang "Kesiapan komplek" mengikuti isi server.
  Future<void> _refreshAfterChange() async {
    final session = AppSessionScope.maybeOf(context);
    await _load();
    unawaited(
      session?.hydrateActiveCloudComplex(
            preserveRoute: true,
            inPlaceIfSameComplex: true,
          ) ??
          Future<void>.value(),
    );
  }

  Future<bool> _confirm({
    required String title,
    required String body,
    required String confirm,
    bool destructive = false,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: AppDialogTitle(title: title, closeResult: false),
        content: Text(body, style: const TextStyle(fontSize: 14, height: 1.4)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey<String>('check_in_point_confirm_btn'),
            style: destructive
                ? FilledButton.styleFrom(backgroundColor: AppColors.dangerText)
                : null,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirm),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _delete(CheckInPoint p) async {
    if (_busy) return;
    final l10n = context.l10n;
    final isLast = _points!.length == 1;
    final ok = await _confirm(
      title: isLast ? l10n.apTurnOffTitle : l10n.apDeleteTitle(p.name),
      body: isLast ? l10n.apTurnOffBody(p.name) : l10n.apDeleteBody(p.name),
      confirm: isLast ? l10n.apTurnOff : l10n.apDelete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final res = await _rpc!.deleteCheckInPoint(p.id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = res.errorOrNull?.message;
      if (res.isSuccess) {
        _info = isLast ? l10n.apTurnedOff : l10n.apDeleted(p.name);
        if (_editing?.id == p.id) _resetForm();
      }
    });
    await _refreshAfterChange();
  }

  String _ruleLabel(CheckInRule rule) => switch (rule) {
    CheckInRule.point => context.l10n.apRulePoint,
    CheckInRule.selfie => context.l10n.apRuleSelfie,
  };

  Future<void> _setRule(CheckInRule rule, {required bool enabled}) async {
    if (_busy) return;
    final l10n = context.l10n;
    final label = _ruleLabel(rule);
    if (!enabled) {
      final ok = await _confirm(
        title: l10n.apRuleOffTitle(label),
        body: l10n.apRuleOffBody,
        confirm: l10n.apTurnOff,
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final res = await _rpc!.setCheckInRule(rule, enabled: enabled);
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = res.errorOrNull?.message;
      if (res.isSuccess) {
        _info = enabled
            ? l10n.apRuleTurnedOn(label)
            : l10n.apRuleTurnedOff(label);
      }
    });
  }

  Widget _ruleSwitch(CheckInRule rule, String hint, {required bool value}) =>
      SwitchListTile(
        key: ValueKey<String>('check_in_rule_${rule.code}'),
        contentPadding: EdgeInsets.zero,
        value: value,
        onChanged: _busy || !_canManage
            ? null
            : (on) => unawaited(_setRule(rule, enabled: on)),
        title: Text(
          _ruleLabel(rule),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(hint, style: _hint),
      );

  /// Tombol nyala/mati. Aturan titik baru berarti setelah ada titiknya.
  Widget _rules(BuildContext context, CheckInPointSettings settings) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(l10n.apRulesHint, style: _hint),
        if (settings.points.isNotEmpty)
          _ruleSwitch(
            CheckInRule.point,
            l10n.apRulePointHint,
            value: settings.pointEnabled,
          ),
        _ruleSwitch(
          CheckInRule.selfie,
          l10n.apRuleSelfieHint,
          value: settings.selfieEnabled,
        ),
        const Divider(height: 24),
      ],
    );
  }

  Future<void> _useCheckpoint(Checkpoint c) async {
    final l10n = context.l10n;
    final nameProblem = _nameProblem(l10n);
    if (nameProblem != null) {
      setState(() => _error = nameProblem);
      return;
    }
    final ok = await _confirm(
      title: l10n.apUseCheckpointTitle,
      body: l10n.apUseCheckpointBody(c.name, _name.text.trim()),
      confirm: l10n.apUse,
    );
    if (ok && mounted) await _save(from: c);
  }

  Future<void> _testHere() async {
    if (_busy) return;
    final l10n = context.l10n;
    setState(() {
      _busy = true;
      _busyLabel = l10n.apReadingLocation;
      _error = null;
      _info = null;
    });
    final fix = await _readFix();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = null;
      _myFix = fix;
    });
  }

  Future<void> _loadLogs() async {
    final res = await _rpc!.listCheckInLocations();
    if (!mounted) return;
    setState(() {
      _logs = res.valueOrNull ?? _logs;
      _logsError = res.errorOrNull?.message;
    });
  }

  TextStyle get _hint =>
      TextStyle(fontSize: 14, color: AppColors.textSecondary, height: 1.4);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final points = _points;
    final paused = !(_settings?.pointEnabled ?? true);
    return Column(
      key: const ValueKey<String>('check_in_point_panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          l10n.apRulesTitle,
          style: TextStyle(
            fontFamily: AppTypography.displayFont,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        if (_rpc == null)
          Text(
            widget.repository.isDemoMode ? l10n.apDemoOnly : l10n.apOffline,
            key: const ValueKey<String>('check_in_point_unavailable'),
            style: _hint,
          )
        else if (points == null && _loadError == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (points == null)
          Row(
            children: <Widget>[
              Expanded(child: Text(_loadError!, style: _hint)),
              TextButton(
                onPressed: () => unawaited(_load()),
                child: Text(l10n.caRetry),
              ),
            ],
          )
        else ...<Widget>[
          _rules(context, _settings!),
          if (_info != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _info!,
                key: const ValueKey<String>('check_in_point_info'),
                style: TextStyle(fontSize: 14, color: AppColors.successText),
              ),
            ),
          Text(
            l10n.apTitle,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(l10n.apIntro, style: _hint),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: StatusPill(
              key: const ValueKey<String>('check_in_point_state'),
              label: points.isEmpty
                  ? l10n.apStateOff
                  : paused
                  ? l10n.apStatePaused
                  : l10n.apStateOn,
              tone: points.isEmpty
                  ? SemanticTone.neutral
                  : paused
                  ? SemanticTone.warning
                  : SemanticTone.success,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            points.isEmpty
                ? l10n.apStateOffHint
                : paused
                ? l10n.apStatePausedHint
                : l10n.apStateOnHint,
            style: _hint,
          ),
          for (final p in points) _pointTile(context, p),
          if (points.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            TextButton.icon(
              key: const ValueKey<String>('check_in_point_test_btn'),
              onPressed: _busy ? null : () => unawaited(_testHere()),
              icon: const Icon(Icons.social_distance_rounded, size: 18),
              label: Text(l10n.apTestHere),
            ),
          ],
          if (_canManage) _form(context, points),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _error!,
              key: const ValueKey<String>('check_in_point_error'),
              style: TextStyle(fontSize: 14, color: AppColors.dangerText),
            ),
          ],
          const SizedBox(height: 8),
          _history(context),
        ],
      ],
    );
  }

  Widget _pointTile(BuildContext context, CheckInPoint p) {
    final l10n = context.l10n;
    final fix = _myFix;
    final distance = fix == null
        ? null
        : GeoMath.distanceMeters(
            lat1: fix.latitude,
            lon1: fix.longitude,
            lat2: p.latitude,
            lon2: p.longitude,
          );
    final inside = distance != null && distance <= p.radiusMeters;
    return Padding(
      key: ValueKey<String>('check_in_point_${p.id}'),
      padding: const EdgeInsets.only(top: 12),
      child: AppSurfaceCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
        borderColor: _editing?.id == p.id ? AppColors.primary : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.place_rounded, color: AppColors.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    p.name,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(l10n.apWithin(p.radiusMeters), style: _hint),
            if (p.updatedByName != null && p.updatedAtUtc != null)
              Text(
                l10n.apSavedBy(p.updatedByName!, _when(p.updatedAtUtc!)),
                style: _hint,
              ),
            if (distance != null)
              Text(
                inside
                    ? l10n.apYouInside(formatMeters(distance))
                    : l10n.apYouOutside(formatMeters(distance)),
                key: ValueKey<String>('check_in_point_distance_${p.id}'),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: inside ? AppColors.successText : AppColors.dangerText,
                ),
              ),
            if (_canManage)
              Wrap(
                spacing: 8,
                children: <Widget>[
                  TextButton.icon(
                    key: ValueKey<String>('check_in_point_edit_${p.id}'),
                    onPressed: _busy ? null : () => _startEdit(p),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(l10n.apEdit),
                  ),
                  TextButton.icon(
                    key: ValueKey<String>('check_in_point_delete_${p.id}'),
                    onPressed: _busy ? null : () => unawaited(_delete(p)),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: Text(l10n.apDelete),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _form(BuildContext context, List<CheckInPoint> points) {
    final l10n = context.l10n;
    final editing = _editing;
    if (editing == null && points.length >= CheckInPointPanel.maxPoints) {
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Text(l10n.apMaxPoints, style: _hint),
      );
    }
    final radii = <int>{...CheckInPointPanel.radiusChoices, _radius}.toList()
      ..sort();
    final checkpoints = widget.repository.checkpoints
        .where((c) => !c.isWholeComplex)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 18),
        Text(
          editing != null
              ? l10n.apEditHeading(editing.name)
              : points.isEmpty
              ? l10n.apAddFirstHeading
              : l10n.apAddMoreHeading,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey<String>('check_in_point_name'),
          controller: _name,
          enabled: !_busy,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          inputFormatters: AppInputFormatters.shortText,
          decoration: InputDecoration(
            labelText: l10n.apNameLabel,
            hintMaxLines: 2,
            hintText: l10n.apNameHint,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          l10n.apRadiusLabel,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            for (final r in radii)
              ChoiceChip(
                key: ValueKey<String>('check_in_point_radius_$r'),
                label: Text(
                  r == CheckInPointPanel.defaultRadius
                      ? l10n.apRadiusRecommended(r)
                      : l10n.apRadiusChip(r),
                ),
                selected: _radius == r,
                onSelected: _busy ? null : (_) => setState(() => _radius = r),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(l10n.apRadiusHint, style: _hint),
        const SizedBox(height: 14),
        if (editing == null) ...<Widget>[
          AppPrimaryButton(
            key: const ValueKey<String>('check_in_point_save_here_btn'),
            label: _busyLabel ?? l10n.apSaveHere,
            icon: Icons.my_location_rounded,
            onPressed: _busy
                ? null
                : () => unawaited(_save(useMyLocation: true)),
          ),
          const SizedBox(height: 6),
          Text(l10n.apSaveHereHint, style: _hint),
        ] else ...<Widget>[
          AppPrimaryButton(
            key: const ValueKey<String>('check_in_point_save_edit_btn'),
            label: _busyLabel ?? l10n.apSaveEdit,
            icon: Icons.check_rounded,
            onPressed: _busy ? null : () => unawaited(_save()),
          ),
          const SizedBox(height: 8),
          AppSecondaryButton(
            key: const ValueKey<String>('check_in_point_move_btn'),
            label: l10n.apMoveHere,
            icon: Icons.my_location_rounded,
            onPressed: _busy
                ? null
                : () => unawaited(_save(useMyLocation: true)),
          ),
          TextButton(
            key: const ValueKey<String>('check_in_point_cancel_edit_btn'),
            onPressed: _busy ? null : () => setState(_resetForm),
            child: Text(l10n.apCancelEdit),
          ),
        ],
        if (checkpoints.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Text(l10n.apFromCheckpoint, style: _hint),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              for (final c in checkpoints)
                ActionChip(
                  key: ValueKey<String>('check_in_point_from_${c.id}'),
                  avatar: const Icon(Icons.place_outlined, size: 16),
                  label: Text(c.name),
                  onPressed: _busy ? null : () => unawaited(_useCheckpoint(c)),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _history(BuildContext context) {
    final l10n = context.l10n;
    final logs = _logs;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const ValueKey<String>('check_in_point_history'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        onExpansionChanged: (open) {
          if (open) unawaited(_loadLogs());
        },
        title: Text(
          l10n.apHistory,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(l10n.apHistoryHint, style: _hint),
        children: <Widget>[
          if (logs == null && _logsError == null)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (logs == null)
            Text(_logsError!, style: _hint)
          else if (logs.isEmpty)
            Text(l10n.apHistoryEmpty, style: _hint)
          else
            for (final log in logs) _logRow(l10n, log),
        ],
      ),
    );
  }

  Widget _logRow(AppLocalizations l10n, CheckInLocationLog log) {
    final (String label, SemanticTone tone) = switch (log.code) {
      'OK' => (l10n.apLogOk, SemanticTone.success),
      'PERMIT' => (l10n.apLogPermit, SemanticTone.warning),
      'FAKE_GPS' => (l10n.apLogFake, SemanticTone.danger),
      'OUTSIDE_CHECK_IN_POINT' => (l10n.apLogOutside, SemanticTone.danger),
      'GPS_INACCURATE' => (l10n.apLogInaccurate, SemanticTone.neutral),
      'LOCATION_APP_OUTDATED' => (l10n.apLogOldApp, SemanticTone.neutral),
      _ => (l10n.apLogNoLocation, SemanticTone.neutral),
    };
    final details = <String>[
      if (log.createdAtUtc != null) _when(log.createdAtUtc!),
      ?log.shiftLabel,
      if (log.distanceMeters != null && log.pointName != null)
        l10n.apLogDistance(formatMeters(log.distanceMeters!), log.pointName!),
    ];
    return Padding(
      key: ValueKey<String>('check_in_log_${log.id}'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                log.guardName,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              StatusPill(label: label, tone: tone),
            ],
          ),
          Text(details.join(' · '), style: _hint),
          if (log.permitReason != null)
            Text(
              l10n.apLogPermitBy(log.permitByName ?? '-', log.permitReason!),
              style: _hint,
            ),
        ],
      ),
    );
  }
}

/// Permintaan izin absen di luar titik, di beranda pengurus. Satpam sedang
/// menunggu di pos, jadi daftar ini memuat ulang sendiri.
class CheckInPermitRequestsCard extends StatefulWidget {
  const CheckInPermitRequestsCard({super.key, required this.repository});

  final KomplekRepository repository;

  static bool canReview(KomplekRepository repository) =>
      repository.currentUser.canManageGuards;

  static const Duration refreshInterval = Duration(seconds: 30);

  @override
  State<CheckInPermitRequestsCard> createState() =>
      _CheckInPermitRequestsCardState();
}

class _CheckInPermitRequestsCardState extends State<CheckInPermitRequestsCard> {
  List<CheckInPermitRequest> _requests = const <CheckInPermitRequest>[];
  SupabaseRpcGateway? _rpc;
  bool _resolved = false;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  String? _busyId;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_resolved) return;
    _resolved = true;
    _rpc = _rpcOf(context, widget.repository);
    if (_rpc == null) return;
    unawaited(_load());
    _startTimer();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(_load());
        _startTimer();
      },
      onHide: () => _timer?.cancel(),
    );
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(
      CheckInPermitRequestsCard.refreshInterval,
      (_) => unawaited(_load()),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final res = await _rpc!.listCheckInPermits();
    final rows = res.valueOrNull;
    if (!mounted || rows == null || _busyId != null) return;
    setState(() => _requests = rows);
  }

  Future<void> _decide(CheckInPermitRequest r, {required bool approve}) async {
    if (_busyId != null) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _busyId = r.id;
      _error = null;
    });
    final res = await _rpc!.decideCheckInPermit(r.id, approve: approve);
    if (!mounted) return;
    setState(() {
      _busyId = null;
      _error = res.errorOrNull?.message;
      if (res.isSuccess) {
        _requests = _requests.where((x) => x.id != r.id).toList();
      }
    });
    if (res.isSuccess) {
      unawaited(HapticFeedback.mediumImpact());
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              approve
                  ? l10n.apPermitApproved(r.guardName)
                  : l10n.apPermitRejected(r.guardName),
            ),
          ),
        );
    }
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    if (_requests.isEmpty && _error == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final hint = TextStyle(
      fontSize: 14,
      color: AppColors.textSecondary,
      height: 1.4,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: AppSurfaceCard(
        key: const ValueKey<String>('check_in_permit_card'),
        padding: const EdgeInsets.all(16),
        borderColor: AppColors.warningText,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.apPermitCardTitle,
              style: TextStyle(
                fontFamily: AppTypography.displayFont,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(l10n.apPermitCardHint, style: hint),
            for (final r in _requests)
              Padding(
                key: ValueKey<String>('check_in_permit_${r.id}'),
                padding: const EdgeInsets.only(top: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '${r.guardName} · ${r.shiftLabel}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      r.distanceMeters != null && r.pointName != null
                          ? l10n.apLogDistance(
                              formatMeters(r.distanceMeters!),
                              r.pointName!,
                            )
                          : l10n.apLogNoLocation,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.warningText,
                      ),
                    ),
                    Text(l10n.apPermitReason(r.reason), style: hint),
                    if (r.requestedAtUtc != null)
                      Text(_when(r.requestedAtUtc!), style: hint),
                    if (r.canDecide)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          TextButton(
                            key: ValueKey<String>(
                              'check_in_permit_reject_${r.id}',
                            ),
                            onPressed: _busyId == null
                                ? () => unawaited(_decide(r, approve: false))
                                : null,
                            child: Text(l10n.reqReject),
                          ),
                          const SizedBox(width: 4),
                          FilledButton(
                            key: ValueKey<String>(
                              'check_in_permit_approve_${r.id}',
                            ),
                            onPressed: _busyId == null
                                ? () => unawaited(_decide(r, approve: true))
                                : null,
                            child: Text(l10n.apPermitAllow),
                          ),
                        ],
                      )
                    else
                      Text(l10n.apPermitOwn, style: hint),
                  ],
                ),
              ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(fontSize: 14, color: AppColors.dangerText),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/analytics_export_service.dart';
import 'package:jaga_komplek/data/services/share_service.dart';
import 'package:jaga_komplek/domain/engines/guard_analytics_engine.dart';
import 'package:jaga_komplek/domain/models/guard_analytics_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

class GuardAnalyticsView extends StatefulWidget {
  const GuardAnalyticsView({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  State<GuardAnalyticsView> createState() => _GuardAnalyticsViewState();
}

class _GuardAnalyticsViewState extends State<GuardAnalyticsView> {
  late DateTime _selectedMonth;
  String? _selectedGuardId;
  String _mode = 'Bandingkan'; // 'Rencana', 'Realita', 'Bandingkan'
  bool _isLoading = false;
  bool _initialized = false;
  String? _loadError;
  List<GuardShiftAnalyticsRow> _rawRows = const <GuardShiftAnalyticsRow>[];

  static const List<String> _monthNamesId = <String>[
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  String get _selectedMonthLabel =>
      '${_monthNamesId[_selectedMonth.month - 1]} ${_selectedMonth.year}';

  @override
  void initState() {
    super.initState();
    final now = widget.repository.nowWib;
    _selectedMonth = DateTime(now.year, now.month);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _loadAnalytics(fromDependencies: true);
    }
  }

  void _loadAnalytics({bool fromDependencies = false}) {
    final session = AppSessionScope.maybeOf(context);
    final rpc = session?.cloudAuth?.rpcGateway;

    if (rpc != null && !widget.repository.isDemoMode) {
      if (fromDependencies) {
        _isLoading = true;
        _loadError = null;
      } else {
        setState(() {
          _isLoading = true;
          _loadError = null;
        });
      }
      final requestedMonth = _selectedMonth;
      unawaited(() async {
        final res = await rpc.guardScheduleAnalytics(requestedMonth);
        if (!mounted || _selectedMonth != requestedMonth) return;
        setState(() {
          if (res.isSuccess) {
            _rawRows = res.valueOrNull!;
            _loadError = null;
          } else {
            _rawRows = const <GuardShiftAnalyticsRow>[];
            _loadError = res.errorOrNull?.message;
          }
          _isLoading = false;
        });
      }());
    } else {
      // Demo mode fallback
      final rows = _buildDemoRows();
      if (fromDependencies) {
        _rawRows = rows;
        _isLoading = false;
        _loadError = null;
      } else {
        setState(() {
          _rawRows = rows;
          _isLoading = false;
          _loadError = null;
        });
      }
    }
  }

  List<GuardShiftAnalyticsRow> _buildDemoRows() {
    final guards = widget.repository.guards;
    final now = widget.repository.nowWib;
    final days = DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0).day;
    final list = <GuardShiftAnalyticsRow>[];

    for (var day = 1; day <= days; day++) {
      final date = DateTime(_selectedMonth.year, _selectedMonth.month, day);
      if (date.isAfter(now)) continue;

      for (var i = 0; i < guards.length; i++) {
        final g = guards[i];
        final shiftCode = (day + i) % 3 == 0
            ? 'pagi'
            : ((day + i) % 3 == 1 ? 'siang' : 'malam');
        final isAttended = day % 7 != 0;
        final isLate = day % 5 == 0;
        final status = !isAttended ? 'bolos' : (isLate ? 'telat' : 'hadir');

        list.add(
          GuardShiftAnalyticsRow(
            guardId: g.id,
            guardName: g.fullName,
            guardType: g.guardType == GuardType.permanent
                ? 'permanent'
                : 'reserve',
            shiftDate: date,
            shiftCode: shiftCode,
            shiftLabel: 'Shift ${shiftCode.toUpperCase()}',
            planned: true,
            attendedFraction: isAttended ? 1.0 : 0.0,
            isSubstitute: false,
            loginAtWib: isAttended
                ? date.add(
                    Duration(
                      hours: shiftCode == 'pagi'
                          ? 6
                          : (shiftCode == 'siang' ? 14 : 22),
                      minutes: isLate ? 20 : 0,
                    ),
                  )
                : null,
            lateMinutes: isLate ? 20 : 0,
            status: status,
            roundsExpected: 4,
            roundsValid: isAttended ? 4 : 0,
            roundsMissed: isAttended ? 0 : 4,
            checkpointPhotosExpected: 12,
            checkpointPhotosDone: isAttended ? 12 : 0,
            tasksAssigned: 1,
            tasksDone: isAttended ? 1 : 0,
          ),
        );
      }
    }
    return list;
  }

  void _exportExcel() {
    final summaries = GuardAnalyticsEngine.aggregateGuardSummaries(_rawRows);
    final bytes = AnalyticsExportService.createAnalyticsExcel(
      complexName: widget.repository.config.complexName,
      month: _selectedMonth,
      summaries: summaries,
      rows: _rawRows,
    );

    final monthStr =
        '${_selectedMonth.year}-${_selectedMonth.month.toString().padLeft(2, "0")}';
    unawaited(
      ShareService.shareBytes(
        bytes: bytes,
        fileName: 'analitik-satpam-$monthStr.xlsx',
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        subject: 'Analitik Satpam $monthStr',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredRows = _selectedGuardId == null
        ? _rawRows
        : _rawRows.where((r) => r.guardId == _selectedGuardId).toList();
    final summaries = GuardAnalyticsEngine.aggregateGuardSummaries(
      filteredRows,
    );
    final dailyPoints = GuardAnalyticsEngine.aggregateDailyPoints(
      filteredRows,
      _selectedMonth.year,
      _selectedMonth.month,
    );

    int totalPlan = 0;
    double totalReal = 0;
    int totalLate = 0;
    int totalAbsent = 0;
    int totalMissedPhotos = 0;

    for (final s in summaries) {
      totalPlan += s.totalPlannedShifts;
      totalReal += s.totalActualShifts;
      totalLate += s.countLate;
      totalAbsent += s.countAbsent;
      totalMissedPhotos += s.missedPhotos;
    }

    final attendanceRate = totalPlan > 0
        ? ((totalReal / totalPlan) * 100).clamp(0, 100).toStringAsFixed(0)
        : '100';

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Month picker & Export
          Row(
            children: <Widget>[
              IconButton(
                visualDensity: const VisualDensity(horizontal: -2),
                icon: const Icon(Icons.chevron_left),
                onPressed: () {
                  setState(() {
                    _selectedMonth = DateTime(
                      _selectedMonth.year,
                      _selectedMonth.month - 1,
                    );
                  });
                  _loadAnalytics();
                },
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _selectedMonthLabel,
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: AppTypography.displayFont,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              IconButton(
                visualDensity: const VisualDensity(horizontal: -2),
                icon: const Icon(Icons.chevron_right),
                onPressed: () {
                  setState(() {
                    _selectedMonth = DateTime(
                      _selectedMonth.year,
                      _selectedMonth.month + 1,
                    );
                  });
                  _loadAnalytics();
                },
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const Key('analytics_export_excel_btn'),
                onPressed: _exportExcel,
                icon: const Icon(Icons.table_chart_outlined, size: 18),
                label: const Text('Export Excel'),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Filter guard chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                FilterChip(
                  label: const Text('Semua Satpam'),
                  labelStyle: AppButtonStyles.buttonText(fontSize: 14).copyWith(
                    color: _selectedGuardId == null
                        ? AppColors.onPrimary
                        : AppColors.textPrimary,
                  ),
                  selected: _selectedGuardId == null,
                  onSelected: (_) => setState(() => _selectedGuardId = null),
                ),
                const SizedBox(width: 8),
                for (final g in widget.repository.guards) ...<Widget>[
                  FilterChip(
                    label: Text(g.fullName),
                    labelStyle: AppButtonStyles.buttonText(fontSize: 14)
                        .copyWith(
                          color: _selectedGuardId == g.id
                              ? AppColors.onPrimary
                              : AppColors.textPrimary,
                        ),
                    selected: _selectedGuardId == g.id,
                    onSelected: (_) => setState(() => _selectedGuardId = g.id),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (_isLoading)
            const Center(child: CircularProgressIndicator())
          else if (_loadError != null)
            AppSurfaceCard(
              borderColor: AppColors.dangerBorder,
              backgroundColor: AppColors.dangerCard,
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.error_outline_rounded,
                    color: AppColors.dangerText,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _loadError!,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.dangerText,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _loadAnalytics,
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
            )
          else ...<Widget>[
            // Summary Cards Grid
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(
                    child: _SummaryStatCard(
                      title: 'Rencana / Realita',
                      value: '$totalPlan / ${totalReal.toStringAsFixed(1)}',
                      subtext: 'Kehadiran $attendanceRate%',
                      tone: SemanticTone.neutral,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _SummaryStatCard(
                      title: 'Telat / Bolos',
                      value: '$totalLate / $totalAbsent',
                      subtext: 'Shift terlambat / tidak hadir',
                      tone: totalAbsent > 0
                          ? SemanticTone.danger
                          : SemanticTone.warning,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _SummaryStatCard(
                      title: 'Foto Gang Kurang',
                      value: '$totalMissedPhotos',
                      subtext: 'Poin foto tidak lengkap',
                      tone: totalMissedPhotos > 0
                          ? SemanticTone.warning
                          : SemanticTone.success,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Mode Toggle
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  'Tabel Keadilan Shift',
                  style: TextStyle(
                    fontFamily: AppTypography.displayFont,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const <ButtonSegment<String>>[
                    ButtonSegment<String>(
                      value: 'Rencana',
                      label: Text('Plan'),
                    ),
                    ButtonSegment<String>(
                      value: 'Realita',
                      label: Text('Real'),
                    ),
                    ButtonSegment<String>(
                      value: 'Bandingkan',
                      label: Text('Bandingkan'),
                    ),
                  ],
                  selected: <String>{_mode},
                  onSelectionChanged: (set) =>
                      setState(() => _mode = set.first),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Fairness Table
            AppSurfaceCard(
              padding: EdgeInsets.zero,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _FairnessTable(summaries: summaries, mode: _mode),
              ),
            ),
            const SizedBox(height: 24),

            // Daily Chart Header
            Text(
              'Grafik Kehadiran Harian',
              style: TextStyle(
                fontFamily: AppTypography.displayFont,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            _DailyStackedChart(
              points: dailyPoints,
              onTapDay: (dayPoint) => _showDayDetail(context, dayPoint),
            ),
          ],
        ],
      ),
    );
  }

  void _showDayDetail(BuildContext context, DailyAnalyticsPoint point) {
    final dayRows = _rawRows
        .where(
          (r) =>
              (_selectedGuardId == null || r.guardId == _selectedGuardId) &&
              r.shiftDate.year == point.date.year &&
              r.shiftDate.month == point.date.month &&
              r.shiftDate.day == point.date.day,
        )
        .toList();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Rincian Shift ${WibDateTime.formatDayMonthYear(point.date)}',
                  style: TextStyle(
                    fontFamily: AppTypography.displayFont,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                if (dayRows.isEmpty)
                  const Text('Tidak ada catatan shift di tanggal ini.')
                else
                  for (final r in dayRows) ...<Widget>[
                    AppSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              Text(
                                '${r.shiftLabel} · ${r.guardName}',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              StatusPill(
                                label: r.status.toUpperCase(),
                                tone: r.status == 'hadir'
                                    ? SemanticTone.success
                                    : (r.status == 'telat'
                                          ? SemanticTone.warning
                                          : SemanticTone.danger),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Telat: ${r.lateMinutes} m · Ronde: ${r.roundsValid}/${r.roundsExpected} · Foto: ${r.checkpointPhotosDone}/${r.checkpointPhotosExpected} · Tugas: ${r.tasksDone}/${r.tasksAssigned}',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryStatCard extends StatelessWidget {
  const _SummaryStatCard({
    required this.title,
    required this.value,
    required this.subtext,
    required this.tone,
  });

  final String title;
  final String value;
  final String subtext;
  final SemanticTone tone;

  @override
  Widget build(BuildContext context) {
    return AppSurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontFamily: AppTypography.displayFont,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtext,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _FairnessTable extends StatelessWidget {
  const _FairnessTable({required this.summaries, required this.mode});

  final List<GuardMonthlySummary> summaries;
  final String mode;

  @override
  Widget build(BuildContext context) {
    if (summaries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Tidak ada data analitik.'),
      );
    }

    return DataTable(
      columnSpacing: 18,
      horizontalMargin: 14,
      headingRowHeight: 40,
      columns: const <DataColumn>[
        DataColumn(label: Text('Nama Satpam')),
        DataColumn(label: Text('Pagi')),
        DataColumn(label: Text('Siang')),
        DataColumn(label: Text('Malam')),
        DataColumn(label: Text('Total Shift')),
        DataColumn(label: Text('Total Jam')),
        DataColumn(label: Text('Hadir')),
        DataColumn(label: Text('Telat')),
        DataColumn(label: Text('Bolos')),
        DataColumn(label: Text('Foto Gang Kurang')),
      ],
      rows: <DataRow>[
        for (final s in summaries)
          DataRow(
            cells: <DataCell>[
              DataCell(
                Text(
                  s.guardName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              DataCell(
                Text(
                  mode == 'Rencana'
                      ? '${s.plannedPagi}'
                      : (mode == 'Realita'
                            ? '${s.actualPagi}'
                            : '${s.plannedPagi}/${s.actualPagi}'),
                ),
              ),
              DataCell(
                Text(
                  mode == 'Rencana'
                      ? '${s.plannedSiang}'
                      : (mode == 'Realita'
                            ? '${s.actualSiang}'
                            : '${s.plannedSiang}/${s.actualSiang}'),
                ),
              ),
              DataCell(
                Text(
                  mode == 'Rencana'
                      ? '${s.plannedMalam}'
                      : (mode == 'Realita'
                            ? '${s.actualMalam}'
                            : '${s.plannedMalam}/${s.actualMalam}'),
                ),
              ),
              DataCell(
                Text(
                  '${s.totalPlannedShifts} / ${s.totalActualShifts.toStringAsFixed(1)}',
                ),
              ),
              DataCell(Text('${s.totalHoursOnDuty.toStringAsFixed(0)} jam')),
              DataCell(Text('${s.countPresent}')),
              DataCell(
                Text(
                  '${s.countLate}',
                  style: TextStyle(
                    color: s.countLate > 0 ? AppColors.warningText : null,
                    fontWeight: s.countLate > 0 ? FontWeight.w700 : null,
                  ),
                ),
              ),
              DataCell(
                Text(
                  '${s.countAbsent}',
                  style: TextStyle(
                    color: s.countAbsent > 0 ? AppColors.dangerText : null,
                    fontWeight: s.countAbsent > 0 ? FontWeight.w700 : null,
                  ),
                ),
              ),
              DataCell(
                Text(
                  '${s.missedPhotos}',
                  style: TextStyle(
                    color: s.missedPhotos > 0 ? AppColors.warningText : null,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _DailyStackedChart extends StatelessWidget {
  const _DailyStackedChart({required this.points, required this.onTapDay});

  final List<DailyAnalyticsPoint> points;
  final ValueChanged<DailyAnalyticsPoint> onTapDay;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();

    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            height: 120,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                for (final p in points)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => onTapDay(p),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: <Widget>[
                            if (p.countMissedPhotos > 0)
                              Container(
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: AppColors.warningText,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            const SizedBox(height: 2),
                            Container(
                              height: ((p.countPresent + p.countLate) * 15.0)
                                  .clamp(6.0, 80.0),
                              decoration: BoxDecoration(
                                color: p.countAbsent > 0
                                    ? AppColors.dangerText
                                    : (p.countLate > 0
                                          ? AppColors.warningText
                                          : AppColors.successText),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${p.date.day}',
                              style: TextStyle(
                                fontSize: 9,
                                color: AppColors.textSecondary,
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
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              _LegendDot(color: AppColors.successText, label: 'Hadir'),
              const SizedBox(width: 12),
              _LegendDot(color: AppColors.warningText, label: 'Telat'),
              const SizedBox(width: 12),
              _LegendDot(color: AppColors.dangerText, label: 'Bolos'),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}

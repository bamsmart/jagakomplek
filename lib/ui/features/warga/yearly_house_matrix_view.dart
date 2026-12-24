import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/legacy_migration_backend.dart';
import 'package:jaga_komplek/domain/models/legacy_migration_models.dart';

/// "Matriks Tahunan" (ML-23, W11): every house × Jan..Des as status icons,
/// read-only and without any Rupiah amount. The twelve month columns always
/// fit the screen width, so the house column never scrolls away.
class YearlyHouseMatrix extends StatefulWidget {
  const YearlyHouseMatrix({
    super.key,
    required this.repository,
    required this.backend,
  });

  final KomplekRepository repository;
  final LegacyMigrationBackend backend;

  @override
  State<YearlyHouseMatrix> createState() => _YearlyHouseMatrixState();
}

class _MatrixHouse {
  _MatrixHouse(this.houseId, this.block, this.number);

  final String houseId;
  final String block;
  final String number;
  final Map<int, YearlyHouseStatusRow> months = <int, YearlyHouseStatusRow>{};

  String get label => '$block$number';
}

class _YearlyHouseMatrixState extends State<YearlyHouseMatrix> {
  late int _year;
  String? _block;
  String _query = '';
  bool _loading = true;
  String? _error;
  List<_MatrixHouse> _houses = const <_MatrixHouse>[];
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _year = widget.repository.currentBillingMonth.year;
    _load();
  }

  List<int> get _years {
    final now = widget.repository.currentBillingMonth.year;
    final set = <int>{...widget.repository.billingYearsForComplex(), now};
    return set.toList()..sort();
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await widget.backend.yearlyMatrix(_year);
    // A later year pick wins over a slower earlier answer.
    if (!mounted || seq != _loadSeq) return;
    switch (res) {
      case AppSuccess(:final value):
        final byHouse = <String, _MatrixHouse>{};
        final order = <_MatrixHouse>[];
        for (final r in value) {
          if (r.month.year != _year) continue;
          final h = byHouse.putIfAbsent(r.houseId, () {
            final created = _MatrixHouse(r.houseId, r.block, r.number);
            order.add(created);
            return created;
          });
          h.months[r.month.month] = r;
        }
        // Natural order (A-2 before A-10); the server sorts numbers as text.
        order.sort((a, b) {
          final c = a.block.compareTo(b.block);
          if (c != 0) return c;
          final na = int.tryParse(a.number);
          final nb = int.tryParse(b.number);
          if (na != null && nb != null && na != nb) return na.compareTo(nb);
          return a.number.compareTo(b.number);
        });
        setState(() {
          _houses = order;
          _loading = false;
        });
      case AppFailure(:final error):
        setState(() {
          _loading = false;
          _error = error.message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final myHouseId = widget.repository.currentHouse.id;
    final blocks = <String>{for (final h in _houses) h.block}.toList()..sort();
    final q = _query.trim().toUpperCase().replaceAll(' ', '');
    final visible = <_MatrixHouse>[
      for (final h in _houses)
        if ((_block == null || h.block == _block) &&
            (q.isEmpty || h.label.toUpperCase().contains(q)))
          h,
    ];
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          l10n.lmMatrixHint,
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            DropdownButton<int>(
              key: const ValueKey<String>('matrix_year_picker'),
              value: _year,
              items: <DropdownMenuItem<int>>[
                for (final y in _years)
                  DropdownMenuItem<int>(value: y, child: Text('$y')),
              ],
              onChanged: (y) {
                if (y == null || y == _year) return;
                setState(() => _year = y);
                _load();
              },
            ),
            DropdownButton<String?>(
              key: const ValueKey<String>('matrix_block_picker'),
              value: _block,
              items: <DropdownMenuItem<String?>>[
                DropdownMenuItem<String?>(child: Text(l10n.lmMatrixAllBlocks)),
                for (final b in blocks)
                  DropdownMenuItem<String?>(value: b, child: Text(b)),
              ],
              onChanged: (b) => setState(() => _block = b),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey<String>('matrix_search_field'),
          onChanged: (v) => setState(() => _query = v),
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            hintText: l10n.lmMatrixSearch,
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        _Legend(l10n: l10n),
        const SizedBox(height: 8),
      ],
    );
    // Judul dan saringan ikut tergulir, supaya daftarnya tetap terbaca saat HP
    // miring, papan ketik terbuka, atau hurufnya besar.
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14);
        final labelW = math.max(56.0, scale * 4.2);
        final cell = ((constraints.maxWidth - labelW - 1) / 12)
            .floorToDouble()
            .clamp(12.0, 40.0);
        final rowH = math.max(cell, scale * 1.6);
        return CustomScrollView(
          key: const ValueKey<String>('matrix_list'),
          slivers: <Widget>[
            SliverToBoxAdapter(child: header),
            if (_loading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              )
            else if (_error != null)
              SliverToBoxAdapter(
                child: Column(
                  children: <Widget>[
                    Text(
                      l10n.lmMatrixLoadFailed,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                    TextButton(
                      key: const ValueKey<String>('matrix_retry_btn'),
                      onPressed: _load,
                      child: Text(l10n.retry),
                    ),
                  ],
                ),
              )
            else if (visible.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    l10n.lmMatrixEmpty,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              )
            else
              SliverFixedExtentList.builder(
                itemCount: visible.length + 1,
                itemExtent: rowH + 4,
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return _HeaderRow(labelW: labelW, cell: cell);
                  }
                  final h = visible[i - 1];
                  return _HouseRow(
                    house: h,
                    year: _year,
                    currentMonth: widget.repository.currentBillingMonth,
                    labelW: labelW,
                    cell: cell,
                    isMine: h.houseId == myHouseId,
                    l10n: l10n,
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

(Color, IconData) _styleOf(YearlyHouseStatus s) => switch (s) {
  YearlyHouseStatus.paid => (AppColors.successText, Icons.check_circle),
  YearlyHouseStatus.paidLegacy => (
    AppColors.successText,
    Icons.check_circle_outline,
  ),
  YearlyHouseStatus.pending => (AppColors.warningText, Icons.schedule),
  YearlyHouseStatus.underpaid => (AppColors.warningText, Icons.adjust),
  YearlyHouseStatus.unpaid => (AppColors.dangerText, Icons.cancel),
  YearlyHouseStatus.exempt => (
    AppColors.textSecondary,
    Icons.remove_circle_outline,
  ),
  YearlyHouseStatus.none => (AppColors.border, Icons.circle_outlined),
};

String _labelOf(AppLocalizations l10n, YearlyHouseStatus s) => switch (s) {
  YearlyHouseStatus.paid => l10n.lmLegendPaid,
  YearlyHouseStatus.paidLegacy => l10n.lmBadgePrepaid,
  YearlyHouseStatus.pending => l10n.lmLegendPending,
  YearlyHouseStatus.underpaid => l10n.lmLegendPartial,
  YearlyHouseStatus.unpaid => l10n.lmLegendUnpaid,
  YearlyHouseStatus.exempt => l10n.lmLegendExempt,
  YearlyHouseStatus.none => l10n.lmLegendNone,
};

class _Legend extends StatelessWidget {
  const _Legend({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      key: const ValueKey<String>('matrix_legend'),
      spacing: 12,
      runSpacing: 4,
      children: <Widget>[
        for (final s in YearlyHouseStatus.values)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(_styleOf(s).$2, size: 16, color: _styleOf(s).$1),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  _labelOf(l10n, s),
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.labelW, required this.cell});

  final double labelW;
  final double cell;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        SizedBox(width: labelW),
        for (var m = 1; m <= 12; m++)
          SizedBox(
            width: cell,
            child: Text(
              BillingMonth(2000, m).shortName.characters.first,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppColors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

class _HouseRow extends StatelessWidget {
  const _HouseRow({
    required this.house,
    required this.year,
    required this.currentMonth,
    required this.labelW,
    required this.cell,
    required this.isMine,
    required this.l10n,
  });

  final _MatrixHouse house;
  final int year;

  /// Bills are issued up to 12 months ahead; a month that has not started
  /// yet is not owed, so it never shows as red "Belum bayar".
  final BillingMonth currentMonth;
  final double labelW;
  final double cell;
  final bool isMine;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey<String>('matrix_row_${house.houseId}'),
      margin: const EdgeInsets.only(bottom: 4),
      foregroundDecoration: isMine
          ? BoxDecoration(
              border: Border.all(color: AppColors.primary, width: 1.5),
              borderRadius: BorderRadius.circular(AppSpacing.r(8)),
            )
          : null,
      child: Row(
        children: <Widget>[
          SizedBox(
            width: labelW,
            child: Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                house.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  fontFeatures: AppTypography.tabular,
                  color: isMine ? AppColors.primary : AppColors.textPrimary,
                ),
              ),
            ),
          ),
          for (var m = 1; m <= 12; m++) _cellFor(_statusFor(m), m),
        ],
      ),
    );
  }

  YearlyHouseStatus _statusFor(int m) {
    final s = house.months[m]?.status ?? YearlyHouseStatus.none;
    if (s.isOwed && BillingMonth(year, m).isAfter(currentMonth)) {
      return YearlyHouseStatus.none;
    }
    return s;
  }

  Widget _cellFor(YearlyHouseStatus status, int m) {
    final (color, icon) = _styleOf(status);
    return Semantics(
      label:
          '${house.label} ${BillingMonth(year, m).label}: '
          '${_labelOf(l10n, status)}',
      excludeSemantics: true,
      child: SizedBox(
        key: ValueKey<String>('matrix_cell_${house.houseId}_$m'),
        width: cell,
        child: Icon(icon, size: math.min(cell * 0.8, 20), color: color),
      ),
    );
  }
}

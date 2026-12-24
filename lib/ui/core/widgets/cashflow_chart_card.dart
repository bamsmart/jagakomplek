import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/domain/engines/cashflow_analytics_engine.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';

/// Visual grouped-bar + cash-balance line chart with automatic cash-flow
/// anomaly detection (`#7`). Zero third-party chart dependencies.
class CashflowChartCard extends StatefulWidget {
  const CashflowChartCard({super.key, required this.report, this.title});

  final CashflowReport report;
  final String? title;

  @override
  State<CashflowChartCard> createState() => _CashflowChartCardState();
}

class _CashflowChartCardState extends State<CashflowChartCard> {
  late int _selectedIndex = math.max(0, widget.report.points.length - 1);

  @override
  void didUpdateWidget(covariant CashflowChartCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedIndex >= widget.report.points.length) {
      _selectedIndex = math.max(0, widget.report.points.length - 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.current;
    final points = widget.report.points;
    if (points.isEmpty) return const SizedBox.shrink();
    final selected = points[_selectedIndex.clamp(0, points.length - 1)];

    return AppSurfaceCard(
      key: const ValueKey<String>('cashflow_chart_card'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  widget.title ?? s.cashflowChartTitle,
                  style: AppTypography.title(16, weight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(
                label: widget.report.hasAnomalies
                    ? s.cashflowAlertBadge(widget.report.anomalies.length)
                    : s.cashflowHealthyBadge,
                tone: widget.report.hasAnomalies
                    ? SemanticTone.warning
                    : SemanticTone.success,
                icon: widget.report.hasAnomalies
                    ? Icons.warning_amber_rounded
                    : Icons.verified_outlined,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            s.cashflowTapMonthHint,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: <Widget>[
              _LegendItem(color: AppColors.successText, label: s.cashInLabel),
              _LegendItem(color: AppColors.dangerCard, label: s.cashOutLabel),
              _LegendItem(
                color: AppColors.balanceLine,
                label: s.cashBalanceLabel,
                isLine: true,
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 168,
            width: double.infinity,
            child: CustomPaint(
              painter: _CashflowPainter(
                points: points,
                selectedIndex: _selectedIndex,
                incomeColor: AppColors.successText,
                expenseColor: AppColors.dangerCard,
                balanceColor: AppColors.balanceLine,
                gridColor: AppColors.border,
                highlightColor: AppColors.primarySoft,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: List<Widget>.generate(points.length, (i) {
              final active = i == _selectedIndex;
              return Expanded(
                child: InkWell(
                  key: ValueKey<String>('cashflow_month_btn_$i'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _selectedIndex = i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: active ? AppColors.primarySoft : null,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      points[i].month.shortName.split(' ').first,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        color: active
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  s.cashflowSummaryMonth(selected.month.fullName),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _MetricCol(
                        label: s.cashInShort,
                        value: RupiahFormatter.formatCompact(
                          selected.incomeIdr,
                        ),
                        color: AppColors.successText,
                      ),
                    ),
                    Expanded(
                      child: _MetricCol(
                        label: s.cashOutShort,
                        value: RupiahFormatter.formatCompact(
                          selected.expenseIdr,
                        ),
                        color: AppColors.dangerText,
                      ),
                    ),
                    Expanded(
                      child: _MetricCol(
                        label: s.cashBalanceLabel,
                        value: RupiahFormatter.formatCompact(
                          selected.endingBalanceIdr,
                        ),
                        color: AppColors.balanceLine,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (widget.report.hasAnomalies) ...<Widget>[
            const SizedBox(height: 12),
            for (final anomaly in widget.report.anomalies)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: anomaly.severity == CashflowAnomalySeverity.critical
                        ? AppColors.dangerBg
                        : AppColors.warningBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color:
                          anomaly.severity == CashflowAnomalySeverity.critical
                          ? AppColors.dangerBorderSoft
                          : AppColors.warningBorder,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        anomaly.severity == CashflowAnomalySeverity.critical
                            ? Icons.error_outline_rounded
                            : Icons.warning_amber_rounded,
                        size: 18,
                        color:
                            anomaly.severity == CashflowAnomalySeverity.critical
                            ? AppColors.dangerText
                            : AppColors.warningText,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              anomaly.title,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color:
                                    anomaly.severity ==
                                        CashflowAnomalySeverity.critical
                                    ? AppColors.dangerText
                                    : AppColors.warningText,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              anomaly.detail,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    this.isLine = false,
  });

  final Color color;
  final String label;
  final bool isLine;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: isLine ? 14 : 10,
          height: isLine ? 3 : 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _MetricCol extends StatelessWidget {
  const _MetricCol({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(value, style: AppTypography.amount(fontSize: 14, color: color)),
      ],
    );
  }
}

class _CashflowPainter extends CustomPainter {
  const _CashflowPainter({
    required this.points,
    required this.selectedIndex,
    required this.incomeColor,
    required this.expenseColor,
    required this.balanceColor,
    required this.gridColor,
    required this.highlightColor,
  });

  final List<CashflowMonthPoint> points;
  final int selectedIndex;
  final Color incomeColor;
  final Color expenseColor;
  final Color balanceColor;
  final Color gridColor;
  final Color highlightColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    const topPad = 12.0;
    const bottomPad = 8.0;
    final chartH = math.max(1.0, size.height - topPad - bottomPad);
    final slotW = size.width / points.length;

    var maxBar = 1;
    var maxBal = 1;
    for (final p in points) {
      maxBar = math.max(maxBar, math.max(p.incomeIdr, p.expenseIdr));
      maxBal = math.max(maxBal, p.endingBalanceIdr);
    }
    // Keep scale unified when balance is within 3x of bars; otherwise normalize
    // the balance line cleanly onto the upper 85% band so both remain legible.
    final barScaleMax = math.max(maxBar.toDouble(), 1.0);
    final balScaleMax = math.max(maxBal.toDouble(), 1.0);

    // Subtle horizontal gridlines
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.65)
      ..strokeWidth = 1;
    for (var g = 0; g <= 3; g++) {
      final y = topPad + chartH * (g / 3);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Selected column highlight
    if (selectedIndex >= 0 && selectedIndex < points.length) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          selectedIndex * slotW + 2,
          topPad - 4,
          slotW - 4,
          chartH + 8,
        ),
        const Radius.circular(8),
      );
      canvas.drawRRect(
        rect,
        Paint()..color = highlightColor.withValues(alpha: 0.55),
      );
    }

    final incomePaint = Paint()..color = incomeColor;
    final expensePaint = Paint()..color = expenseColor;
    final barW = math.min(14.0, (slotW - 14) / 2).clamp(4.0, 14.0);
    final linePoints = <Offset>[];

    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final cx = i * slotW + slotW / 2;

      final incH = (p.incomeIdr / barScaleMax) * chartH * 0.78;
      final expH = (p.expenseIdr / barScaleMax) * chartH * 0.78;
      final baseY = topPad + chartH;

      if (incH > 0) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(cx - barW - 1.5, baseY - incH, barW, incH),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          incomePaint,
        );
      }
      if (expH > 0) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(cx + 1.5, baseY - expH, barW, expH),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          expensePaint,
        );
      }

      final balY =
          topPad + chartH - ((p.endingBalanceIdr / balScaleMax) * chartH * 0.9);
      linePoints.add(Offset(cx, balY));
    }

    // Draw cash balance line
    if (linePoints.length >= 2) {
      final path = Path()..moveTo(linePoints.first.dx, linePoints.first.dy);
      for (var i = 1; i < linePoints.length; i++) {
        path.lineTo(linePoints[i].dx, linePoints[i].dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = balanceColor
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Draw nodes on cash line
    for (var i = 0; i < linePoints.length; i++) {
      final pt = linePoints[i];
      final isSel = i == selectedIndex;
      canvas.drawCircle(pt, isSel ? 5.5 : 3.5, Paint()..color = balanceColor);
      canvas.drawCircle(pt, isSel ? 2.5 : 1.5, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _CashflowPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.selectedIndex != selectedIndex;
  }
}

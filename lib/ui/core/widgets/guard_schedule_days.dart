import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';

/// Who guards which shift on each day, read from the published schedule.
///
/// Shared by the committee's weekly schedule and the residents' "today and
/// tomorrow" card, so both always show the same data.
class GuardScheduleDays extends StatelessWidget {
  const GuardScheduleDays({
    super.key,
    required this.repository,
    required this.firstDay,
    required this.dayCount,
    this.dayLabel,
    this.onSlotTap,
  });

  final KomplekRepository repository;

  /// First day shown (only its year, month and day are used).
  final DateTime firstDay;
  final int dayCount;

  /// Optional custom label per day (for example "Hari ini").
  final String Function(DateTime day)? dayLabel;

  /// Committee only: tap a published slot to put another guard on it.
  final void Function(ShiftAssignment slot)? onSlotTap;

  static const List<String> _weekdays = <String>[
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];

  static const List<String> _months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  /// "Kamis, 10 Des".
  static String formatDay(DateTime day) =>
      '${_weekdays[day.weekday - 1]}, ${day.day} ${_months[day.month - 1]}';

  /// Active shifts in day order (Pagi, Siang, Malam).
  static List<ShiftConfig> shiftsInOrder(KomplekRepository repo) =>
      List<ShiftConfig>.of(repo.shiftConfigs)
        ..sort((a, b) => a.code.index.compareTo(b.code.index));

  /// The published slot for [day] and [code], if any.
  static ShiftAssignment? slotFor(
    KomplekRepository repo,
    DateTime day,
    ShiftCode code,
  ) {
    for (final a in repo.shiftAssignments) {
      final d = a.shiftDateWib;
      if (a.isPublished &&
          d.year == day.year &&
          d.month == day.month &&
          d.day == day.day &&
          a.shiftConfig.code == code) {
        return a;
      }
    }
    return null;
  }

  /// The guard's name on [slot], or why the slot has none.
  static String guardNameFor(KomplekRepository repo, ShiftAssignment? slot) {
    if (slot == null) return 'Belum dijadwalkan';
    if (slot.isWeeklyOffSlot && slot.guardId == null) return 'Libur, kosong';
    final id = slot.guardId;
    if (id == null) return 'Kosong';
    for (final g in repo.guards) {
      if (g.id == id) return g.fullName;
    }
    return 'Satpam';
  }

  @override
  Widget build(BuildContext context) {
    final shifts = shiftsInOrder(repository);
    final start = DateTime.utc(firstDay.year, firstDay.month, firstDay.day);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          context.l10n.hoursInZone(WibDateTime.zone),
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < dayCount; i++) ...<Widget>[
          if (i > 0) const Divider(height: 18),
          Builder(
            builder: (context) {
              final day = start.add(Duration(days: i));
              final key =
                  '${day.year}-${day.month.toString().padLeft(2, '0')}-'
                  '${day.day.toString().padLeft(2, '0')}';
              return Column(
                key: ValueKey<String>('schedule_day_$key'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    dayLabel?.call(day) ?? formatDay(day),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final s in shifts)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 8,
                        children: <Widget>[
                          SizedBox(
                            width: MediaQuery.textScalerOf(context).scale(148),
                            child: Text(
                              '${s.label} ${s.timeRange}',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Builder(
                              builder: (context) {
                                final slot = slotFor(repository, day, s.code);
                                final missing =
                                    slot == null || slot.guardId == null;
                                final tap = onSlotTap;
                                final editable =
                                    tap != null &&
                                    slot != null &&
                                    repository.nowWib.isBefore(slot.endWib);
                                final label = Text(
                                  guardNameFor(repository, slot),
                                  key: ValueKey<String>(
                                    'schedule_slot_${key}_${s.code.name}',
                                  ),
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: missing
                                        ? FontWeight.w500
                                        : FontWeight.w700,
                                    color: missing
                                        ? AppColors.warningText
                                        : AppColors.textPrimary,
                                  ),
                                );
                                if (!editable) return label;
                                return InkWell(
                                  key: ValueKey<String>(
                                    'schedule_slot_tap_${key}_${s.code.name}',
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () => tap(slot),
                                  child: Row(
                                    children: <Widget>[
                                      Flexible(child: label),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.edit_outlined,
                                        size: 14,
                                        color: AppColors.textSecondary,
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

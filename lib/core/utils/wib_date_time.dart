import 'package:flutter/foundation.dart';

/// Immutable year-month identifier used across billing, schedules, and payslips.
@immutable
class BillingMonth implements Comparable<BillingMonth> {
  const BillingMonth(this.year, this.month)
    : assert(month >= 1 && month <= 12, 'Bulan harus 1–12');

  /// Converts a real system/UTC [DateTime] to WIB before extracting the month.
  ///
  /// For timestamps that are ALREADY WIB wall-clock (e.g. `repo.nowWib` or
  /// `WibDateTime.wib(...)`), use [BillingMonth.fromWib] so the +7h offset is
  /// never applied twice.
  factory BillingMonth.fromDateTime(DateTime dt) {
    final wib = WibDateTime.toWib(dt);
    return BillingMonth(wib.year, wib.month);
  }

  /// Extracts year & month directly from a WIB wall-clock [DateTime]
  /// (such as `repo.nowWib` or `WibDateTime.wib(...)`) without re-shifting +7h.
  factory BillingMonth.fromWib(DateTime wibWallTime) {
    return BillingMonth(wibWallTime.year, wibWallTime.month);
  }

  factory BillingMonth.fromIso(String iso) {
    final parts = iso.split('-');
    if (parts.length < 2) {
      throw FormatException('Format bulan tidak valid: $iso');
    }
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    if (month < 1 || month > 12) {
      throw FormatException('Bulan harus 1–12: $iso');
    }
    return BillingMonth(year, month);
  }

  final int year;
  final int month;

  static const List<String> _shortMonths = [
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

  static const List<String> _fullMonths = [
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

  String get shortName => _shortMonths[month - 1];
  String get fullName => _fullMonths[month - 1];
  String get label => '$fullName $year';
  String get shortLabel => '$shortName $year';
  String get isoMonth => '$year-${month.toString().padLeft(2, '0')}';

  BillingMonth addMonths(int delta) {
    final totalMonths = year * 12 + (month - 1) + delta;
    final nextYear = totalMonths ~/ 12;
    final nextMonth = (totalMonths % 12) + 1;
    return BillingMonth(nextYear, nextMonth);
  }

  bool isBefore(BillingMonth other) => compareTo(other) < 0;
  bool isAfter(BillingMonth other) => compareTo(other) > 0;

  @override
  int compareTo(BillingMonth other) {
    if (year != other.year) return year.compareTo(other.year);
    return month.compareTo(other.month);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BillingMonth && year == other.year && month == other.month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => isoMonth;
}

/// Strict `Asia/Jakarta` (UTC+7 / WIB) time utilities so schedules, night shifts,
/// and billing boundaries never drift regardless of user device timezone.
final class WibDateTime {
  const WibDateTime._();

  static const Duration wibOffset = Duration(hours: 7);

  static DateTime toWib(DateTime dt) {
    final utc = dt.isUtc ? dt : dt.toUtc();
    return utc.add(wibOffset);
  }

  static DateTime wib(
    int year,
    int month,
    int day, [
    int hour = 0,
    int minute = 0,
    int second = 0,
  ]) {
    // Represented internally in UTC-shifted coordinates representing WIB wall-clock
    return DateTime.utc(year, month, day, hour, minute, second);
  }

  /// Converts a fake-UTC WIB wall-clock [DateTime] back into a real UTC
  /// instant (WIB minus 7 hours) before sending to Supabase RPCs/Storage.
  static DateTime wibToUtc(DateTime wib) => DateTime.utc(
    wib.year,
    wib.month,
    wib.day,
    wib.hour,
    wib.minute,
    wib.second,
    wib.millisecond,
  ).subtract(wibOffset);

  /// Resolves the logical shift date for night shifts (`22.00–06.00`).
  ///
  /// Example: `2027-01-01 01:30 WIB` during a night shift belongs to `2026-12-31`
  /// (December payroll & patrol month).
  static DateTime resolveShiftOwnerDate({
    required DateTime wibWallTime,
    required int nightShiftStartHour,
    required int nightShiftEndHour,
  }) {
    final hour = wibWallTime.hour;
    if (nightShiftEndHour < nightShiftStartHour && hour < nightShiftEndHour) {
      final previous = wibWallTime.subtract(const Duration(days: 1));
      return DateTime.utc(previous.year, previous.month, previous.day);
    }
    return DateTime.utc(wibWallTime.year, wibWallTime.month, wibWallTime.day);
  }

  static String formatDayMonthYear(DateTime wibWallTime) {
    final monthName = BillingMonth(
      wibWallTime.year,
      wibWallTime.month,
    ).shortName;
    return '${wibWallTime.day} $monthName ${wibWallTime.year}';
  }

  static const List<String> _dayNames = <String>[
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];

  /// "Minggu, 27 Des · 07.30 WIB", same as `app.format_event_time` on the
  /// server so the notification and the app show one text.
  static String formatEventTime(DateTime wibWallTime) {
    final month = BillingMonth(wibWallTime.year, wibWallTime.month).shortName;
    return '${_dayNames[wibWallTime.weekday - 1]}, ${wibWallTime.day} $month'
        ' · ${formatClock(wibWallTime)} WIB';
  }

  static String formatClock(DateTime wibWallTime) {
    final hh = wibWallTime.hour.toString().padLeft(2, '0');
    final mm = wibWallTime.minute.toString().padLeft(2, '0');
    return '$hh.$mm';
  }
}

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

  /// Replaces the phone's own offset in tests.
  @visibleForTesting
  static Duration? debugDeviceOffset;

  /// What people read and type follows the phone's zone; everything stored,
  /// compared, or sent stays WIB. A phone outside Indonesia reads WIB.
  static Duration get _displayShift {
    final device = debugDeviceOffset ?? DateTime.now().timeZoneOffset;
    return switch (device) {
      const Duration(hours: 8) => const Duration(hours: 1),
      const Duration(hours: 9) => const Duration(hours: 2),
      _ => Duration.zero,
    };
  }

  /// "WIB", "WITA", or "WIT", for the zone of [formatClock].
  static String get zone => switch (_displayShift.inHours) {
    1 => 'WITA',
    2 => 'WIT',
    _ => 'WIB',
  };

  /// WIB wall-clock to the wall-clock on this phone, for display only.
  static DateTime toDisplay(DateTime wibWallTime) =>
      wibWallTime.add(_displayShift);

  /// A wall-clock typed on this phone back to WIB wall-clock.
  static DateTime fromDisplay(DateTime displayWallTime) =>
      displayWallTime.subtract(_displayShift);

  static int hourToDisplay(int wibHour) =>
      (wibHour + _displayShift.inHours) % 24;

  static int hourFromDisplay(int displayHour) =>
      (displayHour - _displayShift.inHours) % 24;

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

  /// Date of a moment as read on this phone. Dates without a time (due dates,
  /// shift dates) use [formatDayMonthYear].
  static String formatMomentDate(DateTime wibWallTime) =>
      formatDayMonthYear(toDisplay(wibWallTime));

  static const List<String> _dayNames = <String>[
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];

  /// "Minggu, 27 Des · 07.30 WIB", in the format of `app.format_event_time` on
  /// the server. Notifications always say WIB; the app uses the phone's zone.
  static String formatEventTime(DateTime wibWallTime) {
    final at = toDisplay(wibWallTime);
    final month = BillingMonth(at.year, at.month).shortName;
    return '${_dayNames[at.weekday - 1]}, ${at.day} $month'
        ' · ${formatClockZone(wibWallTime)}';
  }

  /// Clock on this phone for a WIB wall-clock; pair it with [zone].
  static String formatClock(DateTime wibWallTime) =>
      _clock(toDisplay(wibWallTime));

  static String formatClockZone(DateTime wibWallTime) =>
      '${formatClock(wibWallTime)} $zone';

  /// For exports whose columns are fixed to WIB.
  static String formatClockWib(DateTime wibWallTime) => _clock(wibWallTime);

  /// "06.00" on this phone for an hour of the day stored in WIB.
  static String formatHour(int wibHour) =>
      '${hourToDisplay(wibHour).toString().padLeft(2, '0')}.00';

  static String _clock(DateTime wallTime) {
    final hh = wallTime.hour.toString().padLeft(2, '0');
    final mm = wallTime.minute.toString().padLeft(2, '0');
    return '$hh.$mm';
  }
}

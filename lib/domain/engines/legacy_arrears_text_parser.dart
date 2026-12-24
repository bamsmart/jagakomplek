import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Result of matching one line of a WhatsApp recap to a house (`ML-13`).
enum LegacyLineStatus {
  /// Exactly one existing house matches.
  matched,

  /// More than one house could be meant (e.g. `A12` = A-12 or A1-2).
  ambiguous,

  /// No existing house matches. The parser never creates a house.
  unmatched,

  /// The line names a house but no month that is still owed.
  noMonths,
}

@immutable
class LegacyParsedLine {
  const LegacyParsedLine({
    required this.lineNo,
    required this.raw,
    required this.houseText,
    required this.status,
    this.houseId,
    this.candidateHouseIds = const <String>[],
    this.months = const <BillingMonth>[],
    this.rejectedMonths = const <BillingMonth>[],
    this.unknownWords = const <String>[],
  });

  /// 1-based line number in the pasted text.
  final int lineNo;
  final String raw;
  final String houseText;
  final LegacyLineStatus status;
  final String? houseId;

  /// Houses the committee can choose from for an [LegacyLineStatus.ambiguous]
  /// line.
  final List<String> candidateHouseIds;

  /// Owed months before the app start month, oldest first.
  final List<BillingMonth> months;

  /// Months on or after the app start month: not old arrears, left out.
  final List<BillingMonth> rejectedMonths;

  /// Words that looked like a month but were not understood.
  final List<String> unknownWords;

  bool get needsReview =>
      status != LegacyLineStatus.matched ||
      rejectedMonths.isNotEmpty ||
      unknownWords.isNotEmpty;

  LegacyParsedLine resolvedTo(String houseId) => LegacyParsedLine(
    lineNo: lineNo,
    raw: raw,
    houseText: houseText,
    status: months.isEmpty
        ? LegacyLineStatus.noMonths
        : LegacyLineStatus.matched,
    houseId: houseId,
    candidateHouseIds: candidateHouseIds,
    months: months,
    rejectedMonths: rejectedMonths,
    unknownWords: unknownWords,
  );
}

/// Deterministic parser for recaps such as `B2 ❌ Agu Sep Okt Des` or
/// `A-12: agt, sep 2026`. It only matches existing houses by
/// `normalize(block) + normalize(number)`; anything unclear is marked for the
/// committee to choose by hand.
abstract final class LegacyArrearsTextParser {
  static const Map<String, int> _monthAliases = <String, int>{
    'jan': 1, 'januari': 1, 'january': 1, //
    'feb': 2, 'peb': 2, 'februari': 2, 'pebruari': 2, 'february': 2,
    'mar': 3, 'mrt': 3, 'maret': 3, 'march': 3,
    'apr': 4, 'april': 4,
    'mei': 5, 'may': 5,
    'jun': 6, 'juni': 6, 'june': 6,
    'jul': 7, 'juli': 7, 'july': 7,
    'agu': 8, 'agt': 8, 'ags': 8, 'agus': 8, 'agust': 8, 'agustus': 8,
    'aug': 8, 'august': 8,
    'sep': 9, 'sept': 9, 'september': 9,
    'okt': 10, 'oct': 10, 'oktober': 10, 'october': 10,
    'nov': 11, 'nop': 11, 'november': 11, 'nopember': 11,
    'des': 12, 'dec': 12, 'desember': 12, 'december': 12,
  };

  static const List<String> _fullNames = <String>[
    'januari', 'februari', 'maret', 'april', 'mei', 'juni', //
    'juli', 'agustus', 'september', 'oktober', 'november', 'desember',
  ];

  /// Words that mean "already paid": such lines are not arrears.
  static const Set<String> _paidWords = <String>{'lunas', 'paid', 'beres'};

  static String normalizeBlock(String block) =>
      block.trim().replaceAll(RegExp(r'\s+'), '').toUpperCase();

  static String normalizeNumber(String number) => number
      .trim()
      .replaceAll(RegExp(r'\s+'), '')
      .toUpperCase()
      .replaceFirst(RegExp(r'^0+(?=[0-9])'), '');

  /// Month number for a word (`Agt`, `okt.`, `Oktober`), or null.
  static int? monthOf(String word) {
    final w = word.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (w.length < 3) return null;
    final direct = _monthAliases[w];
    if (direct != null) return direct;
    // Typo or long form ("okto", "septem"): unique prefix of a full name.
    final hits = <int>[
      for (var i = 0; i < _fullNames.length; i++)
        if (_fullNames[i].startsWith(w)) i + 1,
    ];
    return hits.length == 1 ? hits.first : null;
  }

  /// Parses a list like `2026-08; 2026-10`, `Agu 2026, Okt 2026` or
  /// `Agu-Okt 2026`. Months without a year take the latest year that keeps
  /// them before [before] (for arrears) or on/after it (for [onOrAfter]).
  static ({List<BillingMonth> months, List<String> unknown}) parseMonthList(
    String text, {
    required BillingMonth before,
    bool onOrAfter = false,
  }) {
    final months = <BillingMonth>{};
    final unknown = <String>[];
    final cleaned = text
        .replaceAll(RegExp(r's\.?/d', caseSensitive: false), '-')
        .replaceAll(RegExp(r'\bsampai\b', caseSensitive: false), '-')
        .replaceAll(RegExp(r'\s*[-–—]\s*'), '-');
    final tokens = cleaned
        .split(RegExp(r'[\s,;/|+&]+'))
        .map((t) => t.replaceAll(RegExp(r'^[-.]+|[-.]+$'), ''))
        .where((t) => t.trim().isNotEmpty)
        .toList();

    // Pending month numbers (or ranges) waiting for a year token.
    final pending = <List<int>>[];

    void flush(int? year) {
      for (final p in pending) {
        final from = p.first;
        final to = p.last;
        final span = <int>[];
        if (to >= from) {
          for (var m = from; m <= to; m++) {
            span.add(m);
          }
        } else {
          // `Nov-Feb` wraps over the new year.
          for (var m = from; m <= 12; m++) {
            span.add(m);
          }
          for (var m = 1; m <= to; m++) {
            span.add(m + 12);
          }
        }
        final lastMonth = span.last > 12 ? span.last - 12 : span.last;
        final lastYear = year ?? _defaultYear(lastMonth, before, onOrAfter);
        final wraps = span.last > 12;
        for (final raw in span) {
          final m = raw > 12 ? raw - 12 : raw;
          final y = wraps && raw <= 12 ? lastYear - 1 : lastYear;
          months.add(BillingMonth(y, m));
        }
      }
      pending.clear();
    }

    for (final token in tokens) {
      final iso = RegExp(r'^(\d{4})-(\d{1,2})(?:-\d{1,2})?$').firstMatch(token);
      if (iso != null) {
        flush(null);
        final y = int.parse(iso.group(1)!);
        final m = int.parse(iso.group(2)!);
        if (m >= 1 && m <= 12) {
          months.add(BillingMonth(y, m));
        } else {
          unknown.add(token);
        }
        continue;
      }
      final slash = RegExp(r'^(\d{1,2})[./-](\d{4})$').firstMatch(token);
      if (slash != null) {
        flush(null);
        final m = int.parse(slash.group(1)!);
        if (m >= 1 && m <= 12) {
          months.add(BillingMonth(int.parse(slash.group(2)!), m));
        } else {
          unknown.add(token);
        }
        continue;
      }
      final year = RegExp(r"^'?(\d{2}|\d{4})$").firstMatch(token);
      if (year != null && pending.isNotEmpty) {
        var y = int.parse(year.group(1)!);
        if (y < 100) y += 2000;
        flush(y);
        continue;
      }
      // `Agu-Okt`, `agu`, `Okt'26`, `okt2026`.
      final withYear = RegExp(
        r"^([A-Za-z.]+)'?(\d{2}|\d{4})?$",
      ).firstMatch(token);
      final range = token.split('-');
      if (range.length == 2 &&
          monthOf(range[0]) != null &&
          monthOf(range[1].replaceAll(RegExp(r"'?\d+$"), '')) != null) {
        final tail = RegExp(r"'?(\d{2}|\d{4})$").firstMatch(range[1]);
        pending.add(<int>[
          monthOf(range[0])!,
          monthOf(range[1].replaceAll(RegExp(r"'?\d+$"), ''))!,
        ]);
        if (tail != null) {
          var y = int.parse(tail.group(1)!);
          if (y < 100) y += 2000;
          flush(y);
        }
        continue;
      }
      if (withYear != null) {
        final m = monthOf(withYear.group(1)!);
        if (m != null) {
          pending.add(<int>[m]);
          final yy = withYear.group(2);
          if (yy != null) {
            var y = int.parse(yy);
            if (y < 100) y += 2000;
            flush(y);
          }
          continue;
        }
        final letters = withYear.group(1)!.replaceAll('.', '');
        if (letters.length >= 3 && !_isNoiseWord(letters)) {
          unknown.add(token);
        }
      }
    }
    flush(null);
    final sorted = months.toList()..sort();
    return (months: sorted, unknown: unknown);
  }

  static bool _isNoiseWord(String word) {
    const noise = <String>{
      'blok', 'block', 'no', 'nomor', 'nomer', 'rumah', 'belum', 'bayar', //
      'nunggak', 'menunggak', 'tunggakan', 'bulan', 'bln', 'ipl', 'iuran',
      'dan', 'and', 'pak', 'bu', 'ibu', 'bapak', 'kurang', 'tahun', 'thn',
    };
    return noise.contains(word.toLowerCase());
  }

  static int _defaultYear(int month, BillingMonth start, bool onOrAfter) {
    if (onOrAfter) {
      return month >= start.month ? start.year : start.year + 1;
    }
    return month < start.month ? start.year : start.year - 1;
  }

  static final RegExp _houseAtStart = RegExp(
    r'^\s*(?:[-*•]+\s*|\d+[.)]\s+)?(?:blok\s*)?([A-Za-z]{1,3})(\s*(?:[-./]|no\.?|nomor)\s*|\s+)?(\d{1,4}[A-Za-z]?(?:[-./]\d{1,3})?)(?![0-9])',
    caseSensitive: false,
  );

  /// Parses the whole pasted text. [appStartMonth] decides which year a bare
  /// month name belongs to and which months count as old arrears.
  static List<LegacyParsedLine> parse(
    String text, {
    required List<House> houses,
    required BillingMonth appStartMonth,
  }) {
    final active = houses.where((h) => h.mergedIntoHouseId == null).toList();
    final byExact = <String, List<House>>{};
    final byJoined = <String, List<House>>{};
    for (final h in active) {
      final b = normalizeBlock(h.block);
      final n = normalizeNumber(h.number).replaceAll(RegExp(r'[-./]'), '');
      byExact.putIfAbsent('$b|$n', () => <House>[]).add(h);
      byJoined.putIfAbsent('$b$n', () => <House>[]).add(h);
    }

    final out = <LegacyParsedLine>[];
    final lines = text.split(RegExp(r'\r?\n'));
    for (var i = 0; i < lines.length; i++) {
      final raw = lines[i];
      final line = raw.trim();
      if (line.isEmpty) continue;
      final m = _houseAtStart.firstMatch(line);
      if (m == null) continue;
      final block = normalizeBlock(m.group(1)!);
      // A header such as "Des 2026" is not a house.
      if (monthOf(m.group(1)!) != null &&
          RegExp(r'^\d{4}$').hasMatch(m.group(3)!)) {
        continue;
      }
      final number = normalizeNumber(
        m.group(3)!,
      ).replaceAll(RegExp(r'[-./]'), '');
      final hasSeparator = (m.group(2) ?? '').isNotEmpty;
      final houseText = '${m.group(1)}${m.group(2) ?? ''}${m.group(3)}'.trim();
      final rest = line.substring(m.end);
      final lower = rest.toLowerCase();
      final hasCross =
          rest.contains('❌') || rest.contains('✖') || rest.contains('✗');
      final hasPaidWord = _paidWords.any((w) => lower.contains(w));
      final hasCheck = rest.contains('✅') || rest.contains('✔');
      final parsed = parseMonthList(
        rest.replaceAll(RegExp(r'[❌✖✗✅✔️:]'), ' '),
        before: appStartMonth,
      );
      final owed = <BillingMonth>[];
      final rejected = <BillingMonth>[];
      for (final month in parsed.months) {
        (month.isBefore(appStartMonth) ? owed : rejected).add(month);
      }
      final onlyPaid = (hasCheck || hasPaidWord) && !hasCross;

      final exact = byExact['$block|$number'] ?? const <House>[];
      final joined = byJoined['$block$number'] ?? const <House>[];
      // Splits like A1-2 for the text "A12": same characters, other house.
      final candidates = <House>{
        ...exact,
        if (!hasSeparator) ..._splitCandidates(block, number, byExact),
        if (!hasSeparator) ...joined,
      }.toList();

      LegacyLineStatus status;
      String? houseId;
      if (candidates.isEmpty) {
        status = LegacyLineStatus.unmatched;
      } else if (candidates.length > 1) {
        status = LegacyLineStatus.ambiguous;
      } else {
        houseId = candidates.single.id;
        status = owed.isEmpty || onlyPaid
            ? LegacyLineStatus.noMonths
            : LegacyLineStatus.matched;
      }
      out.add(
        LegacyParsedLine(
          lineNo: i + 1,
          raw: raw,
          houseText: houseText,
          status: status,
          houseId: houseId,
          candidateHouseIds: <String>[for (final c in candidates) c.id],
          months: onlyPaid ? const <BillingMonth>[] : owed,
          rejectedMonths: rejected,
          unknownWords: parsed.unknown,
        ),
      );
    }
    return out;
  }

  /// For `A12` also try block `A1` number `2` (and so on).
  static Iterable<House> _splitCandidates(
    String block,
    String number,
    Map<String, List<House>> byExact,
  ) sync* {
    final joined = '$block$number';
    for (var cut = 1; cut < joined.length; cut++) {
      final b = joined.substring(0, cut);
      final n = normalizeNumber(joined.substring(cut));
      if (b == block && n == number) continue;
      if (n.isEmpty) continue;
      yield* byExact['$b|$n'] ?? const <House>[];
    }
  }
}

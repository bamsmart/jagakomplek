import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/engines/legacy_arrears_text_parser.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/legacy_migration_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

class ImportedHouseRow {
  const ImportedHouseRow({
    required this.block,
    required this.number,
    required this.gang,
    required this.status,
    required this.ownerName,
    required this.phone,
    required this.isValid,
    this.errorMessage,
    this.legacyArrearsText = '',
    this.legacyRateText = '',
    this.legacyLumpsumText = '',
    this.legacyPrepaidText = '',
    this.legacyNote = '',
  });

  final String block;
  final String number;
  final String gang;
  final String status;
  final String ownerName;
  final String phone;
  final bool isValid;
  final String? errorMessage;

  // Kolom opsional migrasi tunggakan lama (ML-14). Disimpan mentah karena
  // tahun bulan tanpa tahun bergantung pada bulan mulai aplikasi.
  final String legacyArrearsText;
  final String legacyRateText;
  final String legacyLumpsumText;
  final String legacyPrepaidText;
  final String legacyNote;

  bool get hasLegacyData =>
      legacyArrearsText.trim().isNotEmpty ||
      legacyLumpsumText.trim().isNotEmpty ||
      legacyPrepaidText.trim().isNotEmpty;

  HouseStatus get parsedStatus {
    final lower = status.trim().toLowerCase();
    if (lower.contains('kosong') ||
        lower.contains('vacant') ||
        lower.contains('empty')) {
      return HouseStatus.vacant;
    }
    if (lower.contains('kontrak') ||
        lower.contains('sewa') ||
        lower.contains('rent')) {
      return HouseStatus.rented;
    }
    return HouseStatus.occupied;
  }
}

abstract final class ExcelHouseImporter {
  static Uint8List createTemplateExcel() {
    final excel = Excel.createExcel();
    final sheet = excel['Rumah'];
    excel.setDefaultSheet('Rumah');

    sheet.appendRow(<CellValue>[
      TextCellValue('Blok'),
      TextCellValue('Nomor'),
      TextCellValue('Gang'),
      TextCellValue('Status'),
      TextCellValue('Nama Pemilik'),
      TextCellValue('Nomor HP'),
      TextCellValue('Bulan Menunggak'),
      TextCellValue('Nominal per Bulan'),
      TextCellValue('Total Gelondongan'),
      TextCellValue('Bulan Lunas Di Muka'),
      TextCellValue('Catatan Lama'),
    ]);

    sheet.appendRow(<CellValue>[
      TextCellValue('A'),
      TextCellValue('1'),
      TextCellValue('Gang Melati 1'),
      TextCellValue('Dihuni'),
      TextCellValue('Budi Santoso'),
      TextCellValue('081234567890'),
      TextCellValue('2026-08; 2026-10'),
      TextCellValue('150000'),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue('Rekap grup WA bendahara lama'),
    ]);
    sheet.appendRow(<CellValue>[
      TextCellValue('A'),
      TextCellValue('2'),
      TextCellValue('Gang Melati 1'),
      TextCellValue('Kosong'),
      TextCellValue('Siti Aminah'),
      TextCellValue('081298765432'),
    ]);

    if (excel.tables.containsKey('Sheet1')) {
      excel.delete('Sheet1');
    }

    final encoded = excel.save();
    return Uint8List.fromList(encoded ?? <int>[]);
  }

  static Future<List<ImportedHouseRow>> parseExcelBytesAsync(Uint8List bytes) =>
      compute(parseExcelBytes, bytes);

  static String _cellText(Data? cell) {
    final val = cell?.value;
    if (val == null) return '';
    if (val is IntCellValue) return val.value.toString();
    // Excel mengubah ketikan "2026-08" menjadi tanggal; kembalikan ke teks
    // yang dikenali pembaca bulan, tanpa jam.
    if (val is DateCellValue) return _dateText(val.year, val.month, val.day);
    if (val is DateTimeCellValue) {
      return _dateText(val.year, val.month, val.day);
    }
    if (val is DoubleCellValue) {
      final d = val.value;
      if (d == d.truncateToDouble()) return d.toInt().toString();
      return d.toString().trim();
    }
    final raw = val.toString().trim();
    final trailingZero = RegExp(r'^(\d+)\.0+$').firstMatch(raw);
    if (trailingZero != null) return trailingZero.group(1)!;
    return raw;
  }

  static String _dateText(int year, int month, int day) =>
      '$year-${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  static bool _isDateCell(Data? cell) =>
      cell?.value is DateCellValue || cell?.value is DateTimeCellValue;

  static int _findHeaderRowIndex(Sheet table) {
    final limit = table.rows.length < 10 ? table.rows.length : 10;
    for (var i = 0; i < limit; i++) {
      final rowText = table.rows[i]
          .map((c) => _cellText(c).toLowerCase())
          .join(' ');
      if (rowText.contains('blok') &&
          (rowText.contains('nomor') || rowText.contains('no'))) {
        return i;
      }
    }
    // Tanpa baris judul yang dikenali: kalau baris pertama sudah berisi
    // nomor rumah, itu data, jangan dibuang sebagai judul.
    if (table.rows.isEmpty) return -1;
    final first = table.rows.first;
    final number = first.length > 1 ? _cellText(first[1]) : '';
    return RegExp(r'\d').hasMatch(number) ? -1 : 0;
  }

  /// Columns of the optional old-arrears fields. Found by header name; a
  /// file without a header row uses the template order (columns 7..11).
  static ({int? arrears, int? rate, int? lumpsum, int? prepaid, int? note})
  _legacyColumns(List<Data?> header) {
    int? find(bool Function(String h) test) {
      for (var i = 0; i < header.length; i++) {
        final h = _cellText(header[i]).toLowerCase();
        if (h.isNotEmpty && test(h)) return i;
      }
      return null;
    }

    if (header.isEmpty) {
      return (arrears: 6, rate: 7, lumpsum: 8, prepaid: 9, note: 10);
    }
    return (
      arrears: find(
        (h) => h.contains('menunggak') || h.contains('tunggakan bulan'),
      ),
      rate: find(
        (h) =>
            h.contains('per bulan') ||
            h.contains('tarif') ||
            h.contains('nominal bulanan'),
      ),
      lumpsum: find(
        (h) => h.contains('gelondong') || h.contains('total tunggakan'),
      ),
      prepaid: find((h) => h.contains('di muka') || h.contains('dimuka')),
      note: find((h) => h.contains('catatan')),
    );
  }

  static List<ImportedHouseRow> parseExcelBytes(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    final rows = <ImportedHouseRow>[];

    final table =
        excel.tables['Rumah'] ??
        excel.tables.values.where((t) => t.rows.length > 1).firstOrNull ??
        excel.tables.values.firstOrNull;
    if (table == null || table.rows.isEmpty) return rows;

    final headerIdx = _findHeaderRowIndex(table);
    final legacyCols = _legacyColumns(
      headerIdx >= 0 ? table.rows[headerIdx] : const <Data?>[],
    );
    var lastBlock = '';

    for (var i = headerIdx + 1; i < table.rows.length; i++) {
      final row = table.rows[i];
      if (row.isEmpty) continue;

      final rawBlock = row.isNotEmpty ? _cellText(row[0]) : '';
      final number = row.length > 1 ? _cellText(row[1]) : '';
      final gang = row.length > 2 ? _cellText(row[2]) : '';
      final status = row.length > 3 ? _cellText(row[3]) : 'Dihuni';
      final ownerName = row.length > 4 ? _cellText(row[4]) : '';
      final phone = row.length > 5 ? _cellText(row[5]) : '';
      String col(int? idx) => idx != null && idx >= 0 && row.length > idx
          ? _cellText(row[idx])
          : '';

      if (rawBlock.isEmpty && number.isEmpty) continue;
      if (rawBlock.isNotEmpty) {
        lastBlock = rawBlock;
      }
      final block = rawBlock.isNotEmpty ? rawBlock : lastBlock;

      // Nomor seperti "1/2" diubah Excel menjadi tanggal; angka aslinya sudah
      // hilang, jadi jangan ditebak.
      final numberIsDate = row.length > 1 && _isDateCell(row[1]);
      final isValid = block.isNotEmpty && number.isNotEmpty && !numberIsDate;
      final error = isValid
          ? null
          : numberIsDate
          ? 'Nomor rumah terbaca sebagai tanggal. Ubah format kolom Nomor menjadi Teks'
          : 'Blok dan nomor wajib diisi';

      rows.add(
        ImportedHouseRow(
          block: block,
          number: number,
          gang: gang.isEmpty ? 'Gang Utama' : gang,
          status: status.isEmpty ? 'Dihuni' : status,
          ownerName: ownerName,
          phone: phone,
          isValid: isValid,
          errorMessage: error,
          legacyArrearsText: col(legacyCols.arrears),
          legacyRateText: col(legacyCols.rate),
          legacyLumpsumText: col(legacyCols.lumpsum),
          legacyPrepaidText: col(legacyCols.prepaid),
          legacyNote: col(legacyCols.note),
        ),
      );
    }
    return rows;
  }
}

/// One problem found while turning Excel rows into old-arrears entries.
@immutable
class LegacyExcelIssue {
  const LegacyExcelIssue({required this.houseLabel, required this.message});

  final String houseLabel;
  final String message;
}

/// Old-arrears data read from the Excel file, ready for
/// `batch_save_legacy_arrears` (ML-14).
@immutable
class LegacyExcelPlan {
  const LegacyExcelPlan({
    required this.entries,
    required this.issues,
    required this.monthCount,
    required this.prepaidCount,
    required this.lumpsumCount,
  });

  final List<LegacyHouseEntry> entries;
  final List<LegacyExcelIssue> issues;
  final int monthCount;
  final int prepaidCount;
  final int lumpsumCount;

  bool get isEmpty => entries.isEmpty;

  /// Teks bulan yang tidak terbaca. Kolom berisi tanpa satu bulan pun yang
  /// dikenali dilaporkan utuh supaya tunggakan tidak hilang diam-diam.
  static List<String> _unreadMonths(
    String text,
    ({List<BillingMonth> months, List<String> unknown}) parsed,
  ) => parsed.months.isEmpty && parsed.unknown.isEmpty
      ? <String>[text.trim()]
      : parsed.unknown;

  static LegacyExcelPlan build(
    List<ImportedHouseRow> rows, {
    required BillingMonth appStartMonth,
    int? defaultRateIdr,
  }) {
    final entries = <LegacyHouseEntry>[];
    final issues = <LegacyExcelIssue>[];
    var months = 0, prepaid = 0, lumpsum = 0;
    for (final r in rows) {
      if (!r.isValid || !r.hasLegacyData) continue;
      final label = '${r.block}-${r.number}';
      final rate = RupiahFormatter.tryParseDigits(r.legacyRateText);
      final perMonth = (rate != null && rate > 0) ? rate : defaultRateIdr;
      final items = <LegacyBillInput>[];
      final note = r.legacyNote.trim().isEmpty ? null : r.legacyNote.trim();

      if (r.legacyArrearsText.trim().isNotEmpty) {
        final parsed = LegacyArrearsTextParser.parseMonthList(
          r.legacyArrearsText,
          before: appStartMonth,
        );
        for (final u in _unreadMonths(r.legacyArrearsText, parsed)) {
          issues.add(
            LegacyExcelIssue(
              houseLabel: label,
              message: 'Bulan "$u" tidak dikenal',
            ),
          );
        }
        if (perMonth == null || perMonth <= 0) {
          issues.add(
            LegacyExcelIssue(
              houseLabel: label,
              message: 'Isi Nominal per Bulan untuk bulan menunggak',
            ),
          );
        } else {
          for (final m in parsed.months) {
            if (!m.isBefore(appStartMonth)) {
              issues.add(
                LegacyExcelIssue(
                  houseLabel: label,
                  message:
                      '${m.label} bukan tunggakan lama (sudah masuk aplikasi)',
                ),
              );
              continue;
            }
            items.add(
              LegacyBillInput(
                origin: BillOrigin.legacyArrears,
                month: m,
                amountIdr: perMonth,
                note: note,
              ),
            );
            months++;
          }
        }
      }

      if (r.legacyLumpsumText.trim().isNotEmpty) {
        final total = RupiahFormatter.tryParseDigits(r.legacyLumpsumText);
        if (total == null || total <= 0) {
          issues.add(
            LegacyExcelIssue(
              houseLabel: label,
              message: 'Total Gelondongan tidak terbaca',
            ),
          );
        } else {
          items.add(
            LegacyBillInput(
              origin: BillOrigin.legacyLumpsum,
              amountIdr: total,
              note: note,
            ),
          );
          lumpsum++;
        }
      }

      if (r.legacyPrepaidText.trim().isNotEmpty) {
        final parsed = LegacyArrearsTextParser.parseMonthList(
          r.legacyPrepaidText,
          before: appStartMonth,
          onOrAfter: true,
        );
        for (final u in _unreadMonths(r.legacyPrepaidText, parsed)) {
          issues.add(
            LegacyExcelIssue(
              houseLabel: label,
              message: 'Bulan "$u" tidak dikenal',
            ),
          );
        }
        if (perMonth == null || perMonth <= 0) {
          issues.add(
            LegacyExcelIssue(
              houseLabel: label,
              message: 'Isi Nominal per Bulan untuk bulan lunas di muka',
            ),
          );
        } else {
          for (final m in parsed.months) {
            if (m.isBefore(appStartMonth)) {
              issues.add(
                LegacyExcelIssue(
                  houseLabel: label,
                  message:
                      '${m.label} sebelum bulan mulai, tidak perlu dicatat lunas',
                ),
              );
              continue;
            }
            items.add(
              LegacyBillInput(
                origin: BillOrigin.legacyPrepaid,
                month: m,
                amountIdr: perMonth,
                note: note,
              ),
            );
            prepaid++;
          }
        }
      }

      if (items.isNotEmpty) {
        entries.add(
          LegacyHouseEntry(
            block: r.block,
            number: r.number,
            gang: r.gang,
            status: switch (r.parsedStatus) {
              HouseStatus.vacant => 'vacant',
              HouseStatus.rented => 'rented',
              HouseStatus.occupied => 'occupied',
            },
            items: items,
          ),
        );
      }
    }
    return LegacyExcelPlan(
      entries: entries,
      issues: issues,
      monthCount: months,
      prepaidCount: prepaid,
      lumpsumCount: lumpsum,
    );
  }
}

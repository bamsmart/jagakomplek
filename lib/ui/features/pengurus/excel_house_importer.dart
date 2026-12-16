import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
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
  });

  final String block;
  final String number;
  final String gang;
  final String status;
  final String ownerName;
  final String phone;
  final bool isValid;
  final String? errorMessage;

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
    ]);

    sheet.appendRow(<CellValue>[
      TextCellValue('A'),
      TextCellValue('1'),
      TextCellValue('Gang Melati 1'),
      TextCellValue('Dihuni'),
      TextCellValue('Budi Santoso'),
      TextCellValue('081234567890'),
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

  static List<ImportedHouseRow> parseExcelBytes(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    final rows = <ImportedHouseRow>[];

    final table =
        excel.tables['Rumah'] ??
        excel.tables.values.where((t) => t.rows.length > 1).firstOrNull ??
        excel.tables.values.firstOrNull;
    if (table == null || table.rows.isEmpty) return rows;

    final headerIdx = _findHeaderRowIndex(table);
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

      if (rawBlock.isEmpty && number.isEmpty) continue;
      if (rawBlock.isNotEmpty) {
        lastBlock = rawBlock;
      }
      final block = rawBlock.isNotEmpty ? rawBlock : lastBlock;

      final isValid = block.isNotEmpty && number.isNotEmpty;
      final error = !isValid ? 'Blok dan nomor wajib diisi' : null;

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
        ),
      );
    }
    return rows;
  }
}

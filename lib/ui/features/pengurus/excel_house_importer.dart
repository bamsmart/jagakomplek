import 'dart:typed_data';
import 'package:excel/excel.dart';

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

    final encoded = excel.save();
    return Uint8List.fromList(encoded ?? <int>[]);
  }

  static List<ImportedHouseRow> parseExcelBytes(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    final rows = <ImportedHouseRow>[];

    final table = excel.tables.values.firstOrNull;
    if (table == null || table.rows.length <= 1) return rows;

    for (var i = 1; i < table.rows.length; i++) {
      final row = table.rows[i];
      if (row.isEmpty) continue;

      final block =
          row.isNotEmpty ? (row[0]?.value?.toString().trim() ?? '') : '';
      final number =
          row.length > 1 ? (row[1]?.value?.toString().trim() ?? '') : '';
      final gang =
          row.length > 2 ? (row[2]?.value?.toString().trim() ?? '') : '';
      final status =
          row.length > 3
              ? (row[3]?.value?.toString().trim() ?? 'Dihuni')
              : 'Dihuni';
      final ownerName =
          row.length > 4 ? (row[4]?.value?.toString().trim() ?? '') : '';
      final phone =
          row.length > 5 ? (row[5]?.value?.toString().trim() ?? '') : '';

      if (block.isEmpty && number.isEmpty) continue;

      final isValid = block.isNotEmpty && number.isNotEmpty;
      final error = !isValid ? 'Blok dan nomor wajib diisi' : null;

      rows.add(
        ImportedHouseRow(
          block: block,
          number: number,
          gang: gang.isEmpty ? 'Gang Utama' : gang,
          status: status,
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

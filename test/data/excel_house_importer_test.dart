import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/ui/features/pengurus/excel_house_importer.dart';

void main() {
  group('ExcelHouseImporter', () {
    test(
      'createTemplateExcel omits Sheet1 and round-trips through parseExcelBytes',
      () {
        final bytes = ExcelHouseImporter.createTemplateExcel();
        expect(bytes, isNotEmpty);

        final workbook = Excel.decodeBytes(bytes);
        expect(workbook.tables.containsKey('Sheet1'), isFalse);
        expect(workbook.tables.containsKey('Rumah'), isTrue);

        final parsed = ExcelHouseImporter.parseExcelBytes(bytes);
        expect(parsed.length, 2);
        expect(parsed.first.block, 'A');
        expect(parsed.first.number, '1');
        expect(parsed.first.gang, 'Gang Melati 1');
        expect(parsed.first.ownerName, 'Budi Santoso');
        expect(parsed.first.isValid, isTrue);

        expect(parsed[1].block, 'A');
        expect(parsed[1].number, '2');
        expect(parsed[1].status, 'Kosong');
        expect(parsed[1].isValid, isTrue);
      },
    );

    test('flags row with missing block or number as invalid', () {
      final excel = Excel.createExcel();
      final sheet = excel['Rumah'];
      excel.delete('Sheet1');
      sheet.appendRow(<CellValue>[
        TextCellValue('Blok'),
        TextCellValue('Nomor'),
        TextCellValue('Gang'),
      ]);
      sheet.appendRow(<CellValue>[
        TextCellValue('B'),
        TextCellValue(''),
        TextCellValue(''),
      ]);

      final parsed = ExcelHouseImporter.parseExcelBytes(
        Uint8List.fromList(excel.save()!),
      );
      expect(parsed.length, 1);
      expect(parsed.first.isValid, isFalse);
      expect(parsed.first.errorMessage, isNotNull);
      expect(parsed.first.gang, 'Gang Utama');
    });
  });
}

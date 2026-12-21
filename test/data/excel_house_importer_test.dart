import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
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

    test('ML-14: kolom tunggakan lama terbaca & jadi rencana batch', () {
      final bytes = ExcelHouseImporter.createTemplateExcel();
      final parsed = ExcelHouseImporter.parseExcelBytes(bytes);
      expect(parsed.first.hasLegacyData, isTrue);
      expect(parsed[1].hasLegacyData, isFalse);

      final excel = Excel.createExcel();
      final sheet = excel['Rumah'];
      excel.delete('Sheet1');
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
        TextCellValue('B'),
        TextCellValue('2'),
        TextCellValue(''),
        TextCellValue('Dihuni'),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue('Agu 2026, Okt 2026; Jan 2027'),
        TextCellValue('Rp150.000'),
        TextCellValue('300000'),
        TextCellValue('2027-02'),
        TextCellValue('WA'),
      ]);
      sheet.appendRow(<CellValue>[
        TextCellValue('C'),
        TextCellValue('1'),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue('Des'),
      ]);
      final rows = ExcelHouseImporter.parseExcelBytes(
        Uint8List.fromList(excel.save()!),
      );
      final plan = LegacyExcelPlan.build(
        rows,
        appStartMonth: const BillingMonth(2027, 1),
      );
      expect(plan.entries, hasLength(1));
      final items = plan.entries.single.items;
      expect(
        items
            .where((i) => i.origin == BillOrigin.legacyArrears)
            .map((i) => i.month),
        <BillingMonth>[
          const BillingMonth(2026, 8),
          const BillingMonth(2026, 10),
        ],
      );
      expect(
        items
            .where((i) => i.origin == BillOrigin.legacyLumpsum)
            .single
            .amountIdr,
        300000,
      );
      expect(
        items.where((i) => i.origin == BillOrigin.legacyPrepaid).single.month,
        const BillingMonth(2027, 2),
      );
      expect(
        plan.issues.map((i) => i.houseLabel),
        containsAll(<String>['B-2', 'C-1']),
      );

      final withDefault = LegacyExcelPlan.build(
        rows,
        appStartMonth: const BillingMonth(2027, 1),
        defaultRateIdr: 100000,
      );
      expect(withDefault.entries, hasLength(2));
      expect(
        withDefault.entries.last.items.single.month,
        const BillingMonth(2026, 12),
      );
    });
  });
}

import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:jaga_komplek/domain/models/guard_analytics_models.dart';

abstract final class AnalyticsExportService {
  static Uint8List createAnalyticsExcel({
    required String complexName,
    required DateTime month,
    required List<GuardMonthlySummary> summaries,
    required List<GuardShiftAnalyticsRow> rows,
  }) {
    final excel = Excel.createExcel();

    final sheetSummary = excel['Ringkasan'];
    excel.setDefaultSheet('Ringkasan');

    sheetSummary.appendRow(<CellValue>[
      TextCellValue('Ringkasan Analitik Satpam - $complexName'),
    ]);
    sheetSummary.appendRow(<CellValue>[
      TextCellValue(
        'Bulan: ${month.year}-${month.month.toString().padLeft(2, "0")}',
      ),
    ]);
    sheetSummary.appendRow(<CellValue>[]);

    sheetSummary.appendRow(<CellValue>[
      TextCellValue('Nama Satpam'),
      TextCellValue('Tipe'),
      TextCellValue('Plan Pagi'),
      TextCellValue('Real Pagi'),
      TextCellValue('Plan Siang'),
      TextCellValue('Real Siang'),
      TextCellValue('Plan Malam'),
      TextCellValue('Real Malam'),
      TextCellValue('Total Plan'),
      TextCellValue('Total Real'),
      TextCellValue('Total Jam'),
      TextCellValue('Hadir'),
      TextCellValue('Telat'),
      TextCellValue('Bolos'),
      TextCellValue('Izin'),
      TextCellValue('Pengganti'),
      TextCellValue('Ronde Terlewat'),
      TextCellValue('Tidak Foto Gang'),
      TextCellValue('Tugas Selesai'),
      TextCellValue('Tugas Total'),
    ]);

    for (final s in summaries) {
      sheetSummary.appendRow(<CellValue>[
        TextCellValue(s.guardName),
        TextCellValue(s.guardType == 'permanent' ? 'Tetap' : 'Cadangan'),
        IntCellValue(s.plannedPagi),
        IntCellValue(s.actualPagi),
        IntCellValue(s.plannedSiang),
        IntCellValue(s.actualSiang),
        IntCellValue(s.plannedMalam),
        IntCellValue(s.actualMalam),
        IntCellValue(s.totalPlannedShifts),
        DoubleCellValue(s.totalActualShifts),
        DoubleCellValue(s.totalHoursOnDuty),
        IntCellValue(s.countPresent),
        IntCellValue(s.countLate),
        IntCellValue(s.countAbsent),
        IntCellValue(s.countLeave),
        IntCellValue(s.countSubstitute),
        IntCellValue(s.missedRounds),
        IntCellValue(s.missedPhotos),
        IntCellValue(s.tasksDone),
        IntCellValue(s.tasksAssigned),
      ]);
    }

    final sheetDaily = excel['Detail Harian'];
    sheetDaily.appendRow(<CellValue>[
      TextCellValue('Tanggal'),
      TextCellValue('Shift'),
      TextCellValue('Nama Satpam'),
      TextCellValue('Planned'),
      TextCellValue('Status'),
      TextCellValue('Telat (Menit)'),
      TextCellValue('Ronde Valid'),
      TextCellValue('Ronde Terlewat'),
      TextCellValue('Foto Gang Selesai'),
      TextCellValue('Foto Gang Kurang'),
      TextCellValue('Tugas Selesai'),
    ]);

    for (final r in rows) {
      final dateStr =
          '${r.shiftDate.year}-${r.shiftDate.month.toString().padLeft(2, "0")}-${r.shiftDate.day.toString().padLeft(2, "0")}';
      sheetDaily.appendRow(<CellValue>[
        TextCellValue(dateStr),
        TextCellValue(r.shiftLabel),
        TextCellValue(r.guardName),
        TextCellValue(r.planned ? 'Ya' : 'Tidak'),
        TextCellValue(r.status),
        IntCellValue(r.lateMinutes),
        IntCellValue(r.roundsValid),
        IntCellValue(r.roundsMissed),
        IntCellValue(r.checkpointPhotosDone),
        IntCellValue(
          r.checkpointPhotosExpected > r.checkpointPhotosDone
              ? r.checkpointPhotosExpected - r.checkpointPhotosDone
              : 0,
        ),
        IntCellValue(r.tasksDone),
      ]);
    }

    final sheetDef = excel['Definisi Istilah'];
    sheetDef.appendRow(<CellValue>[
      TextCellValue('Istilah'),
      TextCellValue('Penjelasan'),
    ]);
    sheetDef.appendRow(<CellValue>[
      TextCellValue('Plan'),
      TextCellValue('Jadwal shift publikasi yang ditugaskan ke satpam.'),
    ]);
    sheetDef.appendRow(<CellValue>[
      TextCellValue('Realita'),
      TextCellValue(
        'Shift yang benar-benar dihadiri dengan login masuk shift.',
      ),
    ]);
    sheetDef.appendRow(<CellValue>[
      TextCellValue('Telat'),
      TextCellValue(
        'Masuk shift melebihi toleransi waktu (15 menit dari jam mulai).',
      ),
    ]);
    sheetDef.appendRow(<CellValue>[
      TextCellValue('Bolos'),
      TextCellValue(
        'Jadwal plan yang lewat tanpa login dan tanpa izin disetujui.',
      ),
    ]);
    sheetDef.appendRow(<CellValue>[
      TextCellValue('Pengganti'),
      TextCellValue('Satpam yang menggantikan shift satpam lain.'),
    ]);
    sheetDef.appendRow(<CellValue>[
      TextCellValue('Tidak Foto Gang'),
      TextCellValue(
        'Poin foto gang/checkpoint yang tidak terpenuhi selama shift.',
      ),
    ]);

    if (excel.tables.containsKey('Sheet1')) {
      excel.delete('Sheet1');
    }

    final encoded = excel.save();
    return Uint8List.fromList(encoded ?? <int>[]);
  }
}

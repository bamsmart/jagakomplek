// 0119: riwayat perubahan pengurus yang terbaca.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/pengurus/audit_log_format.dart';

AuditLogEntry _entry({
  required String id,
  required String action,
  String module = 'houses',
  String? targetId = 'house-1',
  int second = 0,
  Map<String, Object?>? oldData,
  Map<String, Object?>? newData,
  String oldValue = '-',
  String newValue = '-',
}) {
  return AuditLogEntry(
    id: id,
    occurredAtWib: WibDateTime.wib(2026, 12, 17, 11, 0, second),
    actorName: 'Bu Rina',
    module: module,
    action: action,
    oldValue: oldValue,
    newValue: newValue,
    targetTable: module,
    targetId: targetId,
    oldData: oldData,
    newData: newData,
  );
}

const _fullOldRow = <String, Object?>{
  'id': '3f2b8c1e-0000-4000-8000-000000000001',
  'complex_id': '3f2b8c1e-0000-4000-8000-000000000002',
  'block': 'G',
  'number': '1',
  'gang': 'G',
  'status': 'occupied',
  'unique_code': 112,
  'created_at': '2026-12-01T00:00:00Z',
  'merged_into_house_id': null,
};

void main() {
  final id = lookupAppLocalizations(const Locale('id'));
  final en = lookupAppLocalizations(const Locale('en'));

  group('Riwayat perubahan pengurus', () {
    test('catatan UPDATE mentah disembunyikan bila ada catatan terbaca', () {
      final raw = _entry(
        id: 'raw',
        action: 'UPDATE',
        second: 1,
        oldData: _fullOldRow,
        newData: <String, Object?>{..._fullOldRow, 'number': '3'},
      );
      final readable = _entry(
        id: 'readable',
        action: 'Ubah data rumah G-1',
        oldData: const <String, Object?>{'block': 'G', 'number': '1'},
        newData: const <String, Object?>{'block': 'G', 'number': '3'},
      );
      final otherRaw = _entry(
        id: 'other',
        action: 'UPDATE',
        targetId: 'house-2',
        oldData: _fullOldRow,
        newData: <String, Object?>{..._fullOldRow, 'status': 'vacant'},
      );
      final shown = AuditLogFormat.visible(<AuditLogEntry>[
        raw,
        readable,
        otherRaw,
      ]);
      expect(shown.map((e) => e.id), <String>['readable', 'other']);
    });

    test('judul menyebut alamat lama dan baru', () {
      final readable = _entry(
        id: 'r',
        action: 'Ubah data rumah G-1',
        oldData: const <String, Object?>{'block': 'G', 'number': '1'},
        newData: const <String, Object?>{'block': 'G', 'number': '3'},
      );
      expect(AuditLogFormat.title(id, readable), 'Ubah data rumah G-1 → G-3');
      final raw = _entry(
        id: 'raw',
        action: 'UPDATE',
        oldData: _fullOldRow,
        newData: <String, Object?>{..._fullOldRow, 'number': '3'},
      );
      expect(AuditLogFormat.title(id, raw), 'Ubah data rumah G-1 → G-3');
      expect(AuditLogFormat.title(en, raw), 'Change house G-1 → G-3');
    });

    test('hanya kolom yang berubah, tanpa id dan kolom pembukuan', () {
      final raw = _entry(
        id: 'raw',
        action: 'UPDATE',
        oldData: _fullOldRow,
        newData: <String, Object?>{
          ..._fullOldRow,
          'number': '3',
          'status': 'vacant',
        },
      );
      final lines = AuditLogFormat.changeLines(id, raw);
      expect(lines, <String>['Nomor: 1 → 3', 'Status: Dihuni → Kosong']);
      expect(lines.join(' '), isNot(contains('3f2b8c1e')));
      expect(lines.join(' '), isNot(contains('112')));
    });

    test('nomor HP undangan pengurus disamarkan', () {
      final invite = _entry(
        id: 'inv',
        module: 'committee',
        action: 'Buat undangan pengurus',
        newData: const <String, Object?>{
          'role': 'bendahara',
          'target_phone': '081200000001',
        },
      );
      final lines = AuditLogFormat.changeLines(id, invite);
      expect(lines, contains('No. HP: ••••0001'));
      expect(lines.join(' '), isNot(contains('081200000001')));
    });

    test('label kategori memakai bahasa pengguna', () {
      expect(AuditLogFormat.moduleLabel(id, 'houses'), 'Rumah');
      expect(AuditLogFormat.moduleLabel(id, 'committee'), 'Pengurus');
      expect(AuditLogFormat.moduleLabel(id, 'privacy'), 'Privasi');
      expect(AuditLogFormat.moduleLabel(id, 'sesuatu_baru'), 'Lainnya');
      expect(AuditLogFormat.moduleLabel(en, 'houses'), 'Houses');
      final raw = _entry(
        id: 'p',
        module: 'payments',
        action: 'UPDATE',
        oldData: const <String, Object?>{'status': 'pending'},
        newData: const <String, Object?>{'status': 'paid'},
      );
      expect(AuditLogFormat.title(id, raw), 'Ubah data · Pembayaran');
    });

    test('catatan lama tanpa data terstruktur tetap terbaca', () {
      final legacy = _entry(
        id: 'l',
        action: 'Terima pembayaran A-06 Des',
        module: 'payments',
        oldValue: 'Menunggu',
        newValue: 'Lunas',
      );
      expect(AuditLogFormat.changeLines(id, legacy), <String>[
        'Menunggu → Lunas',
      ]);
      final created = _entry(
        id: 'c',
        action: 'Buat komplek baru',
        newValue: '40 rumah',
      );
      expect(AuditLogFormat.changeLines(id, created), <String>['40 rumah']);
    });
  });
}

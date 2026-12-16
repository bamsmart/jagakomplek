import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// SA-01: teks UI baru harus lewat l10n. Masih ada teks lama berbentuk
/// `Text('...')` di `lib/ui`; jumlahnya tidak boleh bertambah. Kalau Anda
/// memindahkan teks ke `.arb`, turunkan [maxLiterals] ke jumlah baru.
const maxLiterals = 216;

void main() {
  test('jumlah Text literal di lib/ui tidak bertambah', () {
    var count = 0;
    final where = <String>[];
    for (final f in Directory('lib/ui').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains("Text('")) {
          count++;
          where.add('${f.path}:${i + 1}');
        }
      }
    }
    expect(
      count,
      lessThanOrEqualTo(maxLiterals),
      reason:
          'Ada $count Text literal (batas $maxLiterals). Pakai '
          'AppLocalizations untuk teks baru. Lokasi terakhir: '
          '${where.reversed.take(5).join(', ')}',
    );
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// TA-05: real complexes must not open forms already filled with demo data.
/// A `TextEditingController(text: ...)` with a literal or a fixed amount has
/// to be guarded by `isDemoMode`, or be a sensible default listed below.
void main() {
  test('lib/ui tidak mengisi form nyata dengan data demo', () {
    const allowed = <String>[
      // Default yang masuk akal, bukan data demo.
      "'Tidak ada selisih'",
      "'Setor kas tunai ke rekening'",
      // Saran iuran awal di wizard buat komplek (D-05: saran nilai umum).
      'formatDigits(100000)',
    ];
    final offenders = <String>[];
    final pattern = RegExp(
      r'TextEditingController\(\s*text:\s*([^;]{0,160})',
      multiLine: true,
    );
    for (final f in Directory('lib/ui').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      for (final m in pattern.allMatches(src)) {
        final init = m.group(1)!;
        final literal =
            RegExp(r"^\s*'[^']+'").hasMatch(init) ||
            RegExp(r'^\s*RupiahFormatter\.formatDigits\(\d').hasMatch(init);
        if (!literal) continue;
        if (init.contains('isDemoMode') || init.contains('demo ?')) continue;
        if (allowed.any(init.contains)) continue;
        final line = src.substring(0, m.start).split('\n').length;
        offenders.add('${f.path}:$line ${init.split('\n').first.trim()}');
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}

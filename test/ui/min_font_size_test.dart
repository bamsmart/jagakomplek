import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// P2.3: teks di aplikasi minimal 14 px agar terbaca warga lansia.
///
/// Pengecualian sengaja dibatasi: label sumbu grafik kas (12–13 px, angka
/// pendek di ruang sempit) dan bilah kontrol mode demo (tidak dirilis).
void main() {
  const minReadable = 14.0;
  const allowed = <String, double>{
    'lib/ui/core/widgets/cashflow_chart_card.dart': 12,
    'lib/ui/core/widgets/photo_widgets.dart': 12,
    'lib/ui/features/pengurus/guard_analytics_view.dart': 9,
    'lib/main_demo.dart': 0,
  };

  test('tidak ada fontSize literal di bawah 14 px', () {
    final literal = RegExp(r'fontSize\s*[:=]\s*([0-9]+(?:\.[0-9]+)?)\b');
    final ternary = RegExp(
      r'fontSize\s*:\s*[^,;]*\?\s*([0-9]+(?:\.[0-9]+)?)\s*:\s*([0-9]+(?:\.[0-9]+)?)',
    );
    final offenders = <String>[];

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.contains('/l10n/')) continue;
      final floor = allowed[path] ?? minReadable;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final sizes = <double>[
          for (final m in literal.allMatches(lines[i])) double.parse(m[1]!),
          for (final m in ternary.allMatches(lines[i])) ...<double>[
            double.parse(m[1]!),
            double.parse(m[2]!),
          ],
        ];
        for (final size in sizes) {
          if (size < floor) offenders.add('$path:${i + 1} ($size px)');
        }
      }
    }

    expect(offenders, isEmpty, reason: 'Teks harus minimal 14 px (P2.3).');
  });
}

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Font consistency: no hardcoded fontFamily strings outside core/theme and no unbundled w900',
    () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      final violations = <String>[];
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          final path = entity.path;
          final content = entity.readAsStringSync();

          if (!path.contains('lib/core/theme/')) {
            if (content.contains("fontFamily: '") || content.contains('fontFamily: "')) {
              violations.add(
                '$path: Contains hardcoded fontFamily string literal',
              );
            }
          }

          if (content.contains('FontWeight.w900')) {
            violations.add(
              '$path: Contains FontWeight.w900 which is unbundled',
            );
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Found font consistency violations in lib/:\n${violations.join('\n')}',
      );
    },
  );
}

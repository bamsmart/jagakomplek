import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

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
            if (content.contains("fontFamily: '") ||
                content.contains('fontFamily: "')) {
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

  test(
    'Font consistency: button textStyle overrides outside core/theme preserve fontFamily',
    () {
      final libDir = Directory('lib');
      final pattern = RegExp(
        r'textStyle:\s*(?:const\s+)?TextStyle\(([^)]*)\)',
        multiLine: true,
      );
      final violations = <String>[];

      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is File &&
            entity.path.endsWith('.dart') &&
            !entity.path.contains('lib/core/theme/')) {
          final content = entity.readAsStringSync();
          for (final match in pattern.allMatches(content)) {
            final body = match.group(1) ?? '';
            if (!body.contains('fontFamily:')) {
              violations.add('${entity.path}: ${match.group(0)}');
            }
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Button textStyle overrides without fontFamily render invisible on '
            'PWA (--no-web-resources-cdn). Use AppButtonStyles.buttonText(...):\n'
            '${violations.join('\n')}',
      );
    },
  );

  test(
    'ChipThemeData has high-contrast labelStyle and secondaryLabelStyle with fontFamily',
    () {
      for (final variant in AppThemeVariant.values) {
        AppThemeController.instance.debugSet(variant);
        final theme = AppTheme.buildTheme();
        final labelStyle = theme.chipTheme.labelStyle;
        final secondaryLabelStyle = theme.chipTheme.secondaryLabelStyle;

        expect(labelStyle?.fontFamily, isNotNull);
        expect(secondaryLabelStyle?.fontFamily, isNotNull);
        expect(labelStyle?.color, AppColors.textPrimary);
        expect(secondaryLabelStyle?.color, AppColors.onPrimary);
      }
      AppThemeController.instance.debugSet(AppThemeVariant.kawung);
    },
  );

  testWidgets(
    'Rendered ChoiceChip, FilterChip, and SegmentedButton have visible selected text across all themes',
    (tester) async {
      TextStyle paintedStyle(String label) {
        final render = tester.renderObject<RenderParagraph>(find.text(label));
        return render.text.style!;
      }

      for (final variant in AppThemeVariant.values) {
        AppThemeController.instance.debugSet(variant);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.buildTheme(),
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  ChoiceChip(
                    selected: true,
                    onSelected: (_) {},
                    label: const Text('Choice On'),
                  ),
                  ChoiceChip(
                    selected: false,
                    onSelected: (_) {},
                    label: const Text('Choice Off'),
                  ),
                  FilterChip(
                    selected: true,
                    onSelected: (_) {},
                    labelStyle: AppButtonStyles.buttonText(
                      fontSize: 14,
                    ).copyWith(color: AppColors.onPrimary),
                    label: const Text('Filter On'),
                  ),
                  FilterChip(
                    onSelected: (_) {},
                    labelStyle: AppButtonStyles.buttonText(
                      fontSize: 14,
                    ).copyWith(color: AppColors.textPrimary),
                    label: const Text('Filter Off'),
                  ),
                  SegmentedButton<String>(
                    segments: const <ButtonSegment<String>>[
                      ButtonSegment<String>(value: 'on', label: Text('Seg On')),
                      ButtonSegment<String>(
                        value: 'off',
                        label: Text('Seg Off'),
                      ),
                    ],
                    selected: const <String>{'on'},
                    onSelectionChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final choiceOn = paintedStyle('Choice On');
        final choiceOff = paintedStyle('Choice Off');
        final filterOn = paintedStyle('Filter On');
        final filterOff = paintedStyle('Filter Off');
        final segOn = paintedStyle('Seg On');
        final segOff = paintedStyle('Seg Off');

        expect(choiceOn.color, AppColors.onPrimary);
        expect(choiceOn.fontFamily, isNotNull);
        expect(choiceOff.color, AppColors.textPrimary);
        expect(choiceOff.fontFamily, isNotNull);

        expect(filterOn.color, AppColors.onPrimary);
        expect(filterOn.fontFamily, isNotNull);
        expect(filterOff.color, AppColors.textPrimary);
        expect(filterOff.fontFamily, isNotNull);

        expect(segOn.color, AppColors.onPrimary);
        expect(segOn.fontFamily, isNotNull);
        expect(segOff.color, AppColors.textPrimary);
        expect(segOff.fontFamily, isNotNull);
      }
      AppThemeController.instance.debugSet(AppThemeVariant.kawung);
    },
  );
}

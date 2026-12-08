import 'dart:convert';
import 'dart:io';

/// Audits Jaga Komplek localization integrity:
/// 1. 100% key & placeholder parity across `app_{id,en,jv,su,bew}.arb` (no missing/extra/empty keys).
/// 2. Zero hardcoded `labelText`, `hintText`, and `title: const Text('...')` in `lib/ui/`.
/// 3. Informational inventory of remaining raw `Text('...')` calls for progressive sweeps.
///
/// Run from project root:
/// ```bash
/// dart run tool/audit_hardcoded_l10n.dart
/// ```
void main() {
  final root = Directory.current;
  final arbFiles = <String, File>{
    'id': File('${root.path}/lib/l10n/app_id.arb'),
    'en': File('${root.path}/lib/l10n/app_en.arb'),
    'jv': File('${root.path}/lib/l10n/app_jv.arb'),
    'su': File('${root.path}/lib/l10n/app_su.arb'),
    'bew': File('${root.path}/lib/l10n/app_bew.arb'),
  };

  final failures = <String>[];

  // 1. ARB key, empty value, and placeholder parity check.
  final arbMaps = <String, Map<String, String>>{};
  for (final entry in arbFiles.entries) {
    if (!entry.value.existsSync()) {
      failures.add('Missing ARB file: ${entry.value.path}');
      continue;
    }
    final decoded =
        jsonDecode(entry.value.readAsStringSync()) as Map<String, dynamic>;
    final strings = <String, String>{};
    for (final kv in decoded.entries) {
      if (kv.key.startsWith('@')) continue;
      if (kv.value is! String) {
        failures.add(
          '[${entry.key}] Non-string value for key "${kv.key}": ${kv.value}',
        );
        continue;
      }
      final val = kv.value as String;
      if (val.trim().isEmpty) {
        failures.add('[${entry.key}] Empty translation for key "${kv.key}"');
      }
      strings[kv.key] = val;
    }
    arbMaps[entry.key] = strings;
  }

  final template = arbMaps['id'] ?? const <String, String>{};
  final placeholderRegex = RegExp(r'\{([a-zA-Z0-9_]+)\}');

  for (final locale in <String>['en', 'jv', 'su', 'bew']) {
    final target = arbMaps[locale];
    if (target == null) continue;

    final missing = template.keys.where((k) => !target.containsKey(k)).toList()
      ..sort();
    final extra = target.keys.where((k) => !template.containsKey(k)).toList()
      ..sort();

    if (missing.isNotEmpty) {
      failures.add(
        '[$locale] Missing ${missing.length} keys vs app_id.arb: ${missing.join(', ')}',
      );
    }
    if (extra.isNotEmpty) {
      failures.add(
        '[$locale] Extra ${extra.length} keys not in app_id.arb: ${extra.join(', ')}',
      );
    }

    for (final key in template.keys) {
      final baseVal = template[key];
      final locVal = target[key];
      if (baseVal == null || locVal == null) continue;
      final basePlaceholders = placeholderRegex
          .allMatches(baseVal)
          .map((m) => m.group(1)!)
          .toSet();
      final locPlaceholders = placeholderRegex
          .allMatches(locVal)
          .map((m) => m.group(1)!)
          .toSet();
      if (basePlaceholders.length != locPlaceholders.length ||
          !basePlaceholders.containsAll(locPlaceholders)) {
        failures.add(
          '[$locale] Placeholder mismatch on "$key": expected $basePlaceholders, got $locPlaceholders',
        );
      }
    }
  }

  // 2. Scan lib/ui/ for disallowed hardcoded form labels, hints, and titles.
  final uiDir = Directory('${root.path}/lib/ui');
  if (!uiDir.existsSync()) {
    failures.add('Missing lib/ui directory at ${uiDir.path}');
  } else {
    final labelHintRegex = RegExp(r'''\b(labelText|hintText)\s*:\s*['"]''');
    final constTitleTextRegex = RegExp(
      r'''\btitle\s*:\s*const\s+Text\s*\(\s*['"]''',
    );
    final rawTextRegex = RegExp(r'''\bText\s*\(\s*['"][^'"]{2,}['"]''');

    final uiFiles =
        uiDir
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));

    var remainingBodyTextCount = 0;
    final bodyTextByFile = <String, int>{};

    for (final file in uiFiles) {
      final relPath = file.path.replaceFirst('${root.path}/', '');
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final trimmed = line.trimLeft();
        if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;

        if (labelHintRegex.hasMatch(line)) {
          failures.add(
            '$relPath:${i + 1} Hardcoded labelText/hintText: ${trimmed.trim()}',
          );
        }
        if (constTitleTextRegex.hasMatch(line)) {
          failures.add(
            '$relPath:${i + 1} Hardcoded title: const Text(...): ${trimmed.trim()}',
          );
        }
        if (rawTextRegex.hasMatch(line)) {
          remainingBodyTextCount++;
          bodyTextByFile[relPath] = (bodyTextByFile[relPath] ?? 0) + 1;
        }
      }
    }

    stdout.writeln(
      'ARB keys verified: ${template.length} keys x ${arbMaps.length} locales (id, en, jv, su, bew).',
    );
    stdout.writeln(
      'Informational: $remainingBodyTextCount secondary inline Text literals remain across ${bodyTextByFile.length} UI files.',
    );
  }

  if (failures.isNotEmpty) {
    stderr.writeln(
      '\nLocalization audit FAILED with ${failures.length} issue(s):',
    );
    for (final issue in failures) {
      stderr.writeln('  - $issue');
    }
    exitCode = 1;
    return;
  }

  stdout.writeln(
    'Localization audit PASSED (100% ARB parity, 0 hardcoded labelText/hintText, 0 hardcoded title: const Text).',
  );
}

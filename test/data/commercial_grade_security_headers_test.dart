import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/main.dart';

void main() {
  group('Commercial-Grade Cloudflare Security & Zero-Crash Readiness', () {
    test('web/_headers enforces Cloudflare security & cache headers', () {
      final headersFile = File('web/_headers');
      expect(headersFile.existsSync(), isTrue);

      final content = headersFile.readAsStringSync();
      expect(content, contains('Strict-Transport-Security:'));
      expect(content, contains('X-Content-Type-Options: nosniff'));
      expect(content, contains('X-Frame-Options: DENY'));
      expect(
        content,
        contains('Referrer-Policy: strict-origin-when-cross-origin'),
      );
      expect(
        content,
        contains('Cross-Origin-Opener-Policy: same-origin-allow-popups'),
      );
      expect(content, contains('Permissions-Policy:'));
      expect(content, contains("frame-ancestors 'none'"));
      expect(content, contains("object-src 'none'"));
      expect(content, contains('upgrade-insecure-requests'));
      expect(content, contains('/index.html'));
      expect(content, contains('Cache-Control: no-cache, must-revalidate'));
      // Build files keep their name between releases: a long cache leaves
      // phones on an old icon font, and new icons show as blank space.
      expect(content, isNot(contains('immutable')));
    });

    testWidgets(
      'buildFriendlyErrorWidget renders calm fallback without throwing',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: buildFriendlyErrorWidget(
              FlutterErrorDetails(exception: StateError('synthetic')),
            ),
          ),
        );
        expect(
          find.text('Tampilan mengalami kendala sementara'),
          findsOneWidget,
        );
      },
    );
  });
}

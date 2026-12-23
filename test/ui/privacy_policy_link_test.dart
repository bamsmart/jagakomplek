import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/core/widgets/privacy_policy_link.dart';

void main() {
  const channel = MethodChannel('com.yubana.jagakomplek/media_ocr');

  Future<void> pumpAndTap(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('id'),
        home: Scaffold(body: PrivacyPolicyLink()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kebijakan privasi'));
    await tester.pumpAndSettle();
  }

  testWidgets('link membuka halaman kebijakan privasi di browser', (
    tester,
  ) async {
    MethodCall? sent;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      sent = call;
      return true;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    await pumpAndTap(tester);

    expect(sent?.method, 'openUrl');
    expect(sent?.arguments, <String, Object?>{
      'url': OnboardingLinks.privacyPolicy,
    });
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('tanpa browser, alamat disalin dan pengguna diberi tahu', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => false,
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(channel, null)
        ..setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await pumpAndTap(tester);

    expect(copied, OnboardingLinks.privacyPolicy);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  test('alamat di aplikasi cocok dengan halaman statis yang diterbitkan', () {
    final page = Uri.parse(OnboardingLinks.privacyPolicy).pathSegments.last;
    expect(File('web/$page.html').existsSync(), isTrue);
    expect(File('web/hapus-akun.html').existsSync(), isTrue);
  });
}

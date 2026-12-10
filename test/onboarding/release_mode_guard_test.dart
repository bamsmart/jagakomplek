import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/ui/features/auth/login_and_pin_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Run with `flutter test --dart-define=DEMO_MODE=false` (CI does) to check
/// the release build. In a normal test run the demo build is active and the
/// trial roles must still be there.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('versi rilis tidak menampilkan peran uji coba', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = KomplekRepository.createPilotDemo();
    final session = AppSession(repo);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        home: AppSessionScope(
          session: session,
          child: LoginView(
            repository: repo,
            nav: AppNavigationController(initialRoute: AppRoute.login),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final demoRows = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('demo_account_'),
    );
    if (BackendEnvironment.isDemoBuild) {
      expect(demoRows, findsWidgets);
      expect(
        find.byKey(const ValueKey<String>('login_server_missing_card')),
        findsNothing,
      );
    } else {
      expect(demoRows, findsNothing);
      expect(find.text('Coba peran uji coba pilot'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('login_server_missing_card')),
        findsOneWidget,
      );
    }
  });
}

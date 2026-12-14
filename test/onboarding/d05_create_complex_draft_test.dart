import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/create_complex_draft_store.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('draf terpisah per akun dan kedaluwarsa setelah 14 hari', () async {
    final store = CreateComplexDraftStore();
    final t0 = DateTime.utc(2026, 12, 2);
    await store.save('akun-a', <String, Object?>{'complexName': 'A'}, now: t0);
    expect((await store.load('akun-a', now: t0))!['complexName'], 'A');
    expect(await store.load('akun-b', now: t0), isNull);
    expect(
      await store.load('akun-a', now: t0.add(const Duration(days: 15))),
      isNull,
    );
    // Draf kedaluwarsa ikut dihapus.
    expect(await store.load('akun-a', now: t0), isNull);
  });

  testWidgets('isian tadi dipulihkan dan bisa mulai dari awal', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = CreateComplexDraftStore();
    await store.save('local', <String, Object?>{
      'complexName': 'Griya Asri',
      'founderName': 'Ibu Ratna',
      'phone': '081234567890',
      'block': 'B',
      'step': 1,
      'opId': 'cx_tetap',
    });
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('id'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        home: CreateComplexView(
          repository: KomplekRepository.createPilotDemo(),
          nav: AppNavigationController(initialRoute: AppRoute.createComplex),
          draftStore: store,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('create_step_title_1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('create_draft_restored')),
      findsOneWidget,
    );
    expect(find.text('B'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('create_start_over')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('create_step_title_0')),
      findsOneWidget,
    );
    expect(find.text('Griya Asri'), findsNothing);
    expect(await store.load('local'), isNull);
  });
}

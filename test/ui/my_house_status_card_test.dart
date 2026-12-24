import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/warga/kas_and_status_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Kartu "Rumah Anda" di Status iuran semua rumah: judul dan status punya
/// ruang cukup, tombol Bayar menempel ke sisi kanan.
void main() {
  final card = find.byKey(const ValueKey<String>('status_my_house_card'));

  setUpAll(() async {
    // Real glyph widths: the default test font is far wider than Geist.
    final loader = FontLoader('Geist');
    for (final weight in <int>[400, 500, 600, 700]) {
      loader.addFont(rootBundle.load('assets/fonts/Geist-$weight.ttf'));
    }
    await loader.load();
  });

  Future<KomplekRepository> pumpStatus(
    WidgetTester tester, {
    required double width,
    double textScale = 1,
  }) async {
    final repo = KomplekRepository.createPilotDemo();
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere(
        (u) => !u.hasCommitteeRole && u.houseIds.isNotEmpty,
      ),
      mode: AppMode.warga,
    );
    await tester.binding.setSurfaceSize(Size(width, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildTheme(),
        locale: const Locale('id'),
        supportedLocales: const <Locale>[Locale('id')],
        localizationsDelegates: appLocalizationsDelegates,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: app!,
        ),
        home: AllHousesStatusView(
          repository: repo,
          nav: AppNavigationController(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return repo;
  }

  testWidgets('judul dan status satu baris, tombol Bayar di kanan', (
    tester,
  ) async {
    final repo = await pumpStatus(tester, width: 360);

    final title = find.descendant(of: card, matching: find.text('Rumah Anda'));
    final badge = find.descendant(
      of: card,
      matching: find.text(repo.currentHouse.displayLabel),
    );
    final note = find.descendant(
      of: card,
      matching: find.textContaining('Belum bayar · '),
    );
    final button = find.descendant(
      of: card,
      matching: find.bySubtype<FilledButton>(),
    );

    expect(
      tester.getCenter(badge).dy,
      moreOrLessEquals(tester.getCenter(title).dy, epsilon: 3),
    );
    expect(tester.getSize(note).height, lessThan(28));
    expect(
      tester.getRect(card).right - tester.getRect(button).right,
      lessThanOrEqualTo(12),
    );
  });

  testWidgets('penjelasan privasi ada di balik ikon info', (tester) async {
    final repo = await pumpStatus(tester, width: 360);
    final info = find.textContaining('demi privasi warga');
    expect(info, findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('status_privacy_info')));
    await tester.pumpAndSettle();
    expect(info, findsOneWidget);
    expect(
      find.textContaining('(${repo.currentHouse.displayLabel})'),
      findsOneWidget,
    );

    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();
    expect(info, findsNothing);
  });

  testWidgets('layar sempit dan huruf besar tidak terpotong', (tester) async {
    await pumpStatus(tester, width: 320, textScale: 1.3);
    expect(card, findsOneWidget);
  });
}

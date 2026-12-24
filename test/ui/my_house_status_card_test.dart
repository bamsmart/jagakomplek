import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/warga/kas_and_status_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Kartu "Rumah Anda" di Status iuran semua rumah: judul dan status punya
/// ruang cukup, tombol Bayar menempel ke sisi kanan.
void main() {
  final card = find.byKey(const ValueKey<String>('status_my_house_card'));

  setUpAll(() async {
    // Real glyph widths: the default test font is far wider than the app's.
    final manifest =
        json.decode(await rootBundle.loadString('FontManifest.json'))
            as List<dynamic>;
    for (final entry in manifest.cast<Map<String, dynamic>>()) {
      final loader = FontLoader(entry['family'] as String);
      for (final font in entry['fonts'] as List<dynamic>) {
        loader.addFont(
          rootBundle.load((font as Map<String, dynamic>)['asset'] as String),
        );
      }
      await loader.load();
    }
  });

  tearDown(
    () => AppThemeController.instance.debugSet(AppThemeVariant.fallback),
  );

  KomplekRepository repoWith(BillStatus status) {
    final repo = KomplekRepository.createPilotDemo();
    void actAs({required bool committee}) => repo.switchDemoAccount(
      repo.demoAccounts.firstWhere(
        (u) => u.hasCommitteeRole == committee && u.houseIds.isNotEmpty,
      ),
      mode: committee ? AppMode.pengurus : AppMode.warga,
    );
    actAs(committee: false);
    if (status == BillStatus.unpaid) return repo;

    final house = repo.currentHouse;
    final open = repo.bills
        .where((b) => b.houseId == house.id && b.status == BillStatus.unpaid)
        .toList();
    final sent = repo.submitPayment(
      house: house,
      selectedMonths: open.map((b) => b.month).toList(),
      bankAccountId: 'acc_bca_rina',
      totalTransferIdr:
          open.fold<int>(0, (s, b) => s + b.remainingIdr) + house.uniqueCode,
      rawOcrText: null,
      proofImageBytes: null,
    );
    expect(sent.isSuccess, isTrue);
    if (status == BillStatus.paid) {
      actAs(committee: true);
      expect(
        repo
            .verifyPayment(paymentId: sent.valueOrNull!.id, approve: true)
            .isSuccess,
        isTrue,
      );
      actAs(committee: false);
    }
    return repo;
  }

  Future<KomplekRepository> pumpStatus(
    WidgetTester tester, {
    required double width,
    double textScale = 1,
    BillStatus status = BillStatus.unpaid,
    Locale locale = const Locale('id'),
  }) async {
    final repo = repoWith(status);
    await tester.binding.setSurfaceSize(Size(width, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildTheme(),
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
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

  const notes = <BillStatus, String>{
    BillStatus.unpaid: 'Belum bayar · ',
    BillStatus.pendingVerification: 'Menunggu verifikasi bendahara',
    BillStatus.paid: 'Lunas bulan ini',
  };
  for (final theme in AppThemeVariant.values) {
    for (final MapEntry(key: status, value: note) in notes.entries) {
      testWidgets('tema ${theme.label}, status ${status.name}', (tester) async {
        AppThemeController.instance.debugSet(theme);
        await pumpStatus(tester, width: 360, status: status);

        final noteText = find.descendant(
          of: card,
          matching: find.textContaining(note),
        );
        expect(tester.getSize(noteText).height, lessThan(28));
        expect(
          find.descendant(of: card, matching: find.bySubtype<FilledButton>()),
          status == BillStatus.unpaid ? findsOneWidget : findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('status_privacy_info')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('demi privasi warga'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('tema ${theme.label}: layar sempit, huruf besar, 5 bahasa', (
      tester,
    ) async {
      AppThemeController.instance.debugSet(theme);
      for (final locale in AppLocalizations.supportedLocales) {
        await pumpStatus(tester, width: 320, textScale: 1.3, locale: locale);
        expect(card, findsOneWidget);
      }
    });
  }
}

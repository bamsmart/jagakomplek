import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/features/warga/kas_and_status_views.dart';
import 'package:jaga_komplek/ui/features/warga/titip_rumah_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Ditemukan lewat ketuk acak di semua layar: isi terpotong saat HP dimiringkan
/// atau huruf dibesarkan.
void main() {
  Future<void> pumpAt(
    WidgetTester tester,
    Size size,
    Widget child, {
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: app!,
        ),
        home: child,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Matriks Tahunan bisa digulir sampai rumah saat HP miring', (
    tester,
  ) async {
    final repo = KomplekRepository.createPilotDemo();
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere(
        (u) => !u.hasCommitteeRole && u.houseIds.isNotEmpty,
      ),
      mode: AppMode.warga,
    );
    await pumpAt(
      tester,
      const Size(844, 390),
      AllHousesStatusView(repository: repo, nav: AppNavigationController()),
      textScale: 1.3,
    );
    await tester.tap(find.byKey(const ValueKey<String>('status_tab_matrix')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(
      find.byKey(const ValueKey<String>('matrix_list')),
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.textContaining(RegExp(r'^[A-Z]-?\d+')).hitTestable(),
      findsWidgets,
    );
  });

  testWidgets('nama penghuni panjang tidak memotong pilihan rumah', (
    tester,
  ) async {
    final repo = KomplekRepository.createPilotDemo();
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere((u) => u.hasCommitteeRole),
      mode: AppMode.pengurus,
    );
    await pumpAt(
      tester,
      const Size(320, 640),
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showTitipRumahFormSheet(context, repository: repo),
            child: const Text('buka'),
          ),
        ),
      ),
      textScale: 1.3,
    );
    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('titip_rumah_house_dropdown')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('foto besar tidak terpotong saat HP miring', (tester) async {
    await pumpAt(
      tester,
      const Size(640, 320),
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => AppPhotoViewerDialog.show(
              context,
              items: const <PhotoGalleryItem>[
                PhotoGalleryItem(
                  title: 'Gang Mawar',
                  subtitle: 'Difoto Pak Joko pukul 22.15 WIB',
                ),
              ],
            ),
            child: const Text('buka'),
          ),
        ),
      ),
      textScale: 1.3,
    );
    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();
    expect(find.text('Difoto Pak Joko pukul 22.15 WIB'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

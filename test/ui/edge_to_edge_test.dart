import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/platform/system_bars.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Android 15+ draws every app edge-to-edge: the status bar, the navigation
/// bar (3-button or gesture) and display cutouts sit on top of the app.
/// This walks every screen with those insets applied and checks that no
/// text or icon is left underneath them, both at the top of each scroll view
/// and after scrolling to the end.
void main() {
  const wargaRoutes = <AppRoute>[
    AppRoute.wargaHome,
    AppRoute.wargaTagihan,
    AppRoute.wargaBayar,
    AppRoute.wargaUploadBukti,
    AppRoute.wargaRiwayatBayar,
    AppRoute.wargaKas,
    AppRoute.wargaLaporan,
    AppRoute.wargaStatusRumah,
    AppRoute.wargaLapor,
    AppRoute.wargaKeluhan,
    AppRoute.wargaDarurat,
    AppRoute.wargaInfo,
    AppRoute.wargaPengumuman,
    AppRoute.wargaRating,
    AppRoute.wargaKeaktifan,
    AppRoute.wargaProfil,
    AppRoute.wargaSaran,
    AppRoute.wargaPasang,
    AppRoute.wargaKomunitas,
    AppRoute.wargaNotifikasi,
    AppRoute.wargaSewa,
    AppRoute.wargaDaftar,
    AppRoute.wargaMenunggu,
    AppRoute.login,
  ];
  const satpamRoutes = <AppRoute>[
    AppRoute.satpamHome,
    AppRoute.satpamRiwayatPatroli,
    AppRoute.satpamRumahTitipan,
    AppRoute.satpamTugasKeluhan,
    AppRoute.satpamDarurat,
    AppRoute.satpamJadwal,
    AppRoute.satpamAktivitas,
    AppRoute.satpamIzin,
    AppRoute.satpamPoin,
    AppRoute.satpamSlip,
    AppRoute.satpamKasbon,
    AppRoute.satpamAturan,
    AppRoute.satpamPos,
    AppRoute.satpamMasukShift,
  ];
  const adminSections = <String>[
    'Perlu tindakan',
    'Rumah & warga',
    'Iuran & mutasi',
    'Jadwal & patroli',
    'Keuangan & laporan',
    'Keluhan & pengumuman',
    'Pengurus & pengaturan',
    'Sistem & setup',
  ];

  // Logical sizes and insets of real devices.
  const devices = <_Device>[
    // Pixel-class phone, 3-button navigation, punch-hole status bar.
    _Device('3-tombol', Size(412, 915), EdgeInsets.fromLTRB(0, 52, 0, 48)),
    // Gesture navigation (thin handle).
    _Device('gestur', Size(360, 800), EdgeInsets.fromLTRB(0, 32, 0, 24)),
    // Landscape with the camera cutout on the left.
    _Device('landscape', Size(915, 412), EdgeInsets.fromLTRB(52, 24, 48, 0)),
  ];

  group('system bar colors', () {
    tearDown(
      () => AppThemeController.instance.debugSet(AppThemeVariant.fallback),
    );

    test('Android 10+ draws edge-to-edge with transparent bars', () {
      for (final sdk in <int>[29, 34, 35, 36]) {
        final style = AppSystemBars.overlayStyle(sdkInt: sdk);
        expect(style.statusBarColor, Colors.transparent);
        expect(style.systemNavigationBarColor, Colors.transparent);
        expect(style.statusBarIconBrightness, Brightness.dark);
        expect(style.systemNavigationBarIconBrightness, Brightness.dark);
      }
    });

    test('navigation buttons follow the color under them', () {
      AppThemeController.instance.debugSet(AppThemeVariant.papanPos);
      final style = AppSystemBars.overlayStyle(
        bottom: AppColors.darkInk,
        sdkInt: 35,
      );
      expect(style.systemNavigationBarIconBrightness, Brightness.light);
    });

    test('older Android gets a solid bar it can draw', () {
      final oreo = AppSystemBars.overlayStyle(sdkInt: 27);
      expect(oreo.systemNavigationBarColor, AppColors.background);
      expect(oreo.systemNavigationBarIconBrightness, Brightness.dark);
      final nougat = AppSystemBars.overlayStyle(sdkInt: 24);
      expect(nougat.systemNavigationBarColor, AppColors.darkInk);
      expect(nougat.systemNavigationBarIconBrightness, Brightness.light);
    });

    testWidgets('warga bottom bar sets dark-bar buttons in Papan Pos', (
      tester,
    ) async {
      AppThemeController.instance.debugSet(AppThemeVariant.papanPos);
      await tester.pumpWidget(
        JagaKomplekApp(repository: KomplekRepository.createPilotDemo()),
      );
      await tester.pumpAndSettle();
      final regions = tester
          .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.byWidgetPredicate(
              (w) => w is AnnotatedRegion<SystemUiOverlayStyle>,
            ),
          )
          .map((r) => r.value.systemNavigationBarIconBrightness);
      expect(regions, contains(Brightness.light));
    });
  });

  for (final device in devices) {
    testWidgets('no content under system bars (${device.name})', (
      tester,
    ) async {
      AppThemeController.instance.debugSet(AppThemeVariant.kawung);
      const dpr = 3.0;
      tester.view
        ..devicePixelRatio = dpr
        ..physicalSize = device.size * dpr
        ..padding = FakeViewPadding(
          left: device.insets.left * dpr,
          top: device.insets.top * dpr,
          right: device.insets.right * dpr,
          bottom: device.insets.bottom * dpr,
        )
        ..viewPadding = FakeViewPadding(
          left: device.insets.left * dpr,
          top: device.insets.top * dpr,
          right: device.insets.right * dpr,
          bottom: device.insets.bottom * dpr,
        );
      addTearDown(tester.view.reset);

      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        // Square test glyphs overflow some rows; layout is covered elsewhere.
        if (details.exceptionAsString().contains('overflowed')) return;
        previousOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = previousOnError);

      final failures = <String>{};
      Future<void> audit(String where) async {
        await tester.pumpAndSettle();
        failures.addAll(await _auditInsets(tester, where, device));
      }

      final repo = KomplekRepository.createPilotDemo();
      final nav = AppNavigationController();
      await tester.pumpWidget(
        JagaKomplekApp(repository: repo, navController: nav),
      );
      await tester.pumpAndSettle();
      for (final route in wargaRoutes) {
        nav.go(route);
        await audit(route.path);
      }
      nav.go(AppRoute.pengurusDashboard);
      await audit('/pengurus');
      for (final section in adminSections) {
        nav.selectAdminSection(section);
        await audit('/pengurus · $section');
      }

      final guardRepo = KomplekRepository.createPilotDemo();
      guardRepo.switchDemoAccount(
        guardRepo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
      );
      final guardNav = AppNavigationController(
        initialRoute: AppRoute.satpamHome,
      );
      await tester.pumpWidget(
        JagaKomplekApp(
          key: UniqueKey(),
          repository: guardRepo,
          navController: guardNav,
        ),
      );
      await tester.pumpAndSettle();
      for (final route in satpamRoutes) {
        guardNav.go(route);
        await audit(route.path);
      }

      expect(_checked, greaterThan(500));
      expect(failures, isEmpty, reason: failures.join('\n'));
    });
  }
}

class _Device {
  const _Device(this.name, this.size, this.insets);
  final String name;
  final Size size;
  final EdgeInsets insets;
}

int _checked = 0;

Future<Set<String>> _auditInsets(
  WidgetTester tester,
  String where,
  _Device device,
) async {
  final out = <String>{};
  final screen = Offset.zero & device.size;
  final safe = device.insets.deflateRect(screen);

  // Phase 1: everything at rest. Nothing may sit under the status bar or a
  // side cutout (scroll views start below them).
  for (final (label, rect) in _visibleTexts(tester, screen)) {
    _checked++;
    if (rect.top < safe.top - 0.5 ||
        rect.left < safe.left - 0.5 ||
        rect.right > safe.right + 0.5) {
      out.add('$where · "$label" at ${_fmt(rect)} (top/side)');
    }
  }

  // Phase 2: scroll every vertical scroll view to its end. The last item must
  // clear the navigation bar so it can be read and tapped.
  final scrollables = tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .where((s) => s.position.axis == Axis.vertical)
      .toList();
  for (final s in scrollables) {
    if (s.position.maxScrollExtent > 0) {
      s.position.jumpTo(s.position.maxScrollExtent);
    }
  }
  await tester.pump();
  for (final (label, rect) in _visibleTexts(tester, screen)) {
    _checked++;
    if (rect.bottom > safe.bottom + 0.5) {
      out.add('$where · "$label" at ${_fmt(rect)} (bottom)');
    }
  }
  for (final s in scrollables) {
    if (s.mounted) s.position.jumpTo(0);
  }
  await tester.pump();
  return out;
}

Iterable<(String, Rect)> _visibleTexts(WidgetTester tester, Rect screen) sync* {
  for (final element in find.byType(RichText).evaluate()) {
    final box = element.renderObject;
    if (box is! RenderParagraph || !box.attached || !box.hasSize) continue;
    final text = box.text.toPlainText().trim();
    if (text.isEmpty) continue;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    // Only what is actually on screen, and not clipped away by a scroll view.
    final clip = _visibleClip(box, screen);
    final visible = rect.intersect(clip);
    if (visible.width <= 1 || visible.height <= 1) continue;
    yield (text.length > 40 ? '${text.substring(0, 40)}…' : text, visible);
  }
}

/// The part of the screen a render object can paint into, after the clips of
/// the scroll views around it.
Rect _visibleClip(RenderObject object, Rect screen) {
  var clip = screen;
  RenderObject? node = object.parent;
  while (node != null) {
    if (node is RenderViewportBase && node.hasSize) {
      final r = MatrixUtils.transformRect(
        node.getTransformTo(null),
        Offset.zero & node.size,
      );
      clip = clip.intersect(r);
    }
    node = node.parent;
  }
  return clip;
}

String _fmt(Rect r) =>
    '(${r.left.toStringAsFixed(0)},${r.top.toStringAsFixed(0)}'
    '-${r.right.toStringAsFixed(0)},${r.bottom.toStringAsFixed(0)})';

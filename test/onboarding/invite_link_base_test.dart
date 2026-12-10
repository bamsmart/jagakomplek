// Link undangan harus memakai alamat PWA yang benar-benar aktif, bukan
// alamat contoh jagakomplek.pages.dev.
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  group('Alamat link undangan', () {
    test('di browser memakai alamat halaman yang sedang dibuka', () {
      expect(
        OnboardingLinks.resolveWebBase(
          isWeb: true,
          pageOrigin: 'https://jaga-komplek-pwa.bamsmart-id.workers.dev',
        ),
        'https://jaga-komplek-pwa.bamsmart-id.workers.dev',
      );
    });

    test('di aplikasi Android memakai PUBLIC_WEB_URL bila diisi', () {
      expect(
        OnboardingLinks.resolveWebBase(
          isWeb: false,
          fromBuild: 'https://warga.contoh.id/',
        ),
        'https://warga.contoh.id',
      );
    });

    test('tanpa pengaturan memakai alamat PWA rilis, bukan pages.dev', () {
      final base = OnboardingLinks.resolveWebBase(isWeb: false);
      expect(base, OnboardingLinks.defaultWebBase);
      expect(base, isNot(contains('pages.dev')));
      expect(
        OnboardingLinks.resolveWebBase(isWeb: false, fromBuild: '  '),
        OnboardingLinks.defaultWebBase,
      );
    });

    test('link yang dibuat bisa dibaca balik menjadi kodenya', () {
      final link = OnboardingLinks.join('JZDWQDS3');
      expect(link, endsWith('/gabung/JZDWQDS3'));
      expect(OnboardingLinks.extractCode(link), 'JZDWQDS3');
      expect(
        OnboardingLinks.extractCode(
          'https://jagakomplek.pages.dev/gabung/JZDWQDS3',
        ),
        'JZDWQDS3',
      );
    });

    test('kode dari alamat pembuka terbaca sebelum slide perkenalan', () {
      expect(AppRouteInformationParser.codesFromPath('/gabung/jzdwqds3'), (
        invite: 'JZDWQDS3',
        pos: null,
      ));
      expect(AppRouteInformationParser.codesFromPath('/pos/ABCD2345/'), (
        invite: null,
        pos: 'ABCD2345',
      ));
      expect(AppRouteInformationParser.codesFromPath('/warga'), (
        invite: null,
        pos: null,
      ));
      // Link satpam HP pribadi dan HP pos memakai alamat yang sama.
      expect(OnboardingLinks.posPairing('ABCD2345'), endsWith('/pos/ABCD2345'));
      expect(
        OnboardingLinks.extractPosCode(OnboardingLinks.posPairing('ABCD2345')),
        'ABCD2345',
      );
    });
  });
}

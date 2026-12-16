import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/engines/schedule_and_patrol_engine.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/warga/titip_rumah_views.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// GPS that answers with [fix] (or throws [error]) and counts the reads.
class _ScriptedLocation implements DeviceLocationService {
  _ScriptedLocation(this.fix, {this.error});

  LocationFix fix;
  LocationException? error;
  int reads = 0;

  @override
  Future<LocationFix> currentFix() async {
    reads++;
    if (error != null) throw error!;
    return fix;
  }
}

class _FakeRpcTransport implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> lastParams =
      <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastParams[functionName] = params;
    return <String, dynamic>{
      'photo_id': 'p1',
      'round_id': 'r1',
      'server_received_at': '2026-12-10T02:00:00Z',
      'is_flagged': false,
    };
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

const _gangMawar = LocationFix(
  latitude: -6.2001,
  longitude: 106.8002,
  accuracyMeters: 8,
);

KomplekRepository _newComplex(DeviceLocationService location) =>
    KomplekRepository.createNewComplex(
      complexName: 'Griya Asri',
      founderName: 'Ibu Ratna',
      founderBlock: 'B',
      founderNumber: '7',
      locationService: location,
      clock: () => WibDateTime.wib(2026, 12, 10, 9),
    );

/// Phone-sized screen with an Android 3-button navigation bar (48 dp).
const double _navBar = 48;
const Size _screen = Size(411, 891);

void _usePhoneWithNavBar(WidgetTester tester) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = _screen
    ..padding = const FakeViewPadding(top: 24, bottom: _navBar)
    ..viewPadding = const FakeViewPadding(top: 24, bottom: _navBar);
  addTearDown(tester.view.reset);
}

Future<void> _openSheet(WidgetTester tester, KomplekRepository repo) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('id'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showCheckpointSheet(context, repo),
              child: const Text('Atur'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Atur'));
  await tester.pumpAndSettle();
}

final _saveBtn = find.byKey(const ValueKey<String>('checkpoint_save_btn'));
final _nameField = find.byKey(const ValueKey<String>('checkpoint_name_field'));
final _errorText = find.byKey(const ValueKey<String>('checkpoint_error_text'));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Sheet Titik patroli tidak tertutup bar navigasi', () {
    testWidgets('tombol Simpan berada di atas bar navigasi Android', (
      tester,
    ) async {
      _usePhoneWithNavBar(tester);
      await _openSheet(tester, _newComplex(_ScriptedLocation(_gangMawar)));

      final button = tester.getRect(_saveBtn);
      expect(button.bottom, lessThanOrEqualTo(_screen.height - _navBar));
      expect(tester.takeException(), isNull);
    });

    testWidgets('tombol Simpan tetap terlihat di atas keyboard', (
      tester,
    ) async {
      _usePhoneWithNavBar(tester);
      await _openSheet(tester, _newComplex(_ScriptedLocation(_gangMawar)));
      await tester.tap(_nameField);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();

      await tester.ensureVisible(_saveBtn);
      await tester.pumpAndSettle();
      final button = tester.getRect(_saveBtn);
      expect(button.bottom, lessThanOrEqualTo(_screen.height - 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets('sheet Titip Rumah juga di atas bar navigasi', (tester) async {
      _usePhoneWithNavBar(tester);
      final repo = KomplekRepository.createPilotDemo();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('id'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => showTitipRumahFormSheet(
                    context,
                    repository: repo,
                    fixedHouse: repo.houses.first,
                  ),
                  child: const Text('Titip'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Titip'));
      await tester.pumpAndSettle();

      final submit = find.byKey(
        const ValueKey<String>('titip_rumah_submit_btn'),
      );
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(submit).bottom,
        lessThanOrEqualTo(_screen.height - _navBar),
      );
    });
  });

  group('Atur titik patroli', () {
    testWidgets('nama kosong ditolak tanpa menunggu GPS', (tester) async {
      _usePhoneWithNavBar(tester);
      final gps = _ScriptedLocation(_gangMawar);
      await _openSheet(tester, _newComplex(gps));

      await tester.tap(_saveBtn);
      await tester.pumpAndSettle();

      expect(gps.reads, 0);
      expect(
        tester.widget<Text>(_errorText).data,
        'Isi nama titik dulu, misalnya Gang Mawar.',
      );
    });

    testWidgets('nama yang sudah dipakai ditolak sebelum GPS', (tester) async {
      _usePhoneWithNavBar(tester);
      final gps = _ScriptedLocation(_gangMawar);
      final repo = _newComplex(gps)
        ..saveCheckpointHere(
          name: 'Gang Mawar',
          latitude: -6.2,
          longitude: 106.8,
        );
      await _openSheet(tester, repo);

      await tester.enterText(_nameField, '  gang   mawar ');
      await tester.tap(_saveBtn);
      await tester.pumpAndSettle();

      expect(gps.reads, 0);
      expect(tester.widget<Text>(_errorText).data, contains('sudah ada'));
    });

    testWidgets('GPS kurang tepat ditolak dengan angka akurasinya', (
      tester,
    ) async {
      _usePhoneWithNavBar(tester);
      final gps = _ScriptedLocation(
        const LocationFix(
          latitude: -6.2,
          longitude: 106.8,
          accuracyMeters: 120,
        ),
      );
      final repo = _newComplex(gps);
      await _openSheet(tester, repo);

      await tester.enterText(_nameField, 'Gang Mawar');
      await tester.tap(_saveBtn);
      await tester.pumpAndSettle();

      expect(gps.reads, 1);
      expect(tester.widget<Text>(_errorText).data, contains('±120 m'));
      expect(repo.checkpoints.single.isWholeComplex, isTrue);
      expect(repo.readiness.done.contains(ReadinessItem.titikPatroli), isFalse);
    });

    testWidgets('izin lokasi ditolak menampilkan langkah membukanya', (
      tester,
    ) async {
      _usePhoneWithNavBar(tester);
      final gps = _ScriptedLocation(
        _gangMawar,
        error: const LocationException(
          code: 'GPS_DENIED',
          message: 'Izin lokasi ditolak. Buka Pengaturan.',
        ),
      );
      await _openSheet(tester, _newComplex(gps));

      await tester.enterText(_nameField, 'Gang Mawar');
      await tester.tap(_saveBtn);
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(_errorText).data,
        'Izin lokasi ditolak. Buka Pengaturan.',
      );
      // The button is usable again for a retry.
      expect(find.text('Simpan lokasi gang ini'), findsOneWidget);
    });

    testWidgets('simpan: daftar terisi, centang kesiapan, satpam memakainya', (
      tester,
    ) async {
      _usePhoneWithNavBar(tester);
      final gps = _ScriptedLocation(_gangMawar);
      final repo = _newComplex(gps);
      await _openSheet(tester, repo);

      await tester.enterText(_nameField, 'Gang Mawar');
      await tester.tap(_saveBtn);
      await tester.pumpAndSettle();

      expect(find.text('Titik Gang Mawar tersimpan.'), findsOneWidget);
      expect(_saveBtn, findsNothing, reason: 'sheet closes after saving');

      final cp = repo.checkpoints.single;
      expect(cp.name, 'Gang Mawar');
      expect(cp.latitude, _gangMawar.latitude);
      expect(cp.longitude, _gangMawar.longitude);
      expect(repo.readiness.done, contains(ReadinessItem.titikPatroli));

      // Reopened, the sheet lists the saved point.
      await tester.tap(find.text('Atur'));
      await tester.pumpAndSettle();
      expect(find.text('Gang Mawar'), findsOneWidget);
      expect(find.textContaining('-6.20010, 106.80020'), findsOneWidget);

      // A guard photo at the point passes the radius check; one 200 m away
      // is flagged.
      const engine = ScheduleAndPatrolEngine();
      PatrolPhotoCapture photo(double lat, double lng) => PatrolPhotoCapture(
        clientOperationId: 'op-$lat',
        roundId: 'r1',
        checkpointId: cp.id,
        guardId: 'g1',
        photoSha256: 'sha-$lat',
        photoPerceptualSig: 'sig-$lat',
        latitude: lat,
        longitude: lng,
        gpsAccuracyMeters: 8,
        isMockLocation: false,
        clientCapturedAtWib: WibDateTime.wib(2026, 12, 10, 22),
      );
      final near = engine.validatePatrolPhoto(
        candidate: photo(-6.20012, 106.80021),
        checkpoint: cp,
        existingPhotosInRound: const <PatrolPhotoCapture>[],
        config: repo.config,
      );
      expect(near.accepted && !near.isFlagged, isTrue);
      final far = engine.validatePatrolPhoto(
        candidate: photo(-6.2019, 106.8002),
        checkpoint: cp,
        existingPhotosInRound: const <PatrolPhotoCapture>[],
        config: repo.config,
      );
      expect(far.isFlagged, isTrue);
    });
  });

  group('Cek lokasi titik patroli', () {
    test('lokasi palsu, nol, dan izin Perkiraan ditolak', () {
      expect(
        KomplekOnboarding.checkpointFixProblem(
          const LocationFix(
            latitude: -6.2,
            longitude: 106.8,
            accuracyMeters: 5,
            isMocked: true,
          ),
        ),
        contains('lokasi palsu'),
      );
      expect(
        KomplekOnboarding.checkpointFixProblem(
          const LocationFix(latitude: 0, longitude: 0, accuracyMeters: 5),
        ),
        contains('Nyalakan GPS'),
      );
      expect(
        KomplekOnboarding.checkpointFixProblem(
          const LocationFix(
            latitude: -6.2,
            longitude: 106.8,
            accuracyMeters: 1500,
            isApproximate: true,
          ),
        ),
        contains('Perkiraan'),
      );
      expect(KomplekOnboarding.checkpointFixProblem(_gangMawar), isNull);
    });

    test('nama lebih dari 60 huruf ditolak seperti di server', () {
      final repo = _newComplex(_ScriptedLocation(_gangMawar));
      expect(repo.checkpointNameProblem('G' * 61), contains('maksimal 60'));
      expect(repo.checkpointNameProblem('Gang Melati'), isNull);
    });
  });

  group('Patroli "Keliling komplek" sebelum ada titik', () {
    test('foto dikirim ke server tanpa checkpoint_id', () async {
      expect(
        SupabaseDataGateway.serverCheckpointId(
          Checkpoint.wholeComplexId('complex_1'),
        ),
        isNull,
      );
      expect(SupabaseDataGateway.serverCheckpointId(''), isNull);
      const real = '1b4e28ba-2fa1-11d2-883f-0016d3cca427';
      expect(SupabaseDataGateway.serverCheckpointId(real), real);

      final rpc = _FakeRpcTransport();
      await SupabaseRpcGateway(rpc).submitPatrolPhotoIdempotent(
        clientOperationId: '1b4e28ba-2fa1-11d2-883f-0016d3cca400',
        roundId: '1b4e28ba-2fa1-11d2-883f-0016d3cca401',
        checkpointId: null,
        guardId: '1b4e28ba-2fa1-11d2-883f-0016d3cca402',
        photoUrl: 'patrol/x.jpg',
        photoSha256: 'sha',
        photoDhash: 'dh',
        latitude: -6.2,
        longitude: 106.8,
        gpsAccuracyMeters: 8,
        isMockLocation: false,
        deviceUptimeMs: 1000,
        clientCapturedAtUtc: DateTime.utc(2026, 12, 10, 15),
      );
      final params = rpc.lastParams['submit_patrol_photo_idempotent']!;
      expect(params.containsKey('p_checkpoint_id'), isTrue);
      expect(params['p_checkpoint_id'], isNull);
    });

    test('titik virtual hilang setelah titik pertama disimpan', () {
      final repo = _newComplex(_ScriptedLocation(_gangMawar));
      expect(repo.checkpoints.single.isWholeComplex, isTrue);
      repo.saveCheckpointHere(
        name: 'Gang Mawar',
        latitude: -6.2,
        longitude: 106.8,
      );
      expect(repo.checkpoints.map((c) => c.name), <String>['Gang Mawar']);
    });
  });
}

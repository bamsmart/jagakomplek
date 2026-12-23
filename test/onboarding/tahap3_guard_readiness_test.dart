import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_readiness_actions.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRpcTransport implements SupabaseRpcTransport {
  final Map<String, int> calls = <String, int>{};
  final Map<String, Map<String, dynamic>> lastParams =
      <String, Map<String, dynamic>>{};
  final Map<String, Map<String, dynamic>> responses =
      <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls[functionName] = (calls[functionName] ?? 0) + 1;
    lastParams[functionName] = params;
    return responses[functionName] ?? <String, dynamic>{};
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls[functionName] = (calls[functionName] ?? 0) + 1;
    return const <Map<String, dynamic>>[];
  }
}

KomplekRepository _newComplex({DateTime? now}) =>
    KomplekRepository.createNewComplex(
      complexName: 'Griya Asri',
      founderName: 'Ibu Ratna',
      founderBlock: 'B',
      founderNumber: '7',
      clock: () => now ?? WibDateTime.wib(2026, 12, 10, 9),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Tahap 3.1: HP pos tanpa Google', () {
    test('link /pos/KODE dari QR membuka Masuk shift dengan kodenya', () async {
      String? captured;
      final parser = AppRouteInformationParser(
        onPosPairCode: (c) => captured = c,
      );
      final route = await parser.parseRouteInformation(
        RouteInformation(
          uri: Uri.parse('https://jagakomplek.pages.dev/pos/abcd2345'),
        ),
      );
      expect(route, AppRoute.satpamMasukShift);
      expect(captured, 'ABCD2345');
      expect(OnboardingLinks.posPairing('ABCD2345'), endsWith('/pos/ABCD2345'));
    });

    test('kode pemasangan dikenali dari QR, link lama, atau ketikan', () {
      expect(
        OnboardingLinks.extractPosCode('jagakomplek://pos/abcd2345'),
        'ABCD2345',
      );
      expect(
        OnboardingLinks.extractPosCode(
          'https://jagakomplek.pages.dev/pos/WXYZ6789',
        ),
        'WXYZ6789',
      );
      expect(OnboardingLinks.extractPosCode(' abcd-2345 '), 'ABCD2345');
      expect(OnboardingLinks.extractPosCode('12'), isNull);
    });

    test('pemulihan sesi ditahan selama pairing, lalu dimuat sekali', () async {
      final rpc = _FakeRpcTransport()
        ..responses['get_my_session_profile'] = <String, dynamic>{
          'has_active_complex': false,
          'is_pos_device': false,
        };
      final session = AppSession(
        SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
        rpcGatewayOverride: SupabaseRpcGateway(rpc),
        realtimeDebounceDuration: Duration.zero,
      );
      session.beginPosPairing();
      expect(session.isPosPairingInProgress, isTrue);
      await session.restoreCloudSession();
      expect(rpc.calls['get_my_session_profile'], isNull);

      session.pendingPosPairCode = 'ABCD2345';
      await session.endPosPairing(paired: true);
      expect(session.isPosPairingInProgress, isFalse);
      expect(session.pendingPosPairCode, isNull);
      expect(rpc.calls['get_my_session_profile'], 1);
    });

    test('pairing gagal tidak memuat apa pun', () async {
      final rpc = _FakeRpcTransport();
      final session = AppSession(
        SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
        rpcGatewayOverride: SupabaseRpcGateway(rpc),
        realtimeDebounceDuration: Duration.zero,
      );
      session.beginPosPairing();
      await session.endPosPairing(paired: false);
      expect(rpc.calls['get_my_session_profile'], isNull);
    });
  });

  group('Tahap 3.3: titik patroli di server', () {
    test('upsertCheckpoint mengirim akurasi GPS', () async {
      final rpc = _FakeRpcTransport()
        ..responses['upsert_checkpoint'] = <String, dynamic>{'value': 'cp1'};
      final res = await SupabaseRpcGateway(rpc).upsertCheckpoint(
        name: 'Gang Mawar',
        latitude: -6.2,
        longitude: 106.8,
        accuracyMeters: 12,
      );
      expect(res.valueOrNull, 'cp1');
      expect(rpc.lastParams['upsert_checkpoint']!['p_accuracy_meters'], 12);
      expect(
        SupabaseErrorMapper.map(Exception('GPS_INACCURATE')).message,
        contains('50 m'),
      );
    });
  });

  group('Tahap 3.4: jadwal shift', () {
    test(
      'jadwal baru bisa dibuat begitu ada satpam (titik patroli belakangan)',
      () {
        final repo = _newComplex();
        expect(repo.scheduleBlocker, contains('satpam'));
        repo.addGuardQuick(fullName: 'Pak Andi');
        expect(repo.scheduleBlocker, isNull);
      },
    );

    test('satu satpam mengisi semua shift yang aman, sisanya kosong', () {
      final repo = _newComplex();
      final guard = repo.addGuardQuick(fullName: 'Pak Andi').valueOrNull!.guard;
      final draft = repo.draftScheduleFor(const BillingMonth(2026, 12));
      expect(draft, isNotEmpty);
      final filled = draft.where((a) => a.guardId != null).toList();
      expect(filled.every((a) => a.guardId == guard.id), isTrue);
      expect(
        draft.every((a) => a.endWib.isAfter(repo.nowWib)),
        isTrue,
        reason: 'shift yang sudah lewat tidak dikirim',
      );
      // S-22: 10 Des jam 9: satu satpam maks 2 shift/hari (16 jam + 8 jam istirahat).
      expect(filled.length, greaterThanOrEqualTo(22 * 2));
      expect(filled.length, lessThan(22 * 3));
      // Slot yang tidak boleh diisi tetap dikirim kosong: kalau tidak, jadwal
      // lama (mungkin atas nama satpam yang sudah keluar) tertinggal.
      expect(draft.length, 22 * 3);
    });

    test('dua satpam bergiliran', () {
      final repo = _newComplex();
      repo.addGuardQuick(fullName: 'Pak Andi');
      repo.addGuardQuick(fullName: 'Pak Budi');
      final ids = repo
          .draftScheduleFor(const BillingMonth(2026, 12))
          .map((a) => a.guardId)
          .toSet();
      expect(ids.length, 2);
    });

    test('menjelang akhir bulan, jadwal ikut dibuat untuk bulan depan', () {
      expect(
        scheduleMonthsFor(WibDateTime.wib(2026, 12, 10, 9)),
        <BillingMonth>[const BillingMonth(2026, 12)],
      );
      expect(
        scheduleMonthsFor(WibDateTime.wib(2026, 12, 25, 9)),
        <BillingMonth>[
          const BillingMonth(2026, 12),
          const BillingMonth(2027, 1),
        ],
      );
    });

    test(
      'slot jadwal dikirim dengan tanggal, kode shift, dan satpam',
      () async {
        final repo = _newComplex();
        final guard = repo
            .addGuardQuick(fullName: 'Pak Andi')
            .valueOrNull!
            .guard;
        final slot = repo
            .draftScheduleFor(const BillingMonth(2026, 12))
            .lastWhere((a) => a.guardId != null);
        final json = scheduleSlotJson(slot);
        expect(json['shift_date'], '2026-12-31');
        expect(json['shift_code'], isIn(ShiftCode.values.map((c) => c.name)));
        expect(json['guard_id'], guard.id);

        final rpc = _FakeRpcTransport()
          ..responses['publish_shift_schedule'] = <String, dynamic>{
            'saved': 3,
            'skipped': 0,
          };
        final res = await SupabaseRpcGateway(rpc).publishShiftSchedule(
          monthStart: DateTime.utc(2026, 12),
          assignments: <Map<String, dynamic>>[json],
        );
        expect(res.valueOrNull, 3);
        expect(
          rpc.lastParams['publish_shift_schedule']!['p_month'],
          '2026-12-01',
        );
      },
    );

    test('terbit lokal (demo) mengganti slot mendatang tanpa dobel', () async {
      final repo = _newComplex();
      repo.addGuardQuick(fullName: 'Pak Andi');
      repo.saveCheckpointHere(
        name: 'Gang Mawar',
        latitude: -6.2,
        longitude: 106.8,
      );
      final res = await publishGuardSchedule(
        repository: repo,
        session: null,
        months: const <BillingMonth>[BillingMonth(2026, 12)],
      );
      expect(res.isSuccess, isTrue);
      final keys = repo.shiftAssignments
          .map((a) => '${a.shiftDateWib}-${a.shiftConfig.code}')
          .toList();
      expect(keys.toSet().length, keys.length);
    });
  });
}

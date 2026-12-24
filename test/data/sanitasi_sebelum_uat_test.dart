import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Bug yang ditemukan saat pemeriksaan kode sebelum UAT.
void main() {
  /// Pak Joko sudah masuk shift; jam bisa digeser lewat [setNow].
  ({KomplekRepository repo, ShiftAssignment shift, void Function(DateTime) set})
  onDuty() {
    var now = WibDateTime.wib(2026, 12, 7, 13);
    final repo = KomplekRepository.createPilotDemo(clock: () => now);
    final shift = repo.shiftAssignments.firstWhere(
      (a) =>
          a.isPublished &&
          !a.isWeeklyOffSlot &&
          a.guardId != null &&
          a.startWib.isAfter(WibDateTime.wib(2026, 12, 8)),
    );
    now = shift.startWib;
    final res = repo.startGuardShift(
      guardId: shift.guardId!,
      enteredPin: '000000',
      selfieCaptured: true,
      skipLocalPinCheck: true,
    );
    expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
    return (repo: repo, shift: shift, set: (d) => now = d);
  }

  AppResult<PatrolPhotoCapture> photo(
    KomplekRepository repo,
    PatrolRound round,
    Checkpoint cp,
    int seed, {
    DateTime? at,
  }) => repo.capturePatrolPhoto(
    roundId: round.id,
    checkpoint: cp,
    guardId: round.guardId,
    imageBytes: Uint8List.fromList(
      List<int>.generate(64, (i) => (seed * 53 + i * 17) % 256),
    ),
    latitude: cp.latitude,
    longitude: cp.longitude,
    gpsAccuracyMeters: 5,
    capturedAtWib: at ?? repo.nowWib,
  );

  group('Ronde patroli pada pergantian jam', () {
    test('ronde lama belum selesai: foto tetap masuk ronde lama', () {
      final d = onDuty();
      final first = d.repo.activeRoundFor(d.shift.guardId!)!;
      d.set(first.window.windowEndWib.add(const Duration(minutes: 5)));
      expect(
        d.repo.activeRoundFor(d.shift.guardId!)!.window.roundNumber,
        first.window.roundNumber,
      );
    });

    test('ronde lama sudah selesai: foto masuk ronde baru', () {
      final d = onDuty();
      final first = d.repo.activeRoundFor(d.shift.guardId!)!;
      var seed = 1;
      var at = d.repo.nowWib;
      for (final cp in d.repo.checkpoints) {
        for (var i = 0; i < d.repo.config.patrolMinPhotosPerCheckpoint; i++) {
          at = at.add(const Duration(minutes: 1));
          d.set(at);
          final res = photo(d.repo, first, cp, seed++, at: at);
          expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
        }
      }
      expect(
        d.repo.activeRoundFor(d.shift.guardId!)!.status,
        isNot(PatrolRoundStatus.open),
      );
      d.set(first.window.windowEndWib.add(const Duration(minutes: 5)));
      final next = d.repo.activeRoundFor(d.shift.guardId!)!;
      expect(next.window.roundNumber, first.window.roundNumber + 1);
      expect(next.status, PatrolRoundStatus.open);
    });

    test('id ronde yang berganti selama menunggu GPS tidak membuang foto', () {
      final d = onDuty();
      final local = d.repo.activeRoundFor(d.shift.guardId!)!;
      final server = PatrolRound(
        id: '99999999-0000-0000-0000-000000000001',
        assignmentId: local.assignmentId,
        guardId: local.guardId,
        window: local.window,
        status: PatrolRoundStatus.open,
        photos: const <PatrolPhotoCapture>[],
      );
      d.repo.applySlicePatch(patrolRounds: <PatrolRound>[server]);
      expect(d.repo.currentRoundId(local), server.id);
      // Data server belum memuat ronde ini sama sekali.
      d.repo.applySlicePatch(patrolRounds: const <PatrolRound>[]);
      final id = d.repo.currentRoundId(local);
      expect(d.repo.patrolRounds.any((r) => r.id == id), isTrue);
    });
  });

  group('Antrean kirim', () {
    test('bukti yang pasti ditolak tidak menahan foto di belakangnya', () {
      for (final code in <String>[
        'MONTH_NOT_BILLED',
        'DUPLICATE_PROOF',
        'AMOUNT_OUT_OF_RANGE',
        'TOO_MANY_PENDING',
        'HOUSE_ACCESS_DENIED',
        'FILE_TOO_LARGE',
      ]) {
        expect(
          OfflineSyncQueue.isPermanentError(
            AppException(code: code, message: ''),
          ),
          isTrue,
          reason: code,
        );
      }
      for (final code in <String>['SERVER_ERROR', 'PROOF_NOT_FOUND']) {
        expect(
          OfflineSyncQueue.isPermanentError(
            AppException(code: code, message: ''),
          ),
          isFalse,
          reason: code,
        );
      }
    });

    test('foto patroli dikirim lewat penjadwal sesi, bukan langsung', () async {
      final d = onDuty();
      var asked = 0;
      d.repo.attachCloudSync(
        cloudOfflineFlusher: (_) async => const AppSuccess<void>(null),
        offlineFlushScheduler: ({bool forceOnline = false}) async {
          asked++;
          return const AppSuccess<int>(0);
        },
      );
      final round = d.repo.activeRoundFor(d.shift.guardId!)!;
      expect(
        photo(d.repo, round, d.repo.checkpoints.first, 1).isSuccess,
        isTrue,
      );
      expect(asked, 1);
    });

    test('kiriman yang ditolak server dilaporkan ke pengguna', () async {
      final d = onDuty();
      final reported = <AppException>[];
      d.repo.attachCloudSync(
        cloudOfflineFlusher: (_) async => const AppFailure<void>(
          AppException(code: 'NO_ACTIVE_SHIFT', message: 'Masuk shift dulu.'),
        ),
        onCloudWriteFailure: reported.add,
      );
      final round = d.repo.activeRoundFor(d.shift.guardId!)!;
      photo(d.repo, round, d.repo.checkpoints.first, 1);
      await pumpEventQueue();
      expect(reported.single.code, 'NO_ACTIVE_SHIFT');
      await d.repo.flushOfflineSync();
      expect(reported, hasLength(1), reason: 'cukup sekali per kiriman');
    });
  });

  group('Pesan galat server', () {
    test('angka 413 di dalam ID atau nominal bukan "foto terlalu besar"', () {
      const e = PostgrestException(
        message: 'ALREADY_REVIEWED',
        code: 'P0001',
        hint: 'Nominal Rp 413.000 rumah 7b413c90-0000-4130-8000-000000000413',
      );
      expect(SupabaseErrorMapper.map(e).code, 'ALREADY_REVIEWED');
      expect(
        SupabaseErrorMapper.map(
          'StorageException(message: x, statusCode: 413)',
        ).code,
        'FILE_TOO_LARGE',
      );
    });

    test('kode yang memuat kata FORBIDDEN tetap memakai penjelasannya', () {
      const own = PostgrestException(
        message: 'SELF_CLAIM_FORBIDDEN',
        code: 'P0001',
        hint: 'Tidak bisa mengambil tawaran shift milik sendiri.',
      );
      expect(
        SupabaseErrorMapper.map(own).message,
        'Tidak bisa mengambil tawaran shift milik sendiri.',
      );
      for (final e in const <PostgrestException>[
        PostgrestException(message: 'FORBIDDEN', code: 'P0001'),
        PostgrestException(message: 'permission denied', code: '42501'),
      ]) {
        expect(SupabaseErrorMapper.map(e).code, 'FORBIDDEN');
      }
    });
  });
}

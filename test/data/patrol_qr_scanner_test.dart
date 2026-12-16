// Pemindai QR patroli: membaca isi QR, kode cadangan, dan aturan foto di pos.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/patrol_qr_code.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

final String _token = List<String>.filled(8, 'a1b2c3d4').join();

class _ListTransport implements SupabaseRpcTransport {
  _ListTransport(this.rows);

  final List<Map<String, dynamic>> rows;
  final List<String> calls = <String>[];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async => throw StateError('Unhandled RPC: $functionName');

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add(functionName);
    return rows;
  }
}

KomplekRepository _repoWithQr({required bool on}) {
  var now = WibDateTime.wib(2026, 12, 7, 15, 38);
  final repo = KomplekRepository.createPilotDemo(clock: () => now);
  final rina = repo.demoAccounts.firstWhere(
    (u) => u.committeePositions.contains(CommitteePosition.bendahara),
  );
  repo.switchDemoAccount(rina, mode: AppMode.pengurus);
  repo.updateFeatureFlags(repo.config.featureFlags.copyWith(qrCheckpoint: on));
  repo.switchDemoAccount(
    repo.demoAccounts.firstWhere((u) => u.id == 'user_darto'),
  );
  now = now.add(const Duration(seconds: 30));
  return repo;
}

int _seed = 1;

AppResultLike _capture(KomplekRepository repo, Checkpoint cp, {String? qr}) {
  final round = repo.activeRoundFor('guard_darto')!;
  _seed++;
  final res = repo.capturePatrolPhoto(
    roundId: round.id,
    checkpoint: cp,
    guardId: 'guard_darto',
    imageBytes: Uint8List.fromList(
      List<int>.generate(64, (i) => (_seed * 97 + i * 31) % 256),
    ),
    latitude: cp.latitude,
    longitude: cp.longitude,
    gpsAccuracyMeters: 8,
    capturedAtWib: repo.nowWib.add(Duration(minutes: _seed)),
    qrToken: qr,
  );
  return (ok: res.isSuccess, code: res.errorOrNull?.code);
}

typedef AppResultLike = ({bool ok, String? code});

void main() {
  group('PatrolQrCode', () {
    test('isi stiker QR terbaca beserta posnya', () {
      final code = PatrolQrCode.parse(' jagakomplek:cp:cp_gerbang:$_token ');
      expect(code, isNotNull);
      expect(code!.checkpointId, 'cp_gerbang');
      expect(code.isManualCode, isFalse);
      expect(code.value, 'jagakomplek:cp:cp_gerbang:$_token');
    });

    test('kode cadangan boleh huruf kecil, spasi dan tanda hubung', () {
      final code = PatrolQrCode.parse(' 3fa9-0c1b ');
      expect(code, isNotNull);
      expect(code!.isManualCode, isTrue);
      expect(code.value, '3FA90C1B');
      expect(PatrolQrCode.formatManualCode('3fa90c1b'), '3FA9-0C1B');
    });

    test('tulisan lain ditolak', () {
      expect(PatrolQrCode.parse(null), isNull);
      expect(PatrolQrCode.parse(''), isNull);
      expect(PatrolQrCode.parse('https://contoh.id'), isNull);
      expect(PatrolQrCode.parse('3FA90C1'), isNull);
      expect(PatrolQrCode.parse('jagakomplek:cp:cp_gerbang:pendek'), isNull);
      expect(PatrolQrCode.parse('jagakomplek:cp::$_token'), isNull);
    });
  });

  group('Foto patroli dengan QR wajib', () {
    test('tanpa modul QR, foto tetap bisa tanpa scan', () {
      final repo = _repoWithQr(on: false);
      final cp = repo.checkpoints.first;
      expect(_capture(repo, cp).ok, isTrue);
    });

    test('modul QR menyala: tanpa scan ditolak dengan pesan jelas', () {
      final repo = _repoWithQr(on: true);
      final cp = repo.checkpoints.first;
      expect(_capture(repo, cp).code, 'QR_REQUIRED');
    });

    test('QR pos lain ditolak', () {
      final repo = _repoWithQr(on: true);
      final cps = repo.checkpoints;
      final res = _capture(
        repo,
        cps.first,
        qr: 'jagakomplek:cp:${cps.last.id}:$_token',
      );
      expect(res.code, 'QR_INVALID');
    });

    test('QR pos ini atau kode cadangan diterima dan ikut terkirim', () {
      final repo = _repoWithQr(on: true);
      repo.syncQueue.setOnline(false);
      final cp = repo.checkpoints.first;
      expect(
        _capture(repo, cp, qr: 'jagakomplek:cp:${cp.id}:$_token').ok,
        isTrue,
      );
      expect(_capture(repo, cp, qr: '3fa9-0c1b').ok, isTrue);
      final queued = repo.syncQueue.pendingItems
          .where((i) => i.type == SyncOperationType.patrolPhoto)
          .map((i) => i.payload['qrToken'])
          .toList();
      expect(queued, <String>['jagakomplek:cp:${cp.id}:$_token', '3FA90C1B']);
    });
  });

  group('Daftar QR pos untuk pengurus', () {
    test('baris server dibaca lengkap dengan kode cadangan', () async {
      final t = _ListTransport(<Map<String, dynamic>>[
        <String, dynamic>{
          'checkpoint_id': 'cp1',
          'name': 'Gerbang',
          'qr_payload': 'jagakomplek:cp:cp1:$_token',
          'manual_code': 'A1B2C3D4',
        },
      ]);
      final res = await SupabaseRpcGateway(t).listCheckpointQrCodes();
      expect(t.calls, <String>['list_checkpoint_qr_codes']);
      final s = res.valueOrNull!.single;
      expect(s.name, 'Gerbang');
      expect(s.manualCode, 'A1B2C3D4');
      expect(PatrolQrCode.parse(s.qrPayload)!.checkpointId, 'cp1');
    });

    test('pesan salah QR mudah dipahami', () {
      final e = SupabaseErrorMapper.map(
        'PostgrestException(message: QR_INVALID, code: P0001)',
      );
      expect(e.message, contains('Scan QR'));
    });
  });
}

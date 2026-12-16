// Tes aplikasi untuk perbaikan keamanan prioritas sedang (AB-15..AB-27).
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeRpcTransport implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> responses =
      <String, Map<String, dynamic>>{};
  final List<({String fn, Map<String, dynamic> params})> calls =
      <({String fn, Map<String, dynamic> params})>[];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((fn: functionName, params: params));
    final res = responses[functionName];
    if (res == null) throw StateError('Unhandled RPC: $functionName');
    return res;
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    throw StateError('Unhandled list RPC: $functionName');
  }
}

void main() {
  group('AB-15 keluhan', () {
    test('batas keluhan memakai petunjuk dari server', () {
      final e = SupabaseErrorMapper.map(
        const PostgrestException(
          message: 'RATE_LIMITED',
          code: 'P0001',
          hint: 'Batas 5 keluhan per hari sudah tercapai.',
        ),
      );
      expect(e.code, 'RATE_LIMITED');
      expect(e.message, 'Batas 5 keluhan per hari sudah tercapai.');
    });

    test('batas tanpa petunjuk tetap memakai pesan umum', () {
      final e = SupabaseErrorMapper.map(
        const PostgrestException(message: 'RATE_LIMITED', code: 'P0001'),
      );
      expect(e.code, 'RATE_LIMITED');
      expect(e.message, contains('Coba lagi'));
    });

    test('foto keluhan yang tidak valid diberi pesan jelas', () {
      final e = SupabaseErrorMapper.map(
        'PostgrestException(message: INVALID_PHOTO_PATH, code: P0001)',
      );
      expect(e.code, 'INVALID_PHOTO_PATH');
      expect(e.message, contains('Ambil foto lagi'));
    });

    test('batas buka ulang keluhan diberi pesan jelas', () {
      expect(SupabaseErrorMapper.map('REOPEN_LIMIT').code, 'REOPEN_LIMIT');
      expect(
        SupabaseErrorMapper.map('REOPEN_TOO_LATE').message,
        contains('14 hari'),
      );
      expect(
        SupabaseErrorMapper.map('COMPLAINT_NOT_CLOSED').code,
        'COMPLAINT_NOT_CLOSED',
      );
    });
  });

  group('AB-16 foto satpam dan file unggahan', () {
    test('satpam lain tidak boleh mengganti foto, pesannya jelas', () {
      final e = SupabaseErrorMapper.map(
        'PostgrestException(message: FORBIDDEN, code: P0001)',
      );
      expect(e.code, 'FORBIDDEN');
    });

    test('foto lama diberi pesan untuk ambil foto baru', () {
      final e = SupabaseErrorMapper.map('PHOTO_TOO_OLD');
      expect(e.code, 'PHOTO_TOO_OLD');
      expect(e.message, contains('Ambil foto baru'));
    });
  });

  group('AB-17 foto patroli', () {
    test('foto yang dipakai ulang diberi pesan ambil foto baru', () {
      final e = SupabaseErrorMapper.map('DUPLICATE_PATROL_PHOTO');
      expect(e.code, 'DUPLICATE_PATROL_PHOTO');
      expect(e.message, contains('Ambil foto baru'));
    });

    test('alasan tanda dari server terbaca', () {
      final r = RemotePatrolPhotoReceipt.fromJson(<String, dynamic>{
        'photo_id': 'p1',
        'server_received_at': '2026-12-16T10:00:00Z',
        'is_flagged': true,
        'flag_reason': 'Lokasi foto 500 m dari titik patroli',
      });
      expect(r.isFlagged, isTrue);
      expect(r.flagReason, contains('500 m'));
    });
  });

  group('AB-18 batas notifikasi', () {
    test('batas ganti nomor WA memakai petunjuk dari server', () {
      final e = SupabaseErrorMapper.map(
        const PostgrestException(
          message: 'RATE_LIMITED',
          code: 'P0001',
          hint: 'Ganti nomor WA paling banyak 3 kali seminggu.',
        ),
      );
      expect(e.message, contains('3 kali seminggu'));
    });

    test('token notifikasi tidak valid diberi pesan jelas', () {
      expect(
        SupabaseErrorMapper.map('INVALID_PUSH_TOKEN').code,
        'INVALID_PUSH_TOKEN',
      );
    });
  });

  group('AB-19 tabel tumbuh', () {
    test('sanggahan kedua diberi pesan menunggu pengurus', () {
      final e = SupabaseErrorMapper.map('DISPUTE_EXISTS');
      expect(e.code, 'DISPUTE_EXISTS');
      expect(e.message, contains('sudah dikirim'));
    });

    test('nilai umpan balik di luar 1 sampai 5 diberi pesan jelas', () {
      expect(SupabaseErrorMapper.map('INVALID_RATING').code, 'INVALID_RATING');
    });
  });

  group('AB-27 aksi satpam atas nama sendiri', () {
    test('HP Pos tanpa PIN diberi pesan untuk memasukkan PIN', () {
      final e = SupabaseErrorMapper.map(
        const PostgrestException(
          message: 'PIN_REQUIRED',
          code: 'P0001',
          hint: 'Masukkan PIN satpam dulu untuk melanjutkan.',
        ),
      );
      expect(e.code, 'PIN_REQUIRED');
      expect(e.message, contains('PIN satpam'));
    });

    test('tanggal aktivitas terlalu lama memakai petunjuk dari server', () {
      final e = SupabaseErrorMapper.map(
        const PostgrestException(
          message: 'INVALID_DATE',
          code: 'P0001',
          hint: 'Laporan aktivitas hanya bisa dikirim paling lama 24 jam.',
        ),
      );
      expect(e.code, 'INVALID_DATE');
      expect(e.message, contains('24 jam'));
    });

    test('PIN benar diterima, PIN salah membawa pesan dari server', () async {
      final transport = _FakeRpcTransport();
      final rpc = SupabaseRpcGateway(transport);
      transport.responses['confirm_guard_pin'] = <String, dynamic>{'ok': true};
      final good = await rpc.confirmGuardPin(guardId: 'g1', pin: '482915');
      expect(good.isSuccess, isTrue);
      expect(transport.calls.single.params, <String, dynamic>{
        'p_guard_id': 'g1',
        'p_pin': '482915',
      });

      transport.responses['confirm_guard_pin'] = <String, dynamic>{
        'ok': false,
        'code': 'INVALID_PIN',
        'message': 'PIN salah (1/5).',
      };
      final bad = await rpc.confirmGuardPin(guardId: 'g1', pin: '000000');
      expect(bad.isFailure, isTrue);
      expect(bad.errorOrNull!.code, 'INVALID_PIN');
      expect(bad.errorOrNull!.message, 'PIN salah (1/5).');
    });
  });
}

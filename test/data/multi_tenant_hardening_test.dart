import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';

void main() {
  group('Multi-komplek hardening (migrasi 0015)', () {
    test('kolom rahasia tidak pernah diminta dari server', () {
      const cols = SupabaseDataGateway.restrictedSelectColumns;
      expect(cols['guards'], isNot(contains('pin_hash')));
      expect(cols['checkpoints'], isNot(contains('qr_secret')));
      expect(cols['users'], isNot(contains('auth_uid')));
      for (final entry in cols.entries) {
        expect(entry.value, isNot(contains('*')), reason: entry.key);
        expect(entry.value, contains('complex_id'), reason: entry.key);
      }
    });

    test('angka di UUID/nominal tidak dianggap status HTTP', () {
      // Sebelumnya `contains('401')` membuat error ini jadi "sesi habis".
      expect(
        SupabaseErrorMapper.map(
          'PostgrestException(message: HOUSE_NOT_FOUND, code: P0001, '
          'details: house 4015a2b1-0401-4c3d-9a10-540503401000)',
        ).code,
        'HOUSE_NOT_FOUND',
      );
      expect(
        SupabaseErrorMapper.map('Exception: total Rp540.000 tidak cocok').code,
        'SERVER_ERROR',
      );
    });

    test('status HTTP asli tetap dikenali', () {
      expect(
        SupabaseErrorMapper.map(
          'FunctionException(status: 401, details: x)',
        ).code,
        'SESSION_EXPIRED',
      );
      expect(
        SupabaseErrorMapper.map('ClientException: HTTP 503').code,
        'SUPABASE_PAUSED',
      );
      expect(
        SupabaseErrorMapper.map('PostgrestException(code: 540)').code,
        'SUPABASE_PAUSED',
      );
    });

    test('kode error baru dari RPC satpam diterjemahkan', () {
      expect(
        SupabaseErrorMapper.map('P0001: INVALID_CAPTURE_TIME').code,
        'INVALID_CAPTURE_TIME',
      );
      expect(SupabaseErrorMapper.map('P0001: FORBIDDEN').code, 'FORBIDDEN');
      expect(
        SupabaseErrorMapper.map('P0001: NO_ACTIVE_SHIFT').code,
        'NO_ACTIVE_SHIFT',
      );
    });
  });
}

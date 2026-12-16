// Regresi v1.0.0-beta.2: layar "Data belum bisa dimuat" muncul karena
// get_my_onboarding_state di server gagal untuk ketua tanpa pengajuan
// pendaftaran, dan aplikasi menganggap galat itu fatal untuk seluruh data.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NoRpcTransport implements SupabaseRpcTransport {
  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async => <String, dynamic>{};

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

const String _complexId = '11111111-1111-1111-1111-111111111111';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: <String, String>{'content-type': 'application/json'},
);

http.Response _answer(
  http.Request request,
  Map<String, http.Response Function()> failingRpcs,
) {
  final path = request.url.path;
  if (path.startsWith('/rest/v1/rpc/')) {
    final fn = path.substring('/rest/v1/rpc/'.length);
    final fail = failingRpcs[fn];
    if (fail != null) return fail();
    if (fn == 'get_complex_readiness' || fn == 'get_my_onboarding_state') {
      return _json(<String, dynamic>{});
    }
    return _json(<Object>[]);
  }
  if (path.startsWith('/rest/v1/')) return _json(<Object>[]);
  return http.Response('not found', 404);
}

/// Builds a gateway whose server answers every table read with no rows and
/// every RPC with an empty result, except the RPCs in [failingRpcs], which
/// answer with the given status and body.
SupabaseDataGateway _gateway(
  Map<String, http.Response Function()> failingRpcs,
) {
  final client = MockClient((request) async {
    final res = _answer(request, failingRpcs);
    // postgrest reads the request back from the response.
    return http.Response.bytes(
      res.bodyBytes,
      res.statusCode,
      headers: res.headers,
      request: request,
    );
  });
  final supabase = SupabaseClient(
    'https://contoh.supabase.co',
    'kunci-uji',
    httpClient: client,
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  addTearDown(supabase.dispose);
  return SupabaseDataGateway(
    supabase,
    rpcGateway: SupabaseRpcGateway(_NoRpcTransport()),
    storageService: SupabaseStorageService(supabase),
  );
}

void main() {
  group('Data awal tetap termuat bila fungsi pelengkap di server gagal', () {
    test(
      'galat get_my_onboarding_state tidak menggagalkan seluruh data',
      () async {
        final gateway = _gateway(<String, http.Response Function()>{
          'get_my_onboarding_state': () => _json(<String, dynamic>{
            'code': '55000',
            'message': 'record "v_complex" is not assigned yet',
            'details': null,
            'hint': null,
          }, 400),
        });
        final res = await gateway.fetchComplexSnapshot(_complexId);
        expect(res, isA<AppSuccess<RemoteComplexSnapshot>>());
        expect(res.valueOrNull!.myOnboarding, isEmpty);
      },
    );

    test(
      'galat daftar pengurus dan titip rumah juga dianggap kosong',
      () async {
        http.Response raise() => _json(<String, dynamic>{
          'code': 'P0001',
          'message': 'NOT_SIGNED_IN',
          'details': null,
          'hint': null,
        }, 400);
        final gateway = _gateway(<String, http.Response Function()>{
          'list_committee_members': raise,
          'list_invites': raise,
          'list_active_house_watches': raise,
          'get_complex_readiness': raise,
        });
        final res = await gateway.fetchComplexSnapshot(_complexId);
        expect(res, isA<AppSuccess<RemoteComplexSnapshot>>());
        final snap = res.valueOrNull!;
        expect(snap.committeeMembers, isEmpty);
        expect(snap.invites, isEmpty);
        expect(snap.houseWatches, isEmpty);
        expect(snap.readiness, isEmpty);
      },
    );

    test('galat saldo rekening tetap menggagalkan pemuatan', () async {
      // Saldo yang salah tidak boleh tersimpan sebagai data terakhir.
      final gateway = _gateway(<String, http.Response Function()>{
        'get_account_balances': () => _json(<String, dynamic>{
          'code': 'P0001',
          'message': 'BALANCE_BROKEN',
          'details': null,
          'hint': null,
        }, 400),
      });
      final res = await gateway.fetchComplexSnapshot(_complexId);
      expect(res.isFailure, isTrue);
    });

    test(
      'server sibuk tetap menggagalkan pemuatan supaya bisa dicoba lagi',
      () async {
        final gateway = _gateway(<String, http.Response Function()>{
          'get_my_onboarding_state': () => _json(<String, dynamic>{
            'code': '57014',
            'message': 'canceling statement due to statement timeout',
            'details': null,
            'hint': null,
          }, 500),
        });
        final res = await gateway.fetchComplexSnapshot(_complexId);
        expect(res.isFailure, isTrue);
      },
    );
  });

  group('isBestEffortRpcError', () {
    test('galat dari fungsi database dianggap kosong', () {
      expect(
        SupabaseDataGateway.isBestEffortRpcError(
          const PostgrestException(
            message: 'record "v_complex" is not assigned yet',
            code: '55000',
          ),
        ),
        isTrue,
      );
      expect(
        SupabaseDataGateway.isBestEffortRpcError(
          const PostgrestException(message: 'NOT_SIGNED_IN', code: 'P0001'),
        ),
        isTrue,
      );
    });

    test('gangguan jaringan dan server sibuk tidak dianggap kosong', () {
      for (final code in <String?>['57014', '08006', '53300', '40001']) {
        expect(
          SupabaseDataGateway.isBestEffortRpcError(
            PostgrestException(message: 'x', code: code),
          ),
          isFalse,
          reason: code,
        );
      }
      expect(
        SupabaseDataGateway.isBestEffortRpcError(
          const PostgrestException(message: 'Bad Gateway', code: '502'),
        ),
        isFalse,
      );
      expect(
        SupabaseDataGateway.isBestEffortRpcError(
          const PostgrestException(message: 'x'),
        ),
        isFalse,
      );
      expect(
        SupabaseDataGateway.isBestEffortRpcError(Exception('SocketException')),
        isFalse,
      );
    });
  });
}

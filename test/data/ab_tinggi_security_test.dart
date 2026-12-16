// Tes aplikasi untuk perbaikan keamanan prioritas tinggi (AB-06..AB-31).
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';

class _FakeRpcTransport implements SupabaseRpcTransport {
  final Map<String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>
  handlers =
      <String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>{};
  final List<({String fn, Map<String, dynamic> params})> calls =
      <({String fn, Map<String, dynamic> params})>[];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((fn: functionName, params: params));
    final handler = handlers[functionName];
    if (handler == null) throw StateError('Unhandled RPC: $functionName');
    return handler(params);
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((fn: functionName, params: params));
    throw StateError('Unhandled list RPC: $functionName');
  }
}

void main() {
  group('AB-10 kunci PIN per HP', () {
    test('HP yang ditahan karena banyak PIN salah mendapat pesan jelas', () {
      final e = SupabaseErrorMapper.map(
        'PostgrestException(message: POS_THROTTLED, code: P0001)',
      );
      expect(e.code, 'POS_THROTTLED');
      expect(e.message, contains('PIN salah'));
    });
  });

  group('AB-11 HP Pos perlu persetujuan pengurus', () {
    test('status QR dibaca dari server', () async {
      final fake = _FakeRpcTransport()
        ..handlers['pos_pairing_code_status'] = (_) async => <String, dynamic>{
          'status': 'scanned',
          'pos_device_id': 'pos-1',
          'label': 'HP Pos',
          'scanned_at': '2026-12-16T03:00:00Z',
        };
      final res = await SupabaseRpcGateway(fake).posPairingCodeStatus('ABCD');
      final status = res.valueOrNull!;
      expect(status.isScanned, isTrue);
      expect(status.posDeviceId, 'pos-1');
      expect(status.scannedAtUtc, DateTime.utc(2026, 12, 16, 3));
      expect(fake.calls.single.params, <String, dynamic>{'p_code': 'ABCD'});
    });

    test('HP Pos membaca status persetujuannya', () async {
      final fake = _FakeRpcTransport();
      fake.handlers['my_pos_pairing_status'] = (_) async => <String, dynamic>{
        'value': 'approved',
      };
      fake.handlers['approve_pos_device'] = (_) async => <String, dynamic>{
        'ok': true,
      };
      final gateway = SupabaseRpcGateway(fake);
      expect((await gateway.myPosPairingStatus()).valueOrNull, 'approved');
      expect((await gateway.approvePosDevice('pos-1')).isSuccess, isTrue);
      expect(fake.calls.last.params, <String, dynamic>{
        'p_pos_device_id': 'pos-1',
      });
    });

    test('pesan error pemasangan mudah dipahami', () {
      expect(
        SupabaseErrorMapper.map('Exception: DEVICE_IN_USE').code,
        'DEVICE_IN_USE',
      );
      expect(
        SupabaseErrorMapper.map('Exception: POS_PAIRING_EXPIRED').code,
        'POS_PAIRING_EXPIRED',
      );
      expect(
        SupabaseErrorMapper.map('Exception: PAIR_CODE_EXPIRED').message,
        contains('3 menit'),
      );
    });
  });

  group('AB-31 tutup alarm dan keluhan', () {
    test('satpam yang belum masuk shift mendapat pesan jelas', () {
      final e = SupabaseErrorMapper.map(
        'PostgrestException(message: NO_ACTIVE_SHIFT, code: P0001)',
      );
      expect(e.code, 'NO_ACTIVE_SHIFT');
      expect(e.message, contains('Masuk shift'));
    });
  });

  group('AB-28 patroli hanya saat shift', () {
    test('kode QR titik dikirim ke server bila ada', () async {
      final transport = _FakeRpcTransport();
      transport.handlers['submit_patrol_photo_idempotent'] = (_) async =>
          <String, dynamic>{
            'photo_id': 'p1',
            'round_id': 'r1',
            'server_received_at': '2026-12-16T01:00:00Z',
            'is_flagged': false,
          };
      final gateway = SupabaseRpcGateway(transport);
      await gateway.submitPatrolPhotoIdempotent(
        clientOperationId: 'op1',
        roundId: 'r1',
        checkpointId: 'c1',
        guardId: 'g1',
        photoUrl: 'patrol/x.jpg',
        photoSha256: 'sha',
        photoDhash: 'dh',
        latitude: -6.2,
        longitude: 106.8,
        gpsAccuracyMeters: 5,
        isMockLocation: false,
        deviceUptimeMs: 1000,
        clientCapturedAtUtc: DateTime.utc(2026, 12, 16, 1),
        qrToken: ' jagakomplek:cp:c1:abc ',
      );
      expect(
        transport.calls.last.params['p_qr_token'],
        'jagakomplek:cp:c1:abc',
      );
    });

    test('pesan QR dan titik mudah dipahami', () {
      for (final code in <String>[
        'QR_REQUIRED',
        'QR_INVALID',
        'CHECKPOINT_REQUIRED',
      ]) {
        final e = SupabaseErrorMapper.map(
          'PostgrestException(message: $code, code: P0001)',
        );
        expect(e.code, code);
        expect(e.message, isNot(contains('_')));
      }
    });

    test('foto patroli yang ditolak karena shift atau QR tidak diulang', () {
      for (final code in <String>[
        'NO_ACTIVE_SHIFT',
        'CHECKPOINT_REQUIRED',
        'QR_REQUIRED',
        'QR_INVALID',
      ]) {
        expect(OfflineSyncQueue.permanentErrorCodes, contains(code));
      }
    });
  });

  group('AB-14 HP satpam dikonfirmasi pengurus', () {
    test('daftar HP satpam yang menunggu dibaca dari server', () async {
      final rows = <Map<String, dynamic>>[
        <String, dynamic>{
          'invite_id': 'inv-1',
          'guard_id': 'g-1',
          'guard_name': 'Pak Anto',
          'email': 'anto@example.com',
          'requested_at': '2026-12-16T02:00:00Z',
        },
      ];
      final res = await SupabaseRpcGateway(
        _ListOnly(rows),
      ).listGuardLinkRequests();
      final list = res.valueOrNull!;
      expect(list.single.inviteId, 'inv-1');
      expect(list.single.guardName, 'Pak Anto');
      expect(list.single.requestedAtUtc, DateTime.utc(2026, 12, 16, 2));
    });

    test('konfirmasi dan link baru mengirim data yang benar', () async {
      final fake = _FakeRpcTransport();
      fake.handlers['decide_guard_link'] = (_) async => <String, dynamic>{
        'value': 'g-1',
      };
      fake.handlers['renew_guard_invite'] = (_) async => <String, dynamic>{
        'value': 'ABCD2345',
      };
      final gateway = SupabaseRpcGateway(fake);
      await gateway.decideGuardLink('inv-1', approve: true);
      expect(fake.calls.last.params, <String, dynamic>{
        'p_invite_id': 'inv-1',
        'p_approve': true,
      });
      final code = await gateway.renewGuardInvite('g-1');
      expect(code.valueOrNull, 'ABCD2345');
    });

    test('link yang sudah dibuka di HP lain mendapat pesan jelas', () {
      final e = SupabaseErrorMapper.map(
        'PostgrestException(message: INVITE_IN_USE, code: P0001)',
      );
      expect(e.code, 'INVITE_IN_USE');
      expect(e.message, contains('HP lain'));
    });
  });

  group('AB-26 aturan keuangan dua pengurus', () {
    test(
      'rumah sendiri, kasbon terlalu besar, dan kasbon ganda punya pesan jelas',
      () {
        expect(
          SupabaseErrorMapper.map(Exception('SELF_HOUSE')).message,
          contains('rumah Anda sendiri'),
        );
        expect(
          SupabaseErrorMapper.map(Exception('AMOUNT_TOO_HIGH')).message,
          contains('setengah gaji'),
        );
        expect(
          SupabaseErrorMapper.map(Exception('ADVANCE_ALREADY_ACTIVE')).code,
          'ADVANCE_ALREADY_ACTIVE',
        );
        expect(
          SupabaseErrorMapper.map(Exception('SELF_APPROVAL')).message,
          contains('pengurus lain'),
        );
      },
    );

    test(
      'gabung rumah yang menunggu persetujuan tidak dianggap berhasil',
      () async {
        final t = _FakeRpcTransport();
        t.handlers['merge_houses'] = (_) async => <String, dynamic>{
          'pending_approval': true,
          'approval_id': 'ap-1',
        };
        final res = await SupabaseRpcGateway(
          t,
        ).mergeHouses(childHouseId: 'h1', targetHouseId: 'h2');
        expect(res.isFailure, isTrue);
        expect(res.errorOrNull!.code, SupabaseRpcGateway.sentForApprovalCode);
        expect(res.errorOrNull!.message, contains('pengurus lain'));
      },
    );

    test('ubah status yang langsung berlaku tetap berhasil', () async {
      final t = _FakeRpcTransport();
      t.handlers['update_house_status'] = (_) async => <String, dynamic>{
        'pending_approval': false,
      };
      final res = await SupabaseRpcGateway(
        t,
      ).updateHouseStatus(houseId: 'h1', status: 'rented');
      expect(res.isSuccess, isTrue);
    });

    test('iuran tambahan biasa mengembalikan id komponen', () async {
      final t = _FakeRpcTransport();
      t.handlers['create_ad_hoc_fee'] = (_) async => <String, dynamic>{
        'pending_approval': false,
        'component_id': 'comp-1',
      };
      final res = await SupabaseRpcGateway(t).createAdHocFee(
        name: 'Iuran 17-an',
        monthlyAmountIdr: 20000,
        startMonth: DateTime(2026, 12),
        installmentMonths: 1,
        targetStatuses: const <String>['occupied'],
      );
      expect(res.valueOrNull, 'comp-1');
    });

    test('daftar persetujuan dibaca dari server', () async {
      final res = await SupabaseRpcGateway(
        _ListOnly(<Map<String, dynamic>>[
          <String, dynamic>{
            'approval_id': 'ap-1',
            'kind': 'merge_houses',
            'summary': 'Rumah C-03 akan digabung ke D-04.',
            'requested_by_name': 'Bendahara',
            'requested_at': '2026-12-16T02:00:00Z',
            'can_decide': true,
            'unpaid_idr': 150000,
          },
        ]),
      ).listFinanceApprovals();
      final row = res.valueOrNull!.single;
      expect(row.isHouseMerge, isTrue);
      expect(row.canDecide, isTrue);
      expect(row.unpaidIdr, 150000);
    });
  });

  group('AB-08 buka batas perbaikan bukti', () {
    test('permintaan baru dan yang sudah menunggu dibedakan', () async {
      final t = _FakeRpcTransport();
      t.handlers['request_payment_revision_reset'] = (_) async =>
          <String, dynamic>{'requested': true, 'already_pending': false};
      final gw = SupabaseRpcGateway(t);
      final res = await gw.requestPaymentRevisionReset(
        houseId: 'h1',
        month: DateTime(2026, 9),
      );
      expect(res.valueOrNull, isTrue);
      expect(t.calls.single.params['p_billing_month'], '2026-09-01');

      t.handlers['request_payment_revision_reset'] = (_) async =>
          <String, dynamic>{'requested': true, 'already_pending': true};
      final again = await gw.requestPaymentRevisionReset(
        houseId: 'h1',
        month: DateTime(2026, 9),
      );
      expect(again.valueOrNull, isFalse);
    });
  });

  group('AB-09 pendaftaran pemilik ganda', () {
    test(
      'persetujuan yang menunggu pengurus kedua tidak dianggap selesai',
      () async {
        final t = _FakeRpcTransport();
        t.handlers['approve_registration'] = (_) async => <String, dynamic>{
          'pending_approval': true,
          'approval_id': 'ap-9',
        };
        final res = await SupabaseRpcGateway(
          t,
        ).approveRegistration(requestId: 'r1', approve: true);
        expect(res.errorOrNull?.code, SupabaseRpcGateway.sentForApprovalCode);
      },
    );

    test('persetujuan biasa mengembalikan id rumah', () async {
      final t = _FakeRpcTransport();
      t.handlers['approve_registration'] = (_) async => <String, dynamic>{
        'house_id': 'house-1',
      };
      final res = await SupabaseRpcGateway(
        t,
      ).approveRegistration(requestId: 'r1', approve: true);
      expect(res.valueOrNull, 'house-1');
    });
  });

  group('AB-12 kontak warga', () {
    test('nomor hanya terisi untuk kontak yang dikirim server', () {
      final merged = SupabaseDataGateway.mergeUserContacts(
        <Map<String, dynamic>>[
          <String, dynamic>{'id': 'u1', 'full_name': 'Ketua'},
          <String, dynamic>{'id': 'u2', 'full_name': 'Warga Lain'},
        ],
        <Map<String, dynamic>>[
          <String, dynamic>{'user_id': 'u1', 'phone': '0811', 'email': null},
        ],
      );
      expect(merged[0]['phone'], '0811');
      expect(merged[1]['phone'], '');
      expect(merged[1]['full_name'], 'Warga Lain');
    });
  });

  group('AB-06 batas kiriman bukti bayar', () {
    test('kode penolakan punya pesan yang mudah dipahami', () {
      for (final code in <String>[
        'MONTH_NOT_BILLED',
        'PROOF_REQUIRED',
        'TOO_MANY_MONTHS',
        'AMOUNT_OUT_OF_RANGE',
        'TOO_MANY_PENDING',
      ]) {
        final e = SupabaseErrorMapper.map(Exception(code));
        expect(e.code, code);
        expect(e.message, isNot(contains('_')));
      }
    });
  });

  group('AB-07 bukti bayar dipakai ulang', () {
    test('kode penolakan punya pesan yang mudah dipahami', () {
      for (final code in <String>[
        'DUPLICATE_PROOF',
        'DUPLICATE_BANK_REFERENCE',
        'DUPLICATE_REVIEW_REQUIRED',
      ]) {
        final e = SupabaseErrorMapper.map(Exception(code));
        expect(e.code, code);
        expect(e.message, isNot(contains('_')));
      }
    });
  });
}

class _ListOnly extends _FakeRpcTransport {
  _ListOnly(this.rows);

  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((fn: functionName, params: params));
    return rows;
  }
}

import 'package:excel/excel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/config/complex_config.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/share_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/engines/finance_and_payroll_engine.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/features/pengurus/excel_house_importer.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _StubRpcTransport implements SupabaseRpcTransport {
  final Map<String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>
  handlers =
      <String, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>{};
  final List<Map<String, dynamic>> changesParams = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) {
    if (functionName == 'get_changes_since') changesParams.add(params);
    final fn = handlers[functionName];
    if (fn == null) throw StateError('No RPC handler for $functionName');
    return fn(params);
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

TransactionEntry _tx(
  String id,
  TransactionType type,
  String category,
  int amount,
) => TransactionEntry(
  id: id,
  complexId: 'cx',
  bankAccountId: 'acc',
  type: type,
  category: category,
  amountIdr: amount,
  txDateWib: DateTime(2026, 12, 5),
  description: category,
  inputByUserId: 'u',
  inputByName: 'Bendahara',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Sinkron perubahan', () {
    test(
      'titik sinkron tidak maju bila ada bagian data yang gagal dimuat',
      () async {
        const complexId = 'dddddddd-1111-2222-3333-444444444444';
        final transport = _StubRpcTransport();
        transport.handlers['get_my_session_profile'] = (_) async =>
            <String, dynamic>{
              'has_active_complex': true,
              'complex_id': complexId,
              'complex_name': 'Komplek Uji',
              'join_code': 'UJI',
              'user_id': 'u_ketua',
              'full_name': 'Pak Ketua',
              'phone': '081233334444',
              'primary_role': 'warga',
              'is_approved': true,
              'house_ids': const <String>[],
              'committee_roles': const <String>['ketua'],
            };
        transport.handlers['get_changes_since'] = (_) async =>
            <String, dynamic>{
              'server_time': '2026-12-14T12:00:00Z',
              'changed_tables': const <String>['shift_offers'],
              'changed_slices': const <String>['schedule'],
            };

        var failSlice = true;
        final session = AppSession(
          SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
          rpcGatewayOverride: SupabaseRpcGateway(transport),
          fetchSnapshotOverride: (id) async =>
              AppSuccess<RemoteComplexSnapshot>(
                RemoteComplexSnapshot(
                  complexId: id,
                  houses: const <Map<String, dynamic>>[],
                  registrationRequests: const <Map<String, dynamic>>[],
                  bankAccounts: const <Map<String, dynamic>>[],
                  feeComponents: const <Map<String, dynamic>>[],
                  guards: const <Map<String, dynamic>>[],
                  checkpoints: const <Map<String, dynamic>>[],
                  announcements: const <Map<String, dynamic>>[],
                  complaints: const <Map<String, dynamic>>[],
                  configurations: const <String, dynamic>{},
                ),
              ),
          fetchSliceOverride: (id, slice) async {
            if (failSlice) {
              return const AppFailure<RemoteComplexSlice>(
                AppException(code: 'NETWORK', message: 'Koneksi putus'),
              );
            }
            return AppSuccess<RemoteComplexSlice>(
              RemoteComplexSlice(slice: slice, complexId: id),
            );
          },
          realtimeDebounceDuration: Duration.zero,
          realtimeJitterMax: Duration.zero,
        );

        await session.hydrateActiveCloudComplex();
        await session.syncDeltaSinceLastSync();
        final firstSince = transport.changesParams.last['p_since'];

        // Bagian jadwal gagal dimuat: sinkron berikutnya mengulang dari
        // titik yang sama, bukan dari jam server terakhir.
        await session.syncDeltaSinceLastSync();
        expect(transport.changesParams.last['p_since'], firstSince);

        failSlice = false;
        await session.syncDeltaSinceLastSync();
        await session.syncDeltaSinceLastSync();
        expect(
          transport.changesParams.last['p_since'],
          DateTime.utc(2026, 12, 14, 12).toIso8601String(),
        );

        session.dispose();
      },
    );
  });

  group('Tagihan dan kas', () {
    test(
      'tagihan terbuka dan lunas digabung tanpa dobel, bulan terbaru dulu',
      () {
        final merged = SupabaseDataGateway.mergeBillPages(
          <Map<String, dynamic>>[
            <String, dynamic>{'id': 'b1', 'billing_month': '2024-01-01'},
            <String, dynamic>{'id': 'b2', 'billing_month': '2026-11-01'},
          ],
          <Map<String, dynamic>>[
            <String, dynamic>{'id': 'b2', 'billing_month': '2026-11-01'},
            <String, dynamic>{'id': 'b3', 'billing_month': '2026-12-01'},
          ],
        );
        expect(merged.map((r) => r['id']), <String>['b3', 'b2', 'b1']);
      },
    );

    test('transfer antar rekening tidak dihitung penerimaan/pengeluaran', () {
      const engine = FinanceAndPayrollEngine();
      final summary = engine.summarizeFinances(
        accounts: const <BankAccount>[],
        transactions: <TransactionEntry>[
          _tx('t1', TransactionType.income, 'Iuran', 300000),
          _tx('t2', TransactionType.expense, 'Listrik pos', 100000),
          _tx('t3', TransactionType.expense, 'Transfer Keluar', 500000),
          _tx('t4', TransactionType.income, 'Transfer Masuk', 500000),
        ],
        periodMonth: const BillingMonth(2026, 12),
        prepaidFutureDuesIdr: 0,
        config: const ComplexConfig(complexId: 'cx', complexName: 'Komplek'),
      );
      expect(summary.incomeInPeriodIdr, 300000);
      expect(summary.expenseInPeriodIdr, 100000);
    });
  });

  group('Masukan dan pesan', () {
    test(
      'memilih ribuan lalu mengetik satu angka tidak membuang angka itu',
      () {
        const formatter = RupiahInputFormatter();
        final result = formatter.formatEditUpdate(
          const TextEditingValue(
            text: '10.000',
            selection: TextSelection(baseOffset: 3, extentOffset: 6),
          ),
          const TextEditingValue(
            text: '10.5',
            selection: TextSelection.collapsed(offset: 4),
          ),
        );
        expect(result.text, '105');
      },
    );

    test('tempelan nominal dengan desimal tetap dibuang desimalnya', () {
      const formatter = RupiahInputFormatter();
      final result = formatter.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(
          text: '1.250.000,00',
          selection: TextSelection.collapsed(offset: 12),
        ),
      );
      expect(result.text, '1.250.000');
    });

    test('kode galat server baru punya pesan yang jelas', () {
      final pending = SupabaseErrorMapper.map(
        const PostgrestException(
          message: 'PENDING_TRANSFER_OTHER_MONTHS',
          code: 'P0001',
        ),
      );
      expect(pending.code, 'PENDING_TRANSFER_OTHER_MONTHS');
      expect(pending.message, contains('bukti transfer'));
      final closed = SupabaseErrorMapper.map(
        const PostgrestException(message: 'ALREADY_CLOSED', code: 'P0001'),
      );
      expect(closed.code, 'ALREADY_CLOSED');
    });

    test(
      'hanya penolakan izin yang dianggap kosong, bukan gangguan jaringan',
      () {
        expect(
          SupabaseDataGateway.isOptionalRpcError(
            const PostgrestException(message: 'FORBIDDEN', code: 'P0001'),
          ),
          isTrue,
        );
        expect(
          SupabaseDataGateway.isOptionalRpcError(
            const PostgrestException(message: 'nope', code: 'PGRST202'),
          ),
          isTrue,
        );
        expect(
          SupabaseDataGateway.isOptionalRpcError(
            const PostgrestException(message: 'timeout', code: '57014'),
          ),
          isFalse,
        );
        expect(
          SupabaseDataGateway.isOptionalRpcError(Exception('SocketException')),
          isFalse,
        );
      },
    );
  });

  group('Impor rumah dari Excel', () {
    test('baris pertama berisi data tidak dibuang sebagai judul', () {
      final excel = Excel.createExcel();
      final sheet = excel['Rumah'];
      excel.setDefaultSheet('Rumah');
      sheet.appendRow(<CellValue>[TextCellValue('A'), TextCellValue('1')]);
      sheet.appendRow(<CellValue>[TextCellValue('A'), TextCellValue('2')]);
      if (excel.tables.containsKey('Sheet1')) excel.delete('Sheet1');
      final rows = ExcelHouseImporter.parseExcelBytes(
        Uint8List.fromList(excel.save()!),
      );
      expect(rows.map((r) => r.number), <String>['1', '2']);
    });
  });

  group('Tombol telepon darurat', () {
    const channel = MethodChannel('com.yubana.jagakomplek/media_ocr');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('membuka aplikasi telepon dengan nomor terisi', () async {
      MethodCall? seen;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seen = call;
        return true;
      });
      expect(await ShareService.openDialer('112'), isTrue);
      expect(seen?.method, 'openDialer');
      expect((seen?.arguments as Map)['phone'], '112');
    });

    test('tanpa aplikasi telepon, nomor disalin', () async {
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      expect(await ShareService.openDialer('081234567890'), isFalse);
      expect(copied, '081234567890');
    });
  });
}

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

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
    if (handler == null) {
      throw StateError('Unhandled RPC: $functionName');
    }
    return handler(params);
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((fn: functionName, params: params));
    return const <Map<String, dynamic>>[];
  }
}

KomplekRepository _buildCloudCommitteeRepo({
  required DateTime nowWib,
  String committeeUserId = 'u_bendahara',
  String committeeHouseId = 'h_a01',
  String targetHouseId = 'h_a12',
  bool includeSecondOfficer = true,
}) {
  final profile = RemoteSessionProfile(
    hasActiveComplex: true,
    userId: committeeUserId,
    complexId: 'cx_cloud',
    complexName: 'Komplek Harmoni',
    joinCode: 'HRM123',
    fullName: 'Bu Sari Bendahara',
    phone: '081211112222',
    houseIds: <String>[committeeHouseId],
    committeeRoles: const <String>['bendahara'],
  );

  final snapshot = RemoteComplexSnapshot(
    complexId: 'cx_cloud',
    houses: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': committeeHouseId,
        'complex_id': 'cx_cloud',
        'block': 'A',
        'number': '01',
        'gang': 'Gang 1',
        'unique_code': 1,
        'status': 'occupied',
        'is_merged': false,
        'dues_exempt': false,
        'security_only': false,
        'credit_balance_idr': 0,
      },
      <String, dynamic>{
        'id': targetHouseId,
        'complex_id': 'cx_cloud',
        'block': 'A',
        'number': '12',
        'gang': 'Gang 1',
        'unique_code': 12,
        'status': 'occupied',
        'is_merged': false,
        'dues_exempt': false,
        'security_only': false,
        'credit_balance_idr': 0,
      },
    ],
    registrationRequests: const <Map<String, dynamic>>[],
    bankAccounts: const <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'ba_bca',
        'complex_id': 'cx_cloud',
        'name': 'BCA Kas RT',
        'bank_name': 'BCA',
        'account_number': '1234567890',
        'account_holder': 'Kas RT 01',
        'opening_balance_idr': 5000000,
        'is_default': true,
        'is_cash': false,
        'is_active': true,
      },
      <String, dynamic>{
        'id': 'ba_kas',
        'complex_id': 'cx_cloud',
        'name': 'Kas Tunai',
        'bank_name': 'Tunai',
        'account_number': '-',
        'account_holder': 'Bendahara',
        'opening_balance_idr': 500000,
        'is_default': false,
        'is_cash': true,
        'is_active': true,
      },
    ],
    feeComponents: const <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'fc_iuran',
        'complex_id': 'cx_cloud',
        'name': 'Iuran Keamanan & Kebersihan',
        'is_routine': true,
        'billable_statuses': <String>['occupied', 'rented'],
      },
    ],
    feeRates: const <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'fr_1',
        'component_id': 'fc_iuran',
        'amount_idr': 150000,
        'effective_month': '2026-01-01',
      },
    ],
    bills: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'bill_dec',
        'complex_id': 'cx_cloud',
        'house_id': targetHouseId,
        'component_id': 'fc_iuran',
        'billing_month': '2026-12-01',
        'amount_idr': 150000,
        'paid_amount_idr': 0,
        'status': 'unpaid',
      },
      <String, dynamic>{
        'id': 'bill_jan',
        'complex_id': 'cx_cloud',
        'house_id': targetHouseId,
        'component_id': 'fc_iuran',
        'billing_month': '2027-01-01',
        'amount_idr': 150000,
        'paid_amount_idr': 0,
        'status': 'unpaid',
      },
    ],
    guards: const <Map<String, dynamic>>[],
    checkpoints: const <Map<String, dynamic>>[],
    announcements: const <Map<String, dynamic>>[],
    complaints: const <Map<String, dynamic>>[],
    configurations: const <String, dynamic>{
      'name': 'Komplek Harmoni',
      'join_code': 'HRM123',
    },
    users: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': committeeUserId,
        'full_name': 'Bu Sari Bendahara',
        'phone': '081211112222',
        'primary_role': 'warga',
        'is_approved': true,
        'is_active': true,
      },
      if (includeSecondOfficer)
        const <String, dynamic>{
          'id': 'u_ketua',
          'full_name': 'Pak Budi Ketua',
          'phone': '081299998888',
          'primary_role': 'warga',
          'is_approved': true,
          'is_active': true,
        },
    ],
    committeeMembers: <Map<String, dynamic>>[
      <String, dynamic>{
        'user_id': committeeUserId,
        'full_name': 'Bu Sari Bendahara',
        'positions': const <String>['bendahara'],
        'is_active': true,
      },
      if (includeSecondOfficer)
        const <String, dynamic>{
          'user_id': 'u_ketua',
          'full_name': 'Pak Budi Ketua',
          'positions': <String>['ketua'],
          'is_active': true,
        },
    ],
  );

  return SupabaseSnapshotHydrator.buildRepository(
    profile: profile,
    snapshot: snapshot,
    clock: () => nowWib,
  );
}

void main() {
  group('CI-08: SupabaseSnapshotHydrator.mapPaymentRow', () {
    final nowWib = DateTime(2026, 12, 21, 10);
    const house = House(
      id: 'h_a12',
      complexId: 'cx_1',
      block: 'A',
      number: '12',
      gang: 'Gang 1',
      uniqueCode: 12,
      status: HouseStatus.occupied,
      residentNames: <String>['Pak Hendra'],
    );
    final houseById = <String, House>{house.id: house};
    final userById = <String, Map<String, dynamic>>{
      'u_bendahara': <String, dynamic>{
        'id': 'u_bendahara',
        'full_name': 'Bu Sari',
      },
      'u_warga': <String, dynamic>{'id': 'u_warga', 'full_name': 'Pak Hendra'},
    };

    test(
      'memetakan committee_transfer lengkap dengan sender_name & paid_at',
      () {
        final mapped = SupabaseSnapshotHydrator.mapPaymentRow(
          row: <String, dynamic>{
            'id': 'pay_wa_1',
            'house_id': 'h_a12',
            'submitted_by': 'u_bendahara',
            'billing_months': <String>['2026-12-01', '2027-01-01'],
            'base_amount_idr': 300000,
            'unique_code': 0,
            'total_transfer_idr': 300000,
            'bank_account_id': 'ba_bca',
            'proof_url': 'cx_1/h_a12/2026/12/proof.jpg',
            'bank_reference': 'BCA-998877',
            'status': 'approved',
            'payment_channel': 'committee_transfer',
            'recorded_by_committee': true,
            'is_cash_payment': false,
            'sender_name': 'Hendra Wijaya',
            'paid_at_date': '2026-12-20',
            'notes': 'Bukti dari grup WA RT',
            'verified_by': 'u_bendahara',
            'verified_at': '2026-12-21T03:00:00Z',
            'created_at': '2026-12-21T03:00:00Z',
            'receipt_number': 'TRF-MNL-202612-0001',
          },
          complexId: 'cx_1',
          houseById: houseById,
          userById: userById,
          nowWib: nowWib,
        );

        expect(mapped.paymentChannel, PaymentChannel.committeeTransfer);
        expect(mapped.recordedByCommittee, isTrue);
        expect(mapped.isCommitteeTransfer, isTrue);
        expect(mapped.isCommitteeCash, isFalse);
        expect(mapped.senderName, 'Hendra Wijaya');
        expect(mapped.paidAtDateWib, WibDateTime.wib(2026, 12, 20));
        expect(mapped.notes, 'Bukti dari grup WA RT');
        expect(mapped.bankReference, 'BCA-998877');
        expect(mapped.verifiedByName, 'Bu Sari');
        expect(mapped.months, const <BillingMonth>[
          BillingMonth(2026, 12),
          BillingMonth(2027, 1),
        ]);
      },
    );

    test(
      'fallback row tunai lama (is_cash_payment=true tanpa payment_channel)',
      () {
        final mapped = SupabaseSnapshotHydrator.mapPaymentRow(
          row: <String, dynamic>{
            'id': 'pay_cash_legacy',
            'house_id': 'h_a12',
            'billing_months': <String>['2026-12-01'],
            'base_amount_idr': 150000,
            'total_transfer_idr': 150000,
            'status': 'reversed',
            'is_cash_payment': true,
            'receiver_label': 'Pak Ketua',
            'reversal_reason': 'Salah pilih rumah',
            'created_at': '2026-12-21T03:00:00Z',
          },
          complexId: 'cx_1',
          houseById: houseById,
          userById: userById,
          nowWib: nowWib,
        );

        expect(mapped.paymentChannel, PaymentChannel.committeeCash);
        expect(mapped.recordedByCommittee, isTrue);
        expect(mapped.isCommitteeCash, isTrue);
        expect(mapped.receiverLabel, 'Pak Ketua');
        expect(mapped.verifiedByName, 'Pak Ketua');
        expect(mapped.status, PaymentStatus.reversed);
        expect(mapped.reversalReason, 'Salah pilih rumah');
      },
    );

    test('memetakan transfer warga biasa sebagai resident_app', () {
      final mapped = SupabaseSnapshotHydrator.mapPaymentRow(
        row: <String, dynamic>{
          'id': 'pay_warga_1',
          'house_id': 'h_a12',
          'submitted_by': 'u_warga',
          'billing_months': <String>['2026-12-01'],
          'base_amount_idr': 150000,
          'unique_code': 12,
          'total_transfer_idr': 150012,
          'status': 'pending',
          'created_at': '2026-12-21T03:00:00Z',
        },
        complexId: 'cx_1',
        houseById: houseById,
        userById: userById,
        nowWib: nowWib,
      );

      expect(mapped.paymentChannel, PaymentChannel.residentApp);
      expect(mapped.recordedByCommittee, isFalse);
      expect(mapped.isCommitteeRecorded, isFalse);
      expect(mapped.submittedByName, 'Pak Hendra');
    });
  });

  group('CI-09: SupabaseRpcGateway & SupabaseErrorMapper', () {
    test(
      'recordCommitteePayment menyusun payload RPC & parsing hasil lengkap',
      () async {
        final transport = _FakeRpcTransport();
        transport.handlers['record_committee_payment'] = (params) async =>
            <String, dynamic>{
              'payment_id': 'pay_srv_1',
              'status': 'approved',
              'payment_channel': 'committee_transfer',
              'receipt_number': 'TRF-MNL-202612-0042',
              'amount_idr': 900000,
              'allocated_idr': 300000,
              'surplus_idr': 600000,
              'credit_status': 'pending_approval',
              'credit_approval_id': 'appr_cr_9',
              'bank_account_id': 'ba_bca',
              'paid_at_date': '2026-12-19',
              'billing_months': <String>['2026-12-01', '2027-01-01'],
            };

        final gateway = SupabaseRpcGateway(transport);
        final res = await gateway.recordCommitteePayment(
          houseId: 'h_a12',
          billingMonths: <DateTime>[
            DateTime(2026, 12, 15),
            DateTime(2027, 1, 5),
          ],
          paymentMethod: 'transfer',
          bankAccountId: 'ba_bca',
          amountIdr: 900000,
          paidAtDate: DateTime(2026, 12, 19),
          proofUrl: 'cx_1/h_a12/2026/12/proof.jpg',
          proofSha256: 'sha256_abc',
          proofDhash: 'dhash_xyz',
          bankReference: ' BCA-7788 ',
          senderName: ' Hendra ',
          notes: ' Kirim via WA ',
          clientOperationId: '11111111-1111-4111-8111-111111111111',
        );

        expect(res.isSuccess, isTrue);
        final data = res.valueOrNull!;
        expect(data.paymentId, 'pay_srv_1');
        expect(data.paymentChannel, 'committee_transfer');
        expect(data.receiptNumber, 'TRF-MNL-202612-0042');
        expect(data.allocatedIdr, 300000);
        expect(data.surplusIdr, 600000);
        expect(data.isCreditPendingApproval, isTrue);
        expect(data.creditApprovalId, 'appr_cr_9');
        expect(data.paidAtDateIso, '2026-12-19');
        expect(data.billingMonthsIso, const <String>[
          '2026-12-01',
          '2027-01-01',
        ]);

        final sent = transport.calls.single.params;
        expect(sent['p_house_id'], 'h_a12');
        expect(sent['p_billing_months'], const <String>[
          '2026-12-01',
          '2027-01-01',
        ]);
        expect(sent['p_payment_method'], 'transfer');
        expect(sent['p_paid_at_date'], '2026-12-19');
        expect(sent['p_bank_reference'], 'BCA-7788');
        expect(sent['p_sender_name'], 'Hendra');
        expect(sent['p_notes'], 'Kirim via WA');
        expect(sent['p_proof_sha256'], 'sha256_abc');
        expect(sent['p_proof_dhash'], 'dhash_xyz');
      },
    );

    test(
      'reverseCommitteePayment memetakan pembatalan <24j dan >24j (AB-26)',
      () async {
        final transport = _FakeRpcTransport();
        transport.handlers['reverse_committee_payment'] = (params) async {
          if (params['p_payment_id'] == 'pay_old') {
            return <String, dynamic>{
              'success': true,
              'pending_approval': true,
              'approval_id': 'appr_rev_22',
              'payment_id': 'pay_old',
              'status': 'approved',
              'reversed_amount_idr': 0,
            };
          }
          return <String, dynamic>{
            'success': true,
            'pending_approval': false,
            'payment_id': 'pay_new',
            'status': 'reversed',
            'reversed_amount_idr': 150000,
          };
        };

        final gateway = SupabaseRpcGateway(transport);

        final direct = await gateway.reverseCommitteePayment(
          paymentId: 'pay_new',
          reason: 'Salah nominal',
        );
        expect(direct.isSuccess, isTrue);
        expect(direct.valueOrNull!.pendingApproval, isFalse);
        expect(direct.valueOrNull!.status, 'reversed');
        expect(direct.valueOrNull!.reversedAmountIdr, 150000);

        final queued = await gateway.reverseCommitteePayment(
          paymentId: 'pay_old',
          reason: 'Salah rumah lewat 24 jam',
        );
        expect(queued.isSuccess, isTrue);
        expect(queued.valueOrNull!.pendingApproval, isTrue);
        expect(queued.valueOrNull!.approvalId, 'appr_rev_22');
        expect(queued.valueOrNull!.reversedAmountIdr, 0);

        final approval = RemoteFinanceApproval.fromJson(const <String, dynamic>{
          'approval_id': 'appr_rev_22',
          'kind': 'reverse_committee_payment',
          'summary': 'Batalkan pembayaran A-12',
          'requested_by_name': 'Bu Sari',
          'can_decide': true,
        });
        expect(approval.isReverseCommitteePayment, isTrue);
        expect(approval.isHouseMerge, isFalse);
      },
    );

    test('SupabaseErrorMapper memetakan seluruh kode error CI-03 & CI-04', () {
      const codes = <String>[
        'SELF_HOUSE',
        'FORBIDDEN_ROLE',
        'PROOF_OR_REF_REQUIRED',
        'DUPLICATE_PROOF',
        'DUPLICATE_BANK_REFERENCE',
        'DATE_BEFORE_OPENING_BALANCE',
        'BOOK_CLOSED',
        'PENDING_TRANSFER_OTHER_MONTHS',
        'ALREADY_PAID',
        'CREDIT_ALREADY_USED',
        'SECOND_OFFICER_REQUIRED',
        'STORAGE_QUOTA',
        'INVALID_BANK_ACCOUNT',
        'INVALID_DATE',
        'NOT_COMMITTEE_PAYMENT',
        'ALREADY_REVERSED',
      ];

      for (final code in codes) {
        final mapped = SupabaseErrorMapper.map(
          Exception('PostgrestException: $code'),
        );
        expect(mapped.code, code, reason: 'Kode $code harus tetap utuh');
        expect(
          mapped.message,
          isNot(contains('Terjadi kendala pada server')),
          reason: 'Kode $code harus punya pesan ramah bahasa Indonesia',
        );
      }
    });
  });

  group('CI-10: KomplekRepository demo parity', () {
    test(
      'mencatat transfer WA multi-bulan, menolak KP-1, SELF_HOUSE, dan duplikat ref',
      () async {
        final now = DateTime(2026, 12, 21, 10);
        final repo = KomplekRepository.createPilotDemo(clock: () => now);
        final bendahara = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);

        final ownHouseId = bendahara.houseIds.first;
        final targetHouse = repo.houses.firstWhere(
          (h) => h.displayLabel == 'A-12',
        );
        final bank = repo.bankAccounts.firstWhere(
          (a) => !a.isCashRegister && a.isActive,
        );
        final initialBalance = bank.balanceIdr;

        // 1. SELF_HOUSE blocked
        final selfRes = await repo.recordCommitteePayment(
          houseId: ownHouseId,
          billingMonths: const <BillingMonth>[BillingMonth(2027, 1)],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: bank.id,
          bankReference: 'REF-SELF-1',
        );
        expect(selfRes.isFailure, isTrue);
        expect(selfRes.errorOrNull!.code, 'SELF_HOUSE');

        // 2. KP-1: transfer without proof or bankReference blocked
        final kp1Res = await repo.recordCommitteePayment(
          houseId: targetHouse.id,
          billingMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: bank.id,
        );
        expect(kp1Res.isFailure, isTrue);
        expect(kp1Res.errorOrNull!.code, 'PROOF_OR_REF_REQUIRED');

        // 3. Multi-month WA transfer succeeds
        final okRes = await repo.recordCommitteePayment(
          houseId: targetHouse.id,
          billingMonths: const <BillingMonth>[
            BillingMonth(2026, 12),
            BillingMonth(2027, 1),
          ],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: bank.id,
          bankReference: 'BCA-WA-1201',
          senderName: 'Hendra A12',
          paidAtWib: DateTime(2026, 12, 20),
          notes: 'Konfirmasi di WA RT',
        );
        expect(okRes.isSuccess, isTrue);
        final outcome = okRes.valueOrNull!;
        expect(
          outcome.payment.paymentChannel,
          PaymentChannel.committeeTransfer,
        );
        expect(outcome.payment.recordedByCommittee, isTrue);
        expect(outcome.payment.receiptNumber, startsWith('TRF-MNL-'));
        expect(outcome.payment.senderName, 'Hendra A12');
        expect(outcome.payment.paidAtDateWib, DateTime(2026, 12, 20));
        expect(outcome.surplusIdr, 0);

        final updatedBank = repo.bankAccounts.firstWhere(
          (a) => a.id == bank.id,
        );
        expect(
          updatedBank.balanceIdr,
          initialBalance + outcome.payment.totalTransferIdr,
        );
        expect(
          repo.bills
              .where(
                (b) =>
                    b.houseId == targetHouse.id &&
                    (b.month == const BillingMonth(2026, 12) ||
                        b.month == const BillingMonth(2027, 1)),
              )
              .every((b) => b.status == BillStatus.paid),
          isTrue,
        );

        // 4. Duplicate bank reference blocked on another house
        final otherHouse = repo.houses.firstWhere(
          (h) => h.displayLabel == 'B-05',
        );
        final dupRes = await repo.recordCommitteePayment(
          houseId: otherHouse.id,
          billingMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: bank.id,
          bankReference: 'bca-wa-1201',
        );
        expect(dupRes.isFailure, isTrue);
        expect(dupRes.errorOrNull!.code, 'DUPLICATE_BANK_REFERENCE');
      },
    );

    test(
      'mendukung underpaid, overpaid AB-08, pembatalan <24j dan >24j',
      () async {
        var currentTime = DateTime(2026, 12, 21, 10);
        final repo = KomplekRepository.createPilotDemo(
          clock: () => currentTime,
        );
        final bendahara = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);

        final bank = repo.bankAccounts.firstWhere(
          (a) => !a.isCashRegister && a.isActive,
        );
        final houseUnder = repo.houses.firstWhere(
          (h) => h.displayLabel == 'B-05',
        );
        final houseOver = repo.houses.firstWhere(
          (h) => h.displayLabel == 'B-11',
        );

        // Underpaid partial transfer
        final underRes = await repo.recordCommitteePayment(
          houseId: houseUnder.id,
          billingMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: bank.id,
          amountIdr: 50000,
          bankReference: 'REF-UNDER-1',
        );
        expect(underRes.isSuccess, isTrue);
        expect(underRes.valueOrNull!.payment.status, PaymentStatus.underpaid);
        expect(underRes.valueOrNull!.allocatedIdr, 50000);

        // Reversal <24h restores bills & marks reversed
        final revDirect = await repo.reverseCommitteePayment(
          paymentId: underRes.valueOrNull!.payment.id,
          reason: 'Nominal keliru',
        );
        expect(revDirect.isSuccess, isTrue);
        expect(revDirect.valueOrNull!.pendingApproval, isFalse);
        expect(revDirect.valueOrNull!.payment.status, PaymentStatus.reversed);
        expect(revDirect.valueOrNull!.reversedAmountIdr, 50000);
        expect(
          repo.bills
              .where(
                (b) =>
                    b.houseId == houseUnder.id &&
                    b.month == const BillingMonth(2026, 12),
              )
              .every(
                (b) => b.paidAmountIdr == 0 && b.status == BillStatus.unpaid,
              ),
          isTrue,
        );

        // Surplus > 3x the bill (or > Rp1 juta) triggers AB-08
        // pending_approval, same rule as app.overpayment_needs_second_approval.
        final dueDec = repo.bills
            .where(
              (b) =>
                  b.houseId == houseOver.id &&
                  b.month == const BillingMonth(2026, 12),
            )
            .fold<int>(0, (s, b) => s + b.remainingIdr);
        final overRes = await repo.recordCommitteePayment(
          houseId: houseOver.id,
          billingMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: bank.id,
          amountIdr: dueDec + 700000,
          bankReference: 'REF-OVER-AB08',
        );
        expect(overRes.isSuccess, isTrue);
        expect(overRes.valueOrNull!.surplusIdr, 700000);
        expect(overRes.valueOrNull!.isCreditPendingApproval, isTrue);
        expect(overRes.valueOrNull!.creditApprovalId, isNotNull);

        // Advance clock > 24h -> triggers AB-26 pending approval (demo has >1 officer)
        currentTime = currentTime.add(const Duration(hours: 26));
        final revLate = await repo.reverseCommitteePayment(
          paymentId: overRes.valueOrNull!.payment.id,
          reason: 'Koreksi pencatatan kemarin',
        );
        expect(revLate.isSuccess, isTrue);
        expect(revLate.valueOrNull!.pendingApproval, isTrue);
        expect(revLate.valueOrNull!.approvalId, isNotNull);
      },
    );

    test(
      'komplek 1 pengurus menolak pembatalan >24j dengan SECOND_OFFICER_REQUIRED',
      () async {
        var currentTime = DateTime(2026, 12, 21, 10);
        final repo = KomplekRepository.createNewComplex(
          complexName: 'Komplek Solo',
          founderName: 'Pak Solo',
          founderBlock: 'A',
          founderNumber: '01',
          clock: () => currentTime,
        );
        final imp = repo.importHousesFromCsvSetup('A,02,Gang 1');
        expect(imp.isSuccess, isTrue);
        final house2 = repo.houses.firstWhere((h) => h.displayLabel == 'A-02');
        // Ensure a bill exists for A-02 in Dec 2026
        final addFee = repo.createAdHocFee(
          name: 'Iuran Awal',
          monthlyAmountIdr: 100000,
          startMonth: const BillingMonth(2026, 12),
          installmentMonths: 1,
          targetStatuses: const <HouseStatus>{HouseStatus.occupied},
        );
        expect(addFee.isSuccess, isTrue);

        final payRes = await repo.recordCommitteePayment(
          houseId: house2.id,
          billingMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          method: CommitteePaymentMethod.cash,
          receiverLabel: 'Pak Solo',
        );
        expect(payRes.isSuccess, isTrue);

        currentTime = currentTime.add(const Duration(hours: 30));
        final revRes = await repo.reverseCommitteePayment(
          paymentId: payRes.valueOrNull!.payment.id,
          reason: 'Salah catat',
        );
        expect(revRes.isFailure, isTrue);
        expect(revRes.errorOrNull!.code, 'SECOND_OFFICER_REQUIRED');
      },
    );
  });

  group('CI-10: KomplekRepository stubbed cloud mode', () {
    test(
      'upload bukti -> RPC recordCommitteePayment -> refresh slice',
      () async {
        final now = DateTime(2026, 12, 21, 10);
        final repo = _buildCloudCommitteeRepo(nowWib: now);

        var uploadCalled = false;
        var rpcCalled = false;
        var refreshCount = 0;
        String? sentProofUrl;
        String? sentSha256;

        repo.attachCloudSync(
          onCloudUploadCommitteePaymentProof: (houseId, bytes, opId) async {
            uploadCalled = true;
            expect(houseId, 'h_a12');
            expect(bytes.length, 4);
            return const AppSuccess((
              storagePath: 'cx_cloud/h_a12/2026/12/proof_1.jpg',
              sha256: 'sha256_deadbeef',
              dhash: 'dhash_0123',
            ));
          },
          onCloudRecordCommitteePayment:
              ({
                required String houseId,
                required List<BillingMonth> billingMonths,
                required CommitteePaymentMethod method,
                String? bankAccountId,
                int? amountIdr,
                DateTime? paidAtDate,
                String? proofUrl,
                String? proofSha256,
                String? proofDhash,
                String? bankReference,
                String? senderName,
                String? receiverLabel,
                String? notes,
                required String clientOperationId,
              }) async {
                rpcCalled = true;
                sentProofUrl = proofUrl;
                sentSha256 = proofSha256;
                return AppSuccess((
                  paymentId: 'pay_cloud_1',
                  status: 'approved',
                  paymentChannel: 'committee_transfer',
                  receiptNumber: 'TRF-MNL-202612-0009',
                  amountIdr: 300000,
                  allocatedIdr: 300000,
                  surplusIdr: 0,
                  creditStatus: 'none',
                  creditApprovalId: null,
                  bankAccountId: 'ba_bca',
                  paidAtDateWib: DateTime(2026, 12, 20),
                  billingMonths: billingMonths,
                ));
              },
          onCloudRefreshCommitteePayments: () async {
            refreshCount++;
          },
        );

        final res = await repo.recordCommitteePayment(
          houseId: 'h_a12',
          billingMonths: const <BillingMonth>[
            BillingMonth(2026, 12),
            BillingMonth(2027, 1),
          ],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: 'ba_bca',
          proofImageBytes: Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]),
          senderName: 'Pak Hendra',
          paidAtWib: DateTime(2026, 12, 20),
        );

        expect(res.isSuccess, isTrue);
        expect(uploadCalled, isTrue);
        expect(rpcCalled, isTrue);
        expect(refreshCount, 1);
        expect(sentProofUrl, 'cx_cloud/h_a12/2026/12/proof_1.jpg');
        expect(sentSha256, 'sha256_deadbeef');
        expect(repo.payments.any((p) => p.id == 'pay_cloud_1'), isTrue);
      },
    );

    test(
      'gagal upload bukti menghentikan RPC tanpa mengotori state lokal',
      () async {
        final now = DateTime(2026, 12, 21, 10);
        final repo = _buildCloudCommitteeRepo(nowWib: now);

        var rpcCalled = false;
        repo.attachCloudSync(
          onCloudUploadCommitteePaymentProof: (houseId, bytes, opId) async =>
              const AppFailure(
                AppException(
                  code: 'STORAGE_QUOTA',
                  message: 'Ruang penyimpanan penuh.',
                ),
              ),
          onCloudRecordCommitteePayment:
              ({
                required String houseId,
                required List<BillingMonth> billingMonths,
                required CommitteePaymentMethod method,
                String? bankAccountId,
                int? amountIdr,
                DateTime? paidAtDate,
                String? proofUrl,
                String? proofSha256,
                String? proofDhash,
                String? bankReference,
                String? senderName,
                String? receiverLabel,
                String? notes,
                required String clientOperationId,
              }) async {
                rpcCalled = true;
                return const AppFailure(
                  AppException(code: 'ERR', message: 'err'),
                );
              },
        );

        final res = await repo.recordCommitteePayment(
          houseId: 'h_a12',
          billingMonths: const <BillingMonth>[BillingMonth(2026, 12)],
          method: CommitteePaymentMethod.transfer,
          bankAccountId: 'ba_bca',
          proofImageBytes: Uint8List.fromList(<int>[1, 2, 3]),
        );

        expect(res.isFailure, isTrue);
        expect(res.errorOrNull!.code, 'STORAGE_QUOTA');
        expect(rpcCalled, isFalse);
        expect(repo.payments, isEmpty);
      },
    );

    test(
      'fetchPaymentsForHouse & reverseCommitteePayment memanggil cloud callback + refresh',
      () async {
        final now = DateTime(2026, 12, 21, 10);
        final repo = _buildCloudCommitteeRepo(nowWib: now);

        var refreshCount = 0;
        repo.attachCloudSync(
          onCloudFetchPaymentsForHouse: (houseId) async =>
              AppSuccess<List<PaymentSubmission>>(<PaymentSubmission>[
                PaymentSubmission(
                  id: 'pay_house_old_1',
                  complexId: 'cx_cloud',
                  houseId: houseId,
                  houseLabel: 'A-12',
                  submittedByUserId: 'u_bendahara',
                  submittedByName: 'Bu Sari Bendahara',
                  months: const <BillingMonth>[BillingMonth(2026, 12)],
                  baseAmountIdr: 150000,
                  uniqueCodeIdr: 0,
                  totalTransferIdr: 150000,
                  bankAccountId: 'ba_bca',
                  submittedAtWib: now,
                  status: PaymentStatus.approved,
                  paymentChannel: PaymentChannel.committeeTransfer,
                  recordedByCommittee: true,
                  receiptNumber: 'TRF-MNL-202612-0005',
                ),
              ]),
          onCloudReverseCommitteePayment: (paymentId, reason, opId) async {
            expect(paymentId, 'pay_house_old_1');
            expect(reason, 'Salah pilih rumah');
            return const AppSuccess((
              pendingApproval: false,
              approvalId: null,
              status: 'reversed',
              reversedAmountIdr: 150000,
            ));
          },
          onCloudRefreshCommitteePayments: () async {
            refreshCount++;
          },
        );

        final fetched = await repo.fetchPaymentsForHouse('h_a12');
        expect(fetched.isSuccess, isTrue);
        expect(fetched.valueOrNull!.length, 1);
        expect(repo.payments.any((p) => p.id == 'pay_house_old_1'), isTrue);

        final reversed = await repo.reverseCommitteePayment(
          paymentId: 'pay_house_old_1',
          reason: 'Salah pilih rumah',
        );
        expect(reversed.isSuccess, isTrue);
        expect(reversed.valueOrNull!.pendingApproval, isFalse);
        expect(reversed.valueOrNull!.payment.status, PaymentStatus.reversed);
        expect(reversed.valueOrNull!.reversedAmountIdr, 150000);
        expect(refreshCount, 1);
      },
    );
  });
}

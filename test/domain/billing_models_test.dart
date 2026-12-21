import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';

void main() {
  group('PaymentChannel (CI-07)', () {
    test('toApi dan fromApi memetakan seluruh nilai saluran dengan aman', () {
      expect(PaymentChannel.residentApp.toApi(), 'resident_app');
      expect(PaymentChannel.committeeTransfer.toApi(), 'committee_transfer');
      expect(PaymentChannel.committeeCash.toApi(), 'committee_cash');

      expect(
        PaymentChannel.fromApi('resident_app'),
        PaymentChannel.residentApp,
      );
      expect(
        PaymentChannel.fromApi('committee_transfer'),
        PaymentChannel.committeeTransfer,
      );
      expect(
        PaymentChannel.fromApi('committee_cash'),
        PaymentChannel.committeeCash,
      );
      expect(
        PaymentChannel.fromApi('  COMMITTEE_TRANSFER  '),
        PaymentChannel.committeeTransfer,
      );
    });

    test(
      'fromApi jatuh ke nilai aman untuk data lama sebelum migrasi 0126',
      () {
        expect(
          PaymentChannel.fromApi(null, isCashPayment: true),
          PaymentChannel.committeeCash,
        );
        expect(
          PaymentChannel.fromApi(null, receiptNumber: 'TUNAI-20261201-ABCD'),
          PaymentChannel.committeeCash,
        );
        expect(
          PaymentChannel.fromApi(null, recordedByCommittee: true),
          PaymentChannel.committeeTransfer,
        );
        expect(
          PaymentChannel.fromApi(null, receiptNumber: 'TRF-MNL-20261201-ABCD'),
          PaymentChannel.committeeTransfer,
        );
        expect(
          PaymentChannel.fromApi('nilai_tidak_dikenal'),
          PaymentChannel.residentApp,
        );
        expect(PaymentChannel.fromApi(null), PaymentChannel.residentApp);
      },
    );
  });

  group('PaymentSubmission metadata pencatatan pengurus (CI-07)', () {
    test('default kompatibel mundur untuk pembayaran dari aplikasi warga', () {
      final now = DateTime(2026, 12, 21, 10);
      final p = PaymentSubmission(
        id: 'p1',
        complexId: 'cx1',
        houseId: 'h1',
        houseLabel: 'A-01',
        submittedByUserId: 'u1',
        submittedByName: 'Pak Budi',
        bankAccountId: 'ba1',
        months: const <BillingMonth>[BillingMonth(2026, 12)],
        baseAmountIdr: 150000,
        uniqueCodeIdr: 12,
        totalTransferIdr: 150012,
        submittedAtWib: now,
      );

      expect(p.paymentChannel, PaymentChannel.residentApp);
      expect(p.recordedByCommittee, isFalse);
      expect(p.isCommitteeRecorded, isFalse);
      expect(p.isCommitteeTransfer, isFalse);
      expect(p.isCommitteeCash, isFalse);
      expect(p.senderName, isNull);
      expect(p.paidAtDateWib, isNull);
      expect(p.receiverLabel, isNull);
      expect(p.notes, isNull);
    });

    test('copyWith mempertahankan & memperbarui field pencatatan pengurus', () {
      final now = DateTime(2026, 12, 21, 10);
      final paidDate = DateTime(2026, 12, 20);
      final p = PaymentSubmission(
        id: 'p2',
        complexId: 'cx1',
        houseId: 'h2',
        houseLabel: 'B-02',
        submittedByUserId: 'u_bendahara',
        submittedByName: 'Bu Bendahara',
        bankAccountId: 'ba_bca',
        months: const <BillingMonth>[
          BillingMonth(2026, 11),
          BillingMonth(2026, 12),
        ],
        baseAmountIdr: 300000,
        uniqueCodeIdr: 0,
        totalTransferIdr: 300000,
        submittedAtWib: now,
        paymentChannel: PaymentChannel.committeeTransfer,
        recordedByCommittee: true,
        senderName: 'Istri Pak Agus',
        paidAtDateWib: paidDate,
        receiverLabel: 'Bu Bendahara',
        note: 'Transfer via WA 2 bulan',
        status: PaymentStatus.approved,
      );

      expect(p.isCommitteeRecorded, isTrue);
      expect(p.isCommitteeTransfer, isTrue);
      expect(p.isCommitteeCash, isFalse);
      expect(p.notes, 'Transfer via WA 2 bulan');

      final reversed = p.copyWith(
        status: PaymentStatus.reversed,
        reversalReason: 'Salah rumah',
      );
      expect(reversed.status, PaymentStatus.reversed);
      expect(reversed.reversalReason, 'Salah rumah');
      expect(reversed.paymentChannel, PaymentChannel.committeeTransfer);
      expect(reversed.recordedByCommittee, isTrue);
      expect(reversed.senderName, 'Istri Pak Agus');
      expect(reversed.paidAtDateWib, paidDate);
      expect(reversed.receiverLabel, 'Bu Bendahara');
      expect(reversed.note, 'Transfer via WA 2 bulan');
    });
  });
}

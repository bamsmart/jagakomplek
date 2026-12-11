// IPL berlaku 12 bulan, bisa diperpanjang, dan kenaikan iuran tidak bisa mundur.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/ui/features/pengurus/dues_rate_dialogs.dart';
import 'package:shared_preferences/shared_preferences.dart';

KomplekRepository _complex() => KomplekRepository.createNewComplex(
  complexName: 'Griya Utsmani',
  founderName: 'Pak Bambang',
  founderBlock: 'A',
  founderNumber: '1',
  clock: () => WibDateTime.wib(2026, 12, 11, 7),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('komplek baru: tagihan terbit 12 bulan, mulai bulan berjalan', () {
    final repo = _complex();
    final house = repo.ownHouse!;
    final months = repo.bills
        .where((b) => b.houseId == house.id)
        .map((b) => b.month)
        .toSet();
    expect(months.length, 12);
    expect(months.contains(const BillingMonth(2026, 12)), isTrue);
    expect(repo.duesIssuedUntil, const BillingMonth(2027, 11));
  });

  test('masa berlaku bisa diperpanjang, tidak bisa dipendekkan', () {
    final repo = _complex();
    expect(
      repo.extendDuesPeriod(const BillingMonth(2027, 6)).errorOrNull?.code,
      'DUES_PERIOD_SHORTER',
    );
    expect(
      repo.extendDuesPeriod(const BillingMonth(2029, 1)).errorOrNull?.code,
      'DUES_PERIOD_TOO_LONG',
    );
    final res = repo.extendDuesPeriod(const BillingMonth(2028, 2));
    expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
    expect(repo.duesIssuedUntil, const BillingMonth(2028, 2));
  });

  test('tarif baru tidak bisa mundur, tagihan belum dibayar ikut berubah', () {
    final repo = _complex();
    final comp = repo.feeComponents.firstWhere((c) => c.isRoutine);
    final old = comp.rateForMonth(const BillingMonth(2026, 12))!;
    expect(
      repo
          .applyRateChangeProposal(
            componentId: comp.id,
            newAmountIdr: old + 25000,
            effectiveMonth: const BillingMonth(2026, 12),
          )
          .errorOrNull
          ?.code,
      'RATE_BACKDATE',
    );
    final res = repo.applyRateChangeProposal(
      componentId: comp.id,
      newAmountIdr: old + 25000,
      effectiveMonth: const BillingMonth(2027, 2),
    );
    expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
    int amountOf(BillingMonth m) => repo.bills
        .firstWhere(
          (b) => b.componentId == comp.id && b.month == m && !b.isRateHikeDiff,
        )
        .amountIdr;
    expect(amountOf(const BillingMonth(2026, 12)), old);
    expect(amountOf(const BillingMonth(2027, 1)), old);
    expect(amountOf(const BillingMonth(2027, 2)), old + 25000);
    expect(amountOf(const BillingMonth(2027, 11)), old + 25000);
  });

  test('pilihan bulan berlaku tarif dimulai bulan depan', () {
    final choices = rateEffectiveMonthChoices(const BillingMonth(2026, 12));
    expect(choices.first, const BillingMonth(2027, 1));
    expect(choices.length, 12);
  });

  test('RPC set_fee_rate dan set_dues_period ada di migrasi 0031', () {
    final sql = File(
      'supabase/migrations/0031_dues_period_and_rate_change.sql',
    ).readAsStringSync();
    expect(sql, contains('FUNCTION set_fee_rate('));
    expect(sql, contains('FUNCTION set_dues_period('));
    expect(sql, contains('RATE_BACKDATE'));
  });

  test('pesan RATE_BACKDATE dari server terbaca jelas', () {
    final err = SupabaseErrorMapper.map(
      Exception(
        'PostgrestException(message: RATE_BACKDATE, code: P0001, '
        'hint: Tarif baru hanya bisa berlaku mulai bulan depan, tidak bisa untuk bulan ini atau bulan lalu.)',
      ),
    );
    expect(err.message, contains('bulan depan'));
  });
}

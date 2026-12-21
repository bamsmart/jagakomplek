import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/engines/legacy_arrears_text_parser.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/legacy_migration_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

House _h(String block, String number, {String? merged}) => House(
  id: 'h_$block-$number',
  complexId: 'c',
  block: block,
  number: number,
  gang: 'G',
  uniqueCode: 1,
  status: HouseStatus.occupied,
  mergedIntoHouseId: merged,
);

BillItem _bill(
  String id,
  BillingMonth m, {
  int amount = 150000,
  int paid = 0,
  BillStatus status = BillStatus.unpaid,
  BillOrigin origin = BillOrigin.routine,
}) => BillItem(
  id: id,
  complexId: 'c',
  houseId: 'h',
  month: m,
  componentId: origin == BillOrigin.routine ? 'comp' : '',
  label: 'IPL',
  amountIdr: amount,
  paidAmountIdr: paid,
  status: status,
  origin: origin,
);

void main() {
  const start = BillingMonth(2027, 1);
  final houses = <House>[
    _h('A', '12'),
    _h('A1', '2'),
    _h('B', '2'),
    _h('C', '1'),
    _h('C', '09'),
    _h('D', '5', merged: 'h_D-6'),
  ];

  group('ML-13: LegacyArrearsTextParser', () {
    test('format grup WA: emoji, bulan singkat, tanpa tahun', () {
      final res = LegacyArrearsTextParser.parse(
        'Rekap IPL Des 2026\nB2 ❌ Agu Sep Okt Des\nC1 ❌ Des',
        houses: houses,
        appStartMonth: start,
      );
      expect(res, hasLength(2));
      expect(res[0].status, LegacyLineStatus.matched);
      expect(res[0].houseId, 'h_B-2');
      expect(res[0].months, const <BillingMonth>[
        BillingMonth(2026, 8),
        BillingMonth(2026, 9),
        BillingMonth(2026, 10),
        BillingMonth(2026, 12),
      ]);
      expect(res[1].houseId, 'h_C-1');
      expect(res[1].months, const <BillingMonth>[BillingMonth(2026, 12)]);
    });

    test('ejaan Agt/Aug/Oct, titik, strip, dan nol di depan nomor', () {
      final res = LegacyArrearsTextParser.parse(
        'C.09 - agt, Oct\nC-9: Aug  nop',
        houses: houses,
        appStartMonth: start,
      );
      expect(res.map((l) => l.houseId), everyElement('h_C-09'));
      expect(res[0].months, const <BillingMonth>[
        BillingMonth(2026, 8),
        BillingMonth(2026, 10),
      ]);
      expect(res[1].months, const <BillingMonth>[
        BillingMonth(2026, 8),
        BillingMonth(2026, 11),
      ]);
    });

    test('A12 tanpa pemisah ambigu (A-12 atau A1-2), A-12 tidak', () {
      final res = LegacyArrearsTextParser.parse(
        'A12 ❌ Nov\nA-12 ❌ Nov',
        houses: houses,
        appStartMonth: start,
      );
      expect(res[0].status, LegacyLineStatus.ambiguous);
      expect(res[0].houseId, isNull);
      expect(res[0].candidateHouseIds.toSet(), <String>{'h_A-12', 'h_A1-2'});
      expect(res[1].status, LegacyLineStatus.matched);
      expect(res[1].houseId, 'h_A-12');
      final picked = res[0].resolvedTo('h_A1-2');
      expect(picked.status, LegacyLineStatus.matched);
    });

    test('rumah tak dikenal tidak pernah dibuat, hanya ditandai', () {
      final res = LegacyArrearsTextParser.parse(
        'Z9 ❌ Okt\nD5 ❌ Okt',
        houses: houses,
        appStartMonth: start,
      );
      expect(
        res.map((l) => l.status),
        everyElement(LegacyLineStatus.unmatched),
      );
    });

    test('baris lunas dan bulan setelah mulai aplikasi tidak dihitung', () {
      final res = LegacyArrearsTextParser.parse(
        'B2 ✅ lunas\nC1 ❌ Des 2026 Jan 2027',
        houses: houses,
        appStartMonth: start,
      );
      expect(res[0].status, LegacyLineStatus.noMonths);
      expect(res[0].months, isEmpty);
      expect(res[1].months, const <BillingMonth>[BillingMonth(2026, 12)]);
      expect(res[1].rejectedMonths, const <BillingMonth>[
        BillingMonth(2027, 1),
      ]);
      expect(res[1].needsReview, isTrue);
    });

    test('rentang bulan & tahun eksplisit, kata typo dilaporkan', () {
      final r = LegacyArrearsTextParser.parseMonthList(
        'Agu-Okt 2025, Novv, 2026-02',
        before: start,
      );
      expect(r.months, const <BillingMonth>[
        BillingMonth(2025, 8),
        BillingMonth(2025, 9),
        BillingMonth(2025, 10),
        BillingMonth(2026, 2),
      ]);
      expect(r.unknown, <String>['Novv']);
      final wrap = LegacyArrearsTextParser.parseMonthList(
        'Nov-Feb',
        before: const BillingMonth(2027, 3),
      );
      expect(wrap.months.first, const BillingMonth(2026, 11));
      expect(wrap.months.last, const BillingMonth(2027, 2));
    });

    test('nama bulan: alias & awalan unik', () {
      expect(LegacyArrearsTextParser.monthOf('Okto'), 10);
      expect(LegacyArrearsTextParser.monthOf('agt.'), 8);
      expect(LegacyArrearsTextParser.monthOf('ju'), isNull);
      expect(LegacyArrearsTextParser.monthOf('Jun'), 6);
    });
  });

  group('ML-13: agregasi lintas tahun & model', () {
    test('BillOrigin api & legacy flags', () {
      expect(BillOrigin.fromApi('legacy_lumpsum'), BillOrigin.legacyLumpsum);
      expect(BillOrigin.fromApi(null), BillOrigin.routine);
      expect(BillOrigin.legacyPrepaid.isLegacy, isTrue);
      expect(BillOrigin.legacyPrepaid.isLegacyDebt, isFalse);
    });

    test('HouseArrearsSummary menghitung tunggakan tahun lalu', () {
      final bills = <BillItem>[
        _bill(
          'a',
          const BillingMonth(2026, 10),
          origin: BillOrigin.legacyArrears,
        ),
        _bill('b', const BillingMonth(2026, 12), paid: 50000),
        _bill(
          'c',
          const BillingMonth(2027, 1),
          paid: 150000,
          status: BillStatus.paid,
        ),
        _bill('d', const BillingMonth(2027, 2)),
        _bill('e', const BillingMonth(2026, 9), status: BillStatus.exempt),
      ];
      final s = HouseArrearsSummary.fromBills(
        bills,
        currentMonth: const BillingMonth(2027, 1),
      );
      // Feb 2027 is not due yet: not counted as arrears.
      expect(s.openMonths, const <BillingMonth>[
        BillingMonth(2026, 10),
        BillingMonth(2026, 12),
      ]);
      expect(s.openIdr, 250000);
      expect(s.priorMonths, hasLength(2));
      expect(s.priorIdr, 250000);
      expect(s.currentMonthOpen, isFalse);
    });

    test('YearlyHouseStatus.aggregate sama dengan aturan server', () {
      const m = BillingMonth(2026, 1);
      expect(
        YearlyHouseStatus.aggregate(const <BillItem>[]),
        YearlyHouseStatus.none,
      );
      expect(
        YearlyHouseStatus.aggregate(<BillItem>[
          _bill('x', m, paid: 10),
        ]),
        YearlyHouseStatus.underpaid,
      );
      expect(
        YearlyHouseStatus.aggregate(<BillItem>[
          _bill(
            'p',
            m,
            paid: 150000,
            status: BillStatus.paid,
            origin: BillOrigin.legacyPrepaid,
          ),
        ]),
        YearlyHouseStatus.paidLegacy,
      );
      expect(
        YearlyHouseStatus.aggregate(<BillItem>[
          _bill('q', m, status: BillStatus.pendingVerification),
          _bill('r', m),
        ]),
        YearlyHouseStatus.pending,
      );
    });

    test('LegacyMigrationSettings membaca configurations server', () {
      final s = LegacyMigrationSettings.fromConfigurations(<String, dynamic>{
        'app_start_month': '2027-01',
        'legacy_setup_locked': true,
        'legacy_dispute_deadline': '2027-01-15',
        'legacy_default_rate_idr': 150000,
      });
      expect(s.appStartMonth, const BillingMonth(2027, 1));
      expect(s.isExplicitStart, isTrue);
      expect(s.isLocked, isTrue);
      expect(s.defaultRateIdr, 150000);
      expect(s.isReviewOpen(DateTime(2027, 1, 10)), isFalse);
      final open = s.copyWith(isLocked: false);
      expect(open.isReviewOpen(DateTime(2027, 1, 15)), isTrue);
      expect(open.isReviewOpen(DateTime(2027, 1, 16)), isFalse);
      expect(s.isPreApp(const BillingMonth(2026, 12)), isTrue);
      final empty = LegacyMigrationSettings.fromConfigurations(
        const <String, dynamic>{},
      );
      expect(empty.appStartMonth, isNull);
      expect(empty.isLocked, isFalse);
    });

    test('LegacyBillInput & LegacySaveResult serialisasi', () {
      const input = LegacyBillInput(
        origin: BillOrigin.legacyLumpsum,
        amountIdr: 900000,
        note: ' sisa 2025 ',
      );
      expect(input.toJson(), <String, dynamic>{
        'kind': 'lumpsum',
        'amount_idr': 900000,
        'note': 'sisa 2025',
      });
      final r = LegacySaveResult.fromJson(<String, dynamic>{
        'houses': 2,
        'inserted': 3,
        'conflicts': <dynamic>[
          <String, dynamic>{
            'house_id': 'h1',
            'month': '2026-10',
            'code': 'DUPLICATE_BILL_MONTH',
          },
        ],
      });
      expect(r.inserted, 3);
      expect(r.conflicts.single.month, const BillingMonth(2026, 10));
      expect(
        LegacyBillDispute.fromJson(const <String, dynamic>{'id': 'x'}),
        isNull,
      );
    });
  });
}

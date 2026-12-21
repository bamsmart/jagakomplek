part of 'komplek_repository.dart';

/// Migrasi komplek yang sudah berjalan & tunggakan lama (ML-11..ML-13).
///
/// Read helpers work in both modes. The `local*` writers are the demo version
/// of the 0127 RPCs: same rules, data stays on the phone. In cloud mode the UI
/// calls the RPC and reloads the snapshot instead.
extension KomplekLegacyMigration on KomplekRepository {
  BillingMonth get currentBillingMonth => BillingMonth.fromWib(nowWib);

  /// Bulan mulai aplikasi. Without a chosen month: the first routine bill
  /// month (bills start when the complex is created), else this month.
  BillingMonth get appStartMonth {
    final explicit = _legacySettings.appStartMonth;
    if (explicit != null) return explicit;
    BillingMonth? first;
    for (final b in _bills) {
      if (b.origin != BillOrigin.routine) continue;
      if (first == null || b.month.isBefore(first)) first = b.month;
    }
    return first ?? currentBillingMonth;
  }

  bool isPreAppMonth(BillingMonth month) => month.isBefore(appStartMonth);

  List<BillItem> billsForHouse(String houseId) => <BillItem>[
    for (final b in _bills)
      if (b.houseId == houseId) b,
  ];

  /// What a house still owes, across every year (`ML-12`).
  HouseArrearsSummary arrearsForHouse(String houseId) =>
      HouseArrearsSummary.fromBills(
        _bills.where((b) => b.houseId == houseId),
        currentMonth: currentBillingMonth,
      );

  /// Something due (this month or earlier, any year) is still owed.
  bool houseHasAnyOpenBill(String houseId) {
    final current = currentBillingMonth;
    return _bills.any(
      (b) => b.houseId == houseId && b.isOpen && !b.month.isAfter(current),
    );
  }

  /// Open bills of earlier months (previous years included), oldest first.
  List<BillItem> priorOpenBillsForHouse(String houseId) {
    final current = currentBillingMonth;
    return <BillItem>[
      for (final b in _bills)
        if (b.houseId == houseId && b.isOpen && b.month.isBefore(current)) b,
    ]..sort((a, b) => a.month.compareTo(b.month));
  }

  /// Years that have at least one bill for the house, plus this year.
  List<int> billingYearsForHouse(String houseId) {
    final years = <int>{currentBillingMonth.year};
    for (final b in _bills) {
      if (b.houseId == houseId) years.add(b.month.year);
    }
    return years.toList()..sort();
  }

  /// Years that have at least one bill in the complex, plus this year.
  List<int> billingYearsForComplex() {
    final years = <int>{currentBillingMonth.year};
    for (final b in _bills) {
      years.add(b.month.year);
    }
    return years.toList()..sort();
  }

  List<BillItem> legacyBillsForHouse(String houseId) => <BillItem>[
    for (final b in _bills)
      if (b.houseId == houseId && b.isLegacy) b,
  ]..sort((a, b) => a.month.compareTo(b.month));

  bool get hasLegacyDebtData => _bills.any((b) => b.origin.isLegacyDebt);

  int get housesWithLegacyArrearsCount => <String>{
    for (final b in _bills)
      if (b.origin.isLegacyDebt && b.isOpen) b.houseId,
  }.length;

  List<LegacyBillDispute> get pendingLegacyDisputes => <LegacyBillDispute>[
    for (final d in _legacyDisputes)
      if (d.isPending) d,
  ]..sort((a, b) => a.createdAtUtc.compareTo(b.createdAtUtc));

  LegacyBillDispute? pendingLegacyDisputeForBill(String billId) {
    for (final d in _legacyDisputes) {
      if (d.billId == billId && d.isPending) return d;
    }
    return null;
  }

  /// Residents may still dispute the initial data today.
  bool get legacyReviewOpen => _legacySettings.isReviewOpen(nowWib);

  /// Read-only yearly matrix for the houses this phone knows (`ML-13`).
  /// Never carries amounts.
  List<YearlyHouseStatusRow> localYearlyStatusMatrix(int year) {
    final start = appStartMonth;
    final byHouseMonth = <String, List<BillItem>>{};
    for (final b in _bills) {
      if (b.month.year != year) continue;
      byHouseMonth
          .putIfAbsent('${b.houseId}|${b.month.month}', () => [])
          .add(b);
    }
    final rows = <YearlyHouseStatusRow>[];
    final houses = _houses.where((h) => h.mergedIntoHouseId == null).toList()
      ..sort((a, b) {
        final c = a.block.compareTo(b.block);
        if (c != 0) return c;
        final na = int.tryParse(a.number);
        final nb = int.tryParse(b.number);
        if (na != null && nb != null) return na.compareTo(nb);
        return a.number.compareTo(b.number);
      });
    for (final h in houses) {
      for (var m = 1; m <= 12; m++) {
        final month = BillingMonth(year, m);
        rows.add(
          YearlyHouseStatusRow(
            houseId: h.id,
            block: h.block,
            number: h.number,
            gang: h.gang,
            month: month,
            status: YearlyHouseStatus.aggregate(
              byHouseMonth['${h.id}|$m'] ?? const <BillItem>[],
            ),
            isPreApp: month.isBefore(start),
          ),
        );
      }
    }
    return rows;
  }

  // ---------------------------------------------------------------------------
  // Demo writers (mirror of 0127).
  // ---------------------------------------------------------------------------

  bool _isOwnHouse(String houseId) => _currentUser.houseIds.contains(houseId);

  AppResult<void> _requireLegacyWriter() {
    final guard = _requireActiveCommitteeWriter();
    if (guard.isFailure) return guard;
    if (!_currentUser.canManageCommitteeFeatures) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya pengurus inti yang dapat mengatur data tunggakan lama.',
      );
    }
    return const AppSuccess<void>(null);
  }

  /// `set_complex_cutoff_month`.
  AppResult<int> localSetCutoffMonth({
    required BillingMonth startMonth,
    int? defaultLegacyRateIdr,
    DateTime? disputeDeadline,
  }) {
    final guard = _requireLegacyWriter();
    if (guard.isFailure) return AppFailure<int>(guard.errorOrNull!);
    if (_legacySettings.isLocked) {
      return KomplekRepository._fail(
        'LEGACY_LOCKED',
        'Data awal sudah dikunci. Bulan mulai aplikasi tidak dapat diubah.',
      );
    }
    final current = currentBillingMonth;
    if (startMonth.isBefore(current.addMonths(-36)) ||
        startMonth.isAfter(current.addMonths(12))) {
      return KomplekRepository._fail(
        'INVALID_MONTH',
        'Bulan mulai aplikasi harus dalam 3 tahun ke belakang sampai 1 tahun ke depan.',
      );
    }
    if (defaultLegacyRateIdr != null &&
        (defaultLegacyRateIdr <= 0 || defaultLegacyRateIdr > 50000000)) {
      return KomplekRepository._fail(
        'INVALID_LEGACY_AMOUNT',
        'Nominal tunggakan harus lebih dari Rp0 dan dalam batas wajar.',
      );
    }
    if (disputeDeadline != null) {
      final today = DateTime(nowWib.year, nowWib.month, nowWib.day);
      final d = DateTime(
        disputeDeadline.year,
        disputeDeadline.month,
        disputeDeadline.day,
      );
      if (d.isBefore(today)) {
        return KomplekRepository._fail(
          'INVALID_DEADLINE',
          'Batas masa review warga tidak boleh di masa lalu.',
        );
      }
    }
    final conflict = _bills.any(
      (b) =>
          (b.origin.isLegacyDebt && !b.month.isBefore(startMonth)) ||
          (b.origin == BillOrigin.legacyPrepaid &&
              b.month.isBefore(startMonth)),
    );
    if (conflict) {
      return KomplekRepository._fail(
        'CUTOFF_CONFLICT',
        'Sudah ada tunggakan lama atau bayar di muka yang bertabrakan dengan bulan mulai ini. Ubah datanya dulu.',
      );
    }
    final touched = _bills.any(
      (b) =>
          b.origin == BillOrigin.routine &&
          b.month.isBefore(startMonth) &&
          (b.status != BillStatus.unpaid || b.paidAmountIdr > 0),
    );
    if (touched) {
      return KomplekRepository._fail(
        'CUTOFF_LOCKED',
        'Bulan mulai aplikasi tidak dapat dimundurkan karena sudah ada pembayaran sebelum bulan tersebut.',
      );
    }
    final old = appStartMonth;
    final before = _bills.length;
    _bills.removeWhere(
      (b) =>
          b.origin == BillOrigin.routine &&
          b.month.isBefore(startMonth) &&
          b.status == BillStatus.unpaid &&
          b.paidAmountIdr == 0,
    );
    final removed = before - _bills.length;
    // Mirror of 0127: moving the start earlier bills the months in between
    // (up to this month) through the app, so issue their routine bills.
    var issued = 0;
    if (startMonth.isBefore(old)) {
      for (
        var m = startMonth;
        m.isBefore(old) && !m.isAfter(current);
        m = m.addMonths(1)
      ) {
        final n = _bills.length;
        _bills = billingEngine.generateBillsForMonth(
          houses: _houses,
          components: _feeComponents,
          month: m,
          existingBills: _bills,
        );
        issued += _bills.length - n;
      }
    }
    _legacySettings = LegacyMigrationSettings(
      appStartMonth: startMonth,
      isExplicitStart: true,
      defaultRateIdr: defaultLegacyRateIdr ?? _legacySettings.defaultRateIdr,
      disputeDeadline: disputeDeadline,
      noneConfirmed: _legacySettings.noneConfirmed,
    );
    _appendAudit(
      module: 'billing',
      action: 'Atur bulan mulai aplikasi ${startMonth.label}',
      oldValue: old.label,
      newValue:
          '${startMonth.label} ($removed tagihan rutin dihapus, $issued diterbitkan)',
    );
    _notify();
    return AppSuccess<int>(removed);
  }

  /// `confirm_no_legacy_arrears`.
  AppResult<void> localConfirmNoLegacyArrears() {
    final guard = _requireLegacyWriter();
    if (guard.isFailure) return guard;
    if (hasLegacyDebtData) {
      return KomplekRepository._fail(
        'LEGACY_DATA_EXISTS',
        'Masih ada tunggakan lama yang tercatat. Hapus dulu kalau memang tidak ada tunggakan.',
      );
    }
    _legacySettings = _legacySettings.copyWith(noneConfirmed: true);
    _appendAudit(
      module: 'billing',
      action: 'Konfirmasi tidak ada tunggakan lama',
      oldValue: '-',
      newValue: 'Tidak ada tunggakan lama',
    );
    _notify();
    return const AppSuccess<void>(null);
  }

  static String _labelFor(BillOrigin origin) => switch (origin) {
    BillOrigin.legacyArrears => 'IPL pra-aplikasi',
    BillOrigin.legacyLumpsum => 'Tunggakan lama sebelum aplikasi',
    _ => 'Lunas pra-aplikasi',
  };

  /// `upsert_house_legacy_bills` (strict: the first problem stops the save).
  AppResult<LegacySaveResult> localSaveHouseLegacy({
    required String houseId,
    required List<LegacyBillInput> items,
    bool replace = false,
  }) {
    final guard = _requireLegacyWriter();
    if (guard.isFailure) {
      return AppFailure<LegacySaveResult>(guard.errorOrNull!);
    }
    final house = _houses.where((h) => h.id == houseId).firstOrNull;
    if (house == null) {
      return KomplekRepository._fail(
        'HOUSE_NOT_FOUND',
        'Rumah tidak ditemukan.',
      );
    }
    if (house.mergedIntoHouseId != null) {
      return KomplekRepository._fail(
        'HOUSE_MERGED',
        'Rumah ini sudah digabungkan ke rumah lain.',
      );
    }
    return _saveHouseLegacyCore(
      house: house,
      items: items,
      replace: replace,
      strict: true,
    );
  }

  AppResult<LegacySaveResult> _saveHouseLegacyCore({
    required House house,
    required List<LegacyBillInput> items,
    required bool replace,
    required bool strict,
  }) {
    if (items.length > 120) {
      return KomplekRepository._fail(
        'TOO_MANY_MONTHS',
        'Maksimal 120 baris data lama per rumah.',
      );
    }
    final start = appStartMonth;
    final own = _isOwnHouse(house.id);
    final snapshot = List<BillItem>.from(_bills);
    var inserted = 0, updated = 0, skipped = 0, deleted = 0;
    final conflicts = <LegacyConflict>[];
    final keep = <String>{};

    AppResult<LegacySaveResult> rollback(String code, String message) {
      _bills
        ..clear()
        ..addAll(snapshot);
      return AppFailure<LegacySaveResult>(
        AppException(code: code, message: message),
      );
    }

    for (final item in items) {
      final origin = item.origin;
      final month = origin == BillOrigin.legacyLumpsum && item.month == null
          ? start.addMonths(-1)
          : item.month;
      if (month == null) {
        return rollback('INVALID_MONTH', 'Pilih bulan untuk setiap baris.');
      }
      if (item.amountIdr <= 0 || item.amountIdr > 50000000) {
        return rollback(
          'INVALID_LEGACY_AMOUNT',
          'Nominal tunggakan harus lebih dari Rp0 dan dalam batas wajar.',
        );
      }
      final paid = origin == BillOrigin.legacyPrepaid
          ? item.amountIdr
          : item.paidAmountIdr;
      if (origin != BillOrigin.legacyPrepaid &&
          (paid < 0 || paid >= item.amountIdr)) {
        return rollback(
          'INVALID_LEGACY_AMOUNT',
          'Bagian yang sudah dibayar harus lebih kecil dari nominal tagihan.',
        );
      }
      String? err;
      if (origin.isLegacyDebt) {
        if (!month.isBefore(start)) {
          return rollback(
            'LEGACY_MONTH_NOT_PAST',
            'Tunggakan lama hanya untuk bulan sebelum aplikasi mulai dipakai.',
          );
        }
        if (month.isBefore(start.addMonths(-60))) {
          return rollback(
            'INVALID_MONTH',
            'Tunggakan lama paling jauh 5 tahun sebelum bulan mulai aplikasi.',
          );
        }
      } else {
        if (month.isBefore(start)) {
          return rollback(
            'PREPAID_MONTH_PAST',
            'Bulan sebelum aplikasi mulai dipakai cukup tidak dimasukkan sebagai tunggakan.',
          );
        }
        if (!month.isBefore(start.addMonths(24))) {
          return rollback(
            'INVALID_MONTH',
            'Bayar di muka paling jauh 24 bulan setelah bulan mulai aplikasi.',
          );
        }
        if (own) err = 'SELF_HOUSE';
      }
      final note = item.note?.trim();
      final idx = _bills.indexWhere(
        (b) => b.houseId == house.id && b.month == month && b.origin == origin,
      );
      if (err == null && idx != -1) {
        final existing = _bills[idx];
        keep.add(existing.id);
        if (existing.status != BillStatus.unpaid || !replace) {
          skipped++;
          continue;
        }
        if (own &&
            (item.amountIdr - paid) <
                (existing.amountIdr - existing.paidAmountIdr)) {
          err = 'SELF_HOUSE';
        } else {
          _bills[idx] = existing.copyWith(
            amountIdr: item.amountIdr,
            paidAmountIdr: paid,
            legacyNote: note == null || note.isEmpty ? null : note,
          );
          updated++;
          continue;
        }
      }
      if (err == null &&
          origin == BillOrigin.legacyArrears &&
          _bills.any(
            (b) =>
                b.houseId == house.id &&
                b.month == month &&
                b.origin == BillOrigin.routine &&
                b.componentId.isNotEmpty,
          )) {
        err = 'DUPLICATE_BILL_MONTH';
      }
      if (err == null && origin == BillOrigin.legacyPrepaid) {
        final routine = _bills.where(
          (b) =>
              b.houseId == house.id &&
              b.month == month &&
              b.origin == BillOrigin.routine,
        );
        if (routine.any(
          (b) => b.status != BillStatus.unpaid || b.paidAmountIdr > 0,
        )) {
          err = 'DUPLICATE_BILL_MONTH';
        } else {
          _bills.removeWhere(
            (b) =>
                b.houseId == house.id &&
                b.month == month &&
                b.origin == BillOrigin.routine &&
                !b.isRateHikeDiff,
          );
        }
      }
      if (err != null) {
        if (strict) {
          return err == 'SELF_HOUSE'
              ? rollback(
                  'SELF_HOUSE',
                  'Perubahan tunggakan untuk rumah Anda sendiri harus diproses pengurus lain.',
                )
              : rollback(
                  'DUPLICATE_BILL_MONTH',
                  'Rumah ini sudah memiliki tagihan untuk ${month.label}.',
                );
        }
        conflicts.add(
          LegacyConflict(code: err, houseId: house.id, month: month),
        );
        skipped++;
        continue;
      }
      final bill = BillItem(
        id: 'bill_legacy_${house.id}_${month.isoMonth}_${origin.apiValue}',
        complexId: _config.complexId,
        houseId: house.id,
        month: month,
        componentId: '',
        label: _labelFor(origin),
        amountIdr: item.amountIdr,
        paidAmountIdr: paid,
        status: origin == BillOrigin.legacyPrepaid
            ? BillStatus.paid
            : BillStatus.unpaid,
        origin: origin,
        legacyNote: note == null || note.isEmpty ? null : note,
        createdBy: _currentUser.id,
      );
      _bills.add(bill);
      keep.add(bill.id);
      inserted++;
    }

    if (replace) {
      bool removable(BillItem b) =>
          b.houseId == house.id &&
          !keep.contains(b.id) &&
          ((b.origin.isLegacyDebt && b.status == BillStatus.unpaid) ||
              (b.origin == BillOrigin.legacyPrepaid &&
                  b.status == BillStatus.paid)) &&
          pendingLegacyDisputeForBill(b.id) == null;
      final ownDebtRemoved = _bills.any(
        (b) => removable(b) && b.origin.isLegacyDebt,
      );
      if (own && ownDebtRemoved) {
        if (strict) {
          return rollback(
            'SELF_HOUSE',
            'Perubahan tunggakan untuk rumah Anda sendiri harus diproses pengurus lain.',
          );
        }
        conflicts.add(LegacyConflict(code: 'SELF_HOUSE', houseId: house.id));
      } else {
        final prepaidGone = <BillingMonth>[
          for (final b in _bills)
            if (removable(b) && b.origin == BillOrigin.legacyPrepaid) b.month,
        ];
        final before = _bills.length;
        _bills.removeWhere(removable);
        deleted = before - _bills.length;
        for (final m in prepaidGone) {
          _reissueRoutineMonth(house.id, m);
        }
      }
    }

    _appendAudit(
      module: 'billing',
      action: 'Simpan data tunggakan lama Rumah ${house.displayLabel}',
      oldValue: '-',
      newValue:
          '$inserted baru, $updated diperbarui, $skipped dilewati, $deleted dihapus',
    );
    _notify();
    return AppSuccess<LegacySaveResult>(
      LegacySaveResult(
        houses: 1,
        inserted: inserted,
        updated: updated,
        skipped: skipped,
        deleted: deleted,
        conflicts: conflicts,
      ),
    );
  }

  /// `batch_save_legacy_arrears`: problems are reported, not fatal.
  AppResult<LegacySaveResult> localBatchSaveLegacy({
    required List<LegacyHouseEntry> entries,
    bool replaceExisting = false,
  }) {
    final guard = _requireLegacyWriter();
    if (guard.isFailure) {
      return AppFailure<LegacySaveResult>(guard.errorOrNull!);
    }
    if (entries.isEmpty) {
      return KomplekRepository._fail(
        'EMPTY_IMPORT',
        'Belum ada baris tunggakan yang bisa disimpan.',
      );
    }
    if (entries.length > 1000) {
      return KomplekRepository._fail(
        'IMPORT_TOO_LARGE',
        'Terlalu banyak baris sekali simpan. Pecah menjadi beberapa bagian.',
      );
    }
    var houses = 0, created = 0, inserted = 0, updated = 0;
    var skipped = 0, deleted = 0;
    final conflicts = <LegacyConflict>[];
    for (final e in entries) {
      House? house;
      if (e.houseId != null) {
        house = _houses.where((h) => h.id == e.houseId).firstOrNull;
      } else {
        final address = KomplekOnboarding.normalizeAddress(
          e.block ?? '',
          e.number ?? '',
        );
        if (address == null) {
          conflicts.add(const LegacyConflict(code: 'INVALID_ROW'));
          continue;
        }
        house = findHouseByAddress(address.block, address.number);
        if (house == null) {
          final status = switch (e.status) {
            'vacant' => HouseStatus.vacant,
            'rented' => HouseStatus.rented,
            _ => HouseStatus.occupied,
          };
          _addHouse(
            id: KomplekOnboarding.houseIdFor(address.block, address.number),
            block: address.block,
            number: address.number,
            gang: (e.gang ?? '').trim().isEmpty ? 'Gang Utama' : e.gang!.trim(),
            status: status,
          );
          house = findHouseByAddress(address.block, address.number);
          created++;
        }
      }
      if (house == null) {
        conflicts.add(
          LegacyConflict(code: 'HOUSE_NOT_FOUND', houseId: e.houseId),
        );
        continue;
      }
      if (house.mergedIntoHouseId != null) {
        conflicts.add(LegacyConflict(code: 'HOUSE_MERGED', houseId: house.id));
        continue;
      }
      final res = _saveHouseLegacyCore(
        house: house,
        items: e.items,
        replace: replaceExisting,
        strict: false,
      );
      switch (res) {
        case AppSuccess(:final value):
          houses++;
          inserted += value.inserted;
          updated += value.updated;
          skipped += value.skipped;
          deleted += value.deleted;
          conflicts.addAll(value.conflicts);
        case AppFailure(:final error):
          return AppFailure<LegacySaveResult>(error);
      }
    }
    return AppSuccess<LegacySaveResult>(
      LegacySaveResult(
        houses: houses,
        housesCreated: created,
        inserted: inserted,
        updated: updated,
        skipped: skipped,
        deleted: deleted,
        conflicts: conflicts,
      ),
    );
  }

  /// `exempt_or_adjust_legacy_bill`. The demo applies a locked correction
  /// right away (there is no second phone to approve it).
  AppResult<LegacyAdjustOutcome> localAdjustLegacyBill({
    required String billId,
    required LegacyAdjustAction action,
    int? newAmountIdr,
    required String reason,
  }) {
    final guard = _requireLegacyWriter();
    if (guard.isFailure) {
      return AppFailure<LegacyAdjustOutcome>(guard.errorOrNull!);
    }
    final cleanReason = reason.trim();
    if (cleanReason.length < 3) {
      return KomplekRepository._fail(
        'REASON_REQUIRED',
        'Tulis alasan koreksi minimal 3 huruf.',
      );
    }
    final idx = _bills.indexWhere((b) => b.id == billId);
    if (idx == -1 || !_bills[idx].isLegacy) {
      return KomplekRepository._fail(
        'NOT_LEGACY_BILL',
        'Tagihan ini bukan data tunggakan lama.',
      );
    }
    final bill = _bills[idx];
    final prepaid = bill.origin == BillOrigin.legacyPrepaid;
    if (prepaid && action != LegacyAdjustAction.delete) {
      return KomplekRepository._fail(
        'INVALID_ACTION',
        'Catatan lunas di muka hanya bisa dihapus.',
      );
    }
    if (!prepaid && bill.status != BillStatus.unpaid) {
      return KomplekRepository._fail(
        'BILL_NOT_UNPAID',
        'Tagihan ini sudah dilunasi atau sedang diproses sehingga tidak bisa dikoreksi.',
      );
    }
    final reduces =
        !prepaid &&
        (action != LegacyAdjustAction.adjust ||
            (newAmountIdr ?? 0) < bill.amountIdr);
    if (reduces && _isOwnHouse(bill.houseId)) {
      return KomplekRepository._fail(
        'SELF_HOUSE',
        'Perubahan tunggakan untuk rumah Anda sendiri harus diproses pengurus lain.',
      );
    }
    String appendNote(String prefix) {
      final parts = <String>[
        if (bill.legacyNote != null && bill.legacyNote!.isNotEmpty)
          bill.legacyNote!,
        '$prefix: $cleanReason',
      ];
      final joined = parts.join(' · ');
      return joined.length > 500 ? joined.substring(0, 500) : joined;
    }

    switch (action) {
      case LegacyAdjustAction.exempt:
        _bills[idx] = bill.copyWith(
          status: BillStatus.exempt,
          legacyNote: appendNote('Dibebaskan'),
        );
      case LegacyAdjustAction.adjust:
        final amount = newAmountIdr;
        if (amount == null ||
            amount <= bill.paidAmountIdr ||
            amount > 50000000) {
          return KomplekRepository._fail(
            'INVALID_LEGACY_AMOUNT',
            'Nominal baru harus lebih besar dari bagian yang sudah dibayar dan dalam batas wajar.',
          );
        }
        _bills[idx] = bill.copyWith(
          amountIdr: amount,
          legacyNote: appendNote('Koreksi'),
        );
      case LegacyAdjustAction.delete:
        if (pendingLegacyDisputeForBill(bill.id) != null) {
          return KomplekRepository._fail(
            'PENDING_LEGACY_DISPUTES',
            'Masih ada sanggahan warga untuk bulan ini. Putuskan sanggahannya dulu.',
          );
        }
        _legacyDisputes.removeWhere((d) => d.billId == bill.id);
        _bills.removeAt(idx);
        if (prepaid) _reissueRoutineMonth(bill.houseId, bill.month);
    }
    final house = _houses.where((h) => h.id == bill.houseId).firstOrNull;
    _appendAudit(
      module: 'billing',
      action:
          'Koreksi tunggakan lama Rumah ${house?.displayLabel ?? '-'} ${bill.month.label}',
      oldValue: '${bill.status.name} ${bill.amountIdr}',
      newValue: '${action.apiValue} ${newAmountIdr ?? ''} · $cleanReason',
    );
    _notify();
    return const AppSuccess<LegacyAdjustOutcome>(
      LegacyAdjustOutcome(applied: true),
    );
  }

  /// Mirror of `app.legacy_reissue_routine_month`: a removed prepaid month
  /// is billed by the app again once it is inside the issued period.
  void _reissueRoutineMonth(String houseId, BillingMonth month) {
    final house = _houses.where((h) => h.id == houseId).firstOrNull;
    if (house == null) return;
    final inPeriod =
        !month.isAfter(currentBillingMonth) ||
        _bills.any(
          (b) =>
              b.houseId == houseId &&
              b.origin == BillOrigin.routine &&
              b.month.isAfter(month),
        );
    if (!inPeriod) return;
    _bills = billingEngine.generateBillsForMonth(
      houses: <House>[house],
      components: _feeComponents,
      month: month,
      existingBills: _bills,
    );
  }

  /// `submit_legacy_dispute` (resident of the house).
  AppResult<String> localSubmitLegacyDispute({
    required String billId,
    required String reason,
  }) {
    final bill = _bills.where((b) => b.id == billId).firstOrNull;
    if (bill == null || !bill.origin.isLegacyDebt) {
      return KomplekRepository._fail(
        'NOT_LEGACY_BILL',
        'Hanya tunggakan lama (sebelum aplikasi) yang bisa disanggah.',
      );
    }
    if (!_isOwnHouse(bill.houseId)) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya penghuni rumah ini yang dapat menyanggah.',
      );
    }
    if (!legacyReviewOpen) {
      return KomplekRepository._fail(
        'DISPUTE_WINDOW_CLOSED',
        'Masa sanggah data awal sudah lewat. Hubungi pengurus langsung.',
      );
    }
    if (bill.status != BillStatus.unpaid) {
      return KomplekRepository._fail(
        'BILL_NOT_UNPAID',
        'Tagihan ini sudah dibayar atau sedang dicek. Muat ulang data.',
      );
    }
    if (pendingLegacyDisputeForBill(billId) != null) {
      return KomplekRepository._fail(
        'DISPUTE_ALREADY_PENDING',
        'Sanggahan untuk bulan ini sudah dikirim. Tunggu jawaban pengurus.',
      );
    }
    final clean = reason.trim();
    if (clean.length < 5) {
      return KomplekRepository._fail(
        'REASON_REQUIRED',
        'Tulis alasan sanggahan minimal 5 huruf.',
      );
    }
    final id = 'legacy_dispute_${DateTime.now().microsecondsSinceEpoch}';
    _legacyDisputes.add(
      LegacyBillDispute(
        id: id,
        complexId: _config.complexId,
        houseId: bill.houseId,
        billId: bill.id,
        submittedBy: _currentUser.id,
        reason: clean.length > 500 ? clean.substring(0, 500) : clean,
        createdAtUtc: DateTime.now().toUtc(),
      ),
    );
    _notify();
    return AppSuccess<String>(id);
  }

  /// `decide_legacy_dispute`: approve → the month becomes "Lunas
  /// pra-aplikasi" (exempt, no cash book entry).
  AppResult<void> localDecideLegacyDispute({
    required String disputeId,
    required bool approve,
    String? note,
  }) {
    final guard = _requireLegacyWriter();
    if (guard.isFailure) return guard;
    final idx = _legacyDisputes.indexWhere((d) => d.id == disputeId);
    if (idx == -1 || !_legacyDisputes[idx].isPending) {
      return KomplekRepository._fail(
        'REQUEST_NOT_FOUND',
        'Permintaan ini sudah diproses. Muat ulang halaman.',
      );
    }
    final dispute = _legacyDisputes[idx];
    if (_isOwnHouse(dispute.houseId)) {
      return KomplekRepository._fail(
        'SELF_HOUSE',
        'Ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.',
      );
    }
    final billIdx = _bills.indexWhere((b) => b.id == dispute.billId);
    if (approve) {
      if (billIdx == -1 || _bills[billIdx].status != BillStatus.unpaid) {
        return KomplekRepository._fail(
          'BILL_ALREADY_PROCESSED',
          'Tagihan ini sudah diproses pengurus lain. Muat ulang data.',
        );
      }
      final bill = _bills[billIdx];
      _bills[billIdx] = bill.copyWith(
        status: BillStatus.exempt,
        legacyNote: 'Lunas pra-aplikasi (sanggahan disetujui)',
      );
    }
    final cleanNote = note?.trim();
    _legacyDisputes[idx] = dispute.copyWith(
      status: approve
          ? LegacyDisputeStatus.approved
          : LegacyDisputeStatus.rejected,
      decidedBy: _currentUser.id,
      decidedAtUtc: DateTime.now().toUtc(),
      decisionNote: cleanNote == null || cleanNote.isEmpty ? null : cleanNote,
    );
    _appendAudit(
      module: 'billing',
      action: approve
          ? 'Setujui sanggahan tunggakan lama'
          : 'Tolak sanggahan tunggakan lama',
      oldValue: 'Menunggu',
      newValue: cleanNote ?? (approve ? 'Disetujui' : 'Ditolak'),
    );
    _notify();
    return const AppSuccess<void>(null);
  }
}

import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/legacy_migration_models.dart';

/// What the migration & old-arrears screens need (ML-14..ML-23). The live
/// version calls the 0127 RPCs and reloads the snapshot; the demo version runs
/// the same rules on the phone.
abstract interface class LegacyMigrationBackend {
  Future<AppResult<void>> setCutoffMonth({
    required BillingMonth startMonth,
    int? defaultLegacyRateIdr,
    DateTime? disputeDeadline,
  });

  Future<AppResult<void>> confirmNoLegacyArrears();

  Future<AppResult<LegacySaveResult>> saveHouse({
    required String houseId,
    required List<LegacyBillInput> items,
    bool replace = false,
  });

  Future<AppResult<LegacySaveResult>> saveBatch({
    required List<LegacyHouseEntry> entries,
    bool replaceExisting = false,
  });

  Future<AppResult<LegacyAdjustOutcome>> adjustBill({
    required String billId,
    required LegacyAdjustAction action,
    int? newAmountIdr,
    required String reason,
  });

  Future<AppResult<void>> submitDispute({
    required String billId,
    required String reason,
  });

  Future<AppResult<void>> decideDispute({
    required String disputeId,
    required bool approve,
    String? note,
  });

  /// Read-only status of every house for [year], without amounts.
  Future<AppResult<List<YearlyHouseStatusRow>>> yearlyMatrix(int year);
}

class LiveLegacyMigrationBackend implements LegacyMigrationBackend {
  LiveLegacyMigrationBackend({
    required SupabaseRpcGateway gateway,
    required Future<void> Function() reload,
    String Function()? newOperationId,
  }) : _gateway = gateway,
       _reload = reload,
       _newOperationId = newOperationId;

  final SupabaseRpcGateway _gateway;
  final Future<void> Function() _reload;
  final String Function()? _newOperationId;

  Future<AppResult<T>> _after<T>(Future<AppResult<T>> call) async {
    final res = await call;
    if (res.isSuccess) await _reload();
    return res;
  }

  @override
  Future<AppResult<void>> setCutoffMonth({
    required BillingMonth startMonth,
    int? defaultLegacyRateIdr,
    DateTime? disputeDeadline,
  }) async {
    final res = await _after(
      _gateway.setComplexCutoffMonth(
        startMonth: startMonth,
        defaultLegacyRateIdr: defaultLegacyRateIdr,
        disputeDeadline: disputeDeadline,
      ),
    );
    return switch (res) {
      AppSuccess() => const AppSuccess<void>(null),
      AppFailure(:final error) => AppFailure<void>(error),
    };
  }

  @override
  Future<AppResult<void>> confirmNoLegacyArrears() =>
      _after(_gateway.confirmNoLegacyArrears());

  @override
  Future<AppResult<LegacySaveResult>> saveHouse({
    required String houseId,
    required List<LegacyBillInput> items,
    bool replace = false,
  }) => _after(
    _gateway.upsertHouseLegacyBills(
      houseId: houseId,
      items: items,
      replace: replace,
      clientOperationId: _newOperationId?.call(),
    ),
  );

  @override
  Future<AppResult<LegacySaveResult>> saveBatch({
    required List<LegacyHouseEntry> entries,
    bool replaceExisting = false,
  }) => _after(
    _gateway.batchSaveLegacyArrears(
      entries: entries,
      replaceExisting: replaceExisting,
      clientOperationId: _newOperationId?.call(),
    ),
  );

  @override
  Future<AppResult<LegacyAdjustOutcome>> adjustBill({
    required String billId,
    required LegacyAdjustAction action,
    int? newAmountIdr,
    required String reason,
  }) => _after(
    _gateway.exemptOrAdjustLegacyBill(
      billId: billId,
      action: action,
      newAmountIdr: newAmountIdr,
      reason: reason,
      clientOperationId: _newOperationId?.call(),
    ),
  );

  @override
  Future<AppResult<void>> submitDispute({
    required String billId,
    required String reason,
  }) async {
    final res = await _after(
      _gateway.submitLegacyDispute(billId: billId, reason: reason),
    );
    return switch (res) {
      AppSuccess() => const AppSuccess<void>(null),
      AppFailure(:final error) => AppFailure<void>(error),
    };
  }

  @override
  Future<AppResult<void>> decideDispute({
    required String disputeId,
    required bool approve,
    String? note,
  }) => _after(
    _gateway.decideLegacyDispute(
      disputeId: disputeId,
      approve: approve,
      note: note,
    ),
  );

  @override
  Future<AppResult<List<YearlyHouseStatusRow>>> yearlyMatrix(int year) =>
      _gateway.fetchYearlyHouseStatusMatrix(year);
}

class DemoLegacyMigrationBackend implements LegacyMigrationBackend {
  DemoLegacyMigrationBackend(this._repository);

  final KomplekRepository _repository;

  @override
  Future<AppResult<void>> setCutoffMonth({
    required BillingMonth startMonth,
    int? defaultLegacyRateIdr,
    DateTime? disputeDeadline,
  }) async {
    final res = _repository.localSetCutoffMonth(
      startMonth: startMonth,
      defaultLegacyRateIdr: defaultLegacyRateIdr,
      disputeDeadline: disputeDeadline,
    );
    return switch (res) {
      AppSuccess() => const AppSuccess<void>(null),
      AppFailure(:final error) => AppFailure<void>(error),
    };
  }

  @override
  Future<AppResult<void>> confirmNoLegacyArrears() async =>
      _repository.localConfirmNoLegacyArrears();

  @override
  Future<AppResult<LegacySaveResult>> saveHouse({
    required String houseId,
    required List<LegacyBillInput> items,
    bool replace = false,
  }) async => _repository.localSaveHouseLegacy(
    houseId: houseId,
    items: items,
    replace: replace,
  );

  @override
  Future<AppResult<LegacySaveResult>> saveBatch({
    required List<LegacyHouseEntry> entries,
    bool replaceExisting = false,
  }) async => _repository.localBatchSaveLegacy(
    entries: entries,
    replaceExisting: replaceExisting,
  );

  @override
  Future<AppResult<LegacyAdjustOutcome>> adjustBill({
    required String billId,
    required LegacyAdjustAction action,
    int? newAmountIdr,
    required String reason,
  }) async => _repository.localAdjustLegacyBill(
    billId: billId,
    action: action,
    newAmountIdr: newAmountIdr,
    reason: reason,
  );

  @override
  Future<AppResult<void>> submitDispute({
    required String billId,
    required String reason,
  }) async {
    final res = _repository.localSubmitLegacyDispute(
      billId: billId,
      reason: reason,
    );
    return switch (res) {
      AppSuccess() => const AppSuccess<void>(null),
      AppFailure(:final error) => AppFailure<void>(error),
    };
  }

  @override
  Future<AppResult<void>> decideDispute({
    required String disputeId,
    required bool approve,
    String? note,
  }) async => _repository.localDecideLegacyDispute(
    disputeId: disputeId,
    approve: approve,
    note: note,
  );

  @override
  Future<AppResult<List<YearlyHouseStatusRow>>> yearlyMatrix(int year) async =>
      AppSuccess<List<YearlyHouseStatusRow>>(
        _repository.localYearlyStatusMatrix(year),
      );
}

/// Production without a server connection: every write is refused with
/// [message] instead of being kept on this phone only, where it would be
/// gone on the next start.
class ServerNotReadyLegacyMigrationBackend implements LegacyMigrationBackend {
  const ServerNotReadyLegacyMigrationBackend(this.message);

  final String message;

  AppFailure<T> _fail<T>() =>
      AppFailure<T>(AppException(code: 'SERVER_NOT_READY', message: message));

  @override
  Future<AppResult<void>> setCutoffMonth({
    required BillingMonth startMonth,
    int? defaultLegacyRateIdr,
    DateTime? disputeDeadline,
  }) async => _fail();

  @override
  Future<AppResult<void>> confirmNoLegacyArrears() async => _fail();

  @override
  Future<AppResult<LegacySaveResult>> saveHouse({
    required String houseId,
    required List<LegacyBillInput> items,
    bool replace = false,
  }) async => _fail();

  @override
  Future<AppResult<LegacySaveResult>> saveBatch({
    required List<LegacyHouseEntry> entries,
    bool replaceExisting = false,
  }) async => _fail();

  @override
  Future<AppResult<LegacyAdjustOutcome>> adjustBill({
    required String billId,
    required LegacyAdjustAction action,
    int? newAmountIdr,
    required String reason,
  }) async => _fail();

  @override
  Future<AppResult<void>> submitDispute({
    required String billId,
    required String reason,
  }) async => _fail();

  @override
  Future<AppResult<void>> decideDispute({
    required String disputeId,
    required bool approve,
    String? note,
  }) async => _fail();

  @override
  Future<AppResult<List<YearlyHouseStatusRow>>> yearlyMatrix(int year) async =>
      _fail();
}

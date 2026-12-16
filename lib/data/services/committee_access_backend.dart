import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/committee_access.dart';

/// What the "Akses pengurus" card (F-11) needs from the backend. The live
/// version talks to Supabase; the demo version stays on the phone.
abstract interface class CommitteeAccessBackend {
  /// False in demo mode: stopping or resigning a pengurus needs the server.
  bool get supportsRemoval;

  Future<AppResult<List<CommitteeAccessMember>>> listMembers();
  Future<AppResult<List<CommitteeRemovalRequest>>> listRemovalRequests();
  Future<AppResult<bool>> setAuditorCanManage(bool enabled);
  Future<AppResult<void>> requestRemoval({
    required String targetUserId,
    required String reason,
  });
  Future<AppResult<void>> approveRemoval(String requestId);

  /// [reason] is required when the ketua cancels their own removal during
  /// the 48-hour waiting period.
  Future<AppResult<void>> cancelRemoval(String requestId, {String? reason});
  Future<AppResult<void>> resign({String? reason});
}

/// Supabase-backed version. After a change it updates the local config right
/// away and asks [onChanged] to reload data from the server.
class LiveCommitteeAccessBackend implements CommitteeAccessBackend {
  LiveCommitteeAccessBackend({
    required SupabaseRpcGateway gateway,
    required KomplekRepository repository,
    void Function()? onChanged,
  }) : _gateway = gateway,
       _repository = repository,
       _onChanged = onChanged;

  final SupabaseRpcGateway _gateway;
  final KomplekRepository _repository;
  final void Function()? _onChanged;

  @override
  bool get supportsRemoval => true;

  @override
  Future<AppResult<List<CommitteeAccessMember>>> listMembers() async {
    final res = await _gateway.listCommitteeMembers();
    return switch (res) {
      AppSuccess(:final value) => AppSuccess(
        value.map((m) => m.toAccessMember()).toList(),
      ),
      AppFailure(:final error) => AppFailure(error),
    };
  }

  @override
  Future<AppResult<List<CommitteeRemovalRequest>>> listRemovalRequests() =>
      _gateway.listCommitteeRemovalRequests();

  @override
  Future<AppResult<bool>> setAuditorCanManage(bool enabled) async {
    final res = await _gateway.setAuditorCanManage(enabled);
    final value = res.valueOrNull;
    if (value != null) {
      _repository.applySlicePatch(
        config: _repository.config.copyWith(auditorCanManage: value),
      );
      _onChanged?.call();
    }
    return res;
  }

  @override
  Future<AppResult<void>> requestRemoval({
    required String targetUserId,
    required String reason,
  }) async {
    final res = await _gateway.requestCommitteeRemoval(
      targetUserId: targetUserId,
      reason: reason,
    );
    return switch (res) {
      AppSuccess() => const AppSuccess<void>(null),
      AppFailure(:final error) => AppFailure(error),
    };
  }

  @override
  Future<AppResult<void>> approveRemoval(String requestId) =>
      _afterChange(_gateway.approveCommitteeRemoval(requestId));

  @override
  Future<AppResult<void>> cancelRemoval(String requestId, {String? reason}) =>
      _gateway.cancelCommitteeRemoval(requestId, reason: reason);

  @override
  Future<AppResult<void>> resign({String? reason}) =>
      _afterChange(_gateway.resignFromCommittee(reason: reason));

  Future<AppResult<void>> _afterChange(Future<AppResult<void>> call) async {
    final res = await call;
    if (res.isSuccess) _onChanged?.call();
    return res;
  }
}

/// Demo version: the switch works on the phone, stopping or resigning a
/// pengurus is not run.
class DemoCommitteeAccessBackend implements CommitteeAccessBackend {
  DemoCommitteeAccessBackend(this._repository);

  final KomplekRepository _repository;

  static const AppException _demoOnly = AppException(
    code: 'DEMO_ONLY',
    message: 'Di mode demo, pemberhentian dan mundur tidak dijalankan.',
  );

  @override
  bool get supportsRemoval => false;

  @override
  Future<AppResult<List<CommitteeAccessMember>>> listMembers() async {
    final auditorCanManage = _repository.config.auditorCanManage;
    final meId = _repository.currentUser.id;
    return AppSuccess(<CommitteeAccessMember>[
      for (final u in _repository.demoAccounts)
        if (u.hasCommitteeRole)
          CommitteeAccessMember(
            userId: u.id,
            fullName: u.fullName,
            positions: u.committeePositions,
            canManage: !u.isAuditorOnly || auditorCanManage,
            isMe: u.id == meId,
          ),
    ]);
  }

  @override
  Future<AppResult<List<CommitteeRemovalRequest>>>
  listRemovalRequests() async => const AppSuccess(<CommitteeRemovalRequest>[]);

  @override
  Future<AppResult<bool>> setAuditorCanManage(bool enabled) async {
    if (!_repository.currentUser.canManageCommitteeFeatures) {
      return const AppFailure(
        AppException(
          code: 'FORBIDDEN',
          message: 'Hanya pengurus yang bisa mengatur yang dapat mengubah ini.',
        ),
      );
    }
    _repository.applySlicePatch(
      config: _repository.config.copyWith(auditorCanManage: enabled),
    );
    return AppSuccess(enabled);
  }

  @override
  Future<AppResult<void>> requestRemoval({
    required String targetUserId,
    required String reason,
  }) async => const AppFailure(_demoOnly);

  @override
  Future<AppResult<void>> approveRemoval(String requestId) async =>
      const AppFailure(_demoOnly);

  @override
  Future<AppResult<void>> cancelRemoval(
    String requestId, {
    String? reason,
  }) async => const AppFailure(_demoOnly);

  @override
  Future<AppResult<void>> resign({String? reason}) async =>
      const AppFailure(_demoOnly);
}

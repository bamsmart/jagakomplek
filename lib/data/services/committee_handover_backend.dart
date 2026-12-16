import 'dart:typed_data';

import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/committee_handover.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Mengunggah foto bukti dan mengembalikan path Storage
/// (`{complex_id}/...`). Dipasang oleh kartu dari sesi cloud.
typedef HandoverProofUploader =
    Future<AppResult<String>> Function(Uint8List bytes);

/// Yang dibutuhkan kartu serah terima jabatan (migrasi 0078). Versi live
/// memanggil Supabase; versi demo hanya contoh di HP.
abstract interface class CommitteeHandoverBackend {
  /// False di mode demo: penerus menerima dan saldo berpindah hanya di server.
  bool get isLive;

  Future<AppResult<List<CommitteeHandover>>> listHandovers();
  Future<AppResult<List<HandoverCandidate>>> listCandidates(
    CommitteePosition position,
  );
  Future<AppResult<String>> initiate({
    required CommitteePosition position,
    required String toUserId,
    String? note,
  });
  Future<AppResult<String>> respond({
    required String handoverId,
    required bool accept,
    String? reason,
  });
  Future<AppResult<String>> addSuccessorAccount({
    required String handoverId,
    required String bankName,
    required String accountNumber,
    required String holderName,
  });
  Future<AppResult<String>> recordTransfer({
    required String handoverId,
    required String fromAccountId,
    String? toAccountId,
    required int amountIdr,
    required Uint8List proofBytes,
  });
  Future<AppResult<String>> confirmBalance({
    required String handoverId,
    required String accountId,
    required int receivedIdr,
  });
  Future<AppResult<String>> explainVariance({
    required String handoverId,
    required String accountId,
    required String note,
  });
  Future<AppResult<void>> complete(String handoverId);
  Future<AppResult<void>> cancel(String handoverId, {String? reason});
}

/// Versi Supabase. Setelah perubahan yang memindah jabatan atau rekening,
/// [onChanged] meminta sesi memuat ulang data (menu pengurus ikut berubah).
class LiveCommitteeHandoverBackend implements CommitteeHandoverBackend {
  LiveCommitteeHandoverBackend({
    required SupabaseRpcGateway gateway,
    required HandoverProofUploader uploadProof,
    void Function()? onChanged,
  }) : _gateway = gateway,
       _uploadProof = uploadProof,
       _onChanged = onChanged;

  final SupabaseRpcGateway _gateway;
  final HandoverProofUploader _uploadProof;
  final void Function()? _onChanged;

  @override
  bool get isLive => true;

  @override
  Future<AppResult<List<CommitteeHandover>>> listHandovers() =>
      _gateway.listMyHandovers();

  @override
  Future<AppResult<List<HandoverCandidate>>> listCandidates(
    CommitteePosition position,
  ) => _gateway.listHandoverCandidates(position.serverCode);

  @override
  Future<AppResult<String>> initiate({
    required CommitteePosition position,
    required String toUserId,
    String? note,
  }) => _gateway.initiateCommitteeHandoverV2(
    roleCode: position.serverCode,
    toUserId: toUserId,
    note: note,
  );

  @override
  Future<AppResult<String>> respond({
    required String handoverId,
    required bool accept,
    String? reason,
  }) => _afterStatus(
    _gateway.respondCommitteeHandover(
      handoverId: handoverId,
      accept: accept,
      reason: reason,
    ),
  );

  @override
  Future<AppResult<String>> addSuccessorAccount({
    required String handoverId,
    required String bankName,
    required String accountNumber,
    required String holderName,
  }) => _afterStatus(
    _gateway.addHandoverSuccessorAccount(
      handoverId: handoverId,
      bankName: bankName,
      accountNumber: accountNumber,
      holderName: holderName,
    ),
    alwaysRefresh: true,
  );

  @override
  Future<AppResult<String>> recordTransfer({
    required String handoverId,
    required String fromAccountId,
    String? toAccountId,
    required int amountIdr,
    required Uint8List proofBytes,
  }) async {
    final up = await _uploadProof(proofBytes);
    final path = up.valueOrNull;
    if (path == null) return AppFailure<String>(up.errorOrNull!);
    return _gateway.recordHandoverBalanceTransfer(
      handoverId: handoverId,
      fromAccountId: fromAccountId,
      toAccountId: toAccountId,
      amountIdr: amountIdr,
      proofPath: path,
    );
  }

  @override
  Future<AppResult<String>> confirmBalance({
    required String handoverId,
    required String accountId,
    required int receivedIdr,
  }) => _afterStatus(
    _gateway.confirmHandoverBalance(
      handoverId: handoverId,
      accountId: accountId,
      receivedIdr: receivedIdr,
    ),
    alwaysRefresh: true,
  );

  @override
  Future<AppResult<String>> explainVariance({
    required String handoverId,
    required String accountId,
    required String note,
  }) => _gateway.explainHandoverVariance(
    handoverId: handoverId,
    accountId: accountId,
    note: note,
  );

  @override
  Future<AppResult<void>> complete(String handoverId) async {
    final res = await _gateway.completeCommitteeHandover(
      handoverId: handoverId,
    );
    if (res.isSuccess) _onChanged?.call();
    return res;
  }

  @override
  Future<AppResult<void>> cancel(String handoverId, {String? reason}) =>
      _gateway.cancelCommitteeHandover(handoverId: handoverId, reason: reason);

  /// Muat ulang sesi bila langkah ini menyelesaikan serah terima (jabatan dan
  /// rekening berpindah), atau bila [alwaysRefresh] (rekening/saldo berubah).
  Future<AppResult<String>> _afterStatus(
    Future<AppResult<String>> call, {
    bool alwaysRefresh = false,
  }) async {
    final res = await call;
    final status = res.valueOrNull;
    if (status != null &&
        (alwaysRefresh || HandoverStatus.fromServer(status).isDone)) {
      _onChanged?.call();
    }
    return res;
  }
}

/// Versi demo: daftar calon dari akun contoh dan serah terima yang dimulai
/// tersimpan di HP. Menerima, memindah saldo, dan menyelesaikan hanya
/// berjalan di server, supaya demo tidak mengubah jabatan sungguhan.
class DemoCommitteeHandoverBackend implements CommitteeHandoverBackend {
  DemoCommitteeHandoverBackend(this._repository);

  final KomplekRepository _repository;

  static final Expando<List<CommitteeHandover>> _store =
      Expando<List<CommitteeHandover>>('demo_handovers');

  static const AppException _demoOnly = AppException(
    code: 'DEMO_ONLY',
    message:
        'Di mode demo, serah terima hanya contoh. Penerus menerima dan saldo dipindah di aplikasi sungguhan.',
  );

  List<CommitteeHandover> get _items =>
      _store[_repository] ??= <CommitteeHandover>[];

  @override
  bool get isLive => false;

  @override
  Future<AppResult<List<CommitteeHandover>>> listHandovers() async =>
      AppSuccess(List<CommitteeHandover>.unmodifiable(_items));

  @override
  Future<AppResult<List<HandoverCandidate>>> listCandidates(
    CommitteePosition position,
  ) async {
    final me = _repository.currentUser;
    if (!me.committeePositions.contains(position)) {
      return const AppFailure(
        AppException(
          code: 'INVALID_ROLE',
          message: 'Anda tidak memegang jabatan ini.',
        ),
      );
    }
    final executive = <CommitteePosition>{
      CommitteePosition.ketua,
      CommitteePosition.bendahara,
      CommitteePosition.koordinatorKeamanan,
      CommitteePosition.sekretaris,
    };
    return AppSuccess(<HandoverCandidate>[
      for (final u in _repository.demoAccounts)
        if (u.id != me.id &&
            u.primaryRole == AppRole.warga &&
            !u.committeePositions.contains(position))
          HandoverCandidate(
            userId: u.id,
            fullName: u.fullName,
            positions: u.committeePositions,
            auditorConflict:
                position == CommitteePosition.pemeriksaKas &&
                u.committeePositions.any(executive.contains),
            willEndAuditor:
                executive.contains(position) &&
                u.committeePositions.contains(CommitteePosition.pemeriksaKas),
          ),
    ]);
  }

  @override
  Future<AppResult<String>> initiate({
    required CommitteePosition position,
    required String toUserId,
    String? note,
  }) async {
    final me = _repository.currentUser;
    if (!me.committeePositions.contains(position)) {
      return const AppFailure(
        AppException(
          code: 'INVALID_ROLE',
          message: 'Anda tidak memegang jabatan ini.',
        ),
      );
    }
    if (toUserId == me.id) {
      return const AppFailure(
        AppException(
          code: 'INVALID_SUCCESSOR',
          message: 'Pilih warga lain sebagai penerus.',
        ),
      );
    }
    if (_items.any(
      (h) =>
          h.status.isActive && h.fromUserId == me.id && h.position == position,
    )) {
      return const AppFailure(
        AppException(
          code: 'HANDOVER_IN_PROGRESS',
          message:
              'Masih ada serah terima yang berjalan. Selesaikan atau batalkan dulu.',
        ),
      );
    }
    String toName = '-';
    for (final u in _repository.demoAccounts) {
      if (u.id == toUserId) toName = u.fullName;
    }
    final now = DateTime.now().toUtc();
    final id = 'demo_ho_${now.microsecondsSinceEpoch}';
    _items.insert(
      0,
      CommitteeHandover(
        id: id,
        position: position,
        roleLabel: position.label,
        status: HandoverStatus.menungguPenerus,
        fromUserId: me.id,
        fromName: me.fullName,
        toUserId: toUserId,
        toName: toName,
        side: HandoverSide.from,
        note: note,
        createdAt: now,
        expiresAt: now.add(const Duration(days: 7)),
      ),
    );
    return AppSuccess(id);
  }

  @override
  Future<AppResult<void>> cancel(String handoverId, {String? reason}) async {
    final idx = _items.indexWhere((h) => h.id == handoverId);
    if (idx == -1) {
      return const AppFailure(
        AppException(
          code: 'NOT_FOUND',
          message: 'Serah terima tidak ditemukan.',
        ),
      );
    }
    _items[idx] = _items[idx].copyWith(
      status: HandoverStatus.dibatalkan,
      cancelReason: reason,
    );
    return const AppSuccess<void>(null);
  }

  @override
  Future<AppResult<String>> respond({
    required String handoverId,
    required bool accept,
    String? reason,
  }) async => const AppFailure(_demoOnly);

  @override
  Future<AppResult<String>> addSuccessorAccount({
    required String handoverId,
    required String bankName,
    required String accountNumber,
    required String holderName,
  }) async => const AppFailure(_demoOnly);

  @override
  Future<AppResult<String>> recordTransfer({
    required String handoverId,
    required String fromAccountId,
    String? toAccountId,
    required int amountIdr,
    required Uint8List proofBytes,
  }) async => const AppFailure(_demoOnly);

  @override
  Future<AppResult<String>> confirmBalance({
    required String handoverId,
    required String accountId,
    required int receivedIdr,
  }) async => const AppFailure(_demoOnly);

  @override
  Future<AppResult<String>> explainVariance({
    required String handoverId,
    required String accountId,
    required String note,
  }) async => const AppFailure(_demoOnly);

  @override
  Future<AppResult<void>> complete(String handoverId) async =>
      const AppFailure(_demoOnly);
}

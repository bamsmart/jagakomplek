import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// One schedule slot as `publish_shift_schedule` (0019) expects it.
Map<String, dynamic> scheduleSlotJson(ShiftAssignment a) {
  final d = a.shiftDateWib;
  return <String, dynamic>{
    'shift_date':
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}',
    'shift_code': a.shiftConfig.code.name,
    'guard_id': a.guardId,
    'is_weekly_off_slot': a.isWeeklyOffSlot,
  };
}

/// Months a new schedule should cover: this month, plus next month once the
/// complex is in the last ten days (a complex made near month end would
/// otherwise run out of schedule within days).
List<BillingMonth> scheduleMonthsFor(
  DateTime nowWib, {
  DateTime? effectiveStart,
}) {
  final anchor = effectiveStart ?? nowWib;
  final startMonth = BillingMonth(anchor.year, anchor.month);
  final lastDay = DateTime.utc(anchor.year, anchor.month + 1, 0).day;
  return <BillingMonth>[
    startMonth,
    if (lastDay - anchor.day < 10) startMonth.addMonths(1),
  ];
}

/// Builds the rotating fair schedule starting from [effectiveStartDate] (no
/// back-date allowed) in [orderedGuardIds] order and saves it: on the server in
/// production, or on this phone in demo mode. Returns the number of shifts saved.
Future<AppResult<int>> publishGuardSchedule({
  required KomplekRepository repository,
  required AppSession? session,
  required List<BillingMonth> months,
  DateTime? effectiveStartDate,
  List<String>? orderedGuardIds,
}) async {
  final blocker = repository.scheduleBlocker;
  if (blocker != null) {
    return AppFailure<int>(
      AppException(code: 'SCHEDULE_NOT_READY', message: blocker),
    );
  }
  final reportRes = repository.draftFairScheduleForMonths(
    months,
    effectiveStartDate: effectiveStartDate,
    orderedGuardIds: orderedGuardIds,
  );
  if (reportRes.isFailure) return AppFailure<int>(reportRes.errorOrNull!);
  final allAssignments = reportRes.valueOrNull!.assignments;

  final server = _serverFor(repository, session);
  if (server.notReady != null) return AppFailure<int>(server.notReady!);
  final rpc = server.rpc;
  if (rpc == null) {
    return repository.publishScheduleLocally(allAssignments);
  }
  var saved = 0;
  for (final m in months) {
    final draft = allAssignments
        .where(
          (a) =>
              a.shiftDateWib.year == m.year && a.shiftDateWib.month == m.month,
        )
        .toList();
    if (draft.isEmpty) continue;
    final res = await rpc.publishShiftSchedule(
      monthStart: DateTime.utc(m.year, m.month),
      assignments: draft.map(scheduleSlotJson).toList(),
    );
    if (res.isFailure) return AppFailure<int>(res.errorOrNull!);
    saved += res.valueOrNull!;
  }
  await session!.hydrateActiveCloudComplex(
    preserveRoute: true,
    inPlaceIfSameComplex: true,
  );
  return AppSuccess<int>(saved);
}

/// The server gateway in production, or null in demo mode (then only this
/// phone's repository changes). In production without a server connection
/// [notReady] is set: the change is refused instead of being kept on this
/// phone only, where it would be gone on the next start.
({SupabaseRpcGateway? rpc, AppException? notReady}) _serverFor(
  KomplekRepository repository,
  AppSession? session,
) {
  if (repository.isDemoMode) return (rpc: null, notReady: null);
  final rpc = session?.effectiveRpcGateway;
  if (rpc != null) return (rpc: rpc, notReady: null);
  return (
    rpc: null,
    notReady: const AppException(
      code: 'SERVER_NOT_READY',
      message: BackendEnvironment.serverNotReadyMessage,
    ),
  );
}

/// Saves a guard's salary (permanent) and per-shift rate (reserve or extra
/// shifts): on the server first in production, then on this phone.
Future<AppResult<void>> saveGuardRates({
  required KomplekRepository repository,
  required AppSession? session,
  required String guardId,
  required int baseSalaryIdr,
  required int reserveShiftRateIdr,
}) async {
  final server = _serverFor(repository, session);
  if (server.notReady != null) return AppFailure<void>(server.notReady!);
  final rpc = server.rpc;
  if (rpc != null) {
    final res = await rpc.setGuardRate(
      guardId: guardId,
      baseSalaryIdr: baseSalaryIdr,
      reserveShiftRateIdr: reserveShiftRateIdr,
    );
    if (res.isFailure) return AppFailure<void>(res.errorOrNull!);
  }
  final local = repository.setGuardRates(
    guardId: guardId,
    baseSalaryIdr: baseSalaryIdr,
    reserveShiftRateIdr: reserveShiftRateIdr,
  );
  // The server already saved it; a local refusal (for example a demo-only
  // role check) must not hide that.
  if (local.isFailure && rpc == null) {
    return AppFailure<void>(local.errorOrNull!);
  }
  return const AppSuccess<void>(null);
}

/// Puts [guardId] on one published shift (a stand-in), on the server first
/// in production so that guard can check in for it.
Future<AppResult<void>> assignShiftStandIn({
  required KomplekRepository repository,
  required AppSession? session,
  required ShiftAssignment slot,
  required String guardId,
}) async {
  final server = _serverFor(repository, session);
  if (server.notReady != null) return AppFailure<void>(server.notReady!);
  final rpc = server.rpc;
  if (rpc != null) {
    final res = await rpc.assignShiftGuard(
      assignmentId: slot.id,
      guardId: guardId,
    );
    if (res.isFailure) return AppFailure<void>(res.errorOrNull!);
  }
  final local = repository.assignShiftGuard(
    assignmentId: slot.id,
    guardId: guardId,
  );
  if (local.isFailure && rpc == null) {
    return AppFailure<void>(local.errorOrNull!);
  }
  return const AppSuccess<void>(null);
}

/// Ends the guard's shift: on the server first in production, then on this
/// phone (the post phone goes back to the check-in screen).
Future<AppResult<void>> endGuardShiftEverywhere({
  required KomplekRepository repository,
  required AppSession? session,
  required String guardId,
}) async {
  final server = _serverFor(repository, session);
  if (server.notReady != null) return AppFailure<void>(server.notReady!);
  final rpc = server.rpc;
  if (rpc != null) {
    final res = await rpc.guardEndShift(guardId);
    if (res.isFailure) return AppFailure<void>(res.errorOrNull!);
  }
  final local = repository.endGuardShift(guardId);
  if (local.isFailure && rpc == null) {
    return AppFailure<void>(local.errorOrNull!);
  }
  return const AppSuccess<void>(null);
}

/// Sets a custom 6-digit PIN or generates a new random 6-digit PIN for a
/// post-phone guard (on the server in production). Returns the PIN to hand
/// over in person.
Future<AppResult<String>> resetGuardPinEverywhere({
  required KomplekRepository repository,
  required AppSession? session,
  required String guardId,
  String? newPin,
}) async {
  final cleanPin = newPin?.trim();
  final effectivePin = (cleanPin != null && cleanPin.isNotEmpty)
      ? cleanPin
      : null;
  final server = _serverFor(repository, session);
  if (server.notReady != null) return AppFailure<String>(server.notReady!);
  final rpc = server.rpc;
  if (rpc != null) {
    return rpc.resetGuardPin(guardId, newPin: effectivePin);
  }
  return repository.regenerateGuardPin(guardId, customPin: effectivePin);
}

/// Saves a guard's details: on the server first in production, then on this
/// phone. Returns a new invite code when the guard moved to a personal phone
/// and needs a link to sign in, otherwise null.
Future<AppResult<String?>> saveGuardProfileEverywhere({
  required KomplekRepository repository,
  required AppSession? session,
  required String guardId,
  required String fullName,
  required String phone,
  required GuardPhoneMode phoneMode,
  required GuardType guardType,
  required int baseSalaryIdr,
  required int reserveShiftRateIdr,
}) async {
  final server = _serverFor(repository, session);
  if (server.notReady != null) return AppFailure<String?>(server.notReady!);
  final rpc = server.rpc;
  String? inviteCode;
  if (rpc != null) {
    final res = await rpc.updateGuardProfile(
      guardId: guardId,
      fullName: fullName.trim(),
      phone: phone.trim(),
      phoneMode: phoneMode == GuardPhoneMode.personal
          ? 'personal'
          : 'post_shared',
      guardType: guardType.name,
      baseSalaryIdr: baseSalaryIdr,
      reserveShiftRateIdr: reserveShiftRateIdr,
    );
    if (res.isFailure) return AppFailure<String?>(res.errorOrNull!);
    inviteCode = res.valueOrNull;
  }
  final local = repository.updateGuardProfile(
    guardId: guardId,
    fullName: fullName,
    phone: phone,
    phoneMode: phoneMode,
    guardType: guardType,
    baseSalaryIdr: baseSalaryIdr,
    reserveShiftRateIdr: reserveShiftRateIdr,
  );
  if (rpc == null) {
    return local.isFailure
        ? AppFailure<String?>(local.errorOrNull!)
        : const AppSuccess<String?>(null);
  }
  await _reloadFromServer(session);
  return AppSuccess<String?>(inviteCode);
}

/// Deactivates ("sudah tidak bekerja") or reactivates a guard: on the server
/// first in production, so the guard can no longer start a shift anywhere.
/// Returns how many upcoming shifts now need a stand-in.
Future<AppResult<int>> setGuardActiveEverywhere({
  required KomplekRepository repository,
  required AppSession? session,
  required String guardId,
  required bool active,
}) async {
  final server = _serverFor(repository, session);
  if (server.notReady != null) return AppFailure<int>(server.notReady!);
  final rpc = server.rpc;
  if (rpc == null) {
    final local = active
        ? repository.reactivateGuard(guardId)
        : repository.deactivateGuard(guardId);
    return local.isFailure
        ? AppFailure<int>(local.errorOrNull!)
        : const AppSuccess<int>(0);
  }
  final res = await rpc.setGuardActive(guardId: guardId, active: active);
  if (res.isFailure) return AppFailure<int>(res.errorOrNull!);
  // The server already saved it; the phone follows (and reloads below).
  if (active) {
    repository.reactivateGuard(guardId);
  } else {
    repository.deactivateGuard(guardId);
  }
  await _reloadFromServer(session);
  return AppSuccess<int>(res.valueOrNull ?? 0);
}

/// Deletes a guard who has no schedule or history: on the server first in
/// production.
Future<AppResult<void>> deleteGuardEverywhere({
  required KomplekRepository repository,
  required AppSession? session,
  required String guardId,
}) async {
  final server = _serverFor(repository, session);
  if (server.notReady != null) return AppFailure<void>(server.notReady!);
  final rpc = server.rpc;
  if (rpc == null) return repository.deleteGuard(guardId);
  final res = await rpc.deleteGuard(guardId);
  if (res.isFailure) return res;
  repository.deleteGuard(guardId);
  await _reloadFromServer(session);
  return const AppSuccess<void>(null);
}

Future<void> _reloadFromServer(AppSession? session) async {
  await session?.hydrateActiveCloudComplex(
    preserveRoute: true,
    inPlaceIfSameComplex: true,
  );
}

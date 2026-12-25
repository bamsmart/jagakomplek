import 'dart:async';

import 'package:jaga_komplek/core/config/complex_config.dart';
import 'package:jaga_komplek/core/utils/server_clock.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/pin_auth_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/engines/billing_engine.dart';
import 'package:jaga_komplek/domain/engines/finance_and_payroll_engine.dart';
import 'package:jaga_komplek/domain/engines/schedule_and_patrol_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/legacy_migration_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Hydrates a live, zero-embedded-demo [KomplekRepository] from Supabase
/// PostgREST tables & `get_my_session_profile` (`F4.3`–`F4.7`, `P0.10`).
final class SupabaseSnapshotHydrator {
  const SupabaseSnapshotHydrator._();

  static const List<ShiftConfig> defaultShiftConfigs = <ShiftConfig>[
    ShiftConfig(code: ShiftCode.pagi, label: 'Pagi', startHour: 6, endHour: 14),
    ShiftConfig(
      code: ShiftCode.siang,
      label: 'Siang',
      startHour: 14,
      endHour: 22,
    ),
    ShiftConfig(
      code: ShiftCode.malam,
      label: 'Malam',
      startHour: 22,
      endHour: 6,
    ),
  ];

  /// Clean, empty placeholder repository used during production cloud startup
  /// before authentication/complex hydration completes (never exposes pilot
  /// demo names or balances — `P0.10`).
  static KomplekRepository createAwaitingAuthRepository({
    OfflineQueueStorage? offlineQueueStorage,
    OfflineSyncQueue? existingSyncQueue,
    DeviceMediaOcrService mediaOcrService = const PlatformMediaOcrService(),
    DeviceLocationService locationService = const GeolocatorLocationService(),
    DateTime Function()? clock,
  }) {
    const placeholderComplexId = '00000000-0000-0000-0000-000000000000';
    const placeholderUser = UserAccount(
      id: 'awaiting_auth',
      complexId: placeholderComplexId,
      fullName: 'Pengguna',
      phone: '',
      primaryRole: AppRole.warga,
      isApproved: false,
    );
    return KomplekRepository(
      config: const ComplexConfig(
        complexId: placeholderComplexId,
        complexName: 'Jaga Komplek',
      ),
      billingEngine: const BillingEngine(),
      scheduleEngine: const ScheduleAndPatrolEngine(),
      financeEngine: const FinanceAndPayrollEngine(),
      pinAuthService: PinAuthService(),
      // Reusing the queue keeps unsent items of a signed-out account in
      // memory, ready to be sent when that account signs in again.
      syncQueue:
          existingSyncQueue ?? OfflineSyncQueue(storage: offlineQueueStorage),
      mediaOcrService: mediaOcrService,
      locationService: locationService,
      currentUser: placeholderUser,
      demoAccounts: const <UserAccount>[placeholderUser],
      houses: const <House>[],
      bankAccounts: const <BankAccount>[],
      feeComponents: const <FeeComponent>[],
      bills: const <BillItem>[],
      payments: const <PaymentSubmission>[],
      bankMutations: const <BankMutationEntry>[],
      guards: const <GuardProfile>[],
      shiftConfigs: defaultShiftConfigs,
      shiftAssignments: const <ShiftAssignment>[],
      attendances: const <ShiftAttendance>[],
      shiftOffers: const <ShiftOffer>[],
      checkpoints: const <Checkpoint>[],
      patrolRounds: const <PatrolRound>[],
      extraActivities: const <ExtraActivitySubmission>[],
      pointLedger: const <PointLedgerEntry>[],
      guardRatings: const <GuardMonthlyRatingSummary>[],
      transactions: const <TransactionEntry>[],
      complaints: const <Complaint>[],
      announcements: const <Announcement>[],
      links: const <ComplexLink>[],
      guestVisits: const <GuestVisit>[],
      packages: const <PackageItem>[],
      logbookEntries: const <LogbookEntry>[],
      auditLogs: const <AuditLogEntry>[],
      clock: clock,
      joinCode: '',
      isGuardPostDevice: false,
    );
  }

  /// Transforms a remote session profile + complex table snapshot into a
  /// reactive [KomplekRepository] instance (`isDemoMode: false`).
  static KomplekRepository buildRepository({
    required RemoteSessionProfile profile,
    required RemoteComplexSnapshot snapshot,
    OfflineSyncQueue? existingSyncQueue,
    OfflineQueueStorage? offlineQueueStorage,
    DeviceMediaOcrService mediaOcrService = const PlatformMediaOcrService(),
    DeviceLocationService locationService = const GeolocatorLocationService(),
    DateTime Function()? clock,
  }) {
    final effectiveClock = clock ?? ServerClock.nowWib;
    final nowWib = effectiveClock();
    final complexId = profile.complexId ?? snapshot.complexId;
    final complexName =
        (profile.complexName != null && profile.complexName!.trim().isNotEmpty)
        ? profile.complexName!.trim()
        : 'Komplek';

    final config = _mapComplexConfig(
      complexId: complexId,
      complexName: complexName,
      configurations: snapshot.configurations,
    );

    final userById = <String, Map<String, dynamic>>{
      for (final u in snapshot.users)
        if (u['id'] is String) u['id'] as String: u,
    };

    // Map active resident names & lease end dates per house.
    final residentNamesByHouse = <String, List<String>>{};
    final residentTypesByHouse = _residentTypesByHouse(
      snapshot.houseMembers,
      userById,
    );
    final leaseEndByHouse = <String, DateTime>{};
    final residentsByHouse = <String, List<HouseResident>>{};
    for (final hm in snapshot.houseMembers) {
      if (hm['is_active'] == false) continue;
      final houseId = hm['house_id'] as String?;
      final userId = hm['user_id'] as String?;
      if (houseId == null || userId == null) continue;
      final fullName = (userById[userId]?['full_name'] as String?)?.trim();
      if (fullName != null && fullName.isNotEmpty) {
        residentNamesByHouse
            .putIfAbsent(houseId, () => <String>[])
            .add(fullName);
        final type = hm['member_type'] as String?;
        residentsByHouse
            .putIfAbsent(houseId, () => <HouseResident>[])
            .add(
              HouseResident(
                userId: userId,
                name: fullName,
                type: type == null ? null : _parseMemberType(type),
              ),
            );
      }
      final leaseEnd = _parseDateOnlyWib(hm['lease_end']);
      if (leaseEnd != null) {
        leaseEndByHouse[houseId] = leaseEnd;
      }
    }

    final creditByHouse = mapHouseCredits(snapshot.houseCredits);
    final houses = <House>[
      for (final row in snapshot.houses)
        if (row['id'] is String)
          House(
            id: row['id'] as String,
            complexId: complexId,
            block: ((row['block'] as String?) ?? 'A').trim(),
            number: ((row['number'] as String?) ?? '01').trim(),
            gang: ((row['gang'] as String?) ?? 'Utama').trim(),
            uniqueCode: (row['unique_code'] as num?)?.toInt() ?? 0,
            status: _parseHouseStatus(row['status'] as String?),
            vacantFeeMode: _parseVacantFeeMode(
              row['vacant_fee_mode'] as String?,
            ),
            heirProcess: row['heir_process'] == true,
            mergedIntoHouseId: row['merged_into_house_id'] as String?,
            agreementNote: row['agreement_note'] as String?,
            residentNames:
                residentNamesByHouse[row['id'] as String] ?? const <String>[],
            residentTypes:
                residentTypesByHouse[row['id'] as String] ??
                const <String, HouseMemberType>{},
            residents:
                residentsByHouse[row['id'] as String] ??
                const <HouseResident>[],
            isRegisteredInApp:
                (residentNamesByHouse[row['id'] as String] ?? const <String>[])
                    .isNotEmpty,
            leaseEndDateWib: leaseEndByHouse[row['id'] as String],
            creditBalanceIdr: creditByHouse[row['id'] as String] ?? 0,
          ),
    ];

    final houseById = <String, House>{for (final h in houses) h.id: h};

    final registrationRequests = <ResidentRegistrationRequest>[
      for (final row in snapshot.registrationRequests)
        if (row['id'] is String && row['status'] != 'cancelled')
          _mapRegistrationRequest(
            row: row,
            userById: userById,
            houseById: houseById,
            nowWib: nowWib,
          ),
    ];

    final openingByAccount = <String, int>{
      for (final ob in snapshot.openingBalances)
        if (ob['bank_account_id'] is String)
          ob['bank_account_id'] as String:
              (ob['amount_idr'] as num?)?.toInt() ?? 0,
    };

    final txDeltaByAccount = <String, int>{};
    final transactions = <TransactionEntry>[];
    for (final row in snapshot.transactions) {
      final id = row['id'] as String?;
      final accId = row['bank_account_id'] as String?;
      if (id == null || accId == null) continue;
      // Pengeluaran yang ditolak tidak pernah masuk kas (0137).
      if (row['rejected_at'] != null) continue;
      final type = _parseTxType(row['tx_type'] as String?);
      final amount = (row['amount_idr'] as num?)?.toInt() ?? 0;
      final inputBy = (row['input_by'] as String?) ?? '';
      final secondBy = row['second_approved_by'] as String?;
      final requiresSecond = row['requires_second_approval'] == true;
      if (!requiresSecond || secondBy != null) {
        final signed = switch (type) {
          TransactionType.income => amount,
          TransactionType.expense => -amount,
          TransactionType.adjustment => amount,
        };
        txDeltaByAccount[accId] = (txDeltaByAccount[accId] ?? 0) + signed;
      }
      transactions.add(
        TransactionEntry(
          id: id,
          complexId: complexId,
          bankAccountId: accId,
          type: type,
          category: (row['category'] as String?) ?? 'Umum',
          amountIdr: amount,
          txDateWib: _parseDateOnlyWib(row['tx_date']) ?? nowWib,
          description: (row['description'] as String?) ?? '',
          inputByUserId: inputBy,
          inputByName:
              (userById[inputBy]?['full_name'] as String?) ?? 'Pengurus',
          hasReceiptPhoto: _nonEmpty(row['proof_url']) != null,
          receiptStoragePath: _nonEmpty(row['proof_url']),
          requiresSecondApproval: requiresSecond,
          secondApprovedByUserId: secondBy,
          secondApprovedByName: secondBy == null
              ? null
              : (userById[secondBy]?['full_name'] as String?),
          linkedFeeComponentId: row['linked_component_id'] as String?,
          reversesTransactionId: row['reverses_transaction_id'] as String?,
        ),
      );
    }

    final serverBalanceByAccount = <String, int>{
      for (final row in snapshot.accountBalances)
        if (row['bank_account_id'] is String)
          row['bank_account_id'] as String:
              (row['balance_idr'] as num?)?.toInt() ?? 0,
    };

    final bankAccounts = <BankAccount>[
      for (final row in snapshot.bankAccounts)
        if (row['id'] is String)
          BankAccount(
            id: row['id'] as String,
            complexId: complexId,
            holderUserId: (row['holder_user_id'] as String?) ?? '',
            bankName: (row['bank_name'] as String?) ?? 'Rekening Komplek',
            accountNumberMasked:
                (row['account_number_masked'] as String?) ?? '-',
            holderName: (row['holder_name'] as String?) ?? 'Bendahara',
            holderRoleLabel:
                (row['holder_role_label'] as String?) ?? 'Bendahara',
            balanceIdr:
                serverBalanceByAccount[row['id'] as String] ??
                ((openingByAccount[row['id'] as String] ?? 0) +
                    (txDeltaByAccount[row['id'] as String] ?? 0)),
            isCashRegister: row['is_cash_register'] == true,
            isActive: row['is_active'] != false,
          ),
    ];

    final ratesByComponent = <String, List<FeeRate>>{};
    for (final row in snapshot.feeRates) {
      final id = row['id'] as String?;
      final compId = row['component_id'] as String?;
      if (id == null || compId == null) continue;
      final month = _parseBillingMonth(row['effective_month'], nowWib);
      ratesByComponent
          .putIfAbsent(compId, () => <FeeRate>[])
          .add(
            FeeRate(
              id: id,
              componentId: compId,
              amountIdr: (row['amount_idr'] as num?)?.toInt() ?? 0,
              effectiveMonth: month,
            ),
          );
    }

    final feeComponents = <FeeComponent>[
      for (final row in snapshot.feeComponents)
        if (row['id'] is String)
          FeeComponent(
            id: row['id'] as String,
            complexId: complexId,
            name: (row['name'] as String?) ?? 'Iuran',
            isRoutine: row['is_routine'] != false,
            billableStatuses: _parseBillableStatuses(row['billable_statuses']),
            rates: ratesByComponent[row['id'] as String] ?? const <FeeRate>[],
            startMonth: row['start_month'] == null
                ? null
                : _parseBillingMonth(row['start_month'], nowWib),
            installmentMonths: (row['installment_months'] as num?)?.toInt(),
            isSecurityComponent: ((row['name'] as String?) ?? '')
                .toLowerCase()
                .contains('keamanan'),
            isActive: row['is_active'] != false,
          ),
    ];

    final bills = _mapBills(
      complexId: complexId,
      billRows: snapshot.bills,
      houses: houses,
      feeComponents: feeComponents,
      legacySettings: LegacyMigrationSettings.fromConfigurations(
        snapshot.configurations,
      ),
      nowWib: nowWib,
    );

    final payments = <PaymentSubmission>[
      for (final row in snapshot.payments)
        if (row['id'] is String && row['house_id'] is String)
          _mapPayment(
            row: row,
            complexId: complexId,
            houseById: houseById,
            userById: userById,
            nowWib: nowWib,
          ),
    ];

    // Map guards + salary rates + PIN lock status.
    final pinAuth = PinAuthService(
      persistence: const SharedPrefsPinAuthPersistence(),
    );
    unawaited(pinAuth.restore());
    final guards = _mapGuards(
      complexId: complexId,
      guardRows: snapshot.guards,
      guardRateRows: snapshot.guardRates,
      userById: userById,
      pinAuth: pinAuth,
      nowWib: nowWib,
    );
    final guardById = <String, GuardProfile>{for (final g in guards) g.id: g};

    // Map shifts & shift assignments.
    final shiftConfigById = <String, ShiftConfig>{};
    final shiftConfigs = <ShiftConfig>[];
    for (final row in snapshot.shifts) {
      final sId = row['id'] as String?;
      if (sId == null) continue;
      final cfg = ShiftConfig(
        code: _parseShiftCode(row['code'] as String?),
        label: (row['label'] as String?) ?? 'Pagi',
        startHour: (row['start_hour'] as num?)?.toInt() ?? 6,
        endHour: (row['end_hour'] as num?)?.toInt() ?? 14,
      );
      shiftConfigById[sId] = cfg;
      // A shift turned off in "Atur shift" (0023) keeps its old assignments
      // readable but is not scheduled again.
      if (row['is_active'] != false) shiftConfigs.add(cfg);
    }
    if (shiftConfigs.isEmpty) {
      shiftConfigs.addAll(defaultShiftConfigs);
    }

    final shiftAssignments = <ShiftAssignment>[
      for (final row in snapshot.shiftAssignments)
        if (row['id'] is String)
          ShiftAssignment(
            id: row['id'] as String,
            complexId: complexId,
            shiftDateWib: _parseDateOnlyWib(row['shift_date']) ?? nowWib,
            shiftConfig:
                shiftConfigById[(row['shift_id'] as String?) ?? ''] ??
                shiftConfigs.first,
            guardId: row['guard_id'] as String?,
            plannedGuardId: row['planned_guard_id'] as String?,
            isWeeklyOffSlot: row['is_weekly_off_slot'] == true,
            isPublished: row['is_published'] != false,
            acknowledged: row['acknowledged_at'] != null,
          ),
    ];
    final assignmentById = <String, ShiftAssignment>{
      for (final a in shiftAssignments) a.id: a,
    };

    final shiftOffers = <ShiftOffer>[
      for (final row in snapshot.shiftOffers)
        if (row['id'] is String &&
            assignmentById[row['assignment_id'] as String? ?? ''] != null)
          () {
            final assign = assignmentById[row['assignment_id'] as String]!;
            return ShiftOffer(
              id: row['id'] as String,
              assignmentId: assign.id,
              shiftDateWib: assign.shiftDateWib,
              shiftConfig: assign.shiftConfig,
              reason: (row['reason'] as String?) ?? 'Butuh pengganti',
              status: _parseShiftOfferStatus(row['status'] as String?),
              claimedByGuardId: row['claimed_by_guard_id'] as String?,
              claimedAtWib: _parseTimestampWib(row['claimed_at']),
            );
          }(),
    ];

    final checkpoints = <Checkpoint>[
      for (final row in snapshot.checkpoints)
        if (row['id'] is String && row['is_active'] != false)
          Checkpoint(
            id: row['id'] as String,
            complexId: complexId,
            name: (row['name'] as String?) ?? 'Titik Patroli',
            latitude: (row['latitude'] as num?)?.toDouble() ?? -6.2,
            longitude: (row['longitude'] as num?)?.toDouble() ?? 106.8,
            radiusMeters: (row['radius_meters'] as num?)?.toInt() ?? 30,
            sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
          ),
    ];

    final patrol = _mapPatrol(
      complexId: complexId,
      roundRows: snapshot.patrolRounds,
      photoRows: snapshot.patrolPhotos,
      extraRows: snapshot.extraActivities,
      ledgerRows: snapshot.pointLedger,
      nowWib: nowWib,
    );
    final patrolRounds = patrol.patrolRounds;
    final extraActivities = patrol.extraActivities;
    final pointLedger = patrol.pointLedger;
    final mappedAttendances = _mapAttendances(
      attendanceRows: snapshot.attendances,
      patrolRounds: patrolRounds,
      nowWib: nowWib,
    );
    final attendances = mappedAttendances.attendances;
    final openAttendanceGuardId = mappedAttendances.openAttendanceGuardId;

    final announcements = <Announcement>[
      for (final row in snapshot.announcements)
        if (row['id'] is String)
          Announcement(
            id: row['id'] as String,
            complexId: complexId,
            title: (row['title'] as String?) ?? '',
            body: (row['body'] as String?) ?? '',
            publishedAtWib: _parseTimestampWib(row['published_at']) ?? nowWib,
            publishedByName:
                (userById[(row['published_by'] as String?) ?? '']?['full_name']
                    as String?) ??
                'Pengurus',
            isImportant: row['is_important'] == true,
            hasSensitiveContent: row['has_sensitive_content'] == true,
            isHeld: row['is_held'] == true,
            version: (row['version'] as num?)?.toInt() ?? 1,
            eventAtWib: _parseTimestampWib(row['event_at']),
            targetBlocks: _stringList(row['target_blocks']),
            readHouseIds: _stringList(row['read_house_ids']).toSet(),
          ),
    ];

    final historyByComplaintId = <String, List<ComplaintHistoryItem>>{};
    for (final row in _oldestFirst(snapshot.complaintHistory)) {
      final cid = row['complaint_id'];
      if (cid is! String || cid.isEmpty) continue;
      final changedBy = row['changed_by'] as String?;
      final actorUser = changedBy != null ? userById[changedBy] : null;
      final actorName =
          (actorUser?['full_name'] as String?)?.trim().isNotEmpty == true
          ? (actorUser!['full_name'] as String).trim()
          : 'Pengurus/Petugas';
      final item = ComplaintHistoryItem(
        status: _parseComplaintStatus(row['new_status'] as String?),
        actorName: actorName,
        atWib: _parseTimestampWib(row['changed_at']) ?? nowWib,
        note: (row['note'] as String?)?.trim() ?? '',
      );
      historyByComplaintId
          .putIfAbsent(cid, () => <ComplaintHistoryItem>[])
          .add(item);
    }

    final complaints = <Complaint>[
      for (final row in snapshot.complaints)
        if (row['id'] is String)
          () {
            final complaintId = row['id'] as String;
            final houseId = (row['house_id'] as String?) ?? '';
            final house = houseById[houseId];
            final beforeUrl = (row['before_photo_url'] as String?)?.trim();
            final afterUrl = (row['after_photo_url'] as String?)?.trim();
            final assignedTo = (row['assigned_to'] as String?)?.trim();
            String? assignedGuardId;
            String? assignedName;
            if (assignedTo != null && assignedTo.isNotEmpty) {
              final matchedGuard = guards
                  .where((g) => g.userId == assignedTo || g.id == assignedTo)
                  .firstOrNull;
              assignedGuardId = matchedGuard?.id ?? assignedTo;
              assignedName = matchedGuard?.fullName;
              if (assignedName == null) {
                final userRow = userById[assignedTo];
                if (userRow != null) {
                  assignedName = (userRow['full_name'] as String?)?.trim();
                }
              }
            }

            return Complaint(
              id: complaintId,
              complexId: complexId,
              houseId: houseId,
              houseLabel: house?.displayLabel ?? '-',
              reporterUserId: (row['reporter_user_id'] as String?) ?? '',
              category: _parseComplaintCategory(row['category'] as String?),
              description: (row['description'] as String?) ?? '',
              isAnonymous: row['is_anonymous'] == true,
              status: _parseComplaintStatus(row['status'] as String?),
              createdAtWib: _parseTimestampWib(row['created_at']) ?? nowWib,
              locationLabel: row['location_label'] as String?,
              hasBeforePhoto: (beforeUrl ?? '').isNotEmpty,
              hasAfterPhoto: (afterUrl ?? '').isNotEmpty,
              beforePhotoPath: beforeUrl,
              afterPhotoPath: afterUrl,
              assignedGuardId: assignedGuardId,
              assignedGuardName: assignedName,
              history:
                  historyByComplaintId[complaintId] ??
                  const <ComplaintHistoryItem>[],
              beforePhotoModeration: PhotoModeration.fromServer(
                row['before_photo_status'],
              ),
              isHidden: row['is_hidden'] == true,
            );
          }(),
    ];

    final vehicles = <VehicleInfo>[
      for (final row in snapshot.vehicles)
        if (row['id'] is String)
          VehicleInfo(
            id: row['id'] as String,
            houseId: (row['house_id'] as String?) ?? '',
            plateNormalized: (row['plate_normalized'] as String?) ?? '',
            vehicleType: (row['vehicle_type'] as String?) ?? 'Kendaraan',
            label: (row['color'] as String?) ?? '',
          ),
    ];

    final cashAdvances = mapCashAdvances(snapshot.cashAdvances);
    final recordedPayslips = mapRecordedPayslips(
      snapshot.payslips,
      guardById: guardById,
      nowWib: nowWib,
    );

    final lockedRatingMonths = <String>{
      if (snapshot.configurations['locked_rating_months'] is Map)
        for (final entry
            in (snapshot.configurations['locked_rating_months'] as Map).entries)
          if (entry.value == true) '${entry.key}',
    };

    final mappedRatings = mapGuardRatings(snapshot.ratings, nowWib: nowWib);

    final links = <ComplexLink>[
      for (final row in snapshot.links)
        if (row['id'] is String)
          ComplexLink(
            id: row['id'] as String,
            category: (row['category'] as String?) ?? 'whatsapp',
            title: (row['title'] as String?) ?? '',
            subtitle: row['subtitle'] as String?,
            targetValue: (row['target_value'] as String?) ?? '',
          ),
    ];

    EmergencyAlert? activeEmergency;
    for (final row in snapshot.emergencyAlerts) {
      final status = _parseEmergencyStatus(row['status'] as String?);
      if (status == EmergencyStatus.sent ||
          status == EmergencyStatus.guardResponding) {
        final hId = (row['house_id'] as String?) ?? '';
        final respGuardId = row['responding_guard_id'] as String?;
        activeEmergency = EmergencyAlert(
          id: (row['id'] as String?) ?? 'emg_live',
          houseId: hId,
          houseLabel: houseById[hId]?.displayLabel ?? 'Warga',
          triggeredAtWib: _parseTimestampWib(row['created_at']) ?? nowWib,
          status: status,
          incidentType: _parseEmergencyType(row['incident_type'] as String?),
          respondingGuardName: respGuardId == null
              ? null
              : guardById[respGuardId]?.fullName,
          respondedAtWib: _parseTimestampWib(row['responded_at']),
          resolutionNote: row['resolution_note'] as String?,
        );
        break;
      }
    }

    final auditLogs = <AuditLogEntry>[
      for (final row in snapshot.auditLogs)
        if (row['id'] is String)
          AuditLogEntry(
            id: row['id'] as String,
            occurredAtWib: _parseTimestampWib(row['created_at']) ?? nowWib,
            actorName: _auditActorName(row, userById),
            module: (row['module'] as String?) ?? 'sistem',
            action: (row['action'] as String?) ?? '',
            oldValue: row['old_value']?.toString() ?? '-',
            newValue: row['new_value']?.toString() ?? '-',
            actorUserId: row['actor_user_id'] as String?,
            targetTable: row['target_table'] as String?,
            targetId: row['target_id'] as String?,
            oldData: _auditData(row['old_value']),
            newData: _auditData(row['new_value']),
          ),
    ];

    final currentUser = UserAccount(
      id: profile.userId ?? (profile.isPosDevice ? 'pos_$complexId' : 'user'),
      complexId: complexId,
      fullName: profile.fullName,
      phone: profile.phone,
      email: profile.email,
      primaryRole: _parseAppRole(profile.primaryRole),
      houseIds: profile.houseIds,
      committeePositions: profile.committeeRoles
          .map(_parseCommitteePosition)
          .whereType<CommitteePosition>()
          .toList(),
      isApproved: profile.isApproved,
      whatsappReminderEnabled: profile.whatsappReminderEnabled,
      announcementPushEnabled: profile.announcementPushEnabled,
      auditorCanManage: snapshot.configurations['auditor_can_manage'] == true,
    );

    final checksByWatchId = <String, List<Map<String, dynamic>>>{};
    for (final row in snapshot.houseWatchChecks) {
      final wId = row['house_watch_id'] as String?;
      if (wId != null && wId.isNotEmpty) {
        checksByWatchId
            .putIfAbsent(wId, () => <Map<String, dynamic>>[])
            .add(row);
      }
    }
    final entrustedHouses = <EntrustedHouseEntry>[];
    for (final row in snapshot.houseWatches) {
      final id = row['id'] as String?;
      final houseId = row['house_id'] as String?;
      if (id == null || houseId == null) continue;
      final house = houseById[houseId];
      final submittedById = row['submitted_by'] as String?;
      final submitterName = submittedById == null
          ? null
          : _nonEmpty(userById[submittedById]?['full_name']);
      final ownerName =
          (house != null && house.residentNames.isNotEmpty
              ? house.residentNames.join(', ')
              : submitterName) ??
          'Warga';
      final watchChecks = checksByWatchId[id] ?? const <Map<String, dynamic>>[];
      Map<String, dynamic>? latestCheck;
      DateTime? latestCheckAt;
      for (final c in watchChecks) {
        final ts = _parseTimestampWib(c['checked_at']);
        if (latestCheck == null ||
            (ts != null &&
                (latestCheckAt == null || ts.isAfter(latestCheckAt)))) {
          latestCheck = c;
          latestCheckAt = ts;
        }
      }
      final latestGuardId = latestCheck?['guard_id'] as String?;
      entrustedHouses.add(
        EntrustedHouseEntry(
          id: id,
          houseId: houseId,
          houseLabel: house?.displayLabel ?? 'Rumah',
          ownerName: ownerName,
          startDateWib: _parseDateOnlyWib(row['start_date']) ?? nowWib,
          endDateWib: _parseDateOnlyWib(row['end_date']) ?? nowWib,
          status: HouseWatchStatus.fromServer(row['status'] as String?),
          emergencyContact: (row['emergency_contact'] as String?) ?? '',
          submittedByUserId: submittedById,
          lastCheckedAtWib: latestCheckAt,
          lastCheckedByGuardName: latestGuardId == null
              ? null
              : guardById[latestGuardId]?.fullName,
          notes: _nonEmpty(row['notes']),
          lastCheckPhotoUrl: _nonEmpty(latestCheck?['photo_url']),
          checkCount: watchChecks.length,
          completedAtWib: _parseTimestampWib(row['completed_at']),
          lastCheckSuspicious: latestCheck?['result'] == 'kejanggalan',
          lastCheckNote: _nonEmpty(latestCheck?['note']),
        ),
      );
    }

    final repo = KomplekRepository(
      config: config,
      billingEngine: const BillingEngine(),
      scheduleEngine: const ScheduleAndPatrolEngine(),
      financeEngine: const FinanceAndPayrollEngine(),
      pinAuthService: pinAuth,
      syncQueue:
          existingSyncQueue ?? OfflineSyncQueue(storage: offlineQueueStorage),
      mediaOcrService: mediaOcrService,
      locationService: locationService,
      currentUser: currentUser,
      demoAccounts: <UserAccount>[
        currentUser,
        ..._mapCommitteeMembers(snapshot.committeeMembers, currentUser),
      ],
      invites: _mapInvites(snapshot.invites),
      serverReadiness: snapshot.readiness.isEmpty
          ? null
          : ComplexReadiness.fromJson(snapshot.readiness),
      houses: houses,
      vehicles: vehicles,
      bankAccounts: bankAccounts,
      feeComponents: feeComponents,
      bills: bills,
      payments: payments,
      bankMutations: const <BankMutationEntry>[],
      guards: guards,
      shiftConfigs: shiftConfigs,
      shiftAssignments: shiftAssignments,
      attendances: attendances,
      shiftOffers: shiftOffers,
      checkpoints: checkpoints,
      patrolRounds: patrolRounds,
      extraActivities: extraActivities,
      pointLedger: pointLedger,
      guardRatings: mappedRatings.summaries,
      cashAdvances: cashAdvances,
      paidPayslipKeys: recordedPayslips.keys.toSet(),
      recordedPayslips: recordedPayslips,
      lockedRatingMonths: lockedRatingMonths,
      ratedHouseMonthAt: mappedRatings.ratedHouseMonthAt,
      patrolDisputes: mapPatrolDisputes(
        snapshot.patrolDisputes,
        guardById: guardById,
        userById: userById,
        nowWib: nowWib,
      ),
      paymentDisputes: mapPaymentDisputes(
        snapshot.paymentDisputes,
        payments: payments,
        userById: userById,
        nowWib: nowWib,
      ),
      publishedReports: mapPublishedReports(
        snapshot.publishedReports,
        userById: userById,
        nowWib: nowWib,
      ),
      reconciliations: mapReconciliations(
        snapshot.reconciliations,
        accounts: bankAccounts,
        userById: userById,
        nowWib: nowWib,
      ),
      transactions: transactions,
      complaints: complaints,
      announcements: announcements,
      links: links,
      guestVisits: const <GuestVisit>[],
      packages: const <PackageItem>[],
      logbookEntries: const <LogbookEntry>[],
      auditLogs: auditLogs,
      registrationRequests: registrationRequests,
      entrustedHouses: entrustedHouses,
      activeEmergencyAlert: activeEmergency,
      clock: effectiveClock,
      joinCode: profile.joinCode,
      isGuardPostDevice: profile.isPosDevice,
    );

    final effectiveActiveGuardId = profile.isPosDevice
        ? openAttendanceGuardId
        : (openAttendanceGuardId != null &&
                  openAttendanceGuardId == profile.guardId
              ? openAttendanceGuardId
              : null);
    if (profile.guardId != null || effectiveActiveGuardId != null) {
      repo.attachCloudSync(
        boundGuardId: profile.guardId,
        activeGuardId: effectiveActiveGuardId,
      );
    }
    // ML-11: data migrasi & status kunci data awal ikut dari server, supaya
    // setelah masuk ulang kunci setup awal tidak terbaca "belum dikunci".
    repo.applySlicePatch(
      legacySettings: LegacyMigrationSettings.fromConfigurations(
        snapshot.configurations,
      ),
      legacyDisputes: mapLegacyDisputes(snapshot.legacyDisputes),
      initialSetupLocked: _configIsTrue(
        snapshot.configurations['initial_setup_locked'],
      ),
    );
    if (currentUser.hasCommitteeRole && currentUser.houseIds.isEmpty) {
      repo.setAppMode(AppMode.pengurus);
    }

    return repo;
  }

  /// Applies a single [RemoteComplexSlice] (`TA-02`) IN-PLACE onto [repo]
  /// without re-fetching or overwriting unrelated slices.
  static void applySliceToRepository(
    KomplekRepository repo,
    RemoteComplexSlice slice,
  ) {
    final nowWib = repo.nowWib;
    final complexId = repo.config.complexId;
    final userById = _userByIdFromRepoAndRows(repo, slice.users);
    final houseById = <String, House>{for (final h in repo.houses) h.id: h};
    final guardById = <String, GuardProfile>{
      for (final g in repo.guards) g.id: g,
    };

    switch (slice.slice) {
      case SnapshotSlice.attendance:
        final rows = slice.attendances;
        if (rows == null) return;
        final mapped = _mapAttendances(
          attendanceRows: rows,
          patrolRounds: repo.patrolRounds,
          nowWib: nowWib,
        );
        repo.applySlicePatch(
          attendances: mapped.attendances,
          openAttendanceGuardId: mapped.openAttendanceGuardId,
          updateActiveGuardFromAttendance: true,
        );
      case SnapshotSlice.emergency:
        final rows = slice.emergencyAlerts;
        if (rows == null) return;
        final activeEmergency = _mapActiveEmergency(
          alertRows: rows,
          houseById: houseById,
          guardById: guardById,
          nowWib: nowWib,
        );
        repo.applySlicePatch(
          activeEmergencyAlert: activeEmergency,
          updateEmergency: true,
        );
      case SnapshotSlice.paymentsAndBills:
        final paymentRows = slice.payments;
        final billRows = slice.bills;
        final accountRows = slice.bankAccounts;
        final balanceRows = slice.accountBalances;
        final payments = paymentRows == null
            ? null
            : <PaymentSubmission>[
                for (final row in paymentRows)
                  if (row['id'] is String && row['house_id'] is String)
                    _mapPayment(
                      row: row,
                      complexId: complexId,
                      houseById: houseById,
                      userById: userById,
                      nowWib: nowWib,
                    ),
              ];
        final bills = billRows == null
            ? null
            : _mapBills(
                complexId: complexId,
                billRows: billRows,
                houses: repo.houses,
                feeComponents: repo.feeComponents,
                legacySettings: repo.legacySettings,
                nowWib: nowWib,
              );
        List<BankAccount>? bankAccounts;
        if (accountRows != null) {
          final existingById = <String, int>{
            for (final a in repo.bankAccounts) a.id: a.balanceIdr,
          };
          final serverBalanceByAccount = <String, int>{
            if (balanceRows != null)
              for (final row in balanceRows)
                if (row['bank_account_id'] is String)
                  row['bank_account_id'] as String:
                      (row['balance_idr'] as num?)?.toInt() ?? 0,
          };
          bankAccounts = <BankAccount>[
            for (final row in accountRows)
              if (row['id'] is String)
                BankAccount(
                  id: row['id'] as String,
                  complexId: complexId,
                  holderUserId: (row['holder_user_id'] as String?) ?? '',
                  bankName: (row['bank_name'] as String?) ?? 'Rekening Komplek',
                  accountNumberMasked:
                      (row['account_number_masked'] as String?) ?? '-',
                  holderName: (row['holder_name'] as String?) ?? 'Bendahara',
                  holderRoleLabel:
                      (row['holder_role_label'] as String?) ?? 'Bendahara',
                  balanceIdr:
                      serverBalanceByAccount[row['id'] as String] ??
                      existingById[row['id'] as String] ??
                      0,
                  isCashRegister: row['is_cash_register'] == true,
                  isActive: row['is_active'] != false,
                ),
          ];
        }
        repo.applySlicePatch(
          payments: payments,
          bills: bills,
          bankAccounts: bankAccounts,
          paymentDisputes: slice.paymentDisputes == null
              ? null
              : mapPaymentDisputes(
                  slice.paymentDisputes!,
                  payments: payments ?? repo.payments,
                  userById: userById,
                  nowWib: nowWib,
                ),
          houses: slice.houseCredits == null
              ? null
              : _withCredits(repo.houses, mapHouseCredits(slice.houseCredits!)),
          legacyDisputes: slice.legacyDisputes == null
              ? null
              : mapLegacyDisputes(slice.legacyDisputes!),
        );
      case SnapshotSlice.finance:
        final txRows = slice.transactions ?? const <Map<String, dynamic>>[];
        final txDeltaByAccount = <String, int>{};
        final transactions = <TransactionEntry>[];
        for (final row in txRows) {
          final id = row['id'] as String?;
          final accId = row['bank_account_id'] as String?;
          if (id == null || accId == null) continue;
          if (row['rejected_at'] != null) continue;
          final type = _parseTxType(row['tx_type'] as String?);
          final amount = (row['amount_idr'] as num?)?.toInt() ?? 0;
          final inputBy = (row['input_by'] as String?) ?? '';
          final secondBy = row['second_approved_by'] as String?;
          final requiresSecond = row['requires_second_approval'] == true;
          if (!requiresSecond || secondBy != null) {
            final signed = switch (type) {
              TransactionType.income => amount,
              TransactionType.expense => -amount,
              TransactionType.adjustment => amount,
            };
            txDeltaByAccount[accId] = (txDeltaByAccount[accId] ?? 0) + signed;
          }
          transactions.add(
            TransactionEntry(
              id: id,
              complexId: complexId,
              bankAccountId: accId,
              type: type,
              category: (row['category'] as String?) ?? 'Umum',
              amountIdr: amount,
              txDateWib: _parseDateOnlyWib(row['tx_date']) ?? nowWib,
              description: (row['description'] as String?) ?? '',
              inputByUserId: inputBy,
              inputByName:
                  (userById[inputBy]?['full_name'] as String?) ?? 'Pengurus',
              hasReceiptPhoto: _nonEmpty(row['proof_url']) != null,
              receiptStoragePath: _nonEmpty(row['proof_url']),
              requiresSecondApproval: requiresSecond,
              secondApprovedByUserId: secondBy,
              secondApprovedByName: secondBy == null
                  ? null
                  : (userById[secondBy]?['full_name'] as String?),
              linkedFeeComponentId: row['linked_component_id'] as String?,
              reversesTransactionId: row['reverses_transaction_id'] as String?,
            ),
          );
        }
        final openingByAccount = <String, int>{
          if (slice.openingBalances != null)
            for (final ob in slice.openingBalances!)
              if (ob['bank_account_id'] is String)
                ob['bank_account_id'] as String:
                    (ob['amount_idr'] as num?)?.toInt() ?? 0,
        };
        final serverBalanceByAccount = <String, int>{
          if (slice.accountBalances != null)
            for (final row in slice.accountBalances!)
              if (row['bank_account_id'] is String)
                row['bank_account_id'] as String:
                    (row['balance_idr'] as num?)?.toInt() ?? 0,
        };
        final bankAccounts = slice.bankAccounts == null
            ? null
            : <BankAccount>[
                for (final row in slice.bankAccounts!)
                  if (row['id'] is String)
                    BankAccount(
                      id: row['id'] as String,
                      complexId: complexId,
                      holderUserId: (row['holder_user_id'] as String?) ?? '',
                      bankName:
                          (row['bank_name'] as String?) ?? 'Rekening Komplek',
                      accountNumberMasked:
                          (row['account_number_masked'] as String?) ?? '-',
                      holderName:
                          (row['holder_name'] as String?) ?? 'Bendahara',
                      holderRoleLabel:
                          (row['holder_role_label'] as String?) ?? 'Bendahara',
                      balanceIdr:
                          serverBalanceByAccount[row['id'] as String] ??
                          ((openingByAccount[row['id'] as String] ?? 0) +
                              (txDeltaByAccount[row['id'] as String] ?? 0)),
                      isCashRegister: row['is_cash_register'] == true,
                      isActive: row['is_active'] != false,
                    ),
              ];
        final feeComponents = slice.feeComponents == null
            ? null
            : _mapFeeComponents(
                complexId: complexId,
                compRows: slice.feeComponents!,
                rateRows: slice.feeRates ?? const <Map<String, dynamic>>[],
                nowWib: nowWib,
              );
        repo.applySlicePatch(
          transactions: slice.transactions == null ? null : transactions,
          bankAccounts: bankAccounts,
          feeComponents: feeComponents,
          publishedReports: slice.publishedReports == null
              ? null
              : mapPublishedReports(
                  slice.publishedReports!,
                  userById: userById,
                  nowWib: nowWib,
                ),
          reconciliations: slice.reconciliations == null
              ? null
              : mapReconciliations(
                  slice.reconciliations!,
                  accounts: bankAccounts ?? repo.bankAccounts,
                  userById: userById,
                  nowWib: nowWib,
                ),
        );
      case SnapshotSlice.patrol:
        final patrol = _mapPatrol(
          complexId: complexId,
          roundRows: slice.patrolRounds ?? const <Map<String, dynamic>>[],
          photoRows: slice.patrolPhotos ?? const <Map<String, dynamic>>[],
          extraRows: slice.extraActivities ?? const <Map<String, dynamic>>[],
          ledgerRows: slice.pointLedger ?? const <Map<String, dynamic>>[],
          nowWib: nowWib,
        );
        final ratings = slice.ratings == null
            ? null
            : mapGuardRatings(slice.ratings!, nowWib: nowWib);
        repo.applySlicePatch(
          patrolRounds: slice.patrolRounds == null ? null : patrol.patrolRounds,
          extraActivities: slice.extraActivities == null
              ? null
              : patrol.extraActivities,
          pointLedger: slice.pointLedger == null ? null : patrol.pointLedger,
          patrolDisputes: slice.patrolDisputes == null
              ? null
              : mapPatrolDisputes(
                  slice.patrolDisputes!,
                  guardById: guardById,
                  userById: userById,
                  nowWib: nowWib,
                ),
          cashAdvances: slice.cashAdvances == null
              ? null
              : mapCashAdvances(slice.cashAdvances!),
          recordedPayslips: slice.payslips == null
              ? null
              : mapRecordedPayslips(
                  slice.payslips!,
                  guardById: guardById,
                  nowWib: nowWib,
                ),
          guardRatings: ratings?.summaries,
          ratedHouseMonthAt: ratings?.ratedHouseMonthAt,
        );
      case SnapshotSlice.residents:
        final houseRows = slice.houses;
        final hmRows = slice.houseMembers ?? const <Map<String, dynamic>>[];
        final reqRows = slice.registrationRequests;
        final mappedHouses = houseRows == null
            ? null
            : _mapHouses(
                complexId: complexId,
                houseRows: houseRows,
                houseMemberRows: hmRows,
                userById: userById,
                creditByHouse: slice.houseCredits == null
                    ? <String, int>{
                        for (final h in repo.houses) h.id: h.creditBalanceIdr,
                      }
                    : mapHouseCredits(slice.houseCredits!),
              );
        final updatedHouseById = mappedHouses == null
            ? houseById
            : <String, House>{for (final h in mappedHouses) h.id: h};
        final requests = reqRows == null
            ? null
            : <ResidentRegistrationRequest>[
                for (final row in reqRows)
                  if (row['id'] is String && row['status'] != 'cancelled')
                    _mapRegistrationRequest(
                      row: row,
                      userById: userById,
                      houseById: updatedHouseById,
                      nowWib: nowWib,
                    ),
              ];
        repo.applySlicePatch(
          houses: mappedHouses,
          registrationRequests: requests,
        );
      case SnapshotSlice.schedule:
        final schedule = _mapSchedule(
          complexId: complexId,
          shiftRows: slice.shifts ?? const <Map<String, dynamic>>[],
          assignmentRows:
              slice.shiftAssignments ?? const <Map<String, dynamic>>[],
          offerRows: slice.shiftOffers ?? const <Map<String, dynamic>>[],
          fallbackShiftConfigs: repo.shiftConfigs,
          nowWib: nowWib,
        );
        repo.applySlicePatch(
          shiftConfigs: slice.shifts == null ? null : schedule.shiftConfigs,
          shiftAssignments: slice.shiftAssignments == null
              ? null
              : schedule.assignments,
          shiftOffers: slice.shiftOffers == null ? null : schedule.offers,
        );
      case SnapshotSlice.governance:
        final config = slice.configurations == null
            ? null
            : _mapComplexConfig(
                complexId: complexId,
                complexName: repo.config.complexName,
                configurations: slice.configurations!,
              );
        final guards = slice.guards == null
            ? null
            : _mapGuards(
                complexId: complexId,
                guardRows: slice.guards!,
                guardRateRows:
                    slice.guardRates ?? const <Map<String, dynamic>>[],
                userById: userById,
                pinAuth: repo.pinAuthService,
                nowWib: nowWib,
              );
        final checkpoints = slice.checkpoints == null
            ? null
            : <Checkpoint>[
                for (final row in slice.checkpoints!)
                  if (row['id'] is String && row['is_active'] != false)
                    Checkpoint(
                      id: row['id'] as String,
                      complexId: complexId,
                      name: (row['name'] as String?) ?? 'Titik Patroli',
                      latitude: (row['latitude'] as num?)?.toDouble() ?? -6.2,
                      longitude:
                          (row['longitude'] as num?)?.toDouble() ?? 106.8,
                      radiusMeters:
                          (row['radius_meters'] as num?)?.toInt() ?? 30,
                      sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
                    ),
              ];
        final demoAccounts = slice.committeeMembers == null
            ? null
            : <UserAccount>[
                repo.currentUser,
                ..._mapCommitteeMembers(
                  slice.committeeMembers!,
                  repo.currentUser,
                ),
              ];
        final invites = slice.invites == null
            ? null
            : _mapInvites(slice.invites!);
        final readiness = slice.readiness;
        final lockedRatingMonths = slice.configurations == null
            ? null
            : <String>{
                if (slice.configurations!['locked_rating_months'] is Map)
                  for (final entry
                      in (slice.configurations!['locked_rating_months'] as Map)
                          .entries)
                    if (entry.value == true) '${entry.key}',
              };
        repo.applySlicePatch(
          config: config,
          guards: guards,
          checkpoints: checkpoints,
          demoAccounts: demoAccounts,
          invites: invites,
          serverReadiness: readiness == null || readiness.isEmpty
              ? null
              : ComplexReadiness.fromJson(readiness),
          updateServerReadiness: readiness != null && readiness.isNotEmpty,
          lockedRatingMonths: lockedRatingMonths,
          legacySettings: slice.configurations == null
              ? null
              : LegacyMigrationSettings.fromConfigurations(
                  slice.configurations!,
                ),
          initialSetupLocked: slice.configurations == null
              ? null
              : _configIsTrue(slice.configurations!['initial_setup_locked']),
        );
      case SnapshotSlice.houseWatch:
        if (slice.houseWatches == null) return;
        final watches = _mapEntrustedHouses(
          watchRows: slice.houseWatches!,
          checkRows: slice.houseWatchChecks ?? const <Map<String, dynamic>>[],
          houseById: houseById,
          guardById: guardById,
          userById: userById,
          nowWib: nowWib,
        );
        repo.applySlicePatch(entrustedHouses: watches);
      case SnapshotSlice.community:
        final community = _mapCommunity(
          complexId: complexId,
          announcementRows:
              slice.announcements ?? const <Map<String, dynamic>>[],
          complaintRows: slice.complaints ?? const <Map<String, dynamic>>[],
          historyRows: slice.complaintHistory ?? const <Map<String, dynamic>>[],
          linkRows: slice.links ?? const <Map<String, dynamic>>[],
          houseById: houseById,
          guards: repo.guards,
          userById: userById,
          nowWib: nowWib,
        );
        repo.applySlicePatch(
          announcements: slice.announcements == null
              ? null
              : community.announcements,
          complaints: slice.complaints == null ? null : community.complaints,
          links: slice.links == null ? null : community.links,
        );
    }
  }

  static Map<String, Map<String, dynamic>> _userByIdFromRepoAndRows(
    KomplekRepository repo,
    List<Map<String, dynamic>>? userRows,
  ) {
    final map = <String, Map<String, dynamic>>{
      repo.currentUser.id: <String, dynamic>{
        'id': repo.currentUser.id,
        'full_name': repo.currentUser.fullName,
        'phone': repo.currentUser.phone,
        'email': repo.currentUser.email,
      },
      for (final u in repo.demoAccounts)
        u.id: <String, dynamic>{
          'id': u.id,
          'full_name': u.fullName,
          'phone': u.phone,
          'email': u.email,
        },
      for (final g in repo.guards)
        g.userId: <String, dynamic>{
          'id': g.userId,
          'full_name': g.fullName,
          'phone': g.phone,
        },
    };
    if (userRows != null) {
      for (final u in userRows) {
        final id = u['id'];
        if (id is String) map[id] = u;
      }
    }
    return map;
  }

  static List<House> _mapHouses({
    required String complexId,
    required List<Map<String, dynamic>> houseRows,
    required List<Map<String, dynamic>> houseMemberRows,
    required Map<String, Map<String, dynamic>> userById,
    Map<String, int> creditByHouse = const <String, int>{},
  }) {
    final residentNamesByHouse = <String, List<String>>{};
    final residentTypesByHouse = _residentTypesByHouse(
      houseMemberRows,
      userById,
    );
    final leaseEndByHouse = <String, DateTime>{};
    final residentsByHouse = <String, List<HouseResident>>{};
    for (final hm in houseMemberRows) {
      if (hm['is_active'] == false) continue;
      final houseId = hm['house_id'] as String?;
      final userId = hm['user_id'] as String?;
      if (houseId == null || userId == null) continue;
      final fullName = (userById[userId]?['full_name'] as String?)?.trim();
      if (fullName != null && fullName.isNotEmpty) {
        residentNamesByHouse
            .putIfAbsent(houseId, () => <String>[])
            .add(fullName);
        final type = hm['member_type'] as String?;
        residentsByHouse
            .putIfAbsent(houseId, () => <HouseResident>[])
            .add(
              HouseResident(
                userId: userId,
                name: fullName,
                type: type == null ? null : _parseMemberType(type),
              ),
            );
      }
      final leaseEnd = _parseDateOnlyWib(hm['lease_end']);
      if (leaseEnd != null) {
        leaseEndByHouse[houseId] = leaseEnd;
      }
    }
    return <House>[
      for (final row in houseRows)
        if (row['id'] is String)
          House(
            id: row['id'] as String,
            complexId: complexId,
            block: ((row['block'] as String?) ?? 'A').trim(),
            number: ((row['number'] as String?) ?? '01').trim(),
            gang: ((row['gang'] as String?) ?? 'Utama').trim(),
            uniqueCode: (row['unique_code'] as num?)?.toInt() ?? 0,
            status: _parseHouseStatus(row['status'] as String?),
            vacantFeeMode: _parseVacantFeeMode(
              row['vacant_fee_mode'] as String?,
            ),
            heirProcess: row['heir_process'] == true,
            mergedIntoHouseId: row['merged_into_house_id'] as String?,
            agreementNote: row['agreement_note'] as String?,
            residentNames:
                residentNamesByHouse[row['id'] as String] ?? const <String>[],
            residentTypes:
                residentTypesByHouse[row['id'] as String] ??
                const <String, HouseMemberType>{},
            residents:
                residentsByHouse[row['id'] as String] ??
                const <HouseResident>[],
            isRegisteredInApp:
                (residentNamesByHouse[row['id'] as String] ?? const <String>[])
                    .isNotEmpty,
            leaseEndDateWib: leaseEndByHouse[row['id'] as String],
            creditBalanceIdr: creditByHouse[row['id'] as String] ?? 0,
          ),
    ];
  }

  static List<FeeComponent> _mapFeeComponents({
    required String complexId,
    required List<Map<String, dynamic>> compRows,
    required List<Map<String, dynamic>> rateRows,
    required DateTime nowWib,
  }) {
    final ratesByComponent = <String, List<FeeRate>>{};
    for (final row in rateRows) {
      final id = row['id'] as String?;
      final compId = row['component_id'] as String?;
      if (id == null || compId == null) continue;
      final month = _parseBillingMonth(row['effective_month'], nowWib);
      ratesByComponent
          .putIfAbsent(compId, () => <FeeRate>[])
          .add(
            FeeRate(
              id: id,
              componentId: compId,
              amountIdr: (row['amount_idr'] as num?)?.toInt() ?? 0,
              effectiveMonth: month,
            ),
          );
    }
    return <FeeComponent>[
      for (final row in compRows)
        if (row['id'] is String)
          FeeComponent(
            id: row['id'] as String,
            complexId: complexId,
            name: (row['name'] as String?) ?? 'Iuran',
            isRoutine: row['is_routine'] != false,
            billableStatuses: _parseBillableStatuses(row['billable_statuses']),
            rates: ratesByComponent[row['id'] as String] ?? const <FeeRate>[],
            startMonth: row['start_month'] == null
                ? null
                : _parseBillingMonth(row['start_month'], nowWib),
            installmentMonths: (row['installment_months'] as num?)?.toInt(),
            isSecurityComponent: ((row['name'] as String?) ?? '')
                .toLowerCase()
                .contains('keamanan'),
            isActive: row['is_active'] != false,
          ),
    ];
  }

  /// Riwayat keluhan diambil dari yang terbaru, tetapi ditampilkan berurutan.
  static List<Map<String, dynamic>> _oldestFirst(
    List<Map<String, dynamic>> rows,
  ) => List<Map<String, dynamic>>.of(rows)
    ..sort(
      (a, b) => (_parseTimestampWib(a['changed_at']) ?? DateTime(0)).compareTo(
        _parseTimestampWib(b['changed_at']) ?? DateTime(0),
      ),
    );

  /// Satu baris `bills` → [BillItem]. Dipakai snapshot penuh & delta agar
  /// kolom migrasi tunggakan lama (bill_origin, legacy_note, created_by)
  /// tidak hilang di salah satu jalur.
  static bool _configIsTrue(Object? v) => v == true || v == 'true';

  /// Rows of `legacy_bill_disputes` → [LegacyBillDispute] (ML-11).
  static List<LegacyBillDispute> mapLegacyDisputes(
    List<Map<String, dynamic>> rows,
  ) => <LegacyBillDispute>[
    for (final r in rows) ?LegacyBillDispute.fromJson(r),
  ];

  /// Sisa titipan (kelebihan bayar) per rumah.
  static Map<String, int> mapHouseCredits(List<Map<String, dynamic>> rows) {
    final credits = <String, int>{};
    for (final row in rows) {
      final houseId = row['house_id'];
      if (houseId is! String) continue;
      credits[houseId] =
          (credits[houseId] ?? 0) +
          ((row['remaining_idr'] as num?)?.toInt() ?? 0);
    }
    return credits;
  }

  static List<House> _withCredits(
    List<House> houses,
    Map<String, int> creditByHouse,
  ) => <House>[
    for (final h in houses)
      h.copyWith(creditBalanceIdr: creditByHouse[h.id] ?? 0),
  ];

  static String? _userName(
    Map<String, Map<String, dynamic>> userById,
    Object? userId,
  ) => userId is String ? _nonEmpty(userById[userId]?['full_name']) : null;

  static List<PatrolDispute> mapPatrolDisputes(
    List<Map<String, dynamic>> rows, {
    required Map<String, GuardProfile> guardById,
    required Map<String, Map<String, dynamic>> userById,
    required DateTime nowWib,
  }) => <PatrolDispute>[
    for (final row in rows)
      if (row['id'] is String && row['round_id'] is String)
        PatrolDispute(
          id: row['id'] as String,
          roundId: row['round_id'] as String,
          guardId: (row['guard_id'] as String?) ?? '',
          guardName: guardById[row['guard_id']]?.fullName ?? 'Satpam',
          reasonCategory: (row['reason_category'] as String?) ?? '',
          explanation: (row['explanation'] as String?) ?? '',
          submittedAtWib: _parseTimestampWib(row['created_at']) ?? nowWib,
          isApproved: row['is_approved'] as bool?,
          decidedByName: _userName(userById, row['decided_by']),
          decisionNote: _nonEmpty(row['decision_note']),
        ),
  ];

  static List<PaymentDispute> mapPaymentDisputes(
    List<Map<String, dynamic>> rows, {
    required List<PaymentSubmission> payments,
    required Map<String, Map<String, dynamic>> userById,
    required DateTime nowWib,
  }) {
    final paymentById = <String, PaymentSubmission>{
      for (final p in payments) p.id: p,
    };
    return <PaymentDispute>[
      for (final row in rows)
        if (row['id'] is String && row['payment_id'] is String)
          PaymentDispute(
            id: row['id'] as String,
            paymentId: row['payment_id'] as String,
            houseId: paymentById[row['payment_id']]?.houseId ?? '',
            houseLabel: paymentById[row['payment_id']]?.houseLabel ?? '-',
            reason: (row['reason'] as String?) ?? '',
            submittedAtWib: _parseTimestampWib(row['created_at']) ?? nowWib,
            status: switch (row['status']) {
              'resolved' => DisputeStatus.accepted,
              'rejected' => DisputeStatus.rejected,
              _ => DisputeStatus.pending,
            },
            decisionNote: _nonEmpty(row['decision_note']),
            decidedByName: _userName(userById, row['decided_by']),
          ),
    ];
  }

  static List<PublishedFinancialReport> mapPublishedReports(
    List<Map<String, dynamic>> rows, {
    required Map<String, Map<String, dynamic>> userById,
    required DateTime nowWib,
  }) => <PublishedFinancialReport>[
    for (final row in rows)
      if (row['id'] is String)
        PublishedFinancialReport(
          id: row['id'] as String,
          periodMonth: _parseBillingMonth(row['period_month'], nowWib),
          isAnnual: false,
          totalIncomeIdr: (row['total_income_idr'] as num?)?.toInt() ?? 0,
          totalExpenseIdr: (row['total_expense_idr'] as num?)?.toInt() ?? 0,
          endingBalanceIdr: (row['ending_balance_idr'] as num?)?.toInt() ?? 0,
          publishedAtWib: _parseTimestampWib(row['created_at']) ?? nowWib,
          publishedByName:
              _userName(userById, row['published_by']) ?? 'Pengurus',
          auditorCheckedBy: <String>[
            if (row['audited_by'] is String)
              _userName(userById, row['audited_by']) ?? 'Pemeriksa kas',
          ],
          notes: _nonEmpty(row['notes']),
        ),
  ];

  /// Hanya pencocokan terbaru per rekening, sama seperti yang tampil setelah
  /// pengurus mengirim pencocokan baru.
  static List<AccountReconciliation> mapReconciliations(
    List<Map<String, dynamic>> rows, {
    required List<BankAccount> accounts,
    required Map<String, Map<String, dynamic>> userById,
    required DateTime nowWib,
  }) {
    final accountById = <String, BankAccount>{
      for (final a in accounts) a.id: a,
    };
    final sorted = List<Map<String, dynamic>>.of(rows)
      ..sort(
        (a, b) =>
            '${b['created_at'] ?? ''}'.compareTo('${a['created_at'] ?? ''}'),
      );
    final seen = <String>{};
    return <AccountReconciliation>[
      for (final row in sorted)
        if (row['id'] is String &&
            accountById[row['bank_account_id']] != null &&
            seen.add(row['bank_account_id'] as String))
          () {
            final account = accountById[row['bank_account_id']]!;
            final statement =
                (row['statement_balance_idr'] as num?)?.toInt() ?? 0;
            return AccountReconciliation(
              id: row['id'] as String,
              periodMonth: BillingMonth.fromWib(
                _parseTimestampWib(row['created_at']) ?? nowWib,
              ),
              accountId: account.id,
              accountLabel: '${account.bankName} (${account.holderName})',
              bankStatementBalanceIdr: statement,
              appBalanceIdr:
                  (row['app_balance_idr'] as num?)?.toInt() ?? statement,
              hasPhysicalCashPhoto: _nonEmpty(row['photo_url']) != null,
              photoStoragePath: _nonEmpty(row['photo_url']),
              varianceNote: _nonEmpty(row['variance_note']),
              auditorCheckedBy: row['audited_by'] is String
                  ? _userName(userById, row['audited_by']) ?? 'Pemeriksa kas'
                  : null,
              checkedAtWib: _parseTimestampWib(row['audited_at']),
            );
          }(),
    ];
  }

  static List<CashAdvance> mapCashAdvances(
    List<Map<String, dynamic>> rows,
  ) => <CashAdvance>[
    for (final row in rows)
      if (row['id'] is String && row['status'] != 'rejected')
        CashAdvance(
          id: row['id'] as String,
          guardId: (row['guard_id'] as String?) ?? '',
          amountIdr: (row['amount_idr'] as num?)?.toInt() ?? 0,
          remainingIdr: (row['remaining_idr'] as num?)?.toInt() ?? 0,
          reason: (row['reason'] as String?) ?? '',
          isActive: row['status'] == 'active' || row['status'] == 'approved',
          approvedByUserId: row['approved_by'] as String?,
          secondApprovedByUserId: row['second_approved_by'] as String?,
        ),
  ];

  /// Slip gaji yang sudah dicatat dibayar di server, per `guardId_YYYY-MM`.
  static Map<String, Payslip> mapRecordedPayslips(
    List<Map<String, dynamic>> rows, {
    required Map<String, GuardProfile> guardById,
    required DateTime nowWib,
  }) {
    int idr(Map<String, dynamic> row, String key) =>
        (row[key] as num?)?.toInt() ?? 0;
    final slips = <String, Payslip>{};
    for (final row in rows) {
      final guardId = row['guard_id'];
      if (guardId is! String || row['period_month'] == null) continue;
      if (row['paid_transaction_id'] == null && row['is_locked'] != true) {
        continue;
      }
      final month = _parseBillingMonth(row['period_month'], nowWib);
      slips['${guardId}_${month.isoMonth}'] = Payslip(
        guardId: guardId,
        guardName: guardById[guardId]?.fullName ?? 'Satpam',
        shiftLabel: '',
        periodMonth: month,
        baseSalaryIdr: idr(row, 'base_salary_idr'),
        scheduledShifts: (row['scheduled_shifts'] as num?)?.toDouble() ?? 0,
        attendedShifts: (row['attended_shifts'] as num?)?.toDouble() ?? 0,
        proratedBaseIdr: idr(row, 'prorated_base_idr'),
        extraShiftsCount: 0,
        extraShiftsIdr: idr(row, 'extra_shifts_idr'),
        rawPoints: idr(row, 'raw_points'),
        ratingScore: 0,
        ratingMultiplier: (row['rating_multiplier'] as num?)?.toDouble() ?? 1,
        bonusIdr: idr(row, 'bonus_idr'),
        patrolDeductionAppliedIdr: idr(row, 'patrol_deduction_idr'),
        cashAdvanceDeductionIdr: idr(row, 'cash_advance_deduction_idr'),
        carryOverCashAdvanceIdr: 0,
        netPayIdr: idr(row, 'net_pay_idr'),
        isPaid: true,
      );
    }
    return slips;
  }

  /// Ringkasan nilai satpam per bulan dan rumah yang sudah menilai (AB-22).
  static ({
    List<GuardMonthlyRatingSummary> summaries,
    Map<String, DateTime> ratedHouseMonthAt,
  })
  mapGuardRatings(List<Map<String, dynamic>> rows, {required DateTime nowWib}) {
    final ratedHouseMonthAt = <String, DateTime>{};
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final month = _parseBillingMonth(row['period_month'], nowWib);
      final houseId = row['house_id'];
      if (houseId is String &&
          houseId.isNotEmpty &&
          row['is_coordinator_rating'] != true) {
        final at = _parseTimestampWib(row['created_at']) ?? nowWib;
        final key = '${houseId}_${month.isoMonth}';
        final prev = ratedHouseMonthAt[key];
        if (prev == null || at.isBefore(prev)) ratedHouseMonthAt[key] = at;
      }
      final guardId = row['guard_id'];
      if (guardId is String && guardId.isNotEmpty) {
        groups
            .putIfAbsent(
              '${guardId}_${month.isoMonth}',
              () => <Map<String, dynamic>>[],
            )
            .add(row);
      }
    }
    return (
      ratedHouseMonthAt: ratedHouseMonthAt,
      summaries: <GuardMonthlyRatingSummary>[
        for (final group in groups.values)
          () {
            final citizenStars = <int>[];
            final citizenComments = <String>[];
            // 0 = koordinator belum menilai, jangan diisi angka karangan.
            var coordinatorStars = 0.0;
            for (final r in group) {
              final s = (r['stars'] as num?)?.toDouble() ?? 0;
              final comment = (r['comment'] as String?)?.trim() ?? '';
              if (comment.isNotEmpty) citizenComments.add(comment);
              if (r['is_coordinator_rating'] == true) {
                coordinatorStars = s;
              } else if (r['is_counted'] == false) {
                // AB-22: nilai dari rumah yang baru disetujui (< 14 hari)
                // tersimpan, tetapi tidak dihitung untuk bonus satpam.
                continue;
              } else if (s > 0) {
                citizenStars.add(s.round().clamp(1, 5));
              }
            }
            return GuardMonthlyRatingSummary(
              guardId: group.first['guard_id'] as String,
              periodMonth: _parseBillingMonth(
                group.first['period_month'],
                nowWib,
              ),
              citizenStars: citizenStars,
              coordinatorStars: coordinatorStars,
              citizenComments: citizenComments,
            );
          }(),
      ],
    );
  }

  static BillItem mapBillRow(
    Map<String, dynamic> row, {
    required String complexId,
    required DateTime nowWib,
  }) {
    final note = (row['legacy_note'] as String?)?.trim();
    return BillItem(
      id: row['id'] as String,
      complexId: complexId,
      houseId: row['house_id'] as String,
      month: _parseBillingMonth(row['billing_month'], nowWib),
      componentId: (row['component_id'] as String?) ?? '',
      label: (row['item_label'] as String?) ?? 'Iuran',
      amountIdr: (row['amount_idr'] as num?)?.toInt() ?? 0,
      paidAmountIdr: (row['paid_amount_idr'] as num?)?.toInt() ?? 0,
      status: _parseBillStatus(row['status'] as String?),
      isRateHikeDiff: row['is_rate_hike_diff'] == true,
      origin: BillOrigin.fromApi(row['bill_origin'] as String?),
      legacyNote: note == null || note.isEmpty ? null : note,
      createdBy: row['created_by'] as String?,
    );
  }

  static List<BillItem> _mapBills({
    required String complexId,
    required List<Map<String, dynamic>> billRows,
    required List<House> houses,
    required List<FeeComponent> feeComponents,
    required LegacyMigrationSettings legacySettings,
    required DateTime nowWib,
  }) {
    var bills = <BillItem>[
      for (final row in billRows)
        if (row['id'] is String && row['house_id'] is String)
          mapBillRow(row, complexId: complexId, nowWib: nowWib),
    ];
    // If a newly created cloud complex already has houses & fee rates but the
    // monthly cron hasn't materialized `bills` yet, synthesize current/next month
    // preview bills cleanly via BillingEngine. Months before the app start month
    // are never billed by the server, so they get no preview either.
    if (bills.isEmpty && houses.isNotEmpty && feeComponents.isNotEmpty) {
      const billingEngine = BillingEngine();
      final currentMonth = BillingMonth.fromWib(nowWib);
      for (var i = 0; i < 2; i++) {
        final month = currentMonth.addMonths(i);
        if (legacySettings.isPreApp(month)) continue;
        bills = billingEngine.generateBillsForMonth(
          houses: houses,
          components: feeComponents,
          month: month,
          existingBills: bills,
        );
      }
    }
    return bills;
  }

  static List<GuardProfile> _mapGuards({
    required String complexId,
    required List<Map<String, dynamic>> guardRows,
    required List<Map<String, dynamic>> guardRateRows,
    required Map<String, Map<String, dynamic>> userById,
    required PinAuthService pinAuth,
    required DateTime nowWib,
  }) {
    final ratesByGuard = <String, List<GuardRate>>{};
    for (final row in guardRateRows) {
      final gId = row['guard_id'] as String?;
      if (gId == null) continue;
      ratesByGuard
          .putIfAbsent(gId, () => <GuardRate>[])
          .add(
            GuardRate(
              effectiveMonth: _parseBillingMonth(
                row['effective_month'],
                nowWib,
              ),
              baseSalaryIdr: (row['base_salary_idr'] as num?)?.toInt() ?? 0,
              reserveShiftRateIdr:
                  (row['reserve_shift_rate_idr'] as num?)?.toInt() ?? 100000,
            ),
          );
    }
    for (final rates in ratesByGuard.values) {
      rates.sort((a, b) => a.effectiveMonth.compareTo(b.effectiveMonth));
    }
    final guards = <GuardProfile>[];
    for (final row in guardRows) {
      final gId = row['id'] as String?;
      final uId = row['user_id'] as String?;
      if (gId == null || uId == null) continue;
      final uRow = userById[uId];
      final fullName = ((uRow?['full_name'] as String?) ?? 'Satpam').trim();
      final phone = ((uRow?['phone'] as String?) ?? '').trim();
      final rates = ratesByGuard[gId] ?? const <GuardRate>[];
      final lockedUntil = _parseTimestampUtc(row['pin_locked_until']);
      final failedAttempts = (row['failed_pin_attempts'] as num?)?.toInt() ?? 0;
      if ((lockedUntil != null && lockedUntil.isAfter(ServerClock.nowUtc())) ||
          failedAttempts >= PinAuthService.maxFailedAttempts) {
        pinAuth.lockGuardPin(gId);
      }
      guards.add(
        GuardProfile(
          id: gId,
          complexId: complexId,
          userId: uId,
          fullName: fullName,
          initials: _initialsFor(fullName),
          phone: phone,
          guardType: (row['guard_type'] as String?) == 'reserve'
              ? GuardType.reserve
              : GuardType.permanent,
          phoneMode: (row['phone_mode'] as String?) == 'personal'
              ? GuardPhoneMode.personal
              : GuardPhoneMode.postShared,
          // No rate yet: 0, so the committee sees "Gaji belum diatur"
          // instead of a made-up salary on the payslip.
          baseSalaryIdr: rates.lastOrNull?.baseSalaryIdr ?? 0,
          reserveShiftRateIdr: rates.lastOrNull?.reserveShiftRateIdr ?? 0,
          rateHistory: rates,
          joinDateWib: _parseDateOnlyWib(row['join_date']) ?? nowWib,
          endDateWib: _parseDateOnlyWib(row['end_date']),
          isActive: row['is_active'] != false,
          photoUrl: (row['photo_url'] as String?)?.trim(),
        ),
      );
    }
    return guards;
  }

  static ({
    List<ShiftConfig> shiftConfigs,
    List<ShiftAssignment> assignments,
    List<ShiftOffer> offers,
  })
  _mapSchedule({
    required String complexId,
    required List<Map<String, dynamic>> shiftRows,
    required List<Map<String, dynamic>> assignmentRows,
    required List<Map<String, dynamic>> offerRows,
    required List<ShiftConfig> fallbackShiftConfigs,
    required DateTime nowWib,
  }) {
    final shiftConfigById = <String, ShiftConfig>{};
    final shiftConfigs = <ShiftConfig>[];
    for (final row in shiftRows) {
      final sId = row['id'] as String?;
      if (sId == null) continue;
      final cfg = ShiftConfig(
        code: _parseShiftCode(row['code'] as String?),
        label: (row['label'] as String?) ?? 'Pagi',
        startHour: (row['start_hour'] as num?)?.toInt() ?? 6,
        endHour: (row['end_hour'] as num?)?.toInt() ?? 14,
      );
      shiftConfigById[sId] = cfg;
      if (row['is_active'] != false) shiftConfigs.add(cfg);
    }
    if (shiftConfigs.isEmpty) {
      shiftConfigs.addAll(
        fallbackShiftConfigs.isEmpty
            ? defaultShiftConfigs
            : fallbackShiftConfigs,
      );
    }
    final assignments = <ShiftAssignment>[
      for (final row in assignmentRows)
        if (row['id'] is String)
          ShiftAssignment(
            id: row['id'] as String,
            complexId: complexId,
            shiftDateWib: _parseDateOnlyWib(row['shift_date']) ?? nowWib,
            shiftConfig:
                shiftConfigById[(row['shift_id'] as String?) ?? ''] ??
                shiftConfigs.first,
            guardId: row['guard_id'] as String?,
            plannedGuardId: row['planned_guard_id'] as String?,
            isWeeklyOffSlot: row['is_weekly_off_slot'] == true,
            isPublished: row['is_published'] != false,
            acknowledged: row['acknowledged_at'] != null,
          ),
    ];
    final assignmentById = <String, ShiftAssignment>{
      for (final a in assignments) a.id: a,
    };
    final offers = <ShiftOffer>[
      for (final row in offerRows)
        if (row['id'] is String &&
            assignmentById[row['assignment_id'] as String? ?? ''] != null)
          () {
            final assign = assignmentById[row['assignment_id'] as String]!;
            return ShiftOffer(
              id: row['id'] as String,
              assignmentId: assign.id,
              shiftDateWib: assign.shiftDateWib,
              shiftConfig: assign.shiftConfig,
              reason: (row['reason'] as String?) ?? 'Butuh pengganti',
              status: _parseShiftOfferStatus(row['status'] as String?),
              claimedByGuardId: row['claimed_by_guard_id'] as String?,
              claimedAtWib: _parseTimestampWib(row['claimed_at']),
            );
          }(),
    ];
    return (
      shiftConfigs: shiftConfigs,
      assignments: assignments,
      offers: offers,
    );
  }

  static ({
    List<PatrolRound> patrolRounds,
    List<ExtraActivitySubmission> extraActivities,
    List<PointLedgerEntry> pointLedger,
  })
  _mapPatrol({
    required String complexId,
    required List<Map<String, dynamic>> roundRows,
    required List<Map<String, dynamic>> photoRows,
    required List<Map<String, dynamic>> extraRows,
    required List<Map<String, dynamic>> ledgerRows,
    required DateTime nowWib,
  }) {
    final photosByRound = <String, List<PatrolPhotoCapture>>{};
    for (final row in photoRows) {
      final roundId = row['round_id'] as String?;
      // NULL = "Keliling komplek" photo taken before any point was saved.
      final cpId =
          (row['checkpoint_id'] as String?) ??
          Checkpoint.wholeComplexId(complexId);
      final gId = row['guard_id'] as String?;
      if (roundId == null || gId == null) continue;
      photosByRound
          .putIfAbsent(roundId, () => <PatrolPhotoCapture>[])
          .add(
            PatrolPhotoCapture(
              clientOperationId:
                  (row['client_operation_id'] as String?) ??
                  (row['id'] as String?) ??
                  'op_${photosByRound.length}',
              roundId: roundId,
              checkpointId: cpId,
              guardId: gId,
              photoSha256: (row['photo_sha256'] as String?) ?? '',
              photoPerceptualSig: (row['photo_dhash'] as String?) ?? '',
              latitude: (row['latitude'] as num?)?.toDouble() ?? 0,
              longitude: (row['longitude'] as num?)?.toDouble() ?? 0,
              gpsAccuracyMeters:
                  (row['gps_accuracy_meters'] as num?)?.toDouble() ?? 10,
              isMockLocation: row['is_mock_location'] == true,
              clientCapturedAtWib:
                  _parseTimestampWib(row['client_captured_at']) ?? nowWib,
              deviceUptimeMs: (row['device_uptime_ms'] as num?)?.toInt(),
              isOfflineQueued: row['is_offline_queued'] == true,
              isFlagged: row['is_flagged'] == true,
              flagReason: row['flag_reason'] as String?,
              filePath: row['deleted_from_storage_at'] == null
                  ? (row['photo_url'] as String?)
                  : null,
            ),
          );
    }
    final patrolRounds = <PatrolRound>[
      for (final row in roundRows)
        if (row['id'] is String &&
            row['assignment_id'] is String &&
            row['guard_id'] is String)
          PatrolRound(
            id: row['id'] as String,
            assignmentId: row['assignment_id'] as String,
            guardId: row['guard_id'] as String,
            window: PatrolWindow(
              roundNumber: (row['round_number'] as num?)?.toInt() ?? 1,
              windowStartWib: _parseTimestampWib(row['window_start']) ?? nowWib,
              windowEndWib: _parseTimestampWib(row['window_end']) ?? nowWib,
              toleranceEndWib:
                  _parseTimestampWib(row['tolerance_end']) ?? nowWib,
            ),
            status: _parsePatrolRoundStatus(row['status'] as String?),
            photos:
                photosByRound[row['id'] as String] ??
                const <PatrolPhotoCapture>[],
            flagReason: row['manual_reason'] as String?,
            isPaperFallback: row['is_manual_coordinator_entry'] == true,
          ),
    ];
    final extraActivities = <ExtraActivitySubmission>[
      for (final row in extraRows)
        if (row['id'] is String)
          () {
            final beforePath = (row['before_photo_url'] as String?)?.trim();
            final afterPath = (row['after_photo_url'] as String?)?.trim();
            return ExtraActivitySubmission(
              id: row['id'] as String,
              guardId: (row['guard_id'] as String?) ?? '',
              activityType: (row['activity_type'] as String?) ?? '',
              activityDateWib:
                  _parseDateOnlyWib(row['activity_date']) ??
                  _parseTimestampWib(row['created_at']) ??
                  nowWib,
              pointsAwarded: (row['points_awarded'] as num?)?.toInt() ?? 5,
              notes: (row['notes'] as String?) ?? '',
              hasBeforeAndAfterPhotos:
                  (beforePath ?? '').isNotEmpty && (afterPath ?? '').isNotEmpty,
              beforePhotoPath: beforePath,
              afterPhotoPath: afterPath,
              status: _parseApprovalStatus(row['status'] as String?),
              approvedByUserId: row['approved_by'] as String?,
            );
          }(),
    ];
    final pointLedger = <PointLedgerEntry>[
      for (final row in ledgerRows)
        if (row['id'] is String)
          PointLedgerEntry(
            id: row['id'] as String,
            guardId: (row['guard_id'] as String?) ?? '',
            periodMonth: _parseBillingMonth(row['period_month'], nowWib),
            entryType: _parsePointEntryType(row['entry_type'] as String?),
            pointsDelta: (row['points_delta'] as num?)?.toInt() ?? 0,
            deductionIdr: (row['deduction_idr']) is num
                ? (row['deduction_idr'] as num).toInt()
                : 0,
            occurredAtWib: _parseTimestampWib(row['created_at']) ?? nowWib,
            description: (row['notes'] as String?) ?? '',
          ),
    ];
    return (
      patrolRounds: patrolRounds,
      extraActivities: extraActivities,
      pointLedger: pointLedger,
    );
  }

  static ({List<ShiftAttendance> attendances, String? openAttendanceGuardId})
  _mapAttendances({
    required List<Map<String, dynamic>> attendanceRows,
    required List<PatrolRound> patrolRounds,
    required DateTime nowWib,
  }) {
    // Dihitung per satpam: ronde satpam pertama tidak boleh menjadi poin
    // satpam yang menggantikannya di shift yang sama.
    final completedRounds = <String, int>{};
    for (final round in patrolRounds) {
      if (round.status == PatrolRoundStatus.valid ||
          round.status == PatrolRoundStatus.flagged) {
        final key = '${round.assignmentId}|${round.guardId}';
        completedRounds[key] = (completedRounds[key] ?? 0) + 1;
      }
    }
    final attendances = <ShiftAttendance>[];
    String? openAttendanceGuardId;
    for (final row in attendanceRows.reversed) {
      final attId = row['id'] as String?;
      final assignId = row['assignment_id'] as String?;
      final gId = row['guard_id'] as String?;
      if (attId == null || assignId == null || gId == null) continue;
      final hijackedAt = _parseTimestampWib(row['hijack_reported_at']);
      final logoutAt = _parseTimestampWib(row['logout_at']) ?? hijackedAt;
      if (logoutAt == null) {
        openAttendanceGuardId = gId;
      }
      attendances.add(
        ShiftAttendance(
          id: attId,
          assignmentId: assignId,
          guardId: gId,
          loginAtWib: _parseTimestampWib(row['login_at']) ?? nowWib,
          logoutAtWib: logoutAt,
          selfieCaptured: ((row['selfie_url'] as String?) ?? '')
              .trim()
              .isNotEmpty,
          selfieUrl: (row['selfie_url'] as String?)?.trim(),
          isSubstitute: row['is_substitute'] == true,
          isEmergencyWeb: row['is_emergency_web'] == true,
          shiftFraction: hijackedAt != null
              ? 0
              : (row['shift_fraction'] as num?)?.toDouble() ?? 1.0,
          completedRoundsCount: completedRounds['$assignId|$gId'] ?? 0,
        ),
      );
    }
    return (
      attendances: attendances,
      openAttendanceGuardId: openAttendanceGuardId,
    );
  }

  static EmergencyAlert? _mapActiveEmergency({
    required List<Map<String, dynamic>> alertRows,
    required Map<String, House> houseById,
    required Map<String, GuardProfile> guardById,
    required DateTime nowWib,
  }) {
    for (final row in alertRows) {
      final status = _parseEmergencyStatus(row['status'] as String?);
      if (status == EmergencyStatus.sent ||
          status == EmergencyStatus.guardResponding) {
        final hId = (row['house_id'] as String?) ?? '';
        final respGuardId = row['responding_guard_id'] as String?;
        return EmergencyAlert(
          id: (row['id'] as String?) ?? 'emg_live',
          houseId: hId,
          houseLabel: houseById[hId]?.displayLabel ?? 'Warga',
          triggeredAtWib: _parseTimestampWib(row['created_at']) ?? nowWib,
          status: status,
          incidentType: _parseEmergencyType(row['incident_type'] as String?),
          respondingGuardName: respGuardId == null
              ? null
              : guardById[respGuardId]?.fullName,
          respondedAtWib: _parseTimestampWib(row['responded_at']),
          resolutionNote: row['resolution_note'] as String?,
        );
      }
    }
    return null;
  }

  static List<EntrustedHouseEntry> _mapEntrustedHouses({
    required List<Map<String, dynamic>> watchRows,
    required List<Map<String, dynamic>> checkRows,
    required Map<String, House> houseById,
    required Map<String, GuardProfile> guardById,
    required Map<String, Map<String, dynamic>> userById,
    required DateTime nowWib,
  }) {
    final checksByWatchId = <String, List<Map<String, dynamic>>>{};
    for (final row in checkRows) {
      final wId = row['house_watch_id'] as String?;
      if (wId != null && wId.isNotEmpty) {
        checksByWatchId
            .putIfAbsent(wId, () => <Map<String, dynamic>>[])
            .add(row);
      }
    }
    final out = <EntrustedHouseEntry>[];
    for (final row in watchRows) {
      final id = row['id'] as String?;
      final houseId = row['house_id'] as String?;
      if (id == null || houseId == null) continue;
      final house = houseById[houseId];
      final submittedById = row['submitted_by'] as String?;
      final submitterName = submittedById == null
          ? null
          : _nonEmpty(userById[submittedById]?['full_name']);
      final ownerName =
          (house != null && house.residentNames.isNotEmpty
              ? house.residentNames.join(', ')
              : submitterName) ??
          'Warga';
      final watchChecks = checksByWatchId[id] ?? const <Map<String, dynamic>>[];
      Map<String, dynamic>? latestCheck;
      DateTime? latestCheckAt;
      for (final c in watchChecks) {
        final ts = _parseTimestampWib(c['checked_at']);
        if (latestCheck == null ||
            (ts != null &&
                (latestCheckAt == null || ts.isAfter(latestCheckAt)))) {
          latestCheck = c;
          latestCheckAt = ts;
        }
      }
      final latestGuardId = latestCheck?['guard_id'] as String?;
      out.add(
        EntrustedHouseEntry(
          id: id,
          houseId: houseId,
          houseLabel: house?.displayLabel ?? 'Rumah',
          ownerName: ownerName,
          startDateWib: _parseDateOnlyWib(row['start_date']) ?? nowWib,
          endDateWib: _parseDateOnlyWib(row['end_date']) ?? nowWib,
          status: HouseWatchStatus.fromServer(row['status'] as String?),
          emergencyContact: (row['emergency_contact'] as String?) ?? '',
          submittedByUserId: submittedById,
          lastCheckedAtWib: latestCheckAt,
          lastCheckedByGuardName: latestGuardId == null
              ? null
              : guardById[latestGuardId]?.fullName,
          notes: _nonEmpty(row['notes']),
          lastCheckPhotoUrl: _nonEmpty(latestCheck?['photo_url']),
          checkCount: watchChecks.length,
          completedAtWib: _parseTimestampWib(row['completed_at']),
          lastCheckSuspicious: latestCheck?['result'] == 'kejanggalan',
          lastCheckNote: _nonEmpty(latestCheck?['note']),
        ),
      );
    }
    return out;
  }

  static ({
    List<Announcement> announcements,
    List<Complaint> complaints,
    List<ComplexLink> links,
  })
  _mapCommunity({
    required String complexId,
    required List<Map<String, dynamic>> announcementRows,
    required List<Map<String, dynamic>> complaintRows,
    required List<Map<String, dynamic>> historyRows,
    required List<Map<String, dynamic>> linkRows,
    required Map<String, House> houseById,
    required List<GuardProfile> guards,
    required Map<String, Map<String, dynamic>> userById,
    required DateTime nowWib,
  }) {
    final announcements = <Announcement>[
      for (final row in announcementRows)
        if (row['id'] is String)
          Announcement(
            id: row['id'] as String,
            complexId: complexId,
            title: (row['title'] as String?) ?? '',
            body: (row['body'] as String?) ?? '',
            publishedAtWib: _parseTimestampWib(row['published_at']) ?? nowWib,
            publishedByName:
                (userById[(row['published_by'] as String?) ?? '']?['full_name']
                    as String?) ??
                'Pengurus',
            isImportant: row['is_important'] == true,
            hasSensitiveContent: row['has_sensitive_content'] == true,
            isHeld: row['is_held'] == true,
            version: (row['version'] as num?)?.toInt() ?? 1,
            eventAtWib: _parseTimestampWib(row['event_at']),
            targetBlocks: _stringList(row['target_blocks']),
            readHouseIds: _stringList(row['read_house_ids']).toSet(),
          ),
    ];
    final historyByComplaintId = <String, List<ComplaintHistoryItem>>{};
    for (final row in _oldestFirst(historyRows)) {
      final cid = row['complaint_id'];
      if (cid is! String || cid.isEmpty) continue;
      final changedBy = row['changed_by'] as String?;
      final actorUser = changedBy != null ? userById[changedBy] : null;
      final actorName =
          (actorUser?['full_name'] as String?)?.trim().isNotEmpty == true
          ? (actorUser!['full_name'] as String).trim()
          : 'Pengurus/Petugas';
      final item = ComplaintHistoryItem(
        status: _parseComplaintStatus(row['new_status'] as String?),
        actorName: actorName,
        atWib: _parseTimestampWib(row['changed_at']) ?? nowWib,
        note: (row['note'] as String?)?.trim() ?? '',
      );
      historyByComplaintId
          .putIfAbsent(cid, () => <ComplaintHistoryItem>[])
          .add(item);
    }
    final complaints = <Complaint>[
      for (final row in complaintRows)
        if (row['id'] is String)
          () {
            final complaintId = row['id'] as String;
            final houseId = (row['house_id'] as String?) ?? '';
            final house = houseById[houseId];
            final beforeUrl = (row['before_photo_url'] as String?)?.trim();
            final afterUrl = (row['after_photo_url'] as String?)?.trim();
            final assignedTo = (row['assigned_to'] as String?)?.trim();
            String? assignedGuardId;
            String? assignedName;
            if (assignedTo != null && assignedTo.isNotEmpty) {
              final matchedGuard = guards
                  .where((g) => g.userId == assignedTo || g.id == assignedTo)
                  .firstOrNull;
              assignedGuardId = matchedGuard?.id ?? assignedTo;
              assignedName = matchedGuard?.fullName;
              if (assignedName == null) {
                final userRow = userById[assignedTo];
                if (userRow != null) {
                  assignedName = (userRow['full_name'] as String?)?.trim();
                }
              }
            }
            return Complaint(
              id: complaintId,
              complexId: complexId,
              houseId: houseId,
              houseLabel: house?.displayLabel ?? '-',
              reporterUserId: (row['reporter_user_id'] as String?) ?? '',
              category: _parseComplaintCategory(row['category'] as String?),
              description: (row['description'] as String?) ?? '',
              isAnonymous: row['is_anonymous'] == true,
              status: _parseComplaintStatus(row['status'] as String?),
              createdAtWib: _parseTimestampWib(row['created_at']) ?? nowWib,
              locationLabel: row['location_label'] as String?,
              hasBeforePhoto: (beforeUrl ?? '').isNotEmpty,
              hasAfterPhoto: (afterUrl ?? '').isNotEmpty,
              beforePhotoPath: beforeUrl,
              afterPhotoPath: afterUrl,
              assignedGuardId: assignedGuardId,
              assignedGuardName: assignedName,
              history:
                  historyByComplaintId[complaintId] ??
                  const <ComplaintHistoryItem>[],
              beforePhotoModeration: PhotoModeration.fromServer(
                row['before_photo_status'],
              ),
              isHidden: row['is_hidden'] == true,
            );
          }(),
    ];
    final links = <ComplexLink>[
      for (final row in linkRows)
        if (row['id'] is String)
          ComplexLink(
            id: row['id'] as String,
            category: (row['category'] as String?) ?? 'whatsapp',
            title: (row['title'] as String?) ?? '',
            subtitle: row['subtitle'] as String?,
            targetValue: (row['target_value'] as String?) ?? '',
          ),
    ];
    return (announcements: announcements, complaints: complaints, links: links);
  }

  static ComplexConfig _mapComplexConfig({
    required String complexId,
    required String complexName,
    required Map<String, dynamic> configurations,
  }) {
    final merged = <String, dynamic>{
      'complexId': complexId,
      'complexName': complexName,
    };
    final rawRules = configurations['complex_config'];
    if (rawRules is Map) {
      merged.addAll(Map<String, dynamic>.from(rawRules));
      merged['complexId'] = complexId;
      merged['complexName'] = complexName;
    }
    final rawFlags = configurations['feature_flags'];
    if (rawFlags is Map) {
      merged['featureFlags'] = Map<String, dynamic>.from(rawFlags);
    }
    // F-11: reserved key, written only by set_auditor_can_manage.
    merged['auditorCanManage'] = configurations['auditor_can_manage'] == true;
    return ComplexConfig.fromJson(merged);
  }

  static ResidentRegistrationRequest _mapRegistrationRequest({
    required Map<String, dynamic> row,
    required Map<String, Map<String, dynamic>> userById,
    required Map<String, House> houseById,
    required DateTime nowWib,
  }) {
    final userId = (row['user_id'] as String?) ?? '';
    final userRow = userById[userId];
    final houseId = row['house_id'] as String?;
    final block = ((row['proposed_block'] as String?) ?? 'A').trim();
    final number = ((row['proposed_number'] as String?) ?? '01').trim();
    final house = houseId == null ? null : houseById[houseId];
    final reviewedBy = row['reviewed_by'] as String?;
    final tenantName = (row['tenant_name'] as String?)?.trim();
    final tenantPhone = (row['tenant_phone'] as String?)?.trim();
    final resolvedName = (tenantName != null && tenantName.isNotEmpty)
        ? '$tenantName (Penyewa)'
        : ((userRow?['full_name'] as String?) ?? 'Warga Baru').trim();
    final resolvedPhone = (tenantPhone != null && tenantPhone.isNotEmpty)
        ? tenantPhone
        : ((userRow?['phone'] as String?) ?? '').trim();
    return ResidentRegistrationRequest(
      id: row['id'] as String,
      requesterUserId: userId.isEmpty ? null : userId,
      fullName: resolvedName,
      phone: resolvedPhone,
      email: ((row['email'] as String?) ?? (userRow?['email'] as String?) ?? '')
          .trim(),
      houseRented:
          row['house_status'] == 'rented' || row['member_type'] == 'tenant',
      ownerConflict: row['owner_conflict'] == true,
      attemptCount: (row['attempt_count'] as num?)?.toInt() ?? 1,
      isOwnerInvited: row['is_owner_invited'] == true,
      leaseEndDateWib: _parseDateOnlyWib(row['lease_end_date']),
      houseId: house?.id ?? 'house_$block$number',
      houseLabel: house?.displayLabel ?? '$block-$number',
      memberType: _parseMemberType(row['member_type'] as String?),
      submittedAtWib: _parseTimestampWib(row['created_at']) ?? nowWib,
      isNewHouse: house == null,
      status: switch (row['status'] as String?) {
        'approved' => RegistrationStatus.approved,
        'rejected' => RegistrationStatus.rejected,
        _ => RegistrationStatus.pending,
      },
      reviewedByName: reviewedBy == null
          ? null
          : (userById[reviewedBy]?['full_name'] as String?),
      rejectionNote: row['rejection_note'] as String?,
    );
  }

  /// Maps a single `public.payments` row into a domain [PaymentSubmission].
  /// Exposed so per-house payment queries (`CI-08`) share the exact same
  /// mapping logic as full snapshot and incremental slice hydration.
  static PaymentSubmission mapPaymentRow({
    required Map<String, dynamic> row,
    required String complexId,
    required Map<String, House> houseById,
    required Map<String, Map<String, dynamic>> userById,
    required DateTime nowWib,
  }) => _mapPayment(
    row: row,
    complexId: complexId,
    houseById: houseById,
    userById: userById,
    nowWib: nowWib,
  );

  static PaymentSubmission _mapPayment({
    required Map<String, dynamic> row,
    required String complexId,
    required Map<String, House> houseById,
    required Map<String, Map<String, dynamic>> userById,
    required DateTime nowWib,
  }) {
    final houseId = row['house_id'] as String;
    final submittedBy = (row['submitted_by'] as String?) ?? '';
    final verifiedBy = row['verified_by'] as String?;
    final receiptNumber = _nonEmpty(row['receipt_number']);
    final receiverLabel = _nonEmpty(row['receiver_label']);
    final isCashPayment = row['is_cash_payment'] == true;
    final recordedByCommittee =
        row['recorded_by_committee'] == true ||
        isCashPayment ||
        (receiptNumber?.startsWith('TUNAI-') ?? false) ||
        (receiptNumber?.startsWith('TRF-MNL-') ?? false);
    final paymentChannel = PaymentChannel.fromApi(
      row['payment_channel'] as String?,
      isCashPayment: isCashPayment,
      recordedByCommittee: recordedByCommittee,
      receiptNumber: receiptNumber,
    );
    final rawMonths = row['billing_months'];
    final months = <BillingMonth>[
      if (rawMonths is List)
        for (final item in rawMonths) _parseBillingMonth(item, nowWib),
    ];
    final verifiedByName =
        (verifiedBy == null
            ? null
            : _nonEmpty(userById[verifiedBy]?['full_name'])) ??
        (recordedByCommittee ? receiverLabel : null);
    return PaymentSubmission(
      id: row['id'] as String,
      complexId: complexId,
      houseId: houseId,
      houseLabel: houseById[houseId]?.displayLabel ?? '-',
      submittedByUserId: submittedBy,
      submittedByName:
          (userById[submittedBy]?['full_name'] as String?) ??
          (recordedByCommittee ? (receiverLabel ?? 'Pengurus') : 'Warga'),
      bankAccountId: (row['bank_account_id'] as String?) ?? '',
      months: months.isEmpty
          ? <BillingMonth>[BillingMonth.fromWib(nowWib)]
          : months,
      baseAmountIdr: (row['base_amount_idr'] as num?)?.toInt() ?? 0,
      uniqueCodeIdr: (row['unique_code_idr'] as num?)?.toInt() ?? 0,
      totalTransferIdr: (row['total_transfer_idr'] as num?)?.toInt() ?? 0,
      submittedAtWib: _parseTimestampWib(row['created_at']) ?? nowWib,
      proofSha256: row['proof_sha256'] as String?,
      proofPerceptualSig: row['proof_dhash'] as String?,
      proofStoragePath: _nonEmpty(row['proof_url']),
      extraProofStoragePaths: <String>[
        if (row['extra_proof_urls'] case final List<dynamic> paths)
          for (final path in paths) ?_nonEmpty(path),
      ],
      proofCheckScore: (row['proof_check_score'] as num?)?.toInt(),
      proofCheckVerdict: row['proof_check_verdict'] as String?,
      proofCheckReasons: (row['proof_check_reasons'] as List?)
          ?.map((e) => e.toString())
          .toList(),
      bankReference: _nonEmpty(row['bank_reference']),
      ocrAmountIdr: (row['ocr_amount_idr'] as num?)?.toInt(),
      ocrDateText: row['ocr_date']?.toString(),
      ocrStatusLabel: row['ocr_status_keyword'] as String?,
      isFlaggedSuspicious: row['is_flagged_suspicious'] == true,
      suspiciousReason: row['suspicious_reason'] as String?,
      status: _parsePaymentStatus(row['status'] as String?),
      rejectionReason: _nonEmpty(row['rejection_reason']),
      verifiedByUserId: verifiedBy,
      verifiedByName: verifiedByName,
      verifiedAtWib: _parseTimestampWib(row['verified_at']),
      receiptNumber: receiptNumber,
      note: _nonEmpty(row['notes']),
      paymentChannel: paymentChannel,
      recordedByCommittee: recordedByCommittee,
      senderName: _nonEmpty(row['sender_name']),
      paidAtDateWib: _parseDateOnlyWib(row['paid_at_date']),
      receiverLabel: receiverLabel,
      reversalReason: _nonEmpty(row['reversal_reason']),
      duplicateReviewNote: _nonEmpty(row['duplicate_review_note']),
      duplicateOfPaymentId: _nonEmpty(row['duplicate_of_payment_id']),
      revisionLimitReset: row['revision_limit_reset_at'] != null,
    );
  }

  static String? _nonEmpty(Object? raw) {
    if (raw is! String) return null;
    final v = raw.trim();
    return v.isEmpty ? null : v;
  }

  static AppRole _parseAppRole(String? raw) => switch (raw) {
    'satpam' => AppRole.satpam,
    'admin_sistem' => AppRole.adminSistem,
    _ => AppRole.warga,
  };

  /// Other committee members, so the readiness card and the invite sheet
  /// know which positions are filled (Tahap 2.2).
  static List<UserAccount> _mapCommitteeMembers(
    List<Map<String, dynamic>> rows,
    UserAccount currentUser,
  ) {
    final out = <UserAccount>[];
    for (final row in rows) {
      final RemoteCommitteeMember member;
      try {
        member = RemoteCommitteeMember.fromJson(row);
      } on FormatException {
        continue;
      }
      if (member.userId == currentUser.id) continue;
      out.add(
        UserAccount(
          id: member.userId,
          complexId: currentUser.complexId,
          fullName: member.fullName,
          phone: member.phone,
          primaryRole: AppRole.warga,
          committeePositions: member.roleCodes
              .map(_parseCommitteePosition)
              .whereType<CommitteePosition>()
              .toList(),
          isApproved: member.hasHouse,
        ),
      );
    }
    return out;
  }

  static List<ComplexInvite> _mapInvites(List<Map<String, dynamic>> rows) {
    final out = <ComplexInvite>[];
    for (final row in rows) {
      final RemoteInviteRow r;
      try {
        r = RemoteInviteRow.fromJson(row);
      } on FormatException {
        continue;
      }
      out.add(r.toComplexInvite());
    }
    return out;
  }

  static CommitteePosition? _parseCommitteePosition(String raw) =>
      CommitteePosition.fromServerCode(raw);

  static HouseStatus _parseHouseStatus(String? raw) => switch (raw) {
    'rented' => HouseStatus.rented,
    'vacant' => HouseStatus.vacant,
    _ => HouseStatus.occupied,
  };

  static VacantFeeMode _parseVacantFeeMode(String? raw) => switch (raw) {
    'security_only' => VacantFeeMode.securityOnly,
    'full' => VacantFeeMode.full,
    _ => VacantFeeMode.exempt,
  };

  static Set<HouseStatus> _parseBillableStatuses(Object? raw) {
    if (raw is List && raw.isNotEmpty) {
      return <HouseStatus>{
        for (final item in raw) _parseHouseStatus(item?.toString()),
      };
    }
    return const <HouseStatus>{HouseStatus.occupied, HouseStatus.rented};
  }

  /// Status of each resident by house id and name. The name is the key the
  /// screens use, so a name shared by two statuses is left out, not guessed.
  static Map<String, Map<String, HouseMemberType>> _residentTypesByHouse(
    List<Map<String, dynamic>> memberRows,
    Map<String, Map<String, dynamic>> userById,
  ) {
    final seen = <String, Map<String, Set<HouseMemberType?>>>{};
    for (final hm in memberRows) {
      if (hm['is_active'] == false) continue;
      final houseId = hm['house_id'] as String?;
      final name = (userById[hm['user_id']]?['full_name'] as String?)?.trim();
      if (houseId == null || name == null || name.isEmpty) continue;
      final raw = hm['member_type'] as String?;
      seen
          .putIfAbsent(houseId, () => <String, Set<HouseMemberType?>>{})
          .putIfAbsent(name, () => <HouseMemberType?>{})
          .add(raw == null ? null : _parseMemberType(raw));
    }
    return <String, Map<String, HouseMemberType>>{
      for (final house in seen.entries)
        house.key: <String, HouseMemberType>{
          for (final person in house.value.entries)
            if (person.value.length == 1 && person.value.single != null)
              person.key: person.value.single!,
        },
    };
  }

  static HouseMemberType _parseMemberType(String? raw) => switch (raw) {
    'tenant' => HouseMemberType.tenant,
    'family' => HouseMemberType.family,
    'heir_representative' => HouseMemberType.heirRepresentative,
    _ => HouseMemberType.owner,
  };

  static BillStatus _parseBillStatus(String? raw) => switch (raw) {
    'pending_verification' => BillStatus.pendingVerification,
    'paid' => BillStatus.paid,
    'exempt' => BillStatus.exempt,
    _ => BillStatus.unpaid,
  };

  static PaymentStatus _parsePaymentStatus(String? raw) => switch (raw) {
    'approved' => PaymentStatus.approved,
    'rejected' => PaymentStatus.rejected,
    'underpaid' => PaymentStatus.underpaid,
    'reversed' => PaymentStatus.reversed,
    _ => PaymentStatus.pending,
  };

  static TransactionType _parseTxType(String? raw) => switch (raw) {
    'expense' => TransactionType.expense,
    'adjustment' => TransactionType.adjustment,
    _ => TransactionType.income,
  };

  static ShiftCode _parseShiftCode(String? raw) => switch (raw) {
    'siang' => ShiftCode.siang,
    'malam' => ShiftCode.malam,
    _ => ShiftCode.pagi,
  };

  static ShiftOfferStatus _parseShiftOfferStatus(String? raw) => switch (raw) {
    'claimed' => ShiftOfferStatus.claimed,
    'approved' => ShiftOfferStatus.approved,
    'cancelled' => ShiftOfferStatus.cancelled,
    _ => ShiftOfferStatus.open,
  };

  static PatrolRoundStatus _parsePatrolRoundStatus(String? raw) =>
      switch (raw) {
        'valid' => PatrolRoundStatus.valid,
        'missed' => PatrolRoundStatus.missed,
        'excused_incident' => PatrolRoundStatus.excusedIncident,
        'excused_weather' => PatrolRoundStatus.excusedWeather,
        'flagged' => PatrolRoundStatus.flagged,
        'disputed' => PatrolRoundStatus.disputed,
        _ => PatrolRoundStatus.open,
      };

  static ComplaintCategory _parseComplaintCategory(String? raw) {
    final lower = (raw ?? '').toLowerCase();
    if (lower.contains('lampu')) return ComplaintCategory.lampuJalan;
    if (lower.contains('sampah')) return ComplaintCategory.sampah;
    if (lower.contains('jalan')) return ComplaintCategory.jalanRusak;
    if (lower.contains('aman')) return ComplaintCategory.keamanan;
    return ComplaintCategory.lainnya;
  }

  static ComplaintStatus _parseComplaintStatus(String? raw) => switch (raw) {
    'in_progress' => ComplaintStatus.inProgress,
    'resolved' => ComplaintStatus.resolved,
    'rejected' => ComplaintStatus.rejected,
    _ => ComplaintStatus.received,
  };

  static EmergencyStatus _parseEmergencyStatus(String? raw) => switch (raw) {
    'guard_responding' => EmergencyStatus.guardResponding,
    'resolved' => EmergencyStatus.resolved,
    'false_alarm_cancelled' => EmergencyStatus.falseAlarmCancelled,
    _ => EmergencyStatus.sent,
  };

  static EmergencyType? _parseEmergencyType(String? raw) => switch (raw) {
    'maling' => EmergencyType.maling,
    'kebakaran' => EmergencyType.kebakaran,
    'medis' => EmergencyType.medis,
    'lainnya' => EmergencyType.lainnya,
    _ => null,
  };

  static String _initialsFor(String fullName) {
    final parts = fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'SP';
    if (parts.length == 1) {
      final w = parts.first.toUpperCase();
      return w.length >= 2 ? w.substring(0, 2) : w;
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  static BillingMonth _parseBillingMonth(Object? raw, DateTime fallbackWib) {
    final dt = _parseDateOnlyWib(raw);
    if (dt != null) return BillingMonth(dt.year, dt.month);
    return BillingMonth.fromWib(fallbackWib);
  }

  static DateTime? _parseDateOnlyWib(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    final parts = raw.trim().split('T').first.split('-');
    if (parts.length < 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return WibDateTime.wib(y, m, d);
  }

  static ApprovalStatus _parseApprovalStatus(String? raw) => switch (raw) {
    'approved' => ApprovalStatus.approved,
    'rejected' => ApprovalStatus.rejected,
    _ => ApprovalStatus.pending,
  };

  static PointEntryType _parsePointEntryType(String? raw) => switch (raw) {
    'patrol_complete' => PointEntryType.patrolComplete,
    'extra_activity' => PointEntryType.extraActivity,
    'missed_round' => PointEntryType.missedRound,
    _ => PointEntryType.adjustment,
  };

  /// 0119: label umum yang ditulis RPC lama ("Pengurus", "Ketua", ...) diganti
  /// nama orangnya bila akunnya dikenal.
  static const Set<String> _genericAuditActorLabels = <String>{
    'Pengurus',
    'Ketua',
    'Satpam/Pengurus',
    'Warga/Pengurus',
    'Pemilik/Pengurus',
  };

  static String _auditActorName(
    Map<String, dynamic> row,
    Map<String, Map<String, dynamic>> userById,
  ) {
    final label = (row['actor_label'] as String?)?.trim();
    final actorId = row['actor_user_id'] as String?;
    if (label == null || label.isEmpty) return 'Sistem';
    if (actorId != null && _genericAuditActorLabels.contains(label)) {
      final name = (userById[actorId]?['full_name'] as String?)?.trim();
      if (name != null && name.isNotEmpty) return name;
    }
    return label;
  }

  static Map<String, Object?>? _auditData(Object? raw) {
    if (raw is Map) {
      return <String, Object?>{
        for (final entry in raw.entries) entry.key.toString(): entry.value,
      };
    }
    return null;
  }

  static List<String> _stringList(Object? raw) =>
      raw is List ? raw.whereType<String>().toList() : const <String>[];

  static DateTime? _parseTimestampWib(Object? raw) {
    final utc = _parseTimestampUtc(raw);
    if (utc == null) return null;
    return WibDateTime.toWib(utc);
  }

  static DateTime? _parseTimestampUtc(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    return DateTime.tryParse(raw.trim())?.toUtc();
  }
}

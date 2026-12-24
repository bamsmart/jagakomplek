import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cached remote complex snapshot persisted locally so production cold starts
/// without internet immediately show the last real complex state instead of an
/// empty placeholder or demo dataset.
@immutable
class CachedCloudSnapshot {
  const CachedCloudSnapshot({
    required this.profile,
    required this.snapshot,
    required this.savedAtUtc,
  });

  final RemoteSessionProfile profile;
  final RemoteComplexSnapshot snapshot;
  final DateTime savedAtUtc;
}

class LocalSnapshotCache {
  const LocalSnapshotCache({this.storageKey = 'jk_cloud_snapshot_cache_v1'});

  final String storageKey;

  Future<void> save({
    required RemoteSessionProfile profile,
    required RemoteComplexSnapshot snapshot,
    String? authUid,
    DateTime? savedAtUtc,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = <String, dynamic>{
        'auth_uid': ?authUid,
        'saved_at_utc': (savedAtUtc ?? DateTime.now().toUtc())
            .toIso8601String(),
        'profile': <String, dynamic>{
          'has_active_complex': profile.hasActiveComplex,
          'complex_id': profile.complexId,
          'complex_name': profile.complexName,
          'join_code': profile.joinCode,
          'is_setup_locked': profile.isSetupLocked,
          'is_pos_device': profile.isPosDevice,
          'user_id': profile.userId,
          'full_name': profile.fullName,
          'phone': profile.phone,
          'email': profile.email,
          'primary_role': profile.primaryRole,
          'is_approved': profile.isApproved,
          'whatsapp_reminder_enabled': profile.whatsappReminderEnabled,
          'announcement_push_enabled': profile.announcementPushEnabled,
          'house_ids': profile.houseIds,
          'committee_roles': profile.committeeRoles,
          'guard_id': profile.guardId,
        },
        'snapshot': <String, dynamic>{
          'complex_id': snapshot.complexId,
          'houses': snapshot.houses,
          'registration_requests': snapshot.registrationRequests,
          'bank_accounts': snapshot.bankAccounts,
          'fee_components': snapshot.feeComponents,
          'guards': snapshot.guards,
          'checkpoints': snapshot.checkpoints,
          'announcements': snapshot.announcements,
          'complaints': snapshot.complaints,
          'configurations': snapshot.configurations,
          'users': snapshot.users,
          'house_members': snapshot.houseMembers,
          'fee_rates': snapshot.feeRates,
          'bills': snapshot.bills,
          'payments': snapshot.payments,
          'guard_rates': snapshot.guardRates,
          'shifts': snapshot.shifts,
          'shift_assignments': snapshot.shiftAssignments,
          'shift_offers': snapshot.shiftOffers,
          'attendances': snapshot.attendances,
          'patrol_rounds': snapshot.patrolRounds,
          'patrol_photos': snapshot.patrolPhotos,
          'transactions': snapshot.transactions,
          'opening_balances': snapshot.openingBalances,
          'links': snapshot.links,
          'emergency_alerts': snapshot.emergencyAlerts,
          'audit_logs': snapshot.auditLogs,
          'extra_activities': snapshot.extraActivities,
          'point_ledger': snapshot.pointLedger,
          'complaint_history': snapshot.complaintHistory,
          'vehicles': snapshot.vehicles,
          'cash_advances': snapshot.cashAdvances,
          'payslips': snapshot.payslips,
          'ratings': snapshot.ratings,
          'house_watches': snapshot.houseWatches,
          'legacy_bill_disputes': snapshot.legacyDisputes,
          'patrol_disputes': snapshot.patrolDisputes,
          'payment_disputes': snapshot.paymentDisputes,
          'published_reports': snapshot.publishedReports,
          'reconciliations': snapshot.reconciliations,
          'house_credits': snapshot.houseCredits,
          'house_watch_checks': snapshot.houseWatchChecks,
          'committee_members': snapshot.committeeMembers,
          'invites': snapshot.invites,
          'readiness': snapshot.readiness,
          'my_onboarding': snapshot.myOnboarding,
          'account_balances': snapshot.accountBalances,
        },
      };
      await prefs.setString(storageKey, jsonEncode(payload));
    } catch (err) {
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Local snapshot cache save failed: $safe');
    }
  }

  Future<CachedCloudSnapshot?> load({String? expectedAuthUid}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      if (expectedAuthUid != null) {
        final cachedUid = decoded['auth_uid'] as String?;
        if (cachedUid != null && cachedUid != expectedAuthUid) {
          return null;
        }
        if (cachedUid == null) return null;
      }
      final rawProfile = decoded['profile'];
      final rawSnap = decoded['snapshot'];
      if (rawProfile is! Map || rawSnap is! Map) return null;

      final profile = RemoteSessionProfile.fromJson(
        Map<String, dynamic>.from(rawProfile),
      );
      final snapMap = Map<String, dynamic>.from(rawSnap);
      final complexId =
          (snapMap['complex_id'] as String?) ?? profile.complexId ?? '';
      if (complexId.isEmpty) return null;

      List<Map<String, dynamic>> rows(String key) {
        final v = snapMap[key];
        if (v is! List) return const <Map<String, dynamic>>[];
        return v
            .whereType<Map<dynamic, dynamic>>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }

      final configs = snapMap['configurations'];
      final snapshot = RemoteComplexSnapshot(
        complexId: complexId,
        houses: rows('houses'),
        registrationRequests: rows('registration_requests'),
        bankAccounts: rows('bank_accounts'),
        feeComponents: rows('fee_components'),
        guards: rows('guards'),
        checkpoints: rows('checkpoints'),
        announcements: rows('announcements'),
        complaints: rows('complaints'),
        configurations: configs is Map
            ? Map<String, dynamic>.from(configs)
            : const <String, dynamic>{},
        users: rows('users'),
        houseMembers: rows('house_members'),
        feeRates: rows('fee_rates'),
        bills: rows('bills'),
        payments: rows('payments'),
        guardRates: rows('guard_rates'),
        shifts: rows('shifts'),
        shiftAssignments: rows('shift_assignments'),
        shiftOffers: rows('shift_offers'),
        attendances: rows('attendances'),
        patrolRounds: rows('patrol_rounds'),
        patrolPhotos: rows('patrol_photos'),
        transactions: rows('transactions'),
        openingBalances: rows('opening_balances'),
        links: rows('links'),
        emergencyAlerts: rows('emergency_alerts'),
        auditLogs: rows('audit_logs'),
        extraActivities: rows('extra_activities'),
        pointLedger: rows('point_ledger'),
        complaintHistory: rows('complaint_history'),
        vehicles: rows('vehicles'),
        cashAdvances: rows('cash_advances'),
        payslips: rows('payslips'),
        ratings: rows('ratings'),
        houseWatches: rows('house_watches'),
        houseWatchChecks: rows('house_watch_checks'),
        committeeMembers: rows('committee_members'),
        invites: rows('invites'),
        readiness: snapMap['readiness'] is Map
            ? Map<String, dynamic>.from(snapMap['readiness'] as Map)
            : const <String, dynamic>{},
        myOnboarding: snapMap['my_onboarding'] is Map
            ? Map<String, dynamic>.from(snapMap['my_onboarding'] as Map)
            : const <String, dynamic>{},
        accountBalances: rows('account_balances'),
        legacyDisputes: rows('legacy_bill_disputes'),
        patrolDisputes: rows('patrol_disputes'),
        paymentDisputes: rows('payment_disputes'),
        publishedReports: rows('published_reports'),
        reconciliations: rows('reconciliations'),
        houseCredits: rows('house_credits'),
      );

      final savedAt =
          DateTime.tryParse(
            (decoded['saved_at_utc'] as String?) ?? '',
          )?.toUtc() ??
          DateTime.now().toUtc();
      return CachedCloudSnapshot(
        profile: profile,
        snapshot: snapshot,
        savedAtUtc: savedAt,
      );
    } catch (err) {
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Local snapshot cache load failed: $safe');
      return null;
    }
  }

  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(storageKey);
    } catch (_) {
      // Ignore cleanup errors.
    }
  }
}

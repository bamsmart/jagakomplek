import 'package:flutter/foundation.dart';

enum AppRole { warga, satpam, adminSistem }

enum CommitteePosition {
  ketua,
  bendahara,
  koordinatorKeamanan,
  sekretaris,
  pemeriksaKas;

  /// Nama jabatan untuk ditampilkan ke pengguna.
  String get label => switch (this) {
    CommitteePosition.ketua => 'Ketua',
    CommitteePosition.bendahara => 'Bendahara',
    CommitteePosition.koordinatorKeamanan => 'Koordinator Keamanan',
    CommitteePosition.sekretaris => 'Sekretaris',
    CommitteePosition.pemeriksaKas => 'Pemeriksa Kas',
  };

  /// Kode jabatan di server (`committee_roles.code`).
  String get serverCode => switch (this) {
    CommitteePosition.ketua => 'ketua',
    CommitteePosition.bendahara => 'bendahara',
    CommitteePosition.koordinatorKeamanan => 'koordinator_keamanan',
    CommitteePosition.sekretaris => 'sekretaris',
    CommitteePosition.pemeriksaKas => 'pemeriksa_kas',
  };

  static CommitteePosition? fromServerCode(String? code) {
    for (final p in CommitteePosition.values) {
      if (p.serverCode == code) return p;
    }
    return null;
  }
}

enum AppMode { warga, pengurus }

enum HouseStatus {
  occupied,
  rented,
  vacant;

  /// Status rumah dalam bahasa sehari-hari.
  String get label => switch (this) {
    HouseStatus.occupied => 'Dihuni',
    HouseStatus.rented => 'Disewa',
    HouseStatus.vacant => 'Kosong',
  };
}

enum VacantFeeMode { securityOnly, exempt, full }

enum HouseMemberType {
  owner,
  tenant,
  family,
  heirRepresentative;

  /// Peran anggota rumah untuk ditampilkan.
  String get label => switch (this) {
    HouseMemberType.owner => 'Pemilik',
    HouseMemberType.tenant => 'Penyewa',
    HouseMemberType.family => 'Keluarga',
    HouseMemberType.heirRepresentative => 'Wakil ahli waris',
  };

  /// The value the server stores in `member_type`.
  String get serverCode => switch (this) {
    HouseMemberType.owner => 'owner',
    HouseMemberType.tenant => 'tenant',
    HouseMemberType.family => 'family',
    HouseMemberType.heirRepresentative => 'heir_representative',
  };
}

enum RegistrationStatus { pending, approved, rejected }

@immutable
class UserAccount {
  const UserAccount({
    required this.id,
    required this.complexId,
    required this.fullName,
    required this.phone,
    required this.primaryRole,
    this.email,
    this.houseIds = const <String>[],
    this.committeePositions = const <CommitteePosition>[],
    this.isApproved = true,
    this.whatsappReminderEnabled = true,
    this.announcementPushEnabled = true,
    this.auditorCanManage = false,
  });

  factory UserAccount.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {
        'id': final String id,
        'complexId': final String complexId,
        'fullName': final String fullName,
        'phone': final String phone,
      } =>
        UserAccount(
          id: id,
          complexId: complexId,
          fullName: fullName,
          phone: phone,
          email: json['email'] as String?,
          primaryRole: AppRole.values.byName(
            json['primaryRole'] as String? ?? 'warga',
          ),
          houseIds: (json['houseIds'] as List<dynamic>? ?? <dynamic>[])
              .cast<String>(),
          committeePositions:
              (json['committeePositions'] as List<dynamic>? ?? <dynamic>[])
                  .cast<String>()
                  .map(CommitteePosition.values.byName)
                  .toList(),
          isApproved: json['isApproved'] as bool? ?? true,
          whatsappReminderEnabled:
              json['whatsappReminderEnabled'] as bool? ?? true,
          announcementPushEnabled:
              json['announcementPushEnabled'] as bool? ?? true,
          auditorCanManage: json['auditorCanManage'] as bool? ?? false,
        ),
      _ => throw const FormatException('Payload UserAccount tidak valid'),
    };
  }

  final String id;
  final String complexId;
  final String fullName;
  final String phone;
  final String? email;
  final AppRole primaryRole;
  final List<String> houseIds;
  final List<CommitteePosition> committeePositions;
  final bool isApproved;
  final bool whatsappReminderEnabled;

  /// Pengumuman dikirim sebagai notifikasi ke HP (`0136`).
  final bool announcementPushEnabled;

  /// F-11: mirrors [ComplexConfig.auditorCanManage] for the active complex.
  final bool auditorCanManage;

  bool get hasCommitteeRole => committeePositions.isNotEmpty;
  bool get isAuditorOnly =>
      committeePositions.length == 1 &&
      committeePositions.first == CommitteePosition.pemeriksaKas;

  /// True when this account may only read pengurus data: Pemeriksa Kas while
  /// the complex has not enabled "pemeriksa kas ikut mengatur".
  bool get isReadOnlyCommittee => isAuditorOnly && !auditorCanManage;

  /// F-11: every pengurus (ketua, bendahara, koordinator keamanan, sekretaris)
  /// can manage every pengurus feature. Pemeriksa Kas joins them only when the
  /// complex turned on [auditorCanManage].
  bool get canManageCommitteeFeatures =>
      hasCommitteeRole && !isReadOnlyCommittee;
  bool get canVerifyPayments => canManageCommitteeFeatures;
  bool get canManageGuards => canManageCommitteeFeatures;

  UserAccount copyWith({
    String? fullName,
    String? phone,
    String? email,
    List<String>? houseIds,
    List<CommitteePosition>? committeePositions,
    bool? isApproved,
    bool? whatsappReminderEnabled,
    bool? announcementPushEnabled,
    bool? auditorCanManage,
  }) {
    return UserAccount(
      id: id,
      complexId: complexId,
      fullName: fullName ?? this.fullName,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      primaryRole: primaryRole,
      houseIds: houseIds ?? this.houseIds,
      committeePositions: committeePositions ?? this.committeePositions,
      isApproved: isApproved ?? this.isApproved,
      whatsappReminderEnabled:
          whatsappReminderEnabled ?? this.whatsappReminderEnabled,
      announcementPushEnabled:
          announcementPushEnabled ?? this.announcementPushEnabled,
      auditorCanManage: auditorCanManage ?? this.auditorCanManage,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'complexId': complexId,
    'fullName': fullName,
    'phone': phone,
    'email': email,
    'primaryRole': primaryRole.name,
    'houseIds': houseIds,
    'committeePositions': committeePositions.map((p) => p.name).toList(),
    'isApproved': isApproved,
    'whatsappReminderEnabled': whatsappReminderEnabled,
    'announcementPushEnabled': announcementPushEnabled,
    'auditorCanManage': auditorCanManage,
  };
}

@immutable
/// One active person in a house, as the committee sees it.
@immutable
class HouseResident {
  const HouseResident({required this.userId, required this.name, this.type});

  final String userId;
  final String name;
  final HouseMemberType? type;

  String get label => type == null ? name : '$name (${type!.label})';
}

/// The street name worth showing beside a house label. Null when there is none
/// or when it only repeats the block: "G" (or "Blok G") next to "G-3".
String? gangBesideHouse(String? gang, String houseLabel) {
  final name = gang?.trim() ?? '';
  if (name.isEmpty || name == '-') return null;
  final bare = name.toUpperCase().replaceFirst(
    RegExp(r'^(BLOK|BLOCK|GANG|GG\.?)\s+'),
    '',
  );
  final cut = houseLabel.lastIndexOf('-');
  final block = cut == -1 ? houseLabel : houseLabel.substring(0, cut);
  return bare == block.trim().toUpperCase() ? null : name;
}

class House {
  const House({
    required this.id,
    required this.complexId,
    required this.block,
    required this.number,
    required this.gang,
    required this.uniqueCode,
    required this.status,
    this.vacantFeeMode = VacantFeeMode.securityOnly,
    this.mergedIntoHouseId,
    this.heirProcess = false,
    this.creditBalanceIdr = 0,
    this.residentNames = const <String>[],
    this.residentTypes = const <String, HouseMemberType>{},
    this.residents = const <HouseResident>[],
    this.agreementNote,
    this.isRegisteredInApp = true,
    this.daysSinceLastOpen = 0,
    this.leaseEndDateWib,
  });

  final String id;
  final String complexId;
  final String block;
  final String number;
  final String gang;
  final int uniqueCode;
  final HouseStatus status;
  final VacantFeeMode vacantFeeMode;
  final String? mergedIntoHouseId;
  final bool heirProcess;

  /// Saldo titipan from overpayments, automatically applied to upcoming bills.
  final int creditBalanceIdr;
  final List<String> residentNames;

  /// Status per name in [residentNames]. A name is missing when its status is
  /// unknown, or when two people here share the name with different statuses.
  final Map<String, HouseMemberType> residentTypes;

  /// The same people with their account, from the server. Empty in the demo.
  final List<HouseResident> residents;
  final String? agreementNote;
  final bool isRegisteredInApp;
  final int daysSinceLastOpen;
  final DateTime? leaseEndDateWib;

  /// Names with their status, such as "Rina (Keluarga)".
  List<String> get residentLabels => <String>[
    for (final name in residentNames)
      if (residentTypes[name] case final type?)
        '$name (${type.label})'
      else
        name,
  ];

  String get displayLabel => '$block-$number';
  String get uniqueCodeFormatted => uniqueCode.toString().padLeft(3, '0');
  bool get isMergedChild => mergedIntoHouseId != null;

  House copyWith({
    String? block,
    String? number,
    String? gang,
    HouseStatus? status,
    VacantFeeMode? vacantFeeMode,
    String? mergedIntoHouseId,
    bool clearMergedIntoHouseId = false,
    bool? heirProcess,
    int? creditBalanceIdr,
    List<String>? residentNames,
    Map<String, HouseMemberType>? residentTypes,
    String? agreementNote,
    bool? isRegisteredInApp,
    DateTime? leaseEndDateWib,
  }) {
    return House(
      id: id,
      complexId: complexId,
      block: block ?? this.block,
      number: number ?? this.number,
      gang: gang ?? this.gang,
      uniqueCode: uniqueCode,
      status: status ?? this.status,
      vacantFeeMode: vacantFeeMode ?? this.vacantFeeMode,
      mergedIntoHouseId: clearMergedIntoHouseId
          ? null
          : (mergedIntoHouseId ?? this.mergedIntoHouseId),
      heirProcess: heirProcess ?? this.heirProcess,
      creditBalanceIdr: creditBalanceIdr ?? this.creditBalanceIdr,
      residentNames: residentNames ?? this.residentNames,
      residentTypes: residentTypes ?? this.residentTypes,
      residents: residents,
      agreementNote: agreementNote ?? this.agreementNote,
      isRegisteredInApp: isRegisteredInApp ?? this.isRegisteredInApp,
      daysSinceLastOpen: daysSinceLastOpen,
      leaseEndDateWib: leaseEndDateWib ?? this.leaseEndDateWib,
    );
  }
}

@immutable
class BankAccount {
  const BankAccount({
    required this.id,
    required this.complexId,
    required this.holderUserId,
    required this.bankName,
    required this.accountNumberMasked,
    required this.holderName,
    required this.holderRoleLabel,
    required this.balanceIdr,
    this.isCashRegister = false,
    this.isActive = true,
  });

  final String id;
  final String complexId;
  final String holderUserId;
  final String bankName;
  final String accountNumberMasked;
  final String holderName;
  final String holderRoleLabel;
  final int balanceIdr;
  final bool isCashRegister;
  final bool isActive;

  BankAccount copyWith({
    int? balanceIdr,
    bool? isActive,
    String? bankName,
    String? accountNumberMasked,
    String? holderName,
  }) {
    return BankAccount(
      id: id,
      complexId: complexId,
      holderUserId: holderUserId,
      bankName: bankName ?? this.bankName,
      accountNumberMasked: accountNumberMasked ?? this.accountNumberMasked,
      holderName: holderName ?? this.holderName,
      holderRoleLabel: holderRoleLabel,
      balanceIdr: balanceIdr ?? this.balanceIdr,
      isCashRegister: isCashRegister,
      isActive: isActive ?? this.isActive,
    );
  }
}

@immutable
class ResidentRegistrationRequest {
  const ResidentRegistrationRequest({
    required this.id,
    required this.fullName,
    required this.phone,
    required this.email,
    required this.houseId,
    required this.houseLabel,
    required this.memberType,
    required this.submittedAtWib,
    this.isOwnerInvited = false,
    this.isNewHouse = false,
    this.leaseEndDateWib,
    this.status = RegistrationStatus.pending,
    this.reviewedByName,
    this.rejectionNote,
    this.requesterUserId,
    this.houseRented = false,
    this.ownerConflict = false,
    this.attemptCount = 1,
  });

  final String id;

  /// AB-09: how many times this account registered here in the last 30 days.
  final int attemptCount;

  /// "Disewa" was chosen in the form (keputusan 3); "Dihuni" otherwise.
  final bool houseRented;

  /// Another active owner is already on this house (0021): the committee
  /// checks before approving.
  final bool ownerConflict;

  /// Account that submitted the request; a committee member never reviews
  /// their own house (server rule SELF_APPROVAL, 0018).
  final String? requesterUserId;
  final String fullName;
  final String phone;
  final String email;
  final String houseId;
  final String houseLabel;
  final HouseMemberType memberType;
  final DateTime submittedAtWib;
  final bool isOwnerInvited;

  /// The resident typed a block/number that is not in the house list yet; the
  /// house is created when a committee member approves.
  final bool isNewHouse;
  final DateTime? leaseEndDateWib;
  final RegistrationStatus status;
  final String? reviewedByName;
  final String? rejectionNote;

  ResidentRegistrationRequest copyWith({
    RegistrationStatus? status,
    String? reviewedByName,
    String? rejectionNote,
  }) {
    return ResidentRegistrationRequest(
      id: id,
      fullName: fullName,
      phone: phone,
      email: email,
      houseId: houseId,
      houseLabel: houseLabel,
      memberType: memberType,
      submittedAtWib: submittedAtWib,
      isOwnerInvited: isOwnerInvited,
      isNewHouse: isNewHouse,
      leaseEndDateWib: leaseEndDateWib,
      status: status ?? this.status,
      reviewedByName: reviewedByName ?? this.reviewedByName,
      rejectionNote: rejectionNote ?? this.rejectionNote,
      requesterUserId: requesterUserId,
      houseRented: houseRented,
      ownerConflict: ownerConflict,
      attemptCount: attemptCount,
    );
  }
}

@immutable
class VehicleInfo {
  const VehicleInfo({
    required this.id,
    required this.houseId,
    required this.plateNormalized,
    required this.vehicleType,
    required this.label,
  });

  final String id;
  final String houseId;
  final String plateNormalized;
  final String vehicleType; // Motor / Mobil
  final String label;
}

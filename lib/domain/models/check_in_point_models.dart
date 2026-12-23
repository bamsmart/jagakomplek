import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/result/app_result.dart';

int? _int(Object? v) => v is num ? v.round() : null;
DateTime? _utc(Object? v) => v is String ? DateTime.tryParse(v)?.toUtc() : null;

/// Titik absen satpam (0131) seperti yang dilihat pengurus.
@immutable
class CheckInPoint {
  const CheckInPoint({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.radiusMeters,
    this.updatedAtUtc,
    this.updatedByName,
  });

  factory CheckInPoint.fromJson(Map<String, dynamic> json) => CheckInPoint(
    id: json['id'] as String,
    name: json['name'] as String,
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    radiusMeters: (json['radius_m'] as num).round(),
    updatedAtUtc: _utc(json['updated_at']),
    updatedByName: json['updated_by_name'] as String?,
  );

  final String id;
  final String name;
  final double latitude;
  final double longitude;
  final int radiusMeters;
  final DateTime? updatedAtUtc;
  final String? updatedByName;
}

/// Hasil penilaian lokasi dari server. Aplikasi hanya menampilkannya; yang
/// memutuskan absen boleh atau tidak selalu server.
@immutable
class CheckInLocationResult {
  const CheckInLocationResult({
    required this.ok,
    required this.required,
    required this.code,
    this.message,
    this.checkId,
    this.pointName,
    this.distanceMeters,
  });

  factory CheckInLocationResult.fromJson(Map<String, dynamic> json) =>
      CheckInLocationResult(
        ok: json['ok'] == true,
        required: json['required'] == true,
        code: json['code'] as String? ?? '',
        message: json['message'] as String?,
        checkId: json['check_id'] as String?,
        pointName: json['point_name'] as String?,
        distanceMeters: _int(json['distance_m']),
      );

  /// Kode penolakan yang datang dari aturan titik absen.
  static const Set<String> rejectionCodes = <String>{
    'FAKE_GPS',
    'LOCATION_REQUIRED',
    'LOCATION_APP_OUTDATED',
    'OUTSIDE_CHECK_IN_POINT',
    'GPS_INACCURATE',
  };

  final bool ok;
  final bool required;
  final String code;
  final String? message;

  /// Nomor percobaan absen yang ditolak; dipakai untuk minta izin.
  final String? checkId;
  final String? pointName;
  final int? distanceMeters;

  bool get isFakeGps => code == 'FAKE_GPS';

  /// Lokasi palsu tidak bisa dimintakan izin (sama dengan aturan server).
  bool get canRequestPermit => !ok && !isFakeGps && checkId != null;
}

/// Absen masuk yang ditolak karena lokasi.
class CheckInLocationException extends AppException {
  CheckInLocationException(this.result)
    : super(
        code: result.code,
        message: result.message ?? 'Lokasi belum sesuai titik absen.',
      );

  final CheckInLocationResult result;
}

enum CheckInPermitStatus { pending, approved, rejected, expired }

/// Izin absen di luar titik milik satpam di HP ini.
@immutable
class CheckInPermit {
  const CheckInPermit({
    required this.id,
    required this.status,
    this.validUntilUtc,
  });

  static CheckInPermit? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final status = CheckInPermitStatus.values.asNameMap()[raw['status']];
    final id = raw['id'];
    if (status == null || id is! String) return null;
    return CheckInPermit(
      id: id,
      status: status,
      validUntilUtc: _utc(raw['valid_until']),
    );
  }

  final String id;
  final CheckInPermitStatus status;
  final DateTime? validUntilUtc;
}

/// Aturan titik absen seperti yang dilihat satpam: tanpa koordinat.
@immutable
class CheckInPointStatus {
  const CheckInPointStatus({
    required this.required,
    this.selfieEnabled = true,
    this.points = const <({String name, int radiusMeters})>[],
    this.check,
    this.permit,
  });

  factory CheckInPointStatus.fromJson(Map<String, dynamic> json) {
    final points = json['points'];
    final check = json['check'];
    return CheckInPointStatus(
      required: json['required'] == true,
      selfieEnabled: json['selfie_enabled'] != false,
      points: <({String name, int radiusMeters})>[
        if (points is List)
          for (final p in points.whereType<Map<dynamic, dynamic>>())
            (name: '${p['name']}', radiusMeters: _int(p['radius_m']) ?? 0),
      ],
      check: check is Map
          ? CheckInLocationResult.fromJson(Map<String, dynamic>.from(check))
          : null,
      permit: CheckInPermit.tryParse(json['permit']),
    );
  }

  final bool required;

  /// False bila pengurus mematikan pemeriksaan selfie.
  final bool selfieEnabled;
  final List<({String name, int radiusMeters})> points;
  final CheckInLocationResult? check;
  final CheckInPermit? permit;
}

/// Permintaan izin absen yang menunggu pengurus.
@immutable
class CheckInPermitRequest {
  const CheckInPermitRequest({
    required this.id,
    required this.guardName,
    required this.shiftLabel,
    required this.reason,
    required this.canDecide,
    this.pointName,
    this.distanceMeters,
    this.requestedAtUtc,
  });

  factory CheckInPermitRequest.fromJson(Map<String, dynamic> json) =>
      CheckInPermitRequest(
        id: json['id'] as String,
        guardName: json['guard_name'] as String? ?? '',
        shiftLabel: json['shift_label'] as String? ?? '',
        reason: json['reason'] as String? ?? '',
        canDecide: json['can_decide'] == true,
        pointName: json['point_name'] as String?,
        distanceMeters: _int(json['distance_m']),
        requestedAtUtc: _utc(json['requested_at']),
      );

  final String id;
  final String guardName;
  final String shiftLabel;
  final String reason;
  final bool canDecide;
  final String? pointName;
  final int? distanceMeters;
  final DateTime? requestedAtUtc;
}

/// Satu baris riwayat lokasi absen (diterima, dengan izin, atau ditolak).
@immutable
class CheckInLocationLog {
  const CheckInLocationLog({
    required this.id,
    required this.guardName,
    required this.code,
    this.shiftLabel,
    this.pointName,
    this.distanceMeters,
    this.accuracyMeters,
    this.createdAtUtc,
    this.permitReason,
    this.permitByName,
  });

  factory CheckInLocationLog.fromJson(Map<String, dynamic> json) =>
      CheckInLocationLog(
        id: json['id'] as String,
        guardName: json['guard_name'] as String? ?? '',
        code: json['code'] as String? ?? '',
        shiftLabel: json['shift_label'] as String?,
        pointName: json['point_name'] as String?,
        distanceMeters: _int(json['distance_m']),
        accuracyMeters: _int(json['accuracy_m']),
        createdAtUtc: _utc(json['created_at']),
        permitReason: json['permit_reason'] as String?,
        permitByName: json['permit_by'] as String?,
      );

  final String id;
  final String guardName;
  final String code;
  final String? shiftLabel;
  final String? pointName;
  final int? distanceMeters;
  final int? accuracyMeters;
  final DateTime? createdAtUtc;
  final String? permitReason;
  final String? permitByName;

  bool get isAccepted => code == 'OK';
  bool get isPermit => code == 'PERMIT';
}

/// "320 m" atau "1,2 km".
String formatMeters(num meters) => meters >= 1000
    ? '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km'
    : '${meters.ceil()} m';

/// Titik absen beserta dua aturan yang bisa dimatikan pengurus.
@immutable
class CheckInPointSettings {
  const CheckInPointSettings({
    required this.points,
    this.pointEnabled = true,
    this.selfieEnabled = true,
  });

  factory CheckInPointSettings.fromJson(Map<String, dynamic> json) =>
      CheckInPointSettings(
        points: <CheckInPoint>[
          for (final p in (json['points'] as List<dynamic>))
            CheckInPoint.fromJson(Map<String, dynamic>.from(p as Map)),
        ],
        pointEnabled: json['point_enabled'] != false,
        selfieEnabled: json['selfie_enabled'] != false,
      );

  final List<CheckInPoint> points;
  final bool pointEnabled;
  final bool selfieEnabled;
}

/// Aturan absen yang punya tombol nyala/mati; [code] dikenal server.
enum CheckInRule {
  point('titik'),
  selfie('selfie');

  const CheckInRule(this.code);

  final String code;
}

/// Tiket selfie absen dari server (0132): satu satpam, satu HP, satu absen.
@immutable
class CheckInSelfieTicket {
  const CheckInSelfieTicket({
    required this.id,
    required this.guardId,
    required this.issuedAtUtc,
  });

  /// Dibaca kembali setelah Android menutup aplikasi saat kamera terbuka.
  static CheckInSelfieTicket? decode(String? raw) {
    final parts = raw?.split('|') ?? const <String>[];
    if (parts.length != 3) return null;
    final issuedAt = DateTime.tryParse(parts[2]);
    if (issuedAt == null) return null;
    return CheckInSelfieTicket(
      id: parts[0],
      guardId: parts[1],
      issuedAtUtc: issuedAt.toUtc(),
    );
  }

  final String id;
  final String guardId;
  final DateTime issuedAtUtc;

  String encode() => '$id|$guardId|${issuedAtUtc.toIso8601String()}';
}

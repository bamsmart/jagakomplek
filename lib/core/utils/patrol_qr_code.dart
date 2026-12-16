import 'package:flutter/foundation.dart';

/// What a guard scanned or typed at a patrol point.
///
/// The sticker QR holds `jagakomplek:cp:<checkpoint-id>:<token>`. Under the
/// QR the committee prints an 8-letter backup code (first 8 letters of the
/// token) for when the camera cannot read the sticker. The server checks both.
@immutable
class PatrolQrCode {
  const PatrolQrCode._({required this.value, this.checkpointId});

  static const String _prefix = 'jagakomplek:cp:';
  static final RegExp _token = RegExp(r'^[0-9a-f]{64}$');
  static final RegExp _manual = RegExp(r'^[0-9A-F]{8}$');

  /// Text sent to the server as `p_qr_token`.
  final String value;

  /// Patrol point named in a scanned QR. Null for a typed backup code.
  final String? checkpointId;

  bool get isManualCode => checkpointId == null;

  /// Returns null when [raw] is neither a patrol QR nor a backup code.
  static PatrolQrCode? parse(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;
    final lower = text.toLowerCase();
    if (lower.startsWith(_prefix)) {
      final rest = lower.substring(_prefix.length);
      final sep = rest.lastIndexOf(':');
      if (sep <= 0) return null;
      final id = rest.substring(0, sep);
      final token = rest.substring(sep + 1);
      if (id.isEmpty || !_token.hasMatch(token)) return null;
      return PatrolQrCode._(value: lower, checkpointId: id);
    }
    final code = normalizeManualCode(text);
    if (_manual.hasMatch(code)) {
      return PatrolQrCode._(value: code);
    }
    return null;
  }

  /// Uppercase, spaces and dashes removed: " 3fa9-0c1b " -> "3FA90C1B".
  static String normalizeManualCode(String raw) =>
      raw.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();

  /// Backup code as printed: "3FA9-0C1B".
  static String formatManualCode(String code) {
    final c = normalizeManualCode(code);
    if (c.length != 8) return c;
    return '${c.substring(0, 4)}-${c.substring(4)}';
  }
}

/// One patrol point's sticker, for the committee to print.
@immutable
class CheckpointQrSticker {
  const CheckpointQrSticker({
    required this.checkpointId,
    required this.name,
    required this.qrPayload,
    required this.manualCode,
  });

  factory CheckpointQrSticker.fromJson(Map<String, dynamic> json) {
    return CheckpointQrSticker(
      checkpointId: (json['checkpoint_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      qrPayload: (json['qr_payload'] ?? '').toString(),
      manualCode: (json['manual_code'] ?? '').toString(),
    );
  }

  final String checkpointId;
  final String name;
  final String qrPayload;
  final String manualCode;
}

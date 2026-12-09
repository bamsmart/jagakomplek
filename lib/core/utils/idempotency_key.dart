import 'dart:math';

/// Collision-safe client ID and idempotency key generator for offline-first
/// writes (payments, patrol captures, expenses, complaints) before syncing to
/// Supabase / Firebase / Cloud Storage.
///
/// Combines UTC epoch milliseconds (base36), an in-process monotonic counter,
/// and 48 bits of cryptographic randomness so simultaneous writes across
/// devices or rapid retries on the same phone never collide.
final class IdempotencyKeyGenerator {
  const IdempotencyKeyGenerator._();

  static final Random _random = Random.secure();
  static int _sequence = 0;

  /// Generates a compact, URL- and storage-safe key such as
  /// `pay_m8x9k2_0001_a7f3c9d2e1b0`.
  static String next(String prefix) {
    final cleanPrefix = prefix.trim().toLowerCase().replaceAll(
          RegExp(r'[^a-z0-9]'),
          '',
        );
    final tag = cleanPrefix.isEmpty ? 'op' : cleanPrefix;
    final epoch = DateTime.now().toUtc().millisecondsSinceEpoch.toRadixString(
          36,
        );
    _sequence = (_sequence + 1) & 0xFFFF;
    final seq = _sequence.toRadixString(36).padLeft(4, '0');
    final hi = _random.nextInt(0x1000000).toRadixString(16).padLeft(6, '0');
    final lo = _random.nextInt(0x1000000).toRadixString(16).padLeft(6, '0');
    return '${tag}_${epoch}_${seq}_$hi$lo';
  }
}

import 'package:flutter/foundation.dart';

/// Pure Dart cryptographic SHA-256 + lightweight perceptual block signature
/// for detecting duplicate payment proofs & identical patrol photos offline.
///
/// Designed as top-level / static functions so heavy payloads can run inside `compute()`.
/// SHA-256 hex + 64-bit perceptual signature of one image.
typedef ImageSignatures = ({String sha256, String perceptualSig});

final class ImageHasher {
  const ImageHasher._();

  static const List<int> _k = <int>[
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];

  static int _rotr(int x, int n) =>
      ((x & 0xffffffff) >>> n) | ((x << (32 - n)) & 0xffffffff);

  /// Standard FIPS 180-4 SHA-256 hex digest.
  static String sha256Hex(Uint8List bytes) {
    final bitLength = bytes.length * 8;
    final paddedLength = ((bytes.length + 9 + 63) ~/ 64) * 64;
    final padded = Uint8List(paddedLength)..setRange(0, bytes.length, bytes);
    padded[bytes.length] = 0x80;

    final dataView = ByteData.view(padded.buffer);
    dataView.setUint32(
      paddedLength - 8,
      (bitLength ~/ 0x100000000) & 0xffffffff,
    );
    dataView.setUint32(paddedLength - 4, bitLength & 0xffffffff);

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final w = List<int>.filled(64, 0);
    for (var offset = 0; offset < paddedLength; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = dataView.getUint32(offset + i * 4);
      }
      for (var i = 16; i < 64; i++) {
        final s0 =
            _rotr(w[i - 15], 7) ^
            _rotr(w[i - 15], 18) ^
            ((w[i - 15] & 0xffffffff) >>> 3);
        final s1 =
            _rotr(w[i - 2], 17) ^
            _rotr(w[i - 2], 19) ^
            ((w[i - 2] & 0xffffffff) >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (var i = 0; i < 64; i++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ ((~e) & g);
        final temp1 = (h + s1 + ch + _k[i] + w[i]) & 0xffffffff;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    String toHex(int v) => (v & 0xffffffff).toRadixString(16).padLeft(8, '0');
    return '${toHex(h0)}${toHex(h1)}${toHex(h2)}${toHex(h3)}${toHex(h4)}${toHex(h5)}${toHex(h6)}${toHex(h7)}';
  }

  /// Computes a 64-bit difference/bucket signature over decoded/raw bytes so
  /// near-identical or minimally cropped photos can be flagged fast.
  static String perceptualSignatureHex(Uint8List bytes) {
    if (bytes.isEmpty) return '0000000000000000';
    final buckets = List<int>.filled(65, 0);
    final counts = List<int>.filled(65, 0);
    for (var i = 0; i < bytes.length; i++) {
      final bucket = (i * 65) ~/ bytes.length;
      buckets[bucket] += bytes[i];
      counts[bucket] += 1;
    }

    var high = 0;
    var low = 0;
    for (var i = 0; i < 64; i++) {
      final a = counts[i] == 0 ? 0 : buckets[i] / counts[i];
      final b = counts[i + 1] == 0 ? 0 : buckets[i + 1] / counts[i + 1];
      if (a > b) {
        if (i < 32) {
          high |= 1 << i;
        } else {
          low |= 1 << (i - 32);
        }
      }
    }
    return '${(high & 0xffffffff).toRadixString(16).padLeft(8, '0')}${(low & 0xffffffff).toRadixString(16).padLeft(8, '0')}';
  }

  /// Hamming distance between two 16-hex-char (64-bit) perceptual signatures.
  static int hammingDistance(String hexA, String hexB) {
    if (hexA.length != 16 || hexB.length != 16) return 64;
    var dist = 0;
    for (var offset = 0; offset < 16; offset += 8) {
      final a = int.tryParse(hexA.substring(offset, offset + 8), radix: 16);
      final b = int.tryParse(hexB.substring(offset, offset + 8), radix: 16);
      if (a == null || b == null) return 64;
      var xor = a ^ b;
      while (xor != 0) {
        dist += xor & 1;
        xor = xor >>> 1;
      }
    }
    return dist;
  }

  /// Returns `true` when two images are identical or near-identical (`hammingDistance <= maxBits`).
  static bool isNearDuplicate({
    required String shaA,
    required String sigA,
    required String shaB,
    required String sigB,
    int maxHammingBits = 5,
  }) {
    if (shaA == shaB) return true;
    return hammingDistance(sigA, sigB) <= maxHammingBits;
  }

  /// Below this size the isolate hop (±5–15 ms on low-end phones) costs more
  /// than hashing on the UI thread.
  static const int isolateThresholdBytes = 64 * 1024;

  /// Hashes a photo off the UI thread (audit #19): SHA-256 of a 300–500 KB
  /// patrol photo or payment proof takes ±10–30 ms on a 2 GB RAM phone, enough
  /// to drop frames during the capture animation. Web has no isolates, and
  /// tiny buffers are cheaper inline, so both stay synchronous.
  static Future<ImageSignatures> computeSignatures(Uint8List bytes) async {
    if (kIsWeb || bytes.length < isolateThresholdBytes) {
      return computeSignaturesSync(bytes);
    }
    return compute(computeSignaturesSync, bytes);
  }

  /// Synchronous variant used by tests, small buffers and web.
  static ImageSignatures computeSignaturesSync(Uint8List bytes) {
    return (
      sha256: sha256Hex(bytes),
      perceptualSig: perceptualSignatureHex(bytes),
    );
  }
}

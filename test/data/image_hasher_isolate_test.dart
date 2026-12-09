import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';

/// Audit #19: hash foto besar dihitung di isolate dengan hasil yang sama
/// persis dengan hitungan di thread UI.
void main() {
  Uint8List bytesOf(int length) =>
      Uint8List.fromList(List<int>.generate(length, (i) => (i * 31) & 0xff));

  test(
    'foto besar (> 64 KB) lewat isolate, hasil sama dengan sinkron',
    () async {
      final photo = bytesOf(400 * 1024);
      final viaIsolate = await ImageHasher.computeSignatures(photo);
      final inline = ImageHasher.computeSignaturesSync(photo);
      expect(viaIsolate.sha256, inline.sha256);
      expect(viaIsolate.perceptualSig, inline.perceptualSig);
      expect(viaIsolate.sha256, ImageHasher.sha256Hex(photo));
    },
  );

  test('buffer kecil tetap dihitung langsung', () async {
    final small = bytesOf(1024);
    final result = await ImageHasher.computeSignatures(small);
    expect(result.sha256, ImageHasher.sha256Hex(small));
    expect(result.perceptualSig, ImageHasher.perceptualSignatureHex(small));
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/meaningful_text.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';

void main() {
  group('Laporan sah tidak boleh ditolak', () {
    for (final text in <String>[
      'PJU mati',
      'Got mampet',
      'PJU mati dpn G-3',
      'jln rsk dpn rmh',
      'lmpu jln mti dr kmrn',
      'lmpu mti dpn rmh gk prnh dbenerin',
      'AC pos rusak',
      'Ada maling!!!',
      'MALING MALING MALING',
      'tolooooong ada maliiiing',
      'banjirrrrr',
      'kebakaran',
      'KEBAKARAN DI G-3',
      'dalane rusak nggronjal',
      'got mampet mambu banger',
      'lampune mati wiwit wingi bengi',
      'uwuh numpuk ngarep omah',
      'ndang ditiliki satpame',
      'seueur runtah di payuneun bumi',
      'lampu jalan pareum ti kamari',
      'caina teu ngocor euy',
      'jalanan pade ancur, kagak bener2',
      'aer PAM kagak ngalir',
      'Pak Schwarzenegger parkir sembarangan',
      'Bu Ngatiyem buang sampah',
      'Mbak Ndari kehilangan motor',
      'Pak Hqzwrtk parkir di depan',
      'Rmh G3 bocor',
      'WC umum mampet',
      'CCTV mati',
      'CCTV RT 05 rusak',
      'street light broken',
      'water leaking badly',
      'dog barking all night',
      'mhn dibantu pak trmksh',
      'gerbang gk bs dibuka',
      'genteng pos bocor',
      'listrik njeglek',
      'angkot ngetem dpn komplek',
      'tes lampu jalan, masih mati',
      'hahaha satpamnya tidur',
      'ꦭꦩ꧀ꦥꦸ ꦩꦠꦶ ꦧꦼꦔꦶ',
      '路灯坏了请修理一下谢谢',
      'Lampu jalan mati 😡😡',
      'Kucing mati di selokan bau bgt',
      'wifi pos trouble',
      'spbu bocor bensin',
      'Bpk2 ribut',
      'ngebut trs motornya',
    ]) {
      test(text, () => expect(MeaningfulText.isGibberish(text), isFalse));
    }
  });

  group('Teks asal ketik ditolak', () {
    for (final text in <String>[
      'Uugghjjyh vvgvvh',
      'asdfghjkl',
      'asdasd asdasd',
      'qwerty qwerty',
      'aaaaaaaaaa',
      'aaaa bbbb cccc',
      'hahahahaha',
      'wkwkwkwkwk',
      'wkwk wkwk haha',
      '..........',
      '1234567890',
      '081234567890',
      'tes tes tes',
      'test 123456',
      'testing aja',
      'hjk lkj fgh',
      '😀😀😀😀😀😀😀😀😀😀',
      'kjhsdf kjhwer ksjdhf',
      'hhhhhhh jjjjj',
      'zxcvbnm zxcv',
    ]) {
      test(text, () => expect(MeaningfulText.isGibberish(text), isTrue));
    }
  });

  test('keluhan asal ketik tidak masuk daftar, yang jelas tetap masuk', () {
    final repo = KomplekRepository.createPilotDemo();
    final before = repo.complaints.length;

    final rejected = repo.submitComplaint(
      category: ComplaintCategory.lainnya,
      description: 'Uugghjjyh vvgvvh',
      isAnonymous: false,
    );
    expect(rejected.errorOrNull?.code, 'UNCLEAR_COMPLAINT');
    expect(repo.complaints.length, before);

    final accepted = repo.submitComplaint(
      category: ComplaintCategory.lampuJalan,
      description: 'PJU mati dpn blok B',
      isAnonymous: false,
    );
    expect(accepted.isSuccess, isTrue);
    expect(repo.complaints.length, before + 1);
  });

  test('teks terlalu pendek tetap memakai pesan minimal karakter', () {
    expect(
      AppInputValidators.validateComplaint('ok'),
      contains('${AppInputValidators.minComplaintLength}'),
    );
  });
}

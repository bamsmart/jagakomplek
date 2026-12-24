/// Pemeriksa teks asal ketik ("Uugghjjyh vvgvvh", "asdfghjkl", "aaaaaaaa").
///
/// Berjalan sepenuhnya di HP, tanpa kamus dan tanpa layanan luar, dengan
/// menilai apakah bentuk kata masih mungkin dibaca. Sengaja longgar: teks yang
/// meragukan diloloskan, karena menolak laporan sah lebih merugikan daripada
/// meloloskan satu laporan asal.
final class MeaningfulText {
  const MeaningfulText._();

  static final RegExp _separators = RegExp(
    r"[^\p{L}\p{M}\p{N}']+",
    unicode: true,
  );
  static final RegExp _digit = RegExp(r'\p{N}', unicode: true);
  static final RegExp _nonLatin = RegExp(r'[^a-z]');
  static final RegExp _elongated = RegExp(r'([a-z])\1{2,}');
  static final RegExp _vowel = RegExp('[aiueo]');
  static final RegExp _consonants = RegExp('[^aiueo]+');
  static final RegExp _longVowelRun = RegExp('[aiueo]{5,}');
  static final RegExp _finalY = RegExp(r'([^aiueo])y$');
  static final RegExp _qWithoutVowel = RegExp(r'q(?![aiueo]|$)');
  static final RegExp _laughter = RegExp(
    r'^(?:(?:ha|he|hi|ho|wk|kw|xi){2,}[a-z]?|a?(?:ha){2,}h?|w(?:kw)+k?)$',
  );

  static const Map<String, String> _accents = <String, String>{
    'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'å': 'a', //
    'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ě': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ñ': 'n', 'ç': 'c',
  };

  /// Singkatan sehari-hari yang tidak punya huruf hidup.
  static final Set<String> _abbreviations =
      ('yg dg dgn dr dri tdk tdak gk ga gak ngk blm sdh udh dh krn krna utk '
              'untk bgt sm sma jg jgn klo kl kpn spt sprti jl jln jlnan gg '
              'rmh rmah dpn dpan blkg blkng smpg smping sblh sbelah bsk '
              'kmrn kmrin mlm mlam mlem pgi sng siang sore hr hri thn bln tgl '
              'jm mnt trs trus tp tpi bs bsa bnyk byk sgt skrg skrng skr lg '
              'lgi msh mash org orng bpk ibu sy sya ny kmi mhn mohn tlg tlng '
              'tlong mks mksh trmksh trims brg brng mbl mtr mtor plg pkl pgr '
              'pntu pmpa pjg lmpu lmp mti rsk rsak pcah bcr bcor bnjr slrn '
              'smph smpah lbng lubg ank anjg kcg mlg mling pcrn stpm stlh '
              'sblm smpe smp dkt tmn tmpt nmr no wkt ttg dlm pd kpd bbrp '
              'knp gmn dmn sp hrs prnh jdi jd sdg lngsg tsb dll dsb')
          .split(' ')
          .toSet();

  static const Set<String> _testWords = <String>{
    'tes', 'test', 'testing', 'tester', 'coba', 'cobain', 'ngetes', //
  };
  static const Set<String> _fillerWords = <String>{
    'aja',
    'saja',
    'doang',
    'lagi',
    'dulu',
    'ya',
    'yah',
    'ini',
    'only',
    'one', //
    'two', 'satu', 'dua', 'tiga',
  };

  static const List<String> _keyboardRows = <String>[
    'qwertyuiop',
    'asdfghjkl',
    'zxcvbnm',
    'poiuytrewq',
    'lkjhgfdsa',
    'mnbvcxz',
  ];

  /// Awal kata yang wajar (Indonesia, Jawa, Sunda, Betawi, dan Inggris).
  /// Gabungan dengan l, r, w, atau y di huruf kedua selalu diterima.
  static final Set<String> _starts =
      'ng ny sy dz sh ph pn sf mb nd nj ngg ngk ngl ngr ngb ngj ngd ngs ngp nt nc mp ps pt ks ts sk '
              'sp st sm sn sc kn gn wh ch sch chr thr str spr spl skr scr shr '
              'sq phr mbl mbr ndl ndr nggl nggr ngeb kh gh dh bh th tj dj kt '
              'tl sl'
          .split(' ')
          .toSet();

  /// Akhir kata yang wajar.
  static final Set<String> _ends =
      ('ks ps ts ns rs ls ms gs ds bs ws ck cks ct cts pt pts ft fts st sts xt '
              'nd nds nt nts nk nks nc rd rds rt rts rk rks rm rms rn rns rl '
              'rls rb rbs rp rps rf rg rst rth rch ld lds lt lts lk lks lm lf '
              'lp lps lb lve sk sks sp sm mp mps mpt th ths ch sh ght ghts ngs '
              'ngth ngst ntb tch ll lls ss ff ffs dd gg zz nn tt rr mb gn wn '
              'wns wl wls wk ys ngk ngg nth lth pth dth kh kt rsh nch tz ph')
          .split(' ')
          .toSet();

  /// `true` bila hampir seluruh teks tidak bisa dibaca sebagai kata.
  static bool isGibberish(String? raw) {
    final words = (raw ?? '')
        .toLowerCase()
        .split(_separators)
        .map((w) => w.replaceAll("'", ''))
        .where((w) => w.isNotEmpty && !_digit.hasMatch(w))
        .map(_foldAccents)
        .toList();
    if (words.isEmpty) return true;

    if (words.any(_testWords.contains) &&
        words.every(
          (w) => _testWords.contains(w) || _fillerWords.contains(w),
        )) {
      return true;
    }

    var readable = 0;
    var unreadable = 0;
    for (final word in words) {
      switch (_isReadable(word)) {
        case true:
          readable += word.length;
        case false:
          unreadable += word.length;
        case null:
          break;
      }
    }
    // Satu nama atau istilah asing di laporan yang jelas tidak boleh
    // menggagalkan laporan itu.
    return readable == 0 || unreadable > readable * 2;
  }

  /// `null` = tidak cukup petunjuk (singkatan pendek tak dikenal, "PJU").
  static bool? _isReadable(String original) {
    // Aksara lain (Jawa, Arab, Mandarin) tidak bisa dinilai, jadi diloloskan.
    if (_nonLatin.hasMatch(original)) return true;
    // "tolooong" dibaca "tolong"; "aaaaaa" menyusut menjadi satu huruf.
    final word = original.replaceAllMapped(_elongated, (m) => m.group(1)!);
    if (_abbreviations.contains(word)) return true;
    if (word.length == 1 || _laughter.hasMatch(word)) {
      return original.length <= 2 ? null : false;
    }
    if (_hasKeyboardRun(word)) return false;
    // "city" dan "really" berakhir dengan bunyi i.
    final spoken = word.replaceFirstMapped(_finalY, (m) => '${m.group(1)}i');
    if (!_vowel.hasMatch(spoken)) return word.length <= 4 ? null : false;
    if (_hasWordShape(spoken)) return true;
    return word.length <= 4 ? null : false;
  }

  static bool _hasWordShape(String word) {
    if (_longVowelRun.hasMatch(word) || _qWithoutVowel.hasMatch(word)) {
      return false;
    }
    for (final m in _consonants.allMatches(word)) {
      final run = m.group(0)!;
      if (run.length == 1) continue;
      if (m.start == 0) {
        final blend = run.length == 2 && 'lrwy'.contains(run[1]);
        if (!blend && !_starts.contains(run)) return false;
      } else if (m.end == word.length) {
        if (run != 'ng' && run != 'ny' && !_ends.contains(run)) return false;
      } else if (!_isMiddle(run)) {
        return false;
      }
    }
    return true;
  }

  /// Di tengah kata, gugus huruf mati harus bisa dibagi menjadi akhir suku
  /// kata dan awal suku kata berikutnya ("ins-truk-si", "tung-gu").
  static bool _isMiddle(String run) {
    if (run.length == 2) return true;
    for (var i = 1; i < run.length; i++) {
      final left = run.substring(0, i);
      final right = run.substring(i);
      final leftOk = left.length == 1 || left == 'ng' || _ends.contains(left);
      final rightOk =
          right.length == 1 ||
          right == 'ny' ||
          (right.length == 2 && 'lrwy'.contains(right[1])) ||
          _starts.contains(right);
      if (leftOk && rightOk) return true;
    }
    return false;
  }

  static bool _hasKeyboardRun(String word) {
    for (var i = 0; i + 5 <= word.length; i++) {
      final part = word.substring(i, i + 5);
      if (_keyboardRows.any((row) => row.contains(part))) return true;
    }
    return false;
  }

  static String _foldAccents(String word) =>
      word.split('').map((c) => _accents[c] ?? c).join();
}

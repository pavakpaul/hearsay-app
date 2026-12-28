import 'package:kuromoji/kuromoji.dart';

/// The sounds of Japanese that Kokoro knows. The last one is a space.
const _sounds = 'abdehijkmnopstvzçɕɡɨɯɲɴɸɾʔʣʥʦʨʲβᵝŋː.,!?;:—“”()␣';

/// A character for each of [_sounds]. sherpa-onnx has no way to take sounds, but
/// it looks up Chinese characters in word lists, and its own list doesn't have
/// these rare ones.
const _codes =
    '\u9FB4\u9FB6\u9FB7\u9FB8\u9FB9\u9FBA\u9FBC\u9FBD\u9FBE\u9FBF\u9FC0'
    '\u9FC1\u9FC2\u9FC5\u9FC6\u9FC8\u9FC9\u9FCA\u9FCB\u9FD0\u9FD1\u9FD2'
    '\u9FD3\u9FD6\u9FD7\u9FD8\u9FD9\u9FDA\u9FDB\u9FDC\u9FDD\u9FDE\u9FDF'
    '\u9FE0\u9FE1\u9FE2\u9FE3\u9FE4\u9FE5\u9FE6\u9FE7\u9FE8\u9FE9\u9FEA'
    '\u9FEE\u9FEF\u9FFD';

/// The word list that turns [_codes] back into sounds, for sherpa-onnx.
String soundList() =>
    [for (var i = 0; i < _sounds.length; i++) '${_codes[i]} ${_sounds[i]}\n']
        .join();

/// Kokoro's list of sounds [tokens], with a name for the space. The word lists
/// can't have a space itself.
String namedSpace(String tokens) => '${tokens.trimRight()}\n␣ 16\n';

final _digits = RegExp(r'\d+(?:,\d{3})+(?!\d)|\d+');
final _latin = RegExp(r'^[A-Za-zÀ-ɏ0-9]+$');

/// Turns Japanese text into sounds. sherpa-onnx itself would read the kanji as
/// Chinese. The rules are those of Cutlet, which Kokoro learned Japanese with.
class Japanese {
  Japanese._(this._tokenize);
  final List<Map<String, dynamic>> Function(String) _tokenize;

  static Future<Japanese> load() async =>
      Japanese._((await TokenizerBuilder().build()).tokenize);

  /// What sherpa-onnx has to read to say [text]. Foreign words stay as they are.
  String encode(String text) => _join(
    text,
    (sounds) => [
      for (final sound in sounds.split(''))
        if (_sounds.indexOf(sound == ' ' ? '␣' : sound) case final i
            when i >= 0)
          _codes[i],
    ].join(),
  );

  /// The sounds of [text], to look at in tests.
  String sounds(String text) => _join(text, (sounds) => sounds);

  String _join(String text, String Function(String) write) {
    final out = StringBuffer();
    final sounds = StringBuffer(); // since the last foreign word
    void flush() {
      out.write(
        write(
          '$sounds'
              .replaceAll(RegExp(' +'), ' ')
              .replaceAllMapped(RegExp(' ([.,!?:;”)])'), (match) => match[1]!)
              .trim(),
        ),
      );
      sounds.clear();
    }

    for (final (part, foreign: foreign) in _parts(text)) {
      if (foreign) {
        flush();
        out.write(' $part ');
      } else {
        sounds.write(part);
      }
    }
    flush();
    return '$out'.trim();
  }

  Iterable<(String, {bool foreign})> _parts(String text) sync* {
    final clean = _widen(text).replaceAllMapped(
      _digits,
      (match) => _number(match[0]!.replaceAll(',', '')),
    );
    // The dictionary drops these two marks.
    for (final piece in clean.split(RegExp('(?<=[、。])|(?=[、。])'))) {
      if (piece.isEmpty) continue;
      if (_marks[piece] case final mark?) {
        yield ('$mark ', foreign: false);
        continue;
      }
      final words = [
        for (final token in _tokenize(piece))
          (
            token['surface_form'] as String,
            _known(token['pronunciation']) ?? _known(token['reading']),
          ),
      ];
      for (var i = 0; i < words.length; i++) {
        final (surface, reading) = words[i];
        final next = i + 1 < words.length ? words[i + 1].$1 : '';
        if (_together['$surface$next'] case final kana? when next.isNotEmpty) {
          yield ('${_say(kana)} ', foreign: false);
          i++;
        } else if (_latin.hasMatch(surface)) {
          yield (surface, foreign: true);
        } else if (_marks[surface] case final mark?) {
          yield ('“('.contains(mark) ? mark : '$mark ', foreign: false);
        } else {
          final sound = _say(_katakana(reading ?? surface));
          // A doubled consonant goes on in the next word.
          yield (sound.endsWith('ʔ') ? sound : '$sound ', foreign: false);
        }
      }
    }
  }

  static String? _known(Object? reading) =>
      reading == null || reading == '*' ? null : reading as String;
}

const _marks = {
  '。': '.', '、': ',', '？': '?', '！': '!', '?': '?', '!': '!', '.': '.', //
  ',': ',', '：': ':', '；': ';', ':': ':', ';': ';', '「': '“', '」': '”',
  '『': '“', '』': '”', '（': '(', '）': ')', '(': '(', ')': ')', '〜': '—',
  '～': '—', '—': '—', '―': '—', '…': '.', '・': ' ', ' ': ' ', '　': ' ',
};

/// Numbers that change with the word after them. The dictionary says each part
/// as if it stood alone.
const _together = {
  '三百': 'サンビャク', '六百': 'ロッピャク', '八百': 'ハッピャク', '三千': 'サンゼン', //
  '八千': 'ハッセン', '一兆': 'イッチョー', '八兆': 'ハッチョー', '十兆': 'ジュッチョー',
  '一人': 'ヒトリ', '二人': 'フタリ', '四人': 'ヨニン',
  '一日': 'ツイタチ', '二日': 'フツカ', '三日': 'ミッカ', '四日': 'ヨッカ',
  '五日': 'イツカ', '六日': 'ムイカ', '七日': 'ナノカ', '八日': 'ヨーカ',
  '九日': 'ココノカ', '十日': 'トーカ',
  '四時': 'ヨジ', '七時': 'シチジ', '九時': 'クジ', '四年': 'ヨネン', '四円': 'ヨエン',
  '一分': 'イップン', '三分': 'サンプン', '四分': 'ヨンプン', '六分': 'ロップン',
  '八分': 'ハップン', '十分': 'ジュップン',
  '一回': 'イッカイ', '六回': 'ロッカイ', '八回': 'ハッカイ', '十回': 'ジュッカイ',
  '一個': 'イッコ', '六個': 'ロッコ', '八個': 'ハッコ', '十個': 'ジュッコ',
  '一本': 'イッポン', '三本': 'サンボン', '六本': 'ロッポン', '八本': 'ハッポン',
  '十本': 'ジュッポン',
};

/// Writes digits as kanji, which the dictionary knows how to say.
String _number(String digits) {
  const names = '〇一二三四五六七八九';
  // Phone numbers and the like are said digit by digit.
  if (digits.length > 16 || digits.length > 1 && digits.startsWith('0')) {
    return [
      for (final digit in digits.split(''))
        digit == '0' ? 'ゼロ' : names[int.parse(digit)],
    ].join();
  }
  if (int.parse(digits) == 0) return 'ゼロ';
  final out = StringBuffer();
  final padded = digits.padLeft(16, '0');
  for (var group = 0; group < 4; group++) {
    final four = padded.substring(group * 4, group * 4 + 4);
    if (four == '0000') continue;
    for (var i = 0; i < 4; i++) {
      final digit = int.parse(four[i]);
      if (digit == 0) continue;
      if (digit > 1 || i == 3) out.write(names[digit]);
      out.write(const ['千', '百', '十', ''][i]);
    }
    out.write(const ['兆', '億', '万', ''][group]);
  }
  return '$out';
}

const _half = 'ｦｧｨｩｪｫｬｭｮｯｰｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ';
const _full = 'ヲァィゥェォャュョッーアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワン';

/// Makes narrow kana wide, and wide letters and digits narrow.
String _widen(String text) {
  final out = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    final half = _half.indexOf(text[i]);
    if (half >= 0) {
      final next = i + 1 < text.length ? text[i + 1] : '';
      final kana = _full.codeUnitAt(half);
      if (next == 'ﾞ' && 'カキクケコサシスセソタチツテトハヒフヘホ'.contains(_full[half])) {
        out.writeCharCode(kana + 1);
        i++;
      } else if (next == 'ﾞ' && _full[half] == 'ウ') {
        out.write('ヴ');
        i++;
      } else if (next == 'ﾟ' && 'ハヒフヘホ'.contains(_full[half])) {
        out.writeCharCode(kana + 2);
        i++;
      } else {
        out.writeCharCode(kana);
      }
    } else if (c >= 0xFF10 && c <= 0xFF19 ||
        c >= 0xFF21 && c <= 0xFF3A ||
        c >= 0xFF41 && c <= 0xFF5A) {
      out.writeCharCode(c - 0xFEE0);
    } else if (text[i] == '%' || text[i] == '％') {
      out.write('パーセント');
    } else {
      out.write(text[i]);
    }
  }
  // "3.5" is said with a word for the point.
  return '$out'.replaceAllMapped(
    RegExp(r'(\d)[.．](\d+)'),
    (match) => '${match[1]}点${match[2]!.split('').map(_number).join()}',
  );
}

String _katakana(String text) => String.fromCharCodes([
  for (final c in text.codeUnits) c >= 0x3041 && c <= 0x3096 ? c + 0x60 : c,
]);

final _kana = {
  for (final pair in _table.trim().split(RegExp(r'\s+')))
    pair.replaceAll(RegExp('[^ァ-ヺ]'), ''): pair.replaceAll(RegExp('[ァ-ヺ]'), ''),
};

const _table = '''
アa イi ウɯ エe オo ァa ィi ゥɯ ェe ォo
カka キkʲi クkɯ ケke コko ガɡa ギɡʲi グɡɯ ゲɡe ゴɡo ヵka ヶke
サsa シɕi スsɨ セse ソso ザʣa ジʥi ズzɨ ゼʣe ゾʣo
タta チʨi ツʦɨ テte トto ダda ヂʥi ヅzɨ デde ドdo
ナna ニɲi ヌnɯ ネne ノno
ハha ヒçi フɸɯ ヘhe ホho バba ビbʲi ブbɯ ベbe ボbo パpa ピpʲi プpɯ ペpe ポpo
マma ミmʲi ムmɯ メme モmo
ヤja ユjɯ ヨjo ャja ュjɯ ョjo
ラɾa リɾʲi ルɾɯ レɾe ロɾo ワβa ヮβa ヰi ヱe ヲo ヴvɯ
ヷva ヸvʲi ヹve ヺvo
イェje ウィβi ウェβe ウォβo
キェkʲe キャkʲa キュkʲɨ キョkʲo ギャɡʲa ギュɡʲɨ ギョɡʲo
クァkᵝa クィkᵝi クェkᵝe クォkᵝo グァɡᵝa グィɡᵝi グェɡᵝe グォɡᵝo
シェɕe シャɕa シュɕɨ ショɕo ジェʥe ジャʥa ジュʥɨ ジョʥo
チェʨe チャʨa チュʨɨ チョʨo ヂャʥa ヂュʥɨ ヂョʥo
ツァʦa ツィʦʲi ツェʦe ツォʦo ティtʲi テュtʲɨ ディdʲi デュdʲɨ トゥtɯ ドゥdɯ
ニェɲe ニャɲa ニュɲɨ ニョɲo ヒェçe ヒャça ヒュçɨ ヒョço
ビャbʲa ビュbʲɨ ビョbʲo ピャpʲa ピュpʲɨ ピョpʲo
ファɸa フィɸʲi フェɸe フォɸo フュɸʲɨ フョɸʲo
ミャmʲa ミュmʲɨ ミョmʲo リャɾʲa リュɾʲɨ リョɾʲo
ヴァva ヴィvʲi ヴェve ヴォvo ヴュbʲɨ ヴョbʲo
''';

/// The sounds of katakana. Leaves out what is not kana.
String _say(String kana) {
  final out = StringBuffer();
  for (var i = 0; i < kana.length; i++) {
    final two = i + 1 < kana.length ? _kana[kana.substring(i, i + 2)] : null;
    if (two != null) {
      out.write(two);
      i++;
      continue;
    }
    final next = i + 1 < kana.length ? _kana[kana[i + 1]] ?? '' : '';
    out.write(switch (kana[i]) {
      'ー' => 'ː',
      'ッ' => 'ʔ',
      'ン' => switch (next.isEmpty ? '' : next[0]) {
        'm' || 'p' || 'b' => 'm',
        'k' || 'ɡ' => 'ŋ',
        'ɲ' || 'ʨ' || 'ʥ' => 'ɲ',
        'n' || 't' || 'd' || 'ɾ' || 'z' => 'n',
        _ => 'ɴ',
      },
      final other => _kana[other] ?? '',
    });
  }
  return '$out';
}

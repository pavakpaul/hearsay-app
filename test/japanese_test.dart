import 'package:flutter_test/flutter_test.dart';
import 'package:hearsay/japanese.dart';

void main() {
  late Japanese japanese;
  setUpAll(() async => japanese = await Japanese.load());

  test('says Japanese words', () {
    for (final (text, sounds) in [
      ('私は学生です。', 'βataɕi βa ɡakɯsei desɨ.'),
      ('東京へ行った', 'toːkʲoː e iʔta'),
      ('「はい」と言った', '“hai” to iʔta'),
      ('ガンバル', 'ɡaɴ baɾɯ'),
      ('ｶﾞﾝﾊﾞﾙ', 'ɡaɴ baɾɯ'),
      ('1,400万人', 'seɴ joɴ çakɯ maɴ ɲiɴ'),
      ('3百', 'sambʲakɯ'),
      ('3.5', 'saɴ teɴ ɡo'),
      ('4月7日9時', 'ɕiɡaʦɨ nanoka kɯʥi'),
      ('090', 'ʣeɾo kʲɨː ʣeɾo'),
      ('😀龘', ''),
    ]) {
      expect(japanese.sounds(text), sounds, reason: text);
    }
  });

  test('leaves foreign words to the engine, and nothing else', () {
    final out = japanese.encode('GitHubで公開します！');
    expect(out, startsWith('GitHub '));
    final codes = soundList()
        .split('\n')
        .map((l) => l.split(' ').first)
        .toSet();
    expect(out.substring(7).split('').every(codes.contains), isTrue);
    expect(codes, hasLength(48)); // with the empty one
  });
}

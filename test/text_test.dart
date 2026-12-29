import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hearsay/pace.dart';
import 'package:hearsay/text.dart';
import 'package:hearsay/voices.dart';

void main() {
  test('starts with a single sentence and joins later ones', () {
    expect(
      chunkText('One is here. Two is here. Three is here. Four is here.'),
      ['One is here.', 'Two is here. Three is here. Four is here.'],
    );
  });
  test('makes the parts longer as it goes', () {
    final text = List.filled(40, 'This sentence is thirty long.').join(' ');
    final chunks = chunkText(text);
    expect(chunks[0].length, 29);
    expect(chunks[1].length, lessThanOrEqualTo(121));
    expect(chunks[2].length, inInclusiveRange(130, 201));
    expect(chunks[3].length, inInclusiveRange(230, 301));
    expect(chunks.join(' '), text);
  });
  test('keeps abbreviations in their sentence', () {
    expect(
      chunkText('I met Dr. Smith today. Hi.').first,
      'I met Dr. Smith today.',
    );
  });
  test('splits long sentences without losing words', () {
    final text = List.filled(200, 'word').join(' ');
    final chunks = chunkText(text);
    expect(chunks.every((c) => c.length <= maxChunk), isTrue);
    expect(chunks.join(' '), text);
  });
  test('keeps emoji whole', () {
    final text = '${'a' * 299}😀${'b' * 50}';
    expect(chunkText(text).join(), text);
  });
  test('skips paragraphs without words and shortens links', () {
    expect(chunkText('---\n\nSee https://example.com/a?b=c now'), [
      'See link now',
    ]);
    expect(chunkText(' \n…'), isEmpty);
  });
  test('finds links in shared text', () {
    expect(
      findLink('A title https://www.reddit.com/r/x/s/AbC?share_id=1')
          .toString(),
      'https://www.reddit.com/r/x/s/AbC?share_id=1',
    );
    expect(
      findLink('(see https://example.com/a).').toString(),
      'https://example.com/a',
    );
    expect(findLink('no link'), isNull);
  });

  test('cuts a long first sentence short at a natural place', () {
    const long =
        'After months of testing on three different phones, we finally found '
        'out why the battery drained so quickly, and it was not what anyone '
        'on the team had expected when we started.';
    final chunks = chunkText(long);
    expect(chunks.first, 'After months of testing on three different phones,');
    expect(chunks.join(' '), long);
    expect(chunkText('It cost 1,000 dollars at 10:30 today.'), hasLength(1));
    final whole = 'word ' * 30;
    expect(chunkText(whole), [whole.trim()]);
  });

  test('starts speaking only when the next parts will be ready in time', () {
    bool start(double ready, List<int> next, double speed) =>
        canStart(ready: ready, next: next, rate: 20, speed: speed);
    expect(start(1, [], 1), isTrue);
    expect(start(4, [100, 150], 1.8), isTrue); // 5 s, made in under 4
    expect(start(1, [200], 1.8), isFalse); // a short title
    expect(start(4, [100, 300, 300], 0.8), isFalse); // slower than speech
    expect(start(10, [300, 300], 0.8), isTrue); // but it doesn't wait forever
  });

  test('starts after the first part of a long sentence', () {
    final chunks = chunkText(
      'When the old lighthouse keeper finally retired after forty years on '
      'the island, the village held a small party in his honour, although '
      'most of the guests had never once climbed the stairs to see the lamp '
      'for themselves.\nHis name was Martin, and he did not enjoy parties.',
    );
    // As measured on a Xiaomi 15 Ultra.
    final start = canStart(
      ready: 4.2,
      next: chunks.skip(1).map((chunk) => chunk.length),
      rate: chunks.first.length / 4.2,
      speed: 4.2 / 1.8,
    );
    expect(start, isTrue);
  });

  test('goes back a few seconds, also into earlier parts', () {
    (int, double) back(int part, double second) =>
        goBack([4, 2, 10], part: part, second: second, by: 5);
    expect(back(2, 7), (2, 2));
    expect(back(2, 4), (1, 1));
    expect(back(2, 1), (0, 2)); // over all of the short part
    expect(back(0, 3), (0, 0));
  });

  test('finds the whole link and nothing else', () {
    String? find(String text) => findLink(text)?.toString();
    const planet = 'https://en.wikipedia.org/wiki/Mercury_(planet)';
    expect(find('Title $planet'), planet);
    expect(find('(see $planet).'), planet);
    expect(find('(see https://a.com/b).'), 'https://a.com/b');
    expect(find('请看https://a.com/b这是很好的文章。'), 'https://a.com/b');
    expect(find('https://a.com/b”'), 'https://a.com/b');
    expect(find('no link, https:// neither'), isNull);
  });

  test('knows when the text is only a link', () {
    expect(isLink(' https://en.wikipedia.org/wiki/Café \n'), isTrue);
    expect(isLink('HTTPS://Example.com/A.'), isTrue);
    expect(isLink('https://a.com and more'), isFalse);
    expect(isLink('hello'), isFalse);
  });

  test('keeps the text around links', () {
    expect(chunkText('请看https://a.com/b这是很好的文章。').join(), contains('文章'));
    expect(chunkText('Read this (at https://a.com/b). Then go.'), [
      'Read this (at link).',
      'Then go.',
    ]);
  });

  test('is quick with text that is made to be slow', () {
    const many = 200000;
    final texts = [
      'a${'.' * many}b',
      'a.${')' * many}b',
      'a. ' * many,
      'https://a.com/${')' * many}',
      'https://a.com/${'.' * many}',
      'https://a.com/${'(' * many}${')' * many}',
    ];
    for (final text in texts) {
      final watch = Stopwatch()..start();
      chunkText(text);
      findLink(text);
      isLink(text);
      expect(
        watch.elapsed,
        lessThan(const Duration(seconds: 3)),
        reason: text.substring(0, 20),
      );
    }
  });

  test('keeps several marks with their sentence', () {
    expect(chunkText('Really?!... Yes. "No..." he said.'), [
      'Really?!...',
      'Yes. "No..." he said.',
    ]);
    expect(chunkText('Wait...what? Well.'), ['Wait...what?', 'Well.']);
  });

  test('opens the secure and present version of a page', () {
    expect(
      pageFor(Uri.parse('http://old.reddit.com/r/a/comments/b/?x=1'))
          .toString(),
      'https://www.reddit.com/r/a/comments/b/?x=1',
    );
  });

  test('reads a shared quote and not its whole page', () {
    const link = 'https://a.com/b#:~:text=The%20planet,the%20Sun';
    expect(
      sharedQuote('"The planet nearest the Sun"\n $link'),
      '"The planet nearest the Sun"',
    );
    expect(sharedQuote(link), isNull);
    expect(sharedQuote('A title https://a.com/b'), isNull);
  });

  test('names a file after the text', () {
    expect(fileName('What/is: "this"?\nMore'), 'What is this');
    expect(fileName('../../etc'), 'etc');
    expect(fileName('😀 !!'), 'Hearsay');
    expect(fileName('word ' * 50).length, lessThanOrEqualTo(60));
    expect(fileName('字' * 200), '字' * 30);
  });

  test('cleans a typed name', () {
    expect(typedName('  Chapter 1.5: "Home"?  '), 'Chapter 1.5 Home');
    expect(typedName('../.hidden/file'), 'hidden file');
    expect(typedName(' / .. '), null);
    expect(typedName('Mum\'s story 😀'), 'Mum\'s story 😀');
    expect(typedName('字' * 200), '字' * 66);
  });

  test('cuts text that takes long to say into smaller parts', () {
    // Counted with eSpeak NG: at most about 13 sounds for a digit and 27 for a
    // foreign letter. 510 sounds or more in a part can close the app.
    for (final (text, most) in [
      ('1234567890' * 50, 510 ~/ 13),
      ('77 ' * 200, 510 ~/ 9),
      ('ይህጎራ' * 60, 510 ~/ 27),
      ('هذا النطاق مخصص ' * 30, 510 ~/ 12),
      ('w' * 500, 510 ~/ 9),
      ('www ' * 200, 510 ~/ 7),
    ]) {
      final chunks = chunkText('$text.');
      expect(chunks.map((c) => c.length).reduce(max), lessThanOrEqualTo(most));
      expect(
        chunks.join().replaceAll(RegExp('[ .]'), ''),
        text.replaceAll(' ', ''),
      );
    }
    // Chinese is cut where Kokoro has to, and English stays in long parts.
    expect(
      chunkText('${'这是一个很长的句子' * 30}。').first.length,
      inInclusiveRange(80, 100),
    );
    expect(
      chunkText('One. Two. Three. ${'some words and ' * 40}')
          .any((c) => c.length > 250),
      isTrue,
    );
  });

  test('splits other languages', () {
    expect(chunkText('नमस्ते दुनिया। यह दूसरा वाक्य है।', Language.hindi), [
      'नमस्ते दुनिया।',
      'यह दूसरा वाक्य है।',
    ]);
    expect(
      chunkText('« Bonjour ! » dit Mme. Dupont. Il part.', Language.french),
      ['« Bonjour ! »', 'dit Mme. Dupont. Il part.'],
    );
    expect(chunkText('¿Qué tal? ¡Hola!', Language.spanish), [
      '¿Qué tal?',
      '¡Hola!',
    ]);
    final hindi = 'यह एक बहुत लंबा वाक्य है ' * 20;
    expect(chunkText(hindi, Language.hindi).length, lessThan(6));
    expect(chunkText(hindi).length, greaterThan(20));
  });

  test('starts soon in Japanese', () {
    expect(
      chunkText(
        '今朝は天気がとても良かったので、友達と一緒に市場へ行って、パンとりんごを買いました。',
        Language.japanese,
      ),
      ['今朝は天気がとても良かったので、友達と一緒に市場へ行って、', 'パンとりんごを買いました。'],
    );
  });
}

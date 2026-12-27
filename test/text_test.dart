import 'package:flutter_test/flutter_test.dart';
import 'package:hearsay/text.dart';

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
}

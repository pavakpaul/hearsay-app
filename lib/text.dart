/// Splits text into chunks that are quick to turn into speech one at a time.
library;

import 'dart:math';

const maxChunk = 300;

final _abbreviation = RegExp(
  r'''(?:^|[\s("'“])(?:mr|mrs|ms|dr|prof|sr|jr|st|vs|etc|e\.g|i\.e|inc|ltd|co|dept|gov|gen|sen|rep|[a-z])\.$''',
  caseSensitive: false,
);
// Only looks from the first of several marks. Trying again from each of them
// would freeze the app on a very long row of dots.
final _sentenceEnd = RegExp(
  r'''(?<![.!?…])[.!?…]+["'”’)\]]*(?=\s)|[。！？]+[”’」』）]*''',
);
// Not every language has spaces around links, so its letters end one too.
final _link = RegExp(
  r'https?://[^\s<>"“”«»—…，。、；：！？（）「」『』【】《》\u3040-\u30FF\u3400-\u9FFF\uAC00-\uD7AF]+',
  caseSensitive: false,
);
final _speakable = RegExp(r'[\p{L}\p{N}]', unicode: true);

List<String> _sentences(String paragraph) {
  final out = <String>[];
  var start = 0;
  for (final match in _sentenceEnd.allMatches(paragraph)) {
    final tail = paragraph.substring(max(start, match.end - 12), match.end);
    if (_abbreviation.hasMatch(tail)) continue;
    out.add(paragraph.substring(start, match.end).trim());
    start = match.end;
  }
  out.add(paragraph.substring(start).trim());
  return out.where((s) => s.isNotEmpty).toList();
}

/// Breaks an overlong sentence at the last clause mark, else space, that fits.
Iterable<String> _splitLong(String sentence) sync* {
  var rest = sentence;
  while (rest.length > maxChunk) {
    final head = rest.substring(0, maxChunk);
    final clause = head.lastIndexOf(RegExp(r'[,;:—，；：、]')) + 1;
    final space = head.lastIndexOf(' ');
    var cut = clause > maxChunk ~/ 3 ? clause : (space > 0 ? space : maxChunk);
    // Keep surrogate pairs whole.
    if (cut > 1 && (rest.codeUnitAt(cut - 1) & 0xFC00) == 0xD800) cut--;
    yield rest.substring(0, cut).trim();
    rest = rest.substring(cut).trim();
  }
  if (rest.isNotEmpty) yield rest;
}

final _pause = RegExp(r'[,;:—](?=\s)');
final _connective = RegExp(
  r'\s(?=(?:and|but|or|because|which|who|that|when|while|where|if|so|to|for|with)\s)',
);

/// The first parts are cut short where the sentence allows it, so that speech
/// starts sooner. Returns the whole sentence if there is no good place.
List<String> _splitEarly(String sentence, int count) {
  const limits = [100, 100, 200];
  if (count >= limits.length || sentence.length <= limits[count]) {
    return [sentence];
  }
  // Very short pieces sound unnatural.
  bool fits(int cut) => cut >= 30 && sentence.length - cut >= 20;
  final head = sentence.substring(0, limits[count] + 1);
  for (final place in [_pause, _connective]) {
    final cuts = place.allMatches(head).map((m) => m.end).where(fits);
    if (cuts.isEmpty) continue;
    return [
      sentence.substring(0, cuts.last).trim(),
      ..._splitEarly(sentence.substring(cuts.last).trim(), count + 1),
    ];
  }
  return [sentence];
}

/// How long several sentences together may be. The first parts are short, so
/// that each is ready before the one before it has been spoken.
int _joined(int count) => count <= 2 ? 120 : (count == 3 ? 200 : maxChunk);

List<String> chunkText(String text) {
  final chunks = <String>[];
  for (final raw in text.split(RegExp(r'\n+'))) {
    final paragraph = raw
        .replaceAllMapped(_link, (match) => 'link${_after(match[0]!)}')
        .replaceAll(RegExp(r'[\u200B\u00AD]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (!_speakable.hasMatch(paragraph)) continue;
    var startsParagraph = true;
    for (final piece in _sentences(
      paragraph,
    ).expand(_splitLong).expand((piece) => _splitEarly(piece, chunks.length))) {
      if (!_speakable.hasMatch(piece)) continue;
      // The first chunk is a single sentence, so that speech starts sooner.
      final joins =
          !startsParagraph &&
          chunks.length > 1 &&
          chunks.last.length + piece.length < _joined(chunks.length);
      if (joins) {
        chunks.last = '${chunks.last} $piece';
      } else {
        chunks.add(piece);
      }
      startsParagraph = false;
    }
  }
  return chunks;
}

/// A name for a file with [text] as speech: its first words.
String fileName(String text) {
  final words = text
      .trim()
      .split('\n')
      .first
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N} \-]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (words.isEmpty) return 'Hearsay';
  if (words.length <= 60) return words;
  final space = words.lastIndexOf(' ', 60);
  // Without spaces, whole characters.
  return space > 20
      ? words.substring(0, space)
      : String.fromCharCodes(words.runes.take(30));
}

/// The first web address in shared text, such as "Post title https://...".
Uri? findLink(String text) {
  final found = _link.firstMatch(text)?[0];
  if (found == null) return null;
  final link = found.substring(0, found.length - _after(found).length);
  final uri = Uri.tryParse(link);
  return uri != null && uri.host.isNotEmpty ? uri : null;
}

/// The marks at the end of [found] that belong to the text around the link.
String _after(String found) {
  // Counted once, as a page can have a link with very many marks.
  final extra = {
    for (final (open, close) in const [('(', ')'), ('[', ']')])
      close: close.allMatches(found).length - open.allMatches(found).length,
  };
  var end = found.length;
  // Marks after the link aren't part of it, but in "/Mercury_(planet)" they are.
  while (end > 0) {
    final mark = found[end - 1];
    if (extra[mark] case final count?) {
      if (count <= 0) break;
      extra[mark] = count - 1;
    } else if (!'.,;:!?\'”’'.contains(mark)) {
      break;
    }
    end--;
  }
  return found.substring(end);
}

/// The words that someone selected in a browser and shared, without the link
/// that points to them. Null if [text] is something else.
String? sharedQuote(String text) {
  if (!text.contains('#:~:text=')) return null;
  final quote = text.replaceFirst(_link, '').trim();
  return _speakable.hasMatch(quote) ? quote : null;
}

/// Whether there is nothing but a link in [text].
bool isLink(String text) =>
    _link.matchAsPrefix(text.trim())?.end == text.trim().length &&
    findLink(text) != null;

/// The page to open for [link]. Android only opens secure pages, and the app
/// can only find the text in Reddit's present design.
Uri pageFor(Uri link) => link.replace(
  scheme: 'https',
  host:
      const {
        'old.reddit.com',
        'new.reddit.com',
        'np.reddit.com',
      }.contains(link.host)
      ? 'www.reddit.com'
      : link.host,
);

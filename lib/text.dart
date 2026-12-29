/// Splits text into chunks that are quick to turn into speech one at a time.
library;

import 'dart:convert';
import 'dart:math';

import 'voices.dart';

/// In characters of plain English, see [_costs].
const maxChunk = 300;

final _abbreviation = RegExp(
  r'''(?:^|[\s("'“])(?:mr|mrs|ms|dr|prof|sr|jr|st|vs|etc|e\.g|i\.e|inc|ltd|co|dept|gov|gen|sen|rep|sra|dra|srta|ud|uds|mme|mlle|sig|dott|[a-z])\.$''',
  caseSensitive: false,
);
// Only looks from the first of several marks. Trying again from each of them
// would freeze the app on a very long row of dots.
final _sentenceEnd = RegExp(
  r'''(?<![.!?…।॥])[.!?…।॥]+(?:["'”’)\]]|\s?»)*(?=\s)|[。！？]+[”’」』）]*''',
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

/// How long each character of [text] is when spoken, next to an English letter.
///
/// The voice says "7" as "seven", and foreign letters by their names. Kokoro
/// takes 510 sounds at once, and sherpa-onnx can close the whole app at more.
Iterable<int> _costs(String text, Language language) sync* {
  var letters = 0; // so far in this word
  var spelled = false; // letter by letter, such as "www" and "HTML"
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (!_isLetter(c)) {
      letters = 0;
    } else if (letters++ == 0) {
      spelled = !_hasVowel(text, i);
    }
    yield switch (c) {
      _ when letters > 25 || letters > 0 && spelled => 9,
      >= 0x61 && <= 0x7A => 1,
      >= 0x41 && <= 0x5A => 2, // may be an abbreviation
      >= 0x30 && <= 0x39 => 8,
      // Space and the usual marks: ! " ' ( ) , - . : ; ? [ ]
      0x20 || 0x21 || 0x22 || >= 0x27 && <= 0x29 || >= 0x2C && <= 0x2E => 1,
      0x3A || 0x3B || 0x3F || 0x5B || 0x5D => 1,
      < 0x80 => 6, // such as % and @
      >= 0xC0 && < 0x100 => 2, // the usual letters with accents
      >= 0x100 && < 0x250 => 8, // the others
      0xA0 || 0xA1 || 0xAB || 0xBB || 0xBF => 1, // ¡«»¿
      >= 0x2010 && <= 0x2027 => 1, // dashes and quotes
      // A Chinese voice takes about 4, and sherpa-onnx cuts it well.
      >= 0x3400 && <= 0x9FFF => 3,
      >= 0x3000 && <= 0x303F => 1,
      >= 0x3040 && <= 0x30FF when language == Language.japanese => 2,
      >= 0x0900 && <= 0x097F when language == Language.hindi => 2,
      0xFF01 || 0xFF08 || 0xFF09 || 0xFF0C || 0xFF1A || 0xFF1B || 0xFF1F => 1,
      _ => 26,
    };
  }
}

bool _isLetter(int c) => c >= 0x41 && c <= 0x5A || c >= 0x61 && c <= 0x7A;

/// Whether the word at [start] can be spoken as a word.
bool _hasVowel(String text, int start) {
  for (var i = start; i < min(text.length, start + 25); i++) {
    final c = text.codeUnitAt(i);
    if (c >= 0xC0 && c < 0x250) return true;
    if (!_isLetter(c)) return false;
    if ('aeiouyAEIOUY'.contains(text[i])) return true;
  }
  return false;
}

int _cost(String text, Language language) =>
    _costs(text, language).fold(0, (sum, cost) => sum + cost);

/// How many characters of [text] fit in one chunk.
int _fitting(String text, Language language) {
  var count = 0;
  var sum = 0;
  for (final cost in _costs(text, language)) {
    sum += cost;
    if (sum > maxChunk) break;
    count++;
  }
  return count;
}

/// Breaks an overlong sentence at the last clause mark, else space, that fits.
Iterable<String> _splitLong(String sentence, Language language) sync* {
  var rest = sentence;
  for (int fit; (fit = _fitting(rest, language)) < rest.length;) {
    final head = rest.substring(0, fit);
    final clause = head.lastIndexOf(RegExp(r'[,;:—，；：、]')) + 1;
    final space = head.lastIndexOf(' ');
    var cut = clause > fit ~/ 3 ? clause : (space > 0 ? space : fit);
    // Keep surrogate pairs whole.
    if (cut > 1 && (rest.codeUnitAt(cut - 1) & 0xFC00) == 0xD800) cut--;
    yield rest.substring(0, cut).trim();
    rest = rest.substring(cut).trim();
  }
  if (rest.isNotEmpty) yield rest;
}

final _pause = RegExp(r'[,;:—](?=\s)|[，、；：]');
final _connective = RegExp(
  r'\s(?=(?:and|but|or|because|which|who|that|when|while|where|if|so|to|for|with)\s)',
);

/// The first parts are cut short where the sentence allows it, so that speech
/// starts sooner. Returns the whole sentence if there is no good place.
List<String> _splitEarly(String sentence, int count, Language language) {
  const limits = [100, 100, 200];
  // A character says more in these.
  final scale = switch (language) {
    Language.chinese || Language.japanese => 3,
    _ => 1,
  };
  if (count >= limits.length || sentence.length <= limits[count] ~/ scale) {
    return [sentence];
  }
  // Very short pieces sound unnatural.
  bool fits(int cut) =>
      cut >= 30 ~/ scale && sentence.length - cut >= 20 ~/ scale;
  final head = sentence.substring(0, limits[count] ~/ scale + 1);
  for (final place in [_pause, _connective]) {
    final cuts = place.allMatches(head).map((m) => m.end).where(fits);
    if (cuts.isEmpty) continue;
    return [
      sentence.substring(0, cuts.last).trim(),
      ..._splitEarly(sentence.substring(cuts.last).trim(), count + 1, language),
    ];
  }
  return [sentence];
}

/// How long several sentences together may be. The first parts are short, so
/// that each is ready before the one before it has been spoken.
int _joined(int count) => count <= 2 ? 120 : (count == 3 ? 200 : maxChunk);

List<String> chunkText(String text, [Language language = Language.english]) {
  final chunks = <String>[];
  for (final raw in text.split(RegExp(r'\n+'))) {
    final paragraph = raw
        .replaceAllMapped(_link, (match) => 'link${_after(match[0]!)}')
        .replaceAll(RegExp(r'[\u200B\u00AD]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (!_speakable.hasMatch(paragraph)) continue;
    var startsParagraph = true;
    for (final piece
        in _sentences(paragraph)
            .expand((sentence) => _splitLong(sentence, language))
            .expand((piece) => _splitEarly(piece, chunks.length, language))) {
      if (!_speakable.hasMatch(piece)) continue;
      // The first chunk is a single sentence, so that speech starts sooner.
      final joins =
          !startsParagraph &&
          chunks.length > 1 &&
          _cost(chunks.last, language) + _cost(piece, language) <
              _joined(chunks.length);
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

/// What someone typed as a name, without what a file name can't have. Null if
/// nothing is left.
String? typedName(String typed) {
  var name = typed
      .replaceAll(RegExp(r'[\x00-\x1F\x7F/\\:*?"<>|]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'^[ .]+'), '') // a dot would hide the file
      .trim();
  // Android allows 255 bytes, with the ending and maybe a number.
  while (utf8.encode(name).length > 200) {
    name = String.fromCharCodes(name.runes.take(name.runes.length - 1)).trim();
  }
  return name.isEmpty ? null : name;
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

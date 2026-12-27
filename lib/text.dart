/// Splits text into chunks that are quick to turn into speech one at a time.
library;

const maxChunk = 300;

final _abbreviation = RegExp(
  r'''(?:^|[\s("'“])(?:mr|mrs|ms|dr|prof|sr|jr|st|vs|etc|e\.g|i\.e|inc|ltd|co|dept|gov|gen|sen|rep|[a-z])\.$''',
  caseSensitive: false,
);
final _sentenceEnd = RegExp(r'''[.!?…]+["'”’)\]]*(?=\s)|[。！？]+[”’」』）]*''');
final _speakable = RegExp(r'[\p{L}\p{N}]', unicode: true);

List<String> _sentences(String paragraph) {
  final out = <String>[];
  var start = 0;
  for (final match in _sentenceEnd.allMatches(paragraph)) {
    final sentence = paragraph.substring(start, match.end).trim();
    if (_abbreviation.hasMatch(sentence)) continue;
    out.add(sentence);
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
        .replaceAll(RegExp(r'https?://\S+'), 'link')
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

/// The first web address in shared text, such as "Post title https://...".
Uri? findLink(String text) {
  final match = RegExp(r'https?://[^\s<>"]+').firstMatch(text)?[0];
  if (match == null) return null;
  final uri = Uri.tryParse(match.replaceFirst(RegExp(r'[.,;:!?)\]]+$'), ''));
  return uri != null && uri.host.isNotEmpty ? uri : null;
}

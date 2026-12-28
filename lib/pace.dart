/// Whether speech can start now without running out later on.
///
/// [ready] is how many seconds of speech there are, and [next] the lengths of
/// the parts still to make, in characters. [rate] is how many characters are
/// spoken in a second, and [speed] how many seconds of speech are made in one.
bool canStart({
  required double ready,
  required Iterable<int> next,
  required double rate,
  required double speed,
}) {
  if (ready >= _enough) return true;
  var made = 0.0; // when the part is done
  var spoken = ready; // when it is needed
  // Once speech is well ahead, it stays ahead.
  for (final length in next.take(4)) {
    final seconds = length / rate;
    made += seconds / (speed * _caution);
    if (made + _margin > spoken) return false;
    spoken += seconds;
  }
  return true;
}

/// Waiting longer than this would be worse than a pause later on.
const _enough = 10.0;
const _margin = 0.3; // seconds, to load the next part
const _caution = 0.85; // some parts take longer than others

/// Where to play from to go back [by] seconds, as a part and a second in it.
/// [seconds] has the length of each part.
(int, double) goBack(
  List<double> seconds, {
  required int part,
  required double second,
  required double by,
}) {
  var to = second - by;
  while (to < 0 && part > 0) {
    part--;
    to += seconds[part];
  }
  return (part, to < 0 ? 0 : to);
}

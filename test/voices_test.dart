import 'package:flutter_test/flutter_test.dart';
import 'package:hearsay/voices.dart';

void main() {
  test('every language has voices with their own numbers', () {
    for (final language in Language.values) {
      expect(language.voices, isNotEmpty, reason: language.label);
      final names = language.voices.map((voice) => voice.name);
      expect(names.toSet(), hasLength(names.length));
    }
    final ids = allVoices.map((voice) => voice.id);
    expect(ids.toSet(), hasLength(ids.length));
    expect(voiceOf(3).name, 'Heart');
    expect(voiceOf(-1).name, 'Heart');
  });
}

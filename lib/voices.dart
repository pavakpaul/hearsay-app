/// The languages that Kokoro was made for. [code] is eSpeak NG's name.
enum Language {
  english('English (US)', 'en-us'),
  british('English (UK)', 'en-gb-x-rp'),
  chinese('Chinese', 'en-us'), // for the foreign words in it
  french('French', 'fr'),
  hindi('Hindi', 'hi'),
  italian('Italian', 'it'),
  japanese('Japanese', 'en-us'), // for the foreign words in it
  portuguese('Portuguese (Brazil)', 'pt-br'),
  spanish('Spanish', 'es');

  const Language(this.label, this.code);
  final String label, code;

  Iterable<Voice> get voices => allVoices.where((v) => v.language == this);
}

/// A voice, with its number in the model.
typedef Voice = ({int id, String name, Language language});

Voice voiceOf(int id) =>
    allVoices.firstWhere((v) => v.id == id, orElse: () => allVoices.first);

/// The first one of each language is what it starts with. Leaves out the voices
/// that Kokoro's makers rate low, and one
/// that speech recognition could not follow (Xiaoni).
const allVoices = <Voice>[
  (id: 3, name: 'Heart', language: Language.english),
  (id: 2, name: 'Bella', language: Language.english),
  (id: 6, name: 'Nicole', language: Language.english),
  (id: 9, name: 'Sarah', language: Language.english),
  (id: 14, name: 'Fenrir', language: Language.english),
  (id: 16, name: 'Michael', language: Language.english),
  (id: 18, name: 'Puck', language: Language.english),
  (id: 21, name: 'Emma', language: Language.british),
  (id: 22, name: 'Isabella', language: Language.british),
  (id: 25, name: 'Fable', language: Language.british),
  (id: 26, name: 'George', language: Language.british),
  (id: 45, name: 'Xiaobei', language: Language.chinese),
  (id: 47, name: 'Xiaoxiao', language: Language.chinese),
  (id: 48, name: 'Xiaoyi', language: Language.chinese),
  (id: 49, name: 'Yunjian', language: Language.chinese),
  (id: 50, name: 'Yunxi', language: Language.chinese),
  (id: 51, name: 'Yunxia', language: Language.chinese),
  (id: 52, name: 'Yunyang', language: Language.chinese),
  (id: 30, name: 'Siwis', language: Language.french),
  (id: 31, name: 'Alpha', language: Language.hindi),
  (id: 32, name: 'Beta', language: Language.hindi),
  (id: 33, name: 'Omega', language: Language.hindi),
  (id: 34, name: 'Psi', language: Language.hindi),
  (id: 35, name: 'Sara', language: Language.italian),
  (id: 36, name: 'Nicola', language: Language.italian),
  (id: 37, name: 'Alpha', language: Language.japanese),
  (id: 38, name: 'Gongitsune', language: Language.japanese),
  (id: 39, name: 'Nezumi', language: Language.japanese),
  (id: 40, name: 'Tebukuro', language: Language.japanese),
  (id: 41, name: 'Kumo', language: Language.japanese),
  (id: 42, name: 'Dora', language: Language.portuguese),
  (id: 43, name: 'Alex', language: Language.portuguese),
  (id: 28, name: 'Dora', language: Language.spanish),
  (id: 29, name: 'Alex', language: Language.spanish),
];

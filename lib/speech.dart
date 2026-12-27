import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart';

import 'model.dart';

/// English voices, with their numbers in the model.
const voices = {
  'Heart': 3,
  'Bella': 2,
  'Nicole': 6,
  'Sarah': 9,
  'Fenrir': 14,
  'Michael': 16,
  'Puck': 18,
};

typedef EngineOptions = ({
  String folder,
  String modelFile,
  bool accelerated,
  int threads,
});

EngineOptions engineOptions(
  KokoroModel model,
  Directory root, {
  required bool accelerated,
  required int threads,
}) => (
  folder: model.directory(root).path,
  modelFile: model.file,
  accelerated: accelerated,
  threads: threads,
);

typedef Clip = ({double seconds, double took});

/// Runs Kokoro in an isolate, so that the app stays responsive.
class Speech {
  Speech._(this._isolate, this._requests, this.loadTime);

  final Isolate _isolate;
  final SendPort _requests;
  final double loadTime; // in seconds

  static Future<Speech> start(EngineOptions options) async {
    final replies = ReceivePort();
    final isolate = await Isolate.spawn(
      _run,
      (replies.sendPort, options),
      onError: replies.sendPort,
      debugName: 'Kokoro',
    );
    final first = await replies.first;
    if (first case (SendPort port, double loadTime)) {
      return Speech._(isolate, port, loadTime);
    }
    isolate.kill();
    throw StateError('Kokoro did not start: ${(first as List).first}');
  }

  /// Writes [text] as speech to the WAV file [path].
  Future<Clip> synthesize(String text, int voice, String path) async {
    final reply = ReceivePort();
    _requests.send((text, voice, path, reply.sendPort));
    final result = await reply.first;
    if (result is Clip) return result;
    throw StateError('$result');
  }

  /// Frees the model once the work in progress has finished.
  Future<void> stop() async {
    final exit = ReceivePort();
    _isolate.addOnExitListener(exit.sendPort);
    _requests.send(null);
    await exit.first;
  }
}

Future<void> _run((SendPort, EngineOptions) start) async {
  final (replies, options) = start;
  final clock = Stopwatch()..start();
  initBindings();
  final tts = openKokoro(options);
  final requests = ReceivePort();
  replies.send((requests.sendPort, clock.elapsedMicroseconds / 1e6));
  await for (final request in requests) {
    if (request == null) break;
    final (text, voice, path, reply) =
        request as (String, int, String, SendPort);
    try {
      clock.reset();
      final audio = tts.generate(text: text, sid: voice);
      final took = clock.elapsedMicroseconds / 1e6;
      if (audio.samples.isEmpty) throw StateError('Kokoro made no sound.');
      final written = writeWave(
        filename: path,
        samples: audio.samples,
        sampleRate: audio.sampleRate,
      );
      if (!written) throw StateError('Could not save the speech.');
      final Clip clip = (
        seconds: audio.samples.length / audio.sampleRate,
        took: took,
      );
      reply.send(clip);
    } catch (error) {
      reply.send('$error');
    }
  }
  tts.free();
  requests.close();
}

OfflineTts openKokoro(EngineOptions options) {
  String file(String name) => p.join(options.folder, name);
  return OfflineTts(
    OfflineTtsConfig(
      model: OfflineTtsModelConfig(
        kokoro: OfflineTtsKokoroModelConfig(
          model: file(options.modelFile),
          voices: file('voices.bin'),
          tokens: file('tokens.txt'),
          dataDir: file('espeak-ng-data'),
          lexicon: '${file('lexicon-us-en.txt')},${file('lexicon-zh.txt')}',
        ),
        numThreads: options.threads,
        provider: options.accelerated ? 'nnapi' : 'cpu',
        debug: false,
      ),
    ),
  );
}

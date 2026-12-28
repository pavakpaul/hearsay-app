import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart';

import 'gpu.dart';
import 'japanese.dart';
import 'model.dart';
import 'voices.dart';

typedef EngineOptions = ({
  String folder,
  String modelFile,
  int threads,
  bool gpu,
});

EngineOptions engineOptions(
  KokoroModel model,
  Directory root, {
  required int threads,
}) => (
  folder: model.directory(root).path,
  modelFile: model.file,
  threads: threads,
  gpu: false,
);

/// The GPU has its own version of the model, but shares the other files.
EngineOptions gpuOptions(KokoroModel model, Directory root) => (
  folder: model.directory(root).path,
  modelFile: GpuModel.file(root).path,
  threads: 2, // for the few steps that the GPU can't do
  gpu: true,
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

  /// Writes [text] as speech to the WAV file [path]. Returns null if the CPU
  /// has to do it, because the GPU was stopped or made broken sound.
  Future<Clip?> synthesize(String text, int voice, String path) async {
    final reply = ReceivePort();
    _requests.send((text, voice, path, reply.sendPort));
    final result = await reply.first;
    if (result is Clip?) return result;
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
  final gpu = options.gpu ? Gpu.instance! : null;
  Japanese? japanese;
  _prepare(options.folder);
  final OfflineTts tts;
  gpu?.use(true);
  try {
    tts = openKokoro(options);
  } finally {
    gpu?.use(false); // another model may be opened on this thread later
  }
  if (gpu != null && gpu.takeResult() != GpuResult.done) {
    final why = gpu.message;
    tts.free();
    throw StateError('The GPU did not start: $why');
  }
  final requests = ReceivePort();
  replies.send((requests.sendPort, clock.elapsedMicroseconds / 1e6));
  await for (final request in requests) {
    if (request == null) break;
    final (text, voice, path, reply) =
        request as (String, int, String, SendPort);
    try {
      clock.reset();
      final language = voiceOf(voice).language;
      final audio = tts.generateWithConfig(
        text: language == Language.japanese
            ? (japanese ??= await Japanese.load()).encode(text)
            : text,
        config: OfflineTtsGenerationConfig(
          sid: voice,
          extra: {'lang': language.code},
        ),
      );
      final took = clock.elapsedMicroseconds / 1e6;
      switch (gpu?.takeResult()) {
        case GpuResult.stopped:
          reply.send(null);
          continue;
        case GpuResult.failed:
          throw StateError('The GPU failed: ${gpu!.message}');
        case GpuResult.done || null:
      }
      // Half precision can go wrong. Then the CPU makes this part instead.
      if (gpu != null && audio.samples.any((sample) => !sample.isFinite)) {
        reply.send(null);
        continue;
      }
      if (audio.samples.isEmpty) throw StateError('Kokoro made no sound.');
      final written = writeWave(
        filename: path,
        samples: gpu == null ? audio.samples : _quieter(audio.samples),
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

/// The GPU's version of the model is about 2 dB louder than the others.
Float32List _quieter(Float32List samples) =>
    Float32List.fromList([for (final sample in samples) sample * 0.805]);

const _tokens = 'hearsay-tokens.txt', _japanese = 'hearsay-japanese.txt';

/// Adds the lists that Japanese needs to the model in [folder].
void _prepare(String folder) {
  final tokens = File(p.join(folder, 'tokens.txt')).readAsStringSync();
  for (final (name, text) in [
    (_tokens, namedSpace(tokens)),
    (_japanese, soundList()),
  ]) {
    final file = File(p.join(folder, name));
    if (file.existsSync() && file.readAsStringSync() == text) continue;
    // Renamed when complete, as another isolate may be reading it.
    File('${file.path}.${Isolate.current.hashCode}')
      ..writeAsStringSync(text)
      ..renameSync(file.path);
  }
}

OfflineTts openKokoro(EngineOptions options) {
  String file(String name) => p.join(options.folder, name);
  return OfflineTts(
    OfflineTtsConfig(
      model: OfflineTtsModelConfig(
        kokoro: OfflineTtsKokoroModelConfig(
          model: file(options.modelFile),
          voices: file('voices.bin'),
          tokens: file(_tokens),
          dataDir: file('espeak-ng-data'),
          lexicon: [
            'lexicon-us-en.txt',
            'lexicon-zh.txt',
            _japanese,
          ].map(file).join(','),
        ),
        numThreads: options.threads,
        debug: false,
      ),
    ),
  );
}

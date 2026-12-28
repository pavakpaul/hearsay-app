// Installs a model as the app does and times it on this computer. On Linux:
// LD_LIBRARY_PATH=<folder of libsherpa-onnx-c-api.so> dart run tool/bench.dart <folder> [compact|full]
import 'dart:async';
import 'dart:io';

import 'package:hearsay/model.dart';
import 'package:hearsay/speech.dart';
import 'package:hearsay/text.dart';

Future<void> main(List<String> args) async {
  final root = Directory(args[0])..createSync(recursive: true);
  final model = KokoroModel.values.byName(args.elementAtOrNull(1) ?? 'full');
  final clock = Stopwatch()..start();
  await model.install(root, Completer<void>().future, (done) {
    if (done == null) {
      stdout.writeln('Downloaded after ${clock.elapsed.inSeconds} s');
    }
  });
  stdout.writeln('Installed after ${clock.elapsed.inSeconds} s');
  final speech = await Speech.start(engineOptions(model, root, threads: 4));
  stdout.writeln('Loaded in ${speech.loadTime} s');
  final chunks = chunkText(
    'Hello from Hearsay. It reads a Reddit post aloud. Dr. Smith likes ffmpeg and Xiaomi phones.',
  );
  for (final (i, chunk) in chunks.indexed) {
    final clip = (await speech.synthesize(
      chunk,
      3,
      '${root.path}/bench-$i.wav',
    ))!;
    stdout.writeln(
      '${(clip.seconds / clip.took).toStringAsFixed(2)}x, ${clip.seconds.toStringAsFixed(1)} s: $chunk',
    );
  }
  await speech.stop();
  stdout.writeln('Stopped cleanly');
}

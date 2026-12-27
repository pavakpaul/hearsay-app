// Checks android/app/src/main/cpp/runtime.cc on a computer, where the CPU plays
// the part of the GPU:
//   LD_PRELOAD=<libonnxruntime.so built from runtime.cc> \\
//     dart run tool/gpu_check.dart <model folder> <GPU model>
import 'dart:io';

import 'package:hearsay/gpu.dart';
import 'package:hearsay/speech.dart';

const text =
    'This sentence is long enough that making it takes a while, which leaves '
    'plenty of time to stop it halfway. Then a second one follows, so that '
    'there is also something left to skip.';

Future<void> main(List<String> args) async {
  final wave = '${Directory.systemTemp.createTempSync('hearsay').path}/a.wav';
  final cpu = await Speech.start((
    folder: args[0],
    modelFile: 'model.onnx',
    threads: 4,
    gpu: false,
  ));
  stdout.writeln('CPU: ${await cpu.synthesize(text, 3, wave)}');
  final Speech gpu;
  try {
    gpu = await Speech.start((
      folder: args[0],
      modelFile: args[1],
      threads: 2,
      gpu: true,
    ));
  } on StateError catch (error) {
    stdout.writeln('No GPU: ${error.message}');
    stdout.writeln('CPU afterwards: ${await cpu.synthesize(text, 3, wave)}');
    await cpu.stop();
    return;
  }
  void show(String name, Clip? clip) => stdout.writeln('$name: $clip');
  show('GPU', await gpu.synthesize(text, 3, wave));
  final clock = Stopwatch();
  var work = gpu.synthesize(text, 3, wave);
  await Future<void>.delayed(const Duration(milliseconds: 700));
  clock.start();
  Gpu.instance!.stop(true);
  show('Stopped halfway (should be null)', await work);
  stdout.writeln('  stopped after ${clock.elapsedMilliseconds} ms');
  show('CPU while the GPU is stopped', await cpu.synthesize(text, 3, wave));
  show('Not allowed (should be null)', await gpu.synthesize(text, 3, wave));
  Gpu.instance!.stop(false);
  work = gpu.synthesize(text, 3, wave);
  await Future<void>.delayed(const Duration(milliseconds: 700));
  Gpu.instance!
    ..stop(true)
    ..stop(false);
  show('Stopped and allowed at once (should be null)', await work);
  show('GPU again', await gpu.synthesize(text, 3, wave));
  await gpu.stop();
  await cpu.stop();
}

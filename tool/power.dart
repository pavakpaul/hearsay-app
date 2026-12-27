// Makes speech without playing it, to compare battery use. Not part of the app:
// flutter build apk --release --target-platform android-arm64 -t tool/power.dart
// Unplug the phone, start it, turn the screen off, and log the battery current
// with adb meanwhile. The periods are written to power.txt in the app's folder
// under Android/data. The full model has to be installed already.
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:hearsay/model.dart';
import 'package:hearsay/speech.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

const text =
    'The town library stayed open late on Thursdays, and that was when the regulars came in. '
    'Maria read old newspapers by the window, looking for stories about her grandfather. '
    'A student named Tom slept behind a wall of chemistry books, and nobody minded.';
const period = Duration(seconds: 45);
const settle = Duration(seconds: 10);
const plan = [0, 6, 2, 4, 0, 4, 2, 6, 0]; // threads; 0 is idle

final message = ValueNotifier('Starting…');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: ValueListenableBuilder(
            valueListenable: message,
            builder: (_, text, _) => Text(text),
          ),
        ),
      ),
    ),
  );
  // Keeps the processor on with the screen off, also when idle.
  final service = await AudioService.init(
    builder: BaseAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'io.github.pavakpaul.hearsay.reading',
      androidNotificationChannelName: 'Reading aloud',
      androidNotificationIcon: 'drawable/ic_notification',
    ),
  );
  service.mediaItem.add(const MediaItem(id: 'power', title: 'Power test'));
  service.playbackState.add(
    PlaybackState(
      playing: true,
      processingState: AudioProcessingState.buffering,
    ),
  );
  final log = File('${(await getExternalStorageDirectory())!.path}/power.txt');
  log.writeAsStringSync('');
  void write(String line) {
    log.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    message.value = line;
  }

  try {
    final root = await getApplicationSupportDirectory();
    final wave = '${(await getTemporaryDirectory()).path}/power.wav';
    await Future<void>.delayed(const Duration(seconds: 15));
    for (final threads in plan) {
      Speech? speech;
      if (threads > 0) {
        speech = await Speech.start(
          engineOptions(KokoroModel.full, root, threads: threads),
        );
      }
      await Future<void>.delayed(settle);
      final start = DateTime.now();
      var made = 0.0;
      if (speech == null) {
        await Future<void>.delayed(period);
      } else {
        while (DateTime.now().difference(start) < period) {
          made += (await speech.synthesize(text, 3, wave))!.seconds;
        }
      }
      final end = DateTime.now();
      write(
        '$threads ${start.millisecondsSinceEpoch ~/ 1000} ${end.millisecondsSinceEpoch ~/ 1000} ${made.toStringAsFixed(2)}',
      );
      await speech?.stop();
    }
    write('done');
  } catch (error) {
    write('error $error');
  }
  await service.stop();
}

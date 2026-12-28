import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show ClientException;
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'gpu.dart';
import 'model.dart';
import 'pace.dart';
import 'speech.dart';
import 'text.dart';

typedef ReadingOptions = ({
  KokoroModel model,
  int threads,
  int voice,
  bool gpu, // to save battery
});

/// What the screen shows.
@immutable
class ReadingStatus {
  const ReadingStatus({
    this.message = 'Ready.',
    this.progress,
    this.results = '',
    this.busy = false,
    this.paused = false,
    this.started = false,
  });

  final String message;
  final double? progress;
  final String results;
  final bool busy;
  final bool paused;
  final bool started; // there is something to hear
}

/// How far ahead to make speech, in seconds of listening. Making all of a long page at once would heat
/// the phone, and be wasted if you stop early.
const _stayAhead = 90.0;

/// The GPU uses less battery but is slower, so it only takes over when this
/// many seconds of speech are ready. Until then the CPU makes it.
const _enoughForGpu = 12.0;

const minSpeed = 0.5;
const maxSpeed = 2.0;
const threadCounts = [2, 4, 6];

const _rewindControl = MediaControl(
  androidIcon: 'drawable/ic_rewind',
  label: 'Back 5 seconds',
  action: MediaAction.rewind,
);

/// Makes and plays speech. Android keeps it running in the background, with
/// controls on the lock screen and for headsets.
class Reader extends BaseAudioHandler {
  Reader() {
    _player.playbackEventStream.listen(
      (_) => _publish(),
      onError: (Object error) => _fail(error, _run),
    );
    _player.errorStream.listen((error) => _fail(error, _run));
    _player.playingStream.listen((playing) {
      // A call or another app can also pause the speech.
      if (_busy && _started && _paused == playing) {
        _paused = !playing;
        _show(status.value.message);
      }
      _publish();
    });
  }

  static Future<Reader> start() async {
    final reader = await AudioService.init(
      builder: Reader.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'io.github.pavakpaul.hearsay.reading',
        androidNotificationChannelName: 'Reading aloud',
        androidNotificationIcon: 'drawable/ic_notification',
      ),
    );
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    session.interruptionEventStream.listen(reader._interrupt);
    // Headphones were unplugged.
    session.becomingNoisyEventStream.listen((_) => reader.pause());
    await reader._loadSettings();
    reader._deleteSpeech(); // if the app was closed while reading
    return reader;
  }

  final status = ValueNotifier(const ReadingStatus());

  /// The text that was last read, which may have come from another app.
  final text = ValueNotifier('');

  ReadingOptions options = (
    model: KokoroModel.full,
    threads: 6,
    voice: voices.values.first,
    gpu: false,
  );

  /// How fast speech plays. It can change while reading.
  final speed = ValueNotifier(1.0);

  final _player = AudioPlayer(handleInterruptions: false); // see _interrupt
  Speech? _speech;
  EngineOptions? _loaded;
  Speech? _gpuSpeech;
  EngineOptions? _gpuLoaded;
  var _gpuTested = false; // it has made speech
  Future<void>? _gpuOpening; // while its model loads
  String? _gpuProblem; // until the app restarts

  var _run = 0; // changes when reading starts or stops
  Future<void> _last = Future.value(); // the previous reading, until it ends
  var _busy = false;
  var _paused = false;
  var _interrupted = false; // paused by a call, until it ends
  var _ended = Completer<void>(); // when this reading is stopped
  var _started = false; // the player has something to play
  var _allMade = false;
  final _seconds = <double>[]; // the length of each part

  static Future<File> _file(String name) async =>
      File(p.join((await getApplicationSupportDirectory()).path, name));

  // SelectionActivity.kt also reads these.
  static Future<File> _settings() => _file('settings.json');

  Future<void> _loadSettings() async {
    try {
      final saved = jsonDecode(await (await _settings()).readAsString());
      if (saved['speed'] case final num saved) await setSpeed(saved.toDouble());
      T known<T>(Iterable<T> all, Object? saved, T other) =>
          all.contains(saved) ? saved as T : other;
      options = (
        model: KokoroModel.values.firstWhere(
          (model) => model.folder == saved['model'],
          orElse: () => options.model,
        ),
        threads: known(threadCounts, saved['threads'], options.threads),
        voice: known(voices.values, saved['voice'], options.voice),
        gpu: Gpu.instance != null && saved['gpu'] == true,
      );
    } catch (_) {
      // Nothing has been saved yet, or it can't be read.
    }
    final trying = await _tryingGpu();
    if (!trying.existsSync()) return;
    trying.deleteSync();
    if (!options.gpu) return;
    options = (
      model: options.model,
      threads: options.threads,
      voice: options.voice,
      gpu: false,
    );
    await saveSettings();
    _show(
      'The app closed while it was starting the GPU, so "Save battery" is now off.',
    );
  }

  Future<void> saveSettings() async {
    try {
      final settings = jsonEncode({
        'model': options.model.folder,
        'threads': options.threads,
        'voice': options.voice,
        'gpu': options.gpu,
        'speed': speed.value,
      });
      final file = await _settings();
      // Renamed, so that it is never half written.
      File('${file.path}.new')
        ..writeAsStringSync(settings, flush: true)
        ..renameSync(file.path);
    } on FileSystemException {
      // Then the choice only lasts until the app restarts.
    }
  }

  /// There while the GPU does something for the first time. A bad driver can
  /// close the app, and it would do so at every reading.
  static Future<File> _tryingGpu() => _file('trying-gpu');

  Future<T> _tryGpu<T>(Future<T> Function() work) async {
    final trying = await _tryingGpu();
    trying.createSync();
    try {
      return await work();
    } finally {
      if (trying.existsSync()) trying.deleteSync();
    }
  }

  void _show(String message, {double? progress, String? results}) {
    status.value = ReadingStatus(
      message: message,
      progress: progress,
      results: results ?? status.value.results,
      busy: _busy,
      paused: _paused,
      started: _started,
    );
  }

  /// Tells Android what is going on.
  void _publish() {
    final waiting =
        !_started ||
        (_player.processingState == ProcessingState.completed && !_allMade);
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          _paused ? MediaControl.play : MediaControl.pause,
          MediaControl.skipToNext,
          _rewindControl,
          MediaControl.stop,
        ],
        androidCompactActionIndices: const [0, 1, 2],
        processingState: !_busy
            ? AudioProcessingState.idle
            : waiting
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        // Android may not let speech go on after a call if it has seen a pause.
        playing: _busy && (!_paused || _interrupted),
        updatePosition: _player.position,
        speed: speed.value,
        queueIndex: _player.currentIndex,
      ),
    );
  }

  Future<void> read(String text) async {
    final options = this.options;
    this.text.value = text;
    final run = _newRun(busy: true);
    _seconds.clear();
    final title = text.trim().split('\n').first;
    mediaItem.add(
      MediaItem(
        id: 'reading',
        title: title.length > 100 ? '${title.substring(0, 100)}…' : title,
        artist: 'Hearsay',
      ),
    );
    _show('Starting…', results: '');
    _publish();
    await _player.stop();
    final reading = _last.then((_) => _read(text, options, run));
    _last = reading;
    await reading;
  }

  /// Ends the reading that is going on. Nothing here may wait, so that two
  /// readings can't get the same number.
  int _newRun({required bool busy}) {
    _ended.complete();
    _ended = Completer();
    _busy = busy;
    _paused = false;
    _interrupted = false;
    _started = false;
    _allMade = false;
    Gpu.instance?.stop(true); // what it is making isn't needed any more
    return ++_run;
  }

  Future<void> _end(String message) async {
    _newRun(busy: false);
    _show(message);
    _publish();
    await _player.stop();
    _deleteSpeech();
    if (!_busy) await (await AudioSession.instance).setActive(false);
  }

  /// The speech takes up space, and may be private.
  void _deleteSpeech() {
    _last = _last.then((_) async {
      if (_busy) return; // the new reading does it
      try {
        final folder = await _speechFolder();
        if (folder.existsSync()) folder.deleteSync(recursive: true);
      } on FileSystemException {
        // The next reading tries again.
      }
    });
  }

  static Future<Directory> _speechFolder() async =>
      Directory(p.join((await getTemporaryDirectory()).path, 'speech'));

  @override
  Future<void> stop() => _end('Stopped.');

  @override
  Future<void> pause() async {
    if (!_busy) return;
    _paused = true;
    _interrupted = false;
    _show(status.value.message);
    _publish();
    await _player.pause();
  }

  @override
  Future<void> play() async {
    if (!_busy) return;
    _paused = false;
    _interrupted = false;
    _show(status.value.message);
    _publish();
    if (_started) unawaited(_player.play()); // completes when speech ends
  }

  /// Another app wants to be heard, such as for a call.
  Future<void> _interrupt(AudioInterruptionEvent event) async {
    if (!event.begin) {
      if (_interrupted) await play();
    } else if (_busy && (!_paused || _interrupted)) {
      _paused = true;
      // Otherwise the other app keeps the sound, and speech stays paused.
      _interrupted = event.type != AudioInterruptionType.unknown;
      _show(status.value.message);
      _publish();
      await _player.pause();
    }
  }

  @override
  Future<void> skipToNext() async {
    if (_started && _player.hasNext) await _player.seekToNext();
  }

  @override
  Future<void> skipToPrevious() async {
    if (!_started) return;
    if (_player.position.inSeconds < 3 && _player.hasPrevious) {
      await _player.seekToPrevious();
    } else {
      await _player.seek(Duration.zero);
    }
  }

  /// Goes back 5 seconds, into the part before if needed.
  @override
  Future<void> rewind() async {
    if (!_started) return;
    final (part, second) = goBack(
      _seconds,
      part: _player.currentIndex ?? 0,
      second: _player.position.inMilliseconds / 1000,
      by: 5,
    );
    await _player.seek(
      Duration(milliseconds: (second * 1000).round()),
      index: part,
    );
  }

  @override
  Future<void> setSpeed(double speed) async {
    this.speed.value = speed.clamp(minSpeed, maxSpeed);
    await _player.setSpeed(this.speed.value);
    _publish();
  }

  // The app was swiped away from the recent apps.
  @override
  Future<void> onTaskRemoved() async {
    if (_paused || !_busy) await stop();
  }

  Future<void> _fail(Object error, int run) async {
    if (run != _run || !_busy) return;
    await _end(switch (error) {
      SocketException() ||
      TlsException() ||
      TimeoutException() ||
      ClientException() => 'The download stopped. Check the internet connection, and try again to go on with it.',
      FileSystemException() =>
        'That could not be saved. Is there enough space on the phone? ($error)',
      _ => 'That did not work: $error',
    });
  }

  Future<void> _read(String text, ReadingOptions options, int run) async {
    bool stopped() => run != _run;
    if (stopped()) return;
    Gpu.instance?.stop(false);
    try {
      final chunks = chunkText(text);
      if (chunks.isNotEmpty) {
        await _load(options, stopped);
        if (stopped()) return;
        await _speak(chunks, options, run);
        if (stopped()) return;
      }
      await _end(chunks.isEmpty ? 'There is nothing to read.' : 'Finished.');
    } catch (error) {
      await _fail(error, run);
    }
  }

  /// Loads the voice before it is needed, if it has been downloaded.
  void loadVoice() {
    final options = this.options;
    _last = _last.then((_) async {
      try {
        final root = await getApplicationSupportDirectory();
        if (_busy || !options.model.isInstalled(root)) return;
        await _open(
          engineOptions(options.model, root, threads: options.threads),
        );
      } catch (_) {
        // Reading tries again, and shows what is wrong.
      }
    });
  }

  Future<void> _installGpuModel(Directory root, Future<void> ended) async {
    try {
      await GpuModel.install(root, ended, (done) {
        if (!_busy) return;
        _show(
          done == null
              ? 'Checking the GPU model…'
              : 'Downloading the GPU model (${GpuModel.size}), ${(done * 100).round()}%',
          progress: done,
        );
      });
    } catch (_) {
      // The CPU does this reading, and the next one tries again.
    }
  }

  Future<void> _open(EngineOptions wanted) async {
    if (_loaded == wanted) return;
    await _speech?.stop();
    _speech = null;
    _loaded = null;
    _speech = await Speech.start(wanted);
    _loaded = wanted;
  }

  Future<void> _load(ReadingOptions options, bool Function() stopped) async {
    final model = options.model;
    final ended = _ended.future;
    final root = await getApplicationSupportDirectory();
    // A new reading may be waiting for the unpacking to end.
    await model.install(root, ended, (done) {
      if (!_busy) return;
      _show(
        done == null
            ? 'Unpacking the voice model. This can take a minute or two…'
            : 'Downloading the voice model (${model.size}), ${(done * 100).round()}%',
        progress: done,
      );
    });
    if (options.gpu) {
      if (stopped()) return;
      await _installGpuModel(root, ended);
    } else {
      await _closeGpu(); // frees its memory
    }
    final wanted = engineOptions(model, root, threads: options.threads);
    if (stopped() || _loaded == wanted) return;
    _show('Loading the voice model…');
    await _open(wanted);
  }

  /// Loads the GPU's model while the CPU goes on making speech.
  Future<void> _openGpu(EngineOptions wanted) async {
    try {
      final old = _gpuSpeech;
      _gpuSpeech = null;
      _gpuLoaded = null;
      await old?.stop();
      _gpuTested = false;
      _gpuSpeech = await _tryGpu(() => Speech.start(wanted));
      _gpuLoaded = wanted;
    } catch (error) {
      _gpuProblem = '$error';
    } finally {
      _gpuOpening = null;
    }
  }

  Future<void> _closeGpu() async {
    await _gpuOpening;
    final speech = _gpuSpeech;
    _gpuSpeech = null;
    _gpuLoaded = null;
    await speech?.stop();
  }

  /// Makes speech on the GPU. Returns null if the CPU has to do it.
  Future<Clip?> _makeOnGpu(
    String text,
    ReadingOptions options,
    String path,
  ) async {
    if (!options.gpu || !_started || _gpuProblem != null) return null;
    try {
      final root = await getApplicationSupportDirectory();
      if (!GpuModel.isInstalled(root)) return null;
      final wanted = gpuOptions(options.model, root);
      if (_gpuOpening != null) return null;
      if (_gpuLoaded != wanted) {
        _gpuOpening = _openGpu(wanted);
        return null;
      }
      if (_ahead < _enoughForGpu) return null;
      Future<Clip?> make() => _gpuSpeech!.synthesize(text, options.voice, path);
      if (_gpuTested) return await make();
      final clip = await _tryGpu(make);
      _gpuTested = clip != null;
      return clip;
    } catch (error) {
      _gpuProblem = '$error';
      return null;
    }
  }

  /// Seconds of listening that are ready but not yet spoken.
  double get _ahead {
    if (!_started) return _seconds.fold(0.0, (sum, s) => sum + s) / speed.value;
    if (_player.processingState == ProcessingState.completed) return 0;
    final rest = _seconds.skip(_player.currentIndex ?? 0);
    final position = _player.position.inMilliseconds / 1000;
    final left = rest.fold(0.0, (sum, s) => sum + s) - position;
    return max(0, left / speed.value);
  }

  Future<void> _speak(
    List<String> chunks,
    ReadingOptions options,
    int run,
  ) async {
    bool stopped() => run != _run;
    final speech = _speech!;
    final wait = Stopwatch()..start();
    var characters = 0, waited = 0.0;
    final ended = _ended.future;
    final folder = await _speechFolder();
    if (folder.existsSync()) folder.deleteSync(recursive: true);
    folder.createSync(recursive: true);

    final ready = <AudioSource>[]; // before playback starts
    var made = 0.0, took = 0.0, first = 0.0, gaps = 0, onGpu = 0;
    for (final (i, chunk) in chunks.indexed) {
      while (!stopped() && _ahead > _stayAhead) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (stopped()) return;
      final path = p.join(folder.path, '$run-$i.wav');
      var clip = await _makeOnGpu(chunk, options, path);
      if (stopped()) return;
      if (clip != null) onGpu++;
      clip ??= (await speech.synthesize(chunk, options.voice, path))!;
      if (stopped()) return;
      made += clip.seconds;
      took += clip.took;
      characters += chunk.length;
      if (i == 0) first = clip.took;
      _seconds.add(clip.seconds);
      final last = i == chunks.length - 1;
      final source = AudioSource.file(path);
      if (!_started) {
        ready.add(source);
        final start = canStart(
          ready: made / speed.value,
          next: chunks.skip(i + 1).map((chunk) => chunk.length),
          rate: characters / made * speed.value,
          speed: made / took / speed.value,
        );
        if (start) {
          await _player.setAudioSources(ready);
          if (stopped()) return;
          _started = true;
          waited = wait.elapsedMilliseconds / 1000;
          if (!_paused) unawaited(_player.play());
        }
      } else {
        // The speech ran out before this part was ready.
        final ranOut = _player.processingState == ProcessingState.completed;
        await _player.addAudioSource(source);
        if (stopped()) return;
        if (ranOut) {
          gaps++;
          await _player.seek(Duration.zero, index: i);
        }
      }
      _allMade = last;
      _show(
        'Reading. ${i + 1} of ${chunks.length} parts are ready.',
        results:
            '${(made / took).toStringAsFixed(2)}× as fast as speech\n'
            '${made.toStringAsFixed(1)} s of speech made in ${took.toStringAsFixed(1)} s\n'
            'Speech started after ${waited.toStringAsFixed(1)} s'
            ' (the first part took ${first.toStringAsFixed(1)} s)\n'
            'Loading the voice took ${speech.loadTime.toStringAsFixed(1)} s\n'
            'Pauses to wait for speech: $gaps\n'
            '${_loaded!.modelFile}, ${_loaded!.threads} threads'
            '${options.gpu ? '\nParts made on the GPU: $onGpu' : ''}'
            '${_gpuProblem == null ? '' : '\n$_gpuProblem'}',
      );
      _publish();
    }
    final finished = _player.playbackEventStream.firstWhere(
      (event) =>
          event.processingState == ProcessingState.completed &&
          event.currentIndex == chunks.length - 1,
    );
    await Future.any([finished, ended]);
  }
}

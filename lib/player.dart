import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' show ClientException;
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'gpu.dart';
import 'model.dart';
import 'pace.dart';
import 'recordings.dart';
import 'speech.dart';
import 'text.dart';
import 'voices.dart';

typedef ReadingOptions = ({
  KokoroModel model,
  int threads,
  int voice,
  bool gpu, // to save battery
});

/// The files with all parts of a text.
typedef _Made = ({String text, ReadingOptions options, List<String> parts});

extension on _Made {
  bool isFor(String text, ReadingOptions options) =>
      this.text == text &&
      this.options.model == options.model &&
      this.options.voice == options.voice;
}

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
    this.silent = false,
  });

  final String message;
  final double? progress;
  final String results;
  final bool busy;
  final bool paused;
  final bool started; // there is something to hear
  final bool silent; // only making an audio file
}

/// A recording that plays, maybe while an audio file is being made.
typedef Listening = ({Recording recording, bool paused, bool started});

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

const _resume = 'resume';
final _resumeControl = MediaControl.custom(
  androidIcon: 'drawable/audio_service_play_arrow',
  label: 'Resume',
  name: _resume,
);

/// Makes and plays speech. Android keeps it running in the background, with
/// controls on the lock screen and for headsets.
class Reader extends BaseAudioHandler {
  Reader() {
    _player.playbackEventStream.listen(
      (_) => _publish(),
      onError: (Object error) => _playerFailed(error),
    );
    _player.errorStream.listen(_playerFailed);
    _player.playingStream.listen((playing) {
      // A call or another app can also pause the speech.
      if (_audible && _started && _paused == playing) _paused = !playing;
      _refresh();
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

  /// What is being read, or made into an audio file.
  final status = ValueNotifier(const ReadingStatus());

  /// The recording that plays. Null if there is none.
  final listening = ValueNotifier<Listening?>(null);

  /// What went wrong with a recording.
  Stream<String> get problems => _problems.stream;
  final _problems = StreamController<String>.broadcast();

  /// The text that was last read, which may have come from another app.
  final text = ValueNotifier('');

  ReadingOptions options = (
    model: KokoroModel.full,
    threads: 6,
    voice: allVoices.first.id,
    gpu: false,
  );

  /// What happens to the audio file that was asked for. Null if there is none.
  final saveStatus = ValueNotifier<String?>(null);

  static const _files = MethodChannel('hearsay/save');

  /// Whether this phone can save audio files.
  static Future<bool> canSave() async {
    try {
      return await _files.invokeMethod<bool>('canSave') ?? false;
    } on MissingPluginException {
      return false; // This platform has no way to save yet.
    }
  }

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
  var _busy = false; // reading, or making an audio file
  var _paused = false;
  var _interrupted = false; // paused by a call, until it ends
  var _ended = Completer<void>(); // when this reading is stopped
  var _started = false; // the player has something to play
  var _allMade = false;
  var _silent = false; // making an audio file without playing it
  var _saveAsked = false; // the reading is to be saved when it is all made
  Future<void>? _saving;
  _Made? _made; // the last speech that is complete, until the next reading
  final _seconds = <double>[]; // the length of each part

  // A recording can play while an audio file is being made. The player is for
  // one thing at a time, so _paused, _interrupted and _started are about the
  // recording if there is one, and else about the reading.
  Recording? _recording;
  Completer<void>? _recordingEnded; // when it is stopped

  /// Whether there is something to listen to, now or when it is ready.
  bool get _audible => _recording != null || _busy && !_silent;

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
        voice: known(
          allVoices.map((voice) => voice.id),
          saved['voice'],
          options.voice,
        ),
        gpu: Gpu.instance != null && saved['gpu'] == true,
      );
    } catch (_) {
      // Nothing has been saved yet, or it can't be read.
    }
    if (Gpu.instance == null) await _deleteGpuModel();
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

  /// Older versions also downloaded it where it can't work.
  static Future<void> _deleteGpuModel() async {
    try {
      final model = GpuModel.file(await getApplicationSupportDirectory());
      for (final file in [model, File('${model.path}.partial')]) {
        if (file.existsSync()) file.deleteSync();
      }
    } on FileSystemException {
      // It only takes up space.
    }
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
      paused: _recording == null && _paused,
      started: _recording == null && _started,
      silent: _silent,
    );
  }

  /// Shows a change in what is playing.
  void _refresh() {
    if (_recording case final recording?) {
      listening.value = (
        recording: recording,
        paused: _paused,
        started: _started,
      );
    } else if (_busy) {
      _show(status.value.message);
    }
    _publish();
  }

  // Not the text itself or the name of a recording, which may be private: this
  // is on the lock screen.
  MediaItem get _item => switch (_recording) {
    final recording? => MediaItem(
      id: 'recording-${recording.id}',
      title: 'Playing a recording',
      artist: 'Hearsay',
      duration: recording.length,
    ),
    null => MediaItem(
      id: _silent ? 'making' : 'reading',
      title: _silent ? 'Making an audio file' : 'Reading aloud',
      artist: 'Hearsay',
    ),
  };

  /// Tells Android what is going on.
  void _publish() {
    if ((_busy || _recording != null) && mediaItem.value != _item) {
      mediaItem.add(_item);
    }
    final waiting =
        !_started ||
        (_recording == null &&
            _player.processingState == ProcessingState.completed &&
            !_allMade);
    // Android may put the app to sleep when it is paused, but the audio file
    // still has to be made. So it hears that something plays, with a button to
    // go on instead of its own.
    final working = _audible && _paused && making;
    final toggle = !_paused
        ? MediaControl.pause
        : working
        ? _resumeControl
        : MediaControl.play;
    playbackState.add(
      PlaybackState(
        controls: [
          if (_audible) ...[
            MediaControl.skipToPrevious,
            toggle,
            MediaControl.skipToNext,
            _rewindControl,
          ],
          MediaControl.stop,
        ],
        systemActions: {if (_recording != null) MediaAction.seek},
        androidCompactActionIndices: _audible ? const [0, 1, 2] : const [0],
        processingState: !_busy && _recording == null
            ? AudioProcessingState.idle
            : waiting
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        // Android may not let speech go on after a call if it has seen a pause.
        playing: !_audible ? _busy : !_paused || _interrupted || working,
        updatePosition: _player.position,
        speed: _paused ? 0 : speed.value,
        queueIndex: _player.currentIndex,
      ),
    );
  }

  Future<void> read(String text) => _start(text, silent: false);

  /// Plays an audio file that was saved before, from where you stopped. An audio
  /// file that is being made goes on, but a reading ends.
  Future<void> playRecording(Recording recording) async {
    if (_busy && !_silent) {
      _newRun(busy: false);
      saveStatus.value = null;
      _show('Stopped.');
      _deleteSpeech();
    }
    _endRecording();
    final ended = (_recordingEnded = Completer()).future;
    _recording = recording;
    _refresh();
    bool stopped() => _recordingEnded?.future != ended;
    Timer? timer;
    // It doesn't wait for a reading before it, which may still have to finish
    // making or unpacking something.
    try {
      await _player.stop();
      final place = (await Recordings.places())[recording.id];
      if (stopped()) return;
      await _player.setAudioSource(
        AudioSource.uri(Uri.parse(recording.uri)),
        initialPosition: place,
      );
      if (stopped()) return;
      _started = true;
      _refresh();
      if (!_paused) unawaited(_player.play());
      // Android may close the app without a warning.
      timer = Timer.periodic(const Duration(seconds: 10), (_) => _keepPlace());
      final finished = _player.playbackEventStream.firstWhere(
        (event) => event.processingState == ProcessingState.completed,
      );
      await Future.any([finished, ended]);
      if (!stopped()) await stopRecording();
    } catch (_) {
      if (!stopped()) await _failRecording();
    } finally {
      timer?.cancel();
    }
  }

  /// Shows the new name if it is the one that plays.
  void renamed(Recording recording) {
    if (_recording?.id != recording.id) return;
    _recording = recording;
    _refresh();
  }

  /// Nothing here may wait, as with [_newRun].
  void _endRecording() {
    if (_recording == null) return;
    _keepPlace();
    _recording = null;
    _recordingEnded?.complete();
    _recordingEnded = null;
    _paused = false;
    _interrupted = false;
    _started = false;
    listening.value = null;
  }

  Future<void> stopRecording() async {
    if (_recording == null) return;
    _endRecording();
    _publish();
    await _player.stop();
    await _release();
  }

  /// Plays the next recording in the library, or an earlier one.
  Future<void> _skipRecording(int by) async {
    final from = _recording;
    if (from == null) return;
    final next = neighbour(await Recordings.list(), from.id, by);
    if (next != null && _recording?.id == from.id) await playRecording(next);
  }

  Future<void> _failRecording() async {
    await stopRecording();
    _problems.add('This recording can\'t be played. Was the file deleted?');
  }

  /// Lets other apps play again, if nothing plays here.
  Future<void> _release() async {
    final session = await AudioSession.instance;
    if (!_audible) await session.setActive(false);
  }

  /// Remembers where the recording is, to go on from there next time.
  void _keepPlace() {
    final recording = _recording;
    final length = _player.duration;
    if (recording == null || !_started || length == null) return;
    unawaited(
      Recordings.setPlace(recording.id, placeToKeep(_player.position, length)),
    );
  }

  /// Where the recording is.
  Stream<Duration> get position => _player.positionStream;
  Duration? get length => _started ? _player.duration : null;

  /// Whether an audio file would be lost if something else started now.
  bool get making => _busy && (_silent || _saveAsked || _saving != null);

  /// Makes an audio file of [text], or of what is being read now.
  Future<void> save(String text) async {
    if (_busy) {
      if (making) return;
      _saveAsked = true;
      saveStatus.value = 'It will be saved when all parts are ready.';
      if (_allMade) _export();
    } else {
      await _start(text, silent: true);
    }
  }

  Future<void> _start(String text, {required bool silent}) async {
    final options = this.options;
    this.text.value = text;
    final made = _made;
    if (!silent) _endRecording();
    final run = _newRun(busy: true);
    _silent = silent;
    _saveAsked = silent;
    saveStatus.value = null;
    // It may have been read just now.
    if (silent && made != null && made.isFor(text, options)) _made = made;
    _seconds.clear();
    _show('Starting…', results: '');
    _publish();
    if (_recording == null) await _player.stop();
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
    if (_recording == null) {
      _paused = false;
      _interrupted = false;
      _started = false;
    }
    _allMade = false;
    _silent = false;
    _saveAsked = false;
    _made = null;
    if (_saving != null) unawaited(_files.invokeMethod('cancel'));
    Gpu.instance?.stop(true); // what it is making isn't needed any more
    return ++_run;
  }

  Future<void> _end(String message, {bool keep = false}) async {
    final made = _made;
    if (_saveAsked || _saving != null) saveStatus.value = null;
    _newRun(busy: false);
    if (keep) _made = made;
    _show(message);
    _publish();
    if (_recording == null) await _player.stop();
    if (!keep) _deleteSpeech();
    await _release();
  }

  /// The speech takes up space, and may be private.
  void _deleteSpeech() {
    _last = _last.then((_) async {
      if (_busy || _made != null) return; // the new reading does it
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
  Future<void> stop() => _recording == null ? stopReading() : stopRecording();

  /// Also stops making an audio file.
  Future<void> stopReading() => _end('Stopped.');

  /// The button of a headset.
  @override
  Future<void> click([MediaButton button = MediaButton.media]) =>
      button == MediaButton.media && _paused ? play() : super.click(button);

  @override
  Future<void> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (name == _resume) await play();
  }

  @override
  Future<void> pause() async {
    if (!_audible) return;
    _paused = true;
    _interrupted = false;
    _refresh();
    _keepPlace();
    await _player.pause();
  }

  @override
  Future<void> play() async {
    if (!_audible) return;
    _paused = false;
    _interrupted = false;
    _refresh();
    if (_started) unawaited(_player.play()); // completes when speech ends
  }

  /// Another app wants to be heard, such as for a call.
  Future<void> _interrupt(AudioInterruptionEvent event) async {
    if (!event.begin) {
      if (_interrupted) await play();
    } else if (_audible && (!_paused || _interrupted)) {
      _paused = true;
      // Otherwise the other app keeps the sound, and speech stays paused.
      _interrupted = event.type != AudioInterruptionType.unknown;
      _refresh();
      await _player.pause();
    }
  }

  @override
  Future<void> skipToNext() async {
    if (_recording != null) return _skipRecording(1);
    if (_started && _player.hasNext) await _player.seekToNext();
  }

  @override
  Future<void> skipToPrevious() async {
    if (_recording != null) return _skipRecording(-1);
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
    if (_recording != null) {
      return seek(_player.position - const Duration(seconds: 5));
    }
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

  /// Moves through a recording.
  @override
  Future<void> seek(Duration position) async {
    if (!_started || _recording == null) return;
    await _player.seek(position.isNegative ? Duration.zero : position);
    _keepPlace();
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
    if (_audible ? _paused : !_busy) await stop();
  }

  Future<void> _playerFailed(Object error) async {
    if (_recording != null) return _failRecording();
    // Making an audio file doesn't use the player.
    if (_audible) await _fail(error, _run);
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
      final chunks = chunkText(text, voiceOf(options.voice).language);
      if (_made != null) {
        _export();
      } else if (chunks.isNotEmpty) {
        await _load(options, stopped);
        if (stopped()) return;
        await _speak(text, chunks, options, run);
      }
      await _saving; // before its parts are deleted
      if (stopped()) return;
      await _end(
        chunks.isEmpty ? 'There is nothing to read.' : 'Finished.',
        keep: chunks.isNotEmpty,
      );
    } catch (error) {
      await _fail(error, run);
    }
  }

  /// Writes the complete speech to a file, while it may still be playing.
  void _export() {
    final (:text, options: _, :parts) = _made!;
    final run = _run;
    _saveAsked = false;
    saveStatus.value = 'Saving the audio file…';
    if (_silent) _show('Saving the audio file…');
    Future<void> write() async {
      String? message;
      try {
        final name = await _files.invokeMethod<String>('save', {
          'parts': parts,
          'name': fileName(text),
        });
        if (name != null) {
          message = 'Saved as "$name", in the library and in Downloads.';
        }
      } on PlatformException catch (error) {
        message = 'The audio could not be saved: ${error.message}';
      }
      _saving = null;
      if (run == _run) saveStatus.value = message;
    }

    _saving = write();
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
    if (!options.gpu || !(_started || _silent) || _gpuProblem != null) {
      return null;
    }
    try {
      final root = await getApplicationSupportDirectory();
      if (!GpuModel.isInstalled(root)) return null;
      final wanted = gpuOptions(options.model, root);
      if (_gpuOpening != null) return null;
      if (_gpuLoaded != wanted) {
        _gpuOpening = _openGpu(wanted);
        return null;
      }
      if (!_silent && _ahead < _enoughForGpu) return null;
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
    String text,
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

    final parts = <String>[];
    final ready = <AudioSource>[]; // before playback starts
    var made = 0.0, took = 0.0, first = 0.0, gaps = 0, onGpu = 0;
    for (final (i, chunk) in chunks.indexed) {
      // To save it, all of it has to be made.
      while (!stopped() && !_saveAsked && _ahead > _stayAhead) {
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
      parts.add(path);
      final last = i == chunks.length - 1;
      if (last) _made = (text: text, options: options, parts: parts);
      if (_silent) {
        final percent = 100 * (i + 1) ~/ chunks.length;
        _show('Making the audio, $percent%', progress: (i + 1) / chunks.length);
        if (last) _export();
        continue;
      }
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
      if (last && _saveAsked) _export();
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
    if (_silent) return;
    final finished = _player.playbackEventStream.firstWhere(
      (event) =>
          event.processingState == ProcessingState.completed &&
          event.currentIndex == chunks.length - 1,
    );
    await Future.any([finished, ended]);
  }
}

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'model.dart';
import 'reader.dart';
import 'speech.dart';
import 'text.dart';

void main() => runApp(const HearsayApp());

class HearsayApp extends StatelessWidget {
  const HearsayApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Hearsay',
    theme: ThemeData(colorSchemeSeed: Colors.teal),
    darkTheme: ThemeData(
      colorSchemeSeed: Colors.teal,
      brightness: Brightness.dark,
    ),
    home: const HomePage(),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _share = MethodChannel('hearsay/share');

  final _text = TextEditingController(
    text:
        'Hello! This is Hearsay, reading on your phone. '
        'Share a Reddit post with the app, or paste some text here.',
  );
  late final AudioPlayer _player = AudioPlayer();

  var _model = KokoroModel.full;
  var _accelerated = false;
  var _threads = 4;
  var _voice = voices.keys.first;

  Speech? _speech;
  EngineOptions? _loaded;
  var _run = 0; // changes when reading starts or stops
  Future<void> _last = Future.value(); // the previous reading, until it ends
  var _busy = false;
  var _status = 'Ready.';
  var _results = '';
  double? _progress;

  @override
  void initState() {
    super.initState();
    _share.setMethodCallHandler((_) => _takeShared());
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeShared());
  }

  @override
  void dispose() {
    _run++;
    _player.dispose();
    _speech?.stop();
    _text.dispose();
    super.dispose();
  }

  Future<void> _takeShared() async {
    final String? shared;
    try {
      shared = await _share.invokeMethod<String>('take');
    } on MissingPluginException {
      return; // This platform has no share menu yet.
    }
    if (shared == null || shared.trim().isEmpty || !mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    final link = findLink(shared);
    // A longer text that only mentions a link is meant to be read itself.
    if (link != null && shared.length < link.toString().length + 400) {
      await _open(link);
    } else {
      _text.text = shared;
      await _read();
    }
  }

  Future<void> _open(Uri link) async {
    await _stop();
    if (!mounted) return;
    final found = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => PageReader(link)));
    if (found == null || !mounted) return;
    _text.text = found;
    await _read();
  }

  void _show(String status, {double? progress}) {
    if (!mounted) return;
    setState(() {
      _status = status;
      _progress = progress;
    });
  }

  Future<void> _stop() async {
    _run++;
    await _player.stop();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _read() async {
    final link = findLink(_text.text);
    if (link != null && _text.text.trim() == link.toString()) {
      return _open(link);
    }
    await _stop();
    final run = _run;
    setState(() => _busy = true);
    final previous = _last;
    final reading = previous.then((_) => _readNow(run));
    _last = reading;
    await reading;
  }

  Future<void> _readNow(int run) async {
    bool stopped() => run != _run || !mounted;
    if (stopped()) return;
    try {
      final chunks = chunkText(_text.text);
      if (chunks.isEmpty) return _show('There is nothing to read.');
      final model = _model;
      final root = await getApplicationSupportDirectory();
      await model.install(root, (done) {
        _show(
          done == null
              ? 'Unpacking the voice model. This can take a minute or two…'
              : 'Downloading the voice model (${model.size}), ${(done * 100).round()}%',
          progress: done,
        );
      });
      if (stopped()) return _show('Stopped.');

      final options = engineOptions(
        model,
        root,
        accelerated: _accelerated,
        threads: _threads,
      );
      if (_loaded != options) {
        _show('Loading the voice model…');
        await _speech?.stop();
        _speech = null;
        _loaded = null;
        _speech = await Speech.start(options);
        _loaded = options;
      }
      if (stopped()) return _show('Stopped.');
      await _speakAll(chunks, run, stopped);
    } catch (error) {
      if (!stopped()) await _player.stop();
      _show('That did not work: $error');
    } finally {
      if (run == _run && mounted) setState(() => _busy = false);
    }
  }

  Future<void> _speakAll(
    List<String> chunks,
    int run,
    bool Function() stopped,
  ) async {
    final speech = _speech!;
    final voice = voices[_voice]!;
    final folder = Directory(
      p.join((await getTemporaryDirectory()).path, 'speech'),
    );
    if (folder.existsSync()) folder.deleteSync(recursive: true);
    folder.createSync(recursive: true);

    var seconds = 0.0, took = 0.0, first = 0.0, gaps = 0;
    for (final (i, chunk) in chunks.indexed) {
      _show('Making part ${i + 1} of ${chunks.length}…');
      final path = p.join(folder.path, '$run-$i.wav');
      final clip = await speech.synthesize(chunk, voice, path);
      if (stopped()) return _show('Stopped.');
      seconds += clip.seconds;
      took += clip.took;
      if (i == 0) {
        first = clip.took;
        await _player.setAudioSources([AudioSource.file(path)]);
        if (stopped()) return _show('Stopped.');
        _player.play(); // completes only when the speech ends
      } else {
        // The speech ran out before this part was ready.
        final ranOut = _player.processingState == ProcessingState.completed;
        await _player.addAudioSource(AudioSource.file(path));
        if (stopped()) return _show('Stopped.');
        if (ranOut) {
          gaps++;
          await _player.seek(Duration.zero, index: i);
        }
      }
      setState(() {
        _results =
            '${(seconds / took).toStringAsFixed(2)}× as fast as speech\n'
            '${seconds.toStringAsFixed(1)} s of speech made in ${took.toStringAsFixed(1)} s\n'
            'First part took ${first.toStringAsFixed(1)} s, loading ${speech.loadTime.toStringAsFixed(1)} s\n'
            'Pauses to wait for speech: $gaps\n'
            '${_loaded!.modelFile}, ${_loaded!.accelerated ? 'NNAPI' : 'CPU'}, ${_loaded!.threads} threads';
      });
    }
    _show('All ${chunks.length} parts are made.');
    await _player.processingStateStream.firstWhere(
      (state) =>
          stopped() ||
          state == ProcessingState.completed ||
          state == ProcessingState.idle,
    );
    if (!stopped()) _show('Finished.');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Hearsay test')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _text,
            minLines: 5,
            maxLines: 10,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Text or link',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _read,
                  icon: const Icon(Icons.volume_up),
                  label: const Text('Read aloud'),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: _busy ? _stop : null,
                child: const Text('Stop'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(_status),
          if (_progress != null) LinearProgressIndicator(value: _progress),
          if (_results.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SelectableText(_results),
              ),
            ),
          const Divider(height: 32),
          Text('Model', style: Theme.of(context).textTheme.labelLarge),
          SegmentedButton<KokoroModel>(
            segments: [
              for (final model in KokoroModel.values)
                ButtonSegment(
                  value: model,
                  label: Text('${model.label} (${model.size})'),
                ),
            ],
            selected: {_model},
            onSelectionChanged: _busy
                ? null
                : (value) => setState(() => _model = value.first),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Hardware acceleration (experimental)'),
            subtitle: const Text('Lets Android choose the GPU or AI chip'),
            value: _accelerated,
            onChanged: _busy || !Platform.isAndroid
                ? null
                : (value) => setState(() => _accelerated = value),
          ),
          Text('CPU threads', style: Theme.of(context).textTheme.labelLarge),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 2, label: Text('2')),
              ButtonSegment(value: 4, label: Text('4')),
              ButtonSegment(value: 6, label: Text('6')),
            ],
            selected: {_threads},
            onSelectionChanged: _busy
                ? null
                : (value) => setState(() => _threads = value.first),
          ),
          const SizedBox(height: 12),
          DropdownMenu(
            label: const Text('Voice'),
            initialSelection: _voice,
            enabled: !_busy,
            dropdownMenuEntries: [
              for (final name in voices.keys)
                DropdownMenuEntry(value: name, label: name),
            ],
            onSelected: (name) => setState(() => _voice = name ?? _voice),
          ),
        ],
      ),
    ),
  );
}

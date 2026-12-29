import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'gpu.dart';
import 'help.dart';
import 'library.dart';
import 'model.dart';
import 'player.dart';
import 'reader.dart';
import 'speed.dart';
import 'text.dart';
import 'voices.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final reader = await Reader.start();
  // Text selected in another app is read without opening this one.
  const MethodChannel('hearsay/selection').setMethodCallHandler((call) async {
    if (call.method == 'read') unawaited(reader.read(call.arguments as String));
  });
  LicenseRegistry.addLicense(_licenses);
  reader.loadVoice();
  runApp(HearsayApp(reader));
}

/// Parts of the app that aren't Flutter packages, which Flutter adds itself.
Stream<LicenseEntry> _licenses() async* {
  const files = {
    'hearsay': 'Hearsay',
    'GPL-3.0': 'eSpeak NG, and the app as a whole',
    'onnxruntime': 'ONNX Runtime',
    'onnxruntime-parts': 'ONNX Runtime (parts by others)',
    'japanese': 'Japanese dictionary and rules',
    'dawn': 'Dawn',
    'dawn-parts': 'Dawn (parts by others)',
    'sherpa-onnx-parts': 'sherpa-onnx (parts by others)',
  };
  for (final MapEntry(key: file, value: name) in files.entries) {
    final text = await rootBundle.loadString('assets/licenses/$file.txt');
    yield LicenseEntryWithLineBreaks([name], text);
  }
}

class HearsayApp extends StatelessWidget {
  const HearsayApp(this.reader, {super.key});
  final Reader reader;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Hearsay',
    theme: ThemeData(colorSchemeSeed: Colors.teal),
    darkTheme: ThemeData(
      colorSchemeSeed: Colors.teal,
      brightness: Brightness.dark,
    ),
    // Otherwise Android may put white buttons on a light bar.
    builder: (context, child) {
      final colors = Theme.of(context).colorScheme;
      final dark = colors.brightness == Brightness.dark;
      return AnnotatedRegion(
        value: SystemUiOverlayStyle(
          systemNavigationBarColor: colors.surface,
          systemNavigationBarIconBrightness: dark
              ? Brightness.light
              : Brightness.dark,
          systemNavigationBarContrastEnforced: false,
        ),
        child: child!,
      );
    },
    home: HomePage(reader),
  );
}

class HomePage extends StatefulWidget {
  const HomePage(this.reader, {super.key});
  final Reader reader;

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

  Reader get _reader => widget.reader;
  var _canSave = false;
  late final StreamSubscription<String> _problems;

  void _choose({KokoroModel? model, int? threads, int? voice, bool? gpu}) {
    setState(() {
      final now = _reader.options;
      _reader.options = (
        model: model ?? now.model,
        threads: threads ?? now.threads,
        voice: voice ?? now.voice,
        gpu: gpu ?? now.gpu,
      );
    });
    unawaited(_reader.saveSettings());
  }

  void _showText() {
    final text = _reader.text.value;
    if (text.isNotEmpty && text != _text.text) _text.text = text;
  }

  @override
  void initState() {
    super.initState();
    _reader.text.addListener(_showText);
    _problems = _reader.problems.listen((problem) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(problem)));
    });
    Reader.canSave().then((can) {
      if (mounted) setState(() => _canSave = can);
    });
    _showText();
    _share.setMethodCallHandler((_) => _takeShared());
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeShared());
  }

  @override
  void dispose() {
    _reader.text.removeListener(_showText);
    _problems.cancel();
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
    final quote = sharedQuote(shared);
    if (_reader.making &&
        !await ask(
          context,
          'Stop making the audio file?',
          'Hearsay can\'t read this while it makes an audio file. What it has '
              'made so far would be lost.',
          'Stop and read',
        )) {
      _text.text = quote ?? shared; // for later
      return;
    }
    final link = quote == null ? findLink(shared) : null;
    // A longer text that only mentions a link is meant to be read itself.
    if (link != null && shared.length < link.toString().length + 400) {
      await _open(link);
    } else {
      _text.text = quote ?? shared;
      await _read();
    }
  }

  Future<void> _open(Uri link, {bool save = false}) async {
    await _reader.stopReading();
    if (!mounted) return;
    final found = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => PageReader(link, save: save)),
    );
    if (found == null || !mounted) return;
    _text.text = found;
    await (save ? _reader.save(found) : _read());
  }

  /// It would come back over the progress when a page closes.
  void _hideKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  void _openLibrary() {
    _hideKeyboard();
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => LibraryPage(_reader)));
  }

  Future<void> _save() async {
    _hideKeyboard();
    if (!_reader.status.value.busy && isLink(_text.text)) {
      return _open(findLink(_text.text)!, save: true);
    }
    await _reader.save(_text.text);
  }

  Future<void> _read() async {
    _hideKeyboard();
    if (isLink(_text.text)) return _open(findLink(_text.text)!);
    await _reader.read(_text.text);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _reader.status,
    builder: (context, status, _) => _screen(context, status),
  );

  Widget _screen(BuildContext context, ReadingStatus status) {
    final voice = voiceOf(_reader.options.voice);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hearsay'),
        actions: [
          if (_canSave)
            IconButton(
              icon: const Icon(Icons.library_music_outlined),
              tooltip: 'Library',
              onPressed: _openLibrary,
            ),
          IconButton(
            icon: const Icon(Icons.help_outline),
            tooltip: 'Help',
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => HelpPage(canSave: _canSave)),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'Licenses',
            onPressed: () => showLicensePage(
              context: context,
              applicationName: 'Hearsay',
              applicationLegalese: 'github.com/pavakpaul/hearsay-app',
            ),
          ),
        ],
      ),
      bottomNavigationBar: ListeningBar(_reader, onTap: _openLibrary),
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
                    onPressed: status.silent
                        ? null
                        : !status.busy
                        ? _read
                        : status.paused
                        ? _reader.play
                        : _reader.pause,
                    icon: Icon(
                      !status.busy || status.silent
                          ? Icons.volume_up
                          : status.paused
                          ? Icons.play_arrow
                          : Icons.pause,
                    ),
                    label: Text(
                      !status.busy || status.silent
                          ? 'Read aloud'
                          : status.paused
                          ? 'Resume'
                          : 'Pause',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.replay_5),
                  tooltip: 'Back 5 seconds',
                  onPressed: status.started ? _reader.rewind : null,
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: status.busy ? _reader.stopReading : null,
                  child: const Text('Stop'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SpeedSlider(_reader),
            if (_canSave)
              ValueListenableBuilder(
                valueListenable: _reader.saveStatus,
                builder: (context, saving, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextButton.icon(
                      onPressed: status.silent ? null : _save,
                      icon: const Icon(Icons.download),
                      label: const Text('Save audio'),
                    ),
                    if (saving != null) Text(saving),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            Text(status.message),
            if (status.progress != null)
              LinearProgressIndicator(value: status.progress),
            if (status.results.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(status.results),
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
              selected: {_reader.options.model},
              onSelectionChanged: status.busy
                  ? null
                  : (value) => _choose(model: value.first),
            ),
            const SizedBox(height: 12),
            Text('CPU threads', style: Theme.of(context).textTheme.labelLarge),
            SegmentedButton<int>(
              segments: [
                for (final threads in threadCounts)
                  ButtonSegment(value: threads, label: Text('$threads')),
              ],
              selected: {_reader.options.threads},
              onSelectionChanged: status.busy
                  ? null
                  : (value) => _choose(threads: value.first),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 16,
              children: [
                DropdownMenu(
                  label: const Text('Language'),
                  initialSelection: voice.language,
                  enabled: !status.busy,
                  requestFocusOnTap: false,
                  dropdownMenuEntries: [
                    for (final language in Language.values)
                      DropdownMenuEntry(value: language, label: language.label),
                  ],
                  onSelected: (language) {
                    if (language == null || language == voice.language) return;
                    _choose(voice: language.voices.first.id);
                  },
                ),
                DropdownMenu(
                  key: ValueKey(voice.language), // to show the new first voice
                  label: const Text('Voice'),
                  initialSelection: voice.id,
                  enabled: !status.busy,
                  requestFocusOnTap: false,
                  dropdownMenuEntries: [
                    for (final voice in voice.language.voices)
                      DropdownMenuEntry(value: voice.id, label: voice.name),
                  ],
                  onSelected: (id) => _choose(voice: id),
                ),
              ],
            ),
            if (Gpu.instance != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Save battery'),
                subtitle: const Text(
                  'Makes speech on the GPU. The phone may stutter slightly. '
                  'Downloads ${GpuModel.size} the first time.',
                ),
                value: _reader.options.gpu,
                onChanged: status.busy ? null : (value) => _choose(gpu: value),
              ),
          ],
        ),
      ),
    );
  }
}

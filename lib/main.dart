import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'player.dart';
import 'reader.dart';
import 'speech.dart';
import 'text.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(HearsayApp(await Reader.start()));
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

  var _model = KokoroModel.full;
  var _threads = 6;
  var _voice = voices.keys.first;

  @override
  void initState() {
    super.initState();
    _share.setMethodCallHandler((_) => _takeShared());
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeShared());
  }

  @override
  void dispose() {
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
    await widget.reader.stop();
    if (!mounted) return;
    final found = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => PageReader(link)));
    if (found == null || !mounted) return;
    _text.text = found;
    await _read();
  }

  Future<void> _read() async {
    final link = findLink(_text.text);
    if (link != null && _text.text.trim() == link.toString()) {
      return _open(link);
    }
    await widget.reader.read(_text.text, (
      model: _model,
      threads: _threads,
      voice: voices[_voice]!,
    ));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.reader.status,
    builder: (context, status, _) => _screen(context, status),
  );

  Widget _screen(BuildContext context, ReadingStatus status) => Scaffold(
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
                  onPressed: !status.busy
                      ? _read
                      : status.paused
                      ? widget.reader.play
                      : widget.reader.pause,
                  icon: Icon(
                    !status.busy
                        ? Icons.volume_up
                        : status.paused
                        ? Icons.play_arrow
                        : Icons.pause,
                  ),
                  label: Text(
                    !status.busy
                        ? 'Read aloud'
                        : status.paused
                        ? 'Resume'
                        : 'Pause',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: status.busy ? widget.reader.stop : null,
                child: const Text('Stop'),
              ),
            ],
          ),
          const SizedBox(height: 12),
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
            selected: {_model},
            onSelectionChanged: status.busy
                ? null
                : (value) => setState(() => _model = value.first),
          ),
          const SizedBox(height: 12),
          Text('CPU threads', style: Theme.of(context).textTheme.labelLarge),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 2, label: Text('2')),
              ButtonSegment(value: 4, label: Text('4')),
              ButtonSegment(value: 6, label: Text('6')),
            ],
            selected: {_threads},
            onSelectionChanged: status.busy
                ? null
                : (value) => setState(() => _threads = value.first),
          ),
          const SizedBox(height: 12),
          DropdownMenu(
            label: const Text('Voice'),
            initialSelection: _voice,
            enabled: !status.busy,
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

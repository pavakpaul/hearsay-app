import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'player.dart';
import 'recordings.dart';
import 'speed.dart';

/// Plays the audio files that this app has saved.
class LibraryPage extends StatefulWidget {
  const LibraryPage(this.reader, {super.key});
  final Reader reader;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  Reader get _reader => widget.reader;

  List<Recording>? _all; // null until they are found
  var _places = const <int, Duration>{};
  String? _problem;
  int? _playing;
  late final _life = AppLifecycleListener(onResume: _find);

  @override
  void initState() {
    super.initState();
    _life; // starts listening
    _reader.saveStatus.addListener(_find);
    _reader.status.addListener(_changed);
    _playing = _reader.status.value.recording?.id;
    _find();
  }

  @override
  void dispose() {
    _life.dispose();
    _reader.saveStatus.removeListener(_find);
    _reader.status.removeListener(_changed);
    super.dispose();
  }

  /// Another recording plays, or none: the list shows where the last one ended.
  void _changed() {
    final playing = _reader.status.value.recording?.id;
    if (playing == _playing) return;
    _playing = playing;
    _find();
  }

  Future<void> _find() async {
    try {
      final all = await Recordings.list();
      final places = Map.of(await Recordings.places());
      if (!mounted) return;
      setState(() {
        _all = all;
        _places = places;
        _problem = null;
      });
    } on PlatformException catch (error) {
      if (mounted) setState(() => _problem = error.message ?? error.code);
    }
  }

  Future<bool> _ask(String title, String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _play(Recording recording) async {
    final status = _reader.status.value;
    if (status.recording?.id == recording.id) {
      return status.paused ? _reader.play() : _reader.pause();
    }
    if (_reader.making &&
        !await _ask(
          'Stop making the audio file?',
          'Hearsay can\'t play a recording while it makes another one. '
              'What it has made so far would be lost.',
          'Stop and play',
        )) {
      return;
    }
    await _reader.playRecording(recording); // until it ends
    if (_reader.status.value.message == cantPlay) _tell(cantPlay);
  }

  void _tell(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _delete(Recording recording) async {
    if (!await _ask(
      'Delete this recording?',
      '"${recording.title}" is also removed from the Downloads folder.',
      'Delete',
    )) {
      return;
    }
    if (_reader.status.value.recording?.id == recording.id) {
      await _reader.stop();
    }
    try {
      await Recordings.delete(recording);
    } on PlatformException catch (error) {
      _tell('It could not be deleted: ${error.message}');
    }
    await _find();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _reader.status,
    builder: (context, status, _) => Scaffold(
      appBar: AppBar(title: const Text('Library')),
      body: SafeArea(
        child: Column(
          children: [
            if (status.silent) ...[
              ListTile(title: Text(status.message)),
              LinearProgressIndicator(value: status.progress),
            ],
            Expanded(child: _list(status)),
            if (status.recording case final recording?)
              _Controls(_reader, status, recording),
          ],
        ),
      ),
    ),
  );

  Widget _list(ReadingStatus status) {
    final all = _all;
    if (_problem != null || all != null && all.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            _problem != null
                ? 'The recordings can\'t be shown: $_problem'
                : 'Nothing here yet.\n\n'
                      'Paste a text or link on the first screen and tap Save '
                      'audio. When it is ready, you can listen to it here.',
          ),
        ],
      );
    }
    if (all == null) return const Center(child: CircularProgressIndicator());
    return ListView.builder(
      itemCount: all.length,
      itemBuilder: (context, i) {
        final recording = all[i];
        final current = status.recording?.id == recording.id;
        final playing = current && !status.paused;
        return ListTile(
          selected: current,
          leading: Icon(
            playing ? Icons.pause : Icons.play_arrow,
            semanticLabel: playing ? 'Pause' : 'Play',
          ),
          title: Text(
            recording.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(_about(recording, current: current)),
          trailing: IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete',
            onPressed: () => _delete(recording),
          ),
          onTap: () => _play(recording),
        );
      },
    );
  }

  String _about(Recording recording, {required bool current}) {
    final place = current ? null : _places[recording.id];
    return [
      MaterialLocalizations.of(context).formatShortDate(recording.saved),
      if (recording.length > Duration.zero)
        place == null
            ? clock(recording.length)
            : '${clock(recording.length - place)} left',
    ].join(' · ');
  }
}

/// Shows where the recording is, and moves through it.
class _Controls extends StatefulWidget {
  const _Controls(this.reader, this.status, this.recording);
  final Reader reader;
  final ReadingStatus status;
  final Recording recording;

  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  double? _dragged; // while a finger is on the slider

  @override
  Widget build(BuildContext context) {
    final reader = widget.reader;
    final status = widget.status;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.recording.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            StreamBuilder(
              stream: reader.position,
              builder: (context, position) {
                final length = reader.length ?? widget.recording.length;
                final end = length.inMilliseconds.toDouble();
                final now =
                    _dragged ??
                    (status.started ? position.data : null)?.inMilliseconds
                        .toDouble() ??
                    0;
                final at = now.clamp(0.0, end);
                String shown(double ms) =>
                    clock(Duration(milliseconds: ms.round()));
                return Row(
                  children: [
                    Text(shown(at)),
                    Expanded(
                      child: Slider(
                        max: end,
                        value: at,
                        semanticFormatterCallback: shown,
                        onChanged: status.started && end > 0
                            ? (to) => setState(() => _dragged = to)
                            : null,
                        onChangeEnd: (to) async {
                          await reader.seek(Duration(milliseconds: to.round()));
                          if (mounted) setState(() => _dragged = null);
                        },
                      ),
                    ),
                    Text(shown(end)),
                  ],
                );
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 16,
              children: [
                IconButton(
                  icon: const Icon(Icons.replay_5),
                  tooltip: 'Back 5 seconds',
                  onPressed: status.started ? reader.rewind : null,
                ),
                IconButton.filled(
                  iconSize: 32,
                  icon: Icon(status.paused ? Icons.play_arrow : Icons.pause),
                  tooltip: status.paused ? 'Resume' : 'Pause',
                  onPressed: status.paused ? reader.play : reader.pause,
                ),
                IconButton(
                  icon: const Icon(Icons.stop),
                  tooltip: 'Stop',
                  onPressed: reader.stop,
                ),
              ],
            ),
            SpeedSlider(reader),
          ],
        ),
      ),
    );
  }
}

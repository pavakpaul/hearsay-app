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
  final _search = TextEditingController();
  late final _life = AppLifecycleListener(onResume: _find);

  @override
  void initState() {
    super.initState();
    _life; // starts listening
    _reader.saveStatus.addListener(_find);
    _reader.listening.addListener(_changed);
    _playing = _reader.listening.value?.recording.id;
    _find();
  }

  @override
  void dispose() {
    _life.dispose();
    _reader.saveStatus.removeListener(_find);
    _reader.listening.removeListener(_changed);
    _search.dispose();
    super.dispose();
  }

  /// Another recording plays, or none: the list shows where the last one ended.
  void _changed() {
    final playing = _reader.listening.value?.recording.id;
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

  Future<void> _play(Recording recording) async {
    final now = _reader.listening.value;
    if (now?.recording.id == recording.id) {
      return now!.paused ? _reader.play() : _reader.pause();
    }
    // An audio file that is only being made goes on.
    if (_reader.making &&
        !_reader.status.value.silent &&
        !await ask(
          context,
          'Stop reading aloud?',
          'What Hearsay reads now is also being saved, and would be lost.',
          'Stop and play',
        )) {
      return;
    }
    await _reader.playRecording(recording);
  }

  void _tell(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _delete(Recording recording) async {
    if (!await ask(
      context,
      'Delete this recording?',
      '"${recording.title}" is also removed from the Downloads folder.',
      'Delete',
    )) {
      return;
    }
    if (_reader.listening.value?.recording.id == recording.id) {
      await _reader.stopRecording();
    }
    try {
      await Recordings.delete(recording);
    } on PlatformException catch (error) {
      _tell('It could not be deleted: ${error.message}');
    }
    await _find();
  }

  @override
  Widget build(BuildContext context) {
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Library')),
      body: SafeArea(
        child: ValueListenableBuilder(
          valueListenable: _reader.listening,
          builder: (context, now, _) => Column(
            children: [
              ValueListenableBuilder(
                valueListenable: _reader.status,
                builder: (context, status, _) => status.silent
                    ? Column(
                        children: [
                          ListTile(title: Text(status.message)),
                          LinearProgressIndicator(value: status.progress),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
              if (_all case final all? when all.isNotEmpty) _searchBox(),
              Expanded(child: _list(now)),
              // The keyboard leaves no room for it on a small screen.
              if (now != null && !typing)
                _Controls(
                  _reader,
                  now,
                  key: ValueKey(now.recording.id),
                  first: _isLast(now.recording, -1),
                  last: _isLast(now.recording, 1),
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isLast(Recording recording, int by) =>
      neighbour(_all ?? const [], recording.id, by) == null;

  Widget _searchBox() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
    child: TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        isDense: true,
        hintText: 'Search',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.clear),
                tooltip: 'Clear the search',
                onPressed: () => setState(_search.clear),
              ),
      ),
    ),
  );

  Widget _list(Listening? now) {
    final all = _all;
    final search = _search.text.trim();
    final found = [
      for (final recording in all ?? const <Recording>[])
        if (isFound(recording.title, search)) recording,
    ];
    if (_problem == null && all == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_problem != null || found.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            _problem != null
                ? 'The recordings can\'t be shown: $_problem'
                : all!.isNotEmpty
                ? 'No recording has "$search" in its name.'
                : 'Nothing here yet.\n\n'
                      'Paste a text or link on the first screen and tap Save '
                      'audio. When it is ready, you can listen to it here.',
          ),
        ],
      );
    }
    return ListView.builder(
      itemCount: found.length,
      itemBuilder: (context, i) {
        final recording = found[i];
        final current = now?.recording.id == recording.id;
        final playing = current && !now!.paused;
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
          onTap: () {
            FocusManager.instance.primaryFocus?.unfocus();
            _play(recording);
          },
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
  const _Controls(
    this.reader,
    this.now, {
    required this.first,
    required this.last,
    super.key,
  });
  final Reader reader;
  final Listening now;
  final bool first, last; // in the library

  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  double? _dragged; // while a finger is on the slider

  @override
  Widget build(BuildContext context) {
    final reader = widget.reader;
    final (:recording, :paused, :started) = widget.now;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              recording.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            StreamBuilder(
              stream: reader.position,
              builder: (context, position) {
                final length = reader.length ?? recording.length;
                final end = length.inMilliseconds.toDouble();
                final now =
                    _dragged ??
                    (started ? position.data : null)?.inMilliseconds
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
                        onChanged: started && end > 0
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
              spacing: 8,
              children: [
                IconButton(
                  icon: const Icon(Icons.skip_previous),
                  tooltip: 'Previous',
                  onPressed: widget.first ? null : reader.skipToPrevious,
                ),
                IconButton(
                  icon: const Icon(Icons.replay_5),
                  tooltip: 'Back 5 seconds',
                  onPressed: started ? reader.rewind : null,
                ),
                IconButton.filled(
                  iconSize: 32,
                  icon: Icon(paused ? Icons.play_arrow : Icons.pause),
                  tooltip: paused ? 'Resume' : 'Pause',
                  onPressed: paused ? reader.play : reader.pause,
                ),
                IconButton(
                  icon: const Icon(Icons.stop),
                  tooltip: 'Stop',
                  onPressed: reader.stopRecording,
                ),
                IconButton(
                  icon: const Icon(Icons.skip_next),
                  tooltip: 'Next',
                  onPressed: widget.last ? null : reader.skipToNext,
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

/// Shows what plays, below the first screen. A tap opens the library.
class ListeningBar extends StatelessWidget {
  const ListeningBar(this.reader, {required this.onTap, super.key});
  final Reader reader;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: reader.listening,
    builder: (context, now, _) => now == null
        ? const SizedBox.shrink()
        : Material(
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: SafeArea(
              top: false,
              child: ListTile(
                title: Text(
                  now.recording.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(now.paused ? Icons.play_arrow : Icons.pause),
                      tooltip: now.paused
                          ? 'Resume the recording'
                          : 'Pause the recording',
                      onPressed: now.paused ? reader.play : reader.pause,
                    ),
                    IconButton(
                      icon: const Icon(Icons.stop),
                      tooltip: 'Stop the recording',
                      onPressed: reader.stopRecording,
                    ),
                  ],
                ),
                onTap: onTap,
              ),
            ),
          ),
  );
}

/// Asks before something is lost.
Future<bool> ask(
  BuildContext context,
  String title,
  String text,
  String yes,
) async =>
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

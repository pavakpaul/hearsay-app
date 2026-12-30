import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'player.dart';
import 'recordings.dart';
import 'speed.dart';
import 'text.dart';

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
  var _favorites = const <int>{};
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
    Recordings.search = '';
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
    if (!mounted) return;
    try {
      final all = await Recordings.list();
      final (places, favorites) = await (
        Recordings.places(),
        Recordings.favorites(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _all = all;
        _places = Map.of(places);
        _favorites = Set.of(favorites);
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

  Future<void> _star(Recording recording) async {
    final favorite = !_favorites.contains(recording.id);
    await Recordings.setFavorite(recording.id, favorite);
    final favorites = Set.of(await Recordings.favorites());
    if (mounted) setState(() => _favorites = favorites);
  }

  Future<void> _rename(Recording recording) async {
    final typed = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(recording.title),
    );
    final name = typed == null ? null : typedName(typed);
    if (name == null || name == recording.title) return;
    try {
      _reader.renamed(await Recordings.rename(recording, name));
    } on PlatformException catch (error) {
      _tell('It could not be renamed: ${error.message}');
    }
    await _find();
  }

  /// Hides it at once. The file stays until it is too late to undo, or for good
  /// if the app closes before that.
  Future<void> _swipe(Recording recording) async {
    Recordings.leaving.add(recording.id);
    setState(() => _all = [..._all!]..remove(recording));
    if (_reader.listening.value?.recording.id == recording.id) {
      await _reader.stopRecording();
    }
    if (!mounted) return;
    final messages = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final reason = await messages
        .showSnackBar(
          SnackBar(
            content: Text(
              'Deleted "${recording.title}".',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            duration: const Duration(seconds: 6),
            persist: false,
            action: SnackBarAction(label: 'Undo', onPressed: () {}),
          ),
        )
        .closed;
    if (reason != SnackBarClosedReason.action) await _remove(recording);
    Recordings.leaving.remove(recording.id);
    await _find();
  }

  Future<void> _remove(Recording recording) async {
    try {
      await Recordings.delete(recording);
    } on PlatformException catch (error) {
      _tell('It could not be deleted: ${error.message}');
    }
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
    await _remove(recording);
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

  List<Recording> _shown({int? keep}) => shown(
    _all ?? const [],
    search: Recordings.search,
    only: Recordings.onlyFavorites ? _favorites : null,
    keep: keep,
  );

  bool _isLast(Recording recording, int by) =>
      neighbour(_shown(keep: recording.id), recording.id, by) == null;

  void _searched() => setState(() => Recordings.search = _search.text.trim());

  Widget _searchBox() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
    child: Row(
      spacing: 4,
      children: [
        Expanded(
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: (_) => _searched(),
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
                      onPressed: () {
                        _search.clear();
                        _searched();
                      },
                    ),
            ),
          ),
        ),
        IconButton.filledTonal(
          isSelected: Recordings.onlyFavorites,
          icon: const Icon(Icons.star_border),
          selectedIcon: const Icon(Icons.star),
          tooltip: Recordings.onlyFavorites
              ? 'Show all recordings'
              : 'Show only favorites',
          onPressed: () => setState(
            () => Recordings.onlyFavorites = !Recordings.onlyFavorites,
          ),
        ),
      ],
    ),
  );

  Widget _list(Listening? now) {
    final all = _all;
    final search = Recordings.search;
    final found = _shown();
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
                ? !Recordings.onlyFavorites
                      ? 'No recording has "$search" in its name.'
                      : search.isNotEmpty
                      ? 'No favorite has "$search" in its name.'
                      : 'No favorites yet. Show all recordings, and tap the '
                            'star next to one to add it.'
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
        final favorite = _favorites.contains(recording.id);
        final colors = Theme.of(context).colorScheme;
        final menu =
            GlobalObjectKey<
              PopupMenuButtonState<Future<void> Function(Recording)>
            >(recording.id);
        return Dismissible(
          key: ValueKey(recording.id),
          direction: DismissDirection.endToStart,
          background: Container(
            color: colors.errorContainer,
            alignment: AlignmentDirectional.centerEnd,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Icon(Icons.delete_outline, color: colors.onErrorContainer),
          ),
          onDismissed: (_) => _swipe(recording),
          child: ListTile(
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
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  isSelected: favorite,
                  icon: const Icon(Icons.star_border),
                  selectedIcon: const Icon(Icons.star),
                  tooltip: favorite
                      ? 'Remove from favorites'
                      : 'Add to favorites',
                  onPressed: () => _star(recording),
                ),
                PopupMenuButton<Future<void> Function(Recording)>(
                  key: menu,
                  tooltip: 'More',
                  onSelected: (action) => action(recording),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: _star,
                      child: Text(
                        favorite ? 'Remove from favorites' : 'Add to favorites',
                      ),
                    ),
                    PopupMenuItem(value: _rename, child: const Text('Rename')),
                    PopupMenuItem(value: _delete, child: const Text('Delete')),
                  ],
                ),
              ],
            ),
            onLongPress: () {
              FocusManager.instance.primaryFocus?.unfocus();
              menu.currentState?.showButtonMenu();
            },
            onTap: () {
              FocusManager.instance.primaryFocus?.unfocus();
              _play(recording);
            },
          ),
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

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.name);
  final String name;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(context).pop(_name.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rename'),
    content: TextField(
      controller: _name,
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      ListenableBuilder(
        listenable: _name,
        builder: (context, _) => TextButton(
          onPressed: typedName(_name.text) == null ? null : _done,
          child: const Text('Rename'),
        ),
      ),
    ],
  );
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
        // The page leaves it to this bar to stay above Android's buttons.
        ? const SafeArea(top: false, child: SizedBox.shrink())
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

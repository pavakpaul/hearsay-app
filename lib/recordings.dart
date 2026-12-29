import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// An audio file that this app has saved.
typedef Recording = ({
  int id,
  String uri,
  String title,
  DateTime saved,
  Duration length, // zero if Android doesn't know it yet
});

/// The audio files that this app has saved, and where you stopped listening.
/// Android keeps the list, so files that are deleted elsewhere disappear.
abstract final class Recordings {
  static const _files = MethodChannel('hearsay/save');

  /// Recordings that were swiped away, and can still be brought back.
  static final leaving = <int>{};

  /// The newest first.
  static Future<List<Recording>> list() async {
    final found = await _files.invokeListMethod<Map<Object?, Object?>>('list');
    final all = [
      for (final file in found ?? const <Map<Object?, Object?>>[])
        (
          id: file['id']! as int,
          uri: file['uri']! as String,
          title: p.basenameWithoutExtension(file['name']! as String),
          saved: DateTime.fromMillisecondsSinceEpoch(
            (file['saved']! as int) * 1000,
          ),
          length: Duration(milliseconds: file['length']! as int),
        ),
    ];
    return all.where((file) => !leaving.contains(file.id)).toList();
  }

  /// Returns it with its new name, which can have a number added.
  static Future<Recording> rename(Recording recording, String name) async {
    final file = await _files.invokeMethod<String>('rename', {
      'uri': recording.uri,
      'name': name,
    });
    return (
      id: recording.id,
      uri: recording.uri,
      title: p.basenameWithoutExtension(file ?? name),
      saved: recording.saved,
      length: recording.length,
    );
  }

  static Future<void> delete(Recording recording) async {
    await _files.invokeMethod<void>('delete', {'uri': recording.uri});
    await setPlace(recording.id, null);
  }

  static Map<int, Duration>? _places;

  static Future<File> _file() async => File(
    p.join((await getApplicationSupportDirectory()).path, 'places.json'),
  );

  /// Where you stopped listening, for each recording that you didn't finish.
  static Future<Map<int, Duration>> places() async {
    if (_places case final places?) return places;
    var places = <int, Duration>{};
    try {
      places = decodePlaces(await (await _file()).readAsString());
    } catch (_) {
      // Nothing has been saved yet, or it can't be read.
    }
    return _places ??= places;
  }

  /// Null if it has been heard to the end.
  static Future<void> setPlace(int id, Duration? place) async {
    final places = await Recordings.places();
    if (place == null) {
      if (places.remove(id) == null) return;
    } else {
      places[id] = place;
    }
    try {
      // Renamed, so that it is never half written.
      final file = await _file();
      File('${file.path}.new')
        ..writeAsStringSync(encodePlaces(places), flush: true)
        ..renameSync(file.path);
    } on FileSystemException {
      // Then it is only remembered until the app restarts.
    }
  }
}

String encodePlaces(Map<int, Duration> places) => jsonEncode({
  for (final MapEntry(:key, :value) in places.entries)
    '$key': value.inMilliseconds,
});

Map<int, Duration> decodePlaces(String json) => {
  for (final MapEntry(:key, :value)
      in (jsonDecode(json) as Map<String, dynamic>).entries)
    int.parse(key): Duration(milliseconds: value as int),
};

/// Where to go on next time. Null to start again, near the beginning or end.
Duration? placeToKeep(Duration position, Duration length) =>
    position < const Duration(seconds: 3) ||
        position > length - const Duration(seconds: 3)
    ? null
    : position;

/// Whether a title has all words of a search, in any order.
bool isFound(String title, String search) {
  final lower = title.toLowerCase();
  return search.toLowerCase().split(RegExp(r'\s+')).every(lower.contains);
}

/// The recording that comes [by] places after the one with [id].
Recording? neighbour(List<Recording> all, int id, int by) {
  final here = all.indexWhere((recording) => recording.id == id);
  final there = here + by;
  return here < 0 || there < 0 || there >= all.length ? null : all[there];
}

/// Such as 4:05 or 1:04:05.
String clock(Duration time) {
  final parts = [
    if (time.inHours > 0) time.inHours,
    time.inMinutes % 60,
    time.inSeconds % 60,
  ];
  return [
    '${parts.first}',
    for (final part in parts.skip(1)) '$part'.padLeft(2, '0'),
  ].join(':');
}

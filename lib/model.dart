import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

const _releases =
    'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models';

enum KokoroModel {
  compact(
    'Compact',
    '132 MB',
    'kokoro-int8-multi-lang-v1_0',
    'model.int8.onnx',
    '986f8279096a8feeba7debbb229c9d878cb52caed46ad53279b2a0557bf121d7',
  ),
  full(
    'Full',
    '349 MB',
    'kokoro-multi-lang-v1_0',
    'model.onnx',
    '554078e536e7f426be00f3bda601307dbc26b3baa3607af962abe61fe167c25c',
  );

  const KokoroModel(this.label, this.size, this.folder, this.file, this.sha256);
  final String label, size, folder, file, sha256;

  Directory directory(Directory root) => Directory(p.join(root.path, folder));

  bool isInstalled(Directory root) => directory(root).existsSync();

  /// Downloads, verifies and unpacks the model. [onProgress] gets a fraction,
  /// or null while unpacking. The download stops when [cancelled] completes.
  Future<void> install(
    Directory root,
    Future<void> cancelled,
    void Function(double?) onProgress,
  ) async {
    if (isInstalled(root)) return;
    final work = Directory(p.join(root.path, '$folder.partial'));
    if (work.existsSync()) work.deleteSync(recursive: true);
    // What is left of a download of another model only takes up space.
    for (final other in values.where((model) => model != this)) {
      for (final end in const ['.tar.bz2', '.tar.bz2.partial']) {
        final file = File(p.join(root.path, '${other.folder}$end'));
        if (file.existsSync()) file.deleteSync();
      }
    }
    work.createSync(recursive: true);
    try {
      final archive = File(p.join(root.path, '$folder.tar.bz2'));
      await _fetch(
        '$_releases/$folder.tar.bz2',
        archive,
        sha256,
        cancelled,
        onProgress,
      );
      await _unpack(archive.path, work.path);
      archive.deleteSync();
      // Renamed last, so a folder with the final name is always complete.
      await Directory(p.join(work.path, folder)).rename(directory(root).path);
    } finally {
      if (work.existsSync()) work.deleteSync(recursive: true);
    }
  }
}

/// The version of Kokoro for the GPU: half precision, except for the steps that
/// go wrong with it. tool/gpu-model shows how it is made.
abstract final class GpuModel {
  static const size = '163 MB';
  static const _sha256 =
      '4642f90a79efea57118fc8b136719395233821a8846e867649dcd457b744f53f';
  static const _url = String.fromEnvironment(
    'GPU_MODEL_URL',
    defaultValue: 'https://github.com/pavakpaul/hearsay-app/releases/download/gpu-model-1/model.gpu.onnx',
  );

  static File file(Directory root) =>
      File(p.join(root.path, 'gpu-model-1.onnx'));

  static bool isInstalled(Directory root) => file(root).existsSync();

  static Future<void> install(
    Directory root,
    Future<void> cancelled,
    void Function(double?) onProgress,
  ) async {
    if (isInstalled(root)) return;
    await _fetch(_url, file(root), _sha256, cancelled, onProgress);
  }
}

/// Downloads a file and checks it. [target] only exists once it is complete.
Future<void> _fetch(
  String url,
  File target,
  String sha256,
  Future<void> cancelled,
  void Function(double?) onProgress,
) async {
  if (target.existsSync()) return;
  final partial = File('${target.path}.partial');
  await download(Uri.parse(url), partial, cancelled, onProgress);
  onProgress(null);
  try {
    await _check(partial.path, sha256);
  } on FormatException {
    partial.deleteSync();
    rethrow;
  }
  await partial.rename(target.path);
}

/// Goes on where an earlier download into [partial] ended.
Future<void> download(
  Uri url,
  File partial,
  Future<void> cancelled,
  void Function(double?) onProgress, {
  Duration patience = const Duration(seconds: 30),
}) async {
  final client = http.Client();
  unawaited(cancelled.then((_) => client.close()));
  try {
    var done = partial.existsSync() ? partial.lengthSync() : 0;
    final request = http.Request('GET', url);
    if (done > 0) request.headers['Range'] = 'bytes=$done-';
    final response = await client.send(request).timeout(patience);
    if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
      return; // It was complete already, or the check finds that it's wrong.
    }
    if (response.statusCode == HttpStatus.ok) {
      done = 0; // The server starts again.
    } else if (response.statusCode != HttpStatus.partialContent) {
      throw HttpException('The download failed (${response.statusCode}).');
    }
    final length = response.contentLength;
    final total = length == null ? null : done + length;
    var shown = -1;
    final file = await partial.open(
      mode: done > 0 ? FileMode.append : FileMode.write,
    );
    try {
      await for (final bytes in response.stream.timeout(patience)) {
        await file.writeFrom(bytes);
        done += bytes.length;
        final percent = total == null ? -1 : done * 100 ~/ total;
        if (percent > shown) onProgress((shown = percent) / 100);
      }
    } finally {
      await file.close();
    }
  } finally {
    client.close();
  }
}

Future<void> _check(String path, String hash) => Isolate.run(() async {
  final digest = await sha256.bind(File(path).openRead()).first;
  if (digest.toString() != hash) {
    throw const FormatException('The downloaded model is damaged.');
  }
});

// A separate function, so that the isolate gets nothing but these strings.
Future<void> _unpack(String archive, String target) =>
    Isolate.run(() => extractFileToDisk(archive, target));

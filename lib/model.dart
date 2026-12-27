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
  /// or null while unpacking.
  Future<void> install(
    Directory root,
    void Function(double?) onProgress,
  ) async {
    if (isInstalled(root)) return;
    final work = Directory(p.join(root.path, '$folder.partial'));
    if (work.existsSync()) work.deleteSync(recursive: true);
    work.createSync(recursive: true);
    final client = http.Client();
    try {
      final archive = File(p.join(work.path, '$folder.tar.bz2'));
      final response = await client.send(
        http.Request('GET', Uri.parse('$_releases/$folder.tar.bz2')),
      );
      if (response.statusCode != 200) {
        throw HttpException('The download failed (${response.statusCode}).');
      }
      final total = response.contentLength;
      var done = 0;
      final sink = archive.openWrite();
      try {
        await sink.addStream(
          response.stream.map((bytes) {
            done += bytes.length;
            if (total != null) onProgress(done / total);
            return bytes;
          }),
        );
      } finally {
        await sink.close();
      }
      onProgress(null);
      await _unpack(archive.path, work.path, sha256);
      // Renamed last, so a folder with the final name is always complete.
      await Directory(p.join(work.path, folder)).rename(directory(root).path);
    } finally {
      client.close();
      if (work.existsSync()) work.deleteSync(recursive: true);
    }
  }
}

// A separate function, so that the isolate gets nothing but these strings.
Future<void> _unpack(String archive, String target, String hash) =>
    Isolate.run(() async {
      final digest = await sha256.bind(File(archive).openRead()).first;
      if (digest.toString() != hash) {
        throw const FormatException('The downloaded model is damaged.');
      }
      await extractFileToDisk(archive, target);
    });

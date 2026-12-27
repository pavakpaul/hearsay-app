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
    try {
      final archive = File(p.join(work.path, '$folder.tar.bz2'));
      await _download('$_releases/$folder.tar.bz2', archive, onProgress);
      onProgress(null);
      await _check(archive.path, sha256);
      await _unpack(archive.path, work.path);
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
    void Function(double?) onProgress,
  ) async {
    if (isInstalled(root)) return;
    final partial = File('${file(root).path}.partial');
    try {
      await _download(_url, partial, onProgress);
      onProgress(null);
      await _check(partial.path, _sha256);
      await partial.rename(file(root).path);
    } finally {
      if (partial.existsSync()) partial.deleteSync();
    }
  }
}

Future<void> _download(
  String url,
  File target,
  void Function(double?) onProgress,
) async {
  final client = http.Client();
  try {
    final response = await client.send(http.Request('GET', Uri.parse(url)));
    if (response.statusCode != 200) {
      throw HttpException('The download failed (${response.statusCode}).');
    }
    final total = response.contentLength;
    var done = 0;
    final sink = target.openWrite();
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

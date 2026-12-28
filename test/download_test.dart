import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hearsay/model.dart';

void main() {
  final data = List.generate(200000, (i) => i % 251);
  late Directory folder;
  late File partial;
  late HttpServer server;
  late Uri url;
  final asked = <String?>[];
  late Future<void> Function(HttpRequest request, int from) answer;

  setUp(() async {
    folder = Directory.systemTemp.createTempSync('hearsay');
    partial = File('${folder.path}/model.partial');
    asked.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = Uri.parse('http://127.0.0.1:${server.port}/');
    server.listen((request) {
      final range = request.headers.value('range');
      asked.add(range);
      final from = int.parse(range?.split(RegExp('[=-]'))[1] ?? '0');
      answer(request, from).ignore();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    folder.deleteSync(recursive: true);
  });

  Future<void> whole(HttpRequest request, int from) async {
    request.response
      ..statusCode = from > 0 ? 206 : 200
      ..contentLength = data.length - from
      ..add(data.sublist(from));
    await request.response.close();
  }

  /// Sends half and then nothing more.
  Future<void> half(HttpRequest request, int from) async {
    request.response
      ..contentLength = data.length
      ..bufferOutput = false
      ..add(data.sublist(0, data.length ~/ 2));
    await request.response.flush();
  }

  Future<void> get({Future<void>? cancelled, void Function(double?)? shown}) =>
      download(
        url,
        partial,
        cancelled ?? Completer<void>().future,
        shown ?? (_) {},
        patience: const Duration(milliseconds: 300),
      );

  test('downloads a file, and shows each percent once', () async {
    answer = whole;
    final shown = <double?>[];
    await get(shown: shown.add);
    expect(partial.readAsBytesSync(), data);
    expect(shown.last, 1);
    expect(shown.toSet().length, shown.length);
  });

  test('gives up on a stalled download, and goes on with it later', () async {
    answer = half;
    await expectLater(get(), throwsA(isA<TimeoutException>()));
    expect(partial.lengthSync(), data.length ~/ 2);
    answer = whole;
    await get();
    expect(asked.last, 'bytes=${data.length ~/ 2}-');
    expect(partial.readAsBytesSync(), data);
  });

  test('stops at once when it is cancelled', () async {
    answer = half;
    final cancelled = Completer<void>();
    await expectLater(
      get(
        cancelled: cancelled.future,
        shown: (_) {
          if (!cancelled.isCompleted) cancelled.complete();
        },
      ),
      throwsA(anything),
    );
  });

  test('starts again if the server cannot go on', () async {
    partial.writeAsBytesSync([9, 9, 9]);
    answer = (request, _) => whole(request, 0);
    await get();
    expect(partial.readAsBytesSync(), data);
  });
}

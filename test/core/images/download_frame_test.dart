import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/images/kept_frame_image.dart';

/// Real sockets on this machine: no test binding, so no fake HTTP.
void main() {
  late HttpServer server; // fresh for each test
  late Set<int> connections; // the client ports the server saw
  late Future<void> Function(HttpRequest request) answer;

  setUp(() async {
    connections = {};
    answer = (request) async {
      request.response.add([1, 2, 3]);
      await request.response.close();
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((request) {
        connections.add(request.connectionInfo!.remotePort);
        unawaited(answer(request));
      });
  });
  tearDown(() => server.close(force: true));

  Uri frame(int n) => Uri.parse('http://127.0.0.1:${server.port}/f/$n.jpg');

  test('frames share one connection, not one each', () async {
    expect(await downloadFrame(frame(0)), [1, 2, 3]);
    expect(await downloadFrame(frame(1)), [1, 2, 3]);

    expect(connections, hasLength(1));
  });

  test('a download that stops halfway fails, so it can be tried again', () {
    answer = (request) async {
      request.response
        ..contentLength = 10
        ..add([1, 2, 3]);
      await request.response.flush(); // then nothing more
    };

    expect(
      downloadFrame(frame(0), stall: const Duration(milliseconds: 200)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('a server that never answers fails too', () {
    answer = (request) async {}; // no headers, ever

    expect(
      downloadFrame(frame(0), stall: const Duration(milliseconds: 200)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('an error answer fails', () {
    answer = (request) async {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
    };

    expect(downloadFrame(frame(0)), throwsA(isA<HttpException>()));
  });
}

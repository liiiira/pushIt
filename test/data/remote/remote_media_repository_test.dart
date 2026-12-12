import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/remote_media_repository.dart';
import 'package:pushit/data/remote/video_picker.dart';
import 'package:pushit/domain/domain.dart';

import 'http/fake_server.dart';

const _uploadId = '7b1f0c52-3c1e-4a55-9f5b-0d5a5b1f7a10';
const _bytes = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
const _partSize = 4;

/// Signed links carry encoded characters that must reach storage unchanged.
String _urlOf(int number) =>
    'http://storage.test/videos/$_uploadId'
    '?partNumber=$number&X-Amz-Credential=local%2F20261207%2Fus-east-1';

Object? _example(String name) =>
    jsonDecode(File('docs/api/examples/$name.json').readAsStringSync());

final class _Picker implements VideoPicker {
  PickedVideo? next;

  @override
  Future<PickedVideo?> pick() async => next;
}

/// One part as storage received it.
typedef _Put = ({Uri uri, Map<String, List<String>> headers, List<int> body});

/// Storage that keeps what each `PUT` sent. [answer] can hold a part back,
/// fail it or refuse it.
final class _Storage implements HttpClientAdapter {
  /// Parts whose sending began, in order.
  final List<int> started = [];
  final List<_Put> puts = [];
  Future<int> Function(int number) answer = (_) async => 200;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = <int>[
      if (requestStream != null)
        for (final chunk in await requestStream.toList()) ...chunk,
    ];
    final number = int.parse(options.uri.queryParameters['partNumber']!);
    started.add(number);
    final status = await Future.any([
      answer(number),
      if (cancelFuture != null)
        cancelFuture.then<int>(
          (_) => throw DioException.requestCancelled(
            requestOptions: options,
            reason: 'paused',
          ),
        ),
    ]);
    puts.add((
      uri: options.uri,
      headers: options.headers.map(
        (key, value) => MapEntry(key.toLowerCase(), ['$value']),
      ),
      body: body,
    ));
    return ResponseBody.fromString('', status);
  }

  @override
  void close({bool force = false}) {}
}

/// Waits, in real time, for the parts read from disk.
Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

void main() {
  late Directory folder; // fresh for each test
  late File video; // fresh for each test
  late _Picker picker; // fresh for each test
  late _Storage storage; // fresh for each test
  late FakeServer server; // fresh for each test
  late ApiClient api; // fresh for each test
  late RemoteMediaRepository repository; // fresh for each test
  // Parts the server says it holds, as `GET uploads/{id}` lists them.
  late List<int> stored; // fresh for each test
  late FakeReply Function() completeReply; // fresh for each test

  FakeReply handle(RequestOptions request) {
    final path = request.uri.path.replaceFirst('/api/v1/', '');
    return switch ((request.method, path)) {
      ('POST', 'uploads') => (
        201,
        {'id': _uploadId, 'part_size_bytes': _partSize, 'part_count': 3},
      ),
      ('POST', 'uploads/$_uploadId/parts') => (
        200,
        {
          'parts': [
            for (final number in (request.data as Map)['numbers'] as List)
              {
                'number': number,
                'url': _urlOf(number as int),
                'expires_at': '2026-12-07T13:00:00Z',
              },
          ],
        },
      ),
      ('GET', 'uploads/$_uploadId') => (
        200,
        {
          'id': _uploadId,
          'part_size_bytes': _partSize,
          'part_count': 3,
          'stored_parts': [
            for (final number in stored)
              {'number': number, 'size_bytes': number == 3 ? 2 : _partSize},
          ],
        },
      ),
      ('POST', 'uploads/$_uploadId/complete') => completeReply(),
      ('DELETE', 'uploads/$_uploadId') => (204, null),
      _ => (404, null),
    };
  }

  setUp(() {
    folder = Directory.systemTemp.createTempSync('pushit_media_test');
    video = File('${folder.path}/studio tour.mp4')..writeAsBytesSync(_bytes);
    picker = _Picker()
      ..next = (path: video.path, name: 'studio tour.mp4', sizeBytes: 10);
    storage = _Storage();
    stored = [];
    completeReply = () => (201, _example('uploads_complete'));
    server = FakeServer(handle);
    api = ApiClient(
      baseUrl: 'http://api',
      session: MemorySessionStore(),
      adapter: server,
    );
    repository = RemoteMediaRepository(
      api: api,
      picker: picker,
      storageAdapter: storage,
    );
  });

  tearDown(() {
    api.close();
    folder.deleteSync(recursive: true);
  });

  Future<GalleryItem> picked() async => (await repository.pickVideo())!;

  List<RequestOptions> requests(String method, String path) => [
    for (final request in server.to(path))
      if (request.method == method) request,
  ];

  final uploaded = VideoAsset(
    id: 'c2a4b6d8-1111-4a2b-8c3d-9e8f7a6b5c4d',
    fileName: 'studio_tour_p2.mp4',
    duration: const Duration(seconds: 102),
    sizeBytes: 300000000,
    width: 1080,
    height: 1920,
    frames: [
      for (final seconds in [0, 17, 34, 51, 68, 85])
        VideoFrame(
          at: Duration(seconds: seconds),
          url:
              'https://storage.example.com/frames/c2a4b6d8-1111-4a2b-8c3d-9e8f7a6b5c4d/${seconds * 1000}.jpg?signature=example',
        ),
    ],
  );

  group('pickVideo', () {
    test('gives the chosen file, without duration or size in pixels', () async {
      final item = await picked();

      expect(item.uri, Uri.file(video.path).toString());
      expect(item.fileName, 'studio tour.mp4');
      expect(item.sizeBytes, 10);
      expect([item.duration, item.width, item.height], [null, null, null]);
    });

    test('each pick has its own id', () async {
      final first = await picked();
      final second = await picked();

      expect(first.id, isNot(second.id));
    });

    test('closing the picker gives null', () async {
      picker.next = null;

      expect(await repository.pickVideo(), isNull);
    });
  });

  group('upload', () {
    test('sends each part straight to storage, then completes', () async {
      final item = await picked();

      final events = await repository.upload(item.id).toList();

      expect(events.first, const Uploading(sentBytes: 0, totalBytes: 10));
      expect(events.last, Uploaded(uploaded));
      expect(
        events[events.length - 2],
        const Uploading(sentBytes: 10, totalBytes: 10),
      );
      final sent = [
        for (final event in events.whereType<Uploading>()) event.sentBytes,
      ];
      expect(sent, orderedEquals([...sent]..sort()));
      expect(FakeServer.bodyOf(requests('POST', 'uploads').single), {
        'file_name': 'studio tour.mp4',
        'size_bytes': 10,
      });
      expect(
        [
          for (final request in requests('POST', 'uploads/$_uploadId/parts'))
            request.data,
        ],
        [
          {
            'numbers': [1],
          },
          {
            'numbers': [2],
          },
          {
            'numbers': [3],
          },
        ],
      );
      expect(storage.puts.map((put) => put.body), [
        [0, 1, 2, 3],
        [4, 5, 6, 7],
        [8, 9],
      ]);
      expect(storage.puts.map((put) => put.headers['content-length']), [
        ['4'],
        ['4'],
        ['2'],
      ]);
      expect(storage.puts.map((put) => put.uri.toString()), [
        _urlOf(1),
        _urlOf(2),
        _urlOf(3),
      ]);
      expect(
        storage.puts.where((put) => put.headers.containsKey('authorization')),
        isEmpty,
      );
      expect(requests('POST', 'uploads/$_uploadId/complete'), hasLength(1));
      expect(requests('DELETE', 'uploads/$_uploadId'), isEmpty);
    });

    test('keeps the picked file on the phone, for assisted posting', () async {
      final kept = <(String, String)>[];
      repository = RemoteMediaRepository(
        api: api,
        picker: picker,
        storageAdapter: storage,
        keep: (videoId, path) async => kept.add((videoId, path)),
      );
      final item = await picked();

      await repository.upload(item.id).toList();

      expect(kept, [(uploaded.id, video.path)]);
    });

    test('a copy that fails never fails the upload', () async {
      repository = RemoteMediaRepository(
        api: api,
        picker: picker,
        storageAdapter: storage,
        keep: (_, _) => Future.error(StateError('disk full')),
      );
      final item = await picked();

      final events = await repository.upload(item.id).toList();

      expect(events.last, Uploaded(uploaded));
    });

    test('a video it never gave is not found', () {
      expect(repository.upload('nothing'), emitsError(isA<NotFoundFailure>()));
    });

    test('a file the server refuses fails the upload', () async {
      server.handle = (request) => (
        400,
        {
          'error': {'code': 'validation', 'message': 'Too large.'},
        },
      );
      final item = await picked();

      expect(await repository.upload(item.id).toList(), [
        const Uploading(sentBytes: 0, totalBytes: 10),
        const UploadFailed(),
      ]);
      expect(storage.puts, isEmpty);
    });

    test('a file that is not a readable video fails the upload', () async {
      completeReply = () => (
        400,
        {
          'error': {'code': 'validation', 'message': 'Not a video.'},
        },
      );
      final item = await picked();

      final events = await repository.upload(item.id).toList();

      expect(events.last, const UploadFailed());
    });

    test('a link storage refuses fails the upload', () async {
      storage.answer = (number) async => number == 2 ? 403 : 200;
      final item = await picked();

      final events = await repository.upload(item.id).toList();

      expect(events.last, const UploadFailed());
      expect(storage.puts, hasLength(2));
    });
  });

  group('pause and resume', () {
    test(
      'a lost connection pauses; resume sends only the missing parts',
      () async {
        storage.answer = (number) async =>
            number == 2 ? throw noConnection(RequestOptions()) : 200;
        final item = await picked();
        final events = <UploadProgress>[];
        final done = repository
            .upload(item.id)
            .listen(events.add)
            .asFuture<void>();
        await _until(() => events.lastOrNull is Paused);

        expect(events.last, const Paused(sentBytes: 4, totalBytes: 10));

        // The second part got through after all: its answer was lost.
        stored = [1, 2];
        storage.answer = (_) async => 200;
        await repository.resume();
        await done;

        expect(requests('GET', 'uploads/$_uploadId'), hasLength(1));
        expect(storage.puts.last.body, [8, 9]);
        expect(events.last, Uploaded(uploaded));
      },
    );

    test('a server error while storing a part pauses', () async {
      storage.answer = (number) async => number == 2 ? 503 : 200;
      final item = await picked();
      final events = <UploadProgress>[];
      final subscription = repository.upload(item.id).listen(events.add);
      await _until(() => events.lastOrNull is Paused);

      expect(events.last, const Paused(sentBytes: 4, totalBytes: 10));
      await subscription.cancel();
    });

    test('pause stops the part being sent; resume sends it again', () async {
      final holding = Completer<int>();
      storage.answer = (number) =>
          number == 2 ? holding.future : Future.syncValue(200);
      final item = await picked();
      final events = <UploadProgress>[];
      final done = repository
          .upload(item.id)
          .listen(events.add)
          .asFuture<void>();
      await _until(() => storage.started.contains(2));

      await repository.pause();
      await _until(() => events.lastOrNull is Paused);

      expect(events.last, const Paused(sentBytes: 4, totalBytes: 10));

      storage.answer = (_) async => 200;
      stored = [1];
      await repository.resume();
      await done;

      expect(storage.puts.map((put) => put.body.first), [0, 4, 8]);
      expect(events.last, Uploaded(uploaded));
    });

    test('a pause while resume asks the server holds back complete', () async {
      storage.answer = (number) async =>
          number == 3 ? throw noConnection(RequestOptions()) : 200;
      final item = await picked();
      final events = <UploadProgress>[];
      final done = repository
          .upload(item.id)
          .listen(events.add)
          .asFuture<void>();
      await _until(() => events.lastOrNull is Paused);

      // The last part got through after all; the creator pauses again while
      // the server says so.
      stored = [1, 2, 3];
      server.handle = (request) {
        if (request.method == 'GET') unawaited(repository.pause());
        return handle(request);
      };
      await repository.resume();
      await _until(() => events.whereType<Paused>().length == 2);

      expect(requests('POST', 'uploads/$_uploadId/complete'), isEmpty);

      server.handle = handle;
      await repository.resume();
      await done;

      expect(events.last, Uploaded(uploaded));
    });

    test('pausing before the server answers waits there', () async {
      final item = await picked();
      final events = <UploadProgress>[];
      final done = repository
          .upload(item.id)
          .listen(events.add)
          .asFuture<void>();
      await repository.pause();
      await _until(() => events.lastOrNull is Paused);

      expect(events.last, const Paused(sentBytes: 0, totalBytes: 10));
      expect(storage.puts, isEmpty);

      await repository.resume();
      await done;

      expect(events.last, Uploaded(uploaded));
      expect(requests('POST', 'uploads'), hasLength(1));
    });
  });

  group('cancel', () {
    test('stops sending and forgets the upload on the server', () async {
      final holding = Completer<int>();
      storage.answer = (number) =>
          number == 2 ? holding.future : Future.syncValue(200);
      final item = await picked();
      final events = <UploadProgress>[];
      final done = repository
          .upload(item.id)
          .listen(events.add)
          .asFuture<void>();
      await _until(() => storage.started.contains(2));

      await repository.cancel();
      await done;
      await _until(() => requests('DELETE', 'uploads/$_uploadId').isNotEmpty);

      expect(storage.puts, hasLength(1));
      expect(requests('DELETE', 'uploads/$_uploadId'), hasLength(1));
      expect(events.whereType<Uploaded>(), isEmpty);
      expect(events.whereType<UploadFailed>(), isEmpty);
    });

    test('leaving the upload cancels it too', () async {
      final holding = Completer<int>();
      storage.answer = (number) =>
          number == 2 ? holding.future : Future.syncValue(200);
      final item = await picked();
      final subscription = repository.upload(item.id).listen((_) {});
      await _until(() => storage.started.contains(2));

      await subscription.cancel();
      await _until(() => requests('DELETE', 'uploads/$_uploadId').isNotEmpty);

      expect(requests('DELETE', 'uploads/$_uploadId'), hasLength(1));
      expect(storage.puts, hasLength(1));
    });

    test('a new upload cancels the one before', () async {
      final holding = Completer<int>();
      storage.answer = (number) =>
          number == 2 ? holding.future : Future.syncValue(200);
      final item = await picked();
      final first = repository.upload(item.id).listen((_) {});
      await _until(() => storage.started.contains(2));

      storage.answer = (_) async => 200;
      final events = await repository.upload(item.id).toList();

      expect(requests('DELETE', 'uploads/$_uploadId'), hasLength(1));
      expect(events.last, Uploaded(uploaded));
      await first.cancel();
    });

    test('an uploaded video is kept', () async {
      final item = await picked();
      await repository.upload(item.id).toList();

      await repository.cancel();
      await pumpEventQueue();

      expect(requests('DELETE', 'uploads/$_uploadId'), isEmpty);
    });
  });
}

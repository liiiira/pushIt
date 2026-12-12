import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/data/remote/post_json.dart';
import 'package:pushit/data/remote/video_picker.dart';
import 'package:pushit/domain/domain.dart';

/// Videos from Android's photo picker, uploaded in parts straight to storage
/// (docs/API.md §4.5): the server signs a link for each part just before it
/// is sent, so a link never runs out while the upload is paused.
///
/// A lost connection or a storage error pauses the upload (D3) until
/// [resume], which first asks the server which parts it already holds. A
/// file the server refuses fails it: trying again starts a new upload.
final class RemoteMediaRepository implements MediaRepository {
  new({
    required this._api,
    required this._picker,
    HttpClientAdapter? storageAdapter,
    this._keep = _keepNothing,
  }) : _storage = Dio(
         BaseOptions(
           connectTimeout: const Duration(seconds: 10),
           sendTimeout: const Duration(seconds: 60),
           receiveTimeout: const Duration(seconds: 60),
           responseType: ResponseType.plain,
           validateStatus: (_) => true,
         ),
       ) {
    if (storageAdapter != null) _storage.httpClientAdapter = storageAdapter;
  }

  final ApiClient _api;
  final VideoPicker _picker;

  /// Keeps the picked file once uploaded, as the video's id, so assisted
  /// posting can hand it to the platform's app (`AssistedVideoRepository`).
  final Future<void> Function(String videoId, String path) _keep;

  static Future<void> _keepNothing(String videoId, String path) async {}

  /// Storage, without the API's base URL or bearer token: a part's link is
  /// already signed.
  final Dio _storage;
  final Map<String, GalleryItem> _picked = {};
  int _picks = 0;
  _Upload? _upload;

  @override
  Future<GalleryItem?> pickVideo() async {
    final video = await _picker.pick();
    if (video == null) return null;
    final item = GalleryItem(
      id: 'picked-${++_picks}',
      uri: Uri.file(video.path).toString(),
      fileName: video.name,
      sizeBytes: video.sizeBytes,
    );
    _picked[item.id] = item;
    return item;
  }

  @override
  Stream<UploadProgress> upload(String galleryItemId) {
    final item = _picked[galleryItemId];
    if (item == null) return Stream.error(const NotFoundFailure());
    _upload?.abort();
    final upload = _upload = _Upload(
      item,
      api: _api,
      storage: _storage,
      keep: _keep,
    );
    return upload.stream;
  }

  @override
  Future<void> pause() async => _upload?.pause();

  @override
  Future<void> resume() async => _upload?.resume();

  @override
  Future<void> cancel() async {
    _upload?.abort();
    _upload = null;
  }
}

/// Thrown inside [_Upload] when pause or cancel stops the work in progress.
final class _Stopped implements Exception {
  const new();
}

final class _Upload {
  new(
    this.item, {
    required this._api,
    required this._storage,
    required this._keep,
  }) {
    _events = StreamController(
      onListen: () => unawaited(_run()),
      onCancel: abort,
    );
  }

  final GalleryItem item;
  final ApiClient _api;
  final Dio _storage;
  final Future<void> Function(String videoId, String path) _keep;
  late final StreamController<UploadProgress> _events;

  String? _id;
  int _partSize = 0;
  int _partCount = 0;

  /// The size of each part the server holds, by number.
  final Map<int, int> _stored = {};
  bool _isPaused = false;
  bool _isStopped = false;
  bool _isUploaded = false;
  bool _askServer = false;
  Completer<void>? _resumed;
  CancelToken? _sending;
  int _reported = -1;

  Stream<UploadProgress> get stream => _events.stream;

  int get _total => item.sizeBytes;

  int get _storedBytes => _stored.values.fold(0, (sum, size) => sum + size);

  void pause() {
    if (_isPaused || _isStopped || _isUploaded) return;
    _isPaused = true;
    _sending?.cancel();
  }

  void resume() {
    if (!_isPaused || _isStopped) return;
    _isPaused = false;
    _askServer = _id != null;
    _resumed?.complete();
    _resumed = null;
  }

  /// Stops for good and forgets the server's upload, unless it is complete:
  /// a post may already use its video. Neither waits for the server.
  void abort() {
    if (_isStopped) return;
    _isStopped = true;
    _sending?.cancel();
    _resumed?.complete();
    _resumed = null;
    unawaited(_forget());
    unawaited(_events.close());
  }

  Future<void> _run() async {
    _report(0);
    while (!_isStopped && !_isUploaded) {
      if (_isPaused) {
        _emit(Paused(sentBytes: _storedBytes, totalBytes: _total));
        final resumed = _resumed = Completer();
        await resumed.future;
        continue;
      }
      try {
        await _send();
      } on _Stopped {
        continue;
      } on NetworkFailure {
        _isPaused = true;
      } on Object {
        _emit(const UploadFailed());
        break;
      }
    }
    // Stopped while the server was creating the upload: forget it now.
    if (_isStopped) await _forget();
    if (!_events.isClosed) await _events.close();
  }

  Future<void> _send() async {
    final id = _id ?? await _start();
    if (_askServer) await _askWhatIsStored(id);
    for (var number = 1; number <= _partCount; number++) {
      if (_stored.containsKey(number)) continue;
      _checkGoing();
      await _sendPart(id, number);
    }
    _checkGoing();
    final video = videoFromJson(
      decodeObject(await _api.post('uploads/$id/complete'), (json) => json),
    );
    _isUploaded = true;
    // Best effort, and not waited for: the copy never holds the upload back.
    unawaited(
      _keep(
        video.id,
        Uri.parse(item.uri).toFilePath(),
      ).catchError((Object _) {}),
    );
    _emit(Uploaded(video));
  }

  Future<String> _start() async {
    final upload = decodeObject(
      await _api.post(
        'uploads',
        body: {'file_name': item.fileName, 'size_bytes': item.sizeBytes},
      ),
      (json) => json,
    );
    _partSize = upload.integer('part_size_bytes');
    _partCount = upload.integer('part_count');
    return _id = upload.string('id');
  }

  Future<void> _askWhatIsStored(String id) async {
    final upload = decodeObject(await _api.get('uploads/$id'), (json) => json);
    _stored
      ..clear()
      ..addEntries([
        for (final part in upload.objects('stored_parts'))
          MapEntry(part.integer('number'), part.integer('size_bytes')),
      ]);
    _askServer = false;
    _report(_storedBytes);
  }

  Future<void> _sendPart(String id, int number) async {
    final links = decodeObject(
      await _api.post(
        'uploads/$id/parts',
        body: {
          'numbers': [number],
        },
      ),
      (json) => json.objects('parts'),
    );
    _checkGoing();
    final start = (number - 1) * _partSize;
    final end = min(start + _partSize, _total);
    final before = _storedBytes;
    final sending = _sending = CancelToken();
    final Response<Object?> answer;
    try {
      answer = await _storage.putUri<Object?>(
        Uri.parse(links.single.string('url')),
        data: File(Uri.parse(item.uri).toFilePath()).openRead(start, end),
        options: Options(
          headers: {
            Headers.contentLengthHeader: end - start,
            Headers.contentTypeHeader: 'application/octet-stream',
          },
        ),
        cancelToken: sending,
        onSendProgress: (sent, _) => _report(before + sent),
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) throw const _Stopped();
      throw const NetworkFailure();
    } finally {
      _sending = null;
    }
    final status = answer.statusCode ?? 0;
    if (status >= 500) throw const NetworkFailure();
    if (status < 200 || status >= 300) {
      throw UnknownFailure('Storage refused part $number: $status');
    }
    _stored[number] = end - start;
    _report(_storedBytes);
  }

  void _checkGoing() {
    if (_isStopped || _isPaused) throw const _Stopped();
  }

  /// Emits progress at most every half percent, and never twice the same.
  void _report(int sentBytes) {
    final step = max(1, _total ~/ 200);
    final isEnd = sentBytes == 0 || sentBytes == _total;
    if (sentBytes == _reported) return;
    if (!isEnd && sentBytes - _reported < step) return;
    _reported = sentBytes;
    _emit(Uploading(sentBytes: sentBytes, totalBytes: _total));
  }

  void _emit(UploadProgress event) {
    if (!_isStopped && !_events.isClosed) _events.add(event);
  }

  Future<void> _forget() async {
    final id = _id;
    if (id == null || _isUploaded) return;
    _id = null;
    try {
      await _api.delete('uploads/$id');
    } on AppFailure {
      // The server forgets an upload left alone for 24 hours anyway.
    }
  }
}

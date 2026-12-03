import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// One answer of [FakeServer]: a status and a JSON body (`null` for none).
typedef FakeReply = (int status, Object? body);

/// A dio adapter that answers from [handle] instead of the network, and keeps
/// every request it saw.
final class FakeServer implements HttpClientAdapter {
  new(this.handle);

  /// Answers a request, or throws a [DioException] to act as the network.
  FakeReply Function(RequestOptions request) handle;

  final List<RequestOptions> requests = [];

  /// The JSON body of [request].
  static Object? bodyOf(RequestOptions request) => request.data;

  /// Requests to [path] (relative to `/api/v1/`).
  List<RequestOptions> to(String path) => [
    for (final request in requests)
      if (request.uri.path == '/api/v1/$path') request,
  ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) = handle(options);
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// What dio throws when there is no connection.
DioException noConnection(RequestOptions request) => DioException(
  requestOptions: request,
  type: DioExceptionType.connectionError,
);

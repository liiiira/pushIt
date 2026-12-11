import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/http/api_errors.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/session_store.dart';

export 'package:pushit/data/remote/http/api_errors.dart' show ApiError;

/// The app's one way to the API (docs/API.md): JSON both ways, the bearer
/// token, one refresh on a 401, and every error as an [AppFailure].
///
/// Each method returns the decoded JSON body, or `null` for an empty answer.
/// Paths are relative to `/api/v1/`, e.g. `api.get('me')`.
final class ApiClient {
  new({
    required String baseUrl,
    required this._session,
    HttpClientAdapter? adapter,
  }) : _dio = Dio(
         BaseOptions(
           baseUrl: '${baseUrl.replaceFirst(RegExp(r'/+$'), '')}/api/v1/',
           contentType: Headers.jsonContentType,
           connectTimeout: const Duration(seconds: 10),
           sendTimeout: const Duration(seconds: 30),
           receiveTimeout: const Duration(seconds: 30),
           // Every status comes back as a response; errors are mapped here.
           validateStatus: (_) => true,
         ),
       ) {
    if (adapter != null) _dio.httpClientAdapter = adapter;
  }

  final Dio _dio;
  final SessionStore _session;
  final StreamController<void> _sessionEnded = StreamController.broadcast();

  // The one refresh in flight, shared by every request that got a 401.
  Future<AuthTokens?>? _renewing;

  /// Emits when a refresh is refused: the session is cleared, so the user is
  /// signed out (docs/API.md §2, `401`).
  Stream<void> get sessionEnded => _sessionEnded.stream;

  Future<Object?> get(
    String path, {
    Map<String, Object?>? query,
    bool authenticated = true,
  }) => _request('GET', path, query: query, authenticated: authenticated);

  Future<Object?> post(
    String path, {
    Object? body,
    Map<String, String>? headers,
    bool authenticated = true,
  }) => _request(
    'POST',
    path,
    body: body,
    headers: headers,
    authenticated: authenticated,
  );

  Future<Object?> put(String path, {Object? body}) =>
      _request('PUT', path, body: body);

  Future<Object?> patch(String path, {Object? body}) =>
      _request('PATCH', path, body: body);

  Future<Object?> delete(String path) => _request('DELETE', path);

  void close() {
    _dio.close(force: true);
    unawaited(_sessionEnded.close());
  }

  Future<Object?> _request(
    String method,
    String path, {
    Object? body,
    Map<String, Object?>? query,
    Map<String, String>? headers,
    bool authenticated = true,
  }) async {
    Future<Response<Object?>> send(AuthTokens? tokens) => _send(
      method,
      path,
      body: body,
      query: query,
      headers: headers,
      access: tokens?.access,
    );

    final tokens = authenticated ? await _session.readTokens() : null;
    var response = await send(tokens);
    if (response.statusCode == HttpStatus.unauthorized && authenticated) {
      // Without tokens the session is over already (signed out halfway):
      // the app goes to sign-in instead of showing errors.
      final renewed = tokens == null ? _ended() : await _renew(tokens);
      if (renewed != null) response = await send(renewed);
    }
    final status = response.statusCode ?? 0;
    if (status >= 200 && status < 300) return _bodyOf(response);
    throw failureForResponse(status, _bodyOf(response));
  }

  Future<Response<Object?>> _send(
    String method,
    String path, {
    Object? body,
    Map<String, Object?>? query,
    Map<String, String>? headers,
    String? access,
  }) async {
    try {
      return await _dio.request<Object?>(
        path,
        data: body,
        queryParameters: query,
        options: Options(
          method: method,
          headers: {
            ...?headers,
            if (access != null)
              HttpHeaders.authorizationHeader: 'Bearer $access',
          },
        ),
      );
    } on DioException catch (error) {
      throw _failureForTransport(error);
    }
  }

  /// A new token pair, or `null` once the session is over. Requests that get
  /// a 401 together share one refresh: the server replaces the refresh token
  /// each time, so a second refresh with the old one would sign the user out.
  Future<AuthTokens?> _renew(AuthTokens used) =>
      _renewing ??= _refresh(used).whenComplete(() => _renewing = null);

  Future<AuthTokens?> _refresh(AuthTokens used) async {
    final current = await _session.readTokens();
    if (current == null) return null;
    // Another request has refreshed since this one was sent.
    if (current.access != used.access) return current;
    final response = await _send(
      'POST',
      'auth/token/refresh',
      body: {'refresh': current.refresh},
    );
    final body = _bodyOf(response);
    switch ((response.statusCode, body)) {
      case (
        HttpStatus.ok,
        {'access': final String access, 'refresh': final String refresh},
      ):
        final renewed = AuthTokens(access: access, refresh: refresh);
        await _session.writeTokens(renewed);
        return renewed;
      case (HttpStatus.unauthorized || HttpStatus.badRequest, _):
        try {
          await _session.clear();
        } on Object {
          // Over anyway: the server refused the refresh token.
        }
        return _ended();
      default:
        throw failureForResponse(response.statusCode ?? 0, body);
    }
  }

  /// Tells the app the session is over; no tokens to repeat the request.
  AuthTokens? _ended() {
    _sessionEnded.add(null);
    return null;
  }

  static Object? _bodyOf(Response<Object?> response) {
    final data = response.data;
    return data is String && data.isEmpty ? null : data;
  }

  static AppFailure _failureForTransport(DioException error) =>
      switch (error.type) {
        DioExceptionType.connectionError ||
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => const NetworkFailure(),
        DioExceptionType.unknown when error.error is SocketException =>
          const NetworkFailure(),
        _ => UnknownFailure(error),
      };
}

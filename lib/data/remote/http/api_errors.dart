import 'package:pushit/core/failures.dart';

/// What the server answered, kept as an [UnknownFailure]'s cause for logs.
/// Never shown to the user.
final class ApiError {
  const new({required this.status, this.code, this.message});

  final int status;

  /// The envelope's `error.code` (docs/API.md §2), when there was one.
  final String? code;
  final String? message;

  @override
  String toString() => 'ApiError($status, $code: $message)';
}

/// The [AppFailure] for an error response (docs/API.md §2).
AppFailure failureForResponse(int status, Object? body) {
  final error = switch (body) {
    {'error': final Map<String, Object?> error} => error,
    _ => const <String, Object?>{},
  };
  final code = error['code'] is String ? error['code']! as String : null;
  return switch ((status, code)) {
    (404, _) => const NotFoundFailure(),
    (403, 'limit_reached') => const LimitReachedFailure(),
    (400, 'validation') => const ValidationFailure(),
    _ => UnknownFailure(
      ApiError(
        status: status,
        code: code,
        message: error['message'] is String
            ? error['message']! as String
            : null,
      ),
    ),
  };
}

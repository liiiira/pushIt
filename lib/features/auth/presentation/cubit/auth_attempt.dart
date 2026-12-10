import 'package:pushit/core/failures.dart';

/// Runs one auth call for a form cubit and returns its failure, or `null`
/// on success. Success needs no state: the router leaves the screen once
/// `AuthRepository.watchUser` reports the user (`appRedirect`).
///
/// A [CanceledFailure] (the creator closed Google's account chooser) is
/// `null` too: the form stays as it was, with nothing to show.
Future<AppFailure?> attemptAuth(Future<void> Function() call) async {
  try {
    await call();
    return null;
  } on Object catch (error) {
    final failure = AppFailure.from(error);
    return failure is CanceledFailure ? null : failure;
  }
}

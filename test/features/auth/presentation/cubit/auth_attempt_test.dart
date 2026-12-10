import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/features/auth/presentation/cubit/auth_attempt.dart';

void main() {
  test('returns null when the call succeeds', () async {
    expect(await attemptAuth(() async {}), isNull);
  });

  test('returns the failure the call throws', () async {
    expect(
      await attemptAuth(() async => throw const NetworkFailure()),
      const NetworkFailure(),
    );
  });

  test('a cancel is no failure: the creator backed out', () async {
    expect(
      await attemptAuth(() async => throw const CanceledFailure()),
      isNull,
    );
  });

  test(
    'turns any other error into UnknownFailure, so the form recovers',
    () async {
      final error = StateError('boom');

      expect(await attemptAuth(() async => throw error), UnknownFailure(error));
    },
  );
}

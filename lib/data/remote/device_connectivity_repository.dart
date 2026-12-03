import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:pushit/domain/domain.dart';

/// Whether the device has a network, from `connectivity_plus`.
///
/// Any network counts as online: whether the API is reachable shows when a
/// request fails with a `NetworkFailure`. A state the device cannot read
/// counts as online too, so the app never blocks a creator on a guess.
final class DeviceConnectivityRepository implements ConnectivityRepository {
  new({
    Future<List<ConnectivityResult>> Function()? check,
    Stream<List<ConnectivityResult>> Function()? changes,
  }) : _check = check ?? Connectivity().checkConnectivity,
       _changes = changes ?? (() => Connectivity().onConnectivityChanged);

  final Future<List<ConnectivityResult>> Function() _check;
  final Stream<List<ConnectivityResult>> Function() _changes;

  @override
  Stream<bool> watchOnline() => _states().distinct();

  // onConnectivityChanged does not start with the current state.
  Stream<bool> _states() async* {
    try {
      yield _online(await _check());
    } on Object {
      yield true;
    }
    yield* _changes()
        .map(_online)
        .transform(StreamTransformer.fromHandlers(handleError: (_, _, _) {}));
  }

  static bool _online(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);
}

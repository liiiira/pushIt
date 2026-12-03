import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/remote/device_connectivity_repository.dart';

void main() {
  late StreamController<List<ConnectivityResult>> changes;

  setUp(() => changes = StreamController.broadcast());
  tearDown(() => changes.close());

  DeviceConnectivityRepository repository(
    Future<List<ConnectivityResult>> Function() check,
  ) =>
      DeviceConnectivityRepository(check: check, changes: () => changes.stream);

  test('emits the current state first, then each change once', () async {
    final seen = <bool>[];
    final subscription = repository(() async => [ConnectivityResult.wifi])
        .watchOnline()
        .listen(seen.add);
    addTearDown(subscription.cancel);
    await pumpEventQueue();

    changes
      ..add([ConnectivityResult.none])
      ..add([ConnectivityResult.none])
      ..add([ConnectivityResult.mobile, ConnectivityResult.vpn]);
    await pumpEventQueue();

    expect(seen, [true, false, true]);
  });

  test('no network at all is offline', () async {
    expect(
      await repository(() async => [ConnectivityResult.none])
          .watchOnline()
          .first,
      isFalse,
    );
    expect(
      await repository(() async => <ConnectivityResult>[]).watchOnline().first,
      isFalse,
    );
  });

  test('a state the device cannot read counts as online', () async {
    // Requests still fail with a NetworkFailure when the network is gone.
    final seen = <bool>[];
    final errors = <Object>[];
    final subscription = repository(() async => throw MissingPluginException())
        .watchOnline()
        .listen(seen.add, onError: errors.add);
    addTearDown(subscription.cancel);
    await pumpEventQueue();

    changes.addError(PlatformException(code: 'x'));
    await pumpEventQueue();

    expect(seen, [true]);
    expect(errors, isEmpty);
  });
}

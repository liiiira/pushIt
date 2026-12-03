import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/remote_cache.dart';
import 'package:pushit/domain/domain.dart';

void main() {
  late RefreshBus bus;
  late List<Object> answers; // an int is a value, a failure is thrown
  late int fetches;
  late StreamController<User?> users;
  late RemoteCache<int> cache;

  setUp(() {
    bus = RefreshBus();
    answers = [1];
    fetches = 0;
    users = StreamController.broadcast();
    cache = RemoteCache(
      fetch: () async {
        final answer =
            answers[fetches < answers.length ? fetches : answers.length - 1];
        fetches++;
        if (answer is AppFailure) throw answer;
        return answer as int;
      },
      refreshBus: bus,
      users: users.stream,
    );
  });

  tearDown(() async {
    await bus.dispose();
    await users.close();
  });

  test('the first watcher fetches', () async {
    expect(await cache.watch().first, 1);
    expect(fetches, 1);
  });

  test('watchers that start together share one fetch', () async {
    final both = await Future.wait([cache.watch().first, cache.watch().first]);

    expect(both, [1, 1]);
    expect(fetches, 1);
  });

  test('a later watcher gets the last value, then the fresh one', () async {
    await cache.watch().first;
    answers = [1, 2];

    expect(await cache.watch().take(2).toList(), [1, 2]);
  });

  test('refresh reaches every watcher', () async {
    final values = cache.watch().take(2).toList();
    await pumpEventQueue();
    answers = [1, 2];

    await cache.refresh();

    expect(await values, [1, 2]);
  });

  test('a first failed fetch is an error for the watchers', () async {
    answers = [const NetworkFailure()];

    await expectLater(cache.watch(), emitsError(isA<NetworkFailure>()));
  });

  test('once there is a value, a failed fetch keeps it quietly', () async {
    answers = [1, const NetworkFailure()];
    final events = <Object>[];
    final subscription = cache.watch().listen(events.add, onError: events.add);
    await pumpEventQueue();

    await cache.refreshQuietly();
    await pumpEventQueue();
    await subscription.cancel();

    expect(events, [1]);
  });

  test('a RefreshBus signal fetches again while watched', () async {
    final values = cache.watch().take(2).toList();
    await pumpEventQueue();
    answers = [1, 3];

    bus.signal(RefreshReason.resumed);

    expect(await values, [1, 3]);
  });

  test('nobody watching, a signal fetches nothing', () async {
    bus.signal(RefreshReason.pushed);
    await pumpEventQueue();

    expect(fetches, 0);
  });

  test('a refresh after a change never keeps an older answer', () async {
    final slow = Completer<int>();
    var calls = 0;
    final cache = RemoteCache<int>(
      fetch: () => ++calls == 1 ? slow.future : Future.syncValue(2),
      refreshBus: bus,
      users: users.stream,
    );
    final values = <int>[];
    final subscription = cache.watch().listen(values.add);
    addTearDown(subscription.cancel);
    await pumpEventQueue();

    // A change succeeded while the first fetch, which predates it, runs.
    await cache.refresh();
    slow.complete(1);
    await pumpEventQueue();

    expect(values, [2]);
    expect(calls, 2);
  });

  group('when another user signs in', () {
    const lyes = User(
      id: 'u1',
      name: 'Lyes',
      email: 'l@x.io',
      isEmailVerified: true,
    );
    const sara = User(
      id: 'u2',
      name: 'Sara',
      email: 's@x.io',
      isEmailVerified: true,
    );

    test('a new watcher never sees the value of the previous user', () async {
      users.add(lyes);
      expect(await cache.watch().first, 1);
      users
        ..add(null)
        ..add(sara);
      await pumpEventQueue();
      answers = [1, 7];

      expect(await cache.watch().first, 7);
    });

    test('watchers get the value of the new user', () async {
      users.add(lyes);
      final values = cache.watch().take(2).toList();
      await pumpEventQueue();
      answers = [1, 7];

      users.add(sara);

      expect(await values, [1, 7]);
    });

    test('a fetch started for the previous user never shows', () async {
      final slow = Completer<int>();
      var calls = 0;
      final switching = RemoteCache<int>(
        fetch: () => ++calls == 1 ? slow.future : Future.syncValue(7),
        refreshBus: bus,
        users: users.stream,
      );
      users.add(lyes);
      final values = <int>[];
      final subscription = switching.watch().listen(values.add);
      addTearDown(subscription.cancel);
      await pumpEventQueue();

      users.add(sara);
      await pumpEventQueue();
      slow.complete(1);
      await pumpEventQueue();

      expect(values, [7]);
    });

    test('the same user again changes nothing', () async {
      users.add(lyes);
      await cache.watch().first;
      users.add(lyes);
      await pumpEventQueue();

      expect(fetches, 1);
    });
  });
}

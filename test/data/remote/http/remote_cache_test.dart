import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/local/value_cache.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/remote_cache.dart';
import 'package:pushit/domain/domain.dart';

import '../../local/memory_value_caches.dart';

void main() {
  late RefreshBus bus;
  late List<Object> answers; // an int is a value, a failure is thrown
  late int fetches;
  late StreamController<User?> users;
  late RemoteCache<int> cache;

  /// The API: the next of [answers], as JSON.
  Future<Object?> fetch() async {
    final answer =
        answers[fetches < answers.length ? fetches : answers.length - 1];
    fetches++;
    if (answer is AppFailure) throw answer;
    return answer;
  }

  setUp(() {
    bus = RefreshBus();
    answers = [1];
    fetches = 0;
    users = StreamController.broadcast();
    cache = RemoteCache(
      fetch: fetch,
      decode: (json) => json! as int,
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
      decode: (json) => json! as int,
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
        decode: (json) => json! as int,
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

  group('kept on the phone (I1)', () {
    const lyes = User(
      id: 'u1',
      name: 'Lyes',
      email: 'l@x.io',
      isEmailVerified: true,
    );
    late MemoryValueCaches caches;
    late Map<String, Object?> kept; // by user id

    RemoteCache<int> keptIn(ValueCache values) => RemoteCache(
      fetch: fetch,
      decode: (json) => json! as int,
      refreshBus: bus,
      users: users.stream,
      kept: values,
    );

    setUp(() {
      caches = MemoryValueCaches();
      cache = keptIn(caches.named('value'));
      kept = caches.saved['value']!;
    });

    /// What the watchers get: values and failures.
    Future<List<Object>> watched() async {
      final events = <Object>[];
      final subscription = cache.watch().listen(
        events.add,
        onError: events.add,
      );
      await pumpEventQueue();
      await subscription.cancel();
      return events;
    }

    test(
      'a start without network shows the last value, not an error',
      () async {
        kept['u1'] = 7;
        answers = [const NetworkFailure()];
        users.add(lyes);
        await pumpEventQueue();

        expect(await watched(), [7]);
      },
    );

    test(
      'a watcher that starts before the user is known gets it too',
      () async {
        kept['u1'] = 7;
        answers = [const NetworkFailure()];
        final events = <Object>[];
        final subscription = cache.watch().listen(
          events.add,
          onError: events.add,
        );
        await pumpEventQueue();

        users.add(lyes);
        await pumpEventQueue();
        await subscription.cancel();

        expect(events.last, 7);
      },
    );

    test("keeps each answer for the user, as the API's JSON", () async {
      users.add(lyes);
      answers = [5];

      expect(await cache.watch().first, 5);
      await pumpEventQueue();

      expect(kept, {'u1': 5});
    });

    test('the answer of the network follows the kept value', () async {
      kept['u1'] = 7;
      answers = [5];
      users.add(lyes);
      await pumpEventQueue();

      expect(await watched(), [7, 5]);
      expect(kept, {'u1': 5});
    });

    test("another user's value never shows", () async {
      kept['u2'] = 9;
      answers = [const NetworkFailure()];
      users.add(lyes);
      await pumpEventQueue();

      expect(await watched(), [isA<NetworkFailure>()]);
    });

    test(
      'a kept value it cannot read is skipped: the network decides',
      () async {
        kept['u1'] = 'not a number';
        answers = [5];
        users.add(lyes);
        await pumpEventQueue();

        expect(await watched(), [5]);
      },
    );

    test("signing out forgets every user's value", () async {
      kept['u2'] = 9;
      users.add(lyes);
      await cache.watch().first;
      await pumpEventQueue();

      users.add(null);
      await pumpEventQueue();

      expect(kept, isEmpty);
    });

    test(
      'starting signed out forgets what a cut-short sign-out left',
      () async {
        kept['u1'] = 7;

        users.add(null);
        await pumpEventQueue();

        expect(kept, isEmpty);
      },
    );

    test('a cache that fails never stops the value', () async {
      cache = keptIn(const BrokenValueCache());
      users.add(lyes);
      await pumpEventQueue();

      expect(await cache.watch().first, 1);
      users.add(null);
      await pumpEventQueue();
    });
  });
}

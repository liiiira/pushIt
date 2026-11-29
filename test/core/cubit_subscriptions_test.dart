import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/cubit_subscriptions.dart';

final class _Cubit extends Cubit<int> with CubitSubscriptions<int> {
  new() : super(0);
}

void main() {
  test('close cancels every subscription it was given', () async {
    final first = StreamController<int>();
    final second = StreamController<int>();
    final cubit = _Cubit()
      ..addSubscriptions([
        first.stream.listen((_) {}),
        second.stream.listen((_) {}),
      ]);

    await cubit.close();

    expect(first.hasListener, isFalse);
    expect(second.hasListener, isFalse);
  });

  test(
    'cancelSubscriptions cancels them and makes room for new ones',
    () async {
      final old = StreamController<int>();
      final fresh = StreamController<int>();
      final cubit = _Cubit()
        ..addSubscriptions([old.stream.listen((_) {})])
        ..cancelSubscriptions()
        ..addSubscriptions([fresh.stream.listen((_) {})]);
      await pumpEventQueue();

      expect(old.hasListener, isFalse);
      expect(fresh.hasListener, isTrue);

      await cubit.close();
      expect(fresh.hasListener, isFalse);
    },
  );

  test('close waits for the cancellations', () async {
    final cancelled = Completer<void>();
    final controller = StreamController<int>(
      onCancel: () => Future<void>.delayed(Duration.zero, cancelled.complete),
    );
    final cubit = _Cubit()
      ..addSubscriptions([controller.stream.listen((_) {})]);

    await cubit.close();

    expect(cancelled.isCompleted, isTrue);
  });
}

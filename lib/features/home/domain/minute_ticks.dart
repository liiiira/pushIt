import 'dart:async';

/// How long until the next whole minute after [now]: a full minute when
/// [now] is on one.
Duration untilNextMinute(DateTime now) =>
    const Duration(minutes: 1) -
    Duration(
      seconds: now.second,
      milliseconds: now.millisecond,
      microseconds: now.microsecond,
    );

/// Fires on every whole minute of [now], so Home's countdown moves on when
/// a post's minute arrives, not up to a minute later. It re-aligns after
/// each tick, and its timer stops when the listener cancels.
Stream<void> minuteTicks(DateTime Function() now) {
  Timer? timer;
  late final StreamController<void> controller;
  void schedule() {
    timer = Timer(untilNextMinute(now()), () {
      controller.add(null);
      schedule();
    });
  }

  controller = StreamController<void>(
    onListen: schedule,
    onCancel: () => timer?.cancel(),
  );
  return controller.stream;
}

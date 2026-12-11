import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/app/refresh_on_reconnect.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';

void main() {
  test('signals the bus each time the connection comes back', () async {
    final bus = RefreshBus();
    final signals = <RefreshReason>[];
    bus.signals.listen(signals.add);
    final online = StreamController<bool>();
    final listening = refreshOnReconnect(bus, online.stream);

    [true, true, false, false, true, false, true].forEach(online.add);
    await pumpEventQueue();

    expect(signals, [RefreshReason.reconnected, RefreshReason.reconnected]);
    await listening.cancel();
    await bus.dispose();
  });

  test('a start offline is no reconnection', () async {
    final bus = RefreshBus();
    final signals = <RefreshReason>[];
    bus.signals.listen(signals.add);
    final listening = refreshOnReconnect(bus, Stream.fromIterable([false]));

    await pumpEventQueue();

    expect(signals, isEmpty);
    await listening.cancel();
    await bus.dispose();
  });
}

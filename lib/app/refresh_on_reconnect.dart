import 'dart:async';

import 'package:pushit/data/remote/http/refresh_bus.dart';

/// Tells [bus] each time [online] goes from `false` to `true`, so remote
/// repositories fetch again and a screen that failed offline comes back.
/// Cancel the subscription with the app session.
StreamSubscription<bool> refreshOnReconnect(
  RefreshBus bus,
  Stream<bool> online,
) {
  bool? last;
  return online.listen((isOnline) {
    if (isOnline && last == false) bus.signal(RefreshReason.reconnected);
    last = isOnline;
  });
}

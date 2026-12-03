import 'package:flutter/widgets.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';

/// Tells [bus] each time the app comes back to the foreground, so remote
/// repositories fetch again. Dispose the listener with the app session.
AppLifecycleListener refreshOnResume(RefreshBus bus) =>
    AppLifecycleListener(onResume: () => bus.signal(RefreshReason.resumed));

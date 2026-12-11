import 'dart:async';

/// Why remote data may have changed without the app changing it.
enum RefreshReason {
  /// The app came back to the foreground.
  resumed,

  /// A push message said something changed on the server.
  pushed,

  /// The connection came back.
  reconnected,
}

/// Tells remote repositories to fetch again (docs/ARCHITECTURE.md, "Remote
/// data layer"). A repository that waits for the server, such as a post
/// being published, also polls on its own timer.
final class RefreshBus {
  final StreamController<RefreshReason> _signals = StreamController.broadcast();

  Stream<RefreshReason> get signals => _signals.stream;

  void signal(RefreshReason reason) {
    if (!_signals.isClosed) _signals.add(reason);
  }

  Future<void> dispose() => _signals.close();
}

import 'dart:async';

import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/push_messages.dart';
import 'package:pushit/domain/domain.dart';

/// What the app does with push (docs/API.md §4.4, Push):
/// - registers this device's token each time a creator signs in, and a new
///   token while signed in;
/// - refreshes the remote data on any push;
/// - opens the screen of a tapped push, including the one that launched
///   the app.
final class PushCoordinator {
  new({
    required this._messages,
    required this._tokens,
    required this._users,
    required this._refreshBus,
    required this._open,
  });

  final PushMessages _messages;
  final PushTokenRepository _tokens;
  final Stream<User?> _users;
  final RefreshBus _refreshBus;
  final void Function(String location) _open;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  bool _isSignedIn = false;

  void start() {
    _subscriptions.addAll([
      _users.listen((user) {
        final signedIn = user != null;
        if (signedIn && !_isSignedIn) unawaited(_registerCurrent());
        _isSignedIn = signedIn;
      }),
      _messages.tokenChanges.listen((token) {
        if (_isSignedIn) unawaited(_register(token));
      }),
      _messages.received.listen(
        (_) => _refreshBus.signal(RefreshReason.pushed),
      ),
      _messages.opened.listen(_openMessage),
    ]);
    unawaited(
      _messages.launchMessage().then((message) {
        if (message != null) _openMessage(message);
      }),
    );
  }

  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
  }

  void _openMessage(PushMessage message) => _open(routeFor(message));

  Future<void> _registerCurrent() async {
    final token = await _messages.token();
    if (token != null) await _register(token);
  }

  Future<void> _register(String token) async {
    try {
      await _tokens.register(token);
    } on Object {
      // Registered again at the next sign-in or new token.
    }
  }
}

/// The screen a push opens (docs/API.md §4.4, Push); the activity list
/// when the push lacks what its screen needs.
String routeFor(PushMessage message) {
  final postId = message.postId;
  final platform = message.platform;
  return switch (message.kind) {
    ActivityKind.published ||
    ActivityKind.failed ||
    ActivityKind.assistedConfirmed when postId != null =>
      RoutePaths.libraryPostFor(postId),
    ActivityKind.reconnectNeeded => RoutePaths.accounts,
    ActivityKind.assistedReminder when postId != null && platform != null =>
      RoutePaths.assistedFor(postId, platform.name, fromReminder: true),
    _ => RoutePaths.activity,
  };
}

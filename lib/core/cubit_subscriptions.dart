import 'dart:async';

import 'package:bloc/bloc.dart';

/// Owns a cubit's stream subscriptions, so it never leaks one.
///
/// A cubit that watches repositories hands each `listen(...)` to
/// [addSubscriptions]. [cancelSubscriptions] drops them, for example before
/// listening again on retry, and [close] cancels whatever is left.
mixin CubitSubscriptions<S> on BlocBase<S> {
  final List<StreamSubscription<Object?>> _subscriptions = [];

  void addSubscriptions(Iterable<StreamSubscription<Object?>> subscriptions) =>
      _subscriptions.addAll(subscriptions);

  /// Cancels every subscription without waiting for it.
  void cancelSubscriptions() => unawaited(_cancelAll());

  Future<void> _cancelAll() async {
    final active = [..._subscriptions];
    _subscriptions.clear();
    await Future.wait(active.map((subscription) => subscription.cancel()));
  }

  @override
  Future<void> close() async {
    await _cancelAll();
    await super.close();
  }
}

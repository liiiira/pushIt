import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/domain/account_display.dart';
import 'package:pushit/features/accounts/domain/reconnect_risk.dart';

part 'accounts_state.dart';

/// C1: the connected accounts against the plan limit, and what each one
/// that needs reconnecting puts at risk.
class AccountsCubit extends Cubit<AccountsState> {
  new({
    required this._accounts,
    required this._posts,
    required this._subscription,
    required this._clock,
  }) : super(const AccountsState());

  final AccountsRepository _accounts;
  final PostsRepository _posts;
  final SubscriptionRepository _subscription;
  final Clock _clock;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  List<ConnectedAccount>? _latestAccounts;
  List<Post> _latestPosts = const [];

  void started() => _listen();

  /// I3: loads everything again.
  void reloadTapped() => _listen();

  /// After the reconnect prompt (C5); the accounts stream then updates.
  Future<void> reconnectTapped(ConnectedAccount account) async {
    try {
      await _accounts.reconnect(account.id);
    } on AppFailure catch (failure) {
      if (isClosed) return;
      emit(state.copyWith(actionFailure: () => failure));
      emit(state.copyWith(actionFailure: () => null));
    }
  }

  void _listen() {
    _cancel();
    _latestAccounts = null;
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    _subscriptions.addAll([
      _accounts.watchAccounts().listen((accounts) {
        _latestAccounts = accounts;
        _publish();
      }, onError: _failed),
      // Posts only feed the reconnect risk: a failure there leaves it empty.
      _posts.watchPosts().listen((posts) {
        _latestPosts = posts;
        _publish();
      }, onError: (Object _) {}),
      _subscription.watchSubscription().listen(
        (subscription) => emit(
          state.copyWith(accountLimit: () => subscription.plan.accountLimit),
        ),
        onError: (Object _) {},
      ),
    ]);
  }

  void _publish() {
    final accounts = _latestAccounts;
    if (accounts == null) return;
    final now = _clock.now();
    emit(
      state.copyWith(
        status: accounts.isEmpty ? ViewStatus.empty : ViewStatus.ready,
        accounts: accounts,
        risks: {
          for (final account in accounts.where(canReconnect))
            account.id: reconnectRiskOf(account, _latestPosts, now: now),
        },
      ),
    );
  }

  void _failed(Object error) {
    _cancel();
    emit(
      state.copyWith(
        status: ViewStatus.failure,
        failure: () => error is AppFailure ? error : UnknownFailure(error),
      ),
    );
  }

  void _cancel() {
    final active = [..._subscriptions];
    _subscriptions.clear();
    for (final subscription in active) {
      unawaited(subscription.cancel());
    }
  }

  @override
  Future<void> close() async {
    _cancel();
    await super.close();
  }
}

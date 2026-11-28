import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/domain/reconnect_risk.dart';

part 'account_detail_state.dart';

/// C4: one account, kept up to date, with Reconnect and Disconnect.
class AccountDetailCubit extends Cubit<AccountDetailState> {
  new({
    required this._accountId,
    required this._accounts,
    required this._posts,
    required this._clock,
  }) : super(const AccountDetailState());

  final String _accountId;
  final AccountsRepository _accounts;
  final PostsRepository _posts;
  final Clock _clock;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  List<ConnectedAccount>? _latestAccounts;
  List<Post> _latestPosts = const [];

  void started() => _listen();

  /// I3: loads the account again.
  void reloadTapped() => _listen();

  void _listen() {
    _cancel();
    _latestAccounts = null;
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    _subscriptions.addAll([
      _accounts.watchAccounts().listen((accounts) {
        _latestAccounts = accounts;
        _publish();
      }, onError: _failed),
      // Posts only feed the reconnect risk.
      _posts.watchPosts().listen((posts) {
        _latestPosts = posts;
        _publish();
      }, onError: (Object _) {}),
    ]);
  }

  Future<void> reconnectTapped() => _act(_accounts.reconnect);

  /// The view leaves once [AccountDetailState.isDisconnected].
  Future<void> disconnectTapped() async {
    if (await _act(_accounts.disconnect) && !isClosed) {
      emit(state.copyWith(isDisconnected: true));
    }
  }

  Future<bool> _act(Future<void> Function(String accountId) action) async {
    try {
      await action(_accountId);
      return true;
    } on AppFailure catch (failure) {
      if (isClosed) return false;
      emit(state.copyWith(actionFailure: () => failure));
      emit(state.copyWith(actionFailure: () => null));
      return false;
    }
  }

  void _publish() {
    final accounts = _latestAccounts;
    if (accounts == null || state.isDisconnected) return;
    final account = accounts.where((a) => a.id == _accountId).firstOrNull;
    emit(
      state.copyWith(
        status: account == null ? ViewStatus.empty : ViewStatus.ready,
        account: () => account,
        risk: account == null
            ? const ReconnectRisk()
            : reconnectRiskOf(account, _latestPosts, now: _clock.now()),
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

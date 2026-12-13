import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/cubit_subscriptions.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/domain/reconnect_risk.dart';

part 'account_detail_state.dart';

/// C4: one account, kept up to date, with Reconnect and Disconnect.
class AccountDetailCubit extends Cubit<AccountDetailState>
    with CubitSubscriptions<AccountDetailState> {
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

  List<ConnectedAccount>? _latestAccounts;
  List<Post> _latestPosts = const [];

  void started() => _listen();

  /// I3: loads the account again.
  void reloadTapped() => _listen();

  void _listen() {
    cancelSubscriptions();
    _latestAccounts = null;
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    addSubscriptions([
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

  Future<void> reconnectTapped() =>
      _act(AccountAction.reconnect, _accounts.reconnect);

  /// The view leaves once [AccountDetailState.isDisconnected].
  Future<void> disconnectTapped() async {
    if (await _act(AccountAction.disconnect, _accounts.disconnect) &&
        !isClosed) {
      emit(state.copyWith(isDisconnected: true));
    }
  }

  Future<bool> _act(
    AccountAction kind,
    Future<void> Function(String accountId) action,
  ) async {
    try {
      await action(_accountId);
      return true;
    } on Object catch (error) {
      final failure = AppFailure.from(error);
      if (isClosed || failure is CanceledFailure) return false;
      emit(
        state.copyWith(actionFailure: () => failure, failedAction: () => kind),
      );
      emit(state.copyWith(actionFailure: () => null, failedAction: () => null));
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
        failure: () => null,
        account: () => account,
        risk: account == null
            ? const ReconnectRisk()
            : reconnectRiskOf(account, _latestPosts, now: _clock.now()),
      ),
    );
  }

  /// Keeps listening: a refresh (the app resumed, the connection came back)
  /// brings what failed, and the screen shows it.
  void _failed(Object error) {
    emit(
      state.copyWith(
        status: ViewStatus.failure,
        failure: () => AppFailure.from(error),
      ),
    );
  }
}

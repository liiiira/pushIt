import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/cubit_subscriptions.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/home/domain/build_dashboard.dart';
import 'package:pushit/features/home/domain/minute_ticks.dart';

part 'home_state.dart';

/// B1, B2: the dashboard from the posts, accounts and plan, kept up to date
/// as they change and as time passes.
class HomeCubit extends Cubit<HomeState> with CubitSubscriptions<HomeState> {
  /// `ticks` fires on every whole minute, to count down (tests pass their
  /// own).
  new({
    required this._posts,
    required this._accounts,
    required this._subscription,
    required this._auth,
    required this._clock,
    this._ticks,
    this._build = const BuildDashboard(),
  }) : super(const HomeState());

  final PostsRepository _posts;
  final AccountsRepository _accounts;
  final SubscriptionRepository _subscription;
  final AuthRepository _auth;
  final Clock _clock;
  final Stream<void> Function()? _ticks;
  final BuildDashboard _build;

  StreamSubscription<User?>? _user;
  List<Post>? _latestPosts;
  List<ConnectedAccount>? _latestAccounts;
  Plan? _plan;

  void started() {
    _user = _auth.watchUser().listen(
      (user) => emit(
        state.copyWith(
          userName: () => user?.name,
          isEmailVerified: user?.isEmailVerified ?? true,
        ),
      ),
      // Without a user, Home simply shows no name.
      onError: (Object _) {},
    );
    _listen();
  }

  /// I3: loads everything again.
  void retryTapped() => _listen();

  /// After the reconnect prompt (C5); the accounts stream then updates.
  Future<void> reconnectTapped(ConnectedAccount account) async {
    try {
      await _accounts.reconnect(account.id);
    } on Object catch (error) {
      final failure = AppFailure.from(error);
      if (isClosed || failure is CanceledFailure) return;
      emit(state.copyWith(actionFailure: () => failure));
      emit(state.copyWith(actionFailure: () => null));
    }
  }

  void _listen() {
    cancelSubscriptions();
    _latestPosts = null;
    _latestAccounts = null;
    _plan = null;
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    addSubscriptions([
      _posts.watchPosts().listen((posts) {
        _latestPosts = posts;
        _publish();
      }, onError: _failed),
      _accounts.watchAccounts().listen((accounts) {
        _latestAccounts = accounts;
        _publish();
      }, onError: _failed),
      _subscription.watchSubscription().listen((subscription) {
        _plan = subscription.plan;
        _publish();
      }, onError: _failed),
      (_ticks?.call() ?? minuteTicks(_clock.now)).listen((_) => _publish()),
    ]);
  }

  void _publish() {
    final posts = _latestPosts;
    final accounts = _latestAccounts;
    final plan = _plan;
    if (posts == null || accounts == null || plan == null) return;
    emit(
      state.copyWith(
        status: ViewStatus.ready,
        failure: () => null,
        dashboard: () => _build(
          posts: posts,
          accounts: accounts,
          plan: plan,
          now: _clock.now(),
        ),
      ),
    );
  }

  /// Keeps listening: a refresh (the app resumed, the connection came back)
  /// brings what failed, and Home shows it.
  void _failed(Object error) {
    emit(
      state.copyWith(
        status: ViewStatus.failure,
        failure: () => AppFailure.from(error),
      ),
    );
  }

  @override
  Future<void> close() async {
    await _user?.cancel();
    await super.close();
  }
}

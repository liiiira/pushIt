import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/cubit_subscriptions.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/activity/domain/group_activity_by_day.dart';

part 'activity_state.dart';

/// B3: the last 30 days of activity, grouped by day. Failed platforms that
/// are still failed can be retried; their reason comes from the posts.
class ActivityCubit extends Cubit<ActivityState>
    with CubitSubscriptions<ActivityState> {
  new({
    required this._activity,
    required this._posts,
    required this._accounts,
    required this._clock,
    this._group = const GroupActivityByDay(),
  }) : super(const ActivityState());

  final ActivityRepository _activity;
  final PostsRepository _posts;
  final AccountsRepository _accounts;
  final Clock _clock;
  final GroupActivityByDay _group;

  List<ActivityItem>? _items;
  List<Post>? _latestPosts;

  void started() => _listen();

  /// I3: loads everything again.
  void reloadTapped() => _listen();

  /// Posts a failed platform again; the posts stream then hides Retry.
  Future<void> retryTapped(ActivityItem item) => _retry(item);

  /// For a platform whose sign-in ran out: reconnects its account (after
  /// the reconnect prompt), then posts again.
  Future<void> reconnectAndRetryTapped(ActivityItem item) =>
      _retry(item, reconnect: state.accountToReconnect(item));

  Future<void> _retry(ActivityItem item, {ConnectedAccount? reconnect}) async {
    final postId = item.postId;
    final platform = item.platform;
    if (postId == null || platform == null || state.isRetrying(item)) return;
    emit(state.copyWith(retryingIds: {...state.retryingIds, item.id}));
    AppFailure? failure;
    try {
      if (reconnect != null) await _accounts.reconnect(reconnect.id);
      await _posts.retry(postId, platform);
    } on Object catch (error) {
      failure = AppFailure.from(error);
      // Closing the sign-in browser: nothing to retry, nothing to show.
      if (failure is CanceledFailure) failure = null;
    }
    if (isClosed) return;
    emit(
      state.copyWith(
        retryingIds: {...state.retryingIds}..remove(item.id),
        actionFailure: () => failure,
      ),
    );
    if (failure != null) emit(state.copyWith(actionFailure: () => null));
  }

  void _listen() {
    cancelSubscriptions();
    _items = null;
    _latestPosts = null;
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    addSubscriptions([
      _activity.watchActivity().listen((items) {
        _items = items;
        _publish();
      }, onError: _failed),
      _posts.watchPosts().listen((posts) {
        _latestPosts = posts;
        _publish();
      }, onError: _failed),
      // Accounts only tell which account to reconnect before a retry.
      _accounts.watchAccounts().listen(
        (accounts) => emit(
          state.copyWith(
            accounts: {for (final account in accounts) account.id: account},
          ),
        ),
        onError: (Object _) {},
      ),
    ]);
  }

  void _publish() {
    final items = _items;
    final posts = _latestPosts;
    if (items == null || posts == null) return;
    emit(
      state.copyWith(
        status: items.isEmpty ? ViewStatus.empty : ViewStatus.ready,
        failure: () => null,
        groups: _group(items, now: _clock.now()),
        failedTargets: {
          for (final post in posts)
            for (final target in post.targets)
              if (target.status == TargetStatus.failed)
                (post.id, target.platform): target,
        },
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

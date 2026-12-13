import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:pushit/core/cubit_subscriptions.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';

part 'post_detail_state.dart';

/// F3–F4: one post, its platforms, statistics, retry and a new time.
class PostDetailCubit extends Cubit<PostDetailState>
    with CubitSubscriptions<PostDetailState> {
  new({
    required this._postId,
    required this._posts,
    required this._accounts,
    required this._subscription,
  }) : super(const PostDetailState());

  final String _postId;
  final PostsRepository _posts;
  final AccountsRepository _accounts;
  final SubscriptionRepository _subscription;

  void started() {
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    cancelSubscriptions();
    addSubscriptions([
      _accounts.watchAccounts().listen(
        (accounts) => emit(state.copyWith(accounts: accounts)),
        onError: (Object _) {},
      ),
      _subscription.watchSubscription().listen(
        (subscription) => emit(
          state.copyWith(showsStatistics: subscription.plan.hasStatistics),
        ),
        onError: (Object _) {},
      ),
      _posts
          .watchPost(_postId)
          .listen(
            (post) => emit(
              state.copyWith(
                status: ViewStatus.ready,
                post: () => post,
                failure: () => null,
              ),
            ),
            onError: (Object error) => emit(
              state.copyWith(
                status: ViewStatus.failure,
                failure: () => AppFailure.from(error),
              ),
            ),
          ),
    ]);
  }

  Future<void> retryTapped(PlatformId platform) =>
      _run(platform, () => _posts.retry(_postId, platform));

  /// Reconnects the platform's account, then retries (F4).
  Future<void> reconnectAndRetryTapped(PlatformId platform) =>
      _run(platform, () async {
        final accountId = state.post?.targetFor(platform)?.accountId;
        if (accountId != null) await _accounts.reconnect(accountId);
        await _posts.retry(_postId, platform);
      });

  /// F3's Change time: moves the post to [choice], until publishing
  /// starts (`canReschedule`). The post shows the new time at once.
  Future<void> rescheduleTapped(ScheduleChoice choice) async {
    emit(state.copyWith(isRescheduling: true, actionFailure: () => null));
    try {
      final moved = await _posts.reschedule(_postId, choice);
      if (isClosed) return;
      emit(state.copyWith(isRescheduling: false, post: () => moved));
    } on Object catch (error) {
      if (isClosed) return;
      emit(
        state.copyWith(
          isRescheduling: false,
          actionFailure: () => AppFailure.from(error),
        ),
      );
    }
  }

  /// The view showed [PostDetailState.actionFailure].
  void actionFailureShown() => emit(state.copyWith(actionFailure: () => null));

  Future<void> _run(PlatformId platform, Future<void> Function() action) async {
    emit(state.copyWith(busyPlatform: () => platform));
    try {
      await action();
      if (isClosed) return;
      emit(state.copyWith(busyPlatform: () => null));
    } on Object catch (error) {
      if (isClosed) return;
      final failure = AppFailure.from(error);
      emit(
        state.copyWith(
          busyPlatform: () => null,
          // The creator closed the sign-in page: nothing to show.
          actionFailure: () => failure is CanceledFailure ? null : failure,
        ),
      );
    }
  }
}

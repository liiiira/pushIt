import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/cubit_subscriptions.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/calendar/domain/calendar_rules.dart';

part 'calendar_state.dart';

/// E1–E4: posts by day and by week, with reschedule and cancel.
class CalendarCubit extends Cubit<CalendarState>
    with CubitSubscriptions<CalendarState> {
  new({required this._posts, required this._accounts, required Clock clock})
    : super(CalendarState(selectedDay: dateOnly(clock.now())));

  final PostsRepository _posts;
  final AccountsRepository _accounts;

  void started() {
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    cancelSubscriptions();
    addSubscriptions([
      _accounts.watchAccounts().listen(
        (accounts) => emit(state.copyWith(accounts: accounts)),
        // Without them each post shows its platforms' own method.
        onError: (Object _) {},
      ),
      _posts.watchPosts().listen(
        (posts) => emit(
          state.copyWith(
            status: ViewStatus.ready,
            posts: posts.where((p) => !p.isDraft).toList(),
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

  /// Shows [day] in Day mode (E1, or E3 when empty).
  void daySelected(DateTime day) =>
      emit(state.copyWith(selectedDay: dateOnly(day), mode: CalendarMode.day));

  void modeChanged(CalendarMode mode) => emit(state.copyWith(mode: mode));

  Future<void> rescheduleTapped(String postId, ScheduleChoice choice) =>
      _run(() => _posts.reschedule(postId, choice));

  Future<void> cancelTapped(String postId) => _run(() => _posts.cancel(postId));

  void actionFailureShown() => emit(state.copyWith(actionFailure: () => null));

  Future<void> _run(Future<Object?> Function() action) async {
    try {
      await action();
    } on Object catch (error) {
      if (isClosed) return;
      emit(state.copyWith(actionFailure: () => AppFailure.from(error)));
    }
  }
}

import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:pushit/core/cubit_subscriptions.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';

part 'drafts_state.dart';

/// D12 and D1's Drafts tab: the saved drafts.
class DraftsCubit extends Cubit<DraftsState>
    with CubitSubscriptions<DraftsState> {
  new({required this._posts}) : super(const DraftsState());

  final PostsRepository _posts;

  void started() {
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    cancelSubscriptions();
    addSubscriptions([
      _posts.watchPosts().listen(
        (posts) {
          final drafts = posts.where((p) => p.isDraft).toList();
          emit(
            state.copyWith(
              status: drafts.isEmpty ? ViewStatus.empty : ViewStatus.ready,
              drafts: drafts,
              failure: () => null,
            ),
          );
        },
        onError: (Object error) => emit(
          state.copyWith(
            status: ViewStatus.failure,
            failure: () => AppFailure.from(error),
          ),
        ),
      ),
    ]);
  }

  /// Discards a draft, and resolves to whether it is gone. One that fails
  /// (offline, say) stays, and [DraftsState.actionFailure] says so.
  Future<bool> discardTapped(String draftId) async {
    try {
      await _posts.discardDraft(draftId);
      return true;
    } on Object catch (error) {
      if (!isClosed) {
        emit(state.copyWith(actionFailure: () => AppFailure.from(error)));
      }
      return false;
    }
  }

  /// The view showed [DraftsState.actionFailure].
  void actionFailureShown() => emit(state.copyWith(actionFailure: () => null));
}

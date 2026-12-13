import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:pushit/core/cubit_subscriptions.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/library/domain/edit_plan.dart';

part 'edit_everywhere_state.dart';

/// F5: edit the title and the description (caption): in pushIt, and on
/// every platform that allows it.
class EditEverywhereCubit extends Cubit<EditEverywhereState>
    with CubitSubscriptions<EditEverywhereState> {
  new({required this._postId, required this._posts})
    : super(const EditEverywhereState());

  final String _postId;
  final PostsRepository _posts;

  /// Loads the post once; later changes must not overwrite the edits.
  void started() {
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    cancelSubscriptions();
    addSubscriptions([
      _posts
          .watchPost(_postId)
          .take(1)
          .listen(
            (post) => emit(
              state.copyWith(
                status: ViewStatus.ready,
                post: () => post,
                title: draftFromPost(post).title,
                caption: post.caption,
              ),
            ),
            onError: (Object error) {
              // Stop at the first error too. Not `cancelOnError`: it waits
              // for the cancel future before reporting the error.
              cancelSubscriptions();
              emit(
                state.copyWith(
                  status: ViewStatus.failure,
                  failure: () => AppFailure.from(error),
                ),
              );
            },
          ),
    ]);
  }

  void titleChanged(String title) => emit(state.copyWith(title: title));

  void captionChanged(String caption) => emit(state.copyWith(caption: caption));

  Future<void> applyTapped() async {
    final post = state.post;
    if (post == null || !state.canApply) return;
    emit(state.copyWith(isSubmitting: true, actionFailure: () => null));
    try {
      final results = await _posts.editEverywhere(
        _postId,
        title: state.isTitleEdited ? state.title.trim() : null,
        caption: state.caption != post.caption ? state.caption.trim() : null,
      );
      if (isClosed) return;
      emit(state.copyWith(isSubmitting: false, results: () => results));
    } on Object catch (error) {
      if (isClosed) return;
      emit(
        state.copyWith(
          isSubmitting: false,
          actionFailure: () => AppFailure.from(error),
        ),
      );
    }
  }

  /// The view showed [EditEverywhereState.actionFailure].
  void actionFailureShown() => emit(state.copyWith(actionFailure: () => null));
}

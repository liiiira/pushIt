import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:pushit/core/cubit_subscriptions.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/library/domain/library_filter.dart';

part 'library_state.dart';

/// F1–F2: every post (drafts aside), filtered by tab.
class LibraryCubit extends Cubit<LibraryState>
    with CubitSubscriptions<LibraryState> {
  new({required this._posts}) : super(const LibraryState());

  final PostsRepository _posts;

  void started() {
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    cancelSubscriptions();
    addSubscriptions([
      _posts.watchPosts().listen(
        (posts) {
          final library = posts.where((p) => !p.isDraft).toList();
          emit(
            state.copyWith(
              status: library.isEmpty ? ViewStatus.empty : ViewStatus.ready,
              posts: library,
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

  void retryTapped() => started();

  void filterChanged(LibraryFilter filter) =>
      emit(state.copyWith(filter: filter));
}

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:pushit/core/cubit_subscriptions.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';

part 'delete_confirm_state.dart';

/// F6: the post to delete, loaded once.
class DeleteConfirmCubit extends Cubit<DeleteConfirmState>
    with CubitSubscriptions<DeleteConfirmState> {
  new({required this._postId, required this._posts, required this._accounts})
    : super(const DeleteConfirmState());

  final String _postId;
  final PostsRepository _posts;
  final AccountsRepository _accounts;

  void started() {
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    cancelSubscriptions();
    addSubscriptions([
      _accounts.watchAccounts().listen(
        (accounts) => emit(state.copyWith(accounts: accounts)),
        // Without them the plan shows each platform's own method.
        onError: (Object _) {},
      ),
      _posts
          .watchPost(_postId)
          .take(1)
          .listen(
            (post) => emit(
              state.copyWith(status: ViewStatus.ready, post: () => post),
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
}

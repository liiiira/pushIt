part of 'delete_confirm_cubit.dart';

final class DeleteConfirmState extends Equatable {
  const new({
    this.status = ViewStatus.initial,
    this.post,
    this.accounts = const [],
    this.failure,
  });

  final ViewStatus status;
  final Post? post;

  /// How each platform deletes depends on them; empty until they load.
  final List<ConnectedAccount> accounts;
  final AppFailure? failure;

  DeleteConfirmState copyWith({
    ViewStatus? status,
    Post? Function()? post,
    List<ConnectedAccount>? accounts,
    AppFailure? Function()? failure,
  }) => DeleteConfirmState(
    status: status ?? this.status,
    post: post != null ? post() : this.post,
    accounts: accounts != null ? List.unmodifiable(accounts) : this.accounts,
    failure: failure != null ? failure() : this.failure,
  );

  @override
  List<Object?> get props => [status, post, accounts, failure];
}

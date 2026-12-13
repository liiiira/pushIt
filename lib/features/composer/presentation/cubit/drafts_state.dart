part of 'drafts_cubit.dart';

final class DraftsState extends Equatable {
  const new({
    this.status = ViewStatus.initial,
    this.drafts = const [],
    this.failure,
    this.actionFailure,
  });

  final ViewStatus status;
  final List<Post> drafts;
  final AppFailure? failure;

  /// A discard that failed, until the view showed it.
  final AppFailure? actionFailure;

  DraftsState copyWith({
    ViewStatus? status,
    List<Post>? drafts,
    AppFailure? Function()? failure,
    AppFailure? Function()? actionFailure,
  }) => DraftsState(
    status: status ?? this.status,
    drafts: drafts != null ? List.unmodifiable(drafts) : this.drafts,
    failure: failure != null ? failure() : this.failure,
    actionFailure: actionFailure != null ? actionFailure() : this.actionFailure,
  );

  @override
  List<Object?> get props => [status, drafts, failure, actionFailure];
}

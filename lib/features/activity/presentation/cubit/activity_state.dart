part of 'activity_cubit.dart';

final class ActivityState extends Equatable {
  const new({
    this.status = ViewStatus.initial,
    this.groups = const [],
    this.failedTargets = const {},
    this.accounts = const {},
    this.retryingIds = const {},
    this.failure,
    this.actionFailure,
  });

  final ViewStatus status;
  final List<ActivityGroup> groups;

  /// Targets still failed, by post id and platform.
  final Map<(String, PlatformId), PostTarget> failedTargets;

  /// The connected accounts, by id.
  final Map<String, ConnectedAccount> accounts;

  /// Activity items whose retry is running.
  final Set<String> retryingIds;

  /// Why loading failed (I3).
  final AppFailure? failure;

  /// Why the last retry failed; set for one emission.
  final AppFailure? actionFailure;

  /// Whether [item] is a failure that can still be retried.
  bool canRetry(ActivityItem item) =>
      item.kind == ActivityKind.failed &&
      failedTargets.containsKey(_keyOf(item));

  bool isRetrying(ActivityItem item) => retryingIds.contains(item.id);

  /// Why [item]'s platform failed, while it still is.
  TargetFailureReason? failureReasonOf(ActivityItem item) =>
      failedTargets[_keyOf(item)]?.failureReason;

  /// The account to reconnect before retrying [item]: its platform failed
  /// because the sign-in ran out. `null` for any other failure.
  ConnectedAccount? accountToReconnect(ActivityItem item) {
    final target = failedTargets[_keyOf(item)];
    final accountId = target?.accountId;
    if (target?.failureReason != TargetFailureReason.signInExpired ||
        accountId == null) {
      return null;
    }
    return accounts[accountId];
  }

  (String, PlatformId)? _keyOf(ActivityItem item) {
    final postId = item.postId;
    final platform = item.platform;
    return postId == null || platform == null ? null : (postId, platform);
  }

  ActivityState copyWith({
    ViewStatus? status,
    List<ActivityGroup>? groups,
    Map<(String, PlatformId), PostTarget>? failedTargets,
    Map<String, ConnectedAccount>? accounts,
    Set<String>? retryingIds,
    AppFailure? Function()? failure,
    AppFailure? Function()? actionFailure,
  }) => ActivityState(
    status: status ?? this.status,
    groups: groups == null ? this.groups : List.unmodifiable(groups),
    failedTargets: failedTargets == null
        ? this.failedTargets
        : Map.unmodifiable(failedTargets),
    accounts: accounts == null ? this.accounts : Map.unmodifiable(accounts),
    retryingIds: retryingIds == null
        ? this.retryingIds
        : Set.unmodifiable(retryingIds),
    failure: failure != null ? failure() : this.failure,
    actionFailure: actionFailure != null ? actionFailure() : this.actionFailure,
  );

  @override
  List<Object?> get props => [
    status,
    groups,
    failedTargets,
    accounts,
    retryingIds,
    failure,
    actionFailure,
  ];
}

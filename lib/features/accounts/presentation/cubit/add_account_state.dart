part of 'add_account_cubit.dart';

final class AddAccountState extends Equatable {
  const new({this.plan, this.connecting, this.isDone = false, this.failure});

  /// `null` until known; nothing is locked meanwhile.
  final Plan? plan;

  /// The platform being connected.
  final PlatformId? connecting;

  /// The account is connected: the view leaves.
  final bool isDone;

  /// Why the last connection failed.
  final AppFailure? failure;

  /// Whether [platform] needs a paid plan this plan lacks (X on Free).
  bool isLocked(PlatformId platform) {
    final plan = this.plan;
    return plan != null &&
        capabilityOf(platform).requiresPaidPlan &&
        !plan.hasX;
  }

  AddAccountState copyWith({
    Plan? Function()? plan,
    PlatformId? Function()? connecting,
    bool? isDone,
    AppFailure? Function()? failure,
  }) => AddAccountState(
    plan: plan != null ? plan() : this.plan,
    connecting: connecting != null ? connecting() : this.connecting,
    isDone: isDone ?? this.isDone,
    failure: failure != null ? failure() : this.failure,
  );

  @override
  List<Object?> get props => [plan, connecting, isDone, failure];
}

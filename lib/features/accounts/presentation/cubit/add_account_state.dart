part of 'add_account_cubit.dart';

final class AddAccountState extends Equatable {
  const new({
    this.plan,
    this.connected = const {},
    this.connecting,
    this.isDone = false,
    this.failure,
  });

  /// `null` until known; nothing is locked meanwhile.
  final Plan? plan;

  /// The platforms with an account already, expired ones too (C4 signs
  /// them in again). C2 shows them connected, and never connects them twice.
  final Set<PlatformId> connected;

  /// The platform being connected.
  final PlatformId? connecting;

  /// The account is connected: the view leaves.
  final bool isDone;

  /// Why the last connection failed.
  final AppFailure? failure;

  bool isConnected(PlatformId platform) => connected.contains(platform);

  /// Whether [platform] needs a paid plan this plan lacks (X on Free).
  bool isLocked(PlatformId platform) {
    final plan = this.plan;
    return plan != null &&
        capabilityOf(platform).requiresPaidPlan &&
        !plan.hasX;
  }

  AddAccountState copyWith({
    Plan? Function()? plan,
    Set<PlatformId>? connected,
    PlatformId? Function()? connecting,
    bool? isDone,
    AppFailure? Function()? failure,
  }) => AddAccountState(
    plan: plan != null ? plan() : this.plan,
    connected: connected ?? this.connected,
    connecting: connecting != null ? connecting() : this.connecting,
    isDone: isDone ?? this.isDone,
    failure: failure != null ? failure() : this.failure,
  );

  @override
  List<Object?> get props => [plan, connected, connecting, isDone, failure];
}

part of 'settings_cubit.dart';

final class SettingsState extends Equatable {
  const new({this.user, this.plan, this.usage, this.actionFailure});

  /// `null` until known, and once signed out.
  final User? user;
  final Plan? plan;

  /// `null` until both the plan and the usage are known.
  final UsageSummary? usage;

  /// Why the last sign-out or deletion failed; set for one emission.
  final AppFailure? actionFailure;

  SettingsState copyWith({
    User? Function()? user,
    Plan? Function()? plan,
    UsageSummary? Function()? usage,
    AppFailure? Function()? actionFailure,
  }) => SettingsState(
    user: user != null ? user() : this.user,
    plan: plan != null ? plan() : this.plan,
    usage: usage != null ? usage() : this.usage,
    actionFailure: actionFailure != null ? actionFailure() : this.actionFailure,
  );

  @override
  List<Object?> get props => [user, plan, usage, actionFailure];
}

part of 'accounts_cubit.dart';

final class AccountsState extends Equatable {
  const new({
    this.status = ViewStatus.initial,
    this.accounts = const [],
    this.accountLimit,
    this.risks = const {},
    this.failure,
    this.actionFailure,
  });

  final ViewStatus status;
  final List<ConnectedAccount> accounts;

  /// The plan's account limit ("4 of 10"); `null` until known.
  final int? accountLimit;

  /// By account id, for the accounts that can be reconnected.
  final Map<String, ReconnectRisk> risks;

  /// Why loading failed (I3).
  final AppFailure? failure;

  /// Why the last reconnect failed; set for one emission.
  final AppFailure? actionFailure;

  ReconnectRisk riskOf(ConnectedAccount account) =>
      risks[account.id] ?? const ReconnectRisk();

  AccountsState copyWith({
    ViewStatus? status,
    List<ConnectedAccount>? accounts,
    int? Function()? accountLimit,
    Map<String, ReconnectRisk>? risks,
    AppFailure? Function()? failure,
    AppFailure? Function()? actionFailure,
  }) => AccountsState(
    status: status ?? this.status,
    accounts: accounts == null ? this.accounts : List.unmodifiable(accounts),
    accountLimit: accountLimit != null ? accountLimit() : this.accountLimit,
    risks: risks == null ? this.risks : Map.unmodifiable(risks),
    failure: failure != null ? failure() : this.failure,
    actionFailure: actionFailure != null ? actionFailure() : this.actionFailure,
  );

  @override
  List<Object?> get props => [
    status,
    accounts,
    accountLimit,
    risks,
    failure,
    actionFailure,
  ];
}

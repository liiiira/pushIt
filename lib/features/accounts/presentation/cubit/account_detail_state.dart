part of 'account_detail_cubit.dart';

/// What C4 can do to the account.
enum AccountAction { reconnect, disconnect }

final class AccountDetailState extends Equatable {
  const new({
    this.status = ViewStatus.initial,
    this.account,
    this.risk = const ReconnectRisk(),
    this.isDisconnected = false,
    this.failure,
    this.actionFailure,
    this.failedAction,
  });

  /// `empty` when the account is not (or no longer) connected.
  final ViewStatus status;
  final ConnectedAccount? account;

  /// The scheduled posts that fail unless the account is reconnected.
  final ReconnectRisk risk;
  final bool isDisconnected;

  /// Why loading failed (I3).
  final AppFailure? failure;

  /// Why the last reconnect or disconnect failed; set for one emission.
  final AppFailure? actionFailure;

  /// Which action [actionFailure] belongs to.
  final AccountAction? failedAction;

  AccountDetailState copyWith({
    ViewStatus? status,
    ConnectedAccount? Function()? account,
    ReconnectRisk? risk,
    bool? isDisconnected,
    AppFailure? Function()? failure,
    AppFailure? Function()? actionFailure,
    AccountAction? Function()? failedAction,
  }) => AccountDetailState(
    status: status ?? this.status,
    account: account != null ? account() : this.account,
    risk: risk ?? this.risk,
    isDisconnected: isDisconnected ?? this.isDisconnected,
    failure: failure != null ? failure() : this.failure,
    actionFailure: actionFailure != null ? actionFailure() : this.actionFailure,
    failedAction: failedAction != null ? failedAction() : this.failedAction,
  );

  @override
  List<Object?> get props => [
    status,
    account,
    risk,
    isDisconnected,
    failure,
    actionFailure,
    failedAction,
  ];
}

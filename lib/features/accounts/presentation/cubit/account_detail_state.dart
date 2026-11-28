part of 'account_detail_cubit.dart';

final class AccountDetailState extends Equatable {
  const new({
    this.status = ViewStatus.initial,
    this.account,
    this.risk = const ReconnectRisk(),
    this.isDisconnected = false,
    this.failure,
    this.actionFailure,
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

  AccountDetailState copyWith({
    ViewStatus? status,
    ConnectedAccount? Function()? account,
    ReconnectRisk? risk,
    bool? isDisconnected,
    AppFailure? Function()? failure,
    AppFailure? Function()? actionFailure,
  }) => AccountDetailState(
    status: status ?? this.status,
    account: account != null ? account() : this.account,
    risk: risk ?? this.risk,
    isDisconnected: isDisconnected ?? this.isDisconnected,
    failure: failure != null ? failure() : this.failure,
    actionFailure: actionFailure != null ? actionFailure() : this.actionFailure,
  );

  @override
  List<Object?> get props => [
    status,
    account,
    risk,
    isDisconnected,
    failure,
    actionFailure,
  ];
}

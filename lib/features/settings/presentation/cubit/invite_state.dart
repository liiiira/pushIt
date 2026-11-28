part of 'invite_cubit.dart';

final class InviteState extends Equatable {
  const new({this.status = ViewStatus.initial, this.referral, this.failure});

  final ViewStatus status;
  final Referral? referral;

  /// Why loading failed (I3).
  final AppFailure? failure;

  InviteState copyWith({
    ViewStatus? status,
    Referral? Function()? referral,
    AppFailure? Function()? failure,
  }) => InviteState(
    status: status ?? this.status,
    referral: referral != null ? referral() : this.referral,
    failure: failure != null ? failure() : this.failure,
  );

  @override
  List<Object?> get props => [status, referral, failure];
}

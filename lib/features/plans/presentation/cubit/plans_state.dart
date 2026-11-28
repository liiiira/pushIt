part of 'plans_cubit.dart';

final class PlansState extends Equatable {
  const new({
    this.status = ViewStatus.initial,
    this.plans = const [],
    this.period = BillingPeriod.yearly,
    this.current,
    this.buying,
    this.purchased,
    this.failure,
    this.actionFailure,
  });

  final ViewStatus status;
  final List<Plan> plans;

  /// Yearly first, as on the PDF.
  final BillingPeriod period;

  /// The plan the user is on; `null` until known.
  final PlanTier? current;

  /// The plan being bought.
  final PlanTier? buying;

  /// The plan just bought, for the confirmation.
  final PlanTier? purchased;

  /// Why loading failed (I3).
  final AppFailure? failure;

  /// Why the last purchase failed; set for one emission.
  final AppFailure? actionFailure;

  PlansState copyWith({
    ViewStatus? status,
    List<Plan>? plans,
    BillingPeriod? period,
    PlanTier? Function()? current,
    PlanTier? Function()? buying,
    PlanTier? Function()? purchased,
    AppFailure? Function()? failure,
    AppFailure? Function()? actionFailure,
  }) => PlansState(
    status: status ?? this.status,
    plans: plans == null ? this.plans : List.unmodifiable(plans),
    period: period ?? this.period,
    current: current != null ? current() : this.current,
    buying: buying != null ? buying() : this.buying,
    purchased: purchased != null ? purchased() : this.purchased,
    failure: failure != null ? failure() : this.failure,
    actionFailure: actionFailure != null ? actionFailure() : this.actionFailure,
  );

  @override
  List<Object?> get props => [
    status,
    plans,
    period,
    current,
    buying,
    purchased,
    failure,
    actionFailure,
  ];
}

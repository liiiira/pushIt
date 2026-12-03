import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';

part 'plans_state.dart';

/// H2: the plans, monthly or yearly, and the purchase of one (fake).
class PlansCubit extends Cubit<PlansState> {
  new({required this._subscription}) : super(const PlansState());

  final SubscriptionRepository _subscription;
  StreamSubscription<Subscription>? _current;

  void started() {
    _current = _subscription.watchSubscription().listen(
      (subscription) =>
          emit(state.copyWith(current: () => subscription.plan.tier)),
      onError: (Object _) {},
    );
    unawaited(_load());
  }

  /// I3: loads the plans again.
  Future<void> reloadTapped() => _load();

  void periodChanged(BillingPeriod period) =>
      emit(state.copyWith(period: period));

  /// Buys [tier] for the chosen period; the subscription stream then
  /// marks it as the current plan.
  Future<void> chooseTapped(PlanTier tier) async {
    if (state.buying != null) return;
    emit(state.copyWith(buying: () => tier, purchased: () => null));
    try {
      await _subscription.purchase(tier, state.period);
      if (isClosed) return;
      emit(state.copyWith(buying: () => null, purchased: () => tier));
    } on Object catch (error) {
      final failure = AppFailure.from(error);
      if (isClosed) return;
      // Closing Google Play's purchase sheet is not a failure.
      if (failure is CanceledFailure) {
        emit(state.copyWith(buying: () => null));
        return;
      }
      emit(state.copyWith(buying: () => null, actionFailure: () => failure));
      emit(state.copyWith(actionFailure: () => null));
    }
  }

  Future<void> _load() async {
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    try {
      final plans = await _subscription.plans();
      if (isClosed) return;
      emit(state.copyWith(status: ViewStatus.ready, plans: plans));
    } on Object catch (error) {
      final failure = AppFailure.from(error);
      if (isClosed) return;
      emit(state.copyWith(status: ViewStatus.failure, failure: () => failure));
    }
  }

  @override
  Future<void> close() async {
    await _current?.cancel();
    await super.close();
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/plans/presentation/cubit/plans_cubit.dart';

import '../../../../helpers/helpers.dart';

class _MockSubscription extends Mock implements SubscriptionRepository;

void main() {
  setUpAll(() {
    registerFallbackValue(PlanTier.pro);
    registerFallbackValue(BillingPeriod.yearly);
  });

  Future<PlansCubit> started({
    Scenario scenario = Scenario.freeLimit,
    SubscriptionRepository? subscription,
  }) async {
    final cubit = PlansCubit(
      subscription:
          subscription ?? testDependencies(scenario: scenario).subscription,
    )..started();
    addTearDown(cubit.close);
    await pumpEventQueue();
    return cubit;
  }

  test('lists the plans, yearly first, and the current one (H2)', () async {
    final cubit = await started();

    expect(cubit.state.status, ViewStatus.ready);
    expect(cubit.state.plans.map((p) => p.tier), PlanTier.values);
    expect(cubit.state.period, BillingPeriod.yearly);
    expect(cubit.state.current, PlanTier.free);
  });

  test('switches between monthly and yearly', () async {
    final cubit = await started();

    cubit.periodChanged(BillingPeriod.monthly);

    expect(cubit.state.period, BillingPeriod.monthly);
  });

  test('buys a plan in the chosen period', () async {
    final cubit = await started();

    await cubit.chooseTapped(PlanTier.pro);
    await pumpEventQueue();

    expect(cubit.state.current, PlanTier.pro);
    expect(cubit.state.purchased, PlanTier.pro);
    expect(cubit.state.buying, isNull);
  });

  test('keeps a failed purchase for one emission', () async {
    final subscription = _MockSubscription();
    when(subscription.plans).thenAnswer((_) async => allPlans);
    when(subscription.watchSubscription)
        .thenAnswer((_) => Stream.value(const Subscription(plan: freePlan)));
    when(() => subscription.purchase(any(), any()))
        .thenThrow(const NetworkFailure());
    final cubit = await started(subscription: subscription);
    final seen = <AppFailure?>[];
    final listener = cubit.stream.listen((s) => seen.add(s.actionFailure));
    addTearDown(listener.cancel);

    await cubit.chooseTapped(PlanTier.studio);
    await pumpEventQueue();

    expect(seen, contains(const NetworkFailure()));
    expect(cubit.state.current, PlanTier.free);
  });

  test('closing the purchase sheet shows nothing', () async {
    final subscription = _MockSubscription();
    when(subscription.plans).thenAnswer((_) async => allPlans);
    when(subscription.watchSubscription)
        .thenAnswer((_) => Stream.value(const Subscription(plan: freePlan)));
    when(() => subscription.purchase(any(), any()))
        .thenThrow(const CanceledFailure());
    final cubit = await started(subscription: subscription);
    final seen = <AppFailure?>[];
    final listener = cubit.stream.listen((s) => seen.add(s.actionFailure));
    addTearDown(listener.cancel);

    await cubit.chooseTapped(PlanTier.pro);
    await pumpEventQueue();

    expect(seen, everyElement(isNull));
    expect(cubit.state.buying, isNull);
    expect(cubit.state.purchased, isNull);
  });

  test('frees the buttons after an unexpected error too', () async {
    final subscription = _MockSubscription();
    when(subscription.plans).thenAnswer((_) async => allPlans);
    when(subscription.watchSubscription)
        .thenAnswer((_) => Stream.value(const Subscription(plan: freePlan)));
    when(() => subscription.purchase(any(), any())).thenThrow(StateError('x'));
    final cubit = await started(subscription: subscription);
    final seen = <AppFailure?>[];
    final listener = cubit.stream.listen((s) => seen.add(s.actionFailure));
    addTearDown(listener.cancel);

    await cubit.chooseTapped(PlanTier.studio);
    await pumpEventQueue();

    expect(cubit.state.buying, isNull);
    expect(seen, contains(isA<UnknownFailure>()));
  });

  test('shows the failure when plans cannot load, then retries', () async {
    final subscription = _MockSubscription();
    when(subscription.plans).thenThrow(const NetworkFailure());
    when(subscription.watchSubscription)
        .thenAnswer((_) => Stream.value(const Subscription(plan: freePlan)));
    final cubit = await started(subscription: subscription);
    expect(cubit.state.status, ViewStatus.failure);

    when(subscription.plans).thenAnswer((_) async => allPlans);
    await cubit.reloadTapped();

    expect(cubit.state.status, ViewStatus.ready);
  });
}

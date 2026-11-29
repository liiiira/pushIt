import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/settings/presentation/cubit/settings_cubit.dart';

import '../../../../helpers/helpers.dart';

class _MockAuth extends Mock implements AuthRepository;

void main() {
  Future<SettingsCubit> started({
    Scenario scenario = Scenario.populated,
    AuthRepository? auth,
  }) async {
    final dependencies = testDependencies(scenario: scenario);
    final authRepository = auth ?? dependencies.auth;
    if (auth == null) await authRepository.signInWithGoogle();
    final cubit = SettingsCubit(
      auth: authRepository,
      subscription: dependencies.subscription,
    )..started();
    addTearDown(cubit.close);
    await pumpEventQueue();
    return cubit;
  }

  test('survives an error on the user stream, with no user', () async {
    final auth = _MockAuth();
    when(auth.watchUser)
        .thenAnswer((_) => Stream.error(const NetworkFailure()));

    final cubit = await started(auth: auth);

    expect(cubit.state.user, isNull);
  });

  test('shows the user, the plan and its usage (H1)', () async {
    final cubit = await started(scenario: Scenario.freeLimit);

    expect(cubit.state.user?.name, 'Lyes B.');
    expect(cubit.state.plan, freePlan);
    expect(cubit.state.usage?.videosUsed, 10);
    expect(cubit.state.usage?.accountLimit, 3);
  });

  test('signs out', () async {
    final cubit = await started();

    await cubit.signOutTapped();
    await pumpEventQueue();

    expect(cubit.state.user, isNull);
  });

  test('deletes the account (H7)', () async {
    final cubit = await started();

    await cubit.deleteAccountTapped();
    await pumpEventQueue();

    expect(cubit.state.user, isNull);
  });

  test('keeps a failed action for one emission', () async {
    final auth = _MockAuth();
    when(auth.watchUser).thenAnswer((_) => const Stream.empty());
    when(auth.deleteAccount).thenThrow(const NetworkFailure());
    final cubit = await started(auth: auth);
    final seen = <AppFailure?>[];
    final subscription = cubit.stream.listen((s) => seen.add(s.actionFailure));
    addTearDown(subscription.cancel);

    await cubit.deleteAccountTapped();
    await pumpEventQueue();

    expect(seen, [const NetworkFailure(), null]);
  });
}

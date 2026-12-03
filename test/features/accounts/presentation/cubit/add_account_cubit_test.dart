import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/presentation/cubit/add_account_cubit.dart';

import '../../../../helpers/helpers.dart';

class _MockAccounts extends Mock implements AccountsRepository;

void main() {
  setUpAll(() {
    registerFallbackValue(PlatformId.youtube);
    registerFallbackValue(AccountMode.automatic);
  });

  AddAccountCubit build({
    Scenario scenario = Scenario.populated,
    AccountsRepository? accounts,
  }) {
    final dependencies = testDependencies(scenario: scenario);
    return AddAccountCubit(
      accounts: accounts ?? dependencies.accounts,
      subscription: dependencies.subscription,
    );
  }

  test('X is open on Pro, and locked on Free (C2, C6)', () async {
    final pro = build()..started();
    final free = build(scenario: Scenario.freeLimit)..started();
    addTearDown(pro.close);
    addTearDown(free.close);
    await pumpEventQueue();

    expect(pro.state.isLocked(PlatformId.x), isFalse);
    expect(free.state.isLocked(PlatformId.x), isTrue);
    expect(free.state.isLocked(PlatformId.youtube), isFalse);
    expect(free.state.plan, freePlan);
  });

  test('connects in the chosen mode, then is done', () async {
    final cubit = build(scenario: Scenario.firstUse)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    final connecting = cubit.connectTapped(
      PlatformId.instagram,
      AccountMode.assisted,
    );
    expect(cubit.state.connecting, PlatformId.instagram);
    await connecting;

    expect(cubit.state.connecting, isNull);
    expect(cubit.state.isDone, isTrue);
  });

  test('keeps the limit failure to offer the plans', () async {
    final cubit = build(scenario: Scenario.freeLimit)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    await cubit.connectTapped(PlatformId.threads, AccountMode.automatic);

    expect(cubit.state.failure, const LimitReachedFailure());
    expect(cubit.state.isDone, isFalse);
  });

  test('ignores taps while connecting', () async {
    final accounts = _MockAccounts();
    final pending = Completer<ConnectedAccount>();
    when(() => accounts.connect(any(), any()))
        .thenAnswer((_) => pending.future);
    final cubit = build(accounts: accounts)..started();
    addTearDown(cubit.close);

    unawaited(cubit.connectTapped(PlatformId.youtube, AccountMode.automatic));
    await cubit.connectTapped(PlatformId.bluesky, AccountMode.automatic);

    verify(() => accounts.connect(any(), any())).called(1);
    pending.completeError(const NetworkFailure());
  });

  test('closing the sign-in shows nothing and stays on C2', () async {
    final accounts = _MockAccounts();
    when(() => accounts.connect(any(), any()))
        .thenThrow(const CanceledFailure());
    final cubit = build(accounts: accounts)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    await cubit.connectTapped(PlatformId.youtube, AccountMode.automatic);

    expect(cubit.state.failure, isNull);
    expect(cubit.state.connecting, isNull);
    expect(cubit.state.isDone, isFalse);
  });
}

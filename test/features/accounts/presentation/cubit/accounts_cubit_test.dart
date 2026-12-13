import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/accounts.dart';
import 'package:pushit/features/accounts/presentation/cubit/accounts_cubit.dart';

import '../../../../helpers/helpers.dart';

class _MockAccounts extends Mock implements AccountsRepository;

void main() {
  AccountsCubit build({
    Scenario scenario = Scenario.populated,
    AccountsRepository? accounts,
  }) {
    final dependencies = testDependencies(scenario: scenario);
    return AccountsCubit(
      accounts: accounts ?? dependencies.accounts,
      posts: dependencies.posts,
      subscription: dependencies.subscription,
      clock: FixedClock(testNow),
    );
  }

  test('lists the accounts against the plan limit (C1)', () async {
    final cubit = build()..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    expect(cubit.state.status, ViewStatus.ready);
    expect(cubit.state.accounts, hasLength(4));
    expect(cubit.state.accountLimit, proPlan.accountLimit);
    final tiktok = cubit.state.accounts.firstWhere(
      (account) => account.platform == PlatformId.tiktok,
    );
    expect(
      cubit.state.riskOf(tiktok),
      ReconnectRisk(postCount: 1, firstPostAt: DateTime(2026, 11, 12, 19)),
    );
  });

  test('is empty without accounts', () async {
    final cubit = build(scenario: Scenario.firstUse)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    expect(cubit.state.status, ViewStatus.empty);
  });

  test('shows the failure, then loads again', () async {
    final cubit = build(scenario: Scenario.error)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();
    expect(cubit.state.status, ViewStatus.failure);

    cubit.reloadTapped();
    expect(cubit.state.status, ViewStatus.loading);
    await pumpEventQueue();
    expect(cubit.state.status, ViewStatus.failure);
  });

  test('recovers by itself once the accounts arrive after a failure', () async {
    final stream = StreamController<List<ConnectedAccount>>.broadcast();
    addTearDown(stream.close);
    final accounts = _MockAccounts();
    when(accounts.watchAccounts).thenAnswer((_) => stream.stream);
    final cubit = build(accounts: accounts)..started();
    addTearDown(cubit.close);
    stream.addError(const NetworkFailure());
    await pumpEventQueue();
    expect(cubit.state.status, ViewStatus.failure);

    // A refresh (the app resumed, the connection came back) brings them.
    stream.add(await testDependencies().accounts.watchAccounts().first);
    await pumpEventQueue();

    expect(cubit.state.status, ViewStatus.ready);
    expect(cubit.state.failure, isNull);
  });

  test('reconnects; the account then reads as connected', () async {
    final cubit = build()..started();
    addTearDown(cubit.close);
    await pumpEventQueue();
    final tiktok = cubit.state.accounts.firstWhere(
      (account) => account.platform == PlatformId.tiktok,
    );

    await cubit.reconnectTapped(tiktok);
    await pumpEventQueue();

    expect(
      cubit.state.accounts
          .firstWhere((account) => account.platform == PlatformId.tiktok)
          .health,
      AccountHealth.connected,
    );
  });

  test('keeps a failed reconnect for one emission', () async {
    final accounts = _MockAccounts();
    final dependencies = testDependencies();
    when(accounts.watchAccounts)
        .thenAnswer((_) => dependencies.accounts.watchAccounts());
    when(() => accounts.reconnect(any())).thenThrow(const NetworkFailure());
    final cubit = build(accounts: accounts)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();
    final seen = <AppFailure?>[];
    final subscription = cubit.stream.listen((s) => seen.add(s.actionFailure));
    addTearDown(subscription.cancel);

    await cubit.reconnectTapped(cubit.state.accounts.first);
    await pumpEventQueue();

    expect(seen, [const NetworkFailure(), null]);
  });

  test('closing the sign-in is no failure', () async {
    final accounts = _MockAccounts();
    final dependencies = testDependencies();
    when(accounts.watchAccounts)
        .thenAnswer((_) => dependencies.accounts.watchAccounts());
    when(() => accounts.reconnect(any())).thenThrow(const CanceledFailure());
    final cubit = build(accounts: accounts)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();
    final seen = <AppFailure?>[];
    final subscription = cubit.stream.listen((s) => seen.add(s.actionFailure));
    addTearDown(subscription.cancel);

    await cubit.reconnectTapped(cubit.state.accounts.first);
    await pumpEventQueue();

    expect(seen.nonNulls, isEmpty);
  });
}

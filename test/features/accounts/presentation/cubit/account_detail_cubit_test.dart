import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/accounts.dart';
import 'package:pushit/features/accounts/presentation/cubit/account_detail_cubit.dart';

import '../../../../helpers/helpers.dart';

class _MockAccounts extends Mock implements AccountsRepository;

void main() {
  AccountDetailCubit build(
    String accountId, {
    Scenario scenario = Scenario.populated,
    AccountsRepository? accounts,
  }) {
    final dependencies = testDependencies(scenario: scenario);
    return AccountDetailCubit(
      accountId: accountId,
      accounts: accounts ?? dependencies.accounts,
      posts: dependencies.posts,
      clock: FixedClock(testNow),
    );
  }

  test('shows the account and what it puts at risk (C4)', () async {
    final cubit = build('acc-tiktok')..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    expect(cubit.state.status, ViewStatus.ready);
    expect(cubit.state.account?.platform, PlatformId.tiktok);
    expect(
      cubit.state.risk,
      ReconnectRisk(postCount: 1, firstPostAt: DateTime(2026, 11, 12, 19)),
    );
  });

  test('says when the account is gone', () async {
    final cubit = build('nope')..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    expect(cubit.state.status, ViewStatus.empty);
  });

  test('shows the failure, then loads again', () async {
    final cubit = build('acc-youtube', scenario: Scenario.error)..started();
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
    final cubit = build('acc-youtube', accounts: accounts)..started();
    addTearDown(cubit.close);
    stream.addError(const NetworkFailure());
    await pumpEventQueue();
    expect(cubit.state.status, ViewStatus.failure);

    // A refresh (the app resumed, the connection came back) brings them.
    stream.add(await testDependencies().accounts.watchAccounts().first);
    await pumpEventQueue();

    expect(cubit.state.status, ViewStatus.ready);
    expect(cubit.state.failure, isNull);
    expect(cubit.state.account?.platform, PlatformId.youtube);
  });

  test('reconnects', () async {
    final cubit = build('acc-tiktok')..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    await cubit.reconnectTapped();
    await pumpEventQueue();

    expect(cubit.state.account?.health, AccountHealth.connected);
  });

  test('disconnects, then is done', () async {
    final cubit = build('acc-youtube')..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    final seen = <ViewStatus>[];
    final subscription = cubit.stream.listen((s) => seen.add(s.status));
    addTearDown(subscription.cancel);

    await cubit.disconnectTapped();
    await pumpEventQueue();

    expect(cubit.state.isDisconnected, isTrue);
    // The account leaves the stream first; "account gone" must not flash.
    expect(seen, isNot(contains(ViewStatus.empty)));
  });

  test('keeps a failed action for one emission', () async {
    final accounts = _MockAccounts();
    final dependencies = testDependencies();
    when(accounts.watchAccounts)
        .thenAnswer((_) => dependencies.accounts.watchAccounts());
    when(() => accounts.disconnect(any())).thenThrow(const NetworkFailure());
    final cubit = build('acc-youtube', accounts: accounts)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();
    final seen = <AppFailure?>[];
    final subscription = cubit.stream.listen((s) => seen.add(s.actionFailure));
    addTearDown(subscription.cancel);

    await cubit.disconnectTapped();
    await pumpEventQueue();

    expect(seen, [const NetworkFailure(), null]);
    expect(cubit.state.isDisconnected, isFalse);
  });

  test('closing the sign-in is no failure', () async {
    final accounts = _MockAccounts();
    final dependencies = testDependencies();
    when(accounts.watchAccounts)
        .thenAnswer((_) => dependencies.accounts.watchAccounts());
    when(() => accounts.reconnect(any())).thenThrow(const CanceledFailure());
    final cubit = build('acc-tiktok', accounts: accounts)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();
    final seen = <AppFailure?>[];
    final subscription = cubit.stream.listen((s) => seen.add(s.actionFailure));
    addTearDown(subscription.cancel);

    await cubit.reconnectTapped();
    await pumpEventQueue();

    expect(seen.nonNulls, isEmpty);
  });
}

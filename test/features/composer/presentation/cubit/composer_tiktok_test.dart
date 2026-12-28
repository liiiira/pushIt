import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/presentation/cubit/composer_cubit.dart';

import '../../../../helpers/helpers.dart';

class _MockMedia extends Mock implements MediaRepository;

class _MockPosts extends Mock implements PostsRepository;

class _MockAccounts extends Mock implements AccountsRepository;

class _MockSubscription extends Mock implements SubscriptionRepository;

ConnectedAccount _tiktok({AccountMode mode = AccountMode.automatic}) =>
    ConnectedAccount(
      id: 'acc-tiktok',
      platform: PlatformId.tiktok,
      handle: '@lyes.makes',
      label: 'Lyes makes',
      accountType: 'creator',
      mode: mode,
      health: AccountHealth.connected,
    );

const _creator = TikTokCreator(
  username: 'lyes.makes',
  nickname: 'Lyes makes',
  privacyOptions: [TikTokPrivacy.onlyMe],
  maxDuration: Duration(minutes: 10),
  commentsOff: true,
);

void main() {
  late _MockAccounts accounts; // fresh for each test
  late List<ConnectedAccount> connected; // set by each test
  late StreamController<List<ConnectedAccount>> changes; // fresh for each test

  setUp(() {
    accounts = _MockAccounts();
    connected = [_tiktok()];
    changes = StreamController();
    addTearDown(changes.close);
    when(() => accounts.watchAccounts()).thenAnswer((_) async* {
      yield connected;
      yield* changes.stream;
    });
    when(() => accounts.tiktokCreator('acc-tiktok'))
        .thenAnswer((_) async => _creator);
  });

  ComposerCubit build() {
    final subscription = _MockSubscription();
    when(subscription.watchSubscription)
        .thenAnswer((_) => Stream.value(const Subscription(plan: proPlan)));
    when(subscription.watchUsage).thenAnswer((_) => const Stream.empty());
    return ComposerCubit(
      media: _MockMedia(),
      connectivity: const AlwaysOnline(),
      posts: _MockPosts(),
      accounts: accounts,
      subscription: subscription,
    )..started();
  }

  blocTest<ComposerCubit, ComposerState>(
    'D7 reads what the TikTok account may post',
    build: build,
    act: (cubit) async {
      await pumpEventQueue();
      await cubit.tiktokOptionsOpened();
    },
    verify: (cubit) {
      expect(cubit.state.tiktokCreator, _creator);
      expect(cubit.state.tiktokCreatorStatus, ViewStatus.ready);
    },
  );

  blocTest<ComposerCubit, ComposerState>(
    'a choice the account no longer allows is undone',
    build: build,
    act: (cubit) async {
      await pumpEventQueue();
      cubit.tiktokChanged(
        const TikTokSettings(
          privacy: TikTokPrivacy.everyone,
          allowComments: true,
          allowDuet: true,
        ),
      );
      await cubit.tiktokOptionsOpened();
    },
    verify: (cubit) =>
        expect(cubit.state.draft.tiktok, const TikTokSettings(allowDuet: true)),
  );

  blocTest<ComposerCubit, ComposerState>(
    'branded content is undone where only Only me is offered',
    build: build,
    act: (cubit) async {
      await pumpEventQueue();
      cubit.tiktokChanged(
        const TikTokSettings(
          isCommercial: true,
          yourBrand: true,
          brandedContent: true,
        ),
      );
      await cubit.tiktokOptionsOpened();
    },
    verify: (cubit) => expect(
      cubit.state.draft.tiktok,
      const TikTokSettings(isCommercial: true, yourBrand: true),
    ),
  );

  blocTest<ComposerCubit, ComposerState>(
    'a failure to read them can be retried',
    setUp: () =>
        when(() => accounts.tiktokCreator('acc-tiktok'))
            .thenThrow(const NetworkFailure()),
    build: build,
    act: (cubit) async {
      await pumpEventQueue();
      await cubit.tiktokOptionsOpened();
    },
    verify: (cubit) {
      expect(cubit.state.tiktokCreator, isNull);
      expect(cubit.state.tiktokCreatorStatus, ViewStatus.failure);
    },
  );

  blocTest<ComposerCubit, ComposerState>(
    'an account made assisted since has nothing left to wait for',
    setUp: () =>
        when(() => accounts.tiktokCreator('acc-tiktok'))
            .thenThrow(const NetworkFailure()),
    build: build,
    act: (cubit) async {
      await pumpEventQueue();
      await cubit.tiktokOptionsOpened();
      changes.add([_tiktok(mode: AccountMode.assisted)]);
      await pumpEventQueue();
      await cubit.tiktokOptionsOpened();
    },
    verify: (cubit) =>
        expect(cubit.state.tiktokCreatorStatus, ViewStatus.initial),
  );

  for (final (name, account) in [
    ('an assisted TikTok account', _tiktok(mode: AccountMode.assisted)),
    ('no TikTok account', null),
  ]) {
    blocTest<ComposerCubit, ComposerState>(
      'with $name, there is nothing to read',
      setUp: () => connected = [?account],
      build: build,
      act: (cubit) async {
        await pumpEventQueue();
        await cubit.tiktokOptionsOpened();
      },
      verify: (cubit) {
        expect(cubit.state.tiktokCreatorStatus, ViewStatus.initial);
        verifyNever(() => accounts.tiktokCreator(any()));
      },
    );
  }
}

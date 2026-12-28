import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/app_repositories.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/presentation/pages/account_detail_page.dart';

import '../../../../helpers/helpers.dart';

class _MockAccounts extends Mock implements AccountsRepository;

Future<MockGoRouter> _pump(
  WidgetTester tester,
  String accountId, {
  Dependencies? dependencies,
  TestLayout? layout,
}) async {
  final router = MockGoRouter();
  when(router.canPop).thenReturn(true);
  await tester.pumpApp(
    AccountDetailPage(accountId: accountId),
    layout: layout,
    router: router,
    repositories: repositoryProvidersOf(dependencies ?? testDependencies()),
  );
  await tester.pump();
  return router;
}

void _expectRows(Map<String, String> rows) {
  for (final MapEntry(key: label, :value) in rows.entries) {
    expect(find.text(label), findsOneWidget, reason: label);
    expect(find.text(value), findsWidgets, reason: value);
  }
}

void main() {
  testAcrossLayouts('C4: an assisted account', (tester, layout) async {
    await _pump(tester, 'acc-instagram', layout: layout);

    expect(find.text('Instagram'), findsOneWidget);
    expect(find.text('@lyes.makes'), findsOneWidget);
    expect(find.text('Creator account'), findsOneWidget);
    _expectRows({
      'Mode': 'Assisted',
      'Health': 'Connected',
      'Sign-in expires': 'No sign-in',
      'Delete from pushIt': 'Assisted',
      'Statistics': 'Not available yet',
    });
    expect(find.textContaining('TikTok reviews pushIt'), findsNothing);
    expect(find.text('Reconnect'), findsOneWidget);
    expect(find.text('Disconnect'), findsOneWidget);
  });

  testWidgets('C4: an automatic account', (tester) async {
    await _pump(tester, 'acc-youtube');

    expect(find.text('Lyes makes'), findsOneWidget);
    expect(find.text('Channel'), findsOneWidget);
    _expectRows({
      'Mode': 'Automatic',
      'Sign-in expires': 'in 120 days',
      'Delete from pushIt': 'Automatic',
      'Statistics': 'Available',
    });
    expect(find.textContaining('TikTok reviews pushIt'), findsNothing);
  });

  testWidgets('C4: a signed-out account reconnects through C5', (tester) async {
    await _pump(tester, 'acc-tiktok');
    _expectRows({'Health': 'Session expired', 'Sign-in expires': 'Expired'});

    await tester.tap(find.text('Reconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Reconnect TikTok'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Reconnect'));
    await tester.pumpAndSettle();

    _expectRows({'Health': 'Connected', 'Sign-in expires': 'in 60 days'});
  });

  testWidgets('disconnects after asking, then leaves', (tester) async {
    final router = await _pump(tester, 'acc-youtube');

    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Disconnect YouTube?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await tester.pumpAndSettle();

    verify(router.pop).called(1);
  });

  testWidgets('C4: TikTok posts privately, deletes assisted, no numbers', (
    tester,
  ) async {
    const tiktok = ConnectedAccount(
      id: 'acc-tt',
      platform: PlatformId.tiktok,
      handle: '@lyes.makes',
      label: 'Lyes makes',
      accountType: 'creator',
      mode: AccountMode.automatic,
      health: AccountHealth.connected,
    );
    final accounts = _MockAccounts();
    when(accounts.watchAccounts)
        .thenAnswer((_) => Stream.value(const [tiktok]));
    final router = MockGoRouter();
    when(router.canPop).thenReturn(true);
    await tester.pumpApp(
      const AccountDetailPage(accountId: 'acc-tt'),
      router: router,
      repositories: [
        ...repositoryProvidersOf(testDependencies()),
        RepositoryProvider<AccountsRepository>.value(value: accounts),
      ],
    );
    await tester.pump();

    _expectRows({
      'Mode': 'Automatic',
      'Delete from pushIt': 'Assisted',
      'Statistics': 'Not offered by TikTok',
    });
    expect(
      find.text(
        'Until TikTok reviews pushIt, only you see what pushIt posts here, '
        'and this account must be private on TikTok.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('an account without a name goes by its platform (M1)', (
    tester,
  ) async {
    const unnamed = ConnectedAccount(
      id: 'acc-ig',
      platform: PlatformId.instagram,
      handle: '',
      label: '',
      accountType: 'personal',
      mode: AccountMode.assisted,
      health: AccountHealth.connected,
    );
    final accounts = _MockAccounts();
    when(accounts.watchAccounts)
        .thenAnswer((_) => Stream.value(const [unnamed]));
    final router = MockGoRouter();
    when(router.canPop).thenReturn(true);
    await tester.pumpApp(
      const AccountDetailPage(accountId: 'acc-ig'),
      router: router,
      repositories: [
        ...repositoryProvidersOf(testDependencies()),
        RepositoryProvider<AccountsRepository>.value(value: accounts),
      ],
    );
    await tester.pump();

    expect(find.text('Instagram'), findsWidgets);
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('pushIt stops posting to Instagram.'),
      findsOneWidget,
    );
  });

  group('says which action failed', () {
    Future<void> pumpFailing(WidgetTester tester) async {
      final dependencies = testDependencies();
      final accounts = _MockAccounts();
      when(accounts.watchAccounts)
          .thenAnswer((_) => dependencies.accounts.watchAccounts());
      when(() => accounts.reconnect(any())).thenThrow(const NetworkFailure());
      when(() => accounts.disconnect(any())).thenThrow(const NetworkFailure());
      final router = MockGoRouter();
      when(router.canPop).thenReturn(true);
      await tester.pumpApp(
        const AccountDetailPage(accountId: 'acc-youtube'),
        router: router,
        repositories: [
          ...repositoryProvidersOf(dependencies),
          RepositoryProvider<AccountsRepository>.value(value: accounts),
        ],
      );
      await tester.pump();
    }

    testWidgets('reconnect', (tester) async {
      await pumpFailing(tester);

      await tester.tap(find.text('Reconnect'));
      await tester.pumpAndSettle();

      expect(find.text('Could not reconnect. Please try again.'), findsOne);
      expect(
        find.text('Could not disconnect. Please try again.'),
        findsNothing,
      );
    });

    testWidgets('disconnect', (tester) async {
      await pumpFailing(tester);

      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
      await tester.pumpAndSettle();

      expect(find.text('Could not disconnect. Please try again.'), findsOne);
    });
  });

  testWidgets('keeps the account when the user changes their mind', (
    tester,
  ) async {
    final router = await _pump(tester, 'acc-youtube');

    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();

    verifyNever(router.pop);
    expect(find.text('Lyes makes'), findsOneWidget);
  });

  testAcrossLayouts('C4: an account that is gone', (tester, layout) async {
    await _pump(tester, 'nope', layout: layout);

    expect(find.text('This account is no longer connected.'), findsOneWidget);
  });

  testAcrossLayouts('I3: the error state', (tester, layout) async {
    await _pump(
      tester,
      'acc-youtube',
      dependencies: testDependencies(scenario: Scenario.error),
      layout: layout,
    );

    expect(find.byType(ErrorStateView), findsOneWidget);
  });
}

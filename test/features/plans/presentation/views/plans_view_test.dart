import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/design_system/widgets/secondary_button.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/plans/presentation/pages/plans_page.dart';

import '../../../../helpers/helpers.dart';

Future<void> _pump(
  WidgetTester tester, {
  Scenario scenario = Scenario.freeLimit,
  TestLayout? layout,
}) async {
  await tester.pumpApp(
    const PlansPage(),
    layout: layout,
    repositories: [
      RepositoryProvider<SubscriptionRepository>.value(
        value: testDependencies(scenario: scenario).subscription,
      ),
    ],
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _expectAll(WidgetTester tester, List<String> texts) async {
  for (final text in texts) {
    await tester.scrollUntilVisible(find.text(text), 100);
    expect(find.text(text), findsOneWidget, reason: text);
  }
}

void main() {
  testAcrossLayouts('H2: three plans, yearly, from Free', (
    tester,
    layout,
  ) async {
    await _pump(tester, layout: layout);

    expect(find.text('Plans'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('Yearly'), findsOneWidget);
    await _expectAll(tester, [
      'Free',
      r'$0',
      '3 connected accounts',
      '10 scheduled videos a month',
      'Your current plan',
      'Pro',
      r'$48',
      'Unlimited scheduled posts',
      'Up to 10 accounts',
      'Post statistics',
      'Publishing to X',
      'Studio',
      r'$120',
      'Up to 30 accounts',
      'Several brands',
      'Paid through Google Play. Cancel any time in Google Play.',
    ]);
    expect(find.widgetWithText(PrimaryButton, 'Choose Pro'), findsOneWidget);
    expect(
      find.widgetWithText(SecondaryButton, 'Choose Studio'),
      findsOneWidget,
    );
    expect(find.text('a year'), findsNWidgets(2));
  });

  testWidgets('shows monthly prices', (tester) async {
    await _pump(tester);

    await tester.tap(find.text('Monthly'));
    await tester.pump();

    await _expectAll(tester, [r'$6', r'$15']);
    expect(find.text('a month'), findsNWidgets(2));
  });

  testWidgets('buys Pro, which becomes the current plan', (tester) async {
    await _pump(tester);

    await tester.scrollUntilVisible(find.text('Choose Pro'), 100);
    await tester.tap(find.text('Choose Pro'));
    await tester.pump();
    await tester.pump();

    expect(find.text('You are on Pro now.'), findsOneWidget);
    expect(find.text('Choose Pro'), findsNothing);
    await tester.scrollUntilVisible(find.text('Choose Studio'), 100);
    expect(find.widgetWithText(PrimaryButton, 'Choose Studio'), findsOneWidget);
  });

  testWidgets('on Pro, offers only Studio', (tester) async {
    await _pump(tester, scenario: Scenario.populated);

    expect(find.text('Choose Pro'), findsNothing);
    expect(find.text('Choose Free'), findsNothing);
    await tester.scrollUntilVisible(find.text('Choose Studio'), 100);
    expect(find.text('Choose Studio'), findsOneWidget);
  });
}

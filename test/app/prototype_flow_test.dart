// Phase 3 QA: the prototype flow A1 → B1 on the production wiring
// (AppRoot: the real AppAccessNotifier, preferences and fakes), from a
// fresh install through every auth screen to home.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app_root.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/data/fake/scenario.dart';

import '../helpers/helpers.dart';

/// The text field under the label [label].
Finder _field(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
  matching: find.byType(TextField),
);

Finder _button(String label) => find.widgetWithText(PrimaryButton, label);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('A1 → A2–A4 → A5 → A8 → A6 → A7 → A5 → B1', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final preferences = InMemoryAppPreferences();

    await tester.pumpWidget(
      AppRoot(
        preferences: preferences,
        clock: FixedClock(testNow),
        initialScenario: Scenario.populated,
      ),
    );

    // A1, while the sign-in state loads.
    expect(find.text('Schedule once, post everywhere.'), findsOneWidget);
    await tester.pumpAndSettle();

    // A2 → A3 → A4, then the CTA ends onboarding for good.
    expect(find.text('Skip'), findsOneWidget);
    await _tap(tester, find.text('Next'));
    await _tap(tester, find.text('Next'));
    await _tap(tester, find.text('Connect an account'));
    expect(preferences.isOnboarded, isTrue);

    // A5 → A8: a reset link, then back to sign in.
    expect(find.text('Welcome back.'), findsOneWidget);
    await _tap(tester, find.text('Forgot password?'));
    expect(find.text('Reset password'), findsWidgets);
    await tester.enterText(_field('Email'), 'lyes@example.com');
    await _tap(tester, _button('Send reset link'));
    expect(
      find.text(
        'We sent a link to lyes@example.com. '
        'Open it to choose a new password.',
      ),
      findsOneWidget,
    );
    await _tap(tester, find.text('Back to sign in'));

    // A5 → A6 → A7: the new account waits on its email.
    expect(find.text('Welcome back.'), findsOneWidget);
    await _tap(tester, find.text('New here? Create an account'));
    await tester.enterText(_field('Name'), 'Lyes B.');
    await tester.enterText(_field('Email'), 'lyes@example.com');
    await tester.enterText(_field('Password'), 'longenough');
    await _tap(tester, find.text('I agree to the terms and privacy policy'));
    await _tap(tester, _button('Create account'));
    expect(find.text('Check your email'), findsOneWidget);

    // A7's back arrow signs out, back to A5; signing in leads to B1.
    await _tap(tester, find.byTooltip('Back'));
    expect(find.text('Welcome back.'), findsOneWidget);
    await tester.enterText(_field('Email'), 'lyes@example.com');
    await tester.enterText(_field('Password'), 'longenough');
    await _tap(tester, _button('Sign in'));

    expect(find.text('Studio tour, part 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

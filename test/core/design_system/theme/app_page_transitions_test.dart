import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_page_transitions.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_durations.dart';

void main() {
  test('every platform uses the app transition, in both themes', () {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      for (final platform in TargetPlatform.values) {
        expect(
          theme.pageTransitionsTheme.builders[platform],
          isA<AppPageTransitionsBuilder>(),
          reason: '$platform',
        );
      }
    }
  });

  /// Page A with a button that opens page B, in the app theme.
  Future<void> pumpPages(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const Scaffold(body: Center(child: Text('B'))),
                  ),
                ),
                child: const Text('A'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double leftOf(WidgetTester tester, String page) =>
      tester.getCenter(find.text(page)).dx - 200;

  testWidgets('a new page slides in over the last, which drifts back', (
    tester,
  ) async {
    await pumpPages(tester);

    await tester.tap(find.text('A'));
    // The new page's first frame is offstage, for the heroes to measure.
    await tester.pump();
    await tester.pump();
    expect(leftOf(tester, 'B'), 400);

    await tester.pump(AppDurations.slow ~/ 2);
    expect(leftOf(tester, 'B'), inExclusiveRange(0, 400));
    expect(leftOf(tester, 'A'), inExclusiveRange(-120, 0));

    await tester.pump(AppDurations.slow ~/ 2);
    expect(leftOf(tester, 'B'), 0);
    expect(leftOf(tester, 'A'), closeTo(-120, 0.001));
    await tester.pumpAndSettle();

    // Back plays it in reverse.
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(AppDurations.slow ~/ 2);
    expect(leftOf(tester, 'B'), inExclusiveRange(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('B'), findsNothing);
    expect(leftOf(tester, 'A'), 0);
  });

  testWidgets('with the phone animations off, pages change at once', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpPages(tester);

    await tester.tap(find.text('A'));
    await tester.pump();
    await tester.pump();

    expect(leftOf(tester, 'B'), 0);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/tab_transitions.dart';
import 'package:pushit/core/design_system/tokens/app_durations.dart';

/// A tab that counts its taps, to see it keeps its state.
class _Tab extends StatefulWidget {
  const new(this.name);

  final String name;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(
      onPressed: () => setState(() => _taps++),
      child: Text('${widget.name} $_taps'),
    ),
  );
}

Widget _tabs(int current) => MaterialApp(
  home: FadeThroughBranches(
    currentIndex: current,
    children: const [_Tab('Home'), _Tab('Calendar')],
  ),
);

double _opacityOf(WidgetTester tester, String text) => tester
    .widget<FadeTransition>(
      find
          .ancestor(of: find.text(text), matching: find.byType(FadeTransition))
          .first,
    )
    .opacity
    .value;

double _scaleOf(WidgetTester tester, String text) => tester
    .widget<ScaleTransition>(
      find
          .ancestor(of: find.text(text), matching: find.byType(ScaleTransition))
          .first,
    )
    .scale
    .value;

void main() {
  testWidgets('shows only the current tab', (tester) async {
    await tester.pumpWidget(_tabs(0));

    expect(find.text('Home 0'), findsOneWidget);
    expect(find.text('Calendar 0'), findsNothing);
  });

  testWidgets('the last tab fades out, then the chosen one fades in', (
    tester,
  ) async {
    await tester.pumpWidget(_tabs(0));

    await tester.pumpWidget(_tabs(1));
    await tester.pump(AppDurations.slow * 0.2);
    expect(_opacityOf(tester, 'Home 0'), inExclusiveRange(0, 1));
    expect(_opacityOf(tester, 'Calendar 0'), 0);

    await tester.pump(AppDurations.slow * 0.4);
    expect(_opacityOf(tester, 'Home 0'), 0);
    expect(_opacityOf(tester, 'Calendar 0'), inExclusiveRange(0, 1));
    expect(
      _scaleOf(tester, 'Calendar 0'),
      inExclusiveRange(FadeThroughBranches.startScale, 1),
    );

    await tester.pumpAndSettle();
    expect(find.text('Home 0'), findsNothing);
    expect(_opacityOf(tester, 'Calendar 0'), 1);
    expect(_scaleOf(tester, 'Calendar 0'), 1);
  });

  testWidgets('the tab going away takes no taps', (tester) async {
    await tester.pumpWidget(_tabs(0));
    await tester.pumpWidget(_tabs(1));
    await tester.pump(AppDurations.slow * 0.1);

    await tester.tap(find.text('Home 0'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.pumpWidget(_tabs(0));
    await tester.pumpAndSettle();

    expect(find.text('Home 0'), findsOneWidget);
  });

  testWidgets('each tab keeps its state', (tester) async {
    await tester.pumpWidget(_tabs(0));
    await tester.tap(find.text('Home 0'));
    await tester.pump();

    await tester.pumpWidget(_tabs(1));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_tabs(0));
    await tester.pumpAndSettle();

    expect(find.text('Home 1'), findsOneWidget);
  });

  testWidgets('with the phone animations off, tabs change at once', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(_tabs(0));

    await tester.pumpWidget(_tabs(1));

    expect(find.text('Home 0'), findsNothing);
    expect(_opacityOf(tester, 'Calendar 0'), 1);
  });
}

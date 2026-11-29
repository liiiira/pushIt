import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/bottom_action_bar.dart';

import '../../../helpers/helpers.dart';

void main() {
  const actions = Key('actions');
  const gestureInset = 24.0;
  const statusBar = 40.0;

  Future<void> pumpBar(WidgetTester tester) async {
    final ratio = tester.view.devicePixelRatio;
    tester.view.padding = FakeViewPadding(
      top: statusBar * ratio,
      bottom: gestureInset * ratio,
    );
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: SizedBox()),
            BottomActionBar(child: SizedBox(key: actions, height: 56)),
          ],
        ),
      ),
    );
  }

  testWidgets('holds its actions at the screen margin', (tester) async {
    await pumpBar(tester);

    final screen = tester.getSize(find.byType(Scaffold));
    final rect = tester.getRect(find.byKey(actions));
    expect(rect.left, AppSpacing.screenMargin);
    expect(rect.right, screen.width - AppSpacing.screenMargin);
  });

  testWidgets('sits md above the gesture inset, with xs above it', (
    tester,
  ) async {
    await pumpBar(tester);

    final screen = tester.getSize(find.byType(Scaffold));
    final bar = tester.getRect(find.byType(BottomActionBar));
    final rect = tester.getRect(find.byKey(actions));
    expect(rect.bottom, screen.height - gestureInset - AppSpacing.md);
    // The status bar inset is not added: the bar is at the bottom.
    expect(rect.top - bar.top, AppSpacing.xs);
  });
}

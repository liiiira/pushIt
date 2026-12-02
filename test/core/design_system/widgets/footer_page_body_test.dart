import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/bottom_action_bar.dart';
import 'package:pushit/core/design_system/widgets/footer_page_body.dart';

import '../../../helpers/helpers.dart';

void main() {
  const first = Key('first');
  const last = Key('last');
  const footer = Key('footer');

  Future<void> pumpBody(WidgetTester tester, {double itemHeight = 40}) =>
      tester.pumpApp(
        Scaffold(
          body: FooterPageBody(
            footer: const SizedBox(key: footer, height: 56),
            children: [
              SizedBox(key: first, height: itemHeight),
              SizedBox(key: last, height: itemHeight),
            ],
          ),
        ),
      );

  testWidgets('lays the body out with the page body padding', (tester) async {
    await pumpBody(tester);

    final screen = tester.getSize(find.byType(Scaffold));
    final rect = tester.getRect(find.byKey(first));
    expect(rect.top, AppSpacing.pageBody.top);
    expect(rect.left, AppSpacing.pageBody.left);
    expect(rect.right, screen.width - AppSpacing.pageBody.right);
  });

  testWidgets('puts the footer in a BottomActionBar at the bottom', (
    tester,
  ) async {
    await pumpBody(tester);

    final screen = tester.getSize(find.byType(Scaffold));
    expect(
      find.ancestor(
        of: find.byKey(footer),
        matching: find.byType(BottomActionBar),
      ),
      findsOneWidget,
    );
    expect(
      tester.getRect(find.byKey(footer)).bottom,
      screen.height - AppSpacing.md,
    );
  });

  testWidgets('scrolls a long body while the footer stays put', (tester) async {
    await pumpBody(tester, itemHeight: 600);
    final footerTop = tester.getRect(find.byKey(footer)).top;

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -400),
    );
    await tester.pump();

    expect(tester.getRect(find.byKey(first)).top, lessThan(0));
    expect(tester.getRect(find.byKey(footer)).top, footerTop);
    expect(tester.getRect(find.byKey(last)).top, lessThan(footerTop));
  });
}

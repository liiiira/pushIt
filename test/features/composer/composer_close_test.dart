import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app.dart';
import 'package:pushit/app/router/app_redirect.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/tokens/app_durations.dart';

import '../../helpers/helpers.dart';

Future<GoRouter> _openComposerFromLibrary(WidgetTester tester) async {
  final router = buildAppRouter(
    access: ValueNotifier(const AppAccess(isOnboarded: true, isSignedIn: true)),
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    PushItApp(
      dependencies: testDependencies(),
      preferences: InMemoryAppPreferences(),
      router: router,
    ),
  );
  await tester.pumpAndSettle();
  router.go(RoutePaths.library);
  await tester.pumpAndSettle();
  // As the centre create button does: the composer over the tabs.
  unawaited(router.push<void>(RoutePaths.compose));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('D1: × closes the composer', (tester) async {
    await _openComposerFromLibrary(tester);
    expect(find.text('Choose a video'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a video'), findsNothing);
    expect(find.text('Library'), findsWidgets);
  });

  testWidgets('D2: × closes the composer', (tester) async {
    await _openComposerFromLibrary(tester);
    await tester.tap(find.text('Choose a video'));
    await tester.pump();
    await tester.pump();
    // D2 slides in, uploading meanwhile.
    await tester.pump(AppDurations.slow);
    expect(find.text('Uploading your video'), findsOneWidget);

    await tester.tap(find.byTooltip('Close').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Uploading'), findsNothing);
    expect(find.text('Choose a video'), findsNothing);
    // The cancelled upload's last tick runs out.
    await tester.pump(const Duration(seconds: 1));
  });
}

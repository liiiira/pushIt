// Phase 3 QA: every Agent B screen, through the real app (router, shell,
// fakes), under every scenario, at 360 and 412 dp, light and dark, text
// scale 1.0 and 1.3. Any exception or layout overflow fails the sweep.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app.dart';
import 'package:pushit/app/router/app_redirect.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/widgets/placeholder_page.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/data/fake/scenario.dart';

import '../helpers/helpers.dart';

/// Agent B's screens, with fixture posts where a screen needs one.
final List<String> _routes = [
  RoutePaths.library,
  RoutePaths.libraryPostFor(FixtureIds.micTest),
  RoutePaths.libraryPostFor(FixtureIds.morningBroll),
  RoutePaths.libraryPostEditFor(FixtureIds.morningBroll),
  RoutePaths.libraryPostDeleteFor(FixtureIds.morningBroll),
  RoutePaths.compose,
  RoutePaths.composeUpload,
  RoutePaths.composePost,
  RoutePaths.composePostCaptions,
  RoutePaths.composePostCover,
  RoutePaths.composePostTikTok,
  RoutePaths.composePostCheck,
  RoutePaths.composeDrafts,
  RoutePaths.composeScheduled,
  RoutePaths.calendar,
  RoutePaths.assistedFor(FixtureIds.behindTheDesk, 'instagram'),
  RoutePaths.assistedDeleteFor(FixtureIds.morningBroll, 'tiktok'),
  // Last: it starts a real deletion of the post.
  RoutePaths.libraryPostDeleteResultFor(FixtureIds.morningBroll),
];

void main() {
  for (final scenario in Scenario.values) {
    for (final size in const [Size(360, 800), Size(412, 915)]) {
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final scale in const [1.0, 1.3]) {
          final name =
              '${scenario.name} ${size.width.toInt()} ${mode.name} x$scale';
          testWidgets('QA sweep: $name', (tester) async {
            tester.view
              ..physicalSize = size
              ..devicePixelRatio = 1;
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(tester.view.reset);
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );

            final router = buildAppRouter(
              access: ValueNotifier(
                const AppAccess(isOnboarded: true, isSignedIn: true),
              ),
            );
            addTearDown(router.dispose);
            await tester.pumpWidget(
              PushItApp(
                dependencies: testDependencies(scenario: scenario),
                preferences: InMemoryAppPreferences(themeMode: mode),
                router: router,
              ),
            );
            await tester.pumpAndSettle();

            for (final route in _routes) {
              router.go(route);
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '$route under $name',
              );
              expect(
                find.byType(PlaceholderPage),
                findsNothing,
                reason: '$route is a real screen',
              );
            }
          });
        }
      }
    }
  }
}

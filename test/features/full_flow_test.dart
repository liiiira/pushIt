// Phase 3 QA: one post through every Agent B screen group, end to end:
// compose → schedule → calendar → library → edit everywhere →
// delete everywhere → assisted delete.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app.dart';
import 'package:pushit/app/router/app_redirect.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/route_paths.dart';

import '../helpers/helpers.dart';

void main() {
  testWidgets('compose → schedule → calendar → library → edit → delete', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = buildAppRouter(
      access: ValueNotifier(
        const AppAccess(isOnboarded: true, isSignedIn: true),
      ),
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
    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text).last);
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    // Compose: pick the first video, upload it, name it and write a caption.
    router.go(RoutePaths.compose);
    await tester.pumpAndSettle();
    await tap('Choose a video');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tap('Continue');
    await tester.enterText(
      find.byKey(const Key('composer-title')),
      'QA flow post',
    );
    await tester.enterText(
      find.byKey(const Key('composer-caption')),
      'Made in the QA flow.',
    );
    await tester.pumpAndSettle();

    // Schedule: the check keeps YouTube and Instagram, then a time.
    await tap('Schedule');
    expect(find.text('2 problems to fix before scheduling.'), findsOneWidget);
    await tap('Continue with 2 platforms');
    await tap('Set time');
    expect(find.text('Scheduled'), findsOneWidget);

    // Calendar: the new post is on today.
    await tap('View in calendar');
    expect(find.text('Thursday 12 · 5 posts'), findsOneWidget);
    expect(find.text('QA flow post'), findsOneWidget);

    // Library → post detail → edit everywhere.
    router.go(RoutePaths.library);
    await tester.pumpAndSettle();
    await tap('QA flow post');
    expect(find.text('Post'), findsOneWidget);
    await tap('Edit everywhere');
    await tester.enterText(find.byType(EditableText).first, 'QA flow edited');
    await tester.pumpAndSettle();
    await tap('Apply to 2 platforms');
    expect(find.text('Updated on 2 platforms'), findsOneWidget);
    // The confirmation covers the pinned actions until it goes away.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('QA flow edited'), findsWidgets);

    // Delete everywhere, before anything was posted: nothing to wait for.
    await tap('Delete everywhere');
    await tap('Delete from 2 platforms');
    expect(find.text('Removed from every platform.'), findsOneWidget);

    // The post is gone from the library.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap('Done');
    expect(find.text('Library'), findsWidgets);
    expect(find.text('Morning b-roll'), findsOneWidget);
    expect(find.text('QA flow edited'), findsNothing);

    // A published post: YouTube goes, the other two wait for the creator.
    await tap('Morning b-roll');
    await tap('Delete everywhere');
    await tap('Delete from 3 platforms');
    expect(find.text('1 of 3 removed. 2 need your attention.'), findsOneWidget);

    // Assisted delete on TikTok, then back to the result.
    await tap('Open');
    expect(find.text('Remove Morning b-roll from TikTok'), findsOneWidget);
    await tap('I deleted it');
    expect(
      find.text('2 of 3 removed. 1 needs your attention.'),
      findsOneWidget,
    );
  });
}

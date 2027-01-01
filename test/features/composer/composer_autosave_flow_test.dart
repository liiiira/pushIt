import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app.dart';
import 'package:pushit/app/router/app_redirect.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/domain/draft_autosave.dart';

import '../../helpers/helpers.dart';

/// A new post on D4, its video uploaded.
Future<PostsRepository> _openComposer(WidgetTester tester) async {
  final router = buildAppRouter(
    access: ValueNotifier(const AppAccess(isOnboarded: true, isSignedIn: true)),
  );
  addTearDown(router.dispose);
  final dependencies = testDependencies();
  await tester.pumpWidget(
    PushItApp(
      dependencies: dependencies,
      preferences: InMemoryAppPreferences(),
      router: router,
    ),
  );
  await tester.pumpAndSettle();
  router.go(RoutePaths.compose);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Choose a video'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
  return dependencies.posts;
}

Future<List<String>> _draftCaptions(
  WidgetTester tester,
  PostsRepository posts,
) async {
  final all = await tester.runAsync(() => posts.watchPosts().first);
  return [
    for (final post in all!)
      if (post.isDraft) post.caption,
  ];
}

/// The caption, below the title.
Finder get _caption => find.byType(TextField).at(1);

void main() {
  testWidgets('a text written on D4 is a draft before leaving it', (
    tester,
  ) async {
    final posts = await _openComposer(tester);
    await tester.enterText(_caption, 'Written, not lost');
    await tester.pump(DraftAutosave.pause);
    await tester.pumpAndSettle();

    expect(await _draftCaptions(tester, posts), contains('Written, not lost'));
  });

  testWidgets('leaving the app saves at once', (tester) async {
    final posts = await _openComposer(tester);
    await tester.enterText(_caption, 'Written, not lost');
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    // Hidden, the app draws nothing: only the save's own delay runs.
    await tester.pump(DraftAutosave.pause ~/ 2);

    expect(await _draftCaptions(tester, posts), contains('Written, not lost'));
  });

  testWidgets('discarding the post being written starts a new one', (
    tester,
  ) async {
    final posts = await _openComposer(tester);
    await tester.enterText(_caption, 'Never mind');
    await tester.pump(DraftAutosave.pause);
    await tester.pumpAndSettle();
    final before = await _draftCaptions(tester, posts);
    await tester.tap(find.text('Drafts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Draft actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(await _draftCaptions(tester, posts), hasLength(before.length - 1));

    expect(find.text('Choose a video'), findsOneWidget);
    expect(find.text('Never mind'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.pump(DraftAutosave.retryAfter);
    expect(await _draftCaptions(tester, posts), isNot(contains('Never mind')));
  });
}

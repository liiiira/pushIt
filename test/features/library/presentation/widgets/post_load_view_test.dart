import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/features/library/presentation/widgets/post_load_view.dart';

import '../../../../helpers/helpers.dart';

void main() {
  const content = Text('the post');

  Future<void> pump(
    WidgetTester tester, {
    required ViewStatus status,
    AppFailure? failure,
    Widget? content,
    VoidCallback? onRetry,
  }) => tester.pumpApp(
    PostLoadView(
      status: status,
      failure: failure,
      onRetry: onRetry ?? () {},
      skeletonRows: 3,
      content: content,
    ),
  );

  testWidgets('shows a skeleton while loading', (tester) async {
    await pump(tester, status: ViewStatus.loading, content: content);
    expect(find.byType(SkeletonList), findsOneWidget);
    expect(find.text('the post'), findsNothing);
  });

  testWidgets('shows the content once ready', (tester) async {
    await pump(tester, status: ViewStatus.ready, content: content);
    expect(find.text('the post'), findsOneWidget);
  });

  testWidgets('ready without content keeps the skeleton', (tester) async {
    await pump(tester, status: ViewStatus.ready);
    expect(find.byType(SkeletonList), findsOneWidget);
  });

  testWidgets('a missing post says it no longer exists', (tester) async {
    await pump(
      tester,
      status: ViewStatus.failure,
      failure: const NotFoundFailure(),
    );
    expect(find.text('This post no longer exists.'), findsOneWidget);
    expect(find.byType(ErrorStateView), findsNothing);
  });

  testWidgets('any other failure offers a retry', (tester) async {
    var retried = 0;
    await pump(
      tester,
      status: ViewStatus.failure,
      failure: const NetworkFailure(),
      onRetry: () => retried++,
    );
    expect(find.byType(ErrorStateView), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(retried, 1);
  });
}

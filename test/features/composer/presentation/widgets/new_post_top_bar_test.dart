import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/features/composer/presentation/cubit/composer_cubit.dart';
import 'package:pushit/features/composer/presentation/widgets/new_post_top_bar.dart';

import '../../../../helpers/helpers.dart';

class _MockComposer extends MockCubit<ComposerState> implements ComposerCubit;

void main() {
  late _MockComposer composer; // fresh for each test

  setUp(() {
    composer = _MockComposer();
    when(() => composer.state).thenReturn(const ComposerState());
    when(() => composer.closeTapped()).thenAnswer((_) async => false);
  });

  Future<void> pump(
    WidgetTester tester, {
    Widget? trailing,
    MockGoRouter? router,
  }) => tester.pumpApp(
    BlocProvider<ComposerCubit>.value(
      value: composer,
      child: Scaffold(appBar: NewPostTopBar(trailing: trailing)),
    ),
    router: router,
  );

  testWidgets('says New post, with the trailing action', (tester) async {
    await pump(tester, trailing: const Text('Drafts'));
    expect(find.text('New post'), findsOneWidget);
    expect(find.text('Drafts'), findsOneWidget);
  });

  testWidgets('× saves through the composer, then leaves', (tester) async {
    final router = MockGoRouter();
    await pump(tester, router: router);
    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    verify(() => composer.closeTapped()).called(1);
    verify(() => router.go(RoutePaths.home)).called(1);
  });

  test('is as tall as any top bar', () {
    expect(
      const NewPostTopBar().preferredSize,
      const AppTopBar(title: '').preferredSize,
    );
  });
}

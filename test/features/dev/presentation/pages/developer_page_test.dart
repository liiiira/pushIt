import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/dev_tools.dart';
import 'package:pushit/core/preferences/app_preferences.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/dev/presentation/pages/developer_page.dart';

import '../../../../helpers/helpers.dart';

class _MockDevTools extends Mock implements DevTools;

void main() {
  late _MockDevTools devTools; // fresh for each test
  late InMemoryAppPreferences preferences; // fresh for each test
  late AuthRepository auth; // fresh for each test
  late MockGoRouter router; // fresh for each test

  setUp(() {
    devTools = _MockDevTools();
    when(() => devTools.scenarioNames).thenReturn(['populated', 'firstUse']);
    when(() => devTools.scenarioName).thenReturn('populated');
    when(() => devTools.switchScenario(any())).thenAnswer((_) async {});
    when(devTools.simulateAssistedReminder)
        .thenAnswer((_) async => '/assisted/p/instagram');
    preferences = InMemoryAppPreferences();
    auth = testDependencies().auth;
    router = MockGoRouter();
    when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
  });

  Future<void> pump(
    WidgetTester tester, {
    DevTools? tools,
    TestLayout? layout,
  }) => tester.pumpApp(
    const DeveloperPage(),
    layout: layout,
    router: router,
    repositories: [
      RepositoryProvider<DevTools?>.value(value: tools),
      RepositoryProvider<AppPreferences>.value(value: preferences),
      RepositoryProvider<AuthRepository>.value(value: auth),
    ],
  );

  testAcrossLayouts('scenarios and shortcuts', (tester, layout) async {
    await pump(tester, tools: devTools, layout: layout);

    for (final text in [
      'Developer',
      'Fake data',
      'populated',
      'firstUse',
      'Skip to signed in',
      'Simulate an assisted reminder',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await tester.scrollUntilVisible(find.text('Components gallery'), 100);
    expect(find.text('Components gallery'), findsOneWidget);
  });

  testWidgets('switches the scenario', (tester) async {
    await pump(tester, tools: devTools);

    await tester.tap(find.text('firstUse'));
    await tester.pump();

    verify(() => devTools.switchScenario('firstUse')).called(1);
  });

  testWidgets('skips to signed in, then home', (tester) async {
    await pump(tester, tools: devTools);

    await tester.tap(find.text('Skip to signed in'));
    await tester.pumpAndSettle();

    expect(preferences.isOnboarded, isTrue);
    expect(await tester.runAsync(() => auth.watchUser().first), isNotNull);
    verify(() => router.go(RoutePaths.home)).called(1);
  });

  testWidgets('simulates the reminder and opens G2', (tester) async {
    await pump(tester, tools: devTools);

    await tester.tap(find.text('Simulate an assisted reminder'));
    await tester.pumpAndSettle();

    verify(() => router.push<Object?>('/assisted/p/instagram')).called(1);
  });

  testWidgets('opens the gallery', (tester) async {
    await pump(tester, tools: devTools);

    await tester.scrollUntilVisible(find.text('Components gallery'), 100);
    await tester.tap(find.text('Components gallery'));

    verify(() => router.push<Object?>(RoutePaths.devComponents)).called(1);
  });

  testWidgets('without dev tools, only the shortcuts that need none', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Fake data'), findsNothing);
    expect(find.text('Simulate an assisted reminder'), findsNothing);
    expect(find.text('Skip to signed in'), findsOneWidget);
  });
}

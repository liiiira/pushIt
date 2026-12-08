import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/presentation/cubit/composer_cubit.dart';
import 'package:pushit/features/composer/presentation/views/captions_view.dart';

import '../../../../helpers/helpers.dart';

class _MockMedia extends Mock implements MediaRepository;

class _MockPosts extends Mock implements PostsRepository;

class _MockAccounts extends Mock implements AccountsRepository;

class _MockSubscription extends Mock implements SubscriptionRepository;

String _fieldText(WidgetTester tester) =>
    tester.widget<EditableText>(find.byType(EditableText).last).controller.text;

void main() {
  testWidgets('D5 shows a suggestion used in D11', (tester) async {
    final cubit =
        ComposerCubit(
            media: _MockMedia(),
            connectivity: const AlwaysOnline(),
            posts: _MockPosts(),
            accounts: _MockAccounts(),
            subscription: _MockSubscription(),
          )
          ..captionChanged('Main caption')
          ..platformToggled(PlatformId.tiktok);
    addTearDown(cubit.close);

    await tester.pumpApp(
      BlocProvider.value(value: cubit, child: const CaptionsView()),
    );
    expect(_fieldText(tester), 'Main caption');

    cubit.suggestionUsed(
      const CaptionSuggestion(platform: PlatformId.tiktok, text: 'POV: tour'),
    );
    await tester.pump();
    expect(_fieldText(tester), 'POV: tour');

    // Typing still works from there.
    await tester.enterText(find.byType(EditableText).last, 'POV: tour!');
    await tester.pump();
    expect(cubit.state.draft.copies.single.text, 'POV: tour!');
  });
}

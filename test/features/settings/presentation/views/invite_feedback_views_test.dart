import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/settings/presentation/pages/feedback_page.dart';
import 'package:pushit/features/settings/presentation/pages/invite_page.dart';

import '../../../../helpers/helpers.dart';

const _text0 =
    'Share your code. When another creator signs up with it, you each '
    'get one month of Pro.';

const _text1 =
    'Join me on pushIt with my code LYES-4F2K, and we both get a free '
    'month of Pro.';

const _text2 =
    'We reply in the app and tell you when a problem you reported is '
    'fixed.';

/// Keeps what the app puts on the clipboard.
List<String> _clipboard(WidgetTester tester) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(
          (call.arguments as Map<Object?, Object?>)['text']! as String,
        );
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return copied;
}

void main() {
  group('H5', () {
    Future<void> pump(WidgetTester tester, {TestLayout? layout}) async {
      await tester.pumpApp(
        const InvitePage(),
        layout: layout,
        repositories: [
          RepositoryProvider<ReferralRepository>.value(
            value: testDependencies().referral,
          ),
        ],
      );
      await tester.pump();
    }

    testAcrossLayouts('the code and what it earned', (tester, layout) async {
      await pump(tester, layout: layout);

      expect(find.byIcon(LucideIcons.gift), findsOneWidget);
      for (final text in [
        'Invite a creator',
        'A free month of Pro, for both of you',
        _text0,
        'Your code',
        'LYES-4F2K',
        '2 creators joined · 2 months earned',
        'Share invite',
        'Copy code',
      ]) {
        await tester.scrollUntilVisible(
          find.text(text),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(text), findsOneWidget, reason: text);
      }
    });

    testWidgets('copies the code, or a whole invite', (tester) async {
      final copied = _clipboard(tester);
      await pump(tester);

      await tester.tap(find.text('Copy code'));
      await tester.pump();
      expect(find.text('Code copied.'), findsOneWidget);

      await tester.tap(find.text('Share invite'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(
        find.text('Invite copied. Paste it in a message.'),
        findsOneWidget,
      );

      expect(copied, ['LYES-4F2K', _text1]);
    });
  });

  group('H6', () {
    Future<MockGoRouter> pump(WidgetTester tester, {TestLayout? layout}) async {
      final router = MockGoRouter();
      when(router.canPop).thenReturn(true);
      await tester.pumpApp(
        const FeedbackPage(),
        layout: layout,
        router: router,
        repositories: [
          RepositoryProvider<FeedbackRepository>.value(
            value: testDependencies().feedback,
          ),
        ],
      );
      return router;
    }

    testAcrossLayouts('a kind, a message and device details', (
      tester,
      layout,
    ) async {
      await pump(tester, layout: layout);

      for (final text in [
        'Feedback',
        'Problem',
        'Idea',
        'Other',
        'What happened',
        'Tell us what you did and what you expected.',
        'Include device details',
        'Phone model and app version.',
        _text2,
        'Send',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }

      await tester.tap(find.text('Send'));
      await tester.pump();
      expect(find.text('Write a few words first.'), findsOneWidget);
    });

    testWidgets('names the message after its kind', (tester) async {
      await pump(tester);

      await tester.tap(find.text('Idea'));
      await tester.pump();

      expect(find.text('Your idea'), findsOneWidget);
    });

    testWidgets('sends, thanks and leaves', (tester) async {
      final router = await pump(tester);

      await tester.enterText(find.byType(TextField), 'The calendar is slow.');
      await tester.tap(find.text('Send'));
      await tester.pump();
      await tester.pump();

      verify(router.pop).called(1);
      expect(find.text('Thanks. We read every message.'), findsOneWidget);
    });
  });
}

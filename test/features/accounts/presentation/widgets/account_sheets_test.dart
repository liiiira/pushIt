import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/presentation/widgets/connect_mode_sheet.dart';
import 'package:pushit/features/accounts/presentation/widgets/x_paid_sheet.dart';

import '../../../../helpers/helpers.dart';

const _assistedBody =
    'For any account. pushIt reminds you, copies your caption and opens '
    'Instagram.';

/// Opens a sheet from a button and keeps what it resolves to.
Future<Object? Function()> _open(
  WidgetTester tester,
  Future<Object?> Function(BuildContext context) open, {
  TestLayout? layout,
}) async {
  Object? result = 'unset';
  await tester.pumpApp(
    Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async => result = await open(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
    layout: layout,
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => result;
}

const _instagramSignInBody =
    'pushIt posts for you at the time you choose. Needs a creator or business '
    'account.';

void main() {
  group('C3: connect, choose mode', () {
    testAcrossLayouts('offers both modes, signing in first', (
      tester,
      layout,
    ) async {
      final result = await _open(
        tester,
        (context) => showConnectModeSheet(
          context: context,
          platform: PlatformId.instagram,
        ),
        layout: layout,
      );

      for (final text in [
        'Connect Instagram',
        'Sign in with Instagram',
        _instagramSignInBody,
        'Add without signing in',
        _assistedBody,
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(result(), AccountMode.automatic);
    });

    testWidgets('says pushIt posts at once where it can', (tester) async {
      await _open(
        tester,
        (context) => showConnectModeSheet(
          context: context,
          platform: PlatformId.youtube,
        ),
      );

      expect(
        find.text('pushIt posts for you at the time you choose.'),
        findsOneWidget,
      );
    });

    testWidgets('says TikTok posts stay private until TikTok reviews pushIt', (
      tester,
    ) async {
      await _open(
        tester,
        (context) =>
            showConnectModeSheet(context: context, platform: PlatformId.tiktok),
      );

      expect(
        find.text(
          'pushIt posts for you at the time you choose. Until TikTok reviews '
          'pushIt, only you see these posts, and the account must be private.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('returns the mode picked', (tester) async {
      final result = await _open(
        tester,
        (context) => showConnectModeSheet(
          context: context,
          platform: PlatformId.instagram,
        ),
      );

      await tester.tap(find.text('Add without signing in'));
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(result(), AccountMode.assisted);
    });

    testWidgets('returns nothing when dismissed', (tester) async {
      final result = await _open(
        tester,
        (context) => showConnectModeSheet(
          context: context,
          platform: PlatformId.instagram,
        ),
      );

      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();

      expect(result(), isNull);
    });
  });

  group('C6: X on paid plans', () {
    testAcrossLayouts('explains why, and offers the plans', (
      tester,
      layout,
    ) async {
      final result = await _open(
        tester,
        (context) => showXPaidSheet(context: context),
        layout: layout,
      );

      expect(find.text('X is on paid plans'), findsOneWidget);
      expect(
        find.text(
          'X charges for every post made through its API, so publishing to X '
          'is part of Pro and Studio.',
        ),
        findsOneWidget,
      );
      expect(find.text('Not now'), findsOneWidget);

      await tester.tap(find.text('See plans'));
      await tester.pumpAndSettle();
      expect(result(), isTrue);
    });

    testWidgets('Not now resolves to false', (tester) async {
      final result = await _open(
        tester,
        (context) => showXPaidSheet(context: context),
      );

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      expect(result(), isFalse);
    });
  });
}

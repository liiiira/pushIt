import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/design_system/widgets/app_checkbox.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/design_system/widgets/app_radio.dart';
import 'package:pushit/core/design_system/widgets/app_switch.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/design_system/widgets/video_thumbnail.dart';
import 'package:pushit/core/images/kept_frame_image.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/data/fake/fixtures/fixture_accounts.dart';
import 'package:pushit/data/fake/fixtures/fixture_media.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/presentation/cubit/composer_cubit.dart';
import 'package:pushit/features/composer/presentation/views/composer_view.dart';
import 'package:pushit/features/composer/presentation/views/cover_view.dart';
import 'package:pushit/features/composer/presentation/views/tiktok_settings_view.dart';

import '../../../../helpers/helpers.dart';

class _MockComposer extends MockCubit<ComposerState> implements ComposerCubit;

final VideoAsset _studio = fixtureVideo('gallery-studio-tour');

final ComposerState _studioTour = ComposerState(
  draft: PostDraft(
    video: _studio,
    title: 'Studio tour, part 2',
    caption: 'Second half of the studio tour.',
    platforms: const {
      PlatformId.youtube,
      PlatformId.instagram,
      PlatformId.tiktok,
    },
    copies: const [PlatformCopy(platform: PlatformId.youtube, text: 'x')],
    coverAt: const Duration(seconds: 4),
  ),
  upload: Uploaded(_studio),
  accounts: fixtureAccounts(testNow),
  plan: proPlan,
  hasPlatformChoice: true,
);

const Key _title = Key('composer-title');
const Key _caption = Key('composer-caption');

/// The studio tour with the frames the server cut at 0:00, 0:04 and 0:09.
final ComposerState _withFrames = _studioTour.copyWith(
  draft: _studioTour.draft.copyWith(
    video: () => _studio.copyWith(
      frames: [
        for (final seconds in [0, 4, 9])
          VideoFrame(
            at: Duration(seconds: seconds),
            url: 'https://f/$seconds.jpg',
          ),
      ],
    ),
  ),
);

/// The links of the frames on screen, in order.
List<String> _shownFrames(WidgetTester tester) => [
  for (final image in tester.widgetList<Image>(
    find.byKey(VideoThumbnail.imageKey),
  ))
    (image.image as KeptFrameImage).url,
];

const _creator = TikTokCreator(
  username: 'lyes.makes',
  nickname: 'Lyes makes',
  privacyOptions: [TikTokPrivacy.onlyMe],
  maxDuration: Duration(minutes: 10),
  commentsOff: true,
);

/// The switch in the row titled [title].
AppSwitch _switchOf(String title) =>
    find
            .descendant(
              of: find.widgetWithText(AppListRow, title),
              matching: find.byType(AppSwitch),
            )
            .evaluate()
            .single
            .widget
        as AppSwitch;

void main() {
  late _MockComposer composer; // fresh for each test

  setUpAll(() {
    registerFallbackValue(PlatformId.youtube);
    registerFallbackValue(const TikTokSettings());
    registerFallbackValue(Duration.zero);
  });

  setUp(() {
    composer = _MockComposer();
    when(() => composer.closeTapped()).thenAnswer((_) async => false);
    when(() => composer.tiktokOptionsOpened()).thenAnswer((_) async {});
  });

  Future<void> pump(
    WidgetTester tester,
    Widget view,
    ComposerState state, {
    TestLayout? layout,
    MockGoRouter? router,
  }) {
    when(() => composer.state).thenReturn(state);
    return tester.pumpApp(
      BlocProvider<ComposerCubit>.value(value: composer, child: view),
      layout: layout,
      router: router,
      repositories: [
        RepositoryProvider<Clock>.value(value: FixedClock(testNow)),
      ],
    );
  }

  group('D4 composer', () {
    testAcrossLayouts('caption, platforms, settings and Schedule', (
      tester,
      layout,
    ) async {
      await pump(tester, const ComposerView(), _studioTour, layout: layout);
      expect(find.text('New post'), findsOneWidget);
      expect(find.text('Drafts'), findsOneWidget);
      expect(find.text('Studio tour, part 2'), findsOneWidget);
      expect(find.text('Second half of the studio tour.'), findsOneWidget);
      expect(
        find.text('Facebook Reels: 90 s at most. This video is 1:42.'),
        findsOneWidget,
      );
      expect(find.text('Text per platform'), findsOneWidget);
      expect(find.text('1 change'), findsOneWidget);
      expect(find.text('Frame at 0:04'), findsOneWidget);
      expect(find.text('TikTok settings'), findsOneWidget);
      expect(find.text('Choose'), findsNWidgets(2));
      expect(find.text('When'), findsOneWidget);
      expect(find.text('Schedule'), findsOneWidget);
    });

    testWidgets('on a 412 × 915 phone every row shows above Schedule', (
      tester,
    ) async {
      // A Pixel 8: its status bar and gesture area take their share.
      tester.view
        ..physicalSize = const Size(412, 915)
        ..devicePixelRatio = 1
        ..padding = const FakeViewPadding(top: 52, bottom: 24);
      addTearDown(tester.view.reset);
      await pump(tester, const ComposerView(), _studioTour);

      expect(find.text('When'), findsOneWidget);
      expect(
        tester.getRect(find.text('When')).bottom,
        lessThan(tester.getRect(find.text('Schedule')).top),
      );
    });

    testWidgets('the title and caption are text on the page, not boxes', (
      tester,
    ) async {
      await pump(tester, const ComposerView(), _studioTour);

      for (final key in [_title, _caption]) {
        final field = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(key),
            matching: find.byType(TextField),
          ),
        );
        expect(field.decoration?.filled, isNot(true));
      }
    });

    testWidgets('the title comes above the description', (tester) async {
      await pump(tester, const ComposerView(), _studioTour);

      expect(
        tester.getRect(find.byKey(_title)).bottom,
        lessThanOrEqualTo(tester.getRect(find.byKey(_caption)).top),
      );
      await tester.enterText(find.byKey(_title), 'Studio tour');
      verify(() => composer.titleChanged('Studio tour')).called(1);
    });

    testWidgets('the title holds at most what YouTube takes', (tester) async {
      await pump(tester, const ComposerView(), _studioTour);

      await tester.enterText(find.byKey(_title), 'a' * 120);
      verify(() => composer.titleChanged('a' * 100)).called(1);
    });

    testWidgets('without YouTube the title is there, and optional', (
      tester,
    ) async {
      await pump(
        tester,
        const ComposerView(),
        _studioTour.copyWith(
          draft: _studioTour.draft.copyWith(
            title: '',
            platforms: {PlatformId.tiktok},
          ),
        ),
      );
      expect(find.byKey(_title), findsOneWidget);
      expect(find.byKey(_caption), findsOneWidget);
      expect(find.text('Title (optional)'), findsOneWidget);
      final schedule = tester.widget<PrimaryButton>(
        find.widgetWithText(PrimaryButton, 'Schedule'),
      );
      expect(schedule.onPressed, isNotNull);

      await tester.enterText(find.byKey(_title), 'Desk setup');
      verify(() => composer.titleChanged('Desk setup')).called(1);
    });

    testWidgets('screen readers hear Title and Description', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, const ComposerView(), _studioTour);
      expect(find.bySemanticsLabel(RegExp('^Title')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Description')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('without a title, YouTube asks for one and Schedule waits', (
      tester,
    ) async {
      await pump(
        tester,
        const ComposerView(),
        _studioTour.copyWith(draft: _studioTour.draft.copyWith(title: '')),
      );

      expect(find.text('Title (required for YouTube)'), findsOneWidget);
      final schedule = tester.widget<PrimaryButton>(
        find.widgetWithText(PrimaryButton, 'Schedule'),
      );
      expect(schedule.onPressed, isNull);
    });

    testWidgets('an empty caption says it is the description', (tester) async {
      await pump(
        tester,
        const ComposerView(),
        _studioTour.copyWith(draft: _studioTour.draft.copyWith(caption: '')),
      );
      expect(find.text('Description, posted with the video'), findsOneWidget);
    });

    testWidgets('a copy that holds the main text is no change', (tester) async {
      await pump(
        tester,
        const ComposerView(),
        _studioTour.copyWith(
          draft: _studioTour.draft.copyWith(
            copies: const [
              PlatformCopy(
                platform: PlatformId.youtube,
                text: 'Second half of the studio tour.',
              ),
            ],
          ),
        ),
      );
      expect(find.text('None'), findsOneWidget);
    });

    testWidgets('an unset TikTok choice is underlined, as D4 draws it', (
      tester,
    ) async {
      await pump(tester, const ComposerView(), _studioTour);

      final tiktok = find.ancestor(
        of: find.text('TikTok settings'),
        matching: find.byType(AppListRow),
      );
      final choose = tester.widget<Text>(
        find.descendant(of: tiktok, matching: find.text('Choose')),
      );
      expect(choose.style?.decoration, TextDecoration.underline);
    });

    testAcrossLayouts('without accounts it asks to connect one', (
      tester,
      layout,
    ) async {
      await pump(
        tester,
        const ComposerView(),
        ComposerState(draft: PostDraft(video: _studio)),
        layout: layout,
      );
      expect(find.text('Connect an account first'), findsOneWidget);
    });

    testWidgets('tapping a platform toggles it', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, const ComposerView(), _studioTour);
      final facebook = find.bySemanticsLabel('Facebook, not selected');
      await tester.ensureVisible(facebook);
      await tester.tap(facebook);
      verify(() => composer.platformToggled(PlatformId.facebook)).called(1);
      semantics.dispose();
    });

    testWidgets('typing updates the caption', (tester) async {
      await pump(tester, const ComposerView(), _studioTour);
      await tester.enterText(find.byKey(_caption), 'New');
      verify(() => composer.captionChanged('New')).called(1);
    });

    testWidgets('rows open their screens; Schedule opens the check', (
      tester,
    ) async {
      final router = MockGoRouter();
      when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
      await pump(tester, const ComposerView(), _studioTour, router: router);

      for (final (label, path) in [
        ('Text per platform', RoutePaths.composePostCaptions),
        ('Cover', RoutePaths.composePostCover),
        ('TikTok settings', RoutePaths.composePostTikTok),
        ('Drafts', RoutePaths.composeDrafts),
        ('Schedule', RoutePaths.composePostCheck),
      ]) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        verify(() => router.push<Object?>(path)).called(1);
      }
    });

    testWidgets('another screen lets the keyboard go (M2)', (tester) async {
      final router = MockGoRouter();
      when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
      await pump(tester, const ComposerView(), _studioTour, router: router);

      await tester.tap(find.byKey(_caption));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.ensureVisible(find.text('Text per platform'));
      await tester.tap(find.text('Text per platform'));
      await tester.pump();

      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('the When sheet lets the keyboard go, and it stays gone (M2)', (
      tester,
    ) async {
      await pump(tester, const ComposerView(), _studioTour);

      await tester.tap(find.byKey(_title));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.ensureVisible(find.text('When'));
      await tester.tap(find.text('When'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('When'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('TikTok settings show only with TikTok selected', (
      tester,
    ) async {
      await pump(
        tester,
        const ComposerView(),
        _studioTour.copyWith(
          draft: _studioTour.draft.copyWith(platforms: {PlatformId.youtube}),
        ),
      );
      expect(find.text('TikTok settings'), findsNothing);
    });
  });

  testWidgets('D4 previews the chosen cover frame', (tester) async {
    await pump(tester, const ComposerView(), _withFrames);

    expect(_shownFrames(tester), ['https://f/4.jpg']);
  });

  group('D6 cover', () {
    testWidgets('shows the frames the server cut, the chosen one large', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, const CoverView(), _withFrames);

      expect(_shownFrames(tester), [
        'https://f/4.jpg',
        'https://f/0.jpg',
        'https://f/4.jpg',
        'https://f/9.jpg',
      ]);
      final frame = find.bySemanticsLabel('Frame at 0:09');
      await tester.ensureVisible(frame);
      await tester.tap(frame);
      await tester.pump();
      expect(_shownFrames(tester).first, 'https://f/9.jpg');
      semantics.dispose();
    });

    testWidgets('without frames, the blocks stand for the six times', (
      tester,
    ) async {
      await pump(tester, const CoverView(), _studioTour);

      expect(_shownFrames(tester), isEmpty);
      expect(find.byType(VideoThumbnail), findsNWidgets(7));
    });

    testAcrossLayouts('frames to pick from', (tester, layout) async {
      await pump(tester, const CoverView(), _studioTour, layout: layout);
      expect(find.text('Cover'), findsOneWidget);
      expect(
        find.text(
          'Frame at 0:04. Used as the cover where the platform allows one.',
        ),
        findsOneWidget,
      );
      expect(find.text('Use this frame'), findsOneWidget);
    });

    testWidgets('picking a frame and using it', (tester) async {
      final semantics = tester.ensureSemantics();
      final router = MockGoRouter();
      when(router.canPop).thenReturn(true);
      when(router.pop).thenReturn(null);
      await pump(tester, const CoverView(), _studioTour, router: router);
      final frame = find.bySemanticsLabel('Frame at 0:17');
      await tester.ensureVisible(frame);
      await tester.tap(frame);
      await tester.pump();
      expect(find.textContaining('Frame at 0:17.'), findsOneWidget);
      await tester.tap(find.text('Use this frame'));
      verify(() => composer.coverChanged(const Duration(seconds: 17)))
          .called(1);
      verify(router.pop).called(1);
      semantics.dispose();
    });
  });

  group('D7 TikTok settings', () {
    testAcrossLayouts('privacy, permissions and disclosure', (
      tester,
      layout,
    ) async {
      await pump(
        tester,
        const TikTokSettingsView(),
        _studioTour,
        layout: layout,
      );
      expect(find.text('Who can see this video'), findsOneWidget);
      for (final label in [
        'Everyone',
        'Friends',
        'Followers',
        'Only me',
        'Comments',
        'Duet',
        'Stitch',
        'Promotes a brand or product',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('choices go to the composer', (tester) async {
      await pump(tester, const TikTokSettingsView(), _studioTour);
      await tester.tap(find.text('Friends'));
      verify(
        () => composer.tiktokChanged(
          const TikTokSettings(privacy: TikTokPrivacy.friends),
        ),
      ).called(1);
      await tester.tap(find.text('Duet'));
      verify(
        () => composer.tiktokChanged(const TikTokSettings(allowDuet: true)),
      ).called(1);
    });

    testWidgets("asks TikTok for the account's options on opening", (
      tester,
    ) async {
      await pump(tester, const TikTokSettingsView(), _studioTour);

      verify(() => composer.tiktokOptionsOpened()).called(1);
    });

    testAcrossLayouts('offers only what the account allows', (
      tester,
      layout,
    ) async {
      await pump(
        tester,
        const TikTokSettingsView(),
        _studioTour.copyWith(
          tiktokCreator: () => _creator,
          tiktokCreatorStatus: ViewStatus.ready,
        ),
        layout: layout,
      );

      expect(find.text('Posting as Lyes makes'), findsOneWidget);
      expect(find.text('Only me'), findsOneWidget);
      for (final other in ['Everyone', 'Friends', 'Followers']) {
        expect(find.text(other), findsNothing, reason: other);
      }
      expect(
        find.text('Until TikTok reviews pushIt, only you can see these posts.'),
        findsOneWidget,
      );
      expect(_switchOf('Comments').onChanged, isNull);
      expect(_switchOf('Duet').onChanged, isNotNull);
      expect(find.text('Turned off in your TikTok settings'), findsOneWidget);
    });

    for (final (name, status) in [
      ('while TikTok answers', ViewStatus.loading),
      ("when TikTok's options couldn't be read", ViewStatus.failure),
    ]) {
      testWidgets('every choice waits $name', (tester) async {
        Future<void> scrollTo(Finder row) async {
          await tester.scrollUntilVisible(row, 100);
          await tester.ensureVisible(row);
          await tester.pump();
        }

        await pump(
          tester,
          const TikTokSettingsView(),
          _studioTour.copyWith(
            tiktokCreatorStatus: status,
            draft: _studioTour.draft.copyWith(
              tiktok: const TikTokSettings(isCommercial: true),
            ),
          ),
        );

        final radios = tester.widgetList<AppRadio<TikTokPrivacy>>(
          find.byType(AppRadio<TikTokPrivacy>),
        );
        expect(radios, hasLength(4));
        expect(radios.map((radio) => radio.onChanged), everyElement(isNull));
        for (final title in [
          'Comments',
          'Duet',
          'Stitch',
          'Promotes a brand or product',
        ]) {
          await scrollTo(find.text(title));
          expect(_switchOf(title).onChanged, isNull, reason: title);
          await tester.tap(find.text(title));
        }
        for (final kind in ['Your brand', 'Branded content']) {
          await scrollTo(find.text(kind));
          await tester.tap(find.text(kind));
        }
        verifyNever(() => composer.tiktokChanged(any()));
      });
    }

    testWidgets('an account without a name is not named', (tester) async {
      await pump(
        tester,
        const TikTokSettingsView(),
        _studioTour.copyWith(
          tiktokCreator: () => const TikTokCreator(
            username: '',
            nickname: '',
            privacyOptions: TikTokPrivacy.values,
            maxDuration: null,
          ),
          tiktokCreatorStatus: ViewStatus.ready,
        ),
      );

      expect(find.textContaining('Posting as'), findsNothing);
      expect(find.textContaining('posts videos of up to'), findsNothing);
    });

    testWidgets('a failure to read them can be retried', (tester) async {
      await pump(
        tester,
        const TikTokSettingsView(),
        _studioTour.copyWith(tiktokCreatorStatus: ViewStatus.failure),
      );

      expect(find.text("pushIt couldn't read your TikTok options."), findsOne);
      await tester.tap(find.text('Try again'));
      verify(() => composer.tiktokOptionsOpened()).called(2);
    });

    testWidgets('a video longer than the account allows is flagged', (
      tester,
    ) async {
      await pump(
        tester,
        const TikTokSettingsView(),
        _studioTour.copyWith(
          tiktokCreator: () => const TikTokCreator(
            username: 'lyes.makes',
            nickname: 'Lyes makes',
            privacyOptions: TikTokPrivacy.values,
            maxDuration: Duration(minutes: 1),
          ),
          tiktokCreatorStatus: ViewStatus.ready,
        ),
      );

      expect(
        find.text('This TikTok account posts videos of up to 60 s.'),
        findsOneWidget,
      );
    });

    testWidgets('commercial content asks which kind', (tester) async {
      await pump(
        tester,
        const TikTokSettingsView(),
        _studioTour.copyWith(
          draft: _studioTour.draft.copyWith(
            tiktok: const TikTokSettings(
              privacy: TikTokPrivacy.everyone,
              isCommercial: true,
            ),
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Choose at least one, so TikTok can label your video.'),
        200,
      );

      expect(find.text('Your brand'), findsOneWidget);
      expect(find.text('Branded content'), findsOneWidget);
      await tester.tap(find.text('Your brand'));
      verify(
        () => composer.tiktokChanged(
          const TikTokSettings(
            privacy: TikTokPrivacy.everyone,
            isCommercial: true,
            yourBrand: true,
          ),
        ),
      ).called(1);
    });

    Future<void> pumpTikTok(WidgetTester tester, TikTokSettings settings) =>
        pump(
          tester,
          const TikTokSettingsView(),
          _studioTour.copyWith(
            draft: _studioTour.draft.copyWith(tiktok: settings),
          ),
        );

    testWidgets('with Only me, branded content cannot be chosen', (
      tester,
    ) async {
      await pumpTikTok(
        tester,
        const TikTokSettings(privacy: TikTokPrivacy.onlyMe, isCommercial: true),
      );
      await tester.scrollUntilVisible(
        find.text("Branded content can't be Only me."),
        200,
      );

      final branded = tester.widget<AppCheckbox>(
        find.widgetWithText(AppCheckbox, 'Branded content'),
      );
      expect(branded.onChanged, isNull);
    });

    testWidgets('with branded content, Only me cannot be chosen', (
      tester,
    ) async {
      await pumpTikTok(
        tester,
        const TikTokSettings(
          privacy: TikTokPrivacy.everyone,
          isCommercial: true,
          brandedContent: true,
        ),
      );

      final onlyMe = tester.widget<AppRadio<TikTokPrivacy>>(
        find.widgetWithText(AppRadio<TikTokPrivacy>, 'Only me'),
      );
      expect(onlyMe.onChanged, isNull);
      await tester.scrollUntilVisible(
        find.text(
          "By posting, you agree to TikTok's Branded Content Policy and "
          'Music Usage Confirmation.',
        ),
        200,
      );
      expect(
        find.text('TikTok will label your video \u201cPaid partnership\u201d.'),
        findsOne,
      );
    });

    testWidgets("posting agrees to TikTok's music terms", (tester) async {
      await pump(tester, const TikTokSettingsView(), _studioTour);
      const music =
          "By posting, you agree to TikTok's Music Usage Confirmation.";
      await tester.scrollUntilVisible(find.text(music), 200);

      expect(
        find.text(
          "By posting, you agree to TikTok's Music Usage Confirmation.",
        ),
        findsOneWidget,
      );
    });
  });
}

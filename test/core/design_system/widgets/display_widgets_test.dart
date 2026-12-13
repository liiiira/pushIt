import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/tokens/app_colors.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/widgets/app_progress_bar.dart';
import 'package:pushit/core/design_system/widgets/initials_avatar.dart';
import 'package:pushit/core/design_system/widgets/page_indicator.dart';
import 'package:pushit/core/design_system/widgets/stat_tile.dart';
import 'package:pushit/core/design_system/widgets/video_thumbnail.dart';
import 'package:pushit/core/images/kept_frame_image.dart';
import 'package:pushit/domain/domain.dart';

import '../../../helpers/helpers.dart';

AppColors _colorsOf(TestLayout layout) =>
    layout.brightness == Brightness.dark ? AppColors.dark : AppColors.light;

Color? _textColor(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(find.text(text)).text.style?.color;

BoxDecoration _decoration(WidgetTester tester) =>
    tester.widget<Container>(find.byKey(VideoThumbnail.frameKey)).decoration!
        as BoxDecoration;

Border? _ring(WidgetTester tester) =>
    (tester
                    .widget<Container>(find.byKey(VideoThumbnail.frameKey))
                    .foregroundDecoration
                as BoxDecoration?)
            ?.border
        as Border?;

final _still = MemoryImage(Uint8List.fromList([0, 1, 2]));

Widget _frame(Widget child) => Scaffold(
  body: Padding(padding: const EdgeInsets.all(24), child: child),
);

void main() {
  group('VideoThumbnail', () {
    testAcrossLayouts('is a 9:16 block with its duration', (
      tester,
      layout,
    ) async {
      await tester.pumpApp(
        _frame(
          const Align(
            alignment: Alignment.topLeft,
            child: VideoThumbnail(
              width: 126,
              duration: Duration(minutes: 1, seconds: 42),
              hasPlayIcon: true,
            ),
          ),
        ),
        layout: layout,
      );

      final colors = _colorsOf(layout);
      expect(tester.getSize(find.byType(VideoThumbnail)), const Size(126, 224));
      expect(_decoration(tester).color, colors.block);
      expect(_ring(tester), isNull);
      expect(find.byKey(VideoThumbnail.imageKey), findsNothing);
      expect(find.text('1:42'), findsOneWidget);
      expect(_textColor(tester, '1:42'), colors.text);
      expect(find.byKey(VideoThumbnail.playKey), findsOneWidget);
    });

    testAcrossLayouts('draws a frame of the video over the block', (
      tester,
      layout,
    ) async {
      await tester.pumpApp(
        _frame(
          Align(
            alignment: Alignment.topLeft,
            child: VideoThumbnail(
              width: 126,
              image: _still,
              duration: const Duration(minutes: 1, seconds: 42),
              hasPlayIcon: true,
              isSelected: true,
            ),
          ),
        ),
        layout: layout,
      );

      final colors = _colorsOf(layout);
      final image = tester.widget<Image>(find.byKey(VideoThumbnail.imageKey));
      expect(image.image, _still);
      expect(image.fit, BoxFit.cover);
      expect(image.excludeFromSemantics, isTrue);
      // Grey while it loads, and if it fails.
      expect(_decoration(tester).color, colors.block);
      expect(
        tester
            .widget<Container>(find.byKey(VideoThumbnail.frameKey))
            .clipBehavior,
        Clip.antiAlias,
      );
      // The ring and the labels stay above the picture, on the accent.
      expect(
        _ring(tester),
        Border.all(color: colors.text, width: AppSizes.selectionRingWidth),
      );
      expect(_textColor(tester, '1:42'), colors.onAccent);
      expect(
        tester.getRect(find.byKey(VideoThumbnail.imageKey)),
        tester.getRect(find.byKey(VideoThumbnail.frameKey)),
      );
      expect(find.byKey(VideoThumbnail.playKey), findsOneWidget);
    });

    testWidgets('a frame that fails to load leaves the grey block', (
      tester,
    ) async {
      await tester.pumpApp(_frame(VideoThumbnail(width: 126, image: _still)));

      final image = tester.widget<Image>(find.byKey(VideoThumbnail.imageKey));
      final fallback = image.errorBuilder!(
        tester.element(find.byKey(VideoThumbnail.imageKey)),
        Exception('expired link'),
        null,
      );
      expect(fallback, isA<SizedBox>());
      expect(_decoration(tester).color, AppColors.light.block);
    });

    test('frameImage loads the frame from its link, kept for offline', () {
      const frame = VideoFrame(at: Duration.zero, url: 'https://f/0.jpg');

      expect(frameImage(frame), const KeptFrameImage('https://f/0.jpg'));
      expect(frameImage(null), isNull);
    });

    testAcrossLayouts('shows a ring when selected and is tappable', (
      tester,
      layout,
    ) async {
      var taps = 0;
      await tester.pumpApp(
        _frame(
          Align(
            alignment: Alignment.topLeft,
            child: VideoThumbnail(
              width: 110,
              isSelected: true,
              semanticLabel: 'studio_tour_p2.mp4',
              onTap: () => taps++,
            ),
          ),
        ),
        layout: layout,
      );

      final colors = _colorsOf(layout);
      expect(
        _ring(tester),
        Border.all(color: colors.text, width: AppSizes.selectionRingWidth),
      );
      expect(find.byKey(VideoThumbnail.playKey), findsNothing);
      expect(
        tester.getSemantics(find.byType(VideoThumbnail)),
        isSemantics(
          label: 'studio_tour_p2.mp4',
          isSelected: true,
          hasSelectedState: true,
          isButton: true,
          hasTapAction: true,
        ),
      );

      await tester.tap(find.byType(VideoThumbnail));
      expect(taps, 1);
    });

    testWidgets('fills the width it is given', (tester) async {
      await tester.pumpApp(
        const Center(child: SizedBox(width: 90, child: VideoThumbnail())),
      );

      expect(tester.getSize(find.byType(VideoThumbnail)), const Size(90, 160));
    });
  });

  group('InitialsAvatar', () {
    testAcrossLayouts('shows initials on a surface circle', (
      tester,
      layout,
    ) async {
      var taps = 0;
      await tester.pumpApp(
        _frame(
          Row(
            children: [
              InitialsAvatar(
                name: 'Lyes B.',
                semanticLabel: 'Settings',
                onTap: () => taps++,
              ),
              const InitialsAvatar(
                name: 'Lyes B.',
                size: InitialsAvatarSize.large,
              ),
            ],
          ),
        ),
        layout: layout,
      );

      final colors = _colorsOf(layout);
      expect(find.text('LB'), findsNWidgets(2));
      expect(
        tester
            .renderObject<RenderParagraph>(find.text('LB').first)
            .text
            .style
            ?.color,
        colors.text,
      );
      final circles = find.byKey(InitialsAvatar.circleKey);
      final small = tester.widget<Container>(circles.first);
      expect((small.decoration! as BoxDecoration).color, colors.surface);
      expect(tester.getSize(circles.first), const Size.square(AppSizes.avatar));
      expect(
        tester.getSize(circles.last),
        const Size.square(AppSizes.avatarLarge),
      );
      expect(
        tester.getSize(find.byType(InitialsAvatar).first).height,
        greaterThanOrEqualTo(AppSizes.minTapTarget),
      );
      expect(find.bySemanticsLabel('Settings'), findsOneWidget);

      await tester.tap(find.byType(InitialsAvatar).first);
      expect(taps, 1);
    });
  });

  group('AppProgressBar', () {
    testAcrossLayouts('fills its share of a line track', (
      tester,
      layout,
    ) async {
      await tester.pumpApp(
        _frame(const AppProgressBar(value: 0.61)),
        layout: layout,
      );

      final colors = _colorsOf(layout);
      final track = tester.getSize(find.byKey(AppProgressBar.trackKey));
      final fill = tester.getSize(find.byKey(AppProgressBar.fillKey));
      expect(track.height, AppSizes.progressBar);
      expect(fill.width, moreOrLessEquals(track.width * 0.61));
      expect(
        tester.widget<ColoredBox>(find.byKey(AppProgressBar.trackKey)).color,
        colors.line,
      );
      expect(
        tester.widget<ColoredBox>(find.byKey(AppProgressBar.fillKey)).color,
        colors.accent,
      );
      expect(
        tester.getSemantics(find.byType(AppProgressBar)),
        isSemantics(value: '61%'),
      );
    });

    testWidgets('clamps the value between 0 and 1', (tester) async {
      await tester.pumpApp(_frame(const AppProgressBar(value: 1.4)));

      expect(
        tester.getSize(find.byKey(AppProgressBar.fillKey)).width,
        tester.getSize(find.byKey(AppProgressBar.trackKey)).width,
      );
    });
  });

  group('StatTile', () {
    testAcrossLayouts('shows a big value over a sub label', (
      tester,
      layout,
    ) async {
      await tester.pumpApp(
        _frame(
          const Row(
            children: [
              Expanded(
                child: StatTile(value: '12 480', label: 'Views'),
              ),
              Expanded(
                child: StatTile(value: '1 932', label: 'Likes'),
              ),
              Expanded(
                child: StatTile(value: '214', label: 'Comments'),
              ),
            ],
          ),
        ),
        layout: layout,
      );

      final colors = _colorsOf(layout);
      expect(_textColor(tester, '12 480'), colors.text);
      expect(_textColor(tester, 'Views'), colors.sub);
    });
  });

  group('PageIndicator', () {
    testAcrossLayouts('stretches the current dot', (tester, layout) async {
      await tester.pumpApp(
        _frame(const PageIndicator(count: 3, index: 0)),
        layout: layout,
      );
      await tester.pumpAndSettle();

      final colors = _colorsOf(layout);
      final dots = find.descendant(
        of: find.byType(PageIndicator),
        matching: find.byType(AnimatedContainer),
      );
      expect(dots, findsNWidgets(3));
      expect(
        tester.getSize(dots.at(0)),
        const Size(AppSizes.pageDotActiveWidth, AppSizes.pageDot),
      );
      expect(tester.getSize(dots.at(1)), const Size.square(AppSizes.pageDot));
      final current = tester.widget<AnimatedContainer>(dots.at(0));
      final other = tester.widget<AnimatedContainer>(dots.at(1));
      expect((current.decoration! as BoxDecoration).color, colors.accent);
      expect((other.decoration! as BoxDecoration).color, colors.block);
      expect(find.bySemanticsLabel('Page 1 of 3'), findsOneWidget);
    });
  });
}

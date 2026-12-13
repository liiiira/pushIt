import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/widgets/video_thumbnail.dart';
import 'package:pushit/core/images/kept_frame_image.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/home/presentation/widgets/next_post_card.dart';
import 'package:pushit/features/library/presentation/widgets/library_post_tile.dart';
import 'package:pushit/features/library/presentation/widgets/post_detail_header.dart';

import '../../../../helpers/helpers.dart';

final _post = Post(
  id: 'p1',
  video: VideoAsset(
    id: 'v1',
    fileName: 'studio_tour.mp4',
    duration: const Duration(seconds: 8),
    sizeBytes: 1,
    width: 1080,
    height: 1920,
    frames: [
      for (final seconds in [0, 1, 2, 4, 5, 6])
        VideoFrame(
          at: Duration(seconds: seconds),
          url: 'https://f/$seconds',
        ),
    ],
  ),
  caption: 'Studio tour',
  isDraft: false,
  coverAt: const Duration(seconds: 4),
  targets: [
    PostTarget(
      platform: PlatformId.youtube,
      status: TargetStatus.scheduled,
      scheduledAt: testNow.add(const Duration(hours: 2)),
    ),
  ],
  createdAt: testNow,
  updatedAt: testNow,
);

String _shownFrame(WidgetTester tester) =>
    (tester.widget<Image>(find.byKey(VideoThumbnail.imageKey)).image
            as KeptFrameImage)
        .url;

void main() {
  final views = <String, Widget>{
    'Library row': LibraryPostTile(post: _post, now: testNow, onTap: () {}),
    'post page': PostDetailHeader(post: _post),
    "Home's next post": NextPostCard(post: _post, onTap: () {}),
  };

  for (final MapEntry(key: name, value: view) in views.entries) {
    testWidgets('the $name shows the chosen cover frame', (tester) async {
      await tester.pumpApp(Scaffold(body: view));

      expect(_shownFrame(tester), 'https://f/4');
    });
  }
}

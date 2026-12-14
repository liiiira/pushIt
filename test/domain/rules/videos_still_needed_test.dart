import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';

Post _post(
  String videoId,
  List<TargetStatus> statuses, {
  bool isDraft = false,
}) => Post(
  id: 'post-$videoId',
  video: VideoAsset(
    id: videoId,
    fileName: '$videoId.mp4',
    duration: const Duration(seconds: 8),
    sizeBytes: 1000,
    width: 1080,
    height: 1920,
  ),
  caption: 'Caption',
  isDraft: isDraft,
  createdAt: DateTime(2026, 12, 12),
  updatedAt: DateTime(2026, 12, 12),
  targets: [
    for (final (i, status) in statuses.indexed)
      PostTarget(
        platform: PlatformId.values[i],
        accountId: 'acc-$i',
        scheduledAt: DateTime(2026, 12, 12, 19),
        status: status,
      ),
  ],
);

void main() {
  test('a draft keeps its video: it may be scheduled later', () {
    expect(videosStillNeeded([_post('v1', [], isDraft: true)]), {'v1'});
  });

  test('a post still scheduled or waiting for the creator keeps it', () {
    expect(
      videosStillNeeded([
        _post('v1', [TargetStatus.published, TargetStatus.scheduled]),
        _post('v2', [TargetStatus.awaitingUser]),
      ]),
      {'v1', 'v2'},
    );
  });

  test('a finished post lets it go', () {
    expect(
      videosStillNeeded([
        _post('v1', [TargetStatus.published, TargetStatus.removed]),
        _post('v2', [TargetStatus.failed]),
      ]),
      isEmpty,
    );
  });

  test("framesStillNeeded: every frame of every post's video, drafts too", () {
    VideoFrame frame(String url) => VideoFrame(at: Duration.zero, url: url);
    final published = _post('v1', [TargetStatus.published]);
    final draft = _post('v2', [], isDraft: true);

    expect(
      framesStillNeeded([
        published.copyWith(
          video: published.video.copyWith(
            frames: [
              frame('https://s/f/v1/0.jpg'),
              frame('https://s/f/v1/1.jpg'),
            ],
          ),
        ),
        draft.copyWith(
          video: draft.video.copyWith(frames: [frame('https://s/f/v2/0.jpg')]),
        ),
      ]),
      {'https://s/f/v1/0.jpg', 'https://s/f/v1/1.jpg', 'https://s/f/v2/0.jpg'},
    );
  });
}

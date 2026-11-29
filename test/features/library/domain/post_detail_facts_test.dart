import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/library/domain/post_detail_facts.dart';

final _nine = DateTime(2026, 11, 12, 9);
final _half = DateTime(2026, 11, 12, 13, 30);
final _seven = DateTime(2026, 11, 12, 19);

Post _post(List<PostTarget> targets) => Post(
  id: 'p',
  video: const VideoAsset(
    id: 'v',
    fileName: 'v.mp4',
    duration: Duration(seconds: 10),
    sizeBytes: 1,
    width: 1080,
    height: 1920,
  ),
  caption: 'p',
  targets: targets,
  isDraft: false,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  group('postHeaderTime', () {
    test('published: when it went out', () {
      expect(
        postHeaderTime(
          _post([
            PostTarget(
              platform: PlatformId.youtube,
              scheduledAt: _nine,
              status: TargetStatus.published,
            ),
          ]),
        ),
        _nine,
      );
    });

    test('failed: when the failed platform was due', () {
      expect(
        postHeaderTime(
          _post([
            PostTarget(
              platform: PlatformId.youtube,
              scheduledAt: _nine,
              status: TargetStatus.published,
            ),
            PostTarget(
              platform: PlatformId.tiktok,
              scheduledAt: _half,
              status: TargetStatus.failed,
            ),
          ]),
        ),
        _half,
      );
    });

    test('scheduled: the next time; none without a time', () {
      expect(
        postHeaderTime(
          _post([
            PostTarget(
              platform: PlatformId.youtube,
              scheduledAt: _seven,
              status: TargetStatus.scheduled,
            ),
          ]),
        ),
        _seven,
      );
      expect(
        postHeaderTime(
          _post([
            const PostTarget(
              platform: PlatformId.youtube,
              status: TargetStatus.scheduled,
            ),
          ]),
        ),
        isNull,
      );
    });
  });

  group('firstFailedTarget', () {
    test('is the first failed platform, if any', () {
      const failed = PostTarget(
        platform: PlatformId.tiktok,
        status: TargetStatus.failed,
      );
      expect(
        firstFailedTarget(
          _post(const [
            PostTarget(
              platform: PlatformId.youtube,
              status: TargetStatus.published,
            ),
            failed,
          ]),
        ),
        failed,
      );
      expect(
        firstFailedTarget(
          _post(const [
            PostTarget(
              platform: PlatformId.youtube,
              status: TargetStatus.published,
            ),
          ]),
        ),
        isNull,
      );
    });
  });

  group('totalsToShow', () {
    final stats = PostStats(
      views: 10,
      likes: 2,
      comments: 1,
      refreshedAt: DateTime(2026),
    );
    final published = _post([
      PostTarget(
        platform: PlatformId.youtube,
        status: TargetStatus.published,
        stats: stats,
      ),
    ]);

    test('a published post with statistics, on a plan that has them', () {
      expect(totalsToShow(published, showsStatistics: true), stats);
    });

    test('none on a plan without statistics', () {
      expect(totalsToShow(published, showsStatistics: false), isNull);
    });

    test('none before the post is fully published', () {
      final partly = _post([
        PostTarget(
          platform: PlatformId.youtube,
          status: TargetStatus.published,
          stats: stats,
        ),
        const PostTarget(
          platform: PlatformId.tiktok,
          status: TargetStatus.failed,
        ),
      ]);
      expect(totalsToShow(partly, showsStatistics: true), isNull);
    });
  });

  test('needsReconnect only for an expired sign-in', () {
    PostTarget failedFor(TargetFailureReason reason) => PostTarget(
      platform: PlatformId.tiktok,
      status: TargetStatus.failed,
      failureReason: reason,
    );
    expect(
      needsReconnect(failedFor(TargetFailureReason.signInExpired)),
      isTrue,
    );
    expect(needsReconnect(failedFor(TargetFailureReason.network)), isFalse);
  });
}

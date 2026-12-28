import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/fake/fixtures/fixture_accounts.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/library/domain/deletion_plan.dart';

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

PostTarget _posted(PlatformId platform, String accountId) => PostTarget(
  platform: platform,
  accountId: accountId,
  status: TargetStatus.published,
  url: Uri.parse('https://example.com/${platform.name}'),
);

DeletionStep _step(PlatformId platform, DeletionOutcome outcome) =>
    DeletionStep(
      platform: platform,
      method: capabilityOf(platform).deleteMethod,
      outcome: outcome,
    );

void main() {
  group('deletionPlanFor', () {
    test('each platform the post is on, with how it is deleted', () {
      expect(
        deletionPlanFor(
          _post([
            _posted(PlatformId.youtube, FixtureIds.youtubeAccount),
            _posted(PlatformId.instagram, FixtureIds.instagramAccount),
            const PostTarget(
              platform: PlatformId.facebook,
              status: TargetStatus.removed,
            ),
          ]),
          fixtureAccounts(DateTime(2026)),
        ),
        [
          (platform: PlatformId.youtube, method: DeleteMethod.automatic),
          // Added without signing in.
          (platform: PlatformId.instagram, method: DeleteMethod.assisted),
        ],
      );
    });

    test('what is not posted yet asks nothing of the creator', () {
      expect(
        deletionPlanFor(
          _post(const [
            PostTarget(
              platform: PlatformId.tiktok,
              accountId: FixtureIds.tiktokAccount,
              status: TargetStatus.scheduled,
            ),
          ]),
          fixtureAccounts(DateTime(2026)),
        ),
        [(platform: PlatformId.tiktok, method: DeleteMethod.automatic)],
      );
    });
  });

  group('summarizeDeletion', () {
    test('running while any step is pending', () {
      final summary = summarizeDeletion([
        _step(PlatformId.youtube, DeletionOutcome.removed),
        _step(PlatformId.tiktok, DeletionOutcome.pending),
      ]);
      expect(summary.isRunning, isTrue);
      expect(summary.total, 2);
    });

    test('counts removed steps and the ones that need the creator', () {
      final summary = summarizeDeletion([
        _step(PlatformId.youtube, DeletionOutcome.removed),
        _step(PlatformId.instagram, DeletionOutcome.awaitingUser),
        _step(PlatformId.tiktok, DeletionOutcome.awaitingUser),
        _step(PlatformId.facebook, DeletionOutcome.failed),
      ]);
      expect(summary.isRunning, isFalse);
      expect(summary.removed, 1);
      expect(summary.needsAttention, 3);
      expect(summary.isComplete, isFalse);
    });

    test('complete once everything is removed', () {
      final summary = summarizeDeletion([
        _step(PlatformId.youtube, DeletionOutcome.removed),
      ]);
      expect(summary.isComplete, isTrue);
      expect(summary.needsAttention, 0);
    });
  });
}

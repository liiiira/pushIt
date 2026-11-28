import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/domain/assisted_reminders.dart';

Post _post(String id, List<PostTarget> targets) => Post(
  id: id,
  video: const VideoAsset(
    id: 'v',
    fileName: 'v.mp4',
    duration: Duration(seconds: 52),
    sizeBytes: 1,
    width: 1080,
    height: 1920,
  ),
  caption: 'Behind the desk\nWhere every edit happens.',
  targets: targets,
  isDraft: false,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

PostTarget _target(PlatformId platform, TargetStatus status) =>
    PostTarget(platform: platform, status: status);

void main() {
  group('newReminders', () {
    final scheduled = _post('p1', [
      _target(PlatformId.instagram, TargetStatus.scheduled),
      _target(PlatformId.youtube, TargetStatus.scheduled),
    ]);
    final waiting = _post('p1', [
      _target(PlatformId.instagram, TargetStatus.awaitingUser),
      _target(PlatformId.youtube, TargetStatus.scheduled),
    ]);

    test('a target that starts waiting for the creator is a reminder', () {
      expect(newReminders([scheduled], [waiting]), const [
        AssistedReminder(
          postId: 'p1',
          platform: PlatformId.instagram,
          postTitle: 'Behind the desk',
        ),
      ]);
    });

    test('a target already waiting is not reminded again', () {
      expect(newReminders([waiting], [waiting]), isEmpty);
    });

    test('a new post that is already waiting is a reminder', () {
      expect(newReminders(const [], [waiting]), hasLength(1));
    });

    test('drafts never remind', () {
      expect(
        newReminders(const [], [waiting.copyWith(isDraft: true)]),
        isEmpty,
      );
    });
  });

  group('endedReminders', () {
    final waiting = _post('p1', [
      _target(PlatformId.instagram, TargetStatus.awaitingUser),
    ]);
    final posted = _post('p1', [
      _target(PlatformId.instagram, TargetStatus.published),
    ]);

    test('a target that stops waiting ends its reminder', () {
      final ended = endedReminders([waiting], [posted]);
      expect(ended.single.payload, 'p1|instagram');
    });

    test('a target still waiting goes on', () {
      expect(endedReminders([waiting], [waiting]), isEmpty);
    });

    test('a deleted post ends its reminders', () {
      expect(endedReminders([waiting], const []), hasLength(1));
    });
  });

  group('payload', () {
    const reminder = AssistedReminder(
      postId: 'post-behind-the-desk',
      platform: PlatformId.instagram,
      postTitle: 'Behind the desk',
    );

    test('carries the post and the platform', () {
      final target = reminderTargetOf(reminder.payload);
      expect(target?.postId, 'post-behind-the-desk');
      expect(target?.platform, PlatformId.instagram);
    });

    test('anything else is ignored', () {
      expect(reminderTargetOf(null), isNull);
      expect(reminderTargetOf(''), isNull);
      expect(reminderTargetOf('p1|myspace'), isNull);
      expect(reminderTargetOf('no-separator'), isNull);
    });

    test('ids are stable and positive', () {
      expect(reminder.notificationId, reminder.notificationId);
      expect(reminder.notificationId, greaterThanOrEqualTo(0));
    });
  });
}

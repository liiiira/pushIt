import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/data/remote/post_json.dart';
import 'package:pushit/domain/domain.dart';

import 'contract_cases.dart';

List<JsonMap> _list(String fileName) => (jsonDecode(
  File('docs/api/examples/$fileName').readAsStringSync(),
) as List<Object?>).cast();

void main() {
  test('posts_get.json: a failed post with statistics', () {
    final post = postFromJson(contractExample('posts_get.json'));

    expect(post.status, PostStatus.partiallyFailed);
    expect(post.updatedAt, DateTime.utc(2026, 11, 12, 8, 2).toLocal());
    expect(post.updatedAt.isUtc, isFalse);
    expect(post.video.duration, const Duration(seconds: 38));
    final [youtube, tiktok] = post.targets;
    expect(youtube.url, Uri.parse('https://www.youtube.com/shorts/example'));
    expect(youtube.stats!.views, 5120);
    expect(tiktok.failureReason, TargetFailureReason.signInExpired);
    expect(tiktok.stats, isNull);
  });

  test('posts_get.json: the video has its frames, in time order', () {
    final video = postFromJson(contractExample('posts_get.json')).video;

    expect(video.frames.map((frame) => frame.at.inSeconds), [
      0,
      6,
      12,
      19,
      25,
      31,
    ]);
    expect(
      video.frames.first.url,
      'https://storage.example.com/frames/d3b5c7e9-5555-4e6f-8a7b-5c4d3e2f1a0b/0.jpg?signature=example',
    );
  });

  test('a post cached before videos had frames has none', () {
    final json = contractExample('posts_get.json');
    final video = {...json['video']! as JsonMap}..remove('frames');

    expect(postFromJson({...json, 'video': video}).video.frames, isEmpty);
  });

  test('posts_schedule.json: a scheduled post', () {
    final post = postFromJson(contractExample('posts_schedule.json'));

    expect(post.status, PostStatus.scheduled);
    expect(post.title, 'Studio tour, part 2');
    expect(post.coverAt, const Duration(seconds: 17));
    expect(post.tiktok!.privacy, TikTokPrivacy.everyone);
    expect(post.nextScheduledAt, DateTime.utc(2026, 11, 12, 18).toLocal());
  });

  test('drafts_save.json: a draft without a time', () {
    final draft = postFromJson(contractExample('drafts_save.json'));

    expect(draft.status, PostStatus.draft);
    expect(draft.targets.single.scheduledAt, isNull);
    expect(draft.tiktok, isNull);
  });

  test('every other post example decodes', () {
    for (final name in ['posts_reschedule', 'posts_retry']) {
      expect(postFromJson(contractExample('$name.json')).targets, isNotEmpty);
    }
  });

  test('posts_edit.json and posts_deletion.json', () {
    expect(_list('posts_edit.json').map(editResultFromJson), const [
      EditResult(platform: PlatformId.youtube, outcome: EditOutcome.applied),
      EditResult(
        platform: PlatformId.tiktok,
        outcome: EditOutcome.notSupported,
      ),
    ]);
    expect(
      _list('posts_deletion.json')
          .map(deletionStepFromJson)
          .map((step) => (step.platform, step.method, step.outcome)),
      const [
        (PlatformId.youtube, DeleteMethod.automatic, DeletionOutcome.removed),
        (
          PlatformId.tiktok,
          DeleteMethod.assisted,
          DeletionOutcome.awaitingUser,
        ),
        (PlatformId.facebook, DeleteMethod.automatic, DeletionOutcome.pending),
      ],
    );
  });
}

import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/domain/domain.dart';

/// `docs/api/examples/uploads_complete.json`. Posts cached by an app
/// version from before frames existed have no `frames`.
VideoAsset videoFromJson(JsonMap json) => VideoAsset(
  id: json.string('id'),
  fileName: json.string('file_name'),
  duration: json.milliseconds('duration_ms'),
  sizeBytes: json.integer('size_bytes'),
  width: json.integer('width'),
  height: json.integer('height'),
  frames: [
    if (json.containsKey('frames'))
      for (final frame in json.objects('frames'))
        VideoFrame(at: frame.milliseconds('at_ms'), url: frame.string('url')),
  ],
);

/// A post or draft (docs/API.md §4.6), `docs/api/examples/posts_get.json`.
Post postFromJson(JsonMap json) => Post(
  id: json.string('id'),
  video: videoFromJson(json.object('video')),
  // A post kept from before 0.3.6 has no title of its own.
  givenTitle: json.stringOrNull('title') ?? '',
  caption: json.string('caption'),
  copies: [
    for (final copy in json.objects('copies'))
      PlatformCopy(
        platform: copy.named('platform', PlatformId.values),
        title: copy.stringOrNull('title'),
        text: copy.string('text'),
      ),
  ],
  coverAt: json.milliseconds('cover_at_ms'),
  tiktok: json['tiktok'] == null
      ? null
      : _tiktokFromJson(json.object('tiktok')),
  targets: json.objects('targets').map(_targetFromJson).toList(),
  isDraft: json.boolean('is_draft'),
  createdAt: json.time('created_at'),
  updatedAt: json.time('updated_at'),
);

PostTarget _targetFromJson(JsonMap json) {
  final url = json.stringOrNull('url');
  final platform = json.named('platform', PlatformId.values);
  return PostTarget(
    platform: platform,
    accountId: json.stringOrNull('account_id'),
    scheduledAt: json.timeOrNull('scheduled_at'),
    status: json.named('status', TargetStatus.values),
    url: url == null ? null : Uri.parse(url),
    stats: json['stats'] == null
        ? null
        : _statsFromJson(json.object('stats'), platform),
    failureReason: json['failure_reason'] == null
        ? null
        : json.named('failure_reason', TargetFailureReason.values),
  );
}

PostStats _statsFromJson(JsonMap json, PlatformId platform) => PostStats(
  views: givesViews(platform) ? json.integer('views') : null,
  likes: json.integer('likes'),
  comments: json.integer('comments'),
  refreshedAt: json.time('refreshed_at'),
);

TikTokSettings _tiktokFromJson(JsonMap json) => TikTokSettings(
  privacy: json['privacy'] == null
      ? null
      : json.named('privacy', TikTokPrivacy.values),
  allowComments: json.boolean('allow_comments'),
  allowDuet: json.boolean('allow_duet'),
  allowStitch: json.boolean('allow_stitch'),
  isCommercial: json.boolean('is_commercial'),
  yourBrand: json.boolean('your_brand'),
  brandedContent: json.boolean('branded_content'),
);

/// One item of `docs/api/examples/posts_edit.json`.
EditResult editResultFromJson(JsonMap json) => EditResult(
  platform: json.named('platform', PlatformId.values),
  outcome: json.named('outcome', EditOutcome.values),
);

/// One item of `docs/api/examples/posts_deletion.json`.
DeletionStep deletionStepFromJson(JsonMap json) => DeletionStep(
  platform: json.named('platform', PlatformId.values),
  method: json.named('method', DeleteMethod.values),
  outcome: json.named('outcome', DeletionOutcome.values),
);

/// A draft as the API takes it (docs/API.md §4.6).
JsonMap draftToJson(PostDraft draft) {
  final schedule = draft.schedule;
  final tiktok = draft.tiktok;
  return {
    'video_id': draft.video?.id,
    'title': draft.title,
    'caption': draft.caption,
    'platforms': [
      for (final platform in PlatformId.values)
        if (draft.platforms.contains(platform)) platform.name,
    ],
    'copies': [
      for (final copy in draft.copies)
        {
          'platform': copy.platform.name,
          'title': copy.title,
          'text': copy.text,
        },
    ],
    'cover_at_ms': draft.coverAt.inMilliseconds,
    'tiktok': {
      'privacy': tiktok.privacy?.name,
      'allow_comments': tiktok.allowComments,
      'allow_duet': tiktok.allowDuet,
      'allow_stitch': tiktok.allowStitch,
      'is_commercial': tiktok.isCommercial,
      'your_brand': tiktok.yourBrand,
      'branded_content': tiktok.brandedContent,
    },
    'schedule': schedule == null ? null : scheduleToJson(schedule),
  };
}

JsonMap scheduleToJson(ScheduleChoice choice) => switch (choice) {
  SameTime(:final at) => {'same_time': utcIso(at)},
  PerPlatform(:final times) => {
    'per_platform': {
      for (final MapEntry(:key, :value) in times.entries)
        key.name: utcIso(value),
    },
  },
};

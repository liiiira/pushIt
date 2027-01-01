// Runs the shared rule cases of docs/api/cases against lib/domain/rules. The
// backend runs the same files (docs/API.md §5), so a rule that drifts on one
// side fails that side's tests.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/domain/composer_rules.dart';

typedef _Json = Map<String, dynamic>;

List<_Json> _cases(String file) {
  final json =
      jsonDecode(File('docs/api/cases/$file.json').readAsStringSync()) as _Json;
  return (json['cases'] as List<dynamic>).cast<_Json>();
}

void _forEachCase(String file, void Function(_Json json) body) {
  group(file, () {
    for (final json in _cases(file)) {
      test(json['name'] as String, () => body(json));
    }
  });
}

PlatformId _platform(Object? name) => PlatformId.values.byName(name! as String);

Set<PlatformId> _platforms(Object? names) =>
    (names! as List<dynamic>).map(_platform).toSet();

List<PostTarget> _targets(Object? statuses) => [
  for (final (index, name) in (statuses! as List<dynamic>).indexed)
    PostTarget(
      platform: PlatformId.values[index],
      status: TargetStatus.values.byName(name as String),
    ),
];

List<PlatformCopy> _copies(Object? json) => [
  for (final copy in (json as List<dynamic>? ?? const []).cast<_Json>())
    PlatformCopy(
      platform: _platform(copy['platform']),
      text: copy['text'] as String,
    ),
];

VideoAsset? _video(_Json? json) => json == null
    ? null
    : VideoAsset(
        id: 'v',
        fileName: 'v.mp4',
        duration: Duration(milliseconds: json['duration_ms'] as int),
        sizeBytes: json['size_bytes'] as int,
        width: 1080,
        height: 1920,
      );

ScheduleChoice _schedule(_Json json) {
  final sameTime = json['same_time'] as String?;
  if (sameTime != null) return SameTime(DateTime.parse(sameTime));
  return PerPlatform({
    for (final MapEntry(:key, :value)
        in (json['per_platform'] as _Json).entries)
      _platform(key): DateTime.parse(value as String),
  });
}

_Json _issueJson(PlatformCheckIssue issue) => switch (issue) {
  FileTooLarge(:final limitBytes, :final actualBytes) => {
    'type': 'fileTooLarge',
    'limit_bytes': limitBytes,
    'actual_bytes': actualBytes,
  },
  NotConnected(:final platform) => {
    'type': 'notConnected',
    'platform': platform.name,
  },
  PrivacyNotChosen() => {'type': 'privacyNotChosen'},
  DurationTooLong(:final platform, :final limit, :final actual) => {
    'type': 'durationTooLong',
    'platform': platform.name,
    'limit_ms': limit.inMilliseconds,
    'actual_ms': actual.inMilliseconds,
  },
  CaptionTooLong(:final platform, :final limit, :final actual) => {
    'type': 'captionTooLong',
    'platform': platform.name,
    'limit': limit,
    'actual': actual,
  },
  PaidPlanRequired(:final platform) => {
    'type': 'paidPlanRequired',
    'platform': platform.name,
  },
};

void main() {
  _forEachCase('platform_check', (json) {
    final privacy = json['tiktok_privacy'] as String?;
    final issues = const CheckPlatforms()(
      PostDraft(
        video: _video(json['video'] as _Json?),
        caption: json['caption'] as String? ?? '',
        copies: _copies(json['copies']),
        platforms: _platforms(json['platforms']),
        tiktok: TikTokSettings(
          privacy: privacy == null
              ? null
              : TikTokPrivacy.values.byName(privacy),
        ),
      ),
      [
        for (final account in (json['accounts'] as List<dynamic>).cast<_Json>())
          ConnectedAccount(
            id: 'acc',
            platform: _platform(account['platform']),
            handle: '@me',
            label: 'Me',
            accountType: 'creator',
            mode: AccountMode.automatic,
            health: AccountHealth.values.byName(account['health'] as String),
          ),
      ],
      planFor(PlanTier.values.byName(json['plan'] as String)),
    );
    expect(issues.map(_issueJson), json['issues']);
  });

  _forEachCase('schedule_check', (json) {
    final problem = validateSchedule(
      _schedule(json['schedule'] as _Json),
      platforms: _platforms(json['platforms']),
      now: DateTime.parse(json['now'] as String),
    );
    expect(problem?.name, json['problem']);
  });

  _forEachCase('reschedule_check', (json) {
    final post = Post(
      id: 'p',
      video: _video(const {'duration_ms': 1000, 'size_bytes': 1})!,
      caption: '',
      targets: _targets(json['targets']),
      isDraft: json['is_draft'] as bool,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    expect(canReschedule(post), json['can_reschedule']);
  });

  _forEachCase('post_status', (json) {
    final status = derivePostStatus(
      isDraft: json['is_draft'] as bool,
      targets: _targets(json['targets']),
    );
    expect(status.name, json['status']);
  });

  _forEachCase('capabilities', (json) {
    final platform = _platform(json['name']);
    final capability = capabilityOf(platform);
    expect({
      'name': platform.name,
      'publish_method': capability.publishMethod.name,
      'delete_method': capability.deleteMethod.name,
      'editable_fields': [
        for (final field in EditableField.values)
          if (capability.editableFields.contains(field)) field.name,
      ],
      'requires_paid_plan': capability.requiresPaidPlan,
    }, json);
  });

  _forEachCase('video_limits', (json) {
    expect(maxVideoSizeBytes, json['max_size_bytes']);
    expect(
      maxDurationFor(_platform(json['name'])).inMilliseconds,
      json['max_duration_ms'],
    );
  });

  _forEachCase('caption_limits', (json) {
    expect(
      maxCaptionLengthFor(_platform(json['name'])),
      json['max_caption_length'],
    );
  });

  _forEachCase('edited_caption', (json) {
    final now = DateTime(2026);
    final post = Post(
      id: 'p',
      video: _video({'duration_ms': 1000, 'size_bytes': 1})!,
      caption: 'Before',
      copies: _copies(json['copies']),
      targets: [
        for (final target in (json['targets'] as List<dynamic>).cast<_Json>())
          PostTarget(
            platform: _platform(target['platform']),
            status: TargetStatus.values.byName(target['status'] as String),
          ),
      ],
      isDraft: false,
      createdAt: now,
      updatedAt: now,
    );
    final issues = editedCaptionIssues(post, json['caption'] as String);
    expect([
      for (final CaptionTooLong(:platform, :limit, :actual) in issues)
        {'platform': platform.name, 'limit': limit, 'actual': actual},
    ], json['issues']);
  });

  _forEachCase('cover_frames', (json) {
    expect(
      coverFrames(Duration(milliseconds: json['duration_ms'] as int))
          .map((at) => at.inMilliseconds),
      json['frames_ms'],
    );
  });

  test('capabilities and limits cover every platform, in order', () {
    final names = PlatformId.values.map((p) => p.name);
    expect(_cases('capabilities').map((c) => c['name']), names);
    expect(_cases('video_limits').map((c) => c['name']), names);
    expect(_cases('caption_limits').map((c) => c['name']), names);
  });
}

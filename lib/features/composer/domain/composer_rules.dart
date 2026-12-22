import 'package:pushit/domain/domain.dart';

/// The platforms with at least one connected account, in [PlatformId]
/// order (D4's logo row).
List<PlatformId> connectedPlatforms(List<ConnectedAccount> accounts) {
  final connected = {for (final account in accounts) account.platform};
  return List.unmodifiable(PlatformId.values.where(connected.contains));
}

/// What a new post starts with: every connected platform the video fits,
/// and X only on plans that include it.
Set<PlatformId> defaultPlatforms(
  List<ConnectedAccount> accounts,
  VideoAsset video,
  Plan plan,
) => Set.unmodifiable(
  connectedPlatforms(accounts).where(
    (platform) =>
        video.duration <= maxDurationFor(platform) &&
        (!capabilityOf(platform).requiresPaidPlan || plan.hasX),
  ),
);

/// The connected platforms the video is too long for (D4's warning).
List<DurationTooLong> durationWarnings(
  List<ConnectedAccount> accounts,
  VideoAsset video,
) => List.unmodifiable([
  for (final platform in connectedPlatforms(accounts))
    if (video.duration > maxDurationFor(platform))
      DurationTooLong(
        platform: platform,
        limit: maxDurationFor(platform),
        actual: video.duration,
      ),
]);

/// The cover choices of D6: [count] frames spread evenly from the start,
/// in whole seconds, without repeats.
List<Duration> coverFrames(Duration duration, {int count = 6}) {
  final seconds = duration.inSeconds;
  return List.unmodifiable(
    {for (var i = 0; i < count; i++) Duration(seconds: seconds * i ~/ count)}
        .toList(),
  );
}

/// Whether D4 still needs a title: YouTube is selected and it has none.
/// Schedule waits until it has. Without YouTube the title is optional.
bool needsTitle(PostDraft draft) =>
    draft.platforms.contains(PlatformId.youtube) && draft.title.trim().isEmpty;

/// How many platforms have their own text (D4's "Text per platform" row).
/// A copy that still holds the main caption is not one.
int ownTexts(PostDraft draft) =>
    draft.copies.where((copy) => copy.text != draft.caption).length;

/// The creator's TikTok choices that the account still allows: a privacy it
/// no longer offers is cleared, so the creator chooses again (D8 says so),
/// and what the account turned off in TikTok is off.
TikTokSettings tiktokSettingsWithin(
  TikTokSettings settings,
  TikTokCreator creator,
) => settings.copyWith(
  privacy: creator.privacyOptions.contains(settings.privacy)
      ? null
      : () => null,
  allowComments: settings.allowComments && !creator.commentsOff,
  allowDuet: settings.allowDuet && !creator.duetOff,
  allowStitch: settings.allowStitch && !creator.stitchOff,
  brandedContent:
      settings.brandedContent &&
      creator.privacyOptions.any((p) => p != TikTokPrivacy.onlyMe),
);

/// Whether pushIt itself posts [post] to TikTok, which then takes a few
/// minutes to show it (D13 says so, as TikTok asks).
bool postsToTikTok(Post post, List<ConnectedAccount> accounts) =>
    post.targets.any((t) => t.platform == PlatformId.tiktok) &&
    !isAssistedOn(PlatformId.tiktok, accounts);

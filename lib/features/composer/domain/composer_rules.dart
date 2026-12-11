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

/// Whether pushIt reminds the creator to post on [platform] (D13): the
/// connected account's mode, or the platform's own method without one.
bool isAssistedOn(PlatformId platform, List<ConnectedAccount> accounts) =>
    (accounts.where((a) => a.platform == platform).firstOrNull?.mode ??
        capabilityOf(platform).publishMethod) ==
    AccountMode.assisted;

/// The most a YouTube title holds.
const maxTitleLength = 100;

/// The post's title (D4): YouTube's own, kept in its copy as `Post.title`
/// reads it; empty without one.
String titleOf(PostDraft draft) =>
    draft.copies
        .where((copy) => copy.platform == PlatformId.youtube)
        .firstOrNull
        ?.title ??
    '';

/// Whether D4 still needs a title: YouTube is selected and it has none.
/// Schedule waits until it has.
bool needsTitle(PostDraft draft) =>
    draft.platforms.contains(PlatformId.youtube) &&
    titleOf(draft).trim().isEmpty;

/// How many platforms have their own text (D4's "Text per platform" row).
/// A copy that only holds YouTube's title is not one.
int ownTexts(PostDraft draft) =>
    draft.copies.where((copy) => copy.text != draft.caption).length;

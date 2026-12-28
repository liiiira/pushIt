part of 'composer_cubit.dart';

/// Where scheduling stands (D8 → D13).
enum Submission { idle, submitting, scheduled, limitReached, failed }

final class ComposerState extends Equatable {
  const new({
    this.draft = const PostDraft(),
    this.draftId,
    this.uploadItem,
    this.upload,
    this.isPausedByCreator = false,
    this.accounts = const [],
    this.plan = freePlan,
    this.hasPlatformChoice = false,
    this.usage,
    this.submission = Submission.idle,
    this.scheduledPost,
    this.reconnectFailure,
    this.tiktokCreator,
    this.tiktokCreatorStatus = ViewStatus.initial,
  });

  final PostDraft draft;

  /// The saved draft this post continues, if any.
  final String? draftId;

  /// The gallery video being uploaded.
  final GalleryItem? uploadItem;

  /// `null` before a video is picked.
  final UploadProgress? upload;

  /// The creator paused the upload (D2's Pause): it waits for them, even
  /// once the connection is back (D3).
  final bool isPausedByCreator;

  /// The connected accounts (D4's platforms).
  final List<ConnectedAccount> accounts;
  final Plan plan;

  /// Whether the creator chose the platforms (or resumed a draft that
  /// has them): defaults no longer apply.
  final bool hasPlatformChoice;

  /// This month's usage, for the limit-reached sheet (H3).
  final Usage? usage;
  final Submission submission;

  /// The post once scheduled (D13).
  final Post? scheduledPost;

  /// Why the last reconnect from D8 failed; shown once.
  final AppFailure? reconnectFailure;

  /// What the TikTok account may post (D7), read when D7 opens.
  final TikTokCreator? tiktokCreator;

  /// Reading [tiktokCreator]: `initial` when there is nothing to read, as
  /// with an assisted TikTok account.
  final ViewStatus tiktokCreatorStatus;

  /// Whether D7's choices wait: what the account allows isn't known until
  /// TikTok answers, or answers a retry.
  bool get awaitsTikTokOptions =>
      tiktokCreatorStatus == ViewStatus.loading ||
      tiktokCreatorStatus == ViewStatus.failure;

  /// The platform check (D8).
  List<PlatformCheckIssue> get issues =>
      const CheckPlatforms()(draft, accounts, plan);

  /// The selected platforms without a problem.
  Set<PlatformId> get readyPlatforms {
    final issues = this.issues;
    if (issues.any((issue) => issue is FileTooLarge)) return const {};
    final blocked = issues.map(platformOfIssue).nonNulls.toSet();
    return Set.unmodifiable(draft.platforms.difference(blocked));
  }

  /// Whether D8 must ask When first: no time yet, or a time that is no
  /// longer in the future for the ready platforms.
  bool needsScheduleAt(DateTime now) {
    final schedule = draft.schedule;
    return schedule == null ||
        validateSchedule(schedule, platforms: readyPlatforms, now: now) != null;
  }

  ComposerState copyWith({
    PostDraft? draft,
    String? Function()? draftId,
    GalleryItem? Function()? uploadItem,
    UploadProgress? Function()? upload,
    bool? isPausedByCreator,
    List<ConnectedAccount>? accounts,
    Plan? plan,
    bool? hasPlatformChoice,
    Usage? usage,
    Submission? submission,
    Post? Function()? scheduledPost,
    AppFailure? Function()? reconnectFailure,
    TikTokCreator? Function()? tiktokCreator,
    ViewStatus? tiktokCreatorStatus,
  }) => ComposerState(
    draft: draft ?? this.draft,
    draftId: draftId != null ? draftId() : this.draftId,
    uploadItem: uploadItem != null ? uploadItem() : this.uploadItem,
    upload: upload != null ? upload() : this.upload,
    isPausedByCreator: isPausedByCreator ?? this.isPausedByCreator,
    accounts: accounts != null ? List.unmodifiable(accounts) : this.accounts,
    plan: plan ?? this.plan,
    hasPlatformChoice: hasPlatformChoice ?? this.hasPlatformChoice,
    usage: usage ?? this.usage,
    submission: submission ?? this.submission,
    scheduledPost: scheduledPost != null ? scheduledPost() : this.scheduledPost,
    reconnectFailure: reconnectFailure != null
        ? reconnectFailure()
        : this.reconnectFailure,
    tiktokCreator: tiktokCreator != null ? tiktokCreator() : this.tiktokCreator,
    tiktokCreatorStatus: tiktokCreatorStatus ?? this.tiktokCreatorStatus,
  );

  @override
  List<Object?> get props => [
    draft,
    draftId,
    uploadItem,
    upload,
    isPausedByCreator,
    accounts,
    plan,
    hasPlatformChoice,
    usage,
    submission,
    scheduledPost,
    reconnectFailure,
    tiktokCreator,
    tiktokCreatorStatus,
  ];
}

import 'package:pushit/domain/domain.dart';

/// The time the post detail header shows (F3, F4): when it failed, went
/// out, or goes out next.
DateTime? postHeaderTime(Post post) {
  DateTime? firstOf(Iterable<PostTarget> targets) =>
      targets.map((t) => t.scheduledAt).nonNulls.firstOrNull;

  return switch (post.status) {
    PostStatus.failed || PostStatus.partiallyFailed => firstOf(
      post.targets.where((t) => t.status == TargetStatus.failed),
    ),
    PostStatus.scheduled || PostStatus.draft => post.nextScheduledAt,
    PostStatus.published || PostStatus.publishing => firstOf(post.targets),
  };
}

/// The first platform that failed, for F4's card; `null` when none did.
PostTarget? firstFailedTarget(Post post) =>
    post.targets.where((t) => t.status == TargetStatus.failed).firstOrNull;

/// The totals F3 shows with "Statistics refreshed": only for a published
/// post that has statistics, on a plan that shows them.
PostStats? totalsToShow(Post post, {required bool showsStatistics}) =>
    showsStatistics && post.status == PostStatus.published ? post.totals : null;

/// Whether retrying [target] must reconnect its account first (F3, F4).
bool needsReconnect(PostTarget target) =>
    target.failureReason == TargetFailureReason.signInExpired;

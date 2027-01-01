part of 'edit_everywhere_cubit.dart';

final class EditEverywhereState extends Equatable {
  const new({
    this.status = ViewStatus.initial,
    this.post,
    this.title = '',
    this.caption = '',
    this.isSubmitting = false,
    this.results,
    this.failure,
    this.actionFailure,
  });

  final ViewStatus status;

  /// The post as loaded, to compare the edits against.
  final Post? post;
  final String title;
  final String caption;
  final bool isSubmitting;

  /// Set once the edit was applied; the view then closes.
  final List<EditResult>? results;
  final AppFailure? failure;
  final AppFailure? actionFailure;

  List<EditPlanRow> get plan {
    final post = this.post;
    return post == null ? const [] : editPlanFor(post);
  }

  /// The title the post has, as the field starts: empty without one, not
  /// the caption's first line that lists show.
  String get savedTitle {
    final post = this.post;
    return post == null ? '' : draftFromPost(post).title;
  }

  /// Every post has a title, whatever its platforms; only YouTube gets it.
  bool get isTitleEdited => post != null && title != savedTitle;

  bool get hasChanges {
    final post = this.post;
    return post != null && (isTitleEdited || caption != post.caption);
  }

  /// As on D4: a post still on YouTube keeps a title.
  bool get needsTitle {
    final youtube = post?.targetFor(PlatformId.youtube);
    return youtube != null &&
        youtube.status != TargetStatus.removed &&
        title.trim().isEmpty;
  }

  /// The platforms the new description is too long for. One left as it was
  /// is not sent, so it has none.
  List<CaptionTooLong> get captionIssues {
    final post = this.post;
    if (post == null || caption == post.caption) return const [];
    return editedCaptionIssues(post, caption.trim());
  }

  /// How many platforms the edit reaches.
  int get reach => applicableCount(plan);

  /// Where no platform takes the edit, only the title, pushIt's own, can
  /// change: a new description would no longer match what is posted. A
  /// description can't be removed, but a post scheduled without one can
  /// still change its title.
  bool get canApply {
    final post = this.post;
    if (post == null || !hasChanges || isSubmitting || needsTitle) {
      return false;
    }
    if (caption.trim().isEmpty && caption != post.caption) return false;
    if (captionIssues.isNotEmpty) return false;
    return reach > 0 || caption == post.caption;
  }

  /// How many platforms took the edit, once [results] are in.
  int get appliedCount =>
      results?.where((r) => r.outcome == EditOutcome.applied).length ?? 0;

  EditEverywhereState copyWith({
    ViewStatus? status,
    Post? Function()? post,
    String? title,
    String? caption,
    bool? isSubmitting,
    List<EditResult>? Function()? results,
    AppFailure? Function()? failure,
    AppFailure? Function()? actionFailure,
  }) => EditEverywhereState(
    status: status ?? this.status,
    post: post != null ? post() : this.post,
    title: title ?? this.title,
    caption: caption ?? this.caption,
    isSubmitting: isSubmitting ?? this.isSubmitting,
    results: results != null ? results() : this.results,
    failure: failure != null ? failure() : this.failure,
    actionFailure: actionFailure != null ? actionFailure() : this.actionFailure,
  );

  @override
  List<Object?> get props => [
    status,
    post,
    title,
    caption,
    isSubmitting,
    results,
    failure,
    actionFailure,
  ];
}

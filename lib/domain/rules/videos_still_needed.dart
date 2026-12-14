import 'package:pushit/domain/entities/post.dart';
import 'package:pushit/domain/enums/target_status.dart';

/// The videos the phone keeps a copy of, for assisted posting (G2): a
/// draft's, which may be scheduled later, and a post's while a platform is
/// still scheduled or waiting for the creator.
Set<String> videosStillNeeded(List<Post> posts) => {
  for (final post in posts)
    if (post.isDraft ||
        post.targets.any(
          (target) =>
              target.status == TargetStatus.scheduled ||
              target.status == TargetStatus.awaitingUser,
        ))
      post.video.id,
};

/// The frames the phone keeps for thumbnails: every frame of every post's
/// video, drafts too (the cover shows in lists; D6 offers all of them).
Set<String> framesStillNeeded(List<Post> posts) => {
  for (final post in posts)
    for (final frame in post.video.frames) frame.url,
};

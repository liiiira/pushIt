import 'package:pushit/domain/entities/platform_check_issue.dart';
import 'package:pushit/domain/entities/post.dart';
import 'package:pushit/domain/entities/post_target.dart';
import 'package:pushit/domain/enums/platform_id.dart';
import 'package:pushit/domain/enums/target_status.dart';
import 'package:pushit/domain/rules/caption_limits.dart';
import 'package:pushit/domain/rules/platform_capabilities.dart';

/// F5, Edit everywhere: the platforms [caption], the new one of [post], is
/// too long for, in [PlatformId] order. An empty list means the edit can go.
List<CaptionTooLong> editedCaptionIssues(Post post, String caption) =>
    List.unmodifiable([
      for (final platform in PlatformId.values)
        if (post.targetFor(platform) case final target?)
          if (_takesCaption(post, target)) ?captionIssueFor(caption, platform),
    ]);

/// Not one removed, published where a caption can't be edited, or with its
/// own text. YouTube's own text is replaced.
bool _takesCaption(Post post, PostTarget target) {
  final platform = target.platform;
  if (platform != PlatformId.youtube && post.copyFor(platform) != null) {
    return false;
  }
  return switch (target.status) {
    TargetStatus.removed => false,
    TargetStatus.published || TargetStatus.processing => capabilityOf(
      platform,
    ).editableFields.contains(EditableField.caption),
    TargetStatus.scheduled ||
    TargetStatus.uploading ||
    TargetStatus.awaitingUser ||
    TargetStatus.failed => true,
  };
}

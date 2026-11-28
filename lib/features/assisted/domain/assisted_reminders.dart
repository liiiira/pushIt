import 'package:equatable/equatable.dart';
import 'package:pushit/domain/domain.dart';

/// G1: an assisted platform is waiting for the creator to post.
final class AssistedReminder extends Equatable {
  const new({
    required this.postId,
    required this.platform,
    required this.postTitle,
  });

  final String postId;
  final PlatformId platform;

  /// The post's title (creator data), for the notification text.
  final String postTitle;

  /// What the notification carries back when it is tapped.
  String get payload => '$postId$_separator${platform.name}';

  /// The same reminder always gets the same notification, so a repeat
  /// replaces it instead of stacking.
  int get notificationId => _fnv1a(payload);

  @override
  List<Object?> get props => [postId, platform, postTitle];
}

const String _separator = '|';

/// The post and platform a notification [payload] points at; `null` for
/// anything that is not a reminder payload.
({String postId, PlatformId platform})? reminderTargetOf(String? payload) {
  if (payload == null) return null;
  final cut = payload.lastIndexOf(_separator);
  if (cut <= 0) return null;
  final platform = PlatformId.values.asNameMap()[payload.substring(cut + 1)];
  if (platform == null) return null;
  return (postId: payload.substring(0, cut), platform: platform);
}

/// The targets that started waiting for the creator between [before] and
/// [after]: one reminder each. Drafts never remind.
List<AssistedReminder> newReminders(List<Post> before, List<Post> after) =>
    _waitingIn(after, butNotIn: before);

/// The reminders whose target no longer waits between [before] and
/// [after] (posted, snoozed, removed or deleted): their notifications go.
List<AssistedReminder> endedReminders(List<Post> before, List<Post> after) =>
    _waitingIn(before, butNotIn: after);

List<AssistedReminder> _waitingIn(
  List<Post> posts, {
  required List<Post> butNotIn,
}) {
  final others = {for (final reminder in _waiting(butNotIn)) reminder.payload};
  return List.unmodifiable(
    _waiting(posts).where((reminder) => !others.contains(reminder.payload)),
  );
}

Iterable<AssistedReminder> _waiting(List<Post> posts) => [
  for (final post in posts)
    if (!post.isDraft)
      for (final target in post.targets)
        if (target.status == TargetStatus.awaitingUser)
          AssistedReminder(
            postId: post.id,
            platform: target.platform,
            postTitle: post.title,
          ),
];

/// 32-bit FNV-1a, kept positive for the notification id.
int _fnv1a(String text) {
  const prime = 0x01000193;
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash = ((hash ^ unit) * prime) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

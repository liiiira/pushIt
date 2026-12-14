import 'dart:async';

import 'package:pushit/core/images/kept_frames.dart';
import 'package:pushit/domain/domain.dart';

/// Looks after what the phone keeps of the signed-in creator's posts: the
/// copies of videos, for assisted posting (`AssistedVideoRepository`), and
/// the frames, for thumbnails offline ([KeptFrames]):
/// - at each change of the posts, keeps only what they still need
///   ([videosStillNeeded], [framesStillNeeded]);
/// - whenever nobody is signed in, deletes it all.
final class KeptDataCoordinator {
  new({
    required this._videos,
    required this._frames,
    required this._posts,
    required this._users,
  });

  final AssistedVideoRepository _videos;
  final KeptFrames _frames;

  /// Watched while someone is signed in.
  final Stream<List<Post>> Function() _posts;
  final Stream<User?> _users;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  StreamSubscription<List<Post>>? _watching;

  void start() {
    _subscriptions.add(_users.listen(_userChanged));
  }

  void dispose() {
    unawaited(_watching?.cancel());
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
  }

  void _userChanged(User? user) {
    if (user == null) {
      unawaited(_watching?.cancel());
      _watching = null;
      unawaited(_videos.clear());
      unawaited(_frames.clear());
      return;
    }
    _watching ??= _posts().listen(
      (posts) {
        unawaited(_videos.keepOnly(videosStillNeeded(posts)));
        unawaited(_frames.keepOnly(framesStillNeeded(posts)));
      },
      // Offline or a server error: the copies wait for the next posts.
      onError: (Object _) {},
    );
  }
}

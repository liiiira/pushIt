import 'dart:async';

import 'package:pushit/domain/domain.dart';

/// Looks after the phone's copies of videos, for assisted posting
/// (`AssistedVideoRepository`):
/// - at each change of the posts, keeps only the videos they still need
///   ([videosStillNeeded]);
/// - whenever nobody is signed in, deletes them all, as the kept data.
final class KeptVideosCoordinator {
  new({required this._videos, required this._posts, required this._users});

  final AssistedVideoRepository _videos;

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
      return;
    }
    _watching ??= _posts().listen(
      (posts) => unawaited(_videos.keepOnly(videosStillNeeded(posts))),
      // Offline or a server error: the copies wait for the next posts.
      onError: (Object _) {},
    );
  }
}

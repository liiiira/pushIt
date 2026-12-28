import 'dart:async';

import 'package:pushit/core/failures.dart';
import 'package:pushit/domain/domain.dart';

/// Saves one post as a draft while it is written ("Drafts are saved
/// automatically while you write"). Each post composed has its own.
class DraftAutosave {
  new({
    required this._posts,
    required this._onSaved,
    this._draftId,
    this._saved,
  });

  /// How long the creator stops writing before a save.
  static const pause = Duration(seconds: 2);

  /// Before another try, when the server could not be reached.
  static const retryAfter = Duration(seconds: 30);

  final PostsRepository _posts;

  /// Told the draft's id after each save.
  final void Function(String draftId) _onSaved;
  String? _draftId;

  /// The post as the server last took it, and as it is now.
  PostDraft? _saved;
  PostDraft? _latest;

  Timer? _timer;
  bool _isOnHold = false;

  // Saves run one after the other: two first saves at once would make two
  // drafts.
  Future<bool> _last = Future.syncValue(false);

  bool get _hasChanges => _latest?.video != null && _latest != _saved;

  /// The post is now [draft]: saves it once the creator pauses.
  void changed(PostDraft draft) {
    _latest = draft;
    _timer?.cancel();
    _saveAfter(pause);
  }

  /// Saves what has changed, once a save under way ends. Resolves to whether
  /// the post is saved as it is now.
  Future<bool> saveNow() {
    _timer?.cancel();
    return _last = _last.then((_) => _save());
  }

  /// Saves nothing by itself until [resume], and waits for the save under
  /// way: the draft's id is then known.
  Future<void> hold() async {
    _isOnHold = true;
    _timer?.cancel();
    await _last;
  }

  void resume() {
    _isOnHold = false;
    _saveAfter(pause);
  }

  /// The creator left this post: one last save, without another try.
  Future<bool> finish() {
    _isOnHold = true;
    return saveNow();
  }

  /// The post is no longer a draft, scheduled or discarded: nothing more is
  /// saved.
  void forget() {
    _timer?.cancel();
    _latest = null;
  }

  void _saveAfter(Duration delay) {
    if (_isOnHold || !_hasChanges || (_timer?.isActive ?? false)) return;
    _timer = Timer(delay, () => unawaited(saveNow()));
  }

  Future<bool> _save() async {
    _timer?.cancel();
    final draft = _latest;
    if (draft == null || draft.video == null) return false;
    if (!_hasChanges) return true;
    try {
      final post = await _store(draft);
      _draftId = post.id;
      _saved = draft;
      _onSaved(post.id);
      // Changed back meanwhile, to what was saved before.
      _saveAfter(pause);
      return true;
    } on NetworkFailure {
      _saveAfter(retryAfter);
    } on UnknownFailure {
      _saveAfter(retryAfter);
    } on Object {
      // Refused: only a change can help.
    }
    return false;
  }

  Future<Post> _store(PostDraft draft) async {
    try {
      return await _posts.saveDraft(draft, draftId: _draftId);
    } on NotFoundFailure {
      // Discarded on another phone, or a refused video.
      if (_draftId == null || _latest == null) rethrow;
      return await _posts.saveDraft(draft);
    }
  }
}

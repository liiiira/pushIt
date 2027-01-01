import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:pushit/core/cubit_subscriptions.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/domain/composer_rules.dart';
import 'package:pushit/features/composer/domain/draft_autosave.dart';

part 'composer_state.dart';

/// The post being composed, shared by every composer screen (D1–D13).
///
/// Provided by the composer shell route, so it lives while any
/// `/compose/*` screen is open.
class ComposerCubit extends Cubit<ComposerState>
    with CubitSubscriptions<ComposerState> {
  new({
    required this._media,
    required this._connectivity,
    required this._posts,
    required this._accounts,
    required this._subscription,
  }) : super(const ComposerState());

  final MediaRepository _media;
  final ConnectivityRepository _connectivity;
  final PostsRepository _posts;
  final AccountsRepository _accounts;
  final SubscriptionRepository _subscription;
  StreamSubscription<UploadProgress>? _upload;
  bool _isFollowingConnection = false;
  late DraftAutosave _autosave = _autosaveOf();

  /// Follows the connected accounts and the plan.
  void started() {
    addSubscriptions([
      _accounts.watchAccounts().listen(
        (accounts) => _emitWithDefaults(state.copyWith(accounts: accounts)),
        onError: (Object _) {},
      ),
      _subscription.watchSubscription().listen(
        (subscription) =>
            _emitWithDefaults(state.copyWith(plan: subscription.plan)),
        onError: (Object _) {},
      ),
      _subscription.watchUsage().listen(
        (usage) => emit(state.copyWith(usage: usage)),
        onError: (Object _) {},
      ),
    ]);
  }

  /// Uploads [item] and keeps the video once uploaded (D1 → D2).
  void uploadStarted(GalleryItem item) {
    _followConnection();
    unawaited(_upload?.cancel());
    emit(
      state.copyWith(
        uploadItem: () => item,
        upload: () => Uploading(sentBytes: 0, totalBytes: item.sizeBytes),
        isPausedByCreator: false,
        draft: state.draft.copyWith(video: () => null),
      ),
    );
    _upload = _media
        .upload(item.id)
        .listen(
          (progress) => _emitWithDefaults(
            state.copyWith(
              upload: () => progress,
              draft: progress is Uploaded
                  ? state.draft.copyWith(video: () => progress.video)
                  : null,
            ),
          ),
          onError: (Object _) =>
              emit(state.copyWith(upload: () => const UploadFailed())),
        );
  }

  Future<void> pauseTapped() async {
    emit(state.copyWith(isPausedByCreator: true));
    await _media.pause();
  }

  Future<void> resumeTapped() async {
    emit(state.copyWith(isPausedByCreator: false));
    await _media.resume();
  }

  /// D3: an upload paused for lack of connection resumes once the device is
  /// back online; one the creator paused waits for them.
  void _followConnection() {
    if (_isFollowingConnection) return;
    _isFollowingConnection = true;
    addSubscriptions([
      _connectivity.watchOnline().listen((isOnline) {
        if (isOnline && state.upload is Paused && !state.isPausedByCreator) {
          unawaited(_media.resume());
        }
      }, onError: (Object _) {}),
    ]);
  }

  /// Starts the failed upload over.
  void retryUploadTapped() {
    final item = state.uploadItem;
    if (item != null) uploadStarted(item);
  }

  /// Stops the upload and forgets the video.
  Future<void> cancelUploadTapped() async {
    await _upload?.cancel();
    _upload = null;
    await _media.cancel();
    if (isClosed) return;
    emit(
      state.copyWith(
        isPausedByCreator: false,
        uploadItem: () => null,
        upload: () => null,
        draft: state.draft.copyWith(video: () => null),
      ),
    );
  }

  /// Continues a saved draft (D12), keeping its platforms. The one being
  /// written stays as it is: the saved one may be a few words behind.
  void draftResumed(Post draft) {
    if (draft.id == state.draftId && state.draft.video != null) return;
    unawaited(_upload?.cancel());
    _upload = null;
    unawaited(_autosave.finish());
    final resumed = draftFromPost(draft);
    _autosave = _autosaveOf(draftId: draft.id, saved: resumed);
    emit(
      ComposerState(
        draft: resumed,
        draftId: draft.id,
        upload: Uploaded(draft.video),
        accounts: state.accounts,
        plan: state.plan,
        usage: state.usage,
        hasPlatformChoice: true,
      ),
    );
  }

  /// The creator discarded a draft (D12). Returns whether it is the post
  /// being written, which then goes too.
  bool draftDiscarded(String draftId) {
    if (draftId != state.draftId) return false;
    newPostStarted();
    return true;
  }

  /// The main caption. Platform texts still equal to the old caption (a
  /// copy kept from a post saved before 0.3.6) follow it.
  void captionChanged(String caption) {
    final draft = state.draft;
    emit(
      state.copyWith(
        draft: draft.copyWith(
          caption: caption,
          copies: [
            for (final copy in draft.copies)
              if (copy.text == draft.caption)
                copy.copyWith(text: caption)
              else
                copy,
          ],
        ),
      ),
    );
  }

  void platformToggled(PlatformId platform) {
    final platforms = {...state.draft.platforms};
    if (!platforms.remove(platform)) platforms.add(platform);
    emit(
      state.copyWith(
        draft: state.draft.copyWith(platforms: platforms),
        hasPlatformChoice: true,
      ),
    );
  }

  /// Sets [platform]'s own text (D5). A copy back to the main caption is
  /// dropped.
  void copyChanged(PlatformId platform, {required String text}) {
    final draft = state.draft;
    final others = draft.copies.where((c) => c.platform != platform);
    emit(
      state.copyWith(
        draft: draft.copyWith(
          copies: [
            ...others,
            if (text != draft.caption)
              PlatformCopy(platform: platform, text: text),
          ],
        ),
      ),
    );
  }

  /// The post's title (D4), whatever its platforms; YouTube's title too.
  void titleChanged(String title) =>
      emit(state.copyWith(draft: state.draft.copyWith(title: title)));

  /// [platform]'s text goes back to the main caption.
  void copyReset(PlatformId platform) {
    final draft = state.draft;
    emit(
      state.copyWith(
        draft: draft.copyWith(
          copies: draft.copies.where((c) => c.platform != platform).toList(),
        ),
      ),
    );
  }

  /// Uses a suggested caption (D11) as [suggestion]'s platform text.
  void suggestionUsed(CaptionSuggestion suggestion) =>
      copyChanged(suggestion.platform, text: suggestion.text);

  void coverChanged(Duration at) =>
      emit(state.copyWith(draft: state.draft.copyWith(coverAt: at)));

  void tiktokChanged(TikTokSettings settings) =>
      emit(state.copyWith(draft: state.draft.copyWith(tiktok: settings)));

  /// D8's "Continue with N platforms": drops the platforms with a
  /// problem.
  void keepReadyPlatforms() => emit(
    state.copyWith(
      draft: state.draft.copyWith(platforms: state.readyPlatforms),
      hasPlatformChoice: true,
    ),
  );

  /// D9/D10 set when the post goes out.
  void scheduleChosen(ScheduleChoice choice) =>
      emit(state.copyWith(draft: state.draft.copyWith(schedule: () => choice)));

  /// Reconnects [platform]'s account from D8 (after the C5 prompt). Closing
  /// the sign-in page is not a failure.
  Future<void> reconnectTapped(PlatformId platform) async {
    final account = state.accounts
        .where((a) => a.platform == platform)
        .firstOrNull;
    if (account == null) return;
    try {
      await _accounts.reconnect(account.id);
    } on Object catch (error) {
      final failure = AppFailure.from(error);
      if (isClosed || failure is CanceledFailure) return;
      emit(state.copyWith(reconnectFailure: () => failure));
    }
  }

  /// The view showed [ComposerState.reconnectFailure].
  void reconnectFailureShown() =>
      emit(state.copyWith(reconnectFailure: () => null));

  /// Schedules the post (D8 → D13). No draft is saved meanwhile: it would
  /// outlive the post that replaces it.
  Future<void> scheduleTapped() async {
    emit(state.copyWith(submission: Submission.submitting));
    final autosave = _autosave;
    await autosave.hold();
    try {
      final post = await _posts.schedule(state.draft, draftId: state.draftId);
      autosave.forget();
      if (isClosed) return;
      emit(
        state.copyWith(
          submission: Submission.scheduled,
          scheduledPost: () => post,
          draftId: () => null,
        ),
      );
    } on LimitReachedFailure {
      _notScheduled(Submission.limitReached);
    } on Object {
      _notScheduled(Submission.failed);
    }
  }

  void _notScheduled(Submission submission) {
    if (isClosed) {
      unawaited(_autosave.finish());
      return;
    }
    _autosave.resume();
    emit(state.copyWith(submission: submission));
  }

  /// The view handled a limit or failure.
  void submissionShown() => emit(state.copyWith(submission: Submission.idle));

  /// D13's "New post", or the draft being written discarded: a fresh
  /// composer, same accounts and plan.
  void newPostStarted() {
    unawaited(_upload?.cancel());
    _upload = null;
    _autosave.forget();
    _autosave = _autosaveOf();
    emit(
      ComposerState(
        accounts: state.accounts,
        plan: state.plan,
        usage: state.usage,
      ),
    );
  }

  /// Saves what the autosave has not yet, unless the post is scheduled or
  /// about to be. Resolves to whether it is a saved draft; closing never waits
  /// on a failure.
  Future<bool> closeTapped() async => _isDraft && await _autosave.saveNow();

  /// Android may stop a hidden app at any time: saves at once.
  void appHidden() {
    if (_isDraft) unawaited(_autosave.saveNow());
  }

  bool get _isDraft =>
      state.submission != Submission.submitting && state.scheduledPost == null;

  /// Saves the post composed from now on.
  DraftAutosave _autosaveOf({String? draftId, PostDraft? saved}) {
    late final DraftAutosave autosave;
    return autosave = DraftAutosave(
      posts: _posts,
      draftId: draftId,
      saved: saved,
      onSaved: (id) {
        if (isClosed || autosave != _autosave) return;
        emit(state.copyWith(draftId: () => id));
      },
    );
  }

  @override
  void onChange(Change<ComposerState> change) {
    super.onChange(change);
    final draft = change.nextState.draft;
    if (draft != change.currentState.draft) _autosave.changed(draft);
  }

  /// Applies the default platforms for the current video, accounts and
  /// plan, as long as the creator has not chosen (by toggling a platform,
  /// fixing the check, or resuming a draft).
  void _emitWithDefaults(ComposerState next) {
    final video = next.draft.video;
    if (next.hasPlatformChoice || video == null || next.accounts.isEmpty) {
      emit(next);
      return;
    }
    emit(
      next.copyWith(
        draft: next.draft.copyWith(
          platforms: defaultPlatforms(next.accounts, video, next.plan),
        ),
      ),
    );
  }

  @override
  Future<void> close() async {
    // Leaving the composer mid-upload stops the upload too.
    if (state.upload case Uploading() || Paused()) {
      unawaited(_media.cancel());
    }
    // Left another way than ×, or its save failed.
    if (_isDraft) unawaited(_autosave.finish());
    await _upload?.cancel();
    await super.close();
  }
}

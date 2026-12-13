import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:pushit/core/cubit_subscriptions.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/presentation/pages/assisted_entry.dart';

part 'assisted_state.dart';

/// G2 (post on an assisted platform) and G3 (delete there).
class AssistedCubit extends Cubit<AssistedState>
    with CubitSubscriptions<AssistedState> {
  new({
    required this._postId,
    required this._platform,
    required this._mode,
    required this._posts,
    required this._videos,
    AssistedEntry entry = const AssistedEntry(),
  }) : super(
         AssistedState(
           ticked: {
             if (entry.isCaptionCopied && _mode == AssistedMode.post) 0,
             if (entry.isAppOpened)
               if (_mode == AssistedMode.post) 1 else 0,
           },
         ),
       );

  /// How long "Remind me" waits.
  static const Duration snooze = Duration(minutes: 30);

  final String _postId;
  final PlatformId? _platform;
  final AssistedMode _mode;
  final PostsRepository _posts;
  final AssistedVideoRepository _videos;

  AssistedMode get mode => _mode;

  void started() {
    if (_platform == null) {
      emit(
        state.copyWith(
          status: ViewStatus.failure,
          failure: () => const NotFoundFailure(),
        ),
      );
      return;
    }
    emit(state.copyWith(status: ViewStatus.loading));
    addSubscriptions([
      _posts
          .watchPost(_postId)
          .take(1)
          .listen(
            (post) {
              emit(state.copyWith(status: ViewStatus.ready, post: () => post));
              if (_mode == AssistedMode.post) unawaited(_findVideo(post));
            },
            onError: (Object error) {
              // Stop at the first error too. Not `cancelOnError`: it waits
              // for the cancel future before reporting the error.
              cancelSubscriptions();
              emit(
                state.copyWith(
                  status: ViewStatus.failure,
                  failure: () => AppFailure.from(error),
                ),
              );
            },
          ),
    ]);
  }

  Future<void> _findVideo(Post post) async {
    final has = await _videos
        .has(post.video.id)
        .catchError((Object _) => false);
    if (has && !isClosed) emit(state.copyWith(hasVideoOnPhone: true));
  }

  /// "Open {platform}". G2: the view copied the caption, and this opens the
  /// platform's app with the video kept on the phone, or its home. G3: the
  /// view opened the video's page. Those steps are then done.
  Future<void> openTapped() async {
    final post = state.post;
    final platform = _platform;
    if (post != null && platform != null) {
      try {
        switch (_mode) {
          case AssistedMode.post:
            await _videos.open(
              platform,
              videoId: post.video.id,
              caption: post.captionFor(platform),
            );
          // G3 with the video's link: the view opens that page.
          case AssistedMode.delete when post.targetFor(platform)?.url == null:
            await _videos.open(platform);
          case AssistedMode.delete:
        }
      } on Object {
        // The steps stay on screen; the creator can open the app by hand.
      }
    }
    if (isClosed) return;
    emit(
      state.copyWith(
        ticked: {
          ...state.ticked,
          ...switch (_mode) {
            AssistedMode.post => const {0, 1},
            AssistedMode.delete => const {0},
          },
        },
      ),
    );
  }

  /// The creator ticks or unticks a step by hand.
  void stepToggled(int step) {
    final ticked = {...state.ticked};
    if (!ticked.remove(step)) ticked.add(step);
    emit(state.copyWith(ticked: ticked));
  }

  /// "I posted it" / "I deleted it".
  Future<void> confirmTapped() => _run(
    () => _posts.confirmAssisted(_postId, _platform!),
    AssistedOutcome.done,
  );

  /// "Remind me in 30 min" (G2).
  Future<void> remindTapped() => _run(
    () => _posts.snoozeAssisted(_postId, _platform!, snooze),
    AssistedOutcome.snoozed,
  );

  void actionFailureShown() => emit(state.copyWith(actionFailure: () => null));

  Future<void> _run(
    Future<void> Function() action,
    AssistedOutcome outcome,
  ) async {
    try {
      await action();
      if (isClosed) return;
      emit(state.copyWith(outcome: outcome));
    } on Object catch (error) {
      if (isClosed) return;
      emit(state.copyWith(actionFailure: () => AppFailure.from(error)));
    }
  }
}

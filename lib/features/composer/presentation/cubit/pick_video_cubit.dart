import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/domain/domain.dart';

part 'pick_video_state.dart';

/// D1: "Choose a video" opens Android's photo picker (#130); the chosen
/// video is handed over once, through [PickVideoState.picked].
class PickVideoCubit extends Cubit<PickVideoState> {
  new({required this._media}) : super(const PickVideoState());

  final MediaRepository _media;

  Future<void> chooseTapped() async {
    if (state.isPicking) return;
    emit(state.copyWith(isPicking: true, failure: () => null));
    try {
      final item = await _media.pickVideo();
      if (isClosed) return;
      emit(state.copyWith(isPicking: false, picked: () => item));
    } on Object catch (error) {
      if (isClosed) return;
      emit(
        state.copyWith(isPicking: false, failure: () => AppFailure.from(error)),
      );
    }
  }

  /// The view started the upload with [PickVideoState.picked].
  void pickHandled() => emit(state.copyWith(picked: () => null));

  void tabChanged(PickVideoTab tab) => emit(state.copyWith(tab: tab));
}

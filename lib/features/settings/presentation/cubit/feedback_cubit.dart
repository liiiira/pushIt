import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/domain/domain.dart';

part 'feedback_state.dart';

/// H6: a problem, an idea or anything else, with or without the device
/// details.
class FeedbackCubit extends Cubit<FeedbackState> {
  new({required this._feedback}) : super(const FeedbackState());

  final FeedbackRepository _feedback;

  void kindChanged(FeedbackKind kind) => emit(state.copyWith(kind: kind));

  void messageChanged(String message) =>
      emit(state.copyWith(message: message, failure: () => null));

  void deviceDetailsChanged({required bool include}) =>
      emit(state.copyWith(includesDeviceDetails: include));

  /// Sends, or asks for a message first. The view leaves once sent.
  Future<void> sendTapped() async {
    if (state.isSending) return;
    final message = state.message.trim();
    if (message.isEmpty) return emit(state.copyWith(isMessageTried: true));
    emit(state.copyWith(isSending: true, failure: () => null));
    try {
      await _feedback.send(
        state.kind,
        message,
        includeDeviceDetails: state.includesDeviceDetails,
      );
      if (isClosed) return;
      emit(state.copyWith(isSending: false, isSent: true));
    } on Object catch (error) {
      final failure = AppFailure.from(error);
      if (isClosed) return;
      emit(state.copyWith(isSending: false, failure: () => failure));
    }
  }
}

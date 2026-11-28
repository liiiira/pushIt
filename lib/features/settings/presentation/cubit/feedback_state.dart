part of 'feedback_cubit.dart';

final class FeedbackState extends Equatable {
  const new({
    this.kind = FeedbackKind.problem,
    this.message = '',
    this.includesDeviceDetails = true,
    this.isMessageTried = false,
    this.isSending = false,
    this.isSent = false,
    this.failure,
  });

  final FeedbackKind kind;
  final String message;
  final bool includesDeviceDetails;

  /// The user tried to send: an empty message now shows its error.
  final bool isMessageTried;
  final bool isSending;
  final bool isSent;

  /// Why the last send failed.
  final AppFailure? failure;

  bool get showsEmptyError => isMessageTried && message.trim().isEmpty;

  FeedbackState copyWith({
    FeedbackKind? kind,
    String? message,
    bool? includesDeviceDetails,
    bool? isMessageTried,
    bool? isSending,
    bool? isSent,
    AppFailure? Function()? failure,
  }) => FeedbackState(
    kind: kind ?? this.kind,
    message: message ?? this.message,
    includesDeviceDetails: includesDeviceDetails ?? this.includesDeviceDetails,
    isMessageTried: isMessageTried ?? this.isMessageTried,
    isSending: isSending ?? this.isSending,
    isSent: isSent ?? this.isSent,
    failure: failure != null ? failure() : this.failure,
  );

  @override
  List<Object?> get props => [
    kind,
    message,
    includesDeviceDetails,
    isMessageTried,
    isSending,
    isSent,
    failure,
  ];
}

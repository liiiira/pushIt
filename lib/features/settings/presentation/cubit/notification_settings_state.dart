part of 'notification_settings_cubit.dart';

final class NotificationSettingsState extends Equatable {
  const new({
    this.status = ViewStatus.initial,
    this.preferences,
    this.failure,
    this.actionFailure,
  });

  final ViewStatus status;

  /// Set once loaded.
  final NotificationPreferences? preferences;

  /// Why loading failed (I3).
  final AppFailure? failure;

  /// Why the last save failed; set for one emission.
  final AppFailure? actionFailure;

  NotificationSettingsState copyWith({
    ViewStatus? status,
    NotificationPreferences? Function()? preferences,
    AppFailure? Function()? failure,
    AppFailure? Function()? actionFailure,
  }) => NotificationSettingsState(
    status: status ?? this.status,
    preferences: preferences != null ? preferences() : this.preferences,
    failure: failure != null ? failure() : this.failure,
    actionFailure: actionFailure != null ? actionFailure() : this.actionFailure,
  );

  @override
  List<Object?> get props => [status, preferences, failure, actionFailure];
}

import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/settings/domain/notification_setting.dart';

export 'package:pushit/features/settings/domain/notification_setting.dart';

part 'notification_settings_state.dart';

/// H4: the five notification switches, saved as each one changes.
class NotificationSettingsCubit extends Cubit<NotificationSettingsState> {
  new({required this._settings}) : super(const NotificationSettingsState());

  final NotificationSettingsRepository _settings;

  void started() => unawaited(_load());

  /// I3: loads the switches again.
  Future<void> reloadTapped() => _load();

  /// Shows the change at once, and puts back only that switch if saving
  /// fails, so the switches changed meanwhile keep their values.
  Future<void> toggled(
    NotificationSetting setting, {
    required bool isOn,
  }) async {
    final before = state.preferences;
    if (before == null) return;
    final after = before.withValue(setting, isOn: isOn);
    emit(state.copyWith(preferences: () => after));
    try {
      await _settings.save(after);
    } on Object catch (error) {
      final failure = AppFailure.from(error);
      if (isClosed) return;
      emit(
        state.copyWith(
          preferences: () => state.preferences?.withValue(setting, isOn: !isOn),
          actionFailure: () => failure,
        ),
      );
      emit(state.copyWith(actionFailure: () => null));
    }
  }

  Future<void> _load() async {
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    try {
      final preferences = await _settings.load();
      if (isClosed) return;
      emit(
        state.copyWith(
          status: ViewStatus.ready,
          preferences: () => preferences,
        ),
      );
    } on Object catch (error) {
      final failure = AppFailure.from(error);
      if (isClosed) return;
      emit(state.copyWith(status: ViewStatus.failure, failure: () => failure));
    }
  }
}

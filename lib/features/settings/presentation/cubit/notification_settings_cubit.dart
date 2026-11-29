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

  /// The saves in flight, one after another.
  Future<void> _saving = Future<void>.value();

  /// Shows the change at once and saves it. Saves run one at a time and
  /// each sends what the screen shows when it goes out, so a failed save
  /// puts back only its own switch and the repository ends up with what the
  /// screen shows.
  Future<void> toggled(NotificationSetting setting, {required bool isOn}) {
    final preferences = state.preferences;
    if (preferences == null) return _saving;
    emit(
      state.copyWith(
        preferences: () => preferences.withValue(setting, isOn: isOn),
      ),
    );
    return _saving = _saving.then((_) => _save(setting, isOn: isOn));
  }

  Future<void> _save(NotificationSetting setting, {required bool isOn}) async {
    final preferences = state.preferences;
    if (isClosed || preferences == null) return;
    try {
      await _settings.save(preferences);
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

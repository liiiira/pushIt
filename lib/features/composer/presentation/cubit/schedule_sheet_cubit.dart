import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/domain/schedule_editor.dart';

part 'schedule_sheet_state.dart';

/// D9 (one time) and D10 (per platform): picks when the post goes out.
class ScheduleSheetCubit extends Cubit<ScheduleSheetState> {
  new({
    required Set<PlatformId> platforms,
    required DateTime now,
    ScheduleChoice? initial,
  }) : super(ScheduleSheetState.from(platforms, now: now, initial: initial));

  void modeChanged(ScheduleMode mode) => emit(state.copyWith(mode: mode));

  void platformTapped(PlatformId platform) =>
      emit(state.copyWith(editing: platform));

  void daySelected(DateTime day) => _update((at) => withDay(at, day));

  /// The hour wheel moved; the minute stays.
  void hourSelected(int hour) =>
      _update((at) => withTime(at, hour: hour, minute: at.minute));

  /// The minute wheel moved; the hour stays, even going round past 59.
  void minuteSelected(int minute) =>
      _update((at) => withTime(at, hour: at.hour, minute: minute));

  /// "Set": checks again against [now], since the sheet may have stayed
  /// open past the time. The choice, or `null` with the problem shown.
  ScheduleChoice? confirmed(DateTime now) {
    emit(state.copyWith(now: now));
    return state.problem == null ? state.choice : null;
  }

  void _update(DateTime Function(DateTime) change) {
    final editing = state.editing;
    if (state.mode == ScheduleMode.oneTime || editing == null) {
      emit(state.copyWith(oneTime: change(state.oneTime)));
      return;
    }
    emit(
      state.copyWith(
        times: {
          ...state.times,
          editing: change(state.times[editing] ?? state.oneTime),
        },
      ),
    );
  }
}

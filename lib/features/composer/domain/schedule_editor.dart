import 'package:pushit/domain/domain.dart';

/// What the first proposal is rounded up to.
const int _proposalRoundingMinutes = 15;

/// A first proposal: an hour from now, rounded up to the next quarter.
/// The wheels then move it a minute at a time (D9, D10).
DateTime defaultScheduleTime(DateTime now) {
  final inAnHour = now.add(const Duration(hours: 1));
  final minutes = inAnHour.minute;
  final rounded =
      (minutes + _proposalRoundingMinutes - 1) ~/
      _proposalRoundingMinutes *
      _proposalRoundingMinutes;
  return DateTime(
    inAnHour.year,
    inAnHour.month,
    inAnHour.day,
    inAnHour.hour,
  ).add(Duration(minutes: rounded));
}

/// The days the strip offers: today and the [count] - 1 next.
List<DateTime> scheduleDays(DateTime now, {int count = 7}) {
  final today = dateOnly(now);
  return List.unmodifiable([
    for (var i = 0; i < count; i++)
      DateTime(today.year, today.month, today.day + i),
  ]);
}

/// [at]'s time of day on [day].
DateTime withDay(DateTime at, DateTime day) =>
    DateTime(day.year, day.month, day.day, at.hour, at.minute);

/// [at]'s day at [hour]:[minute], to the minute.
DateTime withTime(DateTime at, {required int hour, required int minute}) =>
    DateTime(at.year, at.month, at.day, hour, minute);

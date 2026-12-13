import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_radii.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';

/// A time of day on two wheels, hours 00–23 and minutes 00–59, scrolled
/// one minute at a time (D9, D10).
///
/// Each wheel goes round: past 59 the minutes start again at 00 and the
/// hour stays, as on an iPhone. The wheels follow [hour] and [minute]
/// when they change from outside; screen readers move them with the
/// increase and decrease actions.
class AppTimeWheel extends StatelessWidget {
  const new({
    required this.hour,
    required this.minute,
    required this.onHourChanged,
    required this.onMinuteChanged,
    required this.hourLabel,
    required this.minuteLabel,
    super.key,
  });

  static const ValueKey<String> hourKey = ValueKey('app-time-wheel-hour');
  static const ValueKey<String> minuteKey = ValueKey('app-time-wheel-minute');

  /// The height of one row.
  static const double itemExtent = AppSizes.minTapTarget;

  /// Rows in view: the chosen one and two on each side.
  static const int visibleItems = 5;

  /// Between the wheels, as `DateFormat.Hm` writes the time in every
  /// language the app has.
  static const String _separator = ':';

  final int hour;
  final int minute;
  final ValueChanged<int> onHourChanged;
  final ValueChanged<int> onMinuteChanged;

  /// What screen readers call each wheel.
  final String hourLabel;
  final String minuteLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = context.textStyles.h1;
    return SizedBox(
      height: itemExtent * visibleItems,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            height: itemExtent,
            decoration: BoxDecoration(
              color: colors.bg,
              borderRadius: BorderRadius.circular(AppRadii.input),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Wheel(
                key: hourKey,
                count: Duration.hoursPerDay,
                value: hour,
                label: hourLabel,
                onChanged: onHourChanged,
                style: style,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: ExcludeSemantics(
                  child: Text(
                    _separator,
                    style: style.copyWith(color: colors.text),
                  ),
                ),
              ),
              _Wheel(
                key: minuteKey,
                count: Duration.minutesPerHour,
                value: minute,
                label: minuteLabel,
                onChanged: onMinuteChanged,
                style: style,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One looping wheel of [count] values, 0 to [count] - 1.
class _Wheel extends StatefulWidget {
  const new({
    required this.count,
    required this.value,
    required this.label,
    required this.onChanged,
    required this.style,
    super.key,
  });

  final int count;
  final int value;
  final String label;
  final ValueChanged<int> onChanged;

  /// Without colour: the chosen value is in `text`, the others in `sub`.
  final TextStyle style;

  @override
  State<_Wheel> createState() => _WheelState();
}

class _WheelState extends State<_Wheel> {
  late final FixedExtentScrollController _controller =
      FixedExtentScrollController(initialItem: widget.value);

  /// A value given from outside (D10's other platform) moves the wheel.
  /// Its own moves come back equal, so they never fight the user's.
  @override
  void didUpdateWidget(_Wheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_controller.hasClients) return;
    final current = _controller.selectedItem;
    if (current % widget.count == widget.value) return;
    _controller.jumpToItem(_nearest(current, widget.value, widget.count));
  }

  /// The row showing [value] closest to [current], either way round.
  static int _nearest(int current, int value, int count) {
    final forward = (value - current % count) % count;
    return forward <= count ~/ 2
        ? current + forward
        : current + forward - count;
  }

  /// The jump above lands on [_Wheel.value] and is not reported back.
  void _selected(int index) {
    final value = index % widget.count;
    if (value == widget.value) return;
    HapticFeedback.selectionClick().ignore();
    widget.onChanged(value);
  }

  String _twoDigits(int value) =>
      (value % widget.count).toString().padLeft(2, '0');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.count;
    final value = widget.value;
    final colors = context.colors;
    return Semantics(
      label: widget.label,
      value: _twoDigits(value),
      increasedValue: _twoDigits(value + 1),
      decreasedValue: _twoDigits(value - 1),
      onIncrease: () => widget.onChanged((value + 1) % count),
      onDecrease: () => widget.onChanged((value - 1) % count),
      child: ExcludeSemantics(
        child: SizedBox(
          width: AppSizes.timeWheelWidth,
          child: ListWheelScrollView.useDelegate(
            controller: _controller,
            itemExtent: AppTimeWheel.itemExtent,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: _selected,
            childDelegate: ListWheelChildLoopingListDelegate(
              children: [
                for (var i = 0; i < count; i++)
                  Center(
                    child: Text(
                      _twoDigits(i),
                      style: widget.style.copyWith(
                        color: i == value ? colors.text : colors.sub,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

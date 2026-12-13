import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/tokens/app_colors.dart';
import 'package:pushit/core/design_system/widgets/app_time_wheel.dart';

import '../../../helpers/helpers.dart';

/// Holds the time like a cubit would, so the wheel sees its own changes
/// come back.
class _Host extends StatefulWidget {
  const new({required this.hour, required this.minute, this.onChanged});

  final int hour;
  final int minute;
  final void Function(int hour, int minute)? onChanged;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late int hour = widget.hour;
  late int minute = widget.minute;

  /// A change the wheel did not make, as D10 switching platform.
  void setFromOutside(int hour, int minute) => setState(() {
    this.hour = hour;
    this.minute = minute;
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: AppTimeWheel(
        hour: hour,
        minute: minute,
        hourLabel: 'Hour',
        minuteLabel: 'Minute',
        onHourChanged: (value) {
          setState(() => hour = value);
          widget.onChanged?.call(hour, minute);
        },
        onMinuteChanged: (value) {
          setState(() => minute = value);
          widget.onChanged?.call(hour, minute);
        },
      ),
    ),
  );
}

/// The two-digit label at the centre line of [wheel].
String _centreOf(WidgetTester tester, Key wheel) {
  final centre = tester.getCenter(find.byKey(wheel)).dy;
  final labels = find.descendant(
    of: find.byKey(wheel),
    matching: find.byType(Text),
  );
  final texts = labels.evaluate().map((e) => e.widget as Text).toList();
  for (final (index, text) in texts.indexed) {
    final rect = tester.getRect(labels.at(index));
    if ((rect.center.dy - centre).abs() < AppTimeWheel.itemExtent / 2) {
      return text.data!;
    }
  }
  fail('No label at the centre of $wheel');
}

Future<void> _scrollOneUp(WidgetTester tester, Key wheel) async {
  await tester.drag(
    find.byKey(wheel),
    const Offset(0, -AppTimeWheel.itemExtent),
  );
  await tester.pumpAndSettle();
}

void main() {
  testAcrossLayouts('shows the hour and the minute on the centre line', (
    tester,
    layout,
  ) async {
    await tester.pumpApp(const _Host(hour: 20, minute: 5), layout: layout);

    expect(_centreOf(tester, AppTimeWheel.hourKey), '20');
    expect(_centreOf(tester, AppTimeWheel.minuteKey), '05');
    final colors = layout.brightness == Brightness.dark
        ? AppColors.dark
        : AppColors.light;
    Color? colourOf(String label) => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(AppTimeWheel.hourKey),
            matching: find.text(label),
          ),
        )
        .style
        ?.color;
    expect(colourOf('20'), colors.text);
    expect(colourOf('19'), colors.sub);
    expect(
      tester.getSize(find.byKey(AppTimeWheel.hourKey)).height,
      AppTimeWheel.itemExtent * AppTimeWheel.visibleItems,
    );
  });

  testWidgets('scrolling one row changes the hour by one', (tester) async {
    final changes = <(int, int)>[];
    await tester.pumpApp(
      _Host(hour: 20, minute: 5, onChanged: (h, m) => changes.add((h, m))),
    );

    await _scrollOneUp(tester, AppTimeWheel.hourKey);

    expect(changes.last, (21, 5));
    expect(_centreOf(tester, AppTimeWheel.hourKey), '21');
  });

  testWidgets('scrolling one row changes the minute by one, not 15', (
    tester,
  ) async {
    final changes = <(int, int)>[];
    await tester.pumpApp(
      _Host(hour: 20, minute: 5, onChanged: (h, m) => changes.add((h, m))),
    );

    await _scrollOneUp(tester, AppTimeWheel.minuteKey);

    expect(changes.last, (20, 6));
    expect(_centreOf(tester, AppTimeWheel.minuteKey), '06');
  });

  testWidgets('the minute wheel goes round from 59 to 00 and keeps the hour', (
    tester,
  ) async {
    final changes = <(int, int)>[];
    await tester.pumpApp(
      _Host(hour: 20, minute: 59, onChanged: (h, m) => changes.add((h, m))),
    );

    await _scrollOneUp(tester, AppTimeWheel.minuteKey);

    expect(changes.last, (20, 0));
    expect(_centreOf(tester, AppTimeWheel.minuteKey), '00');
  });

  testWidgets('the hour wheel goes round from 23 to 00', (tester) async {
    final changes = <(int, int)>[];
    await tester.pumpApp(
      _Host(hour: 23, minute: 30, onChanged: (h, m) => changes.add((h, m))),
    );

    await _scrollOneUp(tester, AppTimeWheel.hourKey);

    expect(changes.last, (0, 30));
  });

  testWidgets('follows a time set from outside without reporting it back', (
    tester,
  ) async {
    final changes = <(int, int)>[];
    void record(int h, int m) => changes.add((h, m));
    await tester.pumpApp(_Host(hour: 20, minute: 5, onChanged: record));

    tester.state<_HostState>(find.byType(_Host)).setFromOutside(9, 45);
    await tester.pumpAndSettle();

    expect(_centreOf(tester, AppTimeWheel.hourKey), '09');
    expect(_centreOf(tester, AppTimeWheel.minuteKey), '45');
    expect(changes, isEmpty);
  });

  testWidgets('screen readers hear each wheel and can move it', (tester) async {
    final semantics = tester.ensureSemantics();
    final changes = <(int, int)>[];
    await tester.pumpApp(
      _Host(hour: 20, minute: 0, onChanged: (h, m) => changes.add((h, m))),
    );

    final hour = find.semantics.byLabel('Hour');
    final minute = find.semantics.byLabel('Minute');
    expect(
      hour.evaluate().single,
      isSemantics(
        label: 'Hour',
        value: '20',
        increasedValue: '21',
        decreasedValue: '19',
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );

    tester.semantics.performAction(minute, SemanticsAction.decrease);
    await tester.pumpAndSettle();
    expect(changes.last, (20, 59));
    expect(_centreOf(tester, AppTimeWheel.minuteKey), '59');

    tester.semantics.performAction(hour, SemanticsAction.increase);
    await tester.pumpAndSettle();
    expect(changes.last, (21, 59));
    semantics.dispose();
  });
}

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/app/refresh_on_resume.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';

void main() {
  testWidgets('signals the bus each time the app comes back', (tester) async {
    final bus = RefreshBus();
    final signals = <RefreshReason>[];
    bus.signals.listen(signals.add);
    final listener = refreshOnResume(bus);

    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pump();

    expect(signals, [RefreshReason.resumed]);
    listener.dispose();
    await bus.dispose();
  });
}

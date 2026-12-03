import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';

void main() {
  test('every listener gets every signal', () async {
    final bus = RefreshBus();
    final first = bus.signals.take(2).toList();
    final second = bus.signals.take(2).toList();

    bus
      ..signal(RefreshReason.resumed)
      ..signal(RefreshReason.pushed);

    expect(await first, [RefreshReason.resumed, RefreshReason.pushed]);
    expect(await second, [RefreshReason.resumed, RefreshReason.pushed]);
    await bus.dispose();
  });

  test('a signal after dispose is ignored', () async {
    final bus = RefreshBus();
    await bus.dispose();

    expect(() => bus.signal(RefreshReason.resumed), returnsNormally);
  });
}

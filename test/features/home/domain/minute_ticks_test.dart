import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/features/home/domain/minute_ticks.dart';

void main() {
  group('untilNextMinute', () {
    test('waits for the next whole minute', () {
      expect(
        untilNextMinute(DateTime(2026, 11, 29, 10, 0, 50)),
        const Duration(seconds: 10),
      );
      expect(
        untilNextMinute(DateTime(2026, 11, 29, 10, 0, 59, 500)),
        const Duration(milliseconds: 500),
      );
    });

    test('on a whole minute, waits a full minute', () {
      expect(
        untilNextMinute(DateTime(2026, 11, 29, 10)),
        const Duration(minutes: 1),
      );
    });
  });

  test('minuteTicks fires on whole minutes and stops when cancelled', () async {
    // 50 ms before a whole minute, every time it is asked.
    DateTime now() => DateTime(2026, 11, 29, 10, 0, 59, 950);
    var count = 0;
    final subscription = minuteTicks(now).listen((_) => count++);

    await Future<void>.delayed(const Duration(milliseconds: 130));
    expect(count, 2);

    await subscription.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(count, 2);
  });
}

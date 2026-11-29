import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/library/library.dart';

import '../../../../helpers/helpers.dart';

void main() {
  late BuildContext context;

  Future<void> pumpContext(WidgetTester tester) => tester.pumpApp(
    Builder(
      builder: (built) {
        context = built;
        return const SizedBox.shrink();
      },
    ),
  );

  testWidgets('whenLabel names the day without a comma (F1, E4)', (
    tester,
  ) async {
    await pumpContext(tester);
    final now = DateTime(2026, 11, 12, 15, 48);

    expect(
      context.whenLabel(DateTime(2026, 11, 12, 19), now: now),
      'today 19:00',
    );
    expect(
      context.whenLabel(DateTime(2026, 11, 13, 9, 5), now: now),
      'tomorrow 09:05',
    );
    expect(
      context.whenLabel(DateTime(2026, 11, 11, 23, 30), now: now),
      'yesterday 23:30',
    );
    expect(
      context.whenLabel(DateTime(2026, 11, 17, 19), now: now),
      'Tue 17 Nov, 19:00',
    );
  });

  testWidgets('publishing and failed-on labels', (tester) async {
    await pumpContext(tester);

    expect(context.publishingLabel, 'Publishing');
    expect(context.failedOnLabel([PlatformId.tiktok]), 'Failed on TikTok');
    expect(
      context.failedOnLabel([PlatformId.tiktok, PlatformId.instagram]),
      'Failed on 2 platforms',
    );
  });
}

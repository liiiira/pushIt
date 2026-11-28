import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/design_system/widgets/app_switch.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/settings/presentation/pages/notification_settings_page.dart';

import '../../../../helpers/helpers.dart';

const _rows = {
  'Published': 'With the links to each platform.',
  'Failed': 'With the reason and a retry button.',
  'Reconnect reminders': 'A few days before a sign-in expires.',
  'Assisted posting': 'Needed to post on assisted accounts.',
  'Weekly plan': 'Sunday summary of the week ahead.',
};

void main() {
  testAcrossLayouts('H4: five switches', (tester, layout) async {
    final settings = testDependencies().notificationSettings;
    await tester.pumpApp(
      const NotificationSettingsPage(),
      layout: layout,
      repositories: [
        RepositoryProvider<NotificationSettingsRepository>.value(
          value: settings,
        ),
      ],
    );
    await tester.pump();

    expect(find.text('Notifications'), findsOneWidget);
    for (final MapEntry(key: title, :value) in _rows.entries) {
      expect(find.text(title), findsOneWidget, reason: title);
      expect(find.text(value), findsOneWidget, reason: value);
    }
    final preferences = (await tester.runAsync(settings.load))!;
    expect(
      tester.widgetList<AppSwitch>(find.byType(AppSwitch)).map((s) => s.value),
      [
        preferences.published,
        preferences.failed,
        preferences.reconnectReminders,
        preferences.assisted,
        preferences.weeklyPlan,
      ],
    );
  });

  testWidgets('saves a switch', (tester) async {
    final settings = testDependencies().notificationSettings;
    await tester.pumpApp(
      const NotificationSettingsPage(),
      repositories: [
        RepositoryProvider<NotificationSettingsRepository>.value(
          value: settings,
        ),
      ],
    );
    await tester.pump();
    final before = (await tester.runAsync(settings.load))!.weeklyPlan;

    await tester.tap(find.text('Weekly plan'));
    await tester.pump();
    await tester.pump();

    expect((await tester.runAsync(settings.load))!.weeklyPlan, !before);
  });
}

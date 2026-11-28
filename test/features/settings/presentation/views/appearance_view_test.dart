import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/widgets/app_radio.dart';
import 'package:pushit/core/theme_mode/theme_mode_cubit.dart';
import 'package:pushit/features/settings/presentation/pages/appearance_page.dart';

import '../../../../helpers/helpers.dart';

void main() {
  testAcrossLayouts('Appearance: System, Light or Dark', (
    tester,
    layout,
  ) async {
    final preferences = InMemoryAppPreferences();
    await tester.pumpApp(
      BlocProvider(
        create: (_) => ThemeModeCubit(preferences),
        child: const AppearancePage(),
      ),
      layout: layout,
    );

    expect(find.text('Appearance'), findsOneWidget);
    for (final text in ['System', 'Light', 'Dark']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(
      tester
          .widgetList<AppRadio<ThemeMode>>(find.byType(AppRadio<ThemeMode>))
          .first
          .groupValue,
      ThemeMode.light,
    );

    await tester.tap(find.text('Dark'));
    await tester.pump();

    expect(preferences.themeMode, ThemeMode.dark);
  });
}

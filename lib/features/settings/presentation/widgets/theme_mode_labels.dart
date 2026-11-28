import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/l10n/l10n.dart';

extension ThemeModeLabels on AppLocalizations {
  /// "System", "Light" or "Dark" (H1's Appearance row and its page).
  String themeModeName(ThemeMode mode) => switch (mode) {
    ThemeMode.system => settingsThemeSystem,
    ThemeMode.light => settingsThemeLight,
    ThemeMode.dark => settingsThemeDark,
  };
}
